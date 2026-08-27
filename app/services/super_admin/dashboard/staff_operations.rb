class SuperAdmin::Dashboard::StaffOperations
  STAFF_ACTIVITY_WINDOW = 24.hours

  def initialize(now: Time.current)
    @now = now
  end

  def build
    account_users = active_account_users
    return empty_result if account_users.empty?

    staff_data = staff_data_for(account_users)
    agents = build_agents(account_users, staff_data)

    {
      summary: queue_summary(staff_data[:openConversations], agents),
      agents: agents,
      activityWindowHours: STAFF_ACTIVITY_WINDOW.in_hours.to_i,
      refreshedAt: @now.iso8601
    }
  end

  private

  attr_reader :now

  def active_account_users
    AccountUser.joins(:account).merge(Account.active).includes(:account, :user).order('users.name ASC')
  end

  def staff_activity_range
    (now - STAFF_ACTIVITY_WINDOW)..now
  end

  def staff_data_for(account_users)
    account_ids = account_users.map(&:account_id)
    user_ids = account_users.map(&:user_id)
    open_conversations = Conversation.open.where(account_id: account_ids)

    {
      openConversations: open_conversations,
      openCounts: open_conversations.where(assignee_id: user_ids).group(:account_id, :assignee_id).count,
      unattendedCounts: open_conversations.unattended.where(assignee_id: user_ids).group(:account_id, :assignee_id).count,
      replyCounts: staff_replies(account_ids, user_ids),
      resolutionCounts: staff_resolutions(account_ids, user_ids),
      firstResponseTimes: staff_first_response_times(account_ids, user_ids)
    }
  end

  def staff_replies(account_ids, user_ids)
    Message.outgoing.unscope(:order)
           .where(account_id: account_ids, sender_type: 'User', sender_id: user_ids, private: false, created_at: staff_activity_range)
           .group(:account_id, :sender_id)
           .count
  end

  def staff_resolutions(account_ids, user_ids)
    ReportingEvent.where(
      account_id: account_ids,
      user_id: user_ids,
      name: 'conversation_resolved',
      created_at: staff_activity_range
    ).group(:account_id, :user_id).count
  end

  def staff_first_response_times(account_ids, user_ids)
    ReportingEvent.where(
      account_id: account_ids,
      user_id: user_ids,
      name: 'first_response',
      created_at: staff_activity_range
    ).group(:account_id, :user_id).average(:value)
  end

  def build_agents(account_users, staff_data)
    agents = account_users.map { |account_user| build_agent(account_user, staff_data) }

    agents.sort_by { |agent| [-agent[:openConversations], -agent[:unattendedConversations], agent[:name].downcase] }
  end

  def build_agent(account_user, staff_data)
    key = [account_user.account_id, account_user.user_id]
    {
      id: "#{account_user.account_id}-#{account_user.user_id}",
      name: account_user.user.name,
      accountName: account_user.account.name,
      availability: account_user.availability_status,
      openConversations: staff_data[:openCounts].fetch(key, 0),
      unattendedConversations: staff_data[:unattendedCounts].fetch(key, 0),
      replies: staff_data[:replyCounts].fetch(key, 0),
      resolved: staff_data[:resolutionCounts].fetch(key, 0),
      averageFirstResponseTime: staff_data[:firstResponseTimes][key]&.to_f
    }
  end

  def queue_summary(open_conversations, agents)
    availability_counts = agents.group_by { |agent| agent[:availability] }.transform_values(&:count)

    {
      openConversations: open_conversations.count,
      staffAssignedConversations: open_conversations.where.not(assignee_id: nil).count,
      unassignedConversations: open_conversations.unassigned.count,
      unattendedConversations: open_conversations.unattended.count,
      staffOnline: availability_counts.fetch('online', 0),
      staffBusy: availability_counts.fetch('busy', 0),
      staffOffline: availability_counts.fetch('offline', 0)
    }
  end

  def empty_result
    {
      summary: {
        openConversations: 0,
        staffAssignedConversations: 0,
        unassignedConversations: 0,
        unattendedConversations: 0,
        staffOnline: 0,
        staffBusy: 0,
        staffOffline: 0
      },
      agents: [],
      activityWindowHours: STAFF_ACTIVITY_WINDOW.in_hours.to_i,
      refreshedAt: now.iso8601
    }
  end
end
