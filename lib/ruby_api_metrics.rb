# frozen_string_literal: true

require_relative "ruby_api_metrics/version"
require_relative "ruby_api_metrics/config"
require_relative "ruby_api_metrics/http_metrics_middleware"
require_relative "ruby_api_metrics/sql_guard"
require_relative "ruby_api_metrics/app"

module RubyApiMetrics
  def self.mount(app, cfg)
    diag = RubyApiMetrics::App.new(cfg)
    base = cfg.base_path

    lambda do |env|
      path = env["PATH_INFO"].to_s
      if path == base || path.start_with?(base + "/")
        diag.call(env)
      else
        app.call(env)
      end
    end
  end
end
