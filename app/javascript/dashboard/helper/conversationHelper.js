/**
 * Determines the last non-activity message between store and API messages.
 * @param {Object} messageInStore - The last non-activity message from the store.
 * @param {Object} messageFromAPI - The last non-activity message from the API.
 * @returns {Object} The latest non-activity message.
 */
const getLastNonActivityMessage = (messageInStore, messageFromAPI) => {
  // If both API value and store value for last non activity message
  // are available, then return the latest one.
  if (messageInStore && messageFromAPI) {
    return messageInStore.created_at >= messageFromAPI.created_at
      ? messageInStore
      : messageFromAPI;
  }
  // Otherwise, return whichever is available
  return messageInStore || messageFromAPI;
};

/** Mogadra Chat-AI drafts are implementation notes, never staff messages. */
export const isMogadraAiSuggestedReply = message =>
  message?.private === true &&
  /^\s*🤖\s*\*{0,2}Suggested reply\*{0,2}/i.test(
    String(message?.content || '')
  );

export const filterMogadraAiSuggestedReplies = (messages = []) =>
  messages.filter(message => !isMogadraAiSuggestedReply(message));

/**
 * Filters out duplicate source messages from an array of messages.
 * @param {Array} messages - The array of messages to filter.
 * @returns {Array} An array of messages without duplicates.
 */
export const filterDuplicateSourceMessages = (messages = []) => {
  const messagesWithoutDuplicates = [];
  // We cannot use Map or any short hand method as it returns the last message with the duplicate ID
  // We should return the message with smaller id when there is a duplicate
  messages.forEach(m1 => {
    if (m1.source_id) {
      const index = messagesWithoutDuplicates.findIndex(
        m2 => m1.source_id === m2.source_id
      );

      if (index < 0) {
        messagesWithoutDuplicates.push(m1);
      }
    } else {
      messagesWithoutDuplicates.push(m1);
    }
  });
  return messagesWithoutDuplicates;
};

/**
 * Retrieves the last message from a conversation, prioritizing non-activity messages.
 * @param {Object} m - The conversation object containing messages.
 * @returns {Object} The last message of the conversation.
 */
export const getLastMessage = m => {
  const visibleMessages = filterMogadraAiSuggestedReplies(m.messages);
  const lastMessageIncludingActivity =
    visibleMessages[visibleMessages.length - 1];

  const nonActivityMessages = visibleMessages.filter(
    message => message.message_type !== 2
  );
  const lastNonActivityMessageInStore =
    nonActivityMessages[nonActivityMessages.length - 1];

  const lastNonActivityMessageFromAPI = isMogadraAiSuggestedReply(
    m.last_non_activity_message
  )
    ? null
    : m.last_non_activity_message;

  // If API value and store value for last non activity message
  // is empty, then return the last activity message
  if (!lastNonActivityMessageInStore && !lastNonActivityMessageFromAPI) {
    return lastMessageIncludingActivity;
  }

  return getLastNonActivityMessage(
    lastNonActivityMessageInStore,
    lastNonActivityMessageFromAPI
  );
};

const MOGADRA_AI_WORKING_WINDOW_MS = 90_000;

/**
 * Show staff a short, self-expiring signal while an unassigned customer turn
 * is waiting for Mogadra AI. This is derived from live conversation state, so
 * it cannot become a stale persisted flag after a restart.
 */
export const isMogadraAiWorking = (chat, nowMs = Date.now()) => {
  const assignee = chat?.meta?.assignee;
  const humanAssigned =
    assignee?.id && assignee.type !== 'agent_bot' && !assignee.bot_type;
  if (humanAssigned) return false;

  const lastMessage = getLastMessage(chat || {});
  if (!lastMessage || lastMessage.message_type !== 0 || lastMessage.private)
    return false;

  const createdAt = Number(lastMessage.created_at);
  if (!Number.isFinite(createdAt)) return false;
  const createdAtMs =
    createdAt > 1_000_000_000_000 ? createdAt : createdAt * 1000;
  const ageMs = nowMs - createdAtMs;
  return ageMs >= 0 && ageMs <= MOGADRA_AI_WORKING_WINDOW_MS;
};

/**
 * Filters messages that have been read by the agent.
 * @param {Array} messages - The array of messages to filter.
 * @param {number} agentLastSeenAt - The timestamp of when the agent last saw the messages.
 * @returns {Array} An array of read messages.
 */
export const getReadMessages = (messages, agentLastSeenAt) => {
  return messages.filter(
    message => message.created_at * 1000 <= agentLastSeenAt * 1000
  );
};

/**
 * Filters messages that have not been read by the agent.
 * @param {Array} messages - The array of messages to filter.
 * @param {number} agentLastSeenAt - The timestamp of when the agent last saw the messages.
 * @returns {Array} An array of unread messages.
 */
export const getUnreadMessages = (messages, agentLastSeenAt) => {
  return messages.filter(
    message => message.created_at * 1000 > agentLastSeenAt * 1000
  );
};
