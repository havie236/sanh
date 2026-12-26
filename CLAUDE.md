# spot. working notes for Claude

Brand: **spot.** with the tagline "Find your perfect spot." in English and "Tìm địa điểm tổ chức sự kiện" in Vietnamese. Inside a sentence write `NAME` (spot, no full stop). Colours are the tokens at the top of `index.html`: primary #28645A, secondary #DCEBE5, background #FAF9F6, border #E7E5DF, text #24312E. The Vercel project is named `spot`. The repository, the old live address sanh-five.vercel.app and the `sanh-*` browser keys keep the old name.

Request-to-book pilot for meeting rooms, workshop spaces and studios in Ho Chi Minh City. Vietnamese UI by default with an English switch, VND, Asia/Ho_Chi_Minh.
Specs 01-10 still apply, except **PD04 is replaced: Supabase (Postgres) is the database; the research workbook is only an import source.** This removes the single-writer queue, mutation log and always-running server from docs 05 and 08.

The owner also asked for a partner portal, quotes and messages on 26 Dec 2026, so **PD06 (no host portal) is replaced**. See DATAFLOW.md for how everything connects and BACKLOG.md for what is next.

## Map
- `public/index.html` styles and tokens. `ui.js` shared components and maps. `store.js` vocabulary and every Supabase call. `customer.js` customer portal and the shared booking page. `work.js` partner and admin portals. `pages.js` sign-in, account, partner welcome, help and terms. `app.js` routes, header, footer and session. `photos/` cover and stock photos, listed in `photos/SOURCES.md`. `i18n.js` language switch, `en.js` English text. No build step.
- `supabase/01`-`07` run in order, once each. Only 04 is safe to repeat; do not rerun 02 after 03, it would overwrite partner edits. `build_data.py` writes 04 from the research workbook.

## Rules
1. Permissions and booking rules live in the database. The browser never sets owner, state, price or role.
2. Only a venue with its own partner account can reach `confirmed`, and only by the customer accepting a quote. Requests to venues that have not joined go to the spot. team (admins), who answer by message; they end as `reviewed_test`, never as a booking, and the customer is told so. Demo listings are hidden from visitors.
3. Unknown stays null and is shown as N/A. No invented prices, capacities, photos, ratings or partners.
4. Publishing a space needs a capacity, a supported event type and, for real listings, a source.
   A venue may be shown before its rooms are known: `venues.listed` plus one space `o<venue_id>` with status `open`. It takes requests like any other. Search only matches it on what is known, so guests, event, price and layout filters leave it out.
   The owner wants a polished site without trial, demo or "unverified" labels (26 Dec 2026). Never go further and state that a venue is a partner, or that it received a request, when it has not joined. Terms and Help say who receives requests.
   Map pins always equal the list. `evidence = 'unchecked'` stays hidden until an admin confirms it is open.
   Photos: only from the venue itself, or openly licensed with author and licence in `venues.photo`. Never copied from Google or another site. A stock photo standing in for a venue keeps its small "Ảnh minh họa" label. A price box appears on a photo only when a public price exists.
5. Only the publishable key may appear in this repository.
6. Change only what was asked. Test the customer path and the admin path after each change.

7. No phone, Zalo or other outside contact is asked for when booking. Customers and venues talk inside the request (owner, 27 Dec 2026).

## Two languages
- Write new text in Vietnamese inside `tr('...')` or tr`...`, and add its English to `en.js` in the same change. The key must match exactly.
- Listing text is stored in Vietnamese and translated on display when `en.js` has an entry. Text a partner types is shown as typed. Edit forms always show the stored original.

## Shared pieces, use these instead of making new ones
`Act` (button that shows it is working), `DatePick` and `Month` (dates), `Picks` (many yes/no choices), `Empty`, `Back`, `Crumbs`, `Faq`, `Confirm` through `app.ask` (`hard: true` for red), `app.say(text, true)` for an error. Errors go next to the field, not only in a message at the bottom.
`CONFIG.google = true` shows the Google sign-in button; turn it on only after Google is set up in Supabase.

## Ways of working
- Work on a branch, open a pull request, and leave merging to the owner. `main` is the live site.
- The database is shared by the live site and every preview: only add to it, and keep functions the live site calls.
