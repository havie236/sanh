# spot. dataflow

Three portals, one backend. The browser never writes a table directly (except favourites and blocked days, which are limited to the person's own rows). Everything else goes through database functions that check who is asking.

```mermaid
flowchart TB
  C[Customer portal<br/>search, compare, request, accept quote] --> API
  P[Partner portal<br/>venues, prices, photos, calendar, quotes] --> API
  A[Admin portal<br/>approve claims and listings, pilot requests] --> API
  subgraph API[Shared backend: Supabase]
    AU[Auth: email link or code] --> PR[(profiles)]
    CAT[(venues, spaces, blocked_dates)]
    BK[(bookings, booking_events)]
    MS[(messages)]
    NT[(notifications)]
    ST[(storage: space-photos)]
  end
  R[Research workbook] -->|build_data.py| CAT
  NT -.->|next: email worker| M[Customer and partner inbox]
  BK -.->|later: payment provider| PAY[Payments]
```

## A booking

```mermaid
stateDiagram-v2
  [*] --> pending: customer sends request
  pending --> quoted: partner sends quote
  quoted --> quoted: partner changes quote
  quoted --> confirmed: customer accepts in time and the slot is free
  quoted --> declined: customer refuses, or partner declines
  pending --> declined: partner or admin declines
  pending --> reviewed_test: admin, venue has not joined
  pending --> confirmed_demo: admin, demo venue
  pending --> withdrawn: customer
  quoted --> withdrawn: customer
```

| Venue is | `request_mode` | Who receives the request | Can end as |
|---|---|---|---|
| Managed by a partner | `partner` | The partner | confirmed, declined, withdrawn |
| Real, not joined | `real` | Admin only. The venue is never contacted | reviewed_test, declined, withdrawn |
| Fictional | `demo` | Its partner if it has one, otherwise admin | confirmed_demo, declined, withdrawn |

`request_mode` is fixed when the request is sent. If a venue joins later, its partner does not see older requests, because those customers were told the venue would not be contacted.

## A venue and its spaces

1. **Claim:** someone asks for an existing venue → admin verifies → `venues.owner_id` is set.
2. **New venue:** partner adds it and becomes the owner. Nothing is public until a space is approved.
3. **Space:** draft → submitted → admin publishes → published. The partner can hide it; showing it again needs approval. Edits to a published space are live at once.
4. **Publishing needs** a capacity, an event type, and either a public source or a partner's confirmation.

## Every action

| Action | Function | Allowed for | Also does |
|---|---|---|---|
| Send request | `request_booking` | signed-in customer | history, tells partner or admins |
| Quote | `send_quote` | the venue's partner | history, tells customer |
| Accept or refuse | `answer_quote` | that customer | locks the space, checks the slot, tells partner |
| Decline or process | `decide_booking` | partner (decline), admin | history, tells customer |
| Withdraw | `withdraw_booking` | that customer | history, tells partner |
| Message | `send_message` | customer, partner, admin of that booking | tells the other side |
| Claim venue / decide | `claim_venue`, `decide_claim` | anyone signed in / admin | tells admins / claimant |
| Edit venue, space | `save_venue`, `save_space` | its partner, admin | |
| Submit, publish, hide | `set_space_status` | partner (submit, hide), admin | tells admins or partner |

## Privacy

- The partner gets requests through `partner_inbox`, which leaves out the customer's email and phone until the booking is confirmed.
- Admins can read requests and messages to give support.
- Photos are public. Partners confirm they have the right to use them.

## Payment

Not connected. A quote can state a deposit, which the customer pays to the venue directly. Before adding a payment provider: choose one, settle who holds the money, and get legal advice.
