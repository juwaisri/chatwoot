require 'rails_helper'

RSpec.describe MogadraOidc::SessionRegistry do
  let(:registry) { described_class.new }
  let(:issuer) { 'https://identity.mogadratravel.com/realms/mogadra' }
  let(:user) { create(:user) }

  it 'records and resolves an OIDC session ID without changing the user' do
    registry.record!(claims: { 'iss' => issuer, 'sid' => 'identity-session' }, user: user)

    expect(registry.resolve_user('iss' => issuer, 'sid' => 'identity-session')).to eq(user)
  end

  it 'refuses to rebind an existing session ID to another user' do
    registry.record!(claims: { 'iss' => issuer, 'sid' => 'identity-session' }, user: user)

    expect do
      registry.record!(claims: { 'iss' => issuer, 'sid' => 'identity-session' }, user: create(:user))
    end.to raise_error(described_class::Error, /another user/)
  end

  it 'resolves by the pre-bound subject when the logout token has no session ID' do
    MogadraOidcIdentity.create!(user: user, issuer: issuer, subject: 'employee-subject', email: user.email)

    expect(registry.resolve_user('iss' => issuer, 'sub' => 'employee-subject')).to eq(user)
  end
end
