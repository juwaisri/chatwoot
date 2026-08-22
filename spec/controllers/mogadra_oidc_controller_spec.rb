require 'rails_helper'

RSpec.describe MogadraOidcController, type: :request do
  let(:issuer) { 'https://identity.mogadratravel.com/realms/mogadra' }
  let(:configuration) do
    instance_double(
      MogadraOidc::Configuration,
      ready?: true,
      issuer: issuer,
      client_id: 'mogadra-chat',
      client_secret: 'test-secret',
      callback_url: 'https://chat.mogadratravel.com/auth/mogadra_oidc/callback',
      authorization_endpoint: "#{issuer}/protocol/openid-connect/auth",
      token_endpoint: "#{issuer}/protocol/openid-connect/token",
      jwks_uri: "#{issuer}/protocol/openid-connect/certs",
      end_session_endpoint: "#{issuer}/protocol/openid-connect/logout",
      frontend_url: 'https://chat.mogadratravel.com',
      valid_return_path: '/app'
    )
  end
  let(:client) { instance_double(MogadraOidc::Client) }
  let(:token_verifier) { instance_double(MogadraOidc::TokenVerifier) }
  let(:identity_resolver) { instance_double(MogadraOidc::IdentityResolver) }
  let(:user) { create(:user, email: 'employee@mogadra.com') }
  let(:claims) do
    {
      'iss' => issuer,
      'sub' => 'employee-subject',
      'email' => user.email,
      'email_verified' => true
    }
  end

  before do
    allow(MogadraOidc::Configuration).to receive(:new).and_return(configuration)
    allow(MogadraOidc::Client).to receive(:new).with(configuration: configuration).and_return(client)
    allow(MogadraOidc::TokenVerifier).to receive(:new).with(configuration: configuration).and_return(token_verifier)
    allow(MogadraOidc::IdentityResolver).to receive(:new).and_return(identity_resolver)
    allow(configuration).to receive(:valid_return_path) { |value| value.to_s.start_with?('/app') ? value : '/app' }
  end

  it 'starts an authorization-code flow with state, nonce, and PKCE' do
    allow(client).to receive(:authorization_url).and_return('https://identity.mogadratravel.com/authorize')

    get '/auth/mogadra_oidc'

    expect(response).to redirect_to('https://identity.mogadratravel.com/authorize')
    expect(session[:mogadra_oidc_flow]).to include('state', 'nonce', 'verifier', 'started_at')
    expect(client).to have_received(:authorization_url).with(
      state: session[:mogadra_oidc_flow]['state'],
      nonce: session[:mogadra_oidc_flow]['nonce'],
      code_challenge: be_present
    )
  end

  it 'exchanges a valid callback and hands off only to the existing Chatwoot user without a URL bearer' do
    allow(client).to receive(:authorization_url).and_return('https://identity.mogadratravel.com/authorize')
    allow(client).to receive(:exchange_code).and_return('id_token' => 'signed-id-token')
    allow(token_verifier).to receive(:verify_login!).and_return(claims)
    allow(identity_resolver).to receive(:resolve!).with(claims).and_return(user)

    get '/auth/mogadra_oidc'
    flow = session[:mogadra_oidc_flow]
    get '/auth/mogadra_oidc/callback', params: { state: flow['state'], code: 'single-use-code' }

    expect(response).to redirect_to(%r{\Ahttps://chat\.mogadratravel\.com/app/login\?})
    expect(response.location).to include('mogadra_oidc=complete')
    expect(response.location).not_to include('email=')
    expect(response.location).not_to include('sso_auth_token=')
    expect(session[:mogadra_oidc_handoff]).to include('user_id' => user.id, 'sso_auth_token' => be_present)
    expect(user.valid_sso_auth_token?(session[:mogadra_oidc_handoff]['sso_auth_token'])).to be(true)
    expect(session[:mogadra_oidc_flow]).to be_nil
  end

  it 'denies a callback with the wrong state before exchanging a code' do
    allow(client).to receive(:authorization_url).and_return('https://identity.mogadratravel.com/authorize')
    allow(client).to receive(:exchange_code)

    get '/auth/mogadra_oidc'
    get '/auth/mogadra_oidc/callback', params: { state: 'wrong-state', code: 'code' }

    expect(response).to redirect_to('https://chat.mogadratravel.com/app/login?error=mogadra-sso-failed')
    expect(client).not_to have_received(:exchange_code)
  end

  it 'redirects local logout to the central identity session endpoint' do
    get '/auth/mogadra_oidc/logout'

    expect(response).to redirect_to(
      "#{issuer}/protocol/openid-connect/logout?client_id=mogadra-chat&" \
      'post_logout_redirect_uri=https%3A%2F%2Fchat.mogadratravel.com%2Fapp%2Flogin'
    )
  end

  it 'revokes all Chatwoot sessions after a valid back-channel logout' do
    create(:account_user, account: create(:account), user: user)
    MogadraOidcIdentity.create!(user: user, issuer: issuer, subject: claims['sub'], email: user.email)
    user.tokens = { 'client-id' => { 'token' => 'digest', 'expiry' => 1.hour.from_now.to_i } }
    user.save!
    allow(token_verifier).to receive(:verify_backchannel_logout!).and_return(claims)

    post '/auth/mogadra_oidc/backchannel_logout', params: { logout_token: 'signed-logout-token' }

    expect(response).to have_http_status(:no_content)
    expect(user.reload.tokens).to be_empty
  end
end
