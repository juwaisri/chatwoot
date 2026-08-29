require 'uri'

class MogadraAi::OwnerShadowMediaService
  CAPABILITY_VERSION = 'mogadra_ai_owner_shadow_media_v1'.freeze
  READ_CONTRACT = 'EXACT_OWNER_SHADOW_ATTACHMENTS_ONLY'.freeze
  QUERY_KEYS = %w[attachment_refs contact_id inbox_id message_ids].freeze
  CAPABILITY_QUERY_KEYS = %w[contact_id inbox_id mode].freeze
  MAX_QUERY_BYTES = 4_096
  MAX_MESSAGE_COUNT = 32
  MAX_ATTACHMENT_COUNT = 8
  MAX_ATTACHMENT_BYTES = 25_000_000
  MAX_RESPONSE_BYTES = 64 * 1024
  MAX_DATABASE_INTEGER = 2_147_483_647
  ATTACHMENT_REF = /\Achatwoot:message:([1-9]\d*):attachment:([1-9]\d*)\z/
  FILE_TYPES = %w[audio file image video].freeze

  class InvalidRequest < StandardError; end
  class Forbidden < StandardError; end
  class MemberNotFound < StandardError; end
  class MemberRejected < StandardError; end
  class ResponseTooLarge < StandardError; end

  def initialize(conversation:, actor:, configuration:, frontend_origin:)
    @conversation = conversation
    @actor = actor
    @configuration = configuration
    @frontend_origin = MogadraAi::OwnerShadowMediaOrigin.parse!(frontend_origin)
  rescue MogadraAi::OwnerShadowMediaOrigin::Invalid
    raise ArgumentError, 'owner_shadow_media_frontend_origin_invalid'
  end

  def perform(raw_query:)
    authorize!
    pairs = decoded_query_pairs(raw_query)
    keys = pairs.map(&:first)

    return capability(pairs) if keys.sort == CAPABILITY_QUERY_KEYS
    return exact_media(pairs) if keys.sort == QUERY_KEYS

    raise InvalidRequest, 'owner_shadow_media_query_invalid'
  rescue ArgumentError, KeyError
    raise InvalidRequest, 'owner_shadow_media_query_invalid'
  end

  private

  attr_reader :conversation, :actor, :configuration, :frontend_origin

  def capability(pairs)
    values = exact_query_values(pairs, CAPABILITY_QUERY_KEYS)
    raise InvalidRequest, 'owner_shadow_media_query_invalid' unless values.fetch('mode') == 'capability'

    contact_id = validate_scope!(values)
    {
      capability_version: CAPABILITY_VERSION, ready: true,
      account_id: conversation.account_id, inbox_id: conversation.inbox_id,
      conversation_id: conversation.display_id, contact_id: contact_id,
      read_contract: READ_CONTRACT, max_message_count: MAX_MESSAGE_COUNT,
      max_attachment_count: MAX_ATTACHMENT_COUNT, max_attachment_bytes: MAX_ATTACHMENT_BYTES,
      max_response_bytes: MAX_RESPONSE_BYTES
    }
  end

  def exact_media(pairs)
    values = exact_query_values(pairs, QUERY_KEYS)
    contact_id = validate_scope!(values)
    message_ids = parse_message_ids(values.fetch('message_ids'))
    attachment_refs = parse_attachment_refs(values.fetch('attachment_refs'))
    messages = exact_messages(message_ids, contact_id)
    validate_reference_messages!(attachment_refs, messages)

    response = {
      capability_version: CAPABILITY_VERSION, read_contract: READ_CONTRACT,
      account_id: conversation.account_id, inbox_id: conversation.inbox_id,
      conversation_id: conversation.display_id, contact_id: contact_id,
      attachments: attachment_refs.map { |reference| attachment_hash(reference, messages) }
    }
    raise ResponseTooLarge, 'owner_shadow_media_response_too_large' if ActiveSupport::JSON.encode(response).bytesize > MAX_RESPONSE_BYTES

    response
  end

  def validate_scope!(values)
    inbox_id = strict_database_id(values.fetch('inbox_id'))
    contact_id = strict_database_id(values.fetch('contact_id'))
    valid = inbox_id == configuration.inbox_id && contact_id == configuration.contact_id &&
            conversation.display_id == configuration.conversation_id && conversation.contact_id == configuration.contact_id &&
            Contact.exists?(id: contact_id, account_id: conversation.account_id)
    raise MemberRejected, 'owner_shadow_media_scope_invalid' unless valid

    contact_id
  end

  def authorize!
    valid = actor.is_a?(AgentBot) && actor.id == configuration.reader_agent_bot_id &&
            actor.account_id == configuration.account_id && conversation.account_id == configuration.account_id &&
            conversation.inbox_id == configuration.inbox_id
    raise Forbidden, 'owner_shadow_media_actor_forbidden' unless valid
  end

  def exact_query_values(pairs, expected_keys)
    keys = pairs.map(&:first)
    raise InvalidRequest, 'owner_shadow_media_query_invalid' unless keys.sort == expected_keys && keys.uniq.length == expected_keys.length

    pairs.to_h
  end

  def decoded_query_pairs(raw_query)
    valid = raw_query.is_a?(String) && raw_query.bytesize.between?(1, MAX_QUERY_BYTES)
    raise InvalidRequest, 'owner_shadow_media_query_invalid' unless valid

    URI.decode_www_form(raw_query, Encoding::UTF_8)
  end

  def parse_message_ids(raw_message_ids)
    valid = raw_message_ids.is_a?(String) && raw_message_ids.match?(/\A[1-9]\d*(?:,[1-9]\d*){0,31}\z/)
    raise InvalidRequest, 'owner_shadow_media_query_invalid' unless valid

    message_ids = raw_message_ids.split(',').map { |value| strict_database_id(value) }
    raise InvalidRequest, 'owner_shadow_media_query_invalid' unless message_ids.uniq.length == message_ids.length

    message_ids
  end

  def parse_attachment_refs(raw_attachment_refs)
    raise InvalidRequest, 'owner_shadow_media_query_invalid' unless raw_attachment_refs.is_a?(String)

    raw_refs = raw_attachment_refs.split(',', -1)
    valid = raw_refs.length.between?(1, MAX_ATTACHMENT_COUNT) && raw_refs.uniq.length == raw_refs.length
    raise InvalidRequest, 'owner_shadow_media_query_invalid' unless valid

    raw_refs.map { |attachment_ref| parse_attachment_ref(attachment_ref) }
  end

  def parse_attachment_ref(attachment_ref)
    match = ATTACHMENT_REF.match(attachment_ref)
    raise InvalidRequest, 'owner_shadow_media_query_invalid' unless match

    ordinal = strict_database_id(match[2])
    raise InvalidRequest, 'owner_shadow_media_query_invalid' if ordinal > MAX_ATTACHMENT_COUNT

    { attachment_ref: attachment_ref, message_id: strict_database_id(match[1]), ordinal: ordinal }
  end

  def strict_database_id(value)
    raise InvalidRequest, 'owner_shadow_media_query_invalid' unless value.is_a?(String) && value.match?(/\A[1-9]\d*\z/)

    parsed = Integer(value, 10)
    raise InvalidRequest, 'owner_shadow_media_query_invalid' unless parsed <= MAX_DATABASE_INTEGER

    parsed
  end

  def exact_messages(message_ids, contact_id)
    messages = Message.where(
      id: message_ids,
      account_id: conversation.account_id,
      inbox_id: conversation.inbox_id,
      conversation_id: conversation.id
    ).select(:id, :message_type, :private, :sender_type, :sender_id, :content_attributes).to_a
    raise MemberNotFound, 'owner_shadow_media_member_not_found' unless messages.length == message_ids.length

    messages.each do |message|
      raise MemberRejected, 'owner_shadow_media_member_invalid' unless valid_message?(message, contact_id)
    end
    messages.index_by(&:id)
  end

  def valid_message?(message, contact_id)
    [
      message.incoming?, !message.private?, message.sender_type == 'Contact', message.sender_id == contact_id,
      message.deleted.nil? || message.deleted == false
    ].all?
  end

  def validate_reference_messages!(attachment_refs, messages)
    valid = attachment_refs.all? { |reference| messages.key?(reference.fetch(:message_id)) }
    raise MemberRejected, 'owner_shadow_media_reference_scope_invalid' unless valid
  end

  def attachment_hash(reference, messages)
    message = messages.fetch(reference.fetch(:message_id))
    attachment = exact_attachment(message, reference.fetch(:ordinal))
    content_type, file_size = attachment_blob_metadata(attachment)

    {
      attachment_ref: reference.fetch(:attachment_ref), attachment_id: attachment.id,
      message_id: message.id, ordinal: reference.fetch(:ordinal), file_type: attachment.file_type,
      content_type: content_type, data_url: signed_media_url(attachment),
      file_size: file_size
    }
  end

  def exact_attachment(message, ordinal)
    attachment = message.attachments.reorder(:id).offset(ordinal - 1).first
    raise MemberNotFound, 'owner_shadow_media_attachment_not_found' unless attachment

    valid = [
      attachment.account_id == conversation.account_id,
      FILE_TYPES.include?(attachment.file_type),
      attachment.file.attached?
    ].all?
    raise MemberRejected, 'owner_shadow_media_attachment_invalid' unless valid

    attachment
  end

  def attachment_blob_metadata(attachment)
    content_type = attachment.file.content_type.to_s.split(';', 2).first.to_s.strip.downcase
    file_size = attachment.file.byte_size
    valid = content_type.present? && file_size.positive? && file_size <= MAX_ATTACHMENT_BYTES
    raise MemberRejected, 'owner_shadow_media_attachment_invalid' unless valid

    [content_type, file_size]
  end

  def signed_media_url(attachment)
    frontend_origin.signed_active_storage_url(attachment.file)
  rescue MogadraAi::OwnerShadowMediaOrigin::Invalid
    raise MemberRejected, 'owner_shadow_media_attachment_url_invalid'
  end
end
