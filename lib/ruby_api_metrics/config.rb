# frozen_string_literal: true

module RubyApiMetrics
  class Config
    attr_accessor :service_name, :version, :commit, :build_time, :base_path,
                  :postgres, :clickhouse, :providers, :allow_db_query,
                  :max_rows, :ping_timeout_ms, :query_timeout_ms

    def initialize(
      service_name:,
      version: "",
      commit: "",
      build_time: "",
      base_path: "/aem",
      postgres: nil,
      clickhouse: nil,
      providers: {},
      allow_db_query: false,
      max_rows: 200,
      ping_timeout_ms: 1000,
      query_timeout_ms: 5000
    )
      @service_name = service_name
      @version = version
      @commit = commit
      @build_time = build_time
      @base_path = (base_path || "/aem").sub(%r{/+$}, "")
      @base_path = "/aem" if @base_path.empty?

      @postgres = postgres
      @clickhouse = clickhouse
      @providers = providers || {}
      @allow_db_query = !!allow_db_query

      @max_rows = max_rows
      @ping_timeout_ms = ping_timeout_ms
      @query_timeout_ms = query_timeout_ms
    end
  end
end
