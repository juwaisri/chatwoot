class MogadraAi::BurstContentConfiguration
  class UnreadyError < StandardError; end

  attr_reader :account_id, :inbox_id, :agent_bot_id, :office_team_id, :bot_team_id

  def self.load!
    raise UnreadyError, 'mogadra_ai_burst_content_disabled' unless ENV.fetch('MOGADRA_AI_BURST_CONTENT_ENABLED', 'false') == 'true'

    ownership = MogadraAi::OwnershipMirrorConfiguration.load!
    new(
      account_id: ownership.account_id,
      inbox_id: ownership.inbox_id,
      agent_bot_id: ownership.agent_bot_id,
      office_team_id: ownership.office_team_id,
      bot_team_id: ownership.bot_team_id
    )
  rescue MogadraAi::OwnershipMirrorConfiguration::UnreadyError => e
    raise UnreadyError, e.message
  end

  def initialize(account_id:, inbox_id:, agent_bot_id:, office_team_id:, bot_team_id:)
    @account_id = account_id
    @inbox_id = inbox_id
    @agent_bot_id = agent_bot_id
    @office_team_id = office_team_id
    @bot_team_id = bot_team_id
  end
end
