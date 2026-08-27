import { buildStaffPerformanceRows } from '../staffPerformance';

describe('buildStaffPerformanceRows', () => {
  it('combines live workload with the selected-period performance data', () => {
    const rows = buildStaffPerformanceRows({
      agents: [
        {
          id: 2,
          available_name: 'Bader',
          email: 'bader@example.test',
          thumbnail: 'https://example.test/bader.png',
          availability_status: 'busy',
        },
        {
          id: 1,
          name: 'Ahmad',
          email: 'ahmad@example.test',
          thumbnail: '',
          availability_status: 'online',
        },
      ],
      agentMetrics: [
        { assignee_id: 1, open: 3, unattended: 1 },
        { assignee_id: 2, open: 1, unattended: 0 },
      ],
      agentSummaries: [
        {
          id: 1,
          conversationsCount: 7,
          avgFirstResponseTime: 42,
          avgReplyTime: 18,
          avgResolutionTime: 900,
          resolvedConversationsCount: 5,
        },
      ],
    });

    expect(rows).toEqual([
      {
        agent: 'Ahmad',
        email: 'ahmad@example.test',
        thumbnail: '',
        status: 'online',
        open: 3,
        unattended: 1,
        conversationsCount: 7,
        avgFirstResponseTime: 42,
        avgReplyTime: 18,
        avgResolutionTime: 900,
        resolutionsCount: 5,
      },
      {
        agent: 'Bader',
        email: 'bader@example.test',
        thumbnail: 'https://example.test/bader.png',
        status: 'busy',
        open: 1,
        unattended: 0,
        conversationsCount: null,
        avgFirstResponseTime: null,
        avgReplyTime: null,
        avgResolutionTime: null,
        resolutionsCount: null,
      },
    ]);
  });
});
