<script setup>
import { computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';

import AgentTable from './overview/AgentTable.vue';
import MetricCard from './overview/MetricCard.vue';
import OverviewReportFilters from './OverviewReportFilters.vue';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { useLiveRefresh } from 'dashboard/composables/useLiveRefresh';

const store = useStore();
const { t } = useI18n();

const uiFlags = useMapGetter('getOverviewUIFlags');
const agentConversationMetric = useMapGetter('getAgentConversationMetric');
const agents = useMapGetter('agents/getAgents');
const agentSummaries = useMapGetter('summaryReports/getAgentSummaryReports');
const summaryUiFlags = useMapGetter('summaryReports/getUIFlags');

const fetchData = () => store.dispatch('fetchAgentConversationMetric');
const fetchPerformance = async ({ from, to, businessHours }) => {
  try {
    await store.dispatch('summaryReports/fetchAgentSummaryReports', {
      since: from,
      until: to,
      businessHours,
    });
  } catch {
    useAlert(t('REPORT.SUMMARY_FETCHING_FAILED'));
  }
};

const isLoading = computed(
  () =>
    uiFlags.value.isFetchingAgentConversationMetric ||
    summaryUiFlags.value.isFetchingAgentSummaryReports
);

const { startRefetching } = useLiveRefresh(fetchData);

onMounted(() => {
  store.dispatch('agents/get');
  fetchData();
  startRefetching();
});
</script>

<template>
  <div class="flex flex-row flex-wrap max-w-full">
    <MetricCard :header="$t('OVERVIEW_REPORTS.AGENT_CONVERSATIONS.HEADER')">
      <div class="w-full space-y-5">
        <OverviewReportFilters
          :disabled="isLoading"
          @filter-change="fetchPerformance"
        />
        <AgentTable
          :agents="agents"
          :agent-metrics="agentConversationMetric"
          :agent-summaries="agentSummaries"
          :is-loading="isLoading"
        />
      </div>
    </MetricCard>
  </div>
</template>
