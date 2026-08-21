# frozen_string_literal: true

class PwaMetadataCacheControl
  PATHS = ['/manifest.json', '/sw.js'].freeze
  CACHE_CONTROL = 'no-store, no-cache, must-revalidate'.freeze

  def initialize(app)
    @app = app
  end

  def call(env)
    status, headers, body = @app.call(env)
    headers['Cache-Control'] = CACHE_CONTROL if PATHS.include?(env['PATH_INFO'])
    [status, headers, body]
  end
end
