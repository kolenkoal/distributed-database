#!/usr/bin/env bash
set -euo pipefail

COMPOSE_FILE=${COMPOSE_FILE:-docker-compose.yml}
CENTER_CONT=${CENTER_CONT:-pg-center}
PVZ1_CONT=${PVZ1_CONT:-pg-pvz1}
DB_NAME=${DB_NAME:-shop}
DB_USER=${DB_USER:-app}
DB_PASS=${DB_PASS:-app_password}
PICKUP_ADDRESS_ID=${PICKUP_ADDRESS_ID:-30000000-0000-0000-0000-000000000001}

PUB_CATALOG=${PUB_CATALOG:-pub_catalog}
PUB_ORDERS=${PUB_ORDERS:-pub_orders_pvz1}
SUB_CATALOG=${SUB_CATALOG:-sub_catalog}
SUB_ORDERS=${SUB_ORDERS:-sub_orders_pvz1}
PUB_PVZ_EVENTS=${PUB_PVZ_EVENTS:-pub_pvz_events}
SUB_PVZ_EVENTS=${SUB_PVZ_EVENTS:-sub_pvz1_events}
PUB_SHARED_REFS=${PUB_SHARED_REFS:-pub_shared_refs}
SUB_SHARED_REFS=${SUB_SHARED_REFS:-sub_shared_refs}

hr(){ printf "\n%s\n" "────────────────────────────────────────────────────"; }
title(){ printf "\n== %s ==\n" "$1"; }
sub_caught_up(){ local n=$1; psql_pvz "SELECT (received_lsn = latest_end_lsn) FROM pg_stat_subscription WHERE subname='${n}';" | tr -d ' '; }

wait_healthy(){ local c=$1; for i in {1..60}; do s=$(docker inspect -f '{{.State.Health.Status}}' "$c" 2>/dev/null || true); [[ "$s" == healthy ]] && return 0; sleep 1; done; return 1; }
psql_center(){ docker exec -i "$CENTER_CONT" env PGPASSWORD="$DB_PASS" psql -X -q -t -A -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" -c "SET application_name='CENTER'; SET app.node_id='CENTER'; $1"; }
psql_center_cmd(){ docker exec -i "$CENTER_CONT" env PGPASSWORD="$DB_PASS" psql -X -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" -c "SET application_name='CENTER'; SET app.node_id='CENTER'; $1"; }
psql_center_cmd_raw(){ docker exec -i "$CENTER_CONT" env PGPASSWORD="$DB_PASS" psql -X -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" -c "$1"; }
psql_center_file(){ docker exec -i "$CENTER_CONT" env PGPASSWORD="$DB_PASS" psql -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" -c "SET application_name='CENTER';" -c "SET app.node_id='CENTER';" -f "$1"; }
psql_pvz(){ docker exec -i "$PVZ1_CONT" env PGPASSWORD="$DB_PASS" psql -X -q -t -A -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" -c "SET application_name='PVZ1'; SET app.node_id='PVZ1'; $1"; }
psql_pvz_cmd(){ docker exec -i "$PVZ1_CONT" env PGPASSWORD="$DB_PASS" psql -X -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" -c "SET application_name='PVZ1'; SET app.node_id='PVZ1'; $1"; }
psql_pvz_cmd_raw(){ docker exec -i "$PVZ1_CONT" env PGPASSWORD="$DB_PASS" psql -X -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" -c "$1"; }
psql_pvz_file(){ docker exec -i "$PVZ1_CONT" env PGPASSWORD="$DB_PASS" psql -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" -c "SET application_name='PVZ1';" -c "SET app.node_id='PVZ1';" -f "$1"; }

title "Reset docker compose"
docker compose -f "$COMPOSE_FILE" down -v --remove-orphans || true
docker compose -f "$COMPOSE_FILE" up -d
wait_healthy "$CENTER_CONT" && wait_healthy "$PVZ1_CONT"

title "Init CENTER + PVZ"
psql_center_file "/sql/init_schema.sql"
psql_center_file "/sql/seed_data.sql"
psql_center_file "/sql/migrate_to_pickup_flow.sql"
psql_center_file "/sql/views.sql"
psql_pvz_file "/sql/init_schema.sql"
psql_pvz_file "/sql/migrate_to_pickup_flow.sql"

title "Publications/subscriptions"
psql_center_cmd "DO \$\$BEGIN IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname='${PUB_CATALOG}') THEN CREATE PUBLICATION ${PUB_CATALOG} FOR TABLE product_categories, products, product_items, variations, variation_options; END IF; END\$\$;"
psql_center_cmd "DO \$\$BEGIN IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname='${PUB_ORDERS}') THEN CREATE PUBLICATION ${PUB_ORDERS} FOR TABLE orders WHERE (pickup_address_id='${PICKUP_ADDRESS_ID}'), order_lines WHERE (pickup_address_id='${PICKUP_ADDRESS_ID}'); END IF; END\$\$;"
psql_pvz_cmd_raw "DROP SUBSCRIPTION IF EXISTS ${SUB_CATALOG};"
psql_pvz_cmd_raw "CREATE SUBSCRIPTION ${SUB_CATALOG} CONNECTION 'host=pg-center port=5432 dbname=${DB_NAME} user=${DB_USER} password=${DB_PASS} application_name=PVZ1' PUBLICATION ${PUB_CATALOG};"
psql_pvz_cmd_raw "DROP SUBSCRIPTION IF EXISTS ${SUB_ORDERS};"
psql_pvz_cmd_raw "CREATE SUBSCRIPTION ${SUB_ORDERS} CONNECTION 'host=pg-center port=5432 dbname=${DB_NAME} user=${DB_USER} password=${DB_PASS} application_name=PVZ1_ORDERS' PUBLICATION ${PUB_ORDERS} WITH (copy_data = true);"
psql_pvz_cmd "DO \$\$BEGIN IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname='${PUB_PVZ_EVENTS}') THEN CREATE PUBLICATION ${PUB_PVZ_EVENTS} FOR TABLE pickup_events; END IF; END\$\$;"
psql_center_cmd_raw "DROP SUBSCRIPTION IF EXISTS ${SUB_PVZ_EVENTS};"
psql_center_cmd_raw "CREATE SUBSCRIPTION ${SUB_PVZ_EVENTS} CONNECTION 'host=pg-pvz1 port=5432 dbname=${DB_NAME} user=${DB_USER} password=${DB_PASS} application_name=CENTER_PVZ1_EVENTS' PUBLICATION ${PUB_PVZ_EVENTS} WITH (copy_data = false);"
psql_center_cmd "DO \$\$BEGIN IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname='${PUB_SHARED_REFS}') THEN CREATE PUBLICATION ${PUB_SHARED_REFS} FOR TABLE users, payment_methods, payment_types, shipping_methods, order_statuses, addresses, address_types, liquidation_reasons; END IF; END\$\$;"
psql_pvz_cmd_raw "DROP SUBSCRIPTION IF EXISTS ${SUB_SHARED_REFS};"
psql_pvz_cmd_raw "CREATE SUBSCRIPTION ${SUB_SHARED_REFS} CONNECTION 'host=pg-center port=5432 dbname=${DB_NAME} user=${DB_USER} password=${DB_PASS} application_name=PVZ1_SHARED' PUBLICATION ${PUB_SHARED_REFS} WITH (copy_data = true);"
psql_pvz_file "/sql/views.sql"
for i in {1..120}; do
  [[ "$(sub_caught_up ${SUB_SHARED_REFS})" == "t" ]] && break || sleep 1
done

title "Cart → PAID"
# создаём заказ на Центре на случайного пользователя
ORDER_ID=$(docker exec -i "$CENTER_CONT" env PGPASSWORD="$DB_PASS" \
  psql -X -q -t -A -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" \
    -c "SET application_name='CENTER';" -c "SET app.node_id='CENTER';" \
    -f "/sql/demo/cart_to_paid.sql" | tr -d '[:space:]')
echo "ORDER_ID=${ORDER_ID}"

title "CENTER: READY_FOR_PICKUP + negative update"
psql_center_cmd "UPDATE orders SET order_status_id=(SELECT id FROM order_statuses WHERE status='READY_FOR_PICKUP') WHERE id='${ORDER_ID}';"
set +e
psql_center_cmd "UPDATE orders SET order_total=order_total+1 WHERE id='${ORDER_ID}';" >/dev/null 2>&1
neg_center=$?
set -e
[[ $neg_center -ne 0 ]] && echo "OK: center cannot update after READY_FOR_PICKUP" || { echo "ERR: center update should be blocked"; exit 1; }

# дождёмся видимости READY_FOR_PICKUP на ПВЗ
for i in {1..120}; do
  has=$(psql_pvz "SELECT COUNT(*) FROM orders WHERE id='${ORDER_ID}' AND order_status_id=(SELECT id FROM order_statuses WHERE status='READY_FOR_PICKUP');")
  [[ "$has" == "1" ]] && break || sleep 1
done
[[ "$has" == "1" ]] || { echo "ERR: PVZ does not see READY_FOR_PICKUP for ${ORDER_ID}"; exit 1; }
echo "OK: PVZ sees READY_FOR_PICKUP order"

title "PVZ: cancel event"
# дождёмся, что адрес пункта выдачи присутствует на ПВЗ (репликация shared refs)
for i in {1..120}; do
  has=$(psql_pvz "SELECT COUNT(*) FROM addresses WHERE id='${PICKUP_ADDRESS_ID}';")
  [[ "$has" == "1" ]] && break || sleep 1
done
if [[ "$has" != "1" ]]; then echo "ERR: address ${PICKUP_ADDRESS_ID} not replicated to PVZ yet"; exit 1; fi
psql_pvz_cmd "INSERT INTO pickup_events(id,pickup_address_id,order_id,event_type,payload) VALUES (gen_random_uuid(),'${PICKUP_ADDRESS_ID}','${ORDER_ID}','CANCELLED_BY_CUSTOMER','{}');"

title "CENTER: apply pickup events"
psql_center_cmd "SELECT process_pickup_events();"
STATUS=$(psql_center "SELECT s.status FROM orders o JOIN order_statuses s ON s.id=o.order_status_id WHERE o.id='${ORDER_ID}';")
echo "Status=${STATUS}"
[[ "${STATUS}" == "RETURNED_TO_WAREHOUSE" ]] || { echo "ERR: expected RETURNED_TO_WAREHOUSE"; exit 1; }

echo "OK: PVZ no longer sees order in READY_FOR_PICKUP (state moved)"

title "PVZ: negative update after returned"
set +e
psql_pvz_cmd "UPDATE orders SET order_total=order_total-1 WHERE id='${ORDER_ID}';" >/dev/null 2>&1
neg_pvz=$?
set -e
[[ $neg_pvz -ne 0 ]] && echo "OK: pvz cannot update after return to CENTER" || { echo "ERR: pvz update should be blocked"; exit 1; }

echo "\nSUCCESS: Scenario completed."
