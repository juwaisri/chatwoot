require 'rails_helper'

RSpec.describe 'Mogadra Chat-AI owner-shadow exact identity API', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:reader_agent_bot) { create(:agent_bot, account: account) }
  let(:writer_agent_bot) { create(:agent_bot, account: account) }
  let(:contact) do
    create(
      :contact,
      account: account,
      phone_number: '+96550000000',
      name: 'Must Not Be Returned',
      email: 'must-not-be-returned@example.test'
    )
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, status: :open) }
  let(:path) do
    "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/mogadra_ai_owner_shadow_identity"
  end
  let(:query) { URI.encode_www_form(mode: 'identity', inbox_id: inbox.id, contact_id: contact.id) }
  let(:headers) { { api_access_token: reader_agent_bot.access_token.token, Accept: 'application/json' } }
  let(:environment) do
    {
      'MOGADRA_AI_BURST_CONTENT_ENABLED' => 'true',
      'MOGADRA_AI_BURST_CONTENT_ACCOUNT_ID' => account.id.to_s,
      'MOGADRA_AI_BURST_CONTENT_INBOX_ID' => inbox.id.to_s,
      'MOGADRA_AI_BURST_CONTENT_READER_AGENT_BOT_ID' => reader_agent_bot.id.to_s,
      'MOGADRA_AI_OWNER_SHADOW_CONTACT_ID' => contact.id.to_s,
      'MOGADRA_AI_OWNER_SHADOW_CONVERSATION_ID' => conversation.display_id.to_s,
      'MOGADRA_AI_OWNERSHIP_MIRROR_ENABLED' => 'false',
      'MOGADRA_AI_OWNERSHIP_AGENT_BOT_ID' => writer_agent_bot.id.to_s
    }
  end

  before do
    conversation
    clear_enqueued_jobs
    clear_performed_jobs
  end

  after do
    clear_enqueued_jobs
    clear_performed_jobs
  end

  it 'returns the exact identity envelope with no customer or conversation mutation', :aggregate_failures do
    conversation_before = conversation.reload.attributes
    contact_before = contact.reload.attributes
    message_count_before = Message.count

    with_modified_env(environment) { get "#{path}?#{query}", headers: headers }

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq('application/json')
    expect(response.headers['Cache-Control']).to eq('no-store')
    expect(response.parsed_body).to eq(
      'capability_version' => 'mogadra_ai_owner_shadow_identity_v1',
      'read_contract' => 'EXACT_OWNER_SHADOW_CONTACT_IDENTITY_ONLY',
      'account_id' => account.id,
      'inbox_id' => inbox.id,
      'conversation_id' => conversation.display_id,
      'contact_id' => contact.id,
      'verified_phone_e164' => '+96550000000'
    )
    expect(response.body).not_to include(contact.name, contact.email)
    expect(conversation.reload.attributes).to eq(conversation_before)
    expect(contact.reload.attributes).to eq(contact_before)
    expect(Message.count).to eq(message_count_before)
    expect(enqueued_jobs).to be_empty
    expect(performed_jobs).to be_empty
  end

  it 'allows only the exact burst-reader token and keeps it fenced from generic and write APIs' do
    other_bot = create(:agent_bot, account: account)
    user = create(:user, account: account)
    generic_conversation = "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}"
    generic_messages = "#{generic_conversation}/messages"
    assignments = "#{generic_conversation}/assignments"
    labels = "#{generic_conversation}/labels"
    conversation_before = conversation.reload.attributes
    message_count_before = Message.count

    with_modified_env(environment) do
      [writer_agent_bot, other_bot, user].each do |actor|
        get "#{path}?#{query}", headers: { api_access_token: actor.access_token.token, Accept: 'application/json' }
        expect(response).to have_http_status(:unauthorized), actor.class.name
      end

      get generic_conversation, headers: headers
      expect(response).to have_http_status(:unauthorized)
      post generic_messages, params: { content: 'must not exist' }, headers: headers, as: :json
      expect(response).to have_http_status(:unauthorized)
      post assignments, params: { assignee_id: user.id }, headers: headers, as: :json
      expect(response).to have_http_status(:unauthorized)
      post labels, params: { labels: ['must-not-exist'] }, headers: headers, as: :json
      expect(response).to have_http_status(:unauthorized)
    end

    expect(conversation.reload.attributes).to eq(conversation_before)
    expect(Message.count).to eq(message_count_before)
  end

  it 'fails closed for an unconfigured exact scope and rejects other contacts and conversations' do
    other_contact = create(:contact, account: account, phone_number: '+96551111111')
    other_conversation = create(:conversation, account: account, inbox: inbox, contact: contact)

    [
      environment.except('MOGADRA_AI_OWNER_SHADOW_CONTACT_ID'),
      environment.except('MOGADRA_AI_OWNER_SHADOW_CONVERSATION_ID')
    ].each do |invalid_environment|
      with_modified_env(invalid_environment) { get "#{path}?#{query}", headers: headers }
      expect(response).to have_http_status(:service_unavailable)
      expect(response.parsed_body).to eq('error' => 'mogadra_ai_owner_shadow_identity_unready')
    end

    with_modified_env(environment) do
      wrong_contact_query = URI.encode_www_form(mode: 'identity', inbox_id: inbox.id, contact_id: other_contact.id)
      get "#{path}?#{wrong_contact_query}", headers: headers
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'owner_shadow_identity_scope_invalid')

      other_path = "/api/v1/accounts/#{account.id}/conversations/#{other_conversation.display_id}" \
                   '/mogadra_ai_owner_shadow_identity'
      get "#{other_path}?#{query}", headers: headers
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'owner_shadow_identity_scope_invalid')
    end
  end

  it 'does not echo a missing or invalid phone in the error response' do
    contact.update_columns(phone_number: nil) # rubocop:disable Rails/SkipsModelValidations
    with_modified_env(environment) { get "#{path}?#{query}", headers: headers }
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to eq('error' => 'owner_shadow_identity_phone_missing')

    contact.update_columns(phone_number: 'sensitive-invalid-value') # rubocop:disable Rails/SkipsModelValidations
    with_modified_env(environment) { get "#{path}?#{query}", headers: headers }
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to eq('error' => 'owner_shadow_identity_phone_invalid')
    expect(response.body).not_to include('sensitive-invalid-value')
  end
end
