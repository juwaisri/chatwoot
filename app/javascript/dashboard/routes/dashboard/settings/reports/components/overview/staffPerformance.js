const byId = records =>
  new Map(
    records.map(record => [Number(record.id ?? record.assignee_id), record])
  );

export const buildStaffPerformanceRows = ({
  agents = [],
  agentMetrics = [],
  agentSummaries = [],
}) => {
  const metricsByAgentId = byId(agentMetrics);
  const summariesByAgentId = byId(agentSummaries);

  return agents
    .map(agent => {
      const metric = metricsByAgentId.get(Number(agent.id)) || {};
      const summary = summariesByAgentId.get(Number(agent.id)) || {};

      return {
        agent: agent.available_name || agent.name,
        email: agent.email,
        thumbnail: agent.thumbnail,
        status: agent.availability_status,
        open: metric.open || 0,
        unattended: metric.unattended || 0,
        conversationsCount: summary.conversationsCount ?? null,
        avgFirstResponseTime: summary.avgFirstResponseTime ?? null,
        avgReplyTime: summary.avgReplyTime ?? null,
        avgResolutionTime: summary.avgResolutionTime ?? null,
        resolutionsCount: summary.resolvedConversationsCount ?? null,
      };
    })
    .sort((a, b) => {
      const openDifference = b.open - a.open;
      return openDifference === 0
        ? a.agent.localeCompare(b.agent)
        : openDifference;
    });
};
