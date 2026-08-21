require 'rails_helper'

RSpec.describe MogadraOidc::PasswordPolicy do
  let(:configuration) do
    instance_double(
      MogadraOidc::Configuration,
      ready?: ready,
      enforce_local_login?: enforce_local_login
    )
  end
  let(:ready) { true }
  let(:enforce_local_login) { true }
  let(:user) { create(:user, email: 'employee@mogadra.com') }

  before do
    MogadraOidcIdentity.create!(
      user: user,
      issuer: 'https://identity.mogadratravel.com/realms/mogadra',
      subject: 'employee-subject',
      email: user.email
    )
  end

  it 'blocks password authentication for a bound user' do
    expect(described_class.blocked?(email: user.email, configuration: configuration)).to be(true)
  end

  it 'allows the one-time Chatwoot handoff token' do
    expect(described_class.blocked?(email: user.email, sso_authenticated: true, configuration: configuration)).to be(false)
  end

  it 'does not trust an unverified SSO token parameter' do
    expect(described_class.blocked?(email: user.email, sso_authenticated: false, configuration: configuration)).to be(true)
  end

  it 'allows rollback when enforcement is disabled' do
    allow(configuration).to receive(:enforce_local_login?).and_return(false)
    expect(described_class.blocked?(email: user.email, configuration: configuration)).to be(false)
  end
end
