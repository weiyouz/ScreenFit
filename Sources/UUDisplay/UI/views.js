'use strict';
function devicePage() {
  return `${summary()}
 <div class="filter"><div class="hstack"><h2>${t('nav.profiles')}</h2><span class="amount" id="amount"></span></div><div class="spacer"></div><label class="find">${icon('search')}<input id="find" type="search" autocomplete="off" placeholder="${t('device.search')}" aria-label="${t('device.search')}" value="${esc(view.find)}"></label>${seg(
   'filter',
   [
     ['all', t('common.all')],
     ['tablet', t('common.tablet')],
     ['phone', t('common.phone')],
   ],
   view.tab,
   t('device.filter')
 )}</div>
 <div class="panel tableBox" id="devicebox"></div>
 <footer class="footbar"><div class="hstack">${icon('info')}<span>${t('device.hdHint')}</span></div><div class="hstack saved">${icon('checked')}<span>${s.canWrite ? t('device.local') : t('device.readOnly')}</span></div></footer>`;
}
function deviceLine(d, now = false) {
  return `<div class="deviceLine"><div class="miniArt">${art(d, 'mini')}</div><div><div class="ell"><b>${esc(d.label)}</b>${now ? `<span class="now"><i class="dot"></i>${t('device.active')}</span>` : ''}</div><small class="ell" title="${t('device.nameInUU')} · ${esc(d.name)}">${d.label !== d.name ? esc(d.name) : [esc(d.os), d.kind === 'tablet' ? t('common.tablet') : t('common.phone')].filter(Boolean).join(' · ')}</small></div></div>`;
}
const empty = (title, desc, action) =>
  `<div class="emptyState">${icon('search')}<h3>${title}</h3><p>${desc}</p>${action}</div>`;
function refreshRows() {
  const filter = view.find.trim().toLowerCase();
  const rows = s.rows.filter(
    (d) =>
      (view.tab === 'all' || view.tab === d.kind) && `${d.name} ${d.label} ${d.os}`.toLowerCase().includes(filter)
  );
  $('amount').textContent = rows.length;
  if (!rows.length) {
    $('devicebox').innerHTML = s.rows.length
      ? empty(t('device.noResults'), t('device.searchHelp'), btn('clear', t('device.clear')))
      : empty(
          t('device.empty'),
          t('device.emptyHelp'),
          btn('manual', t('fit.manual'), 'add') + btn('syncIn', s.sync ? t('action.syncIn') : t('device.import'), 'download')
        );
    return;
  }
  $('devicebox').innerHTML =
    `<table id="rows" aria-label="${t('nav.profiles')}"><colgroup>${['name', 'send', 'desk', 'mode', 'enable', 'go'].map((x) => `<col class="col-${x}">`).join('')}</colgroup>
 <thead><tr><th>${t('device.name')}</th><th>${t('common.stream')}</th><th>${t('common.desktop')}</th><th>${t('device.mode')}</th><th class="centre">${t('nav.auto')}</th><th aria-label="${t('common.edit')}"></th></tr></thead>
 <tbody>${rows
   .map(
     (
       d
     ) => `<tr data-action="edit" class="${d.on ? '' : 'offrow'}" data-id="${d.id}" tabindex="0" aria-label="${esc(t('device.edit', d.label))}">
 <td>${deviceLine(d, active()?.name === d.name)}</td>
 <td data-col="${t('device.stream')}">${d.on ? screen(d) : `<span class="muted">${t('device.keep')}</span>`}</td>
 <td data-col="${t('device.desktop')}">${d.on ? screen(d, true) : '—'}</td>
 <td><span class="mode">${d.on ? (d.hd ? '<span class="modeNum">2×</span>HiDPI' : `<span class="modeNum">1×</span>${t('common.standard')}`) : t('device.off')}</span></td>
 <td class="centre">${toggle('profile', d.on, t('device.auto', d.label), `data-id="${d.id}"`)}</td>
 <td class="editrow">${icon('next')}</td></tr>`
   )
   .join('')}</tbody></table>`;
}
function setLine(title, sub, right) {
  return `<div class="settingline"><div><b>${title}</b>${sub ? `<p>${sub}</p>` : ''}</div>${right}</div>`;
}
function box(title, inside) {
  return `<section class="box panel"><h2>${title}</h2>${inside}</section>`;
}
function tip(text, tone = '', sym = 'info') {
  return `<div class="tip ${tone}">${icon(sym)}<p>${text}</p></div>`;
}
function headerExtras() {
  const retry = btn(
    'retry',
    t('action.retry'),
    'refresh',
    '',
    (!s.auto || !s.trusted || s.original ? 'disabled' : '')
  );
  const add = btn('add', t('action.add'), 'add', 'primary', s.trusted && s.canWrite ? '' : 'disabled');
  const permission = btn('requestAccess', t('action.grant'), 'hand', 'primary');
  const restore = btn('restore', t('action.restore'), 'back', '', s.hasSession && !s.original ? '' : 'disabled');
  switch (view.page) {
    case 'devices':
      return !s.trusted ? permission : retry + add;
    case 'logs':
      return btn('refreshHistory', t('action.refresh'), 'refresh');
    case 'auto':
      return restore;
    case 'local':
      return btn('about', t('action.about'), 'info');
    case 'sync':
      return (
        btn('syncIn', s.sync ? t('action.syncIn') : t('action.import'), 'download', '', s.canWrite ? '' : 'disabled') +
        btn(
          'syncOut',
          s.sync ? t('action.syncOut') : t('action.export'),
          'upload',
          'primary',
          s.rows.some((d) => d.w && d.h) && s.canWrite ? '' : 'disabled'
        )
      );
  }
}
function pageInfo() {
  return {
    devices: [t('nav.devices'), t('nav.devicesHelp'), 'devices'],
    logs: [t('nav.history'), t('nav.historyHelp'), 'clock'],
    auto: [t('nav.auto'), t('nav.autoHelp'), 'tune'],
    sync: s.sync
      ? [t('nav.sync'), t('nav.syncHelp'), 'cloud']
      : [t('nav.profiles'), t('nav.profilesHelp'), 'folder'],
    local: [t('nav.local'), t('nav.localHelp'), 'gear'],
  };
}
function render(navigate = false) {
  if (!s) return;
  const oldY = query('.scrollarea,.tableBox')?.scrollTop || 0;
  const f = document.activeElement,
    search = f === $('find');
  const selection = search ? [f.selectionStart, f.selectionEnd] : null;
  const focusKey = f?.dataset?.action,
    focusId = f?.dataset?.id,
    focusOption = f?.dataset?.key;
  const parent = f?.closest('#quick,#content,#header,#nav')?.id;
  const pages = pageInfo();
  $('nav').innerHTML = [
    [t('nav.remote'), ['devices', 'logs']],
    [t('nav.manage'), ['auto', 'sync', 'local']],
  ]
    .map(
      ([g, ids]) =>
        `<div class="navgroup"><div class="navlabel">${g}</div>${ids.map((id) => btn('goto', `<span>${pages[id][0]}</span>`, pages[id][2], '', `data-id="${id}" title="${pages[id][0]}" aria-label="${pages[id][0]}" ${view.page === id ? 'aria-current="page"' : ''}`)).join('')}</div>`
    )
    .join('');
  $('quick').innerHTML = `<div class="quickOptions"><div class="navlabel">${t('nav.quick')}</div>
 <div class="quickrow">${t('nav.auto')}${toggle('auto', s.auto, t('nav.auto'), s.canWrite ? '' : 'disabled')}</div>
 <div class="quickrow">${t('auto.select')}${toggle('select', s.select, t('auto.select'), selectDisabled())}</div></div>
 <div class="safefoot">${btn('goto', `<span>${s.ready ? t('nav.safe') : t('nav.unsafe')}</span>`, 'shield', 'protection row' + (s.ready ? '' : ' warn'), `data-id="local" aria-label="${t('nav.protection')}" title="${s.ready ? t('nav.safe') : t('nav.unsafe')}"`)}</div>`;
  const [title, desc] = pages[view.page];
  $('header').innerHTML =
    `<div class="pageid"><h1>${title}</h1><p>${desc}</p></div><div class="hstack tools">${headerExtras()}</div>`;
  $('content').innerHTML = { devices: devicePage, logs: logPage, auto: autoPage, sync: syncPage, local: localPage }[
    view.page
  ]();
  if (view.page === 'devices') refreshRows();
  if (navigate) {
    $('main').scrollTop = 0;
    return;
  }
  const pane = query('.scrollarea,.tableBox');
  if (pane) pane.scrollTop = oldY;
  if (selection && $('find')) {
    $('find').focus({ preventScroll: true });
    $('find').setSelectionRange(...selection);
  } else if (parent && focusKey) {
    const prev = all('[data-action]', $(parent)).find(
      (b) => b.dataset.action === focusKey && b.dataset.id === focusId && b.dataset.key === focusOption
    );
    prev?.focus({ preventScroll: true });
  }
}
function selectDisabled() {
  return !s.canWrite || (!s.select && (!s.ready || !s.trusted || s.original)) ? 'disabled' : '';
}
function statusInfo() {
  const d = active(),
    controlling = s.rows.find((r) => r.name === s.activeName);
  const hw = original();
  const back = btn('restore', t('action.restore'), 'back') + (s.hotkey ? keys() : '');
  if (d)
    return {
      d,
      title: d.label,
      tone: 'green',
      mode: t('device.matched'),
      id: `ScreenFit · ${d.name}`,
      detail: '',
      button: back,
    };
  const info = {
    d: hw,
    title: s.headline,
    mode: s.hasSession ? t('device.working') : t('device.idle'),
    tone: 'blue',
    id: `${hw.label} · ${s.video}`,
    detail: s.secondary,
    button: s.hasSession && !s.original ? back : '',
  };
  if (!s.canWrite) return { ...info, tone: 'amber', mode: t('device.locked') };
  if (s.original) return { ...info, tone: 'amber', mode: t('device.standby') };
  if (!s.trusted)
    return { ...info, tone: 'amber', mode: t('device.grant'), detail: t('device.grantHelp') };
  if (!s.auto)
    return {
      ...info,
      tone: '',
      mode: t('device.paused'),
      button: s.hasSession ? back : btn('toggle', t('device.enable'), '', '', 'data-key="auto"'),
    };
  if (s.phase === 'session.missing') return { ...info, mode: t('device.restoring'), tone: 'amber' };
  if (s.needsRetry) return { ...info, mode: t('device.hold'), tone: 'amber', detail: s.notice || s.secondary };
  if (s.phase === 'session.unknown' && s.activeName) {
    if (controlling && !controlling.on)
      return {
        ...info,
        title: controlling.label,
        mode: t('device.keep'),
        tone: '',
        detail: t('device.disabled'),
        button: btn('edit', t('device.editAction'), 'tune', '', `data-id="${controlling.id}"`),
      };
    return {
      ...info,
      title: s.activeName,
      mode: t('device.original'),
      tone: 'blue',
      detail: t('device.noProfile'),
    };
  }
  if (s.phase === 'session.created') {
    return {
      ...info,
      title: controlling?.label || s.activeName || s.headline,
      mode: t('device.select'),
      tone: 'amber',
      detail: s.secondary,
    };
  }
  if (['session.ambiguous', 'session.collapsed'].includes(s.phase))
    return { ...info, tone: 'amber', mode: t('device.pending') };
  if (s.phase === 'session.idle')
    return { ...info, id: hw.label + ' · ' + t('device.original'), detail: t('device.readyHint') };
  if (s.hasSession && controlling && s.currentName === controlling.name) {
    return { ...info, d: controlling, id: `ScreenFit · ${controlling.name}` };
  }
  return info;
}
function summary() {
  const { d, title, mode, tone, id, detail, button } = statusInfo();
  const hz = s.hz > 0 ? Number(s.hz.toFixed(2)) + ' Hz' : '—';
  return `<section class="panel" id="hero" aria-label="${t('device.online')}"><div class="heroArt">${art(d)}</div>
 <div class="heroInfo"><div class="hstack heroHead"><h2>${esc(title)}</h2>${badge(mode, tone)}</div>
 <div class="hstack screenIdentity">${icon('monitor')}${esc(id)}</div>
 ${detail ? `<p class="reason">${esc(detail)}</p>` : `<dl class="stats"><div><dt>${t('common.stream')}</dt><dd>${screen(d)}</dd></div><div><dt>${t('common.desktop')}</dt><dd>${screen(d, true)}</dd></div><div><dt>${t('device.refresh')}</dt><dd>${hz}</dd></div></dl>`}</div>
 ${button ? `<div class="heroTools">${button}</div>` : ''}</section>`;
}
function autoPage() {
  const multiLocked = !s.canWrite || (!s.multiple && (!s.select || !s.ready || !s.trusted || s.original));
  const multiple = setLine(t('auto.multiple'),
    s.select ? t('auto.multiHelp') : t('auto.multiLocked'),
    toggle('multiple', s.multiple, t('auto.multiple'), multiLocked ? 'disabled' : '')
  );
  return `<div class="scrollarea">${box(t('auto.detect'), setLine(t('nav.auto'), t('auto.autoHelp'), toggle('auto', s.auto, t('nav.auto'), s.canWrite ? '' : 'disabled')) + setLine(t('auto.expand'), t('auto.expandHelp'), toggle('expand', s.expand, t('auto.expand'), s.auto && s.canWrite ? '' : 'disabled')))}
 ${box(t('auto.switch'), setLine(t('auto.select'), t('auto.switchHelp'), toggle('select', s.select, t('auto.select'), selectDisabled())) + multiple + setLine(t('auto.disconnect'), t('auto.disconnectHelp'), badge(t('auto.restore'), 'green', false)) + setLine(t('auto.shortcut'), t('auto.shortcutHelp'), s.hotkey ? keys() : badge(t('auto.offline'), 'amber')))}
 ${tip(!s.ready ? t('auto.noGuard') : s.select ? t('auto.conflict') : t('auto.manual'), s.ready ? '' : 'warn', 'shield')}</div>`;
}
function localPage() {
  const displayLines = s.physical
    .map((m) => {
      const kind = { builtIn: t('local.builtin'), external: t('local.external'), other: t('local.other') }[m.kind];
      const role = m.primary && s.physical.length > 1 ? ' · ' + t('local.primary') : '';
      const name = `${esc(m.label)} <span class="muted panelRole">${kind}${role}</span>`;
      const mode = `${cross(m.w, m.h)} ${t('local.pixels')}　·　${t('device.desktop')} ${cross(m.desktopW, m.desktopH)}${m.hz > 0 ? '　·　' + Number(m.hz.toFixed(2)) + ' Hz' : ''}`;
      const status = m.kind === 'other' ? badge(t('local.ignore'), '', false)
        : m.online ? badge(t('local.online')) : m.suspended ? badge(t('local.suspended'), 'blue') : badge(t('local.inactive'), 'amber');
      return setLine(name, mode, status);
    })
    .join('');
  const theme = seg(
    'appearance',
    [
      ['system', t('common.system')],
      ['light', t('local.light')],
      ['dark', t('local.dark')],
    ],
    s.appearance,
    t('local.setTheme')
  );
  return `<div class="scrollarea">${box(t('local.appearance'), setLine(t('local.language'), t('local.languageHelp'), languagePicker()) + setLine(t('local.theme'), t('local.themeHelp'), theme))}
 ${box(t('local.access'), setLine(t('local.permissions'), t('local.accessHelp'), s.trusted ? badge(t('local.allowed')) : btn('requestAccess', t('action.grant'), 'hand', 'primary')) + setLine(t('local.guard'), t('local.guardHelp'), s.ready ? badge(t('local.ready')) : badge(t('local.unready'), 'amber')))}
 ${box(t('local.displays'), (displayLines || `<p>${t('local.missing')}</p>`) + setLine(t('action.restore'), t('local.restoreHelp'), btn('restore', t('action.restore'), 'back', '', s.hasSession && !s.original ? '' : 'disabled')))}
 ${box(t('local.startup'), setLine(t('local.resident'), t('local.residentHelp'), badge(t('local.running'), 'green')) + setLine(t('local.login'), t('local.loginHelp'), badge(t('local.manual'), '', false)))}</div>`;
}
function syncPage() {
  const enabled = s.rows.filter((d) => d.w && d.h);
  const list = enabled
    .map((d) => {
      const old = remote.rows.find((r) => r.name === d.name);
      const diff =
        !old ||
        old.w !== d.w ||
        old.h !== d.h ||
        old.hd !== d.hd ||
        old.kind !== d.kind ||
        (!!d.platform && old.platform !== d.platform);
      return `<div class="settingline"><div>${deviceLine(d)}</div><div class="rowStack"><span>${screen(d)}</span>${s.sync ? (remote.ready ? badge(!old ? t('profile.new') : diff ? t('profile.diff') : t('profile.same'), diff ? 'amber' : 'green', false) : '') : badge(!d.on ? t('device.paused') : d.hd ? 'HiDPI' : t('common.standard'), '', false)}</div></div>`;
    })
    .join('');
  let caption = s.sync
    ? t('profile.syncHelp')
    : t('profile.private');
  let status = s.sync
    ? box(
        t('profile.backup'),
        setLine(
          '设备分辨率.json',
          remote.error
            ? esc(remote.error)
            : remote.ready
              ? t('profile.existing', remote.rows.length)
              : t('profile.loading'),
          btn('reloadSync', t('action.refresh'), 'refresh')
        )
      )
    : '';
  return `<div class="scrollarea">${tip(caption, '', s.sync ? 'cloud' : 'folder')}
 ${box(t('profile.enabled'), list || `<p>${t('profile.none')}</p>`)}${status}
 ${box(t('profile.tools'),
   setLine(t('fit.manual'), t('fit.manualHelp'), btn('manual',t('editor.add'),'add','',s.canWrite ? '' : 'disabled')) +
   setLine(t('profile.archives'), t('profile.archiveHelp'), btn('archives', t('profile.browse'), 'clock','',s.canWrite ? '' : 'disabled')))}</div>`;
}
function logPage() {
  let events = historyRows.filter((e) => view.logType === 'all' || e.type === view.logType);
  let rows = events
    .map((e) => {
      const named = s.rows.find((d) => d.name === e.who);
      return `<tr><td class="when">${esc(e.time)}<small>${esc(e.day)}</small></td><td><b>${esc(named?.label || e.who)}</b></td><td>${badge(esc(e.title), e.type === 'match' ? 'green' : e.type === 'return' ? 'blue' : 'amber', false)}</td><td>${esc(e.detail)}</td></tr>`;
    })
    .join('');
  return `<div class="filter logFilter"><small>${t('history.count', events.length)}</small><div class="spacer"></div>${seg(
    'logsFilter',
    [
      ['all', t('common.all')],
      ['match', t('history.matched')],
      ['return', t('history.restore')],
      ['warn', t('history.notice')],
    ],
    view.logType,
    t('history.filter')
  )}</div>
 <div class="panel tableBox">${rows ? `<table class="changes" aria-label="${t('nav.history')}"><thead><tr><th class="when">${t('history.time')}</th><th class="where">${t('history.device')}</th><th class="result">${t('history.result')}</th><th>${t('history.detail')}</th></tr></thead><tbody>${rows}</tbody></table>` : empty(t('history.empty'), t('history.emptyHelp'), view.logType !== 'all' ? btn('logsFilter', t('history.all'), '', '', 'data-id="all"') : '')}</div>
 <footer class="footbar"><div class="hstack">${icon('info')}<span>${t('history.note')}</span></div></footer>`;
}
