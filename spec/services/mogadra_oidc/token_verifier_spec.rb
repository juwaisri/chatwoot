require 'rails_helper'

RSpec.describe MogadraOidc::TokenVerifier do
  let(:issuer) { 'https://identity.mogadratravel.com/realms/mogadra' }
  let(:client_id) { 'mogadra-chat' }
  let(:configuration) { instance_double(MogadraOidc::Configuration, issuer: issuer, client_id: client_id) }
  let(:verifier) { described_class.new(configuration: configuration) }
  let(:rsa_key) { OpenSSL::PKey::RSA.generate(2048) }
  let(:jwk) { JWT::JWK.new(rsa_key, 'test-key') }
  let(:now) { Time.current.to_i }
  let(:claims) do
    {
      'iss' => issuer,
      'aud' => client_id,
      'sub' => 'employee-subject',
      'email' => 'employee@mogadra.com',
      'email_verified' => true,
      'nonce' => 'expected-nonce',
      'iat' => now,
      'exp' => now + 300
    }
  end

  before do
    allow(verifier).to receive(:jwks).and_return('keys' => [jwk.export.transform_keys(&:to_s)])
  end

  it 'accepts a correctly signed login ID token' do
    token = JWT.encode(claims, rsa_key, 'RS256', kid: 'test-key')
    expect(verifier.verify_login!(token, expected_nonce: 'expected-nonce')).to include('sub' => 'employee-subject')
  end

  it 'rejects a nonce mismatch' do
    token = JWT.encode(claims, rsa_key, 'RS256', kid: 'test-key')
    expect { verifier.verify_login!(token, expected_nonce: 'wrong') }.to raise_error(described_class::Error, /nonce/)
  end

  it 'rejects an unverified email' do
    token = JWT.encode(claims.merge('email_verified' => false), rsa_key, 'RS256', kid: 'test-key')
    expect { verifier.verify_login!(token, expected_nonce: 'expected-nonce') }.to raise_error(described_class::Error, /not verified/)
  end

  it 'accepts a valid back-channel logout token' do
    logout_claims = claims.except('nonce', 'email', 'email_verified', 'exp').merge(
      'events' => { described_class::BACKCHANNEL_LOGOUT_EVENT => {} },
      'jti' => SecureRandom.uuid
    )
    token = JWT.encode(logout_claims, rsa_key, 'RS256', kid: 'test-key')

    expect(verifier.verify_backchannel_logout!(token)).to include('sub' => 'employee-subject')
  end

  it 'accepts a session-only back-channel logout token' do
    logout_claims = claims.except('sub', 'nonce', 'email', 'email_verified', 'exp').merge(
      'sid' => 'identity-session',
      'events' => { described_class::BACKCHANNEL_LOGOUT_EVENT => {} },
      'jti' => SecureRandom.uuid
    )
    token = JWT.encode(logout_claims, rsa_key, 'RS256', kid: 'test-key')

    expect(verifier.verify_backchannel_logout!(token)).to include('sid' => 'identity-session')
  end

  it 'rejects replay of a back-channel logout token' do
    logout_claims = claims.except('nonce', 'email', 'email_verified', 'exp').merge(
      'events' => { described_class::BACKCHANNEL_LOGOUT_EVENT => {} },
      'jti' => SecureRandom.uuid
    )
    token = JWT.encode(logout_claims, rsa_key, 'RS256', kid: 'test-key')

    verifier.verify_backchannel_logout!(token)
    expect { verifier.verify_backchannel_logout!(token) }.to raise_error(described_class::Error, /already used/)
  end
end
