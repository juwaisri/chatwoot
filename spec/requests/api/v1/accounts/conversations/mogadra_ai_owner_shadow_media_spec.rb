require 'rails_helper'

RSpec.describe 'Mogadra Chat-AI owner-shadow exact media API', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:reader_agent_bot) { create(:agent_bot, account: account) }
  let(:writer_agent_bot) { create(:agent_bot, account: account) }
  let(:contact) { create(:contact, account: account, name: 'Synthetic Media Contact') }
  let(:conversation) do
    create(:conversation, account: account, inbox: inbox, contact: contact, status: :open)
  end
  let(:message) do
    create(
      :message,
      :with_attachment,
      account: account,
      inbox: inbox,
      conversation: conversation,
      sender: contact,
      content: ''
    )
  end
  let(:path) do
    "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/mogadra_ai_owner_shadow_media"
  end
  let(:headers) { { api_access_token: reader_agent_bot.access_token.token, Accept: 'application/json' } }
  let(:environment) do
    {
      'FRONTEND_URL' => 'https://chat.example.test',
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

  it 'returns the strict adapter envelope for one exact blank-text media message without writes', :aggregate_failures do
    message.attachments.first.file.blob.update!(filename: 'customer-sensitive-name.png')
    reference = "chatwoot:message:#{message.id}:attachment:1"
    clear_enqueued_jobs
    clear_performed_jobs
    query = URI.encode_www_form(
      inbox_id: inbox.id,
      contact_id: contact.id,
      message_ids: message.id,
      attachment_refs: reference
    )
    conversation_before = conversation.reload.attributes
    message_count_before = Message.count
    attachment_count_before = Attachment.count

    with_modified_env(environment) { get "#{path}?#{query}", headers: headers }

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq('application/json')
    expect(response.headers['Cache-Control']).to eq('no-store')
    expect(response.parsed_body.keys).to contain_exactly(
      'capability_version', 'read_contract', 'account_id', 'inbox_id', 'conversation_id', 'contact_id', 'attachments'
    )
    expect(response.parsed_body).to include(
      'capability_version' => 'mogadra_ai_owner_shadow_media_v1',
      'read_contract' => 'EXACT_OWNER_SHADOW_ATTACHMENTS_ONLY',
      'account_id' => account.id,
      'inbox_id' => inbox.id,
      'conversation_id' => conversation.display_id,
      'contact_id' => contact.id
    )
    expect(response.parsed_body.fetch('attachments')).to contain_exactly(
      {
        'attachment_ref' => reference,
        'attachment_id' => message.attachments.first.id,
        'message_id' => message.id,
        'ordinal' => 1,
        'file_type' => 'image',
        'content_type' => 'image/png',
        'data_url' => a_string_matching(%r{\Ahttps://chat\.example\.test/rails/active_storage/blobs/redirect/}),
        'file_size' => message.attachments.first.file.byte_size
      }
    )
    expect(response.parsed_body).not_to have_key('messages')
    expect(response.parsed_body.fetch('attachments').first.keys).not_to include('content', 'sender', 'source_id', 'raw_blob')
    expect(response.body).not_to include(contact.name)
    expect(response.body).not_to include('customer-sensitive-name.png')
    expect(Message.count).to eq(message_count_before)
    expect(Attachment.count).to eq(attachment_count_before)
    expect(conversation.reload.attributes).to eq(conversation_before)
    expect(enqueued_jobs).to be_empty
    expect(performed_jobs).to be_empty
  end

  it 'provides a content-free capability bound to the exact contact' do
    query = URI.encode_www_form(mode: 'capability', inbox_id: inbox.id, contact_id: contact.id)

    with_modified_env(environment) { get "#{path}?#{query}", headers: headers }

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include(
      'capability_version' => 'mogadra_ai_owner_shadow_media_v1',
      'ready' => true,
      'account_id' => account.id,
      'inbox_id' => inbox.id,
      'conversation_id' => conversation.display_id,
      'contact_id' => contact.id,
      'read_contract' => 'EXACT_OWNER_SHADOW_ATTACHMENTS_ONLY',
      'max_message_count' => 32,
      'max_attachment_count' => 8,
      'max_attachment_bytes' => 25_000_000,
      'max_response_bytes' => 65_536
    )
    expect(response.body).not_to include('attachments', 'messages', 'content')
  end

  it 'reuses only the exact burst-reader token and denies writer, user and unrelated bots' do
    reference = "chatwoot:message:#{message.id}:attachment:1"
    query = URI.encode_www_form(
      inbox_id: inbox.id,
      contact_id: contact.id,
      message_ids: message.id,
      attachment_refs: reference
    )
    other_bot = create(:agent_bot, account: account)
    user = create(:user, account: account)

    with_modified_env(environment) do
      [writer_agent_bot, other_bot, user].each do |actor|
        get "#{path}?#{query}", headers: { api_access_token: actor.access_token.token, Accept: 'application/json' }
        expect(response).to have_http_status(:unauthorized), actor.class.name
      end

      get "#{path}?#{query}", headers: headers
    end
    expect(response).to have_http_status(:ok)
  end

  it 'keeps the reader token fenced from generic history and every write API' do
    generic_messages = "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages"
    assignments = "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/assignments"
    labels = "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/labels"
    message_count_before = Message.count
    conversation_before = conversation.reload.attributes

    with_modified_env(environment) do
      get generic_messages, headers: headers
      expect(response).to have_http_status(:unauthorized)

      post generic_messages, params: { content: 'must not exist' }, headers: headers, as: :json
      expect(response).to have_http_status(:unauthorized)

      post assignments, params: { assignee_id: create(:user, account: account).id }, headers: headers, as: :json
      expect(response).to have_http_status(:unauthorized)

      post labels, params: { labels: ['must-not-exist'] }, headers: headers, as: :json
      expect(response).to have_http_status(:unauthorized)
    end

    expect(Message.count).to eq(message_count_before)
    expect(conversation.reload.attributes).to eq(conversation_before)
  end

  it 'fails unready when disabled, exact scope is missing, the reader collides with the writer, or the frontend origin is unsafe' do
    capability_query = URI.encode_www_form(mode: 'capability', inbox_id: inbox.id, contact_id: contact.id)

    [
      environment.merge('MOGADRA_AI_BURST_CONTENT_ENABLED' => 'false'),
      environment.except('MOGADRA_AI_OWNER_SHADOW_CONTACT_ID'),
      environment.except('MOGADRA_AI_OWNER_SHADOW_CONVERSATION_ID'),
      environment.merge('MOGADRA_AI_OWNERSHIP_AGENT_BOT_ID' => reader_agent_bot.id.to_s),
      environment.merge('FRONTEND_URL' => 'http://chat.example.test')
    ].each do |invalid_environment|
      with_modified_env(invalid_environment) { get "#{path}?#{capability_query}", headers: headers }
      expect(response).to have_http_status(:service_unavailable)
      expect(response.parsed_body).to eq('error' => 'mogadra_ai_owner_shadow_media_unready')
    end
  end

  it 'rejects cross-account, cross-inbox and wrong-contact route scopes before returning metadata' do
    other_account = create(:account)
    other_account_inbox = create(:inbox, account: other_account)
    other_account_contact = create(:contact, account: other_account)
    other_account_conversation = create(
      :conversation,
      account: other_account,
      inbox: other_account_inbox,
      contact: other_account_contact
    )
    other_inbox = create(:inbox, account: account)
    other_inbox_conversation = create(:conversation, account: account, inbox: other_inbox, contact: contact)
    other_contact = create(:contact, account: account)

    with_modified_env(environment) do
      get "/api/v1/accounts/#{other_account.id}/conversations/#{other_account_conversation.display_id}" \
          "/mogadra_ai_owner_shadow_media?#{URI.encode_www_form(mode: 'capability',
                                                                inbox_id: other_account_inbox.id,
                                                                contact_id: other_account_contact.id)}",
          headers: headers
      expect(response).to have_http_status(:unauthorized)

      get "/api/v1/accounts/#{account.id}/conversations/#{other_inbox_conversation.display_id}" \
          "/mogadra_ai_owner_shadow_media?#{URI.encode_www_form(mode: 'capability',
                                                                inbox_id: other_inbox.id,
                                                                contact_id: contact.id)}",
          headers: headers
      expect(response).to have_http_status(:unauthorized)

      get "#{path}?#{URI.encode_www_form(mode: 'capability', inbox_id: inbox.id, contact_id: other_contact.id)}",
          headers: headers
    end
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to eq('error' => 'owner_shadow_media_scope_invalid')
  end

  it 'rejects cross-message, outgoing, private and missing members' do
    other_conversation = create(:conversation, account: account, inbox: inbox, contact: contact)
    cross_message = create(
      :message,
      :with_attachment,
      account: account,
      inbox: inbox,
      conversation: other_conversation,
      sender: contact
    )
    outgoing = create(
      :message,
      :with_attachment,
      account: account,
      inbox: inbox,
      conversation: conversation,
      sender: create(:user, account: account),
      message_type: :outgoing
    )
    private_message = create(
      :message,
      :with_attachment,
      account: account,
      inbox: inbox,
      conversation: conversation,
      sender: contact,
      private: true
    )
    missing_id = Message.maximum(:id) + 100_000
    queries = [
      URI.encode_www_form(inbox_id: inbox.id, contact_id: contact.id, message_ids: cross_message.id,
                          attachment_refs: "chatwoot:message:#{cross_message.id}:attachment:1"),
      URI.encode_www_form(inbox_id: inbox.id, contact_id: contact.id, message_ids: outgoing.id,
                          attachment_refs: "chatwoot:message:#{outgoing.id}:attachment:1"),
      URI.encode_www_form(inbox_id: inbox.id, contact_id: contact.id, message_ids: private_message.id,
                          attachment_refs: "chatwoot:message:#{private_message.id}:attachment:1"),
      URI.encode_www_form(inbox_id: inbox.id, contact_id: contact.id, message_ids: missing_id,
                          attachment_refs: "chatwoot:message:#{missing_id}:attachment:1")
    ]

    with_modified_env(environment) do
      queries.each do |query|
        get "#{path}?#{query}", headers: headers
        expect([404, 422]).to include(response.status), query
        expect(response.parsed_body.keys).to eq(['error'])
      end
    end
  end
end
