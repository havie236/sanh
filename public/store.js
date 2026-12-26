// Vocabulary, catalogue and storage. The screens only talk to DB and Store, never to Supabase directly.
window.DB = (() => {
  const areas = { q1: 'Quận 1', q3: 'Quận 3', q4: 'Quận 4', q7: 'Quận 7', q10: 'Quận 10', q12: 'Quận 12', pn: 'Phú Nhuận', tp: 'Tân Phú', td: 'Thảo Điền', thuduc: 'Thủ Đức' };
  // schematic positions (percent of the area map), not coordinates
  const spots = { q12: [26, 12], tp: [13, 40], pn: [41, 40], q10: [29, 63], q3: [42, 53], q1: [56, 60], q4: [59, 74], q7: [71, 90], td: [73, 36], thuduc: [82, 17] };
  const types = { meeting_room: 'Phòng họp', workshop_space: 'Không gian workshop', studio: 'Studio' };
  const events = { meeting: 'Họp', workshop: 'Workshop', training: 'Đào tạo', photo_shoot: 'Chụp ảnh', filming: 'Quay phim' };
  const units = { hour: 'giờ', session: 'gói 4 giờ' };
  const priceSteps = [100000, 200000, 500000, 1000000];
  const amenities = { wifi: 'Wi-Fi', ac: 'Máy lạnh', projector: 'Máy chiếu', screen: 'Màn hình', whiteboard: 'Bảng trắng', microphone: 'Micro', pa: 'Âm thanh', stage: 'Sân khấu', tables_chairs: 'Bàn ghế', natural_light: 'Ánh sáng tự nhiên', wheelchair: 'Lối đi cho xe lăn', catering: 'Phục vụ đồ ăn tại chỗ', own_catering: 'Được mang đồ ăn từ ngoài', support: 'Hỗ trợ kỹ thuật', parking: 'Chỗ đậu xe' };
  const scene = { meeting_room: 'meeting', workshop_space: 'workshop', studio: 'studio' }, tones = ['sage', 'clay', 'navy', 'stone'];
  let all = [];
  const load = (venues, spaces) => { all = spaces.map((s, i) => { const v = venues.find(v => v.venue_id === s.venue_id) || {}; return { ...v, ...s, image: s.image || `placeholder:${scene[s.space_type]}/${tones[(+String(s.venue_id).slice(1) + i) % 4 || 0]}`, amenities: v.parking ? [...s.amenities, 'parking'] : s.amenities }; }); };
  const from = (s, unit) => { const r = s.rates.filter(r => r.headline), u = unit || (r.some(x => x.unit === 'hour') ? 'hour' : 'session'); return r.filter(x => x.unit === u).sort((a, b) => a.amount - b.amount)[0] || null; };
  return { areas, spots, types, events, units, priceSteps, amenities, load, from, all: () => all, spaces: () => all.filter(s => s.status === 'published'), space: id => all.find(s => s.space_id === id) };
})();

window.Store = (() => {
  const c = window.CONFIG || {};
  const utc = (d, t) => new Date(`${d}T${t}:00+07:00`).toISOString(), now = () => new Date().toISOString();

  // ---- demo: one pretend customer who can also open the admin screen; saved in this browser only
  const demo = () => {
    const K = 'sanh-demo-1'; let s = { fav: [], bookings: [], status: {} };
    try { s = { ...s, ...JSON.parse(localStorage.getItem(K)) }; } catch (e) {}
    const save = () => { try { localStorage.setItem(K, JSON.stringify(s)); } catch (e) {} };
    const catalogue = () => DB.load(SAMPLE.venues, SAMPLE.spaces.map(x => ({ ...x, status: s.status[x.space_id] || x.status })));
    const move = (id, state, reason) => { const b = s.bookings.find(b => b.id === id); if (!b || b.state !== 'pending') throw Error('not_pending'); b.state = state; b.decision_reason = reason || null; b.events.push({ to_state: state, created_at: now(), reason }); save(); };
    return { live: false, init: async () => catalogue(), onUser: () => {}, user: () => ({ email: 'Khách dùng thử', admin: true, demo: true }),
      favourites: async () => [...s.fav], setFavourite: async (id, on) => { s.fav = on ? [...new Set([...s.fav, id])] : s.fav.filter(x => x !== id); save(); },
      bookings: async () => s.bookings.map(b => ({ ...b })), allBookings: async () => s.bookings.map(b => ({ ...b })),
      create: async (sp, d) => { if (s.bookings.some(b => b.id === d.key)) return; s.bookings.unshift({ id: d.key, reference: 'THU-' + String(s.bookings.length + 1).padStart(3, '0'), space_id: sp.space_id, space_name: sp.space_name, venue_name: sp.venue_name, request_mode: sp.record_mode, event_type: d.event, guests: +d.guests, start_at: utc(d.date, d.start), end_at: utc(d.date, d.end), note: d.note.trim(), estimate: d.estimate, state: 'pending', created_at: now(), events: [{ to_state: 'pending', created_at: now() }] }); save(); },
      withdraw: async id => move(id, 'withdrawn'), decide: async (id, ok, reason) => move(id, ok ? (s.bookings.find(b => b.id === id).request_mode === 'demo' ? 'confirmed_demo' : 'reviewed_test') : 'declined', reason.trim()),
      setStatus: async (id, st) => { if (st === 'published' && !DB.space(id).max_capacity) throw Error('published_needs_capacity'); s.status[id] = st; save(); catalogue(); } };
  };

  // ---- live: Supabase. Permissions are enforced by the database (supabase/01_schema.sql), not here.
  const live = () => {
    let sb, me = null, tell = () => {};
    const ok = ({ data, error }) => { if (error) throw Error(error.message); return data; };
    const script = src => new Promise((y, n) => { const e = document.createElement('script'); e.src = src; e.onload = y; e.onerror = () => n(Error('network')); document.head.append(e); });
    const catalogue = async () => { const [v, s] = await Promise.all([sb.from('venues').select('*').order('venue_id'), sb.from('spaces').select('*').order('space_id')]); DB.load(ok(v), ok(s)); };
    const who = async session => { if (!session) { me = null; return; } const p = await sb.from('profiles').select('role').eq('id', session.user.id).maybeSingle(); me = { id: session.user.id, email: session.user.email, admin: p.data?.role === 'admin' }; };
    const list = async mine => { let q = sb.from('bookings').select('*').order('created_at', { ascending: false }); if (mine) q = q.eq('customer_id', me.id); const b = ok(await q), e = b.length ? ok(await sb.from('booking_events').select('*').in('booking_id', b.map(x => x.id)).order('id')) : []; return b.map(x => ({ ...x, events: e.filter(y => y.booking_id === x.id) })); };
    return { live: true, onUser: f => { tell = f; }, user: () => me,
      init: async () => { await script('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.120.0/dist/umd/supabase.js'); sb = supabase.createClient(c.supabaseUrl, c.supabaseKey, { auth: { flowType: 'pkce' } });
        const { data } = await sb.auth.getSession(); await who(data.session); await catalogue();
        sb.auth.onAuthStateChange((ev, session) => { if (ev === 'SIGNED_IN' && session?.user.id === me?.id || !['SIGNED_IN', 'SIGNED_OUT'].includes(ev)) return; setTimeout(async () => { await who(session); await catalogue(); tell(); }); }); },
      sendCode: async email => ok(await sb.auth.signInWithOtp({ email, options: { emailRedirectTo: location.origin + location.pathname } })), verify: async (email, token) => ok(await sb.auth.verifyOtp({ email, token, type: 'email' })), signOut: async () => { await sb.auth.signOut(); },
      favourites: async () => me ? ok(await sb.from('favourites').select('space_id').order('created_at', { ascending: false })).map(x => x.space_id) : [],
      setFavourite: async (id, on) => { on ? ok(await sb.from('favourites').insert({ space_id: id })) : ok(await sb.from('favourites').delete().eq('space_id', id)); },
      bookings: () => list(true), allBookings: () => list(false),
      create: async (sp, d) => ok(await sb.rpc('create_booking', { p_space_id: sp.space_id, p_event_type: d.event, p_date: d.date, p_start: d.start, p_end: d.end, p_guests: +d.guests, p_note: d.note, p_accepted: d.ok, p_request_key: d.key })),
      withdraw: async id => ok(await sb.rpc('withdraw_booking', { p_id: id })), decide: async (id, yes, reason) => ok(await sb.rpc('decide_booking', { p_id: id, p_approve: yes, p_reason: reason })),
      setStatus: async (id, st) => { ok(await sb.rpc('set_space_status', { p_space_id: id, p_status: st })); await catalogue(); } };
  };
  return c.supabaseUrl && c.supabaseKey ? live() : demo();
})();
