const SIMPLE_CONVERSATION_ITEMS = new Set(['All', 'Mentions']);

const SIMPLE_CONTACT_PANEL_ITEMS = new Set(['conversation_actions', 'macros']);

export const isSimpleStaffRole = role =>
  role === 'agent' || role === 'custom_role';

export const buildSimpleStaffMenu = menuItems => {
  const conversations = menuItems.find(item => item.name === 'Conversation');
  return [
    conversations && {
      ...conversations,
      children: conversations.children.filter(child =>
        SIMPLE_CONVERSATION_ITEMS.has(child.name)
      ),
    },
  ].filter(Boolean);
};

export const buildSimpleContactPanel = sidebarItems =>
  sidebarItems.filter(item => SIMPLE_CONTACT_PANEL_ITEMS.has(item.name));

export const buildVisibleDashboardApps = (role, dashboardApps) =>
  isSimpleStaffRole(role) ? [] : dashboardApps;
