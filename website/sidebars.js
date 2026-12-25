// @ts-check

/** @type {import('@docusaurus/plugin-content-docs').SidebarsConfig} */
const sidebars = {
  docs: [
    'intro',
    'installation',
    {
      type: 'category',
      label: 'The sidecar (the mind)',
      collapsed: false,
      items: ['sidecar/running', 'sidecar/options', 'sidecar/persona', 'sidecar/memory', 'sidecar/budget'],
    },
    {
      type: 'category',
      label: 'Playing with the child',
      collapsed: false,
      items: [
        'mod/getting-a-child',
        'mod/child-panel',
        'mod/talking',
        'mod/orders-and-danger',
        'mod/places',
        'mod/home-life',
        'mod/mom',
        'mod/feeding',
        'mod/inventory',
        'mod/what-wakes-him',
        'mod/debug-panel',
        'mod/tuning',
      ],
    },
    'troubleshooting',
  ],
};

export default sidebars;
