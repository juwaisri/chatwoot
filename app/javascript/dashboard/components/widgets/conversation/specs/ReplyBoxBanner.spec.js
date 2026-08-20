import { flushPromises, mount } from '@vue/test-utils';
import ReplyBoxBanner from '../ReplyBoxBanner.vue';

const mocks = vi.hoisted(() => ({
  dispatch: vi.fn(),
  useAlert: vi.fn(),
  getterValues: {},
}));

vi.mock('vuex', () => ({
  useStore: () => ({ dispatch: mocks.dispatch }),
}));

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: key => ({
    get value() {
      return mocks.getterValues[key];
    },
  }),
}));

vi.mock('dashboard/composables', () => ({
  useAlert: mocks.useAlert,
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, values = {}) =>
      [key, values.owner, values.time].filter(Boolean).join(':'),
  }),
}));

vi.mock('shared/helpers/timeHelper', () => ({
  dynamicTime: () => '20 minutes ago',
}));

const BannerStub = {
  props: {
    bannerMessage: { type: String, default: '' },
    actionButtonLabel: { type: String, default: '' },
    hasActionButton: { type: Boolean, default: false },
  },
  emits: ['primaryAction'],
  template: `
    <div>
      <span data-test="banner-message">{{ bannerMessage }}</span>
      <button
        v-if="hasActionButton"
        data-test="banner-action"
        @click="$emit('primaryAction')"
      >
        {{ actionButtonLabel }}
      </button>
    </div>
  `,
};

describe('ReplyBoxBanner', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.dispatch.mockResolvedValue();
    mocks.getterValues = {
      getSelectedChat: {
        id: 42,
        status: 'pending',
        waiting_since: 1_700_000_000,
        meta: { assignee: { id: 7, name: 'Another agent' } },
      },
      getCurrentUser: {
        id: 9,
        name: 'Current agent',
        avatar_url: 'agent.png',
      },
    };
  });

  const mountComponent = () =>
    mount(ReplyBoxBanner, {
      props: { message: '', isOnPrivateNote: false },
      global: {
        mocks: { $t: key => key },
        stubs: { Banner: BannerStub },
      },
    });

  it('shows pending ownership and waiting state before the agent starts typing', () => {
    const wrapper = mountComponent();

    expect(wrapper.get('[data-test="banner-message"]').text()).toBe(
      'CONVERSATION.BOT_HANDOFF_MESSAGE_WITH_WAIT:Another agent:20 minutes ago'
    );
    expect(wrapper.get('[data-test="banner-action"]').text()).toBe(
      'CONVERSATION.BOT_HANDOFF_ACTION'
    );
  });

  it('uses native status and assignment actions for an explicit takeover', async () => {
    const wrapper = mountComponent();

    await wrapper.get('[data-test="banner-action"]').trigger('click');
    await flushPromises();

    expect(mocks.dispatch).toHaveBeenCalledWith('toggleStatus', {
      conversationId: 42,
      status: 'open',
    });
    expect(mocks.dispatch).toHaveBeenCalledWith('setCurrentChatAssignee', {
      conversationId: 42,
      assignee: expect.objectContaining({ id: 9, name: 'Current agent' }),
      assigneeType: 'User',
    });
    expect(mocks.dispatch).toHaveBeenCalledWith('assignAgent', {
      conversationId: 42,
      agentId: 9,
    });
    expect(mocks.useAlert).toHaveBeenCalledWith(
      'CONVERSATION.BOT_HANDOFF_SUCCESS'
    );
  });
});
