require 'rails_helper'

RSpec.describe Conversation do
  around do |example|
    with_modified_env(MOGADRA_TWO_STATE_CONVERSATIONS: 'true') { example.run }
  end

  let(:conversation) { create(:conversation, status: :open) }

  it 'normalizes pending to open' do
    conversation.update!(status: :pending)

    expect(conversation.reload.status).to eq('open')
  end

  it 'normalizes snoozed to open and clears the snooze timestamp' do
    conversation.update!(status: :snoozed, snoozed_until: 1.day.from_now)

    conversation.reload
    expect(conversation.status).to eq('open')
    expect(conversation.snoozed_until).to be_nil
  end

  it 'preserves resolved' do
    conversation.update!(status: :resolved)

    expect(conversation.reload.status).to eq('resolved')
  end

  it 'keeps an agent-bot assignment open' do
    agent_bot = create(:agent_bot, account: conversation.account)
    conversation.reload

    Conversations::AssignmentService.new(
      conversation: conversation,
      assignee_id: agent_bot.id,
      assignee_type: 'AgentBot'
    ).perform

    conversation.reload
    expect(conversation.assignee_agent_bot_id).to eq(agent_bot.id)
    expect(conversation.status).to eq('open')
  end

  it 'creates active agent-bot inbox conversations as open' do
    bot_inbox = create(:agent_bot_inbox)

    created_conversation = create(:conversation, inbox: bot_inbox.inbox)

    expect(created_conversation.status).to eq('open')
    expect(created_conversation.assignee_agent_bot).to eq(bot_inbox.agent_bot)
  end
end
