require 'rails_helper'

RSpec.describe 'Super Admin dashboard', type: :request do
  let(:super_admin) { create(:super_admin) }
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, auto_offline: false) }

  before do
    Rails.cache.delete('super_admin:dashboard_stats')
  end

  after do
    Rails.cache.delete('super_admin:dashboard_stats')
  end

  describe 'GET /super_admin as JSON' do
    it 'rejects an unauthenticated request' do
      get '/super_admin', headers: { 'ACCEPT' => 'application/json' }

      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns the live staff operations data to a signed-in super admin' do
      account.account_users.find_by!(user: agent).update!(availability: :online)
      create(:conversation, account: account, assignee: agent, status: :open)
      sign_in(super_admin, scope: :super_admin)

      get '/super_admin', headers: { 'ACCEPT' => 'application/json' }

      expect(response).to have_http_status(:success)
      expect(response.parsed_body.fetch('staffOperations')).to include(
        'activityWindowHours' => 24,
        'summary' => include(
          'openConversations' => 1,
          'staffAssignedConversations' => 1,
          'staffOnline' => 1
        )
      )
    end
  end
end
