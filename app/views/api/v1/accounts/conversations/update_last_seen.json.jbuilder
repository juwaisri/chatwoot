json.id @conversation.display_id
json.agent_last_seen_at @conversation.agent_last_seen_at.to_i
json.assignee_last_seen_at @conversation.assignee_last_seen_at.to_i
json.unread_count @conversation.unread_incoming_messages.count
