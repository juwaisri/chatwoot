require 'rails_helper'

RSpec.describe MogadraAi::OwnerShadowIdentityService do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:reader_agent_bot) { create(:agent_bot, account: account) }
  let(:contact) { create(:contact, account: account, phone_number: '+96550000000') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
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
    described_class.new(conversation: conversation, actor: reader_agent_bot, configuration: configuration)
  end

  before { conversation }

  it 'returns only the exact configured contact identity required by the quote adapter' do
    result = service.perform(raw_query: "mode=identity&inbox_id=#{inbox.id}&contact_id=#{contact.id}")

    expect(result).to eq(
      capability_version: 'mogadra_ai_owner_shadow_identity_v1',
      read_contract: 'EXACT_OWNER_SHADOW_CONTACT_IDENTITY_ONLY',
      account_id: account.id,
      inbox_id: inbox.id,
      conversation_id: conversation.display_id,
      contact_id: contact.id,
      verified_phone_e164: '+96550000000'
    )
    expect(result.keys).not_to include(:name, :email, :identifier, :additional_attributes, :custom_attributes)
  end

  it 'uses the configured contact id rather than searching by phone when duplicates exist' do
    duplicate = create(:contact, account: account, phone_number: '+96551111111')
    duplicate.update_columns(phone_number: contact.phone_number) # rubocop:disable Rails/SkipsModelValidations

    result = service.perform(raw_query: "mode=identity&inbox_id=#{inbox.id}&contact_id=#{contact.id}")

    expect(result).to include(contact_id: contact.id, verified_phone_e164: contact.phone_number)
  end

  it 'rejects another conversation even when it has the same configured contact' do
    other_conversation = create(:conversation, account: account, inbox: inbox, contact: contact)
    other_service = described_class.new(
      conversation: other_conversation,
      actor: reader_agent_bot,
      configuration: configuration
    )

    expect do
      other_service.perform(raw_query: "mode=identity&inbox_id=#{inbox.id}&contact_id=#{contact.id}")
    end.to raise_error(described_class::IdentityRejected, 'owner_shadow_identity_scope_invalid')
  end

  it 'rejects another contact, inbox, account or reader identity' do
    other_contact = create(:contact, account: account, phone_number: '+96552222222')
    other_inbox = create(:inbox, account: account)
    other_account = create(:account)
    other_account_conversation = create(
      :conversation,
      account: other_account,
      inbox: create(:inbox, account: other_account),
      contact: create(:contact, account: other_account, phone_number: '+96553333333')
    )

    [
      "mode=identity&inbox_id=#{inbox.id}&contact_id=#{other_contact.id}",
      "mode=identity&inbox_id=#{other_inbox.id}&contact_id=#{contact.id}"
    ].each do |query|
      expect { service.perform(raw_query: query) }.to raise_error(
        described_class::IdentityRejected,
        'owner_shadow_identity_scope_invalid'
      )
    end

    forbidden_services = [
      described_class.new(
        conversation: conversation,
        actor: create(:agent_bot, account: account),
        configuration: configuration
      ),
      described_class.new(
        conversation: other_account_conversation,
        actor: reader_agent_bot,
        configuration: configuration
      )
    ]
    forbidden_services.each do |forbidden_service|
      expect do
        forbidden_service.perform(raw_query: "mode=identity&inbox_id=#{inbox.id}&contact_id=#{contact.id}")
      end.to raise_error(described_class::Forbidden, 'owner_shadow_identity_actor_forbidden')
    end
  end

  it 'rejects missing and malformed phone identity without returning contact metadata' do
    contact.update_columns(phone_number: nil) # rubocop:disable Rails/SkipsModelValidations
    expect do
      service.perform(raw_query: "mode=identity&inbox_id=#{inbox.id}&contact_id=#{contact.id}")
    end.to raise_error(described_class::IdentityRejected, 'owner_shadow_identity_phone_missing')

    contact.update_columns(phone_number: '96550000000') # rubocop:disable Rails/SkipsModelValidations
    expect do
      service.perform(raw_query: "mode=identity&inbox_id=#{inbox.id}&contact_id=#{contact.id}")
    end.to raise_error(described_class::IdentityRejected, 'owner_shadow_identity_phone_invalid')
  end

  it 'accepts only one exact bounded query shape' do
    invalid_queries = [
      '',
      "mode=capability&inbox_id=#{inbox.id}&contact_id=#{contact.id}",
      "mode=identity&inbox_id=#{inbox.id}",
      "mode=identity&inbox_id=#{inbox.id}&contact_id=#{contact.id}&extra=1",
      "mode=identity&inbox_id=#{inbox.id}&contact_id=#{contact.id}&contact_id=#{contact.id}",
      "mode=identity&inbox_id=#{inbox.id}&contact_id=0"
    ]

    invalid_queries.each do |query|
      expect { service.perform(raw_query: query) }.to raise_error(
        described_class::InvalidRequest,
        'owner_shadow_identity_query_invalid'
      ), query
    end
  end
end
