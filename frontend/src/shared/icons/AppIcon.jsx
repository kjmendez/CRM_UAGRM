const iconPaths = {
  home: <><path d="m3 10 9-7 9 7v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z" /><path d="M9 21v-6h6v6" /></>,
  briefcase: <><rect x="3" y="7" width="18" height="13" rx="2" /><path d="M8 7V5a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2M3 12h18M10 12v2h4v-2" /></>,
  people: <><circle cx="9" cy="8" r="3" /><path d="M3 21v-2a5 5 0 0 1 10 0v2M16 5a3 3 0 0 1 0 6M17 21v-2a5 5 0 0 0-2.5-4.33" /></>,
  'task-square': <><rect x="4" y="3" width="16" height="18" rx="2" /><path d="m8 10 2 2 5-5M8 17h8" /></>,
  'document-text': <><path d="M6 3h8l4 4v14H6a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2z" /><path d="M14 3v5h5M8 13h8M8 17h6" /></>,
  chart: <><path d="M4 20V10M10 20V4M16 20v-7M22 20H2" /><path d="m3 8 6-4 6 5 6-7" /></>,
  'logout-01': <><path d="M10 4H5a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h5M14 16l4-4-4-4M18 12H8" /></>,
  'close-circle': <><circle cx="12" cy="12" r="9" /><path d="m9 9 6 6m0-6-6 6" /></>,
  menu: <path d="M4 7h16M4 12h16M4 17h16" />,
  notification: <><path d="M18 9a6 6 0 1 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9M10 21h4" /></>,
  email: <><rect x="3" y="5" width="18" height="14" rx="2" /><path d="m4 7 8 6 8-6" /></>,
  lock: <><rect x="4" y="10" width="16" height="11" rx="2" /><path d="M8 10V7a4 4 0 0 1 8 0v3M12 14v3" /></>,
  eye: <><path d="M2.5 12s3.2-5.5 9.5-5.5S21.5 12 21.5 12 18.3 17.5 12 17.5 2.5 12 2.5 12Z" /><circle cx="12" cy="12" r="2.5" /></>,
  'eye-off': <><path d="m3 3 18 18M10.6 6.7A10.6 10.6 0 0 1 12 6.5c6.3 0 9.5 5.5 9.5 5.5a18 18 0 0 1-3.1 3.7M6.1 6.1A18.5 18.5 0 0 0 2.5 12S5.7 17.5 12 17.5a10.5 10.5 0 0 0 3.1-.5M9.9 9.9a3 3 0 0 0 4.2 4.2" /></>,
  category: <><rect x="3" y="3" width="7" height="7" rx="1.5" /><rect x="14" y="3" width="7" height="7" rx="1.5" /><rect x="3" y="14" width="7" height="7" rx="1.5" /><rect x="14" y="14" width="7" height="7" rx="1.5" /></>,
  'add-circle': <><circle cx="12" cy="12" r="9" /><path d="M12 8v8M8 12h8" /></>,
  'minus-circle': <><circle cx="12" cy="12" r="9" /><path d="M8 12h8" /></>,
  setting: <><circle cx="12" cy="12" r="3" /><path d="M19.4 15a1.7 1.7 0 0 0 .34 1.88l.06.06-2.08 2.08-.06-.06a1.7 1.7 0 0 0-1.88-.34 1.7 1.7 0 0 0-1.03 1.56v.1h-2.94v-.1a1.7 1.7 0 0 0-1.03-1.56 1.7 1.7 0 0 0-1.88.34l-.06.06-2.08-2.08.06-.06A1.7 1.7 0 0 0 7.16 15a1.7 1.7 0 0 0-1.56-1.03h-.1v-2.94h.1A1.7 1.7 0 0 0 7.16 10a1.7 1.7 0 0 0-.34-1.88l-.06-.06 2.08-2.08.06.06a1.7 1.7 0 0 0 1.88.34A1.7 1.7 0 0 0 11.81 4.8v-.1h2.94v.1a1.7 1.7 0 0 0 1.03 1.58 1.7 1.7 0 0 0 1.88-.34l.06-.06 2.08 2.08-.06.06A1.7 1.7 0 0 0 19.4 10a1.7 1.7 0 0 0 1.56 1.03h.1v2.94h-.1A1.7 1.7 0 0 0 19.4 15Z" /></>,
  'search-normal': <><circle cx="11" cy="11" r="6.5" /><path d="m16 16 4.2 4.2" /></>,
  filter: <><path d="M4 5h16M7 12h10M10 19h4" /><path d="M5 5l5 7v5l4 2v-7l5-7" /></>,
  'filter-remove': <><path d="M4 5h12M6 5l4.5 6v4.5l3 1.5V11l3-4" /><path d="m17 16 4 4m0-4-4 4" /></>,
  'filter-apply': <><path d="M4 5h16M7 12h10M10 19h4" /><path d="M5 5l5 7v5l4 2v-7l5-7M16.5 17.5l1.5 1.5 3-3" /></>,
  'arrow-down-01': <path d="m6 9 6 6 6-6" />,
  'arrow-left-01': <path d="m14 6-6 6 6 6" />,
  'arrow-right-01': <path d="m10 6 6 6-6 6" />,
  edit: <><path d="m13.5 5.5 5 5M4 20l4.2-1 10-10a2.12 2.12 0 0 0-3-3l-10 10L4 20Z" /><path d="M4 20h16" /></>,
}

export function AppIcon({ name, size = 20, label, className }) {
  return <svg aria-hidden={label ? undefined : true} aria-label={label} className={className} fill="none" height={size} role={label ? 'img' : undefined} stroke="currentColor" strokeLinecap="round" strokeLinejoin="round" strokeWidth="1.8" viewBox="0 0 24 24" width={size}>{iconPaths[name] ?? iconPaths['document-text']}</svg>
}
