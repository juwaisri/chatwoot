require 'uri'

class MogadraAi::BurstContentService
  CAPABILITY_VERSION = 'mogadra_ai_burst_content_v2'.freeze
  QUERY_KEYS = %w[inbox_id message_ids].freeze
  CAPABILITY_QUERY_KEYS = %w[inbox_id mode].freeze
  MAX_QUERY_BYTES = 1_024
  MAX_MESSAGE_COUNT = 32
  MAX_MESSAGE_CHARACTERS = 16_000
  MAX_BURST_CHARACTERS = 64_000
  MAX_RESPONSE_BYTES = 256 * 1024
  MAX_DATABASE_INTEGER = 2_147_483_647

  class InvalidRequest < StandardError; end
  class Forbidden < StandardError; end
  class MemberNotFound < StandardError; end
  class MemberRejected < StandardError; end
  class ResponseTooLarge < StandardError; end
  class VerificationFailed < StandardError; end

  def initialize(conversation:, actor:, configuration:)
    @conversation = conversation
    @actor = actor
    @configuration = configuration
  end

  def perform(raw_query:)
    authorize!
    pairs = decoded_query_pairs(raw_query)
    keys = pairs.map(&:first)

    return capability(pairs) if keys.sort == CAPABILITY_QUERY_KEYS
    return exact_content(pairs) if keys.sort == QUERY_KEYS

    raise InvalidRequest, 'burst_content_query_invalid'
  rescue ArgumentError, KeyError
    raise InvalidRequest, 'burst_content_query_invalid'
  end

  private

  attr_reader :conversation, :actor, :configuration

  def capability(pairs)
    values = exact_query_values(pairs, CAPABILITY_QUERY_KEYS)
    raise InvalidRequest, 'burst_content_query_invalid' unless values.fetch('mode') == 'capability'

    validate_inbox!(strict_database_id(values.fetch('inbox_id')))
    recognized_contact_id!
    {
      capability_version: CAPABILITY_VERSION,
      ready: true,
      account_id: conversation.account_id,
      inbox_id: conversation.inbox_id,
      conversation_id: conversation.display_id,
      ownership_revision: conversation.current_mogadra_ai_ownership_revision,
      read_contract: 'EXACT_MEMBERS_ONLY',
      max_message_count: MAX_MESSAGE_COUNT,
      max_message_characters: MAX_MESSAGE_CHARACTERS,
      max_burst_characters: MAX_BURST_CHARACTERS,
      max_response_bytes: MAX_RESPONSE_BYTES
    }
  end

  def exact_content(pairs)
    values = exact_query_values(pairs, QUERY_KEYS)
    inbox_id = strict_database_id(values.fetch('inbox_id'))
    message_ids = parse_message_ids(values.fetch('message_ids'))
    validate_inbox!(inbox_id)

    contact_id = recognized_contact_id!
    messages = exact_messages(message_ids)
    response = response_hash(messages, message_ids, contact_id)
    raise ResponseTooLarge, 'burst_content_response_too_large' if ActiveSupport::JSON.encode(response).bytesize > MAX_RESPONSE_BYTES

    response
  end

  def validate_inbox!(inbox_id)
    raise MemberRejected, 'burst_content_inbox_mismatch' unless inbox_id == conversation.inbox_id
  end

  def authorize!
    raise Forbidden, 'burst_content_actor_forbidden' unless actor_authorized?
    raise VerificationFailed, 'burst_content_configuration_unready' unless configuration_ready?
  end

  def actor_authorized?
    actor.is_a?(AgentBot) &&
      actor.id == configuration.agent_bot_id &&
      conversation.account_id == configuration.account_id &&
      conversation.inbox_id == configuration.inbox_id
  end

  def configuration_ready?
    binding_ready = MogadraAiOwnershipBinding.exists?(
      account_id: configuration.account_id,
      inbox_id: configuration.inbox_id,
      agent_bot_id: configuration.agent_bot_id,
      office_team_id: configuration.office_team_id,
      bot_team_id: configuration.bot_team_id,
      open_only: true
    )
    bot_link_ready = AgentBotInbox.active.exists?(
      account_id: configuration.account_id,
      inbox_id: configuration.inbox_id,
      agent_bot_id: configuration.agent_bot_id
    )
    binding_ready && bot_link_ready
  end

  def exact_query_values(pairs, expected_keys)
    keys = pairs.map(&:first)
    raise InvalidRequest, 'burst_content_query_invalid' unless keys.sort == expected_keys && keys.uniq.length == expected_keys.length

    pairs.to_h
  end

  def decoded_query_pairs(raw_query)
    valid = raw_query.is_a?(String) && raw_query.bytesize.between?(1, MAX_QUERY_BYTES)
    raise InvalidRequest, 'burst_content_query_invalid' unless valid

    URI.decode_www_form(raw_query, Encoding::UTF_8)
  end

  def parse_message_ids(raw_message_ids)
    valid = raw_message_ids.is_a?(String) && raw_message_ids.match?(/\A[1-9]\d*(?:,[1-9]\d*){0,31}\z/)
    raise InvalidRequest, 'burst_content_query_invalid' unless valid

    message_ids = raw_message_ids.split(',').map { |value| strict_database_id(value) }
    raise InvalidRequest, 'burst_content_query_invalid' unless message_ids.uniq.length == message_ids.length

    message_ids
  end

  def strict_database_id(value)
    raise InvalidRequest, 'burst_content_query_invalid' unless value.is_a?(String) && value.match?(/\A[1-9]\d*\z/)

    parsed = Integer(value, 10)
    raise InvalidRequest, 'burst_content_query_invalid' unless parsed <= MAX_DATABASE_INTEGER

    parsed
  end

  def recognized_contact_id!
    contact_id = conversation.contact_id
    recognized = contact_id.present? && Contact.exists?(id: contact_id, account_id: conversation.account_id)
    raise MemberRejected, 'burst_content_contact_invalid' unless recognized

    contact_id
  end

  def exact_messages(message_ids)
    messages = Message.where(
      id: message_ids,
      account_id: conversation.account_id,
      inbox_id: conversation.inbox_id,
      conversation_id: conversation.id
    ).select(:id, :message_type, :private, :sender_type, :sender_id, :content, :content_attributes).to_a
    raise MemberNotFound, 'burst_content_member_not_found' unless messages.length == message_ids.length

    messages.index_by(&:id)
  end

  def response_hash(messages, message_ids, contact_id)
    total_characters = 0
    meaningful_content = false
    normalized_messages = message_ids.map do |message_id|
      message = messages.fetch(message_id)
      validate_message!(message, contact_id)
      total_characters += utf16_length(message.content)
      meaningful_content ||= message.content.strip.present?
      raise ResponseTooLarge, 'burst_content_response_too_large' if total_characters > MAX_BURST_CHARACTERS

      message_hash(message)
    end
    raise MemberRejected, 'burst_content_empty' unless meaningful_content

    {
      capability_version: CAPABILITY_VERSION,
      account_id: conversation.account_id,
      inbox_id: conversation.inbox_id,
      conversation_id: conversation.display_id,
      contact_id: contact_id,
      messages: normalized_messages
    }
  end

  def message_hash(message)
    {
      id: message.id,
      message_type: 'incoming',
      private: false,
      sender_type: 'contact',
      sender_id: message.sender_id,
      content: message.content
    }
  end

  def validate_message!(message, contact_id)
    raise MemberRejected, 'burst_content_member_invalid' unless valid_content?(message.content) && valid_identity?(message, contact_id)
  rescue Encoding::InvalidByteSequenceError, Encoding::UndefinedConversionError
    raise MemberRejected, 'burst_content_member_invalid'
  end

  def valid_content?(content)
    content.is_a?(String) && content.valid_encoding? && content.exclude?("\u0000") && utf16_length(content) <= MAX_MESSAGE_CHARACTERS
  end

  def valid_identity?(message, contact_id)
    not_deleted = message.deleted.nil? || message.deleted == false
    message.incoming? && !message.private? && message.sender_type == 'Contact' && message.sender_id == contact_id && not_deleted
  end

  def utf16_length(value)
    value.encode(Encoding::UTF_16LE).bytesize / 2
  end
end
