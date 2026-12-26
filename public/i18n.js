// Language. Vietnamese is the default and is written in the code; English comes from en.js.
// tr('text') and tr`text with ${values}` return the text in the chosen language.
const LANG = (() => {
  const u = new URL(location.href), q = u.searchParams.get('lang'); let l = q; try { l ||= localStorage.getItem('sanh-lang'); if (q) localStorage.setItem('sanh-lang', q); } catch (e) {}
  l = l === 'en' ? 'en' : 'vi';
  // English stays in the address, so a shared link opens in English too
  if (l === 'en' && q !== 'en') { u.searchParams.set('lang', 'en'); history.replaceState(null, '', u); }
  return l;
})();
const LOCALE = LANG === 'en' ? 'en-GB' : 'vi-VN';
const tr = (s, ...v) => {
  const k = typeof s === 'string' ? s : s.join('{}'), val = i => { const x = v[i]; return x == null || x === false ? '' : x; };
  const t = LANG === 'en' ? window.EN[k] : null;
  if (t == null) return typeof s === 'string' ? s : s.reduce((a, x, i) => a + val(i - 1) + x);
  return t.replace(/\{(\d+)(?:\|([^|}]*)\|([^}]*))?\}/g, (_, i, one, many) => one == null ? val(i) : +v[i] === 1 ? one : many);
};
const setLang = l => { try { localStorage.setItem('sanh-lang', l); } catch (e) {} const u = new URL(location.href); if (l === 'en') u.searchParams.set('lang', 'en'); else u.searchParams.delete('lang'); history.replaceState(null, '', u); location.reload(); };
document.documentElement.lang = LANG;
if (LANG === 'en') { document.title = 'Rent meeting rooms, workshop spaces and studios in Ho Chi Minh City | Sảnh'; const h = document.querySelector('#root h1'); if (h) h.textContent = tr('Tìm không gian phù hợp cho sự kiện của bạn'); }
