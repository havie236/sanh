"""Turn the market-research workbook into data.js.  python3 build_data.py <workbook.xlsx>   (writes supabase/04_listings.sql)
Untranslated text is kept as written in the sheet and reported, never dropped or guessed."""
import openpyxl, json, re, sys
src = sys.argv[1]
wb = openpyxl.load_workbook(src, data_only=True)
T = {w.title: [dict(zip([c.value for c in w[1]], r)) for r in w.iter_rows(min_row=2, values_only=True) if r[0]] for w in wb}
missing = set()
# --- mapping rules ---------------------------------------------------------
TYPE = {'Meeting Room': 'meeting_room', 'Conference Room': 'meeting_room', 'Boardroom': 'meeting_room', 'Training Room': 'workshop_space', 'Workshop Space': 'workshop_space', 'Function Room': 'workshop_space', 'Studio': 'studio',
        'Ballroom': None, 'Outdoor Space': None}  # None = out of scope (PD02), not published
EVENT = {'Meeting': 'meeting', 'Workshop': 'workshop', 'Training': 'training', 'Conference': 'seminar', 'Seminar': 'seminar', 'Photography': 'photo_shoot', 'Filming': 'filming'}
UNIT = {'Per Hour': 'hour', 'Per Session': 'session'}
AREA = {'V001': 'td', 'V002': 'q1', 'V003': 'td', 'V004': 'q1', 'V005': 'q1', 'V006': 'td', 'V007': 'thuduc', 'V008': 'pn', 'V009': 'q1', 'V010': 'q7', 'V011': 'q4', 'V012': 'q7', 'V013': 'q3', 'V014': 'q12', 'V015': 'thuduc', 'V016': 'tp', 'V017': 'q10', 'V018': 'q3', 'V019': 'q1', 'V020': 'q1'}
# Placed by street from general knowledge of the city, accurate to a few hundred metres at best. Shown as "approximate" until an admin confirms the pin.
GEO = {'V001': (10.8036, 106.7315), 'V002': (10.7895, 106.6995), 'V003': (10.8030, 106.7395), 'V004': (10.7820, 106.7060), 'V005': (10.7915, 106.6935), 'V006': (10.8045, 106.7375), 'V007': (10.7700, 106.7560), 'V008': (10.7985, 106.6860), 'V009': (10.7860, 106.6985), 'V010': (10.7290, 106.7210),
       'V011': (10.7610, 106.7010), 'V012': (10.7530, 106.7280), 'V013': (10.7875, 106.6840), 'V014': (10.8420, 106.6290), 'V015': (10.8290, 106.7140), 'V016': (10.7870, 106.6290), 'V017': (10.7830, 106.6660), 'V018': (10.7850, 106.6950), 'V019': (10.7738, 106.7045), 'V020': (10.7757, 106.7012)}
AMEN = {'Wi-Fi': 'wifi', 'Air Conditioning': 'ac', 'Projector': 'projector', 'LED Screen / TV': 'screen', 'Microphone': 'microphone', 'Sound System': 'pa', 'Whiteboard': 'whiteboard', 'Stage': 'stage', 'Tables and Chairs': 'tables_chairs', 'Natural Light': 'natural_light', 'Wheelchair Accessibility': 'wheelchair', 'In-house Catering': 'catering', 'External Catering Allowed': 'own_catering', 'Technical Support': 'support'}
LAY = {'Theatre Capacity': 'Rạp hát', 'Classroom Capacity': 'Lớp học', 'Boardroom Capacity': 'Bàn họp', 'U-shape Capacity': 'Chữ U', 'Banquet Capacity': 'Bàn tiệc', 'Standing Capacity': 'Đứng'}
CAPNOTE = {'S021': 'Quảng bá cho hơn 40 khách', 'S041': 'Có lựa chọn 30, 50 và 100 chỗ'}
FEATURED = {'S039', 'S044', 'S046'}
VI = {
'Coworking location with bookable meeting rooms and indoor and rooftop event areas.': 'Không gian làm việc chung có phòng họp cho thuê, khu sự kiện trong nhà và trên sân thượng.',
'Coworking facility with meeting-room and private event hire.': 'Không gian làm việc chung, cho thuê phòng họp và tổ chức sự kiện riêng.',
'Villa coworking site with meeting rooms and poolside event hire.': 'Không gian làm việc chung dạng biệt thự, có phòng họp và khu sự kiện bên hồ bơi.',
'Managed workspace with reservable meeting facilities.': 'Không gian làm việc có quản lý, cho đặt phòng họp.',
'Hourly office and teaching-room rental provider.': 'Cho thuê văn phòng và phòng dạy học theo giờ.',
'Serviced office offering short-term meeting-room hire.': 'Văn phòng dịch vụ, cho thuê phòng họp ngắn hạn.',
'Coworking and café facility with meeting, event and filming/photography hire.': 'Không gian làm việc chung kết hợp cà phê, cho thuê để họp, tổ chức sự kiện, quay phim và chụp ảnh.',
'Serviced coworking location offering meeting and event rental.': 'Không gian làm việc chung có dịch vụ, cho thuê để họp và tổ chức sự kiện.',
'Design complex offering conferences and flexible event-area rental.': 'Tổ hợp thiết kế, cho thuê phòng hội nghị và khu sự kiện linh hoạt.',
'Serviced workspace with online hourly meeting-room booking.': 'Văn phòng dịch vụ, cho đặt phòng họp trực tuyến theo giờ.',
'Photography and video studio offering hourly rental with or without equipment.': 'Studio chụp ảnh và quay phim cho thuê theo giờ, có hoặc không kèm thiết bị.',
'Photography and video rental provider with plain-backdrop and concept studios.': 'Cho thuê studio và thiết bị chụp ảnh, quay phim, gồm studio phông trơn và studio concept.',
'Studio rental and creative-production business with online booking and soft-opening offerings.': 'Cho thuê studio và sản xuất nội dung, có đặt chỗ trực tuyến, đang trong giai đoạn khai trương thử.',
'Photography business with short-term studio rentals.': 'Đơn vị nhiếp ảnh có cho thuê studio ngắn hạn.',
'Hotel with separately configurable meeting and conference rooms.': 'Khách sạn có các phòng họp và hội nghị bố trí linh hoạt.',
'Hotel and Times Square event facilities offering conference rooms, boardrooms and ballrooms.': 'Khách sạn và khu sự kiện Times Square, có phòng hội nghị, phòng họp ban giám đốc và phòng khánh tiết.',
'Hotel with ballrooms and meeting/function rooms for corporate events.': 'Khách sạn có phòng khánh tiết và phòng họp cho sự kiện doanh nghiệp.',
'Third-floor event area for 30–40 seated or 50 standing guests.': 'Khu sự kiện ở tầng 3, chứa 30–40 khách ngồi hoặc 50 khách đứng.',
'Bookable meeting room with capacity as advertised.': 'Phòng họp cho đặt theo giờ, sức chứa theo thông tin địa điểm công bố.',
'Advertised rentable event area; occupancy not specified.': 'Khu sự kiện cho thuê. Địa điểm chưa công bố sức chứa.',
'Meeting room advertised with presentation and collaboration equipment.': 'Phòng họp có thiết bị trình chiếu và làm việc nhóm.',
'Indoor room hired for small meetings.': 'Phòng trong nhà cho các buổi họp nhỏ.',
'Boardroom configuration for 10–12 attendees.': 'Phòng họp bàn dài cho 10–12 người.',
'Small round-table meeting room.': 'Phòng họp nhỏ có bàn tròn.',
'Glass-walled meeting room for up to eight in boardroom setup.': 'Phòng họp vách kính, bàn dài cho tối đa tám người.',
'Flexible open event area with presentation display and lounge/catering counter.': 'Khu sự kiện mở, bố trí linh hoạt, có màn hình trình chiếu và quầy phục vụ đồ ăn.',
'Private eight-person boardroom.': 'Phòng họp riêng cho tám người.',
'Flexible meeting room with movable furniture and presentation display.': 'Phòng họp linh hoạt, bàn ghế di động, có màn hình trình chiếu.',
'Flexible area for classroom, theatre and workshop layouts; advertised for 40+ attendees.': 'Khu linh hoạt, xếp được kiểu lớp học, rạp hát hoặc workshop. Quảng bá cho hơn 40 người.',
'Modular room with presentation display and whiteboard.': 'Phòng bố trí linh hoạt, có màn hình trình chiếu và bảng trắng.',
'Small room with whiteboard and natural light.': 'Phòng nhỏ có bảng trắng và ánh sáng tự nhiên.',
'Private boardroom with screen and whiteboard.': 'Phòng họp riêng có màn hình và bảng trắng.',
'Flexible meeting space with display and whiteboard; sky deck access mentioned.': 'Phòng họp linh hoạt có màn hình và bảng trắng, có lối ra sân thượng theo thông tin công bố.',
'Event space with seated capacity up to 40 and sky-deck access.': 'Khu sự kiện chứa tối đa 40 khách ngồi, có lối ra sân thượng.',
'Separately listed hourly rental room; maximum is the upper advertised occupancy.': 'Phòng cho thuê theo giờ. Sức chứa lấy theo mức cao nhất địa điểm công bố.',
'Meeting room offered by the hour or in a four-hour block.': 'Phòng họp cho thuê theo giờ hoặc theo gói bốn giờ.',
'Named meeting room in online booking form; equipped for in-person and hybrid meetings.': 'Phòng họp trong mẫu đặt chỗ trực tuyến của địa điểm, có thiết bị cho họp trực tiếp và họp kết hợp trực tuyến.',
'Flexible event and training space for approximately 30–40 participants.': 'Không gian sự kiện và đào tạo linh hoạt cho khoảng 30–40 người.',
'Bookable event hall with advertised capacity up to 150.': 'Sảnh sự kiện cho thuê, sức chứa công bố tới 150 khách.',
'Advertised conference-room rental choices of 30, 50 and 100 seats.': 'Phòng hội nghị cho thuê với các lựa chọn 30, 50 và 100 chỗ.',
'Flexible areas marketed for events and creative gatherings.': 'Khu vực linh hoạt cho sự kiện và các buổi gặp gỡ sáng tạo.',
'Hourly meeting-room offering for two to twelve attendees.': 'Phòng họp cho thuê theo giờ, cho 2 đến 12 người.',
'Photography and production space with optional lighting and equipment rental.': 'Không gian chụp ảnh và sản xuất, có thể thuê thêm đèn và thiết bị.',
'Plain-backdrop studio of 50 m²; provider advertises approximately 30–40 people.': 'Studio phông trơn 50 m², địa điểm công bố chứa khoảng 30–40 người.',
'Concept-style set for photography and video.': 'Bối cảnh concept để chụp ảnh và quay phim.',
'Product photography area measuring 4.2 m by 6 m.': 'Khu chụp ảnh sản phẩm, kích thước 4,2 m x 6 m.',
'Cyclorama area measuring 6 m by 9 m for photo and video production.': 'Khu tường trắng vô cực 6 m x 9 m để chụp ảnh và quay phim.',
'Rental studio for photography and filming with basic lighting and backdrop equipment.': 'Studio cho thuê để chụp ảnh và quay phim, có đèn và phông cơ bản.',
'Hotel meeting room with published layout-specific capacities.': 'Phòng họp khách sạn, có công bố sức chứa theo từng cách xếp.',
'Hotel function room with published floor area and layout-specific capacities.': 'Phòng sự kiện khách sạn, có công bố diện tích và sức chứa theo từng cách xếp.',
'Dedicated private boardroom with windows, furnishings and audio-visual capability.': 'Phòng họp ban giám đốc riêng, có cửa sổ, nội thất và thiết bị nghe nhìn.',
'Large conference/event room.': 'Phòng hội nghị, sự kiện lớn.', 'Function room for meetings and events.': 'Phòng sự kiện cho họp và hội nghị.', 'Small meeting room.': 'Phòng họp nhỏ.', 'Meeting/function room.': 'Phòng họp, sự kiện.', 'VIP function room.': 'Phòng sự kiện VIP.',
'Weekdays': 'Ngày thường', 'Weekends': 'Cuối tuần', 'Weekdays; catering upon request': 'Ngày thường, đặt đồ ăn theo yêu cầu', 'Weekends; catering upon request': 'Cuối tuần, đặt đồ ăn theo yêu cầu',
'Member rate': 'Thành viên', 'Non-member rate': 'Không phải thành viên', 'Member starting rate; confirm for chosen time': 'Thành viên, giá khởi điểm', 'Non-member starting rate; confirm for chosen time': 'Không phải thành viên, giá khởi điểm', 'Member starting rate; confirm final quotation': 'Thành viên, giá khởi điểm', 'Non-member starting rate; confirm final quotation': 'Không phải thành viên, giá khởi điểm',
'Deskimo public platform rate for the specifically named 10C (listed for 10 guests); operator direct rate not published.': 'Giá trên nền tảng Deskimo cho 10 khách, không phải giá trực tiếp của địa điểm',
'Four-hour rental package.': 'Gói bốn giờ', 'Advertised starting rate; request final quote.': 'Giá khởi điểm, cần xin báo giá cuối', 'Starting advertised event rate; confirm current rate.': 'Giá khởi điểm cho sự kiện, cần xác nhận lại',
'District 3 location; online booking subject to availability.': 'Chi nhánh Quận 3, tùy lịch trống',
'Without equipment; hours 1–3': 'Không thiết bị, giờ 1–3', 'Without equipment; from hour 4': 'Không thiết bị, từ giờ thứ 4', 'With basic equipment; hours 1–2': 'Kèm thiết bị cơ bản, giờ 1–2', 'With basic equipment; from hour 3': 'Kèm thiết bị cơ bản, từ giờ thứ 3',
'Photography; first two hours': 'Chụp ảnh, hai giờ đầu', 'Photography; from fourth hour (third hour ambiguous)': 'Chụp ảnh, từ giờ thứ 4 (giờ thứ 3 chưa rõ)', 'Filming; first two hours': 'Quay phim, hai giờ đầu', 'Filming; from fourth hour (third hour ambiguous)': 'Quay phim, từ giờ thứ 4 (giờ thứ 3 chưa rõ)', 'Photography': 'Chụp ảnh', 'Filming, hours 1–3': 'Quay phim, giờ 1–3',
'Standard hourly rate': 'Giá theo giờ', 'Starting hourly rate for bookings longer than 3 hours; confirm final rate': 'Thuê trên 3 giờ, giá khởi điểm',
'Request a quotation from the venue; no public room-specific rate identified.': 'Địa điểm chưa công bố giá riêng cho phòng này.', 'Contact Dreamplex for availability and a rate; hourly booking advertised.': 'Cho thuê theo giờ. Địa điểm chưa công bố giá.', 'Soft-opening/demo rates are provisional; request confirmed quotation.': 'Giá khai trương thử chưa chính thức, cần xin báo giá.', 'No unambiguous room-specific rate; meeting-service marketing page gives different advertised rates.': 'Các trang của địa điểm ghi giá khác nhau, cần xin báo giá.',
'Wi-Fi, sound, microphone, projector, whiteboard': 'Wi-Fi, âm thanh, micro, máy chiếu, bảng trắng', 'Wi-Fi, whiteboard, coffee/tea': 'Wi-Fi, bảng trắng, cà phê hoặc trà', 'Coffee/tea; catering upon request': 'Cà phê hoặc trà. Đặt đồ ăn theo yêu cầu', 'Sound, microphone, projector, tables and chairs, support; teabreak available separately.': 'Âm thanh, micro, máy chiếu, bàn ghế, hỗ trợ. Tiệc trà tính riêng', 'Published rate includes equipment and services; no extra fees advertised.': 'Thiết bị và dịch vụ, theo thông tin công bố',
'Space, available props and basic stands (no lighting equipment package)': 'Không gian, đạo cụ có sẵn và chân đỡ cơ bản, không gồm bộ đèn', 'Basic equipment': 'Thiết bị cơ bản',
'VND 50,000/hour after 21:00; VND 50,000 per person above five.': '50.000 ₫/giờ sau 21:00, 50.000 ₫ mỗi người từ người thứ sáu', 'VND 50,000/hour after 21:00; VND 50,000/person above five.': '50.000 ₫/giờ sau 21:00, 50.000 ₫ mỗi người từ người thứ sáu',
'Refundable VND 2,000,000': 'Hoàn lại, 2.000.000 ₫'}
# ---------------------------------------------------------------------------
sid = lambda x: x.split('-')[-1]
def vi(x):
    if not x or x == 'Unknown': return None
    if x not in VI: missing.add(x)
    return VI.get(x, x)
def ward(w, addr):
    w = re.sub(r'(?i)former District (\d+)', r'Quận \1 cũ', w).replace('former Thủ Đức', 'Thủ Đức cũ').replace('Phú Nhuận / Cầu Kiệu area', 'khu vực Phú Nhuận, Cầu Kiệu')
    m = re.match(r'(.+?) \((.+)\)$', w)
    return m[2] if m and m[1] in addr else w
num = lambda x: float(x) if x not in (None, '', 'Unknown') and float(x) % 1 else int(float(x)) if x not in (None, '', 'Unknown') else None
evid = {}
for e in T['Data Sources & Verification']:
    if e['Space ID']: evid.setdefault(e['Space ID'], e)
venues, spaces, skipped = [], [], []
for s in T['Spaces']:
    k = sid(s['Space ID'])
    if s['Space Type'] not in TYPE: missing.add('type: ' + s['Space Type'])
    ty = TYPE.get(s['Space Type'])
    if not ty: skipped.append((k, s['Space Name'], s['Space Type'])); continue
    rates, quote = [], None
    for p in (p for p in T['Pricing'] if p['Space ID'] == s['Space ID']):
        c = p['Pricing Conditions'] or ''
        if num(p['Price Amount']) is None: quote = vi(c); continue
        u = UNIT[p['Pricing Unit']]
        rates.append({'amount': num(p['Price Amount']), 'unit': u, 'label': vi(c) or 'Giá công bố',
            # headline price = open to anyone, normal-length booking, published by the venue itself
            'headline': not re.search(r'^Member|from hour|from fourth|longer than|Deskimo', c),
            'days': 'weekday' if c.startswith('Weekdays') else 'weekend' if c.startswith('Weekends') else None, 'min_hours': num(p['Minimum Booking Duration (hours)']) if u == 'hour' else None, 'vat': {'No': False, 'Yes': True}.get(p['VAT Included']),
            'deposit': vi(p['Deposit Requirement']), 'includes': vi(p['Price Inclusions']), 'extra': vi(p['Additional Fees'])})
    e = evid[s['Space ID']]
    spaces.append({'space_id': k.lower(), 'venue_id': sid(s['Venue ID']).lower(), 'space_name': s['Space Name'], 'space_type': ty,
        'event_types': list(dict.fromkeys(EVENT[x] for x in s['Suitable Event Types'].split('; ') if x in EVENT)), 'max_capacity': num(s['Maximum Capacity']), 'capacity_note': CAPNOTE.get(k),
        'layouts': {v: num(s[c]) for c, v in LAY.items() if num(s[c])}, 'floor_area': num(s['Floor Area (m²)']), 'rates': rates, 'quote_note': quote,
        'amenities': [v for c, v in AMEN.items() if s[c] == 'Yes'], 'description': vi(s['Space Description']),
        'image': None, 'status': 'published' if num(s['Maximum Capacity']) else 'draft', 'featured': k in FEATURED, 'record_mode': 'real', 'verification': e['Verification Status'], 'verified_date': str(e['Date Accessed'])[:10], 'source_url': e['Source URL']})
for v in T['Venues']:
    k = sid(v['Venue ID'])
    if k not in AREA: missing.add('area: ' + k)
    venues.append({'venue_id': k.lower(), 'venue_name': v['Venue Name'], 'area': AREA.get(k), 'address': v['Address'].replace('floors', 'tầng').replace('1st floor', 'Tầng 1').replace('2nd floor', 'Tầng 2').replace('8th floor', 'Tầng 8').replace('Floors', 'Tầng'), 'ward': ward(v['Ward / Area'], v['Address']), 'about': vi(v['Venue Description']), 'website': v['Official Website'], 'parking': v['Parking Availability'] == 'Yes', 'lat': num(v['Latitude']) or GEO.get(k, (None, None))[0], 'lng': num(v['Longitude']) or GEO.get(k, (None, None))[1], 'geo_status': 'confirmed' if num(v['Latitude']) else 'approx' if k in GEO else None, 'record_mode': 'real'})
# Fictional listings, always labelled demo. Only these can be "accepted" in the pilot.
for vid, name, area, about in [('d01', 'Nhà Mây Trắng', 'q1', 'Địa điểm hư cấu dùng để chạy thử.'), ('d02', 'Xưởng Gạch Non', 'pn', 'Địa điểm hư cấu dùng để chạy thử.')]:
    venues.append({'venue_id': vid, 'venue_name': name, 'area': area, 'address': 'Địa chỉ mẫu', 'ward': '', 'about': about, 'website': None, 'parking': True, 'lat': None, 'lng': None, 'geo_status': None, 'record_mode': 'demo'})
def demo(sid_, vid, name, ty, ev, cap, price, am, desc, img):
    spaces.append({'space_id': sid_, 'venue_id': vid, 'space_name': name, 'space_type': ty, 'event_types': ev, 'max_capacity': cap, 'capacity_note': None, 'layouts': {}, 'floor_area': None,
        'rates': [{'amount': price, 'unit': 'hour', 'label': 'Giá mẫu', 'headline': True, 'min_hours': None, 'vat': None, 'deposit': None, 'includes': None, 'extra': None}], 'quote_note': None, 'amenities': am, 'description': desc,
        'image': img, 'status': 'published', 'featured': False, 'record_mode': 'demo', 'verification': None, 'verified_date': None, 'source_url': None})
demo('demo1', 'd01', 'Phòng Sáng', 'meeting_room', ['meeting', 'training'], 12, 350000, ['wifi', 'ac', 'screen', 'whiteboard'], 'Phòng họp một bàn dài cho nhóm nhỏ.', 'placeholder:meeting/sage')
demo('demo2', 'd02', 'Xưởng Bàn Dài', 'workshop_space', ['workshop', 'training'], 24, 480000, ['wifi', 'ac', 'tables_chairs', 'natural_light'], 'Hai dãy bàn gỗ lớn cho lớp thủ công.', 'placeholder:workshop/clay')
demo('demo3', 'd02', 'Studio Tường Trắng', 'studio', ['photo_shoot', 'filming'], 15, 650000, ['wifi', 'ac', 'natural_light'], 'Phông cong trắng và một mặt cửa sổ.', 'placeholder:studio/stone')

# 01 is never edited, so the wider list of event types is set here, before any listing uses it.
EVENTS_SQL = f"alter table public.spaces drop constraint if exists spaces_event_types_check, add constraint spaces_event_types_check check (event_types <@ array{list(dict.fromkeys(EVENT.values()))});\n\n"

rows = lambda a: '[\n' + ',\n'.join('  ' + json.dumps(x, ensure_ascii=False) for x in a) + '\n]'
def upsert(t, key, a, keep):
    cols = list(a[0]); assert '$json$' not in json.dumps(a)
    return f"insert into public.{t} ({', '.join(cols)})\nselect {', '.join(cols)} from jsonb_populate_recordset(null::public.{t}, $json${rows(a)}$json$)\non conflict ({key}) do update set " + ', '.join(f'{c} = excluded.{c}' for c in cols if c not in (key, 'status')) + f'\nwhere {keep};\n'
free = 'not exists (select 1 from public.venues v where v.venue_id = {}.venue_id and v.owner_id is not null)'
sql = upsert('venues', 'venue_id', venues, "venues.owner_id is null and venues.geo_status is distinct from 'confirmed'") + '\n' + upsert('spaces', 'space_id', spaces, free.format('spaces'))
open('supabase/04_listings.sql', 'w').write('-- Generated by build_data.py. Run after 03. Safe to run again: venues with an owner, confirmed pins and publish/hide choices are left alone.\n' + EVENTS_SQL + sql)
print(len(spaces), 'spaces,', len({s['venue_id'] for s in spaces}), 'venues; left out:', skipped)
print('priced', sum(any(r['headline'] for r in s['rates']) for s in spaces), '| no capacity', [s['space_id'] for s in spaces if not s['max_capacity']])
print('max above every published layout:', [(s['space_id'], s['space_name'], s['max_capacity'], s['layouts']) for s in spaces if s['layouts'] and s['max_capacity'] and max(s['layouts'].values()) < s['max_capacity']])
print('UNTRANSLATED:', missing or 'none')
