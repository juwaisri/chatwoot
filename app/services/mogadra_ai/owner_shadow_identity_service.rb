require 'uri'

class MogadraAi::OwnerShadowIdentityService
  CAPABILITY_VERSION = 'mogadra_ai_owner_shadow_identity_v1'.freeze
  READ_CONTRACT = 'EXACT_OWNER_SHADOW_CONTACT_IDENTITY_ONLY'.freeze
  QUERY_KEYS = %w[contact_id inbox_id mode].freeze
  MAX_QUERY_BYTES = 512
  MAX_DATABASE_INTEGER = 2_147_483_647
  E164 = /\A\+[1-9]\d{6,14}\z/

  class InvalidRequest < StandardError; end
  class Forbidden < StandardError; end
  class IdentityRejected < StandardError; end

  def initialize(conversation:, actor:, configuration:)
    @conversation = conversation
    @actor = actor
    @configuration = configuration
  end

  def perform(raw_query:)
    authorize!
    values = exact_query_values(decoded_query_pairs(raw_query))
    raise InvalidRequest, 'owner_shadow_identity_query_invalid' unless values.fetch('mode') == 'identity'

    validate_scope!(values)
    exact_identity
  rescue ArgumentError, KeyError
    raise InvalidRequest, 'owner_shadow_identity_query_invalid'
  end

  private

  attr_reader :conversation, :actor, :configuration

  def exact_identity
    contact = Contact.where(id: configuration.contact_id, account_id: configuration.account_id).select(:id, :phone_number).take
    raise IdentityRejected, 'owner_shadow_identity_contact_invalid' unless contact
    raise IdentityRejected, 'owner_shadow_identity_phone_missing' if contact.phone_number.blank?
    raise IdentityRejected, 'owner_shadow_identity_phone_invalid' unless contact.phone_number.match?(E164)

    {
      capability_version: CAPABILITY_VERSION,
      read_contract: READ_CONTRACT,
      account_id: configuration.account_id,
      inbox_id: configuration.inbox_id,
      conversation_id: configuration.conversation_id,
      contact_id: configuration.contact_id,
      verified_phone_e164: contact.phone_number
    }
  end

  def authorize!
    valid = actor.is_a?(AgentBot) && actor.id == configuration.reader_agent_bot_id &&
            actor.account_id == configuration.account_id && conversation.account_id == configuration.account_id &&
            conversation.inbox_id == configuration.inbox_id
    raise Forbidden, 'owner_shadow_identity_actor_forbidden' unless valid
  end

  def validate_scope!(values)
    inbox_id = strict_database_id(values.fetch('inbox_id'))
    contact_id = strict_database_id(values.fetch('contact_id'))
    valid = inbox_id == configuration.inbox_id && contact_id == configuration.contact_id &&
            conversation.display_id == configuration.conversation_id && conversation.contact_id == configuration.contact_id
    raise IdentityRejected, 'owner_shadow_identity_scope_invalid' unless valid
  end

  def exact_query_values(pairs)
    keys = pairs.map(&:first)
    raise InvalidRequest, 'owner_shadow_identity_query_invalid' unless keys.sort == QUERY_KEYS && keys.uniq.length == QUERY_KEYS.length

    pairs.to_h
  end

  def decoded_query_pairs(raw_query)
    valid = raw_query.is_a?(String) && raw_query.bytesize.between?(1, MAX_QUERY_BYTES)
    raise InvalidRequest, 'owner_shadow_identity_query_invalid' unless valid

    URI.decode_www_form(raw_query, Encoding::UTF_8)
  end

  def strict_database_id(value)
    raise InvalidRequest, 'owner_shadow_identity_query_invalid' unless value.is_a?(String) && value.match?(/\A[1-9]\d*\z/)

    parsed = Integer(value, 10)
    raise InvalidRequest, 'owner_shadow_identity_query_invalid' unless parsed <= MAX_DATABASE_INTEGER

    parsed
  end
end
