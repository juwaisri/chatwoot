import {
  buildSimpleStaffMenu,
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
});
