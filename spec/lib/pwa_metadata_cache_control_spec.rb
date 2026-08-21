require 'spec_helper'
require 'rack/mock'
require_relative '../../lib/pwa_metadata_cache_control'

RSpec.describe PwaMetadataCacheControl do
  let(:static_cache_control) { 'public, max-age=31556952' }
  let(:app) do
    lambda do |_env|
      [200, { 'Cache-Control' => static_cache_control }, ['body']]
    end
  end
  let(:middleware) { described_class.new(app) }

  it 'prevents the manifest and service worker from being cached' do
    ['/manifest.json', '/sw.js'].each do |path|
      _status, headers, _body = middleware.call(Rack::MockRequest.env_for(path))

      expect(headers['Cache-Control']).to eq('no-store, no-cache, must-revalidate')
    end
  end

  it 'leaves similarly named and static asset cache headers unchanged' do
    ['/manifest.json.backup', '/assets/manifest.json', '/sw.js.map', '/assets/application-abc123.js'].each do |path|
      _status, headers, _body = middleware.call(Rack::MockRequest.env_for(path))

      expect(headers['Cache-Control']).to eq(static_cache_control)
    end
  end

  it 'uses the exact request path even when PWA metadata has a query string' do
    _status, headers, _body = middleware.call(Rack::MockRequest.env_for('/sw.js?version=2'))

    expect(headers['Cache-Control']).to eq('no-store, no-cache, must-revalidate')
  end
end
