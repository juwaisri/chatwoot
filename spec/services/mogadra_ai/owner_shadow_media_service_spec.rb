require 'rails_helper'

RSpec.describe MogadraAi::OwnerShadowMediaService do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:reader_agent_bot) { create(:agent_bot, account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) do
    create(:conversation, account: account, inbox: inbox, contact: contact, status: :open)
  end
  let(:configuration) do
    MogadraAi::OwnerShadowReadConfiguration.new(
      account_id: account.id,
      inbox_id: inbox.id,
      reader_agent_bot_id: reader_agent_bot.id,
      contact_id: contact.id,
      conversation_id: conversation.display_id
    )
  end
  let(:service) do
    described_class.new(
      conversation: conversation,
      actor: reader_agent_bot,
      configuration: configuration,
      frontend_origin: 'https://chat.example.test'
    )
  end

  before { conversation }

  it 'returns a content-free exact-media capability bound to account, inbox, conversation and contact' do
    result = service.perform(raw_query: "mode=capability&inbox_id=#{inbox.id}&contact_id=#{contact.id}")

    expect(result).to eq(
      capability_version: 'mogadra_ai_owner_shadow_media_v1',
      ready: true,
      account_id: account.id,
      inbox_id: inbox.id,
      conversation_id: conversation.display_id,
      contact_id: contact.id,
      read_contract: 'EXACT_OWNER_SHADOW_ATTACHMENTS_ONLY',
      max_message_count: 32,
      max_attachment_count: 8,
      max_attachment_bytes: 25_000_000,
      max_response_bytes: 65_536
    )
    expect(result).not_to have_key(:attachments)
  end

  it 'returns only an explicitly requested attachment in the strict adapter envelope' do
    message = create(
      :message,
      :with_attachment,
      account: account,
      inbox: inbox,
      conversation: conversation,
      sender: contact,
      content: ''
    )
    requested = message.attachments.first
    requested.file.blob.update!(filename: 'customer-sensitive-name.png')
    unrelated = message.attachments.create!(account: account, file_type: :image)
    unrelated.file.attach(
      io: Rails.root.join('spec/assets/avatar.png').open,
      filename: 'unrelated.png',
      content_type: 'image/png'
    )
    reference = "chatwoot:message:#{message.id}:attachment:1"

    result = service.perform(
      raw_query: "inbox_id=#{inbox.id}&contact_id=#{contact.id}&message_ids=#{message.id}&attachment_refs=#{reference}"
    )

    expect(result.keys).to contain_exactly(
      :capability_version, :read_contract, :account_id, :inbox_id, :conversation_id, :contact_id, :attachments
    )
    expect(result).to include(
      capability_version: 'mogadra_ai_owner_shadow_media_v1',
      read_contract: 'EXACT_OWNER_SHADOW_ATTACHMENTS_ONLY',
      account_id: account.id,
      inbox_id: inbox.id,
      conversation_id: conversation.display_id,
      contact_id: contact.id
    )
    expect(result.fetch(:attachments)).to contain_exactly(
      {
        attachment_ref: reference,
        attachment_id: requested.id,
        message_id: message.id,
        ordinal: 1,
        file_type: 'image',
        content_type: 'image/png',
        data_url: a_string_matching(%r{\Ahttps://chat\.example\.test/rails/active_storage/blobs/redirect/}),
        file_size: requested.file.byte_size
      }
    )
    expect(result).not_to have_key(:messages)
    expect(result.fetch(:attachments).first.keys).not_to include(:content, :sender, :source_id, :raw_blob)
    expect(result.fetch(:attachments).pluck(:attachment_id)).not_to include(unrelated.id)
    expect(result.to_json).not_to include('customer-sensitive-name.png')
  end

  it 'preserves explicit reference order across exact customer messages' do
    first = create(
      :message,
      :with_attachment,
      account: account,
      inbox: inbox,
      conversation: conversation,
      sender: contact,
      content: ''
    )
    second = create(
      :message,
      :with_attachment,
      account: account,
      inbox: inbox,
      conversation: conversation,
      sender: contact,
      content: ''
    )
    first_ref = "chatwoot:message:#{first.id}:attachment:1"
    second_ref = "chatwoot:message:#{second.id}:attachment:1"

    result = service.perform(
      raw_query: "inbox_id=#{inbox.id}&contact_id=#{contact.id}&message_ids=#{first.id},#{second.id}" \
                 "&attachment_refs=#{second_ref},#{first_ref}"
    )

    expect(result.fetch(:attachments).pluck(:attachment_ref)).to eq([second_ref, first_ref])
    expect(result.fetch(:attachments).pluck(:message_id)).to eq([second.id, first.id])
  end

  it 'rejects malformed, duplicate, excessive and incomplete exact queries' do
    message = create(:message, :with_attachment, account: account, inbox: inbox, conversation: conversation, sender: contact)
    reference = "chatwoot:message:#{message.id}:attachment:1"
    too_many_refs = (1..9).map { |ordinal| "chatwoot:message:#{message.id}:attachment:#{ordinal}" }.join(',')
    too_many_messages = (1..33).to_a.join(',')
    invalid_queries = [
      '',
      "inbox_id=#{inbox.id}&contact_id=#{contact.id}&message_ids=#{message.id}",
      "inbox_id=#{inbox.id}&contact_id=#{contact.id}&attachment_refs=#{reference}",
      "mode=capability&inbox_id=#{inbox.id}",
      "mode=capability&inbox_id=#{inbox.id}&contact_id=#{contact.id}&extra=1",
      "inbox_id=#{inbox.id}&contact_id=#{contact.id}&message_ids=#{message.id},#{message.id}&attachment_refs=#{reference}",
      "inbox_id=#{inbox.id}&contact_id=#{contact.id}&message_ids=#{message.id}&attachment_refs=#{reference},#{reference}",
      "inbox_id=#{inbox.id}&contact_id=#{contact.id}&message_ids=#{message.id}&attachment_refs=#{too_many_refs}",
      "inbox_id=#{inbox.id}&contact_id=#{contact.id}&message_ids=#{too_many_messages}&attachment_refs=#{reference}",
      "inbox_id=#{inbox.id}&contact_id=#{contact.id}&message_ids=#{message.id}&attachment_refs=chatwoot:message:#{message.id}:attachment:0"
    ]

    invalid_queries.each do |query|
      expect { service.perform(raw_query: query) }.to raise_error(
        described_class::InvalidRequest,
        'owner_shadow_media_query_invalid'
      ), query
    end
  end

  it 'rejects cross-contact, cross-inbox, cross-conversation, cross-account and unrequested message references' do
    message = create(:message, :with_attachment, account: account, inbox: inbox, conversation: conversation, sender: contact)
    other_contact = create(:contact, account: account)
    other_inbox = create(:inbox, account: account)
    other_conversation = create(:conversation, account: account, inbox: other_inbox, contact: contact)
    other_message = create(:message, :with_attachment, account: account, inbox: other_inbox, conversation: other_conversation, sender: contact)
    reference = "chatwoot:message:#{message.id}:attachment:1"

    expect do
      service.perform(
        raw_query: "inbox_id=#{inbox.id}&contact_id=#{other_contact.id}&message_ids=#{message.id}&attachment_refs=#{reference}"
      )
    end.to raise_error(described_class::MemberRejected, 'owner_shadow_media_scope_invalid')

    expect do
      service.perform(
        raw_query: "inbox_id=#{other_inbox.id}&contact_id=#{contact.id}&message_ids=#{message.id}&attachment_refs=#{reference}"
      )
    end.to raise_error(described_class::MemberRejected, 'owner_shadow_media_scope_invalid')

    expect do
      service.perform(
        raw_query: "inbox_id=#{inbox.id}&contact_id=#{contact.id}&message_ids=#{other_message.id}" \
                   "&attachment_refs=chatwoot:message:#{other_message.id}:attachment:1"
      )
    end.to raise_error(described_class::MemberNotFound, 'owner_shadow_media_member_not_found')

    expect do
      service.perform(
        raw_query: "inbox_id=#{inbox.id}&contact_id=#{contact.id}&message_ids=#{message.id}" \
                   "&attachment_refs=chatwoot:message:#{other_message.id}:attachment:1"
      )
    end.to raise_error(described_class::MemberRejected, 'owner_shadow_media_reference_scope_invalid')

    other_account = create(:account)
    other_account_inbox = create(:inbox, account: other_account)
    other_account_contact = create(:contact, account: other_account)
    other_account_conversation = create(
      :conversation,
      account: other_account,
      inbox: other_account_inbox,
      contact: other_account_contact
    )
    cross_account_service = described_class.new(
      conversation: other_account_conversation,
      actor: reader_agent_bot,
      configuration: configuration,
      frontend_origin: 'https://chat.example.test'
    )
    expect do
      cross_account_service.perform(
        raw_query: "mode=capability&inbox_id=#{other_account_inbox.id}&contact_id=#{other_account_contact.id}"
      )
    end.to raise_error(described_class::Forbidden, 'owner_shadow_media_actor_forbidden')
  end

  it 'rejects another conversation for the same configured contact' do
    other_conversation = create(:conversation, account: account, inbox: inbox, contact: contact)
    other_message = create(
      :message,
      :with_attachment,
      account: account,
      inbox: inbox,
      conversation: other_conversation,
      sender: contact
    )
    other_service = described_class.new(
      conversation: other_conversation,
      actor: reader_agent_bot,
      configuration: configuration,
      frontend_origin: 'https://chat.example.test'
    )

    expect do
      other_service.perform(
        raw_query: "inbox_id=#{inbox.id}&contact_id=#{contact.id}&message_ids=#{other_message.id}" \
                   "&attachment_refs=chatwoot:message:#{other_message.id}:attachment:1"
      )
    end.to raise_error(described_class::MemberRejected, 'owner_shadow_media_scope_invalid')
  end

  it 'rejects missing attachment ordinals without returning a neighboring attachment' do
    message = create(:message, :with_attachment, account: account, inbox: inbox, conversation: conversation, sender: contact)

    expect do
      service.perform(
        raw_query: "inbox_id=#{inbox.id}&contact_id=#{contact.id}&message_ids=#{message.id}" \
                   "&attachment_refs=chatwoot:message:#{message.id}:attachment:2"
      )
    end.to raise_error(described_class::MemberNotFound, 'owner_shadow_media_attachment_not_found')

    expect do
      service.perform(
        raw_query: "inbox_id=#{inbox.id}&contact_id=#{contact.id}&message_ids=#{described_class::MAX_DATABASE_INTEGER}" \
                   "&attachment_refs=chatwoot:message:#{described_class::MAX_DATABASE_INTEGER}:attachment:1"
      )
    end.to raise_error(described_class::MemberNotFound, 'owner_shadow_media_member_not_found')
  end

  it 'rejects outgoing, private, deleted, staff, bot and different-contact messages' do
    other_contact = create(:contact, account: account)
    staff = create(:user, account: account)
    deleted = create(:message, :with_attachment, account: account, inbox: inbox, conversation: conversation, sender: contact)
    deleted.update!(content_attributes: { deleted: true })
    messages = [
      deleted,
      create(:message, :with_attachment, account: account, inbox: inbox, conversation: conversation, sender: contact, private: true),
      create(:message, :with_attachment, account: account, inbox: inbox, conversation: conversation, sender: staff, message_type: :outgoing),
      create(:message, :with_attachment, account: account, inbox: inbox, conversation: conversation, sender: staff, message_type: :incoming),
      create(
        :message, :with_attachment, account: account, inbox: inbox, conversation: conversation,
                                    sender: reader_agent_bot, message_type: :incoming
      ),
      create(:message, :with_attachment, account: account, inbox: inbox, conversation: conversation, sender: other_contact)
    ]

    messages.each do |message|
      expect do
        service.perform(
          raw_query: "inbox_id=#{inbox.id}&contact_id=#{contact.id}&message_ids=#{message.id}" \
                     "&attachment_refs=chatwoot:message:#{message.id}:attachment:1"
        )
      end.to raise_error(described_class::MemberRejected, 'owner_shadow_media_member_invalid'), message.id.to_s
    end
  end

  it 'rejects external-only attachments, missing blobs and unsupported attachment kinds' do
    external_message = create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact)
    external_message.attachments.create!(account: account, file_type: :image, external_url: 'https://example.test/image.png')
    location_message = create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact)
    location_message.attachments.create!(account: account, file_type: :location)

    [external_message, location_message].each do |message|
      expect do
        service.perform(
          raw_query: "inbox_id=#{inbox.id}&contact_id=#{contact.id}&message_ids=#{message.id}" \
                     "&attachment_refs=chatwoot:message:#{message.id}:attachment:1"
        )
      end.to raise_error(described_class::MemberRejected, 'owner_shadow_media_attachment_invalid')
    end
  end

  it 'requires the exact reader bot and a canonical HTTPS frontend origin' do
    other_bot = create(:agent_bot, account: account)
    forbidden = described_class.new(
      conversation: conversation,
      actor: other_bot,
      configuration: configuration,
      frontend_origin: 'https://chat.example.test'
    )

    expect do
      forbidden.perform(raw_query: "mode=capability&inbox_id=#{inbox.id}&contact_id=#{contact.id}")
    end.to raise_error(described_class::Forbidden, 'owner_shadow_media_actor_forbidden')

    ['http://chat.example.test', 'https://chat.example.test/path', 'https://user@chat.example.test'].each do |origin|
      expect do
        described_class.new(
          conversation: conversation,
          actor: reader_agent_bot,
          configuration: configuration,
          frontend_origin: origin
        )
      end.to raise_error(ArgumentError, 'owner_shadow_media_frontend_origin_invalid')
    end
  end
end
