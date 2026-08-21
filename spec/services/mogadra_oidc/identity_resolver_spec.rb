require 'rails_helper'

RSpec.describe MogadraOidc::IdentityResolver do
  let(:resolver) { described_class.new }
  let(:account) { create(:account) }
  let(:user) { create(:user, email: 'employee@mogadra.com') }
  let(:claims) do
    {
      'iss' => 'https://identity.mogadratravel.com/realms/mogadra',
      'sub' => 'employee-subject',
      'email' => 'Employee@Mogadra.com'
    }
  end

  before { create(:account_user, account: account, user: user) }

  it 'resolves a pre-bound identity without changing the Chatwoot user' do
    identity = MogadraOidcIdentity.create!(
      user: user,
      issuer: claims['iss'],
      subject: claims['sub'],
      email: user.email
    )

    expect(resolver.resolve!(claims)).to eq(user)
    expect(identity.reload.last_authenticated_at).to be_present
  end

  it 'denies an unknown subject when reviewed email binding is disabled' do
    expect { resolver.resolve!(claims) }.to raise_error(described_class::Error, /pre-bound/)
    expect(MogadraOidcIdentity.count).to eq(0)
  end

  it 'denies a pre-bound identity whose Chatwoot account is suspended' do
    MogadraOidcIdentity.create!(user: user, issuer: claims['iss'], subject: claims['sub'], email: user.email)
    account.update!(status: :suspended)

    expect { resolver.resolve!(claims) }.to raise_error(described_class::Error, /no longer matches/)
  end
end
