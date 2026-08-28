class MogadraAi::BurstContentConfiguration
  class UnreadyError < StandardError; end

  INTEGER_ENV = {
    account_id: 'MOGADRA_AI_BURST_CONTENT_ACCOUNT_ID',
    inbox_id: 'MOGADRA_AI_BURST_CONTENT_INBOX_ID',
    reader_agent_bot_id: 'MOGADRA_AI_BURST_CONTENT_READER_AGENT_BOT_ID'
  }.freeze
  OWNERSHIP_WRITER_ID_ENV = 'MOGADRA_AI_OWNERSHIP_AGENT_BOT_ID'.freeze

  attr_reader(*INTEGER_ENV.keys)

  def self.load!
    raise UnreadyError, 'mogadra_ai_burst_content_disabled' unless ENV.fetch('MOGADRA_AI_BURST_CONTENT_ENABLED', 'false') == 'true'

    values = INTEGER_ENV.to_h do |attribute, env_name|
      raw = ENV.fetch(env_name, '')
      value = Integer(raw, 10)
      raise UnreadyError, "#{env_name.downcase}_invalid" unless value.positive?

      [attribute, value]
    rescue ArgumentError
      raise UnreadyError, "#{env_name.downcase}_invalid"
    end

    ownership_writer_id = optional_positive_integer(ENV.fetch(OWNERSHIP_WRITER_ID_ENV, ''))
    raise UnreadyError, 'mogadra_ai_burst_content_reader_writer_collision' if ownership_writer_id == values.fetch(:reader_agent_bot_id)

    new(**values)
  end

  # This identity remains recognizable while reads are disabled so the generic
  # AgentBot API allowlist cannot accidentally restore write access.
  def self.reader_agent_bot?(actor)
    reader_id = optional_positive_integer(ENV.fetch(INTEGER_ENV.fetch(:reader_agent_bot_id), ''))
    reader_id.present? && actor.is_a?(AgentBot) && actor.id == reader_id
  end

  def self.frontend_origin!
    MogadraAi::OwnerShadowMediaOrigin.parse!(ENV.fetch('FRONTEND_URL', '')).to_s
  rescue MogadraAi::OwnerShadowMediaOrigin::Invalid
    raise UnreadyError, 'mogadra_ai_burst_content_frontend_origin_invalid'
  end

  def self.route_accessible?(actor:, account_id:, conversation_display_id:)
    return false unless reader_agent_bot?(actor)

    requested_account_id = optional_positive_integer(account_id.to_s)
    requested_conversation_id = optional_positive_integer(conversation_display_id.to_s)
    configured_account_id = optional_positive_integer(ENV.fetch(INTEGER_ENV.fetch(:account_id), ''))
    configured_inbox_id = optional_positive_integer(ENV.fetch(INTEGER_ENV.fetch(:inbox_id), ''))
    return false unless requested_account_id.present? && requested_account_id == configured_account_id && requested_conversation_id.present?

    inbox_id = Conversation.where(account_id: requested_account_id, display_id: requested_conversation_id).pick(:inbox_id)
    inbox_id.present? && inbox_id == configured_inbox_id
  end

  def self.optional_positive_integer(raw)
    return unless raw.is_a?(String) && raw.present?

    value = Integer(raw, 10)
    value if value.positive?
  rescue ArgumentError
    nil
  end
  private_class_method :optional_positive_integer

  def initialize(account_id:, inbox_id:, reader_agent_bot_id:)
    @account_id = account_id
    @inbox_id = inbox_id
    @reader_agent_bot_id = reader_agent_bot_id
  end
end
