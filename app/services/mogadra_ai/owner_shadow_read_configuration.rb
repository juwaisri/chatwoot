class MogadraAi::OwnerShadowReadConfiguration
  class UnreadyError < StandardError; end

  INTEGER_ENV = {
    contact_id: 'MOGADRA_AI_OWNER_SHADOW_CONTACT_ID',
    conversation_id: 'MOGADRA_AI_OWNER_SHADOW_CONVERSATION_ID'
  }.freeze

  attr_reader :account_id, :inbox_id, :reader_agent_bot_id, *INTEGER_ENV.keys

  def self.load!
    burst_configuration = MogadraAi::BurstContentConfiguration.load!
    values = INTEGER_ENV.to_h do |attribute, env_name|
      raw = ENV.fetch(env_name, '')
      value = Integer(raw, 10)
      raise UnreadyError, "#{env_name.downcase}_invalid" unless value.positive?

      [attribute, value]
    rescue ArgumentError
      raise UnreadyError, "#{env_name.downcase}_invalid"
    end

    new(
      account_id: burst_configuration.account_id,
      inbox_id: burst_configuration.inbox_id,
      reader_agent_bot_id: burst_configuration.reader_agent_bot_id,
      **values
    )
  rescue MogadraAi::BurstContentConfiguration::UnreadyError => e
    raise UnreadyError, e.message
  end

  def self.frontend_origin!
    MogadraAi::BurstContentConfiguration.frontend_origin!
  rescue MogadraAi::BurstContentConfiguration::UnreadyError => e
    raise UnreadyError, e.message
  end

  def initialize(account_id:, inbox_id:, reader_agent_bot_id:, contact_id:, conversation_id:)
    @account_id = account_id
    @inbox_id = inbox_id
    @reader_agent_bot_id = reader_agent_bot_id
    @contact_id = contact_id
    @conversation_id = conversation_id
  end
end
