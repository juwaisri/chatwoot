import {
  filterDuplicateSourceMessages,
  isMogadraAiSuggestedReply,
  isMogadraAiWorking,
  getLastMessage,
  getReadMessages,
  getUnreadMessages,
} from '../conversationHelper';
import {
  conversationData,
  lastMessageData,
  readMessagesData,
  unReadMessagesData,
} from './fixtures/conversationFixtures';

describe('conversationHelper', () => {
  describe('#isMogadraAiWorking', () => {
    const now = 1_800_000_000_000;
    const chat = overrides => ({
      messages: [],
      meta: { assignee: null },
      last_non_activity_message: {
        id: 10,
        message_type: 0,
        private: false,
        created_at: now / 1000 - 20,
      },
      ...overrides,
    });

    it('shows while a fresh customer message is waiting without a human owner', () => {
      expect(isMogadraAiWorking(chat(), now)).toBe(true);
    });

    it('stops for a human assignment, an AI reply, or an old inbound message', () => {
      expect(
        isMogadraAiWorking(
          chat({ meta: { assignee: { id: 7, type: 'user' } } }),
          now
        )
      ).toBe(false);
      expect(
        isMogadraAiWorking(
          chat({
            last_non_activity_message: {
              message_type: 1,
              created_at: now / 1000 - 5,
            },
          }),
          now
        )
      ).toBe(false);
      expect(
        isMogadraAiWorking(
          chat({
            last_non_activity_message: {
              message_type: 0,
              created_at: now / 1000 - 91,
            },
          }),
          now
        )
      ).toBe(false);
    });

    it('does not mistake the Mogadra AgentBot serializer for a human', () => {
      expect(
        isMogadraAiWorking(
          chat({
            meta: { assignee: { id: 1, type: 'agent_bot' } },
          }),
          now
        )
      ).toBe(true);
    });
  });

  describe('#isMogadraAiSuggestedReply', () => {
    it('hides Mogadra AI suggestion notes even when Chatwoot records a User sender', () => {
      expect(
        isMogadraAiSuggestedReply({
          private: true,
          sender: { type: 'user' },
          content: '🤖 **Suggested reply**\n\nDraft for staff',
        })
      ).toBe(true);
    });

    it('keeps normal private notes and customer-visible messages', () => {
      expect(
        isMogadraAiSuggestedReply({
          private: true,
          content: '@Ahmad please review',
        })
      ).toBe(false);
      expect(
        isMogadraAiSuggestedReply({
          private: false,
          content: '🤖 **Suggested reply**',
        })
      ).toBe(false);
    });
  });

  describe('#filterDuplicateSourceMessages', () => {
    it('returns messages without duplicate source_id and all messages without source_id', () => {
      const input = [
        { source_id: null, id: 1 },
        { source_id: '', id: 2 },
        { id: 3 },
        { source_id: 'wa_1', id: 4 },
        { source_id: 'wa_1', id: 5 },
        { source_id: 'wa_1', id: 6 },
        { source_id: 'wa_2', id: 7 },
        { source_id: 'wa_2', id: 8 },
        { source_id: 'wa_3', id: 9 },
      ];
      const expected = [
        { source_id: null, id: 1 },
        { source_id: '', id: 2 },
        { id: 3 },
        { source_id: 'wa_1', id: 4 },
        { source_id: 'wa_2', id: 7 },
        { source_id: 'wa_3', id: 9 },
      ];
      expect(filterDuplicateSourceMessages(input)).toEqual(expected);
    });
  });

  describe('#readMessages', () => {
    it('should return read messages if conversation is passed', () => {
      expect(
        getReadMessages(
          conversationData.messages,
          conversationData.agent_last_seen_at
        )
      ).toEqual(readMessagesData);
    });
  });

  describe('#unReadMessages', () => {
    it('should return unread messages if conversation is passed', () => {
      expect(
        getUnreadMessages(
          conversationData.messages,
          conversationData.agent_last_seen_at
        )
      ).toEqual(unReadMessagesData);
    });
  });

  describe('#lastMessage', () => {
    it('never uses a hidden Mogadra AI suggestion as the conversation preview', () => {
      const customerMessage = {
        id: 10,
        content: 'Customer message',
        message_type: 0,
        created_at: 10,
      };
      const hiddenSuggestion = {
        id: 11,
        content: '🤖 **Suggested reply**\n\nDraft',
        message_type: 1,
        private: true,
        created_at: 11,
      };

      expect(
        getLastMessage({
          messages: [customerMessage, hiddenSuggestion],
          last_non_activity_message: hiddenSuggestion,
        })
      ).toEqual(customerMessage);
    });

    it("should return last activity message if both api and store doesn't have other messages", () => {
      const testConversation = {
        messages: [conversationData.messages[0]],
        last_non_activity_message: null,
      };
      expect(getLastMessage(testConversation)).toEqual(
        testConversation.messages[0]
      );
    });

    it('should return message from store if store has latest message', () => {
      const testConversation = {
        messages: [],
        last_non_activity_message: lastMessageData,
      };
      expect(getLastMessage(testConversation)).toEqual(lastMessageData);
    });

    it('should return last non activity message from store if api value is empty', () => {
      const testConversation = {
        messages: [conversationData.messages[0], conversationData.messages[1]],
        last_non_activity_message: null,
      };
      expect(getLastMessage(testConversation)).toEqual(
        testConversation.messages[1]
      );
    });

    it("should return last non activity message from store if store doesn't have any messages", () => {
      const testConversation = {
        messages: [conversationData.messages[1], conversationData.messages[2]],
        last_non_activity_message: conversationData.messages[0],
      };
      expect(getLastMessage(testConversation)).toEqual(
        testConversation.messages[1]
      );
    });
  });
});
