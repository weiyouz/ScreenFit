'use strict';
let library = null;
const panelFor = (id) => library?.panels.find((entry) => entry.id === id);
const panelName = (p) => p.name + (p.side === 'inner' ? ' · ' + t('fit.inner') :
  p.side === 'outer' ? ' · ' + t('fit.outer') : '');
const orientationOf = (base) => base.w < base.h ? 'portrait' : 'landscape';

function manualForm() {
  showDrawer(t('fit.manual'), t('fit.manualHelp'),
    `<label class="formBlock fullField">${t('device.nameInUU')}
      <input id="manualName" type="text" maxlength="255" value="${esc(s.activeName && !s.rows.some(r => r.name===s.activeName) ? s.activeName : '')}" autocomplete="off"></label>`,
    standardFoot('prepare', t('fit.continue')), 'manual');
  $('manualName').focus();
}
function referenceFor(d) {
  const [w, h] = d.frame.every(Fit.integer) ? d.frame : [d.w, d.h];
  const ref = { w, h };
  if (d.panel) ref.panel = d.panel;
  if (Fit.margins.includes(d.pad) && Fit.matches(ref, d.w, d.h, d.pad)) ref.margin = d.pad;
  else if (!d.frame.every(Fit.integer)) ref.margin = 0;
  return ref;
}
function setBasis(d, source, portrait, margin = 0) {
  const high = Math.max(source.w, source.h), low = Math.min(source.w, source.h);
  const base = portrait ? { w: low, h: high } : { w: high, h: low };
  d.panel = source.id || source.panel || null;
  if (source.kind) d.kind = source.kind;
  d.frame = [base.w, base.h];
  d.sizes = Fit.factors.map((factor) => Fit.size(base, factor, 0, d.hd));
  d.insets = true;
  d.pad = margin;
  [d.w, d.h] = Fit.size(base, 1, margin ?? 0, d.hd);
  draft.lock = true;
  draft.ratio = d.w / d.h;
}
function chooseBasis(value) {
  const d = draft.d;
  const panel = panelFor(value);
  const ratio = library.ratios.find((r) => r.name === value);
  if (panel || ratio) {
    setBasis(d, panel || ratio, d.frame[0] < d.frame[1]);
  } else {
    // A custom calibration must never retain another model's public identifier.
    d.panel = null;
    d.frame = [0, 0];
    d.sizes = [];
    d.insets = false;
    d.pad = null;
    draft.lock = false;
  }
  draft.usage = null;
  draft.choice = value;
  refreshEditor('#spec');
}
function rotateBasis(orientation) {
  const d = draft.d;
  const base = referenceFor(d);
  if (orientation === orientationOf(base)) return;
  const scale = d.w / base.w, margin = base.margin ?? 0;
  setBasis(d, base, orientation === 'portrait', margin);
  [d.w, d.h] = Fit.size({ w: d.frame[0], h: d.frame[1] }, scale, margin, d.hd);
  draft.ratio = d.w / d.h;
  refreshEditor(`[data-action=orientation][data-id="${orientation}"]`);
}
function refreshEditor(selector) {
  const body = query('.drawerBody'), scroll = body.scrollTop;
  renderEditor();
  body.scrollTop = scroll;
  if (selector) query(selector)?.focus({ preventScroll: true });
}
function specOptions(d) {
  const selected = draft.choice ?? d.panel ?? '';
  const option = (id, label) => `<option value="${esc(id)}" ${id===selected ? 'selected' : ''}>${esc(label)}</option>`;
  const items = library.panels.slice().sort((a,b) => Number(d.suggestions.includes(b.id))-Number(d.suggestions.includes(a.id)));
  const list = items.map(p => option(p.id, `${panelName(p)} · ${p.w} × ${p.h}`)).join('');
  const ratios = library.ratios.map(r => option(r.name, `${r.name} · ${r.w} × ${r.h}`)).join('');
  const panel = panelFor(d.panel);
  const hint = !d.panel && !d.sizes.length && d.suggestions.length > 1 ? t('fit.ambiguous') :
    panel ? `${esc(new URL(panel.source).hostname)} · ${esc(library.checked)}` : '';
  const orientation = d.sizes.length ? seg('orientation', [
    ['landscape', t('fit.landscape')], ['portrait', t('fit.portrait')]
  ], orientationOf(referenceFor(d)), t('fit.orientation')) : '';
  return `<div class="formBlock basis">
    <label for="spec" class="formlabel">${t('fit.basis')}</label>
    <select id="spec">${option('', t('fit.custom'))}
      <optgroup label="${t('fit.models')}">${list}</optgroup>
      <optgroup label="${t('fit.ratios')}">${ratios}</optgroup>
    </select>
    <div class="basisMeta">${hint ? `<small>${hint}</small>` : ''}${orientation}</div>
  </div>`;
}
function variant(d) {
  return { w: d.w, h: d.h, hd: d.hd, reference: referenceFor(d) };
}
function sameVariant(a,b) {
  return a.w === b.w && a.h === b.h && a.hd === b.hd &&
    a.reference.w === b.reference.w && a.reference.h === b.reference.h &&
    a.reference.panel === b.reference.panel && a.reference.margin === b.reference.margin;
}
function chooseSaved(item) {
  const d = draft.d;
  const ref = item.reference;
  d.hd = item.hd;
  setBasis(d, ref, ref.w < ref.h, ref.margin ?? null);
  d.w = item.w;
  d.h = item.h;
  draft.ratio = d.w / d.h;
  draft.lock = true;
  draft.choice = d.panel || '';
  refreshEditor();
}
function toggleFavorite() {
  if (validate()) return;
  const d = draft.d;
  const v = variant(d);
  const index = d.favorites.findIndex(item => sameVariant(v, item));
  if (index >= 0) d.favorites.splice(index, 1);
  else if (d.favorites.length < 8) d.favorites.push(v);
  else return notice(t('fit.limit'));
  refreshEditor('[data-action=favorite]');
}
function favoriteOptions(d) {
  const items = d.favorites.map((item, i) => {
    const p = panelFor(item.reference.panel);
    const label = (p ? panelName(p) + ' · ' : '') + item.w + ' × ' + item.h + (item.hd ? ' HiDPI' : '');
    return btn('useFavorite', esc(label), '', '', `data-id="${i}"`);
  }).join('');
  return `<div class="formBlock variants">
    <div class="between"><span class="formlabel">${t('fit.favorites')}</span>${btn('favorite', '', '', '', 'id="bookmark"')}</div>
    <div class="variantList">${items}</div></div>`;
}
function communityValue(d) {
  const panel = panelFor(d.panel);
  const base = referenceFor(d);
  if (!panel || base.margin == null || validate() ||
      Math.max(base.w,base.h) !== panel.w || Math.min(base.w,base.h) !== panel.h) return null;
  const usage = draft.usage || (base.margin ? 'comfort' : d.w < base.w ? 'reading' : d.w > base.w ? 'workspace' : 'fit');
  return { schema:'screenfit.community/v1', panel:panel.id, orientation:orientationOf(base),
    width:d.w, height:d.h, hiDPI:d.hd, margin:base.margin, usage };
}
function updateLibraryControls() {
  const d = draft.d;
  const item = variant(d);
  const favorite = d.favorites.some(v => sameVariant(v, item));
  $('bookmark').textContent = favorite ? t('fit.remove') : t('fit.favorite');
  $('bookmark').disabled = !!validate();
  $('showShare').disabled = !communityValue(d);
  $('shareInfo').textContent = communityValue(d) ? t('share.privacy') : t('share.requireModel');
}
function shareOptions() {
  return `<div class="formBlock shareBlock"><div class="formlabel">${t('share.title')}</div>
    <p id="shareInfo"></p><div class="shareButtons">
    ${btn('shareImport',t('share.import'),'download')}
    ${btn('showShare',t('share.preview'),'upload','','id="showShare"')}
    </div></div>`;
}
function previewShare() {
  const profile = communityValue(draft.d);
  if (!profile) return;
  const labels = { fit:t('usage.fit'), reading:t('usage.reading'), workspace:t('usage.workspace'), comfort:t('usage.comfort') };
  const usages = Object.keys(labels).map(id =>
    `<option value="${id}" ${profile.usage===id ? 'selected' : ''}>${labels[id]}</option>`).join('');
  showDrawer(t('share.preview'), t('share.privacy'),
    `<h3>${esc(panelName(panelFor(profile.panel)))}</h3>
    <label class="fullField">${t('share.usage')}<select id="usage">${usages}</select></label>
    <pre id="publicFields">${esc(JSON.stringify(profile, null, 2))}</pre>${tip(t('share.offline'))}`,
    btn('backToEdit', t('fit.back')) + btn('shareExport', t('share.export'), 'upload', 'primary'), 'share');
}
function importShare(value) {
  // Reading a file changes only the unsaved draft. All options on this Mac stay unchanged.
  const panel = panelFor(value.panel);
  if (!panel) return notice(t('share.invalid'));
  const d = draft.d;
  draft.usage = value.usage;
  draft.choice = panel.id;
  d.hd = value.hiDPI;
  setBasis(d, panel, value.orientation === 'portrait', value.margin);
  d.w = value.width;
  d.h = value.height;
  draft.ratio = d.w / d.h;
  draft.imported = true;
  refreshEditor();
  query('.drawerBody').scrollTop = 0;
  notice(t('share.review'));
}
function aliasField(d) {
  return `<label class="fullField formBlock">${t('fit.alias')}
    <input id="alias" type="text" maxlength="64" placeholder="${esc(d.name)}" value="${esc(d.alias || '')}" autocomplete="off"></label>`;
}
function openBackups({archives}) {
  const when = new Intl.DateTimeFormat(language.code, {dateStyle:'medium',timeStyle:'medium'});
  const list = archives.map(r => btn('openArchive',
    `<span>${esc(when.format(r.date*1000))}</span><small>${r.count} · ${t('nav.profiles')}</small>`,
    '', 'listPick', `data-id="${esc(r.id)}"`)).join('');
  showDrawer(t('profile.archives'), t('profile.archiveHelp'), list || tip(t('profile.emptyArchives')));
}
document.addEventListener('change', event => {
  if (!draft || busy) return;
  if (event.target.id === 'spec') chooseBasis(event.target.value);
  if (event.target.id === 'usage') {
    draft.usage = event.target.value;
    $('publicFields').textContent = JSON.stringify(communityValue(draft.d), null, 2);
  }
});
