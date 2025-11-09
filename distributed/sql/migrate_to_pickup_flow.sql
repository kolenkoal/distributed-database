-- Миграция к сценарию «ПВЗ управляет после доставки»

-- Базовые таблицы/расширения/триггеры
\i /sql/base/extensions.sql
\i /sql/base/schema.sql
\i /sql/base/triggers.sql

-- Удаляем зависимые представления, расширяем тип статуса до VARCHAR(40), затем пересоздадим VIEW
DROP VIEW IF EXISTS v_pickup_inbox;
DROP VIEW IF EXISTS v_distributed_stock;
DROP VIEW IF EXISTS v_drafts_over_30d;
DROP VIEW IF EXISTS v_payment_usage;
DROP VIEW IF EXISTS v_avg_check_by_shipping;
DROP VIEW IF EXISTS v_top_products_30d;
DROP VIEW IF EXISTS v_user_order_history;
DROP VIEW IF EXISTS v_orders_by_status_30d;
ALTER TABLE IF EXISTS order_statuses ALTER COLUMN status TYPE VARCHAR(40);

-- Гарантируем наличие справочников и статусов
\i /sql/base/seed_full.sql

-- Настройки реплики (row filter требует replica identity) — делаем до обновлений
ALTER TABLE orders REPLICA IDENTITY FULL;
ALTER TABLE order_lines REPLICA IDENTITY FULL;

-- Обновляем существующие строки заказов и строк заказов с pickup_address_id
ALTER TABLE IF EXISTS orders ADD COLUMN IF NOT EXISTS pickup_address_id UUID;
-- Привязываем заказы к адресу пункта выдачи (см. сид в 03_seed_bulk.sql)
UPDATE orders SET pickup_address_id = '30000000-0000-0000-0000-000000000001' WHERE pickup_address_id IS NULL;

ALTER TABLE IF EXISTS order_lines ADD COLUMN IF NOT EXISTS pickup_address_id UUID;
UPDATE order_lines ol SET pickup_address_id = o.pickup_address_id FROM orders o WHERE ol.order_id = o.id AND ol.pickup_address_id IS NULL;

-- События пункта выдачи
CREATE TABLE IF NOT EXISTS pickup_events (
  id UUID PRIMARY KEY,
  pickup_address_id UUID NOT NULL,
  order_id UUID NOT NULL,
  order_line_id UUID,
  event_type VARCHAR(50) NOT NULL,
  payload JSONB,
  ts TIMESTAMP NOT NULL DEFAULT now()
);

-- Пересоздаём представления
\i /sql/views.sql
