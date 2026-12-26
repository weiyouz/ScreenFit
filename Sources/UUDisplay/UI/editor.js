'use strict';
function shut(restore = true) {
  if ($('drawer').hidden) return;
  $('drawer').hidden = true;
  $('veil').hidden = true;
  $('app').inert = false;
  $('drawer').innerHTML = '';
  draft = null;
  pending = null;
  $('window').classList.remove('inModal');
  if (restore) {
    if (savedFocus?.isConnected) savedFocus.focus({ preventScroll: true });
    else $('main').focus({ preventScroll: true });
  }
}
function showDrawer(title, desc, body, foot = '', type = '') {
  if ($('drawer').hidden) savedFocus = document.activeElement;
  $('drawer').hidden = false;
  $('veil').hidden = false;
  $('app').inert = true;
  $('window').classList.add('inModal');
  $('drawer').dataset.type = type;
  $('drawer').innerHTML =
    `<header class="drawerHead"><div><h2 id="drawerTitle">${title}</h2><p>${desc}</p></div>${btn('close', '', 'close', 'iconBtn', `aria-label="${t('action.close')}"`)}</header>
 <div class="drawerBody">${body}</div><footer class="drawerFoot">${foot || btn('close', t('action.ok'), '', 'primary')}</footer>`;
  query('#drawer .iconBtn').focus({ preventScroll: true });
}
const standardFoot = (save, text, extra = '') =>
  `<small>${extra}</small>${btn('close', t('action.cancel'))}${btn(save, text, '', 'primary', 'id="confirm"')}`;
function editDevice(id, add = false, manual = false) {
  const d = add ? candidates.find((x) => x.id === id) : get(id);
  if (!d) return;
  const hasSize = d.w > 0 && d.h > 0;
  draft = { d: clone(d), add, manual, lock: hasSize, ratio: hasSize ? d.w / d.h : 1 };
  if (!hasSize) {
    draft.d.on = true;
    const suggestion = d.suggestions.length === 1 ? panelFor(d.suggestions[0]) : null;
    if (suggestion) setBasis(draft.d, suggestion, false);
  }
  showDeviceEditor();
}
function showDeviceEditor() {
  const {d, add} = draft;
  showDrawer(
    `${esc(d.label)}`,
    `${t('device.nameInUU')} · ${esc(d.name)}　${d.os}`,
    `<div id="editor"></div>`,
    standardFoot(
      'save',
      add ? t('editor.add') : t('editor.save'),
      btn('trial', t('trial.start'), 'clock', '', 'id="trialButton" hidden') +
        `<span id="saveHint">${s.activeName === d.name && s.auto ? t('editor.blink') : t('editor.local')}</span>`
    ),
    'edit'
  );
  renderEditor();
}
function choices() {
  const d = draft.d;
  if (d.panel && d.pad != null) {
    const base = { w: d.frame[0], h: d.frame[1] };
    return Fit.factors.map(factor => Fit.size(base, factor, d.pad, d.hd));
  }
  return d.sizes.map(([w, h]) => [
    Fit.round(w, d.hd),
    d.insets && d.pad != null ?
      Fit.round((Fit.round(w, d.hd) * d.frame[1] / d.frame[0]) * (1 - 0.02 * d.pad), d.hd)
      : Fit.round(h, d.hd),
  ]);
}
function presetRow() {
  const d = draft.d;
  return choices()
    .map(([w, h], idx) =>
      btn(
        'preset',
        `<span>${[t('editor.large'), t('common.standard'), t('editor.more')][idx]}</span><small>${screen({ ...d, w, h }, true)}</small>`,
        '',
        '',
        `data-id="${idx}" aria-pressed="${w === d.w && h === d.h}"`
      )
    )
    .join('');
}
function renderEditor() {
  const d = draft.d;
  $('editor').innerHTML = `<figure class="liveView" id="liveSample"></figure>
 ${
   draft.add
     ? `<div class="formBlock"><div class="formlabel">${t('editor.type')}</div>${seg(
         'kind',
         [
           ['tablet', t('common.tablet')],
           ['phone', t('common.phone')],
         ],
         d.kind,
         t('editor.type')
       )}</div>`
     : `<div class="settingline"><div><b>${t('editor.enable')}</b><p>${t('editor.enableHelp')}</p></div>${toggle('deviceOn', d.on, t('editor.enable'))}</div>`
 }
 ${
   d.on
     ? `${specOptions(d)}${d.sizes.length ? `<div class="formBlock"><div class="formlabel">${t('common.desktop')}</div><div class="resolutions" id="presets">${presetRow()}</div></div>` : tip(t('editor.first'))}
 ${
   d.insets && d.sizes.length
     ? `<div class="formBlock"><div class="formlabel">${t('editor.margins')} <small>${t('editor.each')}</small></div>
 ${seg(
   'pad',
   [
     [0, t('editor.fill')],
     [3, '3%'],
     [6, '6%'],
     [8, '8%'],
   ],
   d.pad,
   t('editor.margins')
 )}</div>`
     : ''
 }
 <div class="formBlock"><div class="formlabel">${t('common.stream')} <small>${t('local.pixels')}</small></div>
 <div class="resFields"><label>${t('editor.w')}<input type="text" inputmode="numeric" autocomplete="off" maxlength="5" id="w" placeholder="${t('editor.w')}" value="${Number.isFinite(d.w) && d.w ? d.w : ''}" aria-describedby="invalid" required></label>${btn('lock', '', draft.lock ? 'lock' : 'unlock', 'iconBtn', `id="lock" aria-label="${t('editor.lock')}" title="${t('editor.lock')}" aria-pressed="${draft.lock}"`)}<label>${t('editor.h')}<input type="text" inputmode="numeric" autocomplete="off" maxlength="5" id="h" placeholder="${t('editor.h')}" value="${Number.isFinite(d.h) && d.h ? d.h : ''}" aria-describedby="invalid" required></label></div>
 <div id="invalid" class="errorText" role="alert" hidden></div></div>
 <div class="settingline"><div><b>${t('editor.hd')}</b><p>${t('editor.hdHelp')}</p></div>${toggle('hd', d.hd, t('editor.hd'))}</div>${favoriteOptions(d)}${aliasField(d)}${shareOptions()}`
     : tip(t('editor.paused'))
 }`;
  updateSample();
}
function validate() {
  const d = draft.d;
  if (!d.on) return '';
  if (![d.w, d.h].every((x) => Number.isInteger(x) && x >= 320 && x <= 8192))
    return t('editor.range');
  if (d.hd && (d.w % 2 || d.h % 2)) return t('editor.even');
  return '';
}
function updateSample() {
  const d = draft.d,
    err = validate();
  const out = d.on ? d : original();
  $('liveSample').innerHTML =
    `<div class="editArt">${art(out, 'edit', !err)}</div><figcaption>${err ? t('editor.invalid') : d.on ? `${t('common.desktop')}　<strong>${screen(d, true)}</strong>　${d.hd ? 'HiDPI' : t('editor.one')}` : `${t('device.keep')}　<strong>${esc(out.label)}</strong>`}</figcaption>`;
  if (d.on) {
    updateLibraryControls();
    $('invalid').hidden = !err;
    $('invalid').textContent = err;
    for (const k of ['w', 'h'])
      $(k).setAttribute(
        'aria-invalid',
        String(!!err && (!Number.isInteger(d[k]) || d[k] < 320 || d[k] > 8192 || (d.hd && d[k] % 2 !== 0)))
      );
    all('#presets button').forEach((el, i) => {
      const [w, h] = choices()[i];
      el.disabled = !Fit.integer(w) || !Fit.integer(h);
      el.setAttribute('aria-pressed', String(w === d.w && h === d.h));
    });
  }
  $('confirm').disabled = !!err || !s.canWrite;
  const trial = canPreview(d) && !err && s.canWrite;
  $('trialButton').hidden = !trial;
  $('saveHint').hidden = !!trial;
}
function patchField(el) {
  if (!draft) return;
  const d = draft.d;
  const k = el.id,
    otherk = k === 'w' ? 'h' : 'w';
  const num = /^\d+$/.test(el.value) ? Number(el.value) : NaN;
  d[k] = num;
  draft.usage = null;
  if (Number.isFinite(num) && draft.lock) {
    const v = num * (k === 'w' ? 1 / draft.ratio : draft.ratio);
    d[otherk] = d.hd ? norm(v) : Math.round(v);
    $(otherk).value = d[otherk];
  }
  if (d.insets && (!draft.lock || !Number.isFinite(num) || !num)) {
    d.pad = null;
    all('[data-action=pad]').forEach((b) => b.setAttribute('aria-pressed', 'false'));
  }
  updateSample();
}
function editAction(k) {
  const d = draft.d,
    sy = query('.drawerBody').scrollTop;
  if (k === 'deviceOn') {
    if (d.on) Object.assign(d, clone(get(d.id)));
    d.on = !d.on;
  }
  if (k === 'hd') {
    d.hd = !d.hd;
    if (d.hd) { d.w = norm(d.w); d.h = norm(d.h); }
  }
  renderEditor();
  query('.drawerBody').scrollTop = sy;
  query(`[data-key="${k}"]`, $('editor'))?.focus({ preventScroll: true });
}
