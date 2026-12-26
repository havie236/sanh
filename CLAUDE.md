# spot. working notes for Claude

Brand: **spot.** with the tagline "Find your perfect spot." (always English). Inside a sentence write `NAME` (spot, no full stop). Colours are the tokens at the top of `index.html`: primary #28645A, secondary #DCEBE5, background #FAF9F6, border #E7E5DF, text #24312E. The repository, web address and `sanh-*` browser keys keep the old name.

Request-to-book pilot for meeting rooms, workshop spaces and studios in Ho Chi Minh City. Vietnamese UI by default with an English switch, VND, Asia/Ho_Chi_Minh.
Specs 01-10 still apply, except **PD04 is replaced: Supabase (Postgres) is the database; the research workbook is only an import source.** This removes the single-writer queue, mutation log and always-running server from docs 05 and 08.

The owner also asked for a partner portal, quotes and messages on 26 Dec 2026, so **PD06 (no host portal) is replaced**. See DATAFLOW.md for how everything connects and BACKLOG.md for what is next.

## Map
- `public/index.html` styles and tokens. `ui.js` shared components and maps. `store.js` vocabulary and every Supabase call. `customer.js` customer portal and the shared booking page. `work.js` partner and admin portals. `app.js` routes and session. `images.js` placeholder art. `i18n.js` language switch, `en.js` English text. No build step.
- `supabase/01`-`06` run in order, once each. Only 04 is safe to repeat; do not rerun 02 after 03, it would overwrite partner edits. `build_data.py` writes 04 from the research workbook.

## Rules
1. Permissions and booking rules live in the database. The browser never sets owner, state, price or role.
2. Only a venue with its own partner account can reach `confirmed`, and only by the customer accepting a quote. Demo ends as `confirmed_demo`; real venues that have not joined end as `reviewed_test` and are never contacted.
3. Unknown stays null and is shown as unknown. No invented prices, capacities, photos, ratings or partners.
4. Publishing a space needs a capacity, a supported event type and, for real listings, a source.
   A venue may be shown before its rooms are known (`venues.listed`, page `#venue-<id>`). It takes no requests. `evidence = 'unchecked'` stays hidden until an admin confirms it is open.
   Photos: only from the venue itself, or openly licensed with author and licence in `venues.photo`. Never copied from Google or another site. A price box appears on a photo only when a public price exists.
5. Only the publishable key may appear in this repository.
6. Change only what was asked. Test the customer path and the admin path after each change.

## Two languages
- Write new text in Vietnamese inside `tr('...')` or tr`...`, and add its English to `en.js` in the same change. The key must match exactly.
- Listing text is stored in Vietnamese and translated on display when `en.js` has an entry. Text a partner types is shown as typed. Edit forms always show the stored original.

## Ways of working
- Work on a branch, open a pull request, and leave merging to the owner. `main` is the live site.
- The database is shared by the live site and every preview: only add to it, and keep functions the live site calls.
