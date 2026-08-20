import {
  buildSimpleContactPanel,
  buildSimpleStaffMenu,
  buildVisibleDashboardApps,
  isSimpleStaffRole,
} from 'dashboard/helper/simpleStaff';

describe('Mogadra simple staff navigation', () => {
  it('keeps administrators on the complete workspace', () => {
    expect(isSimpleStaffRole('administrator')).toBe(false);
    expect(isSimpleStaffRole('agent')).toBe(true);
    expect(isSimpleStaffRole('custom_role')).toBe(true);
    expect(isSimpleStaffRole(undefined)).toBe(false);
  });

  it('keeps only the daily conversation and contact actions', () => {
    const menu = buildSimpleStaffMenu([
      { name: 'Inbox' },
      {
        name: 'Conversation',
        children: [
          { name: 'All' },
          { name: 'Mentions' },
          { name: 'Participating' },
          { name: 'Unattended' },
          { name: 'Channels' },
          { name: 'Labels' },
        ],
      },
      {
        name: 'Contacts',
        children: [{ name: 'All Contacts' }, { name: 'Segments' }],
      },
      { name: 'Reports' },
      { name: 'Settings' },
    ]);

    expect(menu.map(item => item.name)).toEqual(['Conversation', 'Contacts']);
    expect(menu[0].children.map(item => item.name)).toEqual([
      'All',
      'Participating',
      'Unattended',
    ]);
    expect(menu[1].children.map(item => item.name)).toEqual(['All Contacts']);
  });

  it('keeps only conversation actions and macros in the contact panel', () => {
    const items = buildSimpleContactPanel([
      { name: 'conversation_actions' },
      { name: 'conversation_participants' },
      { name: 'conversation_info' },
      { name: 'contact_attributes' },
      { name: 'previous_conversation' },
      { name: 'macros' },
      { name: 'contact_notes' },
      { name: 'shared_files' },
    ]);

    expect(items.map(item => item.name)).toEqual([
      'conversation_actions',
      'macros',
    ]);
  });

  it('hides custom dashboard tabs from agents only', () => {
    const dashboardApps = [{ id: 1, title: 'Mogadra' }];

    expect(buildVisibleDashboardApps('agent', dashboardApps)).toEqual([]);
    expect(buildVisibleDashboardApps('administrator', dashboardApps)).toEqual(
      dashboardApps
    );
  });
});
