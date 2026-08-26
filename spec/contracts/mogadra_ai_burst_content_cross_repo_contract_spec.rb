require 'rails_helper'
require 'fileutils'

RSpec.describe 'Mogadra Chat-AI burst content cross-repository contract', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:office_team) { create(:team, account: account) }
  let(:bot_team) { create(:team, account: account) }
  let(:contact) { create(:contact, account: account, name: 'Synthetic Contract Contact') }
  let(:conversation) do
    create(:conversation, account: account, inbox: inbox, contact: contact, status: :open, team: bot_team)
  end
  let(:path) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/mogadra_ai_burst_content" }
  let(:headers) { { api_access_token: agent_bot.access_token.token, Accept: 'application/json' } }
  let(:environment) do
    {
      'MOGADRA_AI_BURST_CONTENT_ENABLED' => 'true',
      'MOGADRA_AI_OWNERSHIP_MIRROR_ENABLED' => 'true',
      'MOGADRA_AI_OPEN_ONLY_CONVERSATIONS' => 'true',
      'MOGADRA_AI_OWNERSHIP_ACCOUNT_ID' => account.id.to_s,
      'MOGADRA_AI_OWNERSHIP_INBOX_ID' => inbox.id.to_s,
      'MOGADRA_AI_OWNERSHIP_AGENT_BOT_ID' => agent_bot.id.to_s,
      'MOGADRA_AI_OWNERSHIP_OFFICE_TEAM_ID' => office_team.id.to_s,
      'MOGADRA_AI_OWNERSHIP_BOT_TEAM_ID' => bot_team.id.to_s
    }
  end

  before do
    conversation
    create(:agent_bot_inbox, account: account, inbox: inbox, agent_bot: agent_bot)
    MogadraAiOwnershipBinding.create!(
      account: account,
      inbox: inbox,
      agent_bot: agent_bot,
      office_team: office_team,
      bot_team: bot_team,
      open_only: true
    )
    clear_enqueued_jobs
    clear_performed_jobs
  end

  after do
    clear_enqueued_jobs
    clear_performed_jobs
  end

  def captured_get(request_path)
    with_modified_env(environment) { get request_path, headers: headers }
    {
      'status' => response.status,
      'media_type' => response.media_type,
      'body' => JSON.parse(response.body)
    }
  end

  # One example writes one internally consistent, privacy-safe artifact from
  # the real route, controller and service in one isolated database.
  # rubocop:disable RSpec/ExampleLength
  it 'exports capability, ordered exact content, and all fail-closed member outcomes', :aggregate_failures do
    first = create(
      :message,
      account: account,
      inbox: inbox,
      conversation: conversation,
      sender: contact,
      content: 'synthetic first fragment'
    )
    second = create(
      :message,
      account: account,
      inbox: inbox,
      conversation: conversation,
      sender: contact,
      content: 'مقطع تجريبي ثان'
    )
    staff = create(:user, account: account)
    staff_message = create(
      :message,
      account: account,
      inbox: inbox,
      conversation: conversation,
      sender: staff,
      message_type: :incoming,
      content: 'synthetic staff fragment'
    )
    bot_message = create(
      :message,
      account: account,
      inbox: inbox,
      conversation: conversation,
      sender: agent_bot,
      message_type: :incoming,
      content: 'synthetic bot fragment'
    )
    private_message = create(
      :message,
      account: account,
      inbox: inbox,
      conversation: conversation,
      sender: contact,
      private: true,
      content: 'synthetic private fragment'
    )
    outgoing_message = create(
      :message,
      account: account,
      inbox: inbox,
      conversation: conversation,
      sender: contact,
      message_type: :outgoing,
      content: 'synthetic outgoing fragment'
    )
    deleted_message = create(
      :message,
      account: account,
      inbox: inbox,
      conversation: conversation,
      sender: contact,
      content: 'synthetic deleted fragment'
    )
    deleted_message.update!(deleted: true)
    other_conversation = create(
      :conversation,
      account: account,
      inbox: inbox,
      contact: contact,
      status: :open,
      team: bot_team
    )
    wrong_scope_message = create(
      :message,
      account: account,
      inbox: inbox,
      conversation: other_conversation,
      sender: contact,
      content: 'synthetic wrong-scope fragment'
    )
    missing_message_id = Message.maximum(:id).to_i + 100_000
    requested_message_ids = [second.id, first.id]

    clear_enqueued_jobs
    clear_performed_jobs
    conversation_before = conversation.reload.attributes
    message_count_before = Message.count

    capability = captured_get("#{path}?mode=capability&inbox_id=#{inbox.id}")
    exact_content = captured_get("#{path}?inbox_id=#{inbox.id}&message_ids=#{requested_message_ids.join(',')}")
    rejections = {
      'staff' => captured_get("#{path}?inbox_id=#{inbox.id}&message_ids=#{staff_message.id}"),
      'bot' => captured_get("#{path}?inbox_id=#{inbox.id}&message_ids=#{bot_message.id}"),
      'private' => captured_get("#{path}?inbox_id=#{inbox.id}&message_ids=#{private_message.id}"),
      'outgoing' => captured_get("#{path}?inbox_id=#{inbox.id}&message_ids=#{outgoing_message.id}"),
      'deleted' => captured_get("#{path}?inbox_id=#{inbox.id}&message_ids=#{deleted_message.id}"),
      'missing' => captured_get("#{path}?inbox_id=#{inbox.id}&message_ids=#{missing_message_id}"),
      'wrong_scope' => captured_get("#{path}?inbox_id=#{inbox.id}&message_ids=#{wrong_scope_message.id}")
    }

    expect(capability.fetch('status')).to eq(200)
    expect(capability.fetch('media_type')).to eq('application/json')
    expect(capability.fetch('body').keys).to contain_exactly(
      'capability_version', 'ready', 'account_id', 'inbox_id', 'conversation_id', 'ownership_revision',
      'read_contract', 'max_message_count', 'max_message_characters', 'max_burst_characters', 'max_response_bytes'
    )
    expect(capability.fetch('body')).not_to include('messages', 'contact_id', 'content')
    expect(exact_content.fetch('status')).to eq(200)
    expect(exact_content.fetch('media_type')).to eq('application/json')
    expect(exact_content.dig('body', 'messages').map { |message| message.fetch('id') }).to eq(requested_message_ids)
    expect(exact_content.dig('body', 'messages').map { |message| message.fetch('content') }).to eq(
      ['مقطع تجريبي ثان', 'synthetic first fragment']
    )
    expect(rejections.values.first(5).map { |capture| capture.slice('status', 'body') }).to all(
      eq('status' => 422, 'body' => { 'error' => 'burst_content_member_invalid' })
    )
    expect(rejections.values.last(2).map { |capture| capture.slice('status', 'body') }).to all(
      eq('status' => 404, 'body' => { 'error' => 'burst_content_member_not_found' })
    )
    expect(Message.count).to eq(message_count_before)
    expect(conversation.reload.attributes).to eq(conversation_before)
    expect(enqueued_jobs).to be_empty
    expect(performed_jobs).to be_empty

    artifact = {
      'artifact_version' => 1,
      'contract_version' => MogadraAi::BurstContentService::CAPABILITY_VERSION,
      'scope' => {
        'account_id' => account.id,
        'inbox_id' => inbox.id,
        'conversation_id' => conversation.display_id,
        'contact_id' => contact.id
      },
      'capability' => capability,
      'content' => {
        'requested_message_ids' => requested_message_ids,
        'expected_joined_content' => "مقطع تجريبي ثان\nsynthetic first fragment",
        'response' => exact_content
      },
      'rejections' => rejections
    }

    artifact_path = ENV.fetch('MOGADRA_AI_BURST_CONTENT_CONTRACT_ARTIFACT', nil)
    next if artifact_path.blank?

    FileUtils.mkdir_p(File.dirname(artifact_path))
    File.write(artifact_path, JSON.pretty_generate(artifact), mode: 'w', perm: 0o600)
  end
  # rubocop:enable RSpec/ExampleLength
end
