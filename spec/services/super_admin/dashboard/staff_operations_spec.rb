require 'rails_helper'

RSpec.describe SuperAdmin::Dashboard::StaffOperations do
  describe '#build' do
    let(:now) { Time.zone.parse('2026-08-27 18:00:00 UTC') }
    let(:account) { create(:account, name: 'Office') }
    let(:agent) { create(:user, name: 'Amina', account: account, auto_offline: false) }
    let(:busy_agent) { create(:user, name: 'Bilal', account: account, auto_offline: false) }

    before do
      account.account_users.find_by!(user: agent).update!(availability: :online)
      account.account_users.find_by!(user: busy_agent).update!(availability: :busy)

      create(:conversation, account: account, assignee: agent, status: :open)
      create(:conversation, account: account, assignee: agent, status: :open, waiting_since: now - 5.minutes)
      create(:conversation, account: account, status: :open)
      create(:conversation, account: account, assignee: busy_agent, status: :pending)

      conversation = create(:conversation, account: account, assignee: agent, status: :open)
      create(
        :message,
        account: account,
        conversation: conversation,
        inbox: conversation.inbox,
        sender: agent,
        message_type: :outgoing,
        private: false,
        created_at: now - 1.hour
      )
      create(
        :reporting_event,
        account: account,
        user: agent,
        conversation: conversation,
        inbox: conversation.inbox,
        name: 'conversation_resolved',
        created_at: now - 1.hour
      )
      create(
        :reporting_event,
        account: account,
        user: agent,
        conversation: conversation,
        inbox: conversation.inbox,
        name: 'first_response',
        value: 120,
        created_at: now - 1.hour
      )
    end

    it 'combines live staffing and the last day of staff activity by account' do
      result = described_class.new(now: now).build

      expect(result[:summary]).to include(
        openConversations: 4,
        staffAssignedConversations: 3,
        unassignedConversations: 1,
        unattendedConversations: 3,
        staffOnline: 1,
        staffBusy: 1,
        staffOffline: 0
      )
      expect(result[:activityWindowHours]).to eq(24)
      expect(result[:refreshedAt]).to eq(now.iso8601)

      amina = result[:agents].find { |staff| staff[:name] == 'Amina' }
      expect(amina).to include(
        accountName: 'Office',
        availability: 'online',
        openConversations: 3,
        unattendedConversations: 2,
        replies: 1,
        resolved: 1,
        averageFirstResponseTime: 120.0
      )
    end

    it 'does not include suspended-account staff in the operations overview' do
      suspended_account = create(:account, status: :suspended)
      suspended_agent = create(:user, name: 'Suspended staff', account: suspended_account, auto_offline: false)
      create(:conversation, account: suspended_account, assignee: suspended_agent, status: :open)

      result = described_class.new(now: now).build

      expect(result[:agents].map { |staff| staff[:name] }).not_to include('Suspended staff')
      expect(result[:summary][:openConversations]).to eq(4)
    end
  end
end
