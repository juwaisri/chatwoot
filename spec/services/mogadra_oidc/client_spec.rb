require 'rails_helper'

RSpec.describe MogadraOidc::Client do
  let(:configuration) do
    instance_double(
      MogadraOidc::Configuration,
      client_id: 'mogadra-chat',
      client_secret: 'client-secret',
      callback_url: 'https://chat.mogadratravel.com/auth/mogadra_oidc/callback',
      authorization_endpoint: 'https://identity.mogadratravel.com/realms/mogadra/protocol/openid-connect/auth',
      token_endpoint: 'https://identity.mogadratravel.com/realms/mogadra/protocol/openid-connect/token'
    )
  end
  let(:client) { described_class.new(configuration: configuration) }

  it 'builds an authorization-code request with nonce and PKCE S256' do
    uri = URI.parse(client.authorization_url(state: 'state', nonce: 'nonce', code_challenge: 'challenge'))
    query = Rack::Utils.parse_query(uri.query)

    expect(query).to include(
      'client_id' => 'mogadra-chat',
      'redirect_uri' => configuration.callback_url,
      'response_type' => 'code',
      'scope' => 'openid email profile',
      'state' => 'state',
      'nonce' => 'nonce',
      'code_challenge' => 'challenge',
      'code_challenge_method' => 'S256'
    )
  end

  it 'exchanges the code with the matching verifier and confidential client' do
    request = stub_request(:post, configuration.token_endpoint).with(
      body: hash_including(
        'grant_type' => 'authorization_code',
        'client_id' => 'mogadra-chat',
        'client_secret' => 'client-secret',
        'redirect_uri' => configuration.callback_url,
        'code' => 'single-use-code',
        'code_verifier' => 'verifier'
      )
    ).to_return(status: 200, body: { id_token: 'signed-id-token' }.to_json)

    expect(client.exchange_code(code: 'single-use-code', code_verifier: 'verifier')).to include('id_token' => 'signed-id-token')
    expect(request).to have_been_requested.once
  end
end
