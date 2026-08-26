require 'rails_helper'

RSpec.describe MogadraAi::BurstContentService do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:office_team) { create(:team, account: account) }
  let(:bot_team) { create(:team, account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) do
    create(:conversation, account: account, inbox: inbox, contact: contact, status: :open, team: bot_team)
  end
  let(:configuration) do
    MogadraAi::BurstContentConfiguration.new(
      account_id: account.id,
      inbox_id: inbox.id,
      agent_bot_id: agent_bot.id,
      office_team_id: office_team.id,
      bot_team_id: bot_team.id
    )
  end
  let(:service) { described_class.new(conversation: conversation, actor: agent_bot, configuration: configuration) }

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
  end

  it 'returns a strict content-free capability for the exact display-id route identity' do
    result = service.perform(raw_query: "mode=capability&inbox_id=#{inbox.id}")

    expect(result).to eq(
      capability_version: 'mogadra_ai_burst_content_v2',
      ready: true,
      account_id: account.id,
      inbox_id: inbox.id,
      conversation_id: conversation.display_id,
      ownership_revision: conversation.current_mogadra_ai_ownership_revision,
      read_contract: 'EXACT_MEMBERS_ONLY',
      max_message_count: 32,
      max_message_characters: 16_000,
      max_burst_characters: 64_000,
      max_response_bytes: 262_144
    )
    expect(result).not_to have_key(:messages)
    expect(result).not_to have_key(:contact_id)
  end

  it 'returns only exact customer text members in requested order under the versioned contract' do
    first = create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, content: 'الأول')
    second = create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, content: 'second')

    result = service.perform(raw_query: "inbox_id=#{inbox.id}&message_ids=#{second.id},#{first.id}")

    expect(result.keys).to contain_exactly(
      :capability_version, :account_id, :inbox_id, :conversation_id, :contact_id, :messages
    )
    expect(result).to include(
      capability_version: 'mogadra_ai_burst_content_v2',
      account_id: account.id,
      inbox_id: inbox.id,
      conversation_id: conversation.display_id,
      contact_id: contact.id
    )
    expect(result.fetch(:messages)).to eq(
      [
        { id: second.id, message_type: 'incoming', private: false, sender_type: 'contact', sender_id: contact.id, content: 'second' },
        { id: first.id, message_type: 'incoming', private: false, sender_type: 'contact', sender_id: contact.id, content: 'الأول' }
      ]
    )
  end

  it 'rejects missing, duplicate, malformed, extra, oversized and wrong-inbox query identities' do
    message = create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact)
    too_many_ids = (1..33).to_a.join(',')
    invalid_queries = [
      '',
      "message_ids=#{message.id}",
      "inbox_id=#{inbox.id}",
      'mode=capability',
      "mode=content&inbox_id=#{inbox.id}",
      "mode=capability&mode=capability&inbox_id=#{inbox.id}",
      "mode=capability&inbox_id=#{inbox.id}&message_ids=#{message.id}",
      "inbox_id=#{inbox.id}&message_ids=#{message.id}&extra=1",
      "inbox_id=#{inbox.id}&inbox_id=#{inbox.id}&message_ids=#{message.id}",
      "inbox_id=#{inbox.id}&message_ids=#{message.id},#{message.id}",
      "inbox_id=#{inbox.id}&message_ids=0",
      "inbox_id=#{inbox.id}&message_ids=1%2G",
      "inbox_id=#{inbox.id}&message_ids=#{too_many_ids}",
      "inbox_id=#{described_class::MAX_DATABASE_INTEGER + 1}&message_ids=#{message.id}"
    ]

    invalid_queries.each do |query|
      expect { service.perform(raw_query: query) }.to raise_error(
        described_class::InvalidRequest,
        'burst_content_query_invalid'
      ), query
    end

    other_inbox = create(:inbox, account: account)
    expect do
      service.perform(raw_query: "inbox_id=#{other_inbox.id}&message_ids=#{message.id}")
    end.to raise_error(described_class::MemberRejected, 'burst_content_inbox_mismatch')
  end

  it 'does not return missing or cross-scope message identities' do
    other_inbox = create(:inbox, account: account)
    other_conversation = create(:conversation, account: account, inbox: other_inbox)
    other_message = create(:message, account: account, inbox: other_inbox, conversation: other_conversation)

    [other_message.id, described_class::MAX_DATABASE_INTEGER].each do |message_id|
      expect do
        service.perform(raw_query: "inbox_id=#{inbox.id}&message_ids=#{message_id}")
      end.to raise_error(described_class::MemberNotFound, 'burst_content_member_not_found')
    end

    removed_message = create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact)
    removed_message_id = removed_message.id
    removed_message.destroy!
    expect do
      service.perform(raw_query: "inbox_id=#{inbox.id}&message_ids=#{removed_message_id}")
    end.to raise_error(described_class::MemberNotFound, 'burst_content_member_not_found')
  end

  it 'rejects deleted, private, outgoing, activity, staff, bot and different-contact authors' do
    other_contact = create(:contact, account: account)
    staff = create(:user, account: account)
    deleted = create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact)
    deleted.update!(content_attributes: { deleted: true })
    messages = [
      deleted,
      create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, private: true),
      create(:message, account: account, inbox: inbox, conversation: conversation, sender: staff, message_type: :outgoing),
      create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, message_type: :activity),
      create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, message_type: :template),
      create(:message, account: account, inbox: inbox, conversation: conversation, sender: nil, message_type: :incoming),
      create(:message, account: account, inbox: inbox, conversation: conversation, sender: staff, message_type: :incoming),
      create(:message, account: account, inbox: inbox, conversation: conversation, sender: agent_bot, message_type: :incoming),
      create(:message, account: account, inbox: inbox, conversation: conversation, sender: other_contact, message_type: :incoming)
    ]

    messages.each do |message|
      expect do
        service.perform(raw_query: "inbox_id=#{inbox.id}&message_ids=#{message.id}")
      end.to raise_error(described_class::MemberRejected, 'burst_content_member_invalid'), message.id.to_s
    end
  end

  it 'enforces UTF-16 per-message and combined exact-content limits' do
    over_message_limit = create(
      :message,
      account: account,
      inbox: inbox,
      conversation: conversation,
      sender: contact,
      content: '😀' * 8_001
    )
    expect do
      service.perform(raw_query: "inbox_id=#{inbox.id}&message_ids=#{over_message_limit.id}")
    end.to raise_error(described_class::MemberRejected, 'burst_content_member_invalid')

    combined = Array.new(5) do
      create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, content: 'x' * 13_000)
    end
    expect do
      service.perform(raw_query: "inbox_id=#{inbox.id}&message_ids=#{combined.map(&:id).join(',')}")
    end.to raise_error(described_class::ResponseTooLarge, 'burst_content_response_too_large')

    whitespace_heavy = Array.new(5) do
      create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, content: "#{' ' * 12_999}x")
    end
    expect do
      service.perform(raw_query: "inbox_id=#{inbox.id}&message_ids=#{whitespace_heavy.map(&:id).join(',')}")
    end.to raise_error(described_class::ResponseTooLarge, 'burst_content_response_too_large')
  end

  it 'rejects NUL, all-empty content and a JSON body above the byte ceiling' do
    nul = build(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, content: "safe\u0000unsafe")
    expect do
      service.send(:validate_message!, nul, contact.id)
    end.to raise_error(described_class::MemberRejected, 'burst_content_member_invalid')

    empty = create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, content: " \n\t ")
    expect do
      service.perform(raw_query: "inbox_id=#{inbox.id}&message_ids=#{empty.id}")
    end.to raise_error(described_class::MemberRejected, 'burst_content_empty')

    byte_heavy = Array.new(4) do
      create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, content: "\u0001" * 16_000)
    end
    expect do
      service.perform(raw_query: "inbox_id=#{inbox.id}&message_ids=#{byte_heavy.map(&:id).join(',')}")
    end.to raise_error(described_class::ResponseTooLarge, 'burst_content_response_too_large')
  end

  it 'treats any non-boolean-false deletion marker as deleted content' do
    message = create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact)
    message.update!(content_attributes: { deleted: 'true' })

    expect do
      service.perform(raw_query: "inbox_id=#{inbox.id}&message_ids=#{message.id}")
    end.to raise_error(described_class::MemberRejected, 'burst_content_member_invalid')
  end

  it 'requires the exact configured bound AgentBot and its active inbox link' do
    message = create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact)
    other_bot = create(:agent_bot, account: account)
    forbidden_service = described_class.new(conversation: conversation, actor: other_bot, configuration: configuration)

    expect do
      forbidden_service.perform(raw_query: "inbox_id=#{inbox.id}&message_ids=#{message.id}")
    end.to raise_error(described_class::Forbidden, 'burst_content_actor_forbidden')

    AgentBotInbox.where(agent_bot: agent_bot, inbox: inbox).update_all(status: 1) # rubocop:disable Rails/SkipsModelValidations
    expect do
      service.perform(raw_query: "inbox_id=#{inbox.id}&message_ids=#{message.id}")
    end.to raise_error(described_class::VerificationFailed, 'burst_content_configuration_unready')
  end
end
