require 'rails_helper'

RSpec.describe 'Mogadra Chat-AI exact burst content API', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:reader_agent_bot) { create(:agent_bot, account: account) }
  let(:writer_agent_bot) { create(:agent_bot, account: account) }
  let(:contact) { create(:contact, account: account, name: 'Sensitive Contact', email: 'sensitive@example.test') }
  let(:conversation) do
    create(:conversation, account: account, inbox: inbox, contact: contact, status: :open)
  end
  let(:path) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/mogadra_ai_burst_content" }
  let(:headers) { { api_access_token: reader_agent_bot.access_token.token, Accept: 'application/json' } }
  let(:environment) do
    {
      'MOGADRA_AI_BURST_CONTENT_ENABLED' => 'true',
      'MOGADRA_AI_BURST_CONTENT_ACCOUNT_ID' => account.id.to_s,
      'MOGADRA_AI_BURST_CONTENT_INBOX_ID' => inbox.id.to_s,
      'MOGADRA_AI_BURST_CONTENT_READER_AGENT_BOT_ID' => reader_agent_bot.id.to_s,
      'MOGADRA_AI_OWNERSHIP_MIRROR_ENABLED' => 'false',
      'MOGADRA_AI_OWNERSHIP_AGENT_BOT_ID' => writer_agent_bot.id.to_s
    }
  end

  before do
    conversation
    clear_enqueued_jobs
  end

  after { clear_enqueued_jobs }

  it 'provides a content-free readiness probe scoped to the route display ID', :aggregate_failures do
    route_display_id = path.split('/').fetch(-2).to_i

    with_modified_env(environment) do
      get "#{path}?mode=capability&inbox_id=#{inbox.id}", headers: headers
    end

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq('application/json')
    expect(response.parsed_body).to eq(
      'capability_version' => 'mogadra_ai_burst_content_v2',
      'ready' => true,
      'account_id' => account.id,
      'inbox_id' => inbox.id,
      'conversation_id' => route_display_id,
      'ownership_revision' => 0,
      'read_contract' => 'EXACT_MEMBERS_ONLY',
      'max_message_count' => 32,
      'max_message_characters' => 16_000,
      'max_burst_characters' => 64_000,
      'max_response_bytes' => 262_144
    )
    expect(response.body).not_to include('messages', 'contact_id', contact.name, contact.email)
    expect(route_display_id).to eq(conversation.reload.display_id)
    expect(enqueued_jobs).to be_empty
  end

  it 'returns the exact members in request order without exposing identity metadata or mutating Chatwoot', :aggregate_failures do
    first = create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, content: 'first')
    second = create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, content: 'الثاني')
    clear_enqueued_jobs
    attributes_before = conversation.reload.attributes
    counts_before = [Message.count, MogadraAiDeliveryReceipt.count, MogadraAiOwnershipOperation.count]

    with_modified_env(environment) do
      get "#{path}?inbox_id=#{inbox.id}&message_ids=#{second.id},#{first.id}", headers: headers
    end

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq('application/json')
    expect(response.body.bytesize).to be <= MogadraAi::BurstContentService::MAX_RESPONSE_BYTES
    expect(response.parsed_body.keys).to contain_exactly(
      'capability_version', 'account_id', 'inbox_id', 'conversation_id', 'contact_id', 'messages'
    )
    expect(response.parsed_body).to include(
      'capability_version' => 'mogadra_ai_burst_content_v2',
      'account_id' => account.id,
      'inbox_id' => inbox.id,
      'conversation_id' => conversation.display_id,
      'contact_id' => contact.id
    )
    expect(response.parsed_body.fetch('messages')).to eq(
      [
        { 'id' => second.id, 'message_type' => 'incoming', 'private' => false, 'sender_type' => 'contact',
          'sender_id' => contact.id, 'content' => 'الثاني' },
        { 'id' => first.id, 'message_type' => 'incoming', 'private' => false, 'sender_type' => 'contact',
          'sender_id' => contact.id, 'content' => 'first' }
      ]
    )
    expect(response.body).not_to include(contact.name, contact.email.to_s, 'content_attributes', 'source_id', 'attachments')
    expect([Message.count, MogadraAiDeliveryReceipt.count, MogadraAiOwnershipOperation.count]).to eq(counts_before)
    expect(conversation.reload.attributes).to eq(attributes_before)
    expect(enqueued_jobs).to be_empty
  end

  it 'is disabled by default and fails unready when reader and writer identities collide' do
    message = create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact)

    with_modified_env(environment.merge('MOGADRA_AI_BURST_CONTENT_ENABLED' => 'false')) do
      get "#{path}?inbox_id=#{inbox.id}&message_ids=#{message.id}", headers: headers
    end

    expect(response).to have_http_status(:service_unavailable)
    expect(response.parsed_body).to eq('error' => 'mogadra_ai_burst_content_unready')

    with_modified_env(environment.merge('MOGADRA_AI_OWNERSHIP_AGENT_BOT_ID' => reader_agent_bot.id.to_s)) do
      get "#{path}?mode=capability&inbox_id=#{inbox.id}", headers: headers
    end

    expect(response).to have_http_status(:service_unavailable)
    expect(response.parsed_body).to eq('error' => 'mogadra_ai_burst_content_unready')
  end

  it 'allows only the exact reader AgentBot and denies the ownership writer, users and other bots' do
    message = create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact)
    other_bot = create(:agent_bot, account: account)
    user = create(:user, account: account)
    MogadraAiOwnershipBinding.create!(
      account: account,
      inbox: inbox,
      agent_bot: writer_agent_bot,
      office_team: create(:team, account: account),
      bot_team: create(:team, account: account),
      open_only: true
    )
    query_path = "#{path}?inbox_id=#{inbox.id}&message_ids=#{message.id}"

    with_modified_env(environment) do
      get query_path, headers: { api_access_token: writer_agent_bot.access_token.token, Accept: 'application/json' }
      expect(response).to have_http_status(:unauthorized)

      get query_path, headers: { api_access_token: other_bot.access_token.token, Accept: 'application/json' }
      expect(response).to have_http_status(:unauthorized)

      get query_path, headers: { api_access_token: user.access_token.token, Accept: 'application/json' }
    end

    expect(response).to have_http_status(:unauthorized)
  end

  it 'denies the reader AgentBot from write and generic APIs even while burst reads are disabled', :aggregate_failures do
    delivery_path = "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/mogadra_ai_delivery"
    ownership_path = "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/mogadra_ai_ownership_mirror"
    messages_path = "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages"
    counts_before = [Message.count, MogadraAiDeliveryReceipt.count, MogadraAiOwnershipOperation.count]

    with_modified_env(environment.merge('MOGADRA_AI_BURST_CONTENT_ENABLED' => 'false')) do
      post delivery_path, params: {}, headers: headers, as: :json
      expect(response).to have_http_status(:unauthorized)

      post ownership_path, params: {}, headers: headers, as: :json
      expect(response).to have_http_status(:unauthorized)

      post messages_path, params: { content: 'must not be created' }, headers: headers, as: :json
      expect(response).to have_http_status(:unauthorized)
    end

    expect([Message.count, MogadraAiDeliveryReceipt.count, MogadraAiOwnershipOperation.count]).to eq(counts_before)
  end

  it 'rejects malformed, duplicate and extra query parameters without returning partial data' do
    message = create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact)
    invalid_paths = [
      path,
      "#{path}?inbox_id=#{inbox.id}",
      "#{path}?message_ids=#{message.id}",
      "#{path}?mode=capability",
      "#{path}?mode=content&inbox_id=#{inbox.id}",
      "#{path}?mode=capability&mode=capability&inbox_id=#{inbox.id}",
      "#{path}?mode=capability&inbox_id=#{inbox.id}&message_ids=#{message.id}",
      "#{path}?inbox_id=#{inbox.id}&message_ids=#{message.id},#{message.id}",
      "#{path}?inbox_id=#{inbox.id}&inbox_id=#{inbox.id}&message_ids=#{message.id}",
      "#{path}?inbox_id=#{inbox.id}&message_ids=#{message.id}&unknown=1"
    ]

    with_modified_env(environment) do
      invalid_paths.each do |invalid_path|
        get invalid_path, headers: headers
        expect(response).to have_http_status(:unprocessable_entity), invalid_path
        expect(response.parsed_body).to eq('error' => 'burst_content_query_invalid')
      end
    end

    with_modified_env(environment) do
      get "#{path}?inbox_id=#{inbox.id}&message_ids=#{message.id}",
          params: { unexpected: true },
          headers: headers.merge('CONTENT_TYPE' => 'application/json'),
          as: :json
    end
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to eq('error' => 'burst_content_query_invalid')
  end

  it 'fails closed for a missing, cross-conversation or non-customer member' do
    other_conversation = create(:conversation, account: account, inbox: inbox, contact: contact, status: :open)
    other_message = create(:message, account: account, inbox: inbox, conversation: other_conversation, sender: contact)
    staff = create(:user, account: account)
    staff_message = create(
      :message,
      account: account,
      inbox: inbox,
      conversation: conversation,
      sender: staff,
      message_type: :outgoing
    )

    with_modified_env(environment) do
      get "#{path}?inbox_id=#{inbox.id}&message_ids=#{other_message.id}", headers: headers
      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body).to eq('error' => 'burst_content_member_not_found')

      get "#{path}?inbox_id=#{inbox.id}&message_ids=#{staff_message.id}", headers: headers
    end

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to eq('error' => 'burst_content_member_invalid')
  end

  it 'does not grant the reader AgentBot access to generic message history' do
    generic_path = "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages"

    with_modified_env(environment) do
      get generic_path, headers: headers
    end

    expect(response).to have_http_status(:unauthorized)
  end
end
