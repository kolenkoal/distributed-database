# Distributed Shop DB (CENTER ↔ PVZ) — No‑UI Demo

This project implements a distributed PostgreSQL database for an online shop split into two nodes:
- CENTER (master): owns catalog and orders up to pickup; processes PVZ events and finalizes orders.
- PVZ (pickup point): receives catalog and only its own orders; emits pickup events (handed out / cancelled).

It contains the full SQL schema, seeds, triggers, logical replication setup (via script), and an end‑to‑end demo script with strict editing rules by lifecycle stage.

## Highlights
- Data model with `pickup_address_id` linking orders/order_lines to an address identifying the pickup point.
- Logical replication (PostgreSQL 16):
  - CENTER → PVZ: catalog + orders with row‑filter by `pickup_address_id`, and shared refs (`users`, `addresses`, etc.).
  - PVZ → CENTER: `pickup_events` back to Center.
- Strict lifecycle guards (triggers):
  - CENTER can edit before READY_FOR_PICKUP; PVZ controls via events; HANDED_OUT is immutable; returned to CENTER can be edited only at CENTER.
- One‑click demo via `scripts/run_demo.sh`.

## Roles
- Center operator: drafts, pays, hands over to pickup, runs event processing, views reports.
- PVZ staff: sees only READY_FOR_PICKUP orders; writes pickup events (handed out / cancelled by customer).
- DBA: runs containers, initializes schema/seeds/migrations, sets publications/subscriptions, runs diagnostics.

## Data Model (overview)
- Catalog: `product_categories` (hierarchy), `products`, `product_items`, `variations`, `variation_options`, `product_configurations`.
- Orders: `orders`, `order_lines`, `order_statuses`, `shipping_methods`, `payment_types`, `payment_methods`.
- Addresses: `addresses`, `address_types`, `liquidation_reasons`.
- Pickup: `pickup_address_id` in `orders` and `order_lines`; events: `pickup_events(pickup_address_id, order_id, event_type, payload, processed, processed_at)`.
- Logs: `orders_log`, `audit_log`, `orders_cleanup_log`.
- Views: `v_pickup_inbox` — orders awaiting pickup.

## Triggers & Procedure (essentials)
- `order_lines` inherit `pickup_address_id` from parent order.
- Orders update guard: blocks edits in READY_FOR_PICKUP (unless via event processor), forbids in HANDED_OUT, enforces CENTER‑only edits in early/returned statuses. Uses `app.node_id` / `application_name` and GUC `app.allow_pickup_event`.
- Order lines guard: forbids edits in READY_FOR_PICKUP/HANDED_OUT; enforces CENTER‑only edits otherwise.
- `process_pickup_events(limit)`: applies `pickup_events` (HANDED_OUT → HANDED_OUT; CANCELLED_BY_CUSTOMER → RETURNED_TO_WAREHOUSE), marks processed.

## Repository Layout
- `distributed/sql/base/`
  - `extensions.sql` — extensions (pgcrypto, postgres_fdw)
  - `schema.sql` — core schema (incl. pickup)
  - `seed_full.sql`, `seed_bulk.sql` — reference + demo data
  - `triggers.sql` — lifecycle guards, logs, event processor
- `distributed/sql/`
  - `init_schema.sql` — includes base extensions/schema/triggers
  - `seed_data.sql` — includes seed_full/seed_bulk
  - `migrate_to_pickup_flow.sql` — pickup‑flow migration helpers
  - `views.sql` — report views (incl. `v_pickup_inbox`)
  - `demo/cart_to_paid.sql` — create a cart (DRAFT) with items and mark PAID
- `scripts/run_demo.sh` — full scenario automation
- `docs/PROJECT_REPORT.txt` — detailed report (requirements, design, tests)

## Quick Start (auto‑demo)
Requirements: Docker + Docker Compose; free ports 5432 (CENTER), 5433 (PVZ1).

- Run: `bash scripts/run_demo.sh`
- The script will:
  1) Reset and start containers (CENTER + PVZ)
  2) Initialize schema/seeds/migrations on CENTER & PVZ
  3) Configure publications/subscriptions with row‑filter by `pickup_address_id`
  4) Create a PAID order from a cart (on CENTER), set READY_FOR_PICKUP
  5) Verify CENTER cannot edit after handover
  6) Insert PVZ cancellation event and apply it at CENTER
  7) Verify final status is `RETURNED_TO_WAREHOUSE` and PVZ cannot edit after return
- Expected end: `SUCCESS: Scenario completed.`

Notes:
- The script waits for PVZ shared refs (addresses/users) to catch up, and for orders to appear on PVZ.
- For repeated runs, you can modify the script to skip full reset to speed up.

## Manual Flow (psql)
1) `docker compose up -d`
2) CENTER: `init_schema.sql`, `seed_data.sql`, `migrate_to_pickup_flow.sql`, `views.sql`
3) PVZ: `init_schema.sql`, `migrate_to_pickup_flow.sql`
4) Publications/subscriptions (mirror `run_demo.sh` DO blocks):
   - `pub_catalog`, `pub_orders_pvz1` with row‑filter on `pickup_address_id`
   - `pub_shared_refs` for shared ref tables
   - `pub_pvz_events` on PVZ; CENTER subscribes to it
5) Create a PAID order: `distributed/sql/demo/cart_to_paid.sql`
6) CENTER: `UPDATE orders SET order_status_id=… READY_FOR_PICKUP` → negative edit (blocked)
7) PVZ: `INSERT INTO pickup_events … CANCELLED_BY_CUSTOMER`
8) CENTER: `SELECT process_pickup_events();` → check status is `RETURNED_TO_WAREHOUSE`
9) PVZ: negative edit (blocked)

## Troubleshooting
- Subscriptions not catching up: check `pg_stat_subscription` on PVZ, and wait for `received_lsn == latest_end_lsn`.
- FK errors on PVZ events: ensure `addresses` are replicated (shared refs publication) and PVZ subscription is caught up.
- Edit blocked unexpectedly: verify session GUCs `app.node_id`/`application_name`; event processor sets `app.allow_pickup_event` internally.

## License / Notes
This repo is a teaching/demo setup. No UI/app layer included; interaction is via SQL and the demo script.

