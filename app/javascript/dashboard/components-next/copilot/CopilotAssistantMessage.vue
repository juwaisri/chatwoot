<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import MessageFormatter from 'shared/helpers/MessageFormatter.js';
import { copyTextToClipboard } from 'shared/helpers/clipboard';

import Button from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  isLastMessage: {
    type: Boolean,
    default: false,
  },
  message: {
    type: Object,
    required: true,
  },
});

const { t } = useI18n();
const hasEmptyMessageContent = computed(() => !props.message?.content);

const showCopyDraftButton = computed(() => {
  return (
    !hasEmptyMessageContent.value &&
    props.message.reply_suggestion &&
    props.isLastMessage
  );
});

const messageContent = computed(() => {
  const formatter = new MessageFormatter(props.message.content);
  return formatter.formattedMessage;
});

const missingInformation = computed(() =>
  Array.isArray(props.message.missing_information)
    ? props.message.missing_information.filter(Boolean)
    : []
);

const safetyWarnings = computed(() =>
  Array.isArray(props.message.safety_warnings)
    ? props.message.safety_warnings.filter(Boolean)
    : []
);

const hasStaffContext = computed(
  () =>
    props.message.conversation_summary ||
    props.message.detected_intent ||
    props.message.sentiment ||
    missingInformation.value.length ||
    props.message.next_safe_action ||
    safetyWarnings.value.length
);

const copyToClipboard = async (content, successMessage) => {
  try {
    await copyTextToClipboard(content);
    useAlert(successMessage);
  } catch (error) {
    useAlert(t('CAPTAIN.COPILOT.COPY_FAILED'));
  }
};

const copyDraft = () => {
  copyToClipboard(props.message.content, t('CAPTAIN.COPILOT.DRAFT_COPIED'));
};

const copySummary = () => {
  copyToClipboard(
    props.message.conversation_summary,
    t('CAPTAIN.COPILOT.SUMMARY_COPIED')
  );
};
</script>

<template>
  <div class="flex flex-col gap-1 text-n-slate-12">
    <div class="flex items-center justify-between gap-2">
      <div class="font-medium">{{ $t('CAPTAIN.NAME') }}</div>
      <span
        class="inline-flex items-center gap-1 rounded-md bg-n-slate-3 px-2 py-0.5 text-xs text-n-slate-11"
      >
        <i class="i-lucide-shield-check size-3" />
        {{ $t('CAPTAIN.COPILOT.STAFF_ONLY') }}
      </span>
    </div>
    <span v-if="hasEmptyMessageContent" class="text-n-ruby-11">
      {{ $t('CAPTAIN.COPILOT.EMPTY_MESSAGE') }}
    </span>
    <template v-else>
      <div
        v-if="hasStaffContext"
        class="my-2 flex flex-col gap-3 rounded-lg border border-n-weak bg-n-alpha-1 p-3"
      >
        <div v-if="message.conversation_summary" class="flex flex-col gap-1">
          <div class="flex items-center justify-between gap-2">
            <span class="text-xs font-medium text-n-slate-11">
              {{ $t('CAPTAIN.COPILOT.CONVERSATION_SUMMARY') }}
            </span>
            <Button
              :label="$t('CAPTAIN.COPILOT.COPY_SUMMARY')"
              icon="i-lucide-copy"
              link
              xs
              slate
              @click="copySummary"
            />
          </div>
          <p class="m-0 text-sm text-n-slate-12">
            {{ message.conversation_summary }}
          </p>
        </div>

        <div
          v-if="message.detected_intent || message.sentiment"
          class="grid grid-cols-2 gap-2"
        >
          <div v-if="message.detected_intent" class="flex flex-col gap-1">
            <span class="text-xs font-medium text-n-slate-11">
              {{ $t('CAPTAIN.COPILOT.DETECTED_INTENT') }}
            </span>
            <span class="text-sm text-n-slate-12">
              {{ message.detected_intent }}
            </span>
          </div>
          <div v-if="message.sentiment" class="flex flex-col gap-1">
            <span class="text-xs font-medium text-n-slate-11">
              {{ $t('CAPTAIN.COPILOT.SENTIMENT') }}
            </span>
            <span class="text-sm text-n-slate-12">
              {{ message.sentiment }}
            </span>
          </div>
        </div>

        <div v-if="missingInformation.length" class="flex flex-col gap-1">
          <span class="text-xs font-medium text-n-slate-11">
            {{ $t('CAPTAIN.COPILOT.MISSING_INFORMATION') }}
          </span>
          <ul class="m-0 list-disc space-y-1 pl-4 text-sm text-n-slate-12">
            <li v-for="item in missingInformation" :key="item">
              {{ item }}
            </li>
          </ul>
        </div>

        <div v-if="message.next_safe_action" class="flex flex-col gap-1">
          <span class="text-xs font-medium text-n-slate-11">
            {{ $t('CAPTAIN.COPILOT.NEXT_SAFE_ACTION') }}
          </span>
          <p class="m-0 text-sm text-n-slate-12">
            {{ message.next_safe_action }}
          </p>
        </div>

        <div
          v-if="safetyWarnings.length"
          class="flex flex-col gap-1 rounded-md bg-n-amber-3 p-2 text-n-amber-12"
        >
          <span class="flex items-center gap-1 text-xs font-medium">
            <i class="i-lucide-triangle-alert size-3" />
            {{ $t('CAPTAIN.COPILOT.SAFETY_WARNINGS') }}
          </span>
          <ul class="m-0 list-disc space-y-1 pl-4 text-sm">
            <li v-for="warning in safetyWarnings" :key="warning">
              {{ warning }}
            </li>
          </ul>
        </div>
      </div>

      <div v-dompurify-html="messageContent" class="prose-sm break-words" />
    </template>
    <div class="mt-1 flex flex-row items-center gap-2">
      <Button
        v-if="showCopyDraftButton"
        :label="$t('CAPTAIN.COPILOT.COPY_DRAFT')"
        icon="i-lucide-copy"
        faded
        sm
        slate
        @click="copyDraft"
      />
      <span v-if="showCopyDraftButton" class="text-xs text-n-slate-10">
        {{ $t('CAPTAIN.COPILOT.REVIEW_BEFORE_SENDING') }}
      </span>
    </div>
  </div>
</template>
