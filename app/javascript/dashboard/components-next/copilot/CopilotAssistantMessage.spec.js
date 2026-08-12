import { flushPromises, mount } from '@vue/test-utils';
import Button from 'dashboard/components-next/button/Button.vue';
import CopilotAssistantMessage from './CopilotAssistantMessage.vue';

const mocks = vi.hoisted(() => ({
  copyTextToClipboard: vi.fn(),
  useAlert: vi.fn(),
}));

vi.mock('shared/helpers/clipboard', () => ({
  copyTextToClipboard: mocks.copyTextToClipboard,
}));

vi.mock('dashboard/composables', () => ({
  useAlert: mocks.useAlert,
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

const message = {
  content: 'Draft reply for the customer.',
  reply_suggestion: true,
  conversation_summary: 'Customer needs a flight date change.',
  detected_intent: 'flight change',
  sentiment: 'urgent',
  missing_information: ['Booking reference', 'New travel date'],
  next_safe_action: 'Verify the booking owner and fare rules.',
  safety_warnings: ['Do not change or charge the booking without approval.'],
};

const mountComponent = (props = {}) =>
  mount(CopilotAssistantMessage, {
    props: {
      isLastMessage: true,
      message,
      ...props,
    },
    global: {
      mocks: { $t: key => key },
      directives: {
        dompurifyHtml: {
          mounted(element, binding) {
            element.textContent = binding.value;
          },
        },
      },
    },
  });

describe('CopilotAssistantMessage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.copyTextToClipboard.mockResolvedValue();
  });

  it('shows structured staff context and safety guidance', () => {
    const wrapper = mountComponent();

    expect(wrapper.text()).toContain(message.conversation_summary);
    expect(wrapper.text()).toContain(message.detected_intent);
    expect(wrapper.text()).toContain(message.sentiment);
    expect(wrapper.text()).toContain('Booking reference');
    expect(wrapper.text()).toContain(message.next_safe_action);
    expect(wrapper.text()).toContain(message.safety_warnings[0]);
    expect(wrapper.text()).toContain('CAPTAIN.COPILOT.STAFF_ONLY');
  });

  it('copies a suggested draft without inserting or sending it', async () => {
    const wrapper = mountComponent();
    const copyDraftButton = wrapper
      .findAllComponents(Button)
      .find(button => button.props('label') === 'CAPTAIN.COPILOT.COPY_DRAFT');

    await copyDraftButton.trigger('click');
    await flushPromises();

    expect(mocks.copyTextToClipboard).toHaveBeenCalledWith(message.content);
    expect(mocks.useAlert).toHaveBeenCalledWith('CAPTAIN.COPILOT.DRAFT_COPIED');
    expect(wrapper.emitted('send')).toBeUndefined();
    expect(wrapper.emitted('insertIntoEditor')).toBeUndefined();
  });

  it('does not offer draft copy for non-draft analysis', () => {
    const wrapper = mountComponent({
      message: { ...message, reply_suggestion: false },
    });

    expect(
      wrapper
        .findAllComponents(Button)
        .some(button => button.props('label') === 'CAPTAIN.COPILOT.COPY_DRAFT')
    ).toBe(false);
  });
});
