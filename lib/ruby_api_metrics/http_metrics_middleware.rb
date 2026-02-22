# frozen_string_literal: true

require "prometheus/client"

module RubyApiMetrics
  class HTTPMetricsMiddleware
    DEFAULT_ROUTE_LABEL = ->(env) { env["PATH_INFO"] || "unknown" }

    def initialize(app, service_name:, route_label: DEFAULT_ROUTE_LABEL)
      @app = app
      @service_name = service_name
      @route_label = route_label

      registry = Prometheus::Client.registry
      @duration = registry.histogram(
        :http_request_duration_seconds,
        docstring: "HTTP request duration in seconds",
        labels: %i[service method route status],
        buckets: [0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5, 10]
      )
      @total = registry.counter(
        :http_requests_total,
        docstring: "HTTP requests total",
        labels: %i[service method route status]
      )
    rescue Prometheus::Client::Registry::AlreadyRegisteredError
      registry = Prometheus::Client.registry
      @duration = registry.get(:http_request_duration_seconds)
      @total = registry.get(:http_requests_total)
    end

    def call(env)
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      status, headers, body = @app.call(env)
      finish = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      dur = finish - start

      method = env["REQUEST_METHOD"] || "UNKNOWN"
      route = @route_label.call(env).to_s
      s = status.to_s

      @duration.observe(dur, labels: { service: @service_name, method: method, route: route, status: s })
      @total.increment(labels: { service: @service_name, method: method, route: route, status: s })
      [status, headers, body]
    end
  end
end
