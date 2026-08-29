require 'rails_helper'

RSpec.describe MogadraAi::OwnerShadowReadConfiguration do
  let(:environment) do
    {
      'MOGADRA_AI_BURST_CONTENT_ENABLED' => 'true',
      'MOGADRA_AI_BURST_CONTENT_ACCOUNT_ID' => '2',
      'MOGADRA_AI_BURST_CONTENT_INBOX_ID' => '9',
      'MOGADRA_AI_BURST_CONTENT_READER_AGENT_BOT_ID' => '31',
      'MOGADRA_AI_OWNERSHIP_AGENT_BOT_ID' => '32',
      'MOGADRA_AI_OWNER_SHADOW_CONTACT_ID' => '1',
      'MOGADRA_AI_OWNER_SHADOW_CONVERSATION_ID' => '28389'
    }
  end

  it 'loads the exact account, inbox, reader, contact and conversation scope' do
    configuration = with_modified_env(environment) { described_class.load! }

    expect(configuration).to have_attributes(
      account_id: 2,
      inbox_id: 9,
      reader_agent_bot_id: 31,
      contact_id: 1,
      conversation_id: 28_389
    )
  end

  it 'fails closed when either exact owner scope value is missing or malformed' do
    invalid_environments = [
      environment.except('MOGADRA_AI_OWNER_SHADOW_CONTACT_ID'),
      environment.except('MOGADRA_AI_OWNER_SHADOW_CONVERSATION_ID'),
      environment.merge('MOGADRA_AI_OWNER_SHADOW_CONTACT_ID' => '0'),
      environment.merge('MOGADRA_AI_OWNER_SHADOW_CONVERSATION_ID' => '28389x')
    ]

    invalid_environments.each do |invalid_environment|
      expect do
        with_modified_env(invalid_environment) { described_class.load! }
      end.to raise_error(described_class::UnreadyError), invalid_environment.keys.join(',')
    end
  end

  it 'inherits the burst-reader writer-collision and disabled fail-closed checks' do
    invalid_environments = [
      environment.merge('MOGADRA_AI_BURST_CONTENT_ENABLED' => 'false'),
      environment.merge('MOGADRA_AI_OWNERSHIP_AGENT_BOT_ID' => '31')
    ]

    invalid_environments.each do |invalid_environment|
      expect do
        with_modified_env(invalid_environment) { described_class.load! }
      end.to raise_error(described_class::UnreadyError), invalid_environment.keys.join(',')
    end
  end
end
