'use strict';
// Bundled strings arrive over the local bridge. Never look up device names or other user data.
let language = { code: '', messages: {}, choices: [] };
function t(id, ...values) {
  const format = language.messages[id] || id;
  return format.replace(/\{(\d+)\}/g, (slot, n) => values[n] ?? slot);
}
function setLanguage(strings) {
  language = strings;
  document.documentElement.lang = strings.code;
  query('.skip').textContent = t('nav.skip');
  $('sidebar').setAttribute('aria-label', t('nav.main'));
  $('nav').setAttribute('aria-label', t('nav.tabs'));
  $('toast').hidden = true;
  historyRows = [];
  historyStamp = '';
}
function languagePicker() {
  const choices = [{ code: 'system', name: t('common.system') }, ...language.choices];
  const options = choices.map(({ code, name }) =>
    `<option value="${code}" lang="${code === 'system' ? language.code : code}" ${s.language === code ? 'selected' : ''}>${esc(name)}</option>`
  );
  return `<select id="language" class="optionPicker" aria-label="${esc(t('local.language'))}">${options.join('')}</select>`;
}
document.addEventListener('change', async (event) => {
  if (event.target.id !== 'language') return;
  const select = event.target;
  if (!s || busy) { select.value = s?.language || 'system'; return; }
  select.disabled = true;
  await mutate('language', { key: select.value });
  if (select.isConnected) {
    select.value = s.language;
    select.disabled = false;
  }
  $('language')?.focus({ preventScroll: true });
});
