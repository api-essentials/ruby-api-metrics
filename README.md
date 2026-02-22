# ruby-api-metrics

A small, importable Ruby library that registers **Prometheus metrics**, **health/readiness**, **build info**, and a secure **DB diagnostics** endpoint under:

`/aem/...`

Designed to be embedded into **Rack**-based APIs (Rails, Sinatra, Grape, etc.) while remaining lightweight and extensible across services.

## Endpoints (mounted under `/aem`)

- `GET  /aem/metrics` — Prometheus scrape endpoint (text format)
- `GET  /aem/health` — summarized health (live + ready)
- `GET  /aem/health/live` — liveness (process is running)
- `GET  /aem/health/ready` — readiness (DB pings + provider pings)
- `GET  /aem/buildinfo` — version/commit/build time + service name
- `POST /aem/db` — connectivity check (empty body) OR secure query execution (guarded)
- `GET  /aem/` — index of available routes

## Install

Add to your Gemfile (after publishing) or locally:

```ruby
gem "ruby-api-metrics", path: "../ruby-api-metrics"
```

Or via git:

```ruby
gem "ruby-api-metrics", git: "https://github.com/api-essentials/ruby-api-metrics", tag: "v2.0.8"
```

## Quick start (Rack)

```ruby
require "rack"
require "ruby_api_metrics"

app = Rack::Builder.new do
  use RubyApiMetrics::HTTPMetricsMiddleware, service_name: "service-name"
  run ->(_env) { [200, {"Content-Type"=>"application/json"}, ['{"ok":true}']] }
end

cfg = RubyApiMetrics::Config.new(
  service_name: "service-name",
  version: ENV["APP_VERSION"] || "dev",
  commit: ENV["GIT_SHA"] || "",
  build_time: ENV["BUILD_TIME"] || "",
  allow_db_query: false, # SAFE DEFAULT
  postgres: nil,
  clickhouse: nil,
  providers: {}
)

wrapped = RubyApiMetrics.mount(app, cfg)
Rack::Handler::WEBrick.run(wrapped, Port: 8080)
```

## DB endpoint behaviour

### Connectivity check (empty body)

`POST /aem/db` with empty body returns connectivity for postgres/clickhouse/providers.

### Query execution (requires allow_db_query=true AND `aem:` prefix)

All queries must start with `aem:` (case-insensitive). The prefix is stripped before validation/execution.

Example:

```json
{ "target": "postgres", "query": "aem:SELECT now()" }
```

If `allow_db_query=false` and a payload is supplied, the endpoint returns **404**.

### Read-only enforcement

Only read-only statements are allowed (SELECT/WITH/SHOW/DESCRIBE/DESC/EXPLAIN). Mutating or multi-statement queries return **404**.

### 404 on empty or error

If a query errors, returns empty rows, or a provider returns empty result, the endpoint returns **404**.

## Provider interface

Providers are addressed via `{ "target": "<providerName>" }` and must implement:

- `ping` (raise on failure)
- `query(sql)` (return JSON-serializable result, typically Array of Hash)

## Security notes

- `POST /aem/db` is powerful and intended for internal operational use.
- Protect via internal network, auth middleware, or admin JWT.
- Do not expose query execution publicly.
