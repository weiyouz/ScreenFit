'use strict';
const view = { page: 'devices', find: '', tab: 'all', logType: 'all' };
const remote = { ready: false, rows: [], error: '' };
const ids = new Map();
let s = null,
  draft = null,
  pending = null,
  savedFocus,
  toastTask,
  historyRows = [],
  candidates = [];
let busy = false,
  requestGeneration = 0,
  historyStamp = '',
  lastState = '',
  periodicInFlight = false;
const get = (id) => s.rows.find((d) => d.id === id);
const active = () => (s.matched ? s.rows.find((d) => d.on && d.name === s.currentName) : null);
function original() {
  const m = s.physical.find((panel) => panel.primary) || s.physical[0];
  const label = s.physical.length > 1 ? t('device.displayCount', m.label, s.physical.length) : m?.label;
  return { kind: 'desktop', label: label || t('local.displays'), skin: 'blue', w: m?.w || 16, h: m?.h || 9 };
}
function mapRow(row) {
  const { name, style, platform, display } = row;
  if (!ids.has(name)) ids.set(name, `dev${ids.size + 1}`);
  const d = {
    ...display,
    name,
    platform,
    id: ids.get(name),
    label: style.label || name,
    skin: style.skin,
    sizes: style.sizes,
    frame: style.frame,
    panel: display.reference?.panel || null,
    alias: display.alias || style.label || '',
    favorites: display.favorites || [],
    suggestions: row.suggestions || [],
    insets: style.insets,
    os:
      new Map([
        ['ios', display.kind === 'tablet' ? 'iPadOS' : 'iOS'],
        ['android', 'Android'],
        ['macos', 'macOS'],
        ['windows', 'Windows'],
      ]).get(platform) || '',
  };
  if (display.reference) {
    d.pad = display.reference.margin ?? null;
  } else if (d.insets && d.w && d.h) {
    const margin = (1 - (d.h * d.frame[0]) / (d.w * d.frame[1])) * 50;
    d.pad = [0, 3, 6, 8].find((n) => Math.abs(n - margin) < 0.15) ?? null;
  }
  return d;
}
function notice(msg) {
  if (!msg) return;
  clearTimeout(toastTask);
  $('toast').textContent = msg;
  $('toast').hidden = false;
  toastTask = setTimeout(() => ($('toast').hidden = true), 3200);
}
async function request(op, fields = {}) {
  const payload = JSON.stringify({ op, ...fields });
  const text = await window.webkit.messageHandlers.uu.postMessage(payload);
  return JSON.parse(text);
}
function applyState(state, force = false) {
  const serialized = JSON.stringify(state);
  if (serialized === lastState && !force) return;
  lastState = serialized;
  s = { ...state, rows: state.devices.map(mapRow) };
  if (state.appearance === 'system') delete document.documentElement.dataset.theme;
  else document.documentElement.dataset.theme = state.appearance;
  render();
  updateTrial();
}
async function updateHistory(force = false) {
  const result = await request('history');
  if (historyStamp === result.stamp && !force) return;
  historyRows = result.events;
  historyStamp = result.stamp;
  if (view.page === 'logs') render();
}
async function updateSync() {
  if (!s.sync) return;
  try {
    const result = await request('syncSummary');
    Object.assign(remote, { ready: true, rows: result.rows.map(mapRow), error: '' });
  } catch (e) {
    Object.assign(remote, { ready: false, rows: [], error: e.message });
  }
  if (view.page === 'sync') render();
}
async function poll(force = false) {
  if (periodicInFlight || busy || (s && document.hidden && force !== true)) return;
  const n = requestGeneration;
  periodicInFlight = true;
  try {
    if (!library) library = (await request('library')).library;
    const { state, strings } = await request('state', { key: language.code });
    if (requestGeneration !== n || busy) return;
    if (strings) setLanguage(strings);
    applyState(state, !!strings);
    if (view.page === 'logs') await updateHistory();
  } catch (e) {
    if (!s)
      $('content').innerHTML = empty(
        t('error.state'),
        t('error.reopen'),
        btn('reload', t('action.again'), 'refresh')
      );
    else if (lastState !== 'unavailable') notice(t('error.retrying'));
    lastState = 'unavailable';
  } finally {
    periodicInFlight = false;
  }
}
function openPicker(result) {
  candidates = result.rows.map(mapRow);
  const items = candidates
    .map((d) => btn('addPick', `${deviceLine(d)}${icon('next')}`, '', 'listPick', `data-id="${d.id}"`))
    .join('');
  showDrawer(
    t('picker.add'),
    t('picker.select'),
    items || empty(t('picker.empty'), esc(result.message), btn('add', t('picker.rescan'), 'refresh')),
    btn('manual', t('fit.manual')) + btn('close', t('picker.back')),
    'add'
  );
}
function showTransfer(result, exporting) {
  const rows = result.rows.map(mapRow);
  pending = { token: result.token, exporting, rows };
  const n = result.changed.length;
  const info = exporting
    ? t('profile.outHelp')
    : t('profile.inHelp');
  const changed = result.changed.some((name) => name === s.activeName) && !exporting && s.auto;
  const list = rows
    .map((d) => {
      const update = result.changed.includes(d.name);
      const pick = update && !exporting ?
        `<input type="checkbox" class="includeProfile" data-id="${d.id}" aria-label="${esc(d.label)}" checked>` : '';
      const prior = s.rows.find(row => row.name === d.name);
      const before = prior && !exporting && update ? screen(prior) + ' → ' : '';
      return `<div class="settingline importRow"><div>${pick}<b>${esc(d.label)}</b><p>${before}${screen(d)} · ${d.hd ? 'HiDPI' : t('common.standard')}</p></div>${badge(update ? t('profile.merge') : t('profile.identical'), update ? 'amber' : '', false)}</div>`;
    })
    .join('');
  showDrawer(
    exporting ? t('action.syncOut') : s.sync ? t('action.syncIn') : t('profile.import'),
    t('profile.total', rows.length, n),
    tip(
      info + (changed ? ' ' + t('profile.blink') : ''),
      changed ? 'warn' : '',
      s.sync ? 'cloud' : 'folder'
    ) + list,
    n ? standardFoot('doSync', exporting ? t('profile.update') : t('profile.apply')) : btn('close', t('action.done'), '', 'primary'),
    'sync'
  );
}
function confirmSelect(multiple = false) {
  const sources = s.physical.filter((m) => m.kind !== 'other').map((m) => esc(m.label));
  const current = sources.length ? `<h3>${t('auto.originals')}</h3><p>${sources.join(' · ')}</p>` : '';
  showDrawer(
    multiple ? t('auto.enableMulti') : t('auto.enable'),
    multiple ? t('auto.thisMac') : t('auto.support'),
    tip(
      (multiple ? t('auto.warnMulti') :
        t('auto.warnSingle')) +
        ' ' + t('auto.caution'),
      'warn',
      'shield'
    ) + current + `<h3>${t('auto.restoreAny')}</h3><p>${t('auto.restoreHelp')}</p>`,
    standardFoot(multiple ? 'enableMultiple' : 'enableSelect', t('auto.confirm')),
    'select'
  );
}
function about() {
  showDrawer(
    'ScreenFit',
    `${t('about.version', esc(s.version))} · ${s.sync ? t('about.custom') : t('about.generic')}`,
    `<h3>${t('about.open')}</h3><p>${t('about.openHelp')}</p>
 <h3>${t('about.restore')}</h3><p>${t('about.restoreHelp')}</p>
 <h3>${t('about.data')}</h3><p>${t('about.dataHelp')}</p>
 <h3>${t('about.source')}</h3><p>${t('about.sourceHelp')}</p>`
  );
}
function setPreset(action, id) {
  const d = draft.d,
    y = query('.drawerBody').scrollTop;
  if (action === 'kind') {
    d.kind = id;
  } else {
    if (action === 'preset') {
      if (d.insets && d.pad == null) d.pad = 0;
      [d.w, d.h] = choices()[Number(id)];
      draft.usage = null;
    } else {
      d.pad = Number(id);
      draft.usage = null;
      if (!Number.isInteger(d.w) || d.w < 320 || d.w > 8192) d.w = d.sizes[1][0];
      d.h = Fit.round(((d.w * d.frame[1]) / d.frame[0]) * (1 - 0.02 * d.pad), d.hd);
    }
    draft.ratio = d.w / d.h;
    draft.lock = true;
  }
  renderEditor();
  query('.drawerBody').scrollTop = y;
  query(`[data-action="${action}"][data-id="${id}"]`)?.focus({ preventScroll: true });
}
async function mutate(op, fields = {}, done) {
  if (busy) return;
  busy = true;
  ++requestGeneration;
  const button = $('confirm');
  if (button) button.disabled = true;
  try {
    const result = await request(op, fields);
    if (result.cancelled) return;
    if (result.strings) setLanguage(result.strings);
    if (result.state) applyState(result.state, true);
    if (done) await done(result);
    if (result.message && op !== 'readDevices') notice(result.message);
  } catch (error) {
    notice(error.message || t('error.retry'));
  } finally {
    busy = false;
    if (button && button.isConnected) button.disabled = !!draft && !!validate();
  }
}
function draftPayload(d) {
  const { w, h, hd, on, kind, alias, favorites } = d;
  return { name: d.name, manual: !!draft?.manual, edit: { w, h, hd, on, kind, alias, favorites, reference: referenceFor(d) } };
}
function canPreview(d) {
  const current = active();
  return !draft.add && current && current.name === d.name && d.on && s.ready && s.auto && s.trusted && !s.original &&
    (current.w !== d.w || current.h !== d.h || current.hd !== d.hd);
}
function trialDialog(running) {
  const d = draft.d;
  const before = get(d.id);
  const difference = `<div class="trialSizes">${screen(before, true)}<span>→</span>${screen(d, true)}</div>`;
  const buttons = running
    ? btn('cancelDisplay',t('trial.revert')) + btn('keepDisplay',t('trial.keep'),'','primary','id="keepDisplay" disabled')
    : btn('backToEdit',t('fit.back')) + btn('startTrial',t('trial.start'),'','primary');
  showDrawer(t('trial.title'), esc(d.label),
    `<div class="liveView"><div class="editArt">${art(d,'edit')}</div>
    <small>${t('common.desktop')}</small>${difference}</div>
    ${running ? '<h3 id="trialClock" role="timer"></h3><p id="trialReady"></p>' : ''}
    ${tip(t('trial.help'), 'warn', 'shield')}`,
    buttons, running ? 'trial' : 'beforeTrial');
  if (running) updateTrial();
}
function updateTrial() {
  if ($('drawer').hidden || $('drawer').dataset.type !== 'trial') return;
  if (!s.trial) {
    shut(false);
    if (!busy) notice(t('trial.cancelled'));
    return;
  }
  $('trialClock').textContent = t('trial.clock', s.trial.remaining);
  $('trialReady').textContent = s.trial.ready ? t('trial.verified') : t('trial.checking');
  $('keepDisplay').disabled = !s.trial.ready;
}
function storeDevice(d, close = false) {
  return mutate('save', draftPayload(d), () => {
    if (close) {
      shut(false);
      view.page = 'devices';
      view.tab = 'all';
      view.find = '';
      render();
      query(`tr[data-id="${d.id}"]`)?.focus({ preventScroll: true });
    }
  });
}
async function dispatch(el) {
  const { action: a, id, key } = el.dataset;
  if (a === 'reload') {
    location.reload();
    return;
  }
  if (a === 'close') {
    if (!busy && s?.trial) await mutate('cancelDisplay', { token: s.trial.id });
    else if (!busy) shut();
    return;
  }
  if (!s || busy) return;
  switch (a) {
    case 'goto':
      view.page = id;
      render(true);
      if (id === 'logs') await updateHistory(true);
      if (id === 'sync') await updateSync();
      break;
    case 'about':
      about();
      break;
    case 'appearance':
      await mutate('appearance', { key: id });
      break;
    case 'refreshHistory':
      await updateHistory(true);
      break;
    case 'filter':
      view.tab = id;
      all('[data-action=filter]').forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.id === id)));
      refreshRows();
      break;
    case 'clear':
      view.find = '';
      view.tab = 'all';
      render();
      $('find').focus();
      break;
    case 'manual':
      manualForm();
      break;
    case 'prepare':
      await mutate('prepare', { name: $('manualName').value.trim() }, r => {
        candidates = r.rows.map(mapRow);
        editDevice(candidates[0].id, true, true);
      });
      break;
    case 'orientation':
      rotateBasis(id);
      break;
    case 'favorite':
      toggleFavorite();
      break;
    case 'useFavorite':
      chooseSaved(draft.d.favorites[Number(id)]);
      break;
    case 'showShare':
      previewShare();
      break;
    case 'backToEdit':
      showDeviceEditor();
      break;
    case 'shareImport':
      await mutate('shareImport', {}, result => importShare(result.share));
      break;
    case 'shareExport':
      await mutate('shareExport', { share: communityValue(draft.d) }, showDeviceEditor);
      break;
    case 'archives':
      await mutate('archives', {}, openBackups);
      break;
    case 'openArchive':
      await mutate('archive', { key: id }, result => showTransfer(result, false));
      break;
    case 'edit':
      editDevice(id);
      break;
    case 'add': {
      const label = el.innerHTML;
      el.disabled = true;
      el.textContent = t('picker.reading');
      try {
        await mutate('readDevices', {}, openPicker);
      } finally {
        el.disabled = false;
        el.innerHTML = label;
      }
      break;
    }
    case 'addPick':
      editDevice(id, true);
      break;
    case 'trial':
      if (!validate() && canPreview(draft.d)) trialDialog(false);
      break;
    case 'startTrial':
      await mutate('tryDisplay', draftPayload(draft.d), () => trialDialog(true));
      break;
    case 'keepDisplay':
    case 'cancelDisplay':
      if (s.trial) await mutate(a, { token:s.trial.id });
      break;
    case 'save':
      if (draft && !validate()) await storeDevice(draft.d, true);
      break;
    case 'toggle':
      if (key === 'deviceOn' || key === 'hd') {
        editAction(key);
        break;
      }
      if (key === 'profile') {
        const d = get(id);
        if (!d) break;
        if (!d.on && (!d.w || !d.h)) {
          editDevice(id);
          break;
        }
        await storeDevice({ ...d, on: !d.on });
        break;
      }
      if ((key === 'select' || key === 'multiple') && !s[key]) {
        confirmSelect(key === 'multiple');
        break;
      }
      await mutate('toggle', { key, value: !s[key] });
      break;
    case 'enableMultiple':
      await mutate('toggle', { key: 'multiple', value: true }, () => shut());
      break;
    case 'enableSelect':
      await mutate('toggle', { key: 'select', value: true }, () => shut());
      break;
    case 'preset':
    case 'pad':
    case 'kind':
      setPreset(a, id);
      break;
    case 'lock':
      if (!draft.lock && (!draft.d.w || !draft.d.h)) {
        notice(t('editor.enter'));
        break;
      }
      draft.lock = !draft.lock;
      if (draft.lock) draft.ratio = draft.d.w / draft.d.h;
      $('lock').setAttribute('aria-pressed', String(draft.lock));
      $('lock').innerHTML = icon(draft.lock ? 'lock' : 'unlock');
      $('lock').title = draft.lock ? t('editor.fixed') : t('editor.free');
      break;
    case 'requestAccess':
    case 'retry':
    case 'restore':
      await mutate(a);
      break;
    case 'logsFilter':
      view.logType = id;
      render();
      break;
    case 'reloadSync':
      await updateSync();
      break;
    case 'syncIn':
    case 'syncOut': {
      const out = a === 'syncOut';
      await mutate('transfer', { value: out }, (r) => {
        if (r.rows) showTransfer(r, out);
      });
      break;
    }
    case 'doSync':
      if (pending)
        await mutate('confirm', {
          token: pending.token,
          selected: pending.exporting ? undefined : all('.includeProfile:checked').map(box =>
            pending.rows.find(row => row.id === box.dataset.id).name)
        }, async () => {
          shut();
          if (view.page === 'sync') await updateSync();
        });
      break;
  }
}
function run(el) {
  dispatch(el).catch((e) => notice(e.message || t('error.retry')));
}
document.addEventListener('click', (e) => {
  const el = e.target.closest('[data-action]');
  if (!el || el.disabled || el.closest('[inert]')) return;
  run(el);
});
document.addEventListener('input', (e) => {
  if (e.target.id === 'alias' && draft) draft.d.alias = e.target.value;
  if (e.target.classList.contains('includeProfile')) $('confirm').disabled = !query('.includeProfile:checked');
  if (e.target.id === 'find') {
    view.find = e.target.value;
    refreshRows();
  } else if (['w', 'h'].includes(e.target.id)) patchField(e.target);
});
document.addEventListener('keydown', (e) => {
  if (e.isComposing) return;
  if (e.key === 'Escape' && !$('drawer').hidden) {
    e.preventDefault();
    if (!busy) run(query('#drawer .iconBtn'));
    return;
  }
  if (e.key === 'Tab' && !$('drawer').hidden) {
    const focusable = all('button:not(:disabled),input,select', $('drawer')).filter(
      (el) => el.getClientRects().length
    );
    const start = focusable[0],
      end = focusable[focusable.length - 1];
    if (e.shiftKey && document.activeElement === start) {
      e.preventDefault();
      end.focus();
    } else if (!e.shiftKey && document.activeElement === end) {
      e.preventDefault();
      start.focus();
    }
  }
  if ((e.key === 'Enter' || e.key === ' ') && e.target.matches('tr[data-action=edit]')) {
    e.preventDefault();
    run(e.target);
  }
  if (e.key === 'Enter' && e.target.id === 'manualName' && !busy) {
    e.preventDefault();
    run($('confirm'));
  }
  if (e.key === 'Enter' && e.target.matches('#editor input') && draft && !validate()) {
    e.preventDefault();
    run($('confirm'));
  }
});
document.addEventListener('visibilitychange', poll);
window.addEventListener('focus', poll);
if (window.screenFitLocale) {
  setLanguage(window.screenFitLocale);
  query('.alertLoad').textContent = t('nav.loading');
  delete window.screenFitLocale;
}
poll();
setInterval(poll, 1000);
