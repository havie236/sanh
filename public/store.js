// Vocabulary, catalogue and every call to Supabase. Screens talk to DB and Store, never to Supabase directly.
// Permissions are enforced by the database (supabase/*.sql); hiding a button here is only for convenience.
const DB = (() => {
  const areas = { q1: 'Quận 1', q3: 'Quận 3', q4: 'Quận 4', q7: 'Quận 7', q10: 'Quận 10', q12: 'Quận 12', pn: 'Phú Nhuận', tp: 'Tân Phú', td: 'Thảo Điền', thuduc: 'Thủ Đức' };
  const types = { meeting_room: 'Phòng họp', workshop_space: 'Không gian workshop', studio: 'Studio' };
  const events = { meeting: 'Họp', workshop: 'Workshop', training: 'Đào tạo', photo_shoot: 'Chụp ảnh', filming: 'Quay phim' };
  const units = { hour: 'giờ', session: 'gói 4 giờ' };
  const priceSteps = [100000, 200000, 500000, 1000000];
  const layouts = ['Bàn họp', 'Lớp học', 'Rạp hát', 'Chữ U', 'Bàn tiệc', 'Đứng'];
  const amenities = { wifi: 'Wi-Fi', ac: 'Máy lạnh', projector: 'Máy chiếu', screen: 'Màn hình', whiteboard: 'Bảng trắng', microphone: 'Micro', pa: 'Âm thanh', stage: 'Sân khấu', tables_chairs: 'Bàn ghế', natural_light: 'Ánh sáng tự nhiên', wheelchair: 'Lối đi cho xe lăn', catering: 'Phục vụ đồ ăn tại chỗ', own_catering: 'Được mang đồ ăn từ ngoài', support: 'Hỗ trợ kỹ thuật', parking: 'Chỗ đậu xe' };
  const scene = { meeting_room: 'meeting', workshop_space: 'workshop', studio: 'studio' }, tones = ['sage', 'clay', 'navy', 'stone'];
  let all = [], venues = [];
  const hash = s => [...String(s)].reduce((a, c) => (a * 31 + c.charCodeAt(0)) % 997, 7);
  const load = (v, s) => { venues = v; all = s.map(x => { const p = v.find(y => y.venue_id === x.venue_id) || {}; return { ...p, ...x, mode: x.record_mode === 'demo' ? 'demo' : p.owner_id ? 'partner' : 'real', image: x.image || `placeholder:${scene[x.space_type]}/${tones[hash(x.space_id) % 4]}`, own_amenities: x.amenities, amenities: p.parking ? [...x.amenities, 'parking'] : x.amenities }; }); };
  // lowest public rate for one unit, or the first unit the space offers; null = a quote is needed
  const from = (s, unit) => { const r = s.rates.filter(r => r.headline), u = unit || (r.some(x => x.unit === 'hour') ? 'hour' : 'session'); return r.filter(x => x.unit === u).sort((a, b) => a.amount - b.amount)[0] || null; };
  return { areas, types, events, units, priceSteps, layouts, amenities, load, from, all: () => all, venues: () => venues, spaces: () => all.filter(s => s.status === 'published'), space: id => all.find(s => s.space_id === id), venue: id => venues.find(v => v.venue_id === id) };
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
    sendCode: async email => ok(await sb.auth.signInWithOtp({ email, options: { emailRedirectTo: location.origin + location.pathname } })), verify: async (email, token) => ok(await sb.auth.verifyOtp({ email, token, type: 'email' })), signOut: () => sb.auth.signOut(),
    // everything a signed-in person's screens need, in one go
    mine: async () => { if (!me) return { fav: [], bookings: [], inbox: [], every: [], claims: [], notes: [] };
      const q = (t, o) => sb.from(t).select('*').order(o, { ascending: false }), [fav, bookings, inbox, every, claims, notes] = await Promise.all([q('favourites', 'created_at'), q('bookings', 'created_at').eq('customer_id', me.id), rpc('partner_inbox', {}), me.admin ? q('bookings', 'created_at').then(ok) : [], q('venue_claims', 'created_at').then(ok), q('notifications', 'id').is('read_at', null).then(ok)]);
      return { fav: ok(fav).map(x => x.space_id), bookings: ok(bookings), inbox, every, claims, notes }; },
    setFavourite: async (id, on) => { ok(await (on ? sb.from('favourites').insert({ space_id: id }) : sb.from('favourites').delete().eq('space_id', id))); },
    thread: async id => { const [m, e] = await Promise.all([sb.from('messages').select('*').eq('booking_id', id).order('id'), sb.from('booking_events').select('*').eq('booking_id', id).order('id')]); return { messages: ok(m), events: ok(e) }; },
    blockedOn: async day => ok(await sb.from('blocked_dates').select('space_id').eq('day', day)).map(x => x.space_id),
    blockedDays: async id => ok(await sb.from('blocked_dates').select('day').eq('space_id', id)).map(x => x.day),
    setBlocked: async (id, day, on) => { ok(await (on ? sb.from('blocked_dates').insert({ space_id: id, day }) : sb.from('blocked_dates').delete().eq('space_id', id).eq('day', day))); },
    create: (s, d) => rpc('request_booking', { p_space_id: s.space_id, p_event_type: d.event, p_date: d.date, p_start: d.start, p_end: d.end, p_guests: +d.guests, p_note: d.note, p_accepted: d.ok, p_request_key: d.key, p_name: d.name, p_phone: d.phone, p_flexible: d.flexible }),
    withdraw: id => rpc('withdraw_booking', { p_id: id }), answer: (id, yes) => rpc('answer_quote', { p_id: id, p_accept: yes }), send: (id, body) => rpc('send_message', { p_id: id, p_body: body }), read: id => rpc('mark_read', { p_id: id }),
    quote: (id, q) => rpc('send_quote', { p_id: id, p_amount: q.amount, p_deposit: q.deposit, p_note: q.note, p_days: q.days }), decide: (id, yes, why) => rpc('decide_booking', { p_id: id, p_approve: yes, p_reason: why || '' }),
    claim: (id, message) => rpc('claim_venue', { p_venue_id: id, p_message: message }), decideClaim: (id, yes) => rpc('decide_claim', { p_id: id, p_approve: yes }),
    saveVenue: p => rpc('save_venue', { p }), saveSpace: p => rpc('save_space', { p }), setStatus: (id, st) => rpc('set_space_status', { p_space_id: id, p_status: st }),
    upload: async blob => { const path = `${me.id}/${uuid()}.jpg`; ok(await sb.storage.from('space-photos').upload(path, blob, { contentType: 'image/jpeg' })); return sb.storage.from('space-photos').getPublicUrl(path).data.publicUrl; }
  };
})();
