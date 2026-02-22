# frozen_string_literal: true

require "json"
require "rack"
require "timeout"
require "time"
require "prometheus/client/formats/text"
require_relative "sql_guard"

module RubyApiMetrics
  class App
    def initialize(cfg)
      @cfg = cfg
      registry = Prometheus::Client.registry

      @build_info = registry.gauge(
        :build_info,
        docstring: "Build information",
        labels: %i[service version commit build_time]
      )
      @build_info.set(1, labels: {
        service: @cfg.service_name,
        version: @cfg.version.to_s,
        commit: @cfg.commit.to_s,
        build_time: @cfg.build_time.to_s
      })
    rescue Prometheus::Client::Registry::AlreadyRegisteredError
      @build_info = Prometheus::Client.registry.get(:build_info)
      @build_info.set(1, labels: {
        service: @cfg.service_name,
        version: @cfg.version.to_s,
        commit: @cfg.commit.to_s,
        build_time: @cfg.build_time.to_s
      })
    end

    def call(env)
      req = Rack::Request.new(env)
      path = req.path_info.to_s
      base = @cfg.base_path

      return not_found unless path == base || path.start_with?(base + "/")
      sub = path[base.length..].to_s
      sub = "/" if sub.empty?

      if req.get? && sub == "/"
        return json(200, {
          ok: true,
          service: @cfg.service_name,
          routes: [
            "#{base}/metrics",
            "#{base}/health",
            "#{base}/health/live",
            "#{base}/health/ready",
            "#{base}/buildinfo",
            "#{base}/db"
          ]
        })
      end

      if req.get? && sub == "/metrics"
        metrics_text = Prometheus::Client::Formats::Text.marshal(Prometheus::Client.registry)
        return [200, { "Content-Type" => "text/plain; version=0.0.4" }, [metrics_text]]
      end

      if req.get? && sub == "/buildinfo"
        return json(200, {
          ok: true,
          service: @cfg.service_name,
          version: @cfg.version.to_s,
          commit: @cfg.commit.to_s,
          build_time: @cfg.build_time.to_s,
          timestamp: Time.now.utc.iso8601
        })
      end

      if req.get? && sub == "/health/live"
        return json(200, { ok: true, live: true, timestamp: Time.now.utc.iso8601 })
      end

      if req.get? && sub == "/health/ready"
        r = readiness
        return json(r[:ok] ? 200 : 503, r)
      end

      if req.get? && sub == "/health"
        r = readiness
        return json(r[:ok] ? 200 : 503, { ok: r[:ok], live: true, ready: r, timestamp: Time.now.utc.iso8601 })
      end

      if req.post? && sub == "/db"
        return handle_db(req)
      end

      not_found
    end

    private

    def readiness
      out = {
        ok: true,
        service: @cfg.service_name,
        timestamp: Time.now.utc.iso8601,
        postgres: ping_dep(@cfg.postgres),
        clickhouse: ping_dep(@cfg.clickhouse)
      }

      if @cfg.providers && !@cfg.providers.empty?
        out[:providers] = {}
        @cfg.providers.each do |name, p|
          out[:providers][name] = ping_provider(p)
        end
      end

      ok = true
      ok = false if out[:postgres][:configured] && !out[:postgres][:ok]
      ok = false if out[:clickhouse][:configured] && !out[:clickhouse][:ok]
      if out[:providers]
        out[:providers].each_value do |v|
          ok = false if v[:configured] && !v[:ok]
        end
      end
      out[:ok] = ok
      out
    end

    def handle_db(req)
      body = req.body.read.to_s.strip
      return json(readiness[:ok] ? 200 : 503, readiness) if body.empty?

      return not_found unless @cfg.allow_db_query

      parsed = parse_db_request(body)
      q = parsed[:query].to_s.strip
      return not_found if q.empty?

      q2 = SqlGuard.strip_aem_prefix(q)
      return not_found if q2.nil?

      return not_found if SqlGuard.mutating_or_dangerous?(q2)

      target = normalize_target(parsed[:target])

      begin
        result = with_timeout(@cfg.query_timeout_ms) do
          case target
          when "postgres"
            raise "postgres not configured" if @cfg.postgres.nil?
            @cfg.postgres.query(q2)
          when "clickhouse"
            raise "clickhouse not configured" if @cfg.clickhouse.nil?
            @cfg.clickhouse.query(q2)
          else
            p = (@cfg.providers || {})[target]
            raise "provider not configured" if p.nil?
            p.query(q2)
          end
        end

        norm = normalize_result(result)
        return not_found if norm.nil? || norm[:row_count].to_i <= 0

        json(200, {
          ok: true,
          target: target,
          query: q2,
          columns: norm[:columns],
          row_count: norm[:row_count],
          rows: norm[:rows],
          results_json: JSON.generate(norm[:rows]),
          timestamp: Time.now.utc.iso8601
        })
      rescue
        not_found
      end
    end

    def parse_db_request(body)
      JSON.parse(body, symbolize_names: true)
    rescue
      { target: "", query: body }
    end

    def normalize_target(t)
      s = t.to_s.strip.downcase
      return "postgres" if s.empty?
      return "postgres" if s == "pg" || s == "postgres"
      return "clickhouse" if s == "ch" || s == "clickhouse"
      s
    end

    def normalize_result(r)
      return nil if r.nil?

      if r.is_a?(Array)
        rows = r.take(@cfg.max_rows)
        cols = rows.first.is_a?(Hash) ? rows.first.keys.map(&:to_s) : []
        return { columns: cols, rows: rows, row_count: rows.length }
      end

      if r.is_a?(Hash) && r.key?(:rows) && r[:rows].is_a?(Array)
        rows = r[:rows].take(@cfg.max_rows)
        cols = if r[:fields].is_a?(Array)
                 r[:fields].map { |f| f.respond_to?(:[]) ? (f[:name] || f["name"]) : f.to_s }.map(&:to_s)
               else
                 rows.first.is_a?(Hash) ? rows.first.keys.map(&:to_s) : []
               end
        return { columns: cols, rows: rows, row_count: rows.length }
      end

      if r.respond_to?(:fields) && r.respond_to?(:each)
        cols = r.fields.map(&:to_s)
        rows = []
        r.each do |row|
          rows << row
          break if rows.length >= @cfg.max_rows
        end
        return { columns: cols, rows: rows, row_count: rows.length }
      end

      if r.is_a?(Hash)
        return { columns: r.keys.map(&:to_s), rows: [r], row_count: 1 }
      end

      nil
    end

    def ping_dep(db)
      return { configured: false } if db.nil?
      with_timeout(@cfg.ping_timeout_ms) { db.ping }
      { configured: true, ok: true }
    rescue => e
      { configured: true, ok: false, error: e.message.to_s }
    end

    def ping_provider(p)
      return { configured: false } if p.nil?
      with_timeout(@cfg.ping_timeout_ms) { p.ping }
      { configured: true, ok: true }
    rescue => e
      { configured: true, ok: false, error: e.message.to_s }
    end

    def with_timeout(ms)
      return yield if ms.to_i <= 0
      ::Timeout.timeout(ms.to_i / 1000.0) { yield }
    end

    def json(status, obj)
      [status, { "Content-Type" => "application/json" }, [JSON.generate(obj)]]
    end

    def not_found
      [404, { "Content-Type" => "application/json" }, [JSON.generate({ ok: false })]]
    end
  end
end
