require 'rails_helper'

RSpec.describe MogadraOidc::Configuration do
  subject(:configuration) { described_class.new }

  it 'is ready only with a complete HTTPS configuration' do
    with_modified_env(
      MOGADRA_OIDC_ENABLED: 'true',
      MOGADRA_OIDC_ISSUER: 'https://identity.mogadratravel.com/realms/mogadra/',
      MOGADRA_OIDC_CLIENT_ID: 'mogadra-chat',
      MOGADRA_OIDC_CLIENT_SECRET: 'test-secret',
      FRONTEND_URL: 'https://chat.mogadratravel.com/'
    ) do
      expect(configuration).to be_ready
      expect(configuration.issuer).to eq('https://identity.mogadratravel.com/realms/mogadra')
      expect(configuration.callback_url).to eq('https://chat.mogadratravel.com/auth/mogadra_oidc/callback')
      expect(configuration.show_local_login?).to be(true)
    end
  end

  it 'rejects an insecure issuer' do
    with_modified_env(MOGADRA_OIDC_ISSUER: 'http://identity.example.com/realms/mogadra') do
      expect { configuration.issuer }.to raise_error(MogadraOidc::Configuration::Error, /HTTPS/)
    end
  end

  it 'allows only local application return paths' do
    expect(configuration.valid_return_path('/app/accounts/1/conversations/2')).to eq('/app/accounts/1/conversations/2')
    expect(configuration.valid_return_path('https://evil.example')).to eq('/app')
    expect(configuration.valid_return_path('//evil.example/app')).to eq('/app')
    expect(configuration.valid_return_path('/app\\evil')).to eq('/app')
  end
end
