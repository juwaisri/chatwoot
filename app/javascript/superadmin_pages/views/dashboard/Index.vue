<script setup>
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import format from 'date-fns/format';
import parseISO from 'date-fns/parseISO';
import { formatTime } from '@chatwoot/utils';
import BarChart from 'shared/components/charts/BarChart.vue';

const stats = ref(null);
const failed = ref(false);
let refreshTimer;

const loading = computed(() => !stats.value && !failed.value);

const fetchStats = async () => {
  try {
    const response = await fetch(window.location.pathname, {
      headers: { Accept: 'application/json' },
    });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    stats.value = await response.json();
    failed.value = false;
  } catch {
    failed.value = true;
  }
};

onMounted(() => {
  fetchStats();
  refreshTimer = window.setInterval(fetchStats, 60 * 1000);
});

onBeforeUnmount(() => window.clearInterval(refreshTimer));

const metrics = computed(() => [
  { label: 'Accounts', value: stats.value?.accountsCount },
  { label: 'Users', value: stats.value?.usersCount },
  { label: 'Inboxes', value: stats.value?.inboxesCount },
  { label: 'Conversations', value: stats.value?.conversationsCount },
]);

const chartAriaLabel = 'Conversations created by day';

const staffOperations = computed(() => stats.value?.staffOperations);

const staffText = {
  title: 'Staff operations',
  description: hours =>
    `Live queue and staff activity for the last ${hours} hours. Refreshes every minute.`,
  availabilitySummary: summary =>
    `Online ${summary.staffOnline} · Busy ${summary.staffBusy} · Offline ${summary.staffOffline}`,
  staff: 'Staff',
  status: 'Status',
  open: 'Open',
  unattended: 'Unattended',
  replies: 'Replies (24h)',
  resolved: 'Resolved (24h)',
  averageFirstResponse: 'Avg first response (24h)',
  emptyState: 'No staff are assigned to an active account.',
};

const staffMetrics = computed(() => {
  const summary = staffOperations.value?.summary;
  if (!summary) return [];

  return [
    { label: 'Staff online', value: summary.staffOnline },
    { label: 'Open chats', value: summary.openConversations },
    { label: 'Staff assigned', value: summary.staffAssignedConversations },
    { label: 'Unassigned', value: summary.unassignedConversations },
    { label: 'Unattended', value: summary.unattendedConversations },
  ];
});

const availabilityClass = status => {
  const classes = {
    online: 'bg-teal-100 text-teal-800',
    busy: 'bg-amber-100 text-amber-800',
    offline: 'bg-slate-100 text-slate-700',
  };

  return classes[status] || classes.offline;
};

const formatDuration = seconds =>
  seconds === null || seconds === undefined ? '—' : formatTime(seconds);

const chartData = computed(() => {
  const sourceData = stats.value?.chartData || [];
  return {
    categories: sourceData.map(([label]) => format(parseISO(label), 'dd-MMM')),
    series: [
      {
        id: 'conversations',
        label: 'Conversations',
        color: '#1f93ff',
        data: sourceData.map(([, value]) => value),
      },
    ],
  };
});
</script>

<template>
  <div class="w-full h-full">
    <header class="main-content__header" role="banner">
      <h1 id="page-title" class="main-content__page-title">
        {{ 'Admin Dashboard' }}
      </h1>
    </header>

    <section class="main-content__body main-content__body--flush">
      <div class="report--list">
        <div v-for="item in metrics" :key="item.label" class="report-card">
          <div class="metric">
            <span
              v-if="loading"
              class="inline-block w-20 h-8 rounded bg-woot-100 animate-pulse"
            />
            <template v-else>{{ item.value || 'N/A' }}</template>
          </div>
          <div>{{ item.label }}</div>
        </div>
      </div>
    </section>
    <div
      v-if="loading"
      class="p-8 mx-8 h-64 rounded bg-woot-100 animate-pulse"
    />
    <div v-else-if="!failed" class="p-8 w-full min-w-0">
      <BarChart
        :data="chartData"
        :height="500"
        timeseries
        :aria-label="chartAriaLabel"
      />
    </div>

    <section
      v-if="staffOperations"
      class="p-8 w-full min-w-0 border-slate-100 border-t"
      aria-labelledby="staff-operations-title"
    >
      <div class="flex flex-wrap gap-3 items-end justify-between mb-5">
        <div>
          <h2 id="staff-operations-title" class="text-base font-semibold">
            {{ staffText.title }}
          </h2>
          <p class="mt-1 text-sm text-slate-600">
            {{ staffText.description(staffOperations.activityWindowHours) }}
          </p>
        </div>
        <div class="text-xs text-slate-500">
          {{ staffText.availabilitySummary(staffOperations.summary) }}
        </div>
      </div>

      <div class="grid grid-cols-2 gap-3 sm:grid-cols-3 xl:grid-cols-5">
        <div
          v-for="item in staffMetrics"
          :key="item.label"
          class="p-4 bg-white rounded border border-slate-100"
        >
          <div class="text-2xl font-semibold">{{ item.value }}</div>
          <div class="mt-1 text-sm text-slate-600">{{ item.label }}</div>
        </div>
      </div>

      <div class="mt-6 overflow-x-auto border border-slate-100 rounded">
        <table class="min-w-full text-sm">
          <thead class="text-left bg-slate-50 text-slate-600">
            <tr>
              <th class="px-4 py-3 font-medium">{{ staffText.staff }}</th>
              <th class="px-4 py-3 font-medium">{{ staffText.status }}</th>
              <th class="px-4 py-3 font-medium">{{ staffText.open }}</th>
              <th class="px-4 py-3 font-medium">{{ staffText.unattended }}</th>
              <th class="px-4 py-3 font-medium">{{ staffText.replies }}</th>
              <th class="px-4 py-3 font-medium">{{ staffText.resolved }}</th>
              <th class="px-4 py-3 font-medium">
                {{ staffText.averageFirstResponse }}
              </th>
            </tr>
          </thead>
          <tbody class="divide-y divide-slate-100">
            <tr v-for="agent in staffOperations.agents" :key="agent.id">
              <td class="px-4 py-3">
                <div class="font-medium">{{ agent.name }}</div>
                <div class="mt-0.5 text-xs text-slate-500">
                  {{ agent.accountName }}
                </div>
              </td>
              <td class="px-4 py-3">
                <span
                  class="inline-flex px-2 py-1 text-xs font-medium rounded-full capitalize"
                  :class="availabilityClass(agent.availability)"
                >
                  {{ agent.availability }}
                </span>
              </td>
              <td class="px-4 py-3">{{ agent.openConversations }}</td>
              <td class="px-4 py-3">{{ agent.unattendedConversations }}</td>
              <td class="px-4 py-3">{{ agent.replies }}</td>
              <td class="px-4 py-3">{{ agent.resolved }}</td>
              <td class="px-4 py-3">
                {{ formatDuration(agent.averageFirstResponseTime) }}
              </td>
            </tr>
            <tr v-if="staffOperations.agents.length === 0">
              <td colspan="7" class="px-4 py-6 text-center text-slate-500">
                {{ staffText.emptyState }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </section>
  </div>
</template>
