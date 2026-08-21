require 'rails_helper'

RSpec.describe DeviseOverrides::PasswordsController, type: :controller do
  include Devise::Test::ControllerHelpers

  let(:user) { create(:user, password: 'Original@123456') }
  let(:configuration) do
    instance_double(MogadraOidc::Configuration, ready?: true, enforce_local_login?: true)
  end

  before do
    request.env['devise.mapping'] = Devise.mappings[:user]
    allow(MogadraOidc::Configuration).to receive(:new).and_return(configuration)
    MogadraOidcIdentity.create!(
      user: user,
      issuer: 'https://identity.mogadratravel.com/realms/mogadra',
      subject: 'employee-subject',
      email: user.email
    )
  end

  it 'does not issue a Chatwoot reset token for an OIDC-bound user' do
    post :create, params: { email: user.email }

    expect(response).to have_http_status(:success)
    expect(response.parsed_body['message']).to include('Mogadra Identity')
    expect(user.reload.reset_password_token).to be_nil
  end

  it 'does not accept a previously issued local reset token after enforcement' do
    raw_token, token_digest = Devise.token_generator.generate(User, :reset_password_token)
    user.update!(reset_password_token: token_digest, reset_password_sent_at: Time.current)

    put :update, params: {
      reset_password_token: raw_token,
      password: 'Replacement@123456',
      password_confirmation: 'Replacement@123456'
    }

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to include('Mogadra Identity')
    expect(user.reload.valid_password?('Original@123456')).to be(true)
  end
end
