# frozen_string_literal: true

require_relative "lib/ruby_api_metrics/version"

Gem::Specification.new do |spec|
  spec.name          = "ruby-api-metrics"
  spec.version       = RubyApiMetrics::VERSION
  spec.authors       = ["api-essentials"]
  spec.email         = ["dev@api-essentials.local"]

  spec.summary       = "Prometheus metrics, health, build info, and secure DB diagnostics under /aem for Rack apps."
  spec.description   = "A small, importable Ruby library that registers Prometheus metrics, health/readiness, build info, and a secure DB diagnostics endpoint under /aem."
  spec.homepage      = "https://github.com/api-essentials/ruby-api-metrics"
  spec.license       = "MIT"
  spec.required_ruby_version = ">= 3.0"

  spec.files = Dir.chdir(__dir__) do
    Dir["lib/**/*", "README.md", "LICENSE"]
  end

  spec.require_paths = ["lib"]

  spec.add_dependency "rack", ">= 2.2"
  spec.add_dependency "prometheus-client", ">= 4.0"
end
