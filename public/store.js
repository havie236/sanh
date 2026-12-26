// Vocabulary, catalogue and every call to Supabase. Screens talk to DB and Store, never to Supabase directly.
// Permissions are enforced by the database (supabase/*.sql); hiding a button here is only for convenience.
const DB = (() => {
  const areas = { q1: tr('Quận 1'), q2: tr('Quận 2'), q3: tr('Quận 3'), q4: tr('Quận 4'), q5: tr('Quận 5'), q6: tr('Quận 6'), q7: tr('Quận 7'), q8: tr('Quận 8'), q10: tr('Quận 10'), q11: tr('Quận 11'), q12: tr('Quận 12'), td: tr('Thảo Điền'), thuduc: tr('Thủ Đức'), bt: tr('Bình Thạnh'), pn: tr('Phú Nhuận'), gv: tr('Gò Vấp'), tb: tr('Tân Bình'), tp: tr('Tân Phú'), btan: tr('Bình Tân'), nb: tr('Nhà Bè'), bc: tr('Bình Chánh'), cc: tr('Củ Chi') };
  const categories = { coworking: tr('Phòng họp, coworking'), cafe: tr('Cafe'), event_centre: tr('Trung tâm sự kiện'), hotel: tr('Khách sạn'), studio: tr('Studio, phim trường'), art: tr('Nghệ thuật, nhà hát'), garden: tr('Workshop, sân vườn') };
  const types = { meeting_room: tr('Phòng họp'), workshop_space: tr('Không gian workshop'), studio: 'Studio' };
  const events = { meeting: tr('Họp'), workshop: tr('Workshop'), training: tr('Đào tạo'), seminar: tr('Hội thảo'), photo_shoot: tr('Chụp ảnh'), filming: tr('Quay phim') };
  const units = { hour: tr('giờ'), session: tr('gói 4 giờ') };
  const priceSteps = [100000, 200000, 500000, 1000000];
  const layouts = ['Bàn họp', 'Lớp học', 'Rạp hát', 'Chữ U', 'Bàn tiệc', 'Đứng'];
  const amenities = { wifi: 'Wi-Fi', ac: tr('Máy lạnh'), projector: tr('Máy chiếu'), screen: tr('Màn hình'), whiteboard: tr('Bảng trắng'), microphone: tr('Micro'), pa: tr('Âm thanh'), stage: tr('Sân khấu'), tables_chairs: tr('Bàn ghế'), natural_light: tr('Ánh sáng tự nhiên'), wheelchair: tr('Lối đi cho xe lăn'), catering: tr('Phục vụ đồ ăn tại chỗ'), own_catering: tr('Được mang đồ ăn từ ngoài'), support: tr('Hỗ trợ kỹ thuật'), parking: tr('Chỗ đậu xe') };
  let all = [], venues = [];
  // Stock photos (public/photos/stock) stand in until a venue has its own. Taken in turn, so neighbours in a list differ.
  const STOCK = { meeting: ['meeting-1', 'meeting-2', 'meeting-3', 'meeting-4', 'meeting-5'], lounge: ['lounge-1', 'lounge-2', 'lounge-3', 'meeting-3', 'studio-6', 'hall-1', 'meeting-1'], big: ['hall-1', 'ballroom-1', 'ballroom-2'], party: ['ballroom-1', 'outdoor-1', 'hall-1', 'ballroom-2'], cafe: ['cafe-1', 'cafe-2', 'cafe-3'], art: ['gallery-1', 'studio-6'], studio: ['studio-1', 'studio-3', 'studio-2', 'studio-4', 'studio-6', 'studio-5'] };
  const group = x => x.status !== 'open' ? (x.space_type === 'studio' ? 'studio' : x.max_capacity >= 80 ? 'big' : x.space_type === 'meeting_room' ? 'meeting' : 'lounge') : { coworking: 'lounge', cafe: 'cafe', event_centre: 'party', hotel: 'big', studio: 'studio', art: 'art', garden: 'cafe' }[x.category];
  const load = (v, s) => { venues = v; const turn = {}; all = s.map(x => { const p = v.find(y => y.venue_id === x.venue_id) || {}, g = group({ ...p, ...x }) || 'lounge', n = turn[g] = (turn[g] ?? -1) + 1; return { ...p, about: p.about && tr(p.about), ward: p.ward && tr(p.ward), ...x, space_name: tr(x.space_name), description: x.description && tr(x.description), quote_note: x.quote_note && tr(x.quote_note), rates: x.rates.map(r => ({ ...r, ...Object.fromEntries(['label', 'deposit', 'includes', 'extra'].filter(k => r[k]).map(k => [k, tr(r[k])])) })), raw: x, mode: x.record_mode === 'demo' ? 'demo' : p.owner_id ? 'partner' : 'real', stock: `photos/stock/${STOCK[g][n % STOCK[g].length]}.jpg`, own_amenities: x.amenities, amenities: p.parking ? [...x.amenities, 'parking'] : x.amenities }; }); };
  // lowest public rate for one unit, or the first unit the space offers; null = a quote is needed
  const from = (s, unit) => { const r = s.rates.filter(r => r.headline), u = unit || (r.some(x => x.unit === 'hour') ? 'hour' : 'session'); return r.filter(x => x.unit === u).sort((a, b) => a.amount - b.amount)[0] || null; };
  // What visitors can find: published spaces, and 'open' ones (a venue whose rooms are not listed yet) unless that venue has published rooms.
  const visible = s => s.status === 'published' || s.status === 'open', rank = s => (s.photos.length ? 0 : from(s) ? 1 : s.status === 'published' ? 2 : s.photo ? 3 : s.hire === 'yes' ? 4 : 5);
  const spaces = () => { const has = new Set(all.filter(s => s.status === 'published').map(s => s.venue_id)); return all.filter(s => visible(s) && s.mode !== 'demo' && (s.status === 'published' || !has.has(s.venue_id))).map((s, i) => [s, i]).sort((a, b) => rank(a[0]) - rank(b[0]) || a[1] - b[1]).map(x => x[0]); };
  const kind = s => types[s.space_type] || categories[s.category] || '';
  return { areas, categories, kinds: { ...types, cafe: categories.cafe, event_centre: categories.event_centre, hotel: categories.hotel, art: categories.art }, kind, visible, types, events, units, priceSteps, layouts, amenities, load, from, all: () => all, venues: () => venues, spaces, space: id => all.find(s => s.space_id === id), original: id => { const s = all.find(s => s.space_id === id); return s && { ...s, ...s.raw }; }, // original = what is stored, for the edit form
    countOf: (n, type) => type === 'meeting_room' ? tr`${n} phòng họp` : type === 'workshop_space' ? tr`${n} không gian workshop` : type === 'studio' ? tr`${n} studio` : tr`${n} không gian`, venue: id => venues.find(v => v.venue_id === id) };
})();

const loadScript = src => new Promise((y, n) => { const e = document.createElement('script'); e.src = src; e.onload = y; e.onerror = () => n(Error('network')); document.head.append(e); });

const Store = (() => {
  const c = window.CONFIG || {}; let sb, me = null, tell = () => {};
  const ok = ({ data, error }) => { if (error) throw Error(error.message); return data; };
  const rpc = async (fn, args) => ok(await sb.rpc(fn, args));
  const load = async () => { const [v, s] = await Promise.all([sb.from('venues').select('*').order('venue_id'), sb.from('spaces').select('*').order('space_id')]); DB.load(ok(v), ok(s)); };
  const who = async session => { if (!session) { me = null; return; } const p = await sb.from('profiles').select('role').eq('id', session.user.id).maybeSingle(); me = { id: session.user.id, email: session.user.email, admin: p.data?.role === 'admin' }; };
  return {
    user: () => me, onUser: f => { tell = f; }, load,
    init: async () => {
      if (!c.supabaseUrl || !c.supabaseKey) throw Error('no_config');
      if (!sb) { if (!window.supabase) await loadScript('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.120.0/dist/umd/supabase.js'); sb = supabase.createClient(c.supabaseUrl, c.supabaseKey, { auth: { flowType: 'pkce' } });
        sb.auth.onAuthStateChange((ev, session) => { if (ev === 'SIGNED_IN' && session?.user.id === me?.id || !['SIGNED_IN', 'SIGNED_OUT'].includes(ev)) return; setTimeout(async () => { await who(session); await load(); tell(); }); }); }
      const { data } = await sb.auth.getSession(); await who(data.session); await load(); },
    sendCode: async email => ok(await sb.auth.signInWithOtp({ email, options: { emailRedirectTo: location.origin + location.pathname } })), verify: async (email, token) => ok(await sb.auth.verifyOtp({ email, token, type: 'email' })), signOut: () => sb.auth.signOut(), google: async () => ok(await sb.auth.signInWithOAuth({ provider: 'google', options: { redirectTo: location.origin + location.pathname } })),
    // everything a signed-in person's screens need, in one go
    mine: async () => { if (!me) return { fav: [], bookings: [], inbox: [], every: [], claims: [], notes: [] };
      const q = (t, o) => sb.from(t).select('*').order(o, { ascending: false }), [fav, bookings, inbox, every, claims, notes] = await Promise.all([q('favourites', 'created_at'), q('bookings', 'created_at').eq('customer_id', me.id), rpc('partner_inbox', {}), me.admin ? q('bookings', 'created_at').then(ok) : [], q('venue_claims', 'created_at').then(ok), q('notifications', 'id').is('read_at', null).then(ok)]);
      return { fav: ok(fav).map(x => x.space_id), bookings: ok(bookings), inbox, every, claims, notes }; },
    setFavourite: async (id, on) => { ok(await (on ? sb.from('favourites').insert({ space_id: id }) : sb.from('favourites').delete().eq('space_id', id))); },
    thread: async id => { const [m, e] = await Promise.all([sb.from('messages').select('*').eq('booking_id', id).order('id'), sb.from('booking_events').select('*').eq('booking_id', id).order('id')]); return { messages: ok(m), events: ok(e) }; },
    blockedOn: async day => ok(await sb.from('blocked_dates').select('space_id').eq('day', day)).map(x => x.space_id),
    blockedDays: async id => ok(await sb.from('blocked_dates').select('day').eq('space_id', id)).map(x => x.day),
    setBlocked: async (id, day, on) => { ok(await (on ? sb.from('blocked_dates').insert({ space_id: id, day }) : sb.from('blocked_dates').delete().eq('space_id', id).eq('day', day))); },
    create: (s, d) => rpc('request_booking', { p_space_id: s.space_id, p_event_type: d.event, p_date: d.date, p_start: d.start, p_end: d.end, p_guests: +d.guests, p_note: d.note, p_accepted: d.ok, p_request_key: d.key, p_name: d.name, p_phone: '', p_flexible: d.flexible }),
    withdraw: id => rpc('withdraw_booking', { p_id: id }), answer: (id, yes) => rpc('answer_quote', { p_id: id, p_accept: yes }), send: (id, body) => rpc('send_message', { p_id: id, p_body: body }), read: id => rpc('mark_read', { p_id: id }),
    quote: (id, q) => rpc('send_quote', { p_id: id, p_amount: q.amount, p_deposit: q.deposit, p_note: q.note, p_days: q.days }), decide: (id, yes, why) => rpc('decide_booking', { p_id: id, p_approve: yes, p_reason: why || '' }),
    claim: (id, message) => rpc('claim_venue', { p_venue_id: id, p_message: message }), decideClaim: (id, yes) => rpc('decide_claim', { p_id: id, p_approve: yes }),
    saveVenue: p => rpc('save_venue', { p }), saveSpace: p => rpc('save_space', { p }), setListed: (id, on) => rpc('set_venue_listed', { p_venue_id: id, p_on: on }), setStatus: (id, st) => rpc('set_space_status', { p_space_id: id, p_status: st }),
    upload: async blob => { const path = `${me.id}/${uuid()}.jpg`; ok(await sb.storage.from('space-photos').upload(path, blob, { contentType: 'image/jpeg' })); return sb.storage.from('space-photos').getPublicUrl(path).data.publicUrl; }
  };
})();
