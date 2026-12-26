'use strict';
const $ = (id) => document.getElementById(id);
const query = (s, root = document) => root.querySelector(s),
  all = (s, root = document) => [...root.querySelectorAll(s)];
const esc = (str) =>
  String(str ?? '').replace(
    /[&<>"']/g,
    (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]
  );
const icons = {
  brand:
    'M14 7V5c0-1-.7-1.7-1.7-1.7H3.8A1.8 1.8 0 0 0 2 5v9.7a1.8 1.8 0 0 0 1.8 1.8H6 M8.5 10.5A1.5 1.5 0 0 1 10 9h10a1.6 1.6 0 0 1 1.6 1.5v8c0 .9-.7 1.6-1.6 1.6H10c-.9 0-1.5-.7-1.5-1.6z M13.5 17.3h3.2',
  stack:
    'M8 15H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v2 M9 9h11a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H9a2 2 0 0 1-2-2v-8a2 2 0 0 1 2-2Z',
  devices:
    'M10 17H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h13a2 2 0 0 1 2 2v2 M9 17v4m-4 0h6 M15 10h5.5a1.5 1.5 0 0 1 1.5 1.5V20a1.5 1.5 0 0 1-1.5 1.5H15a1.5 1.5 0 0 1-1.5-1.5v-8.5A1.5 1.5 0 0 1 15 10zm2.4 9h.7',
  monitor: 'M4 3.5h16a2 2 0 0 1 2 2V15a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5.5a2 2 0 0 1 2-2z M12 17v4m-5 0h10',
  clock: 'M3 11a9 9 0 1 1 2.6 7.4M3 5v6h5m4-4v5l3.5 2',
  tune: 'M3 6h5m4 0h9M3 12h11m4 0h3M3 18h4m4 0h10M12 6a2 2 0 1 1-4 0a2 2 0 0 1 4 0zm6 6a2 2 0 1 1-4 0a2 2 0 0 1 4 0zm-7 6a2 2 0 1 1-4 0a2 2 0 0 1 4 0z',
  cloud: 'M6 18.5a4.5 4.5 0 1 1-.5-9A7 7 0 0 1 19 8.2a5.3 5.3 0 0 1-.8 10.3zm6-3.5v-6m-3 3 3-3 3 3',
  gear: 'm9 4 1-2h4l1 2 3 1 2 3-1 2v4l1 2-2 3-3 1-1 2h-4l-1-2-3-1-2-3 1-2v-4L4 8l2-3z M15.5 12a3.5 3.5 0 1 1-7 0 3.5 3.5 0 1 1 7 0',
  refresh: 'M21.5 9a9.5 9.5 0 1 0 .1 6M21.5 3v6h-6',
  add: 'M12 5v14M5 12h14',
  close: 'M6 6l12 12M18 6 6 18',
  next: 'M9 6l6 6-6 6',
  down: 'm6 9 6 6 6-6',
  left: 'm15 6-6 6 6 6',
  search: 'M17.5 10a7.5 7.5 0 1 1-15 0 7.5 7.5 0 1 1 15 0M16 16l5 5',
  shield: 'M12 2 3.8 5.4v6.1c0 5 4 8.8 8.2 10.5 4.2-1.7 8.2-5.5 8.2-10.5V5.4ZM8.5 12l2.4 2.4 4.8-5',
  check: 'm5 12 4.5 4.5L19 7',
  checked: 'M21.5 12a9.5 9.5 0 1 1-19 0 9.5 9.5 0 0 1 19 0zM8 12l2.8 3 5.6-6',
  info: 'M21.5 12a9.5 9.5 0 1 1-19 0 9.5 9.5 0 0 1 19 0z M12 11v5m0-9v.4',
  cast: 'M2 8V5.5c0-1.2.8-2 2-2h16c1.2 0 2 .8 2 2v13c0 1.2-.8 2-2 2h-6M2 12a9 9 0 0 1 9 9M2 16.5A4.5 4.5 0 0 1 6.5 21M2 21h.1',
  layers: 'm2 7 10-5 10 5-10 5L2 7Zm0 5 10 5 10-5M2 17l10 5 10-5',
  moon: 'M20.7 14.1A9.2 9.2 0 0 1 9.9 3.3 9.1 9.1 0 1 0 20.7 14.1Z',
  sun: 'M17 12a5 5 0 1 1-10 0 5 5 0 1 1 10 0M12 2v2M12 20v2M2 12h2M20 12h2M5 5l1.5 1.5M17.5 17.5 19 19M5 19l1.5-1.5M17.5 6.5 19 5',
  book: 'M12 6Q8 2 2 4v15q6-2 10 2 4-4 10-2V4q-6-2-10 2v15',
  back: 'M9 5 3 11l6 6M3 11h11q7 0 7 7v1',
  lock: 'M6 10h12a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2v-7a2 2 0 0 1 2-2M7.5 10V7a4.5 4.5 0 0 1 9 0v3M12 14v3',
  unlock:
    'M6 10h12a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2v-7a2 2 0 0 1 2-2M7.5 10V7a4.5 4.5 0 0 1 8.7-2M12 14v3',
  upload: 'M12 16V3m-5 5 5-5 5 5M3 15v4a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-4',
  download: 'M12 3v13m-5-5 5 5 5-5M3 15v4a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-4',
  hand: 'M6 12V6a1.6 1.6 0 0 1 3.2 0v5-7a1.6 1.6 0 0 1 3.2 0v7-6a1.6 1.6 0 0 1 3.2 0v6-3a1.6 1.6 0 0 1 3.2 0v7q0 7-6.5 7H11q-4 0-6-5l-2-5a1.7 1.7 0 0 1 3-1z',
  menu: 'M3 6h18M3 12h18M3 18h18',
  more: 'M5 12h.1M12 12h.1M19 12h.1',
  folder:
    'M3 5a1 1 0 0 1 1-1h5l2 2h9a1.5 1.5 0 0 1 1.5 1.5v11A1.5 1.5 0 0 1 20 20H4a1.5 1.5 0 0 1-1.5-1.5V5ZM3 10h18',
};
const icon = (k) => `<svg viewBox="0 0 24 24" aria-hidden="true" class="icon"><path d="${icons[k]}"/></svg>`;
all('[data-icon]').forEach((el) => (el.innerHTML = icon(el.dataset.icon)));
const btn = (action, label, name = '', cls = '', extra = '') =>
  `<button type="button" class="${cls}" data-action="${action}" ${extra}>${name ? icon(name) : ''}${label}</button>`;
const badge = (s, type = 'green', dot = true) =>
  `<span class="pill ${type}">${dot ? '<span class="dot"></span>' : ''}${s}</span>`;
const toggle = (k, on, label, extra = '') =>
  `<button data-action="toggle" data-key="${k}" class="sw" role="switch" aria-label="${esc(label)}" aria-checked="${on}" ${extra}><span class="track"></span></button>`;
const seg = (name, options, value, label) =>
  `<div class="segment" role="group" aria-label="${label}">${options.map(([k, t]) => btn(name, t, '', '', `data-id="${k}" aria-pressed="${k === value}"`)).join('')}</div>`;
const cross = (w, h) => `<span class="spec">${w}<span class="cross">×</span>${h}</span>`;
const screen = (d, desk = false) => {
  let f = desk && d.hd ? 2 : 1;
  return cross(d.w / f, d.h / f);
};
const keys = () =>
  `<span class="keys" aria-label="Control Option Command 9"><kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>9</kbd></span>`;
const clone = (obj) => JSON.parse(JSON.stringify(obj));
const norm = (n) => Math.round(n / 2) * 2;
