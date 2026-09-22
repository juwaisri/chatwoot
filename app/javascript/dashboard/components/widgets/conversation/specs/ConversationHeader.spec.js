import { shallowMount } from '@vue/test-utils';
import ConversationHeader from '../ConversationHeader.vue';

vi.mock('../../BackButton.vue', () => ({ default: { template: '<div />' } }));

const mocks = vi.hoisted(() => ({ contact: {}, chat: {} }));
vi.mock('vuex', async importOriginal => ({
  ...(await importOriginal()),
  useStore: () => ({
    getters: {
      getSelectedChat: mocks.chat,
      getCurrentAccountId: 1,
      getCurrentRole: 'agent',
      'contacts/getContact': () => mocks.contact,
      'inboxes/getInbox': () => ({}),
      'inboxes/getInboxes': [],
    },
  }),
}));
vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => ({ params: {} }),
}));
vi.mock('dashboard/helper/URLHelper', () => ({
  conversationListPageURL: () => '/',
}));
vi.mock('../MoreActions.vue', () => ({ default: { template: '<div />' } }));
vi.mock('../ConversationCallButton.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock('../components/SLACardLabel.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock('dashboard/composables/useInbox', () => ({
  useInbox: () => ({ isAWebWidgetInbox: { value: false } }),
}));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

const render = () =>
  shallowMount(ConversationHeader, {
    props: { chat: mocks.chat },
    global: { mocks: { $t: key => key }, directives: { tooltip: {} } },
  });

describe('ConversationHeader customer phone', () => {
  beforeEach(() => {
    mocks.contact = { name: 'Example customer', phone_number: '+96550000000' };
    mocks.chat = { id: 42, status: 'open', meta: { sender: { id: 1 } } };
  });

  it('shows the full selectable phone for ordinary agents, independently of the sidebar', () => {
    const phone = render().find('[data-testid="customer-phone"]');
    expect(phone.exists()).toBe(true);
    expect(phone.text()).toBe('+96550000000');
    expect(phone.attributes('dir')).toBe('ltr');
    expect(phone.classes()).toContain('select-text');
    expect(phone.classes()).not.toContain('truncate');
  });

  it('uses the conversation sender while the full contact is loading', () => {
    mocks.contact = {};
    mocks.chat.meta.sender.phone_number = '+96550000001';
    expect(render().find('[data-testid="customer-phone"]').text()).toBe(
      '+96550000001'
    );
  });

  it('prefers the current contact phone over the conversation snapshot', () => {
    mocks.chat.meta.sender.phone_number = '+96550000001';
    expect(render().find('[data-testid="customer-phone"]').text()).toBe(
      '+96550000000'
    );
  });

  it('does not invent a number for contacts without one', () => {
    mocks.contact.phone_number = null;
    expect(render().find('[data-testid="customer-phone"]').exists()).toBe(
      false
    );
  });
});
