-- Логи
CREATE TABLE IF NOT EXISTS orders_log (
  id UUID PRIMARY KEY,
  order_id UUID NOT NULL REFERENCES orders(id),
  node_id TEXT NOT NULL,
  old_status TEXT,
  new_status TEXT,
  changed_at TIMESTAMP NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS audit_log (
  id UUID PRIMARY KEY,
  user_id UUID,
  entity TEXT NOT NULL,
  entity_id UUID,
  action TEXT NOT NULL,
  node_id TEXT NOT NULL,
  ts TIMESTAMP NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS orders_cleanup_log (
  id BIGSERIAL PRIMARY KEY,
  order_id UUID NOT NULL,
  deleted_at TIMESTAMP NOT NULL DEFAULT now()
);

-- AFTER UPDATE ON orders → логирование смены статуса
CREATE OR REPLACE FUNCTION trg_orders_after_update_fn()
RETURNS trigger AS $$
DECLARE
  v_old TEXT;
  v_new TEXT;
  v_node TEXT;
BEGIN
  IF TG_OP = 'UPDATE' AND NEW.order_status_id IS DISTINCT FROM OLD.order_status_id THEN
    SELECT status INTO v_old FROM order_statuses WHERE id = OLD.order_status_id;
    SELECT status INTO v_new FROM order_statuses WHERE id = NEW.order_status_id;
    v_node := COALESCE(current_setting('app.node_id', true), current_setting('application_name', true), 'UNKNOWN');
    INSERT INTO orders_log(id, order_id, node_id, old_status, new_status)
    VALUES (gen_random_uuid(), NEW.id, v_node, v_old, v_new);
  END IF;
  RETURN NEW;
END; $$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_orders_after_update ON orders;
CREATE TRIGGER trg_orders_after_update
AFTER UPDATE ON orders
FOR EACH ROW EXECUTE FUNCTION trg_orders_after_update_fn();

-- AFTER UPDATE ON users → аудит
CREATE OR REPLACE FUNCTION trg_users_after_update_fn()
RETURNS trigger AS $$
DECLARE
  v_node TEXT;
BEGIN
  v_node := COALESCE(current_setting('app.node_id', true), current_setting('application_name', true), 'UNKNOWN');
  INSERT INTO audit_log(id, user_id, entity, entity_id, action, node_id)
  VALUES (gen_random_uuid(), NEW.id, 'users', NEW.id, 'UPDATE', v_node);
  RETURN NEW;
END; $$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_users_after_update ON users;
CREATE TRIGGER trg_users_after_update
AFTER UPDATE ON users
FOR EACH ROW EXECUTE FUNCTION trg_users_after_update_fn();

-- BEFORE UPDATE ON orders → отметка updated_at/status_updated_at
CREATE OR REPLACE FUNCTION trg_orders_before_update_fn()
RETURNS trigger AS $$
BEGIN
  NEW.updated_at := now();
  IF NEW.order_status_id IS DISTINCT FROM OLD.order_status_id THEN
    NEW.status_updated_at := now();
  END IF;
  RETURN NEW;
END; $$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_orders_before_update ON orders;
CREATE TRIGGER trg_orders_before_update
BEFORE UPDATE ON orders
FOR EACH ROW EXECUTE FUNCTION trg_orders_before_update_fn();

-- BEFORE INSERT ON order_lines → унаследовать pvz_id из заказа
CREATE OR REPLACE FUNCTION trg_order_lines_inherit_pickup_fn()
RETURNS trigger AS $$
BEGIN
  IF NEW.pickup_address_id IS NULL THEN
    SELECT o.pickup_address_id INTO NEW.pickup_address_id FROM orders o WHERE o.id = NEW.order_id;
  END IF;
  RETURN NEW;
END; $$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_order_lines_inherit_pickup ON order_lines;
CREATE TRIGGER trg_order_lines_inherit_pickup
BEFORE INSERT ON order_lines
FOR EACH ROW EXECUTE FUNCTION trg_order_lines_inherit_pickup_fn();

-- BEFORE UPDATE ON orders → жёсткий контроль правки по стадиям жизненного цикла
--  - READY_FOR_PICKUP: запрещено, кроме системной обработки событий ПВЗ (через GUC app.allow_pvz_event='on')
--  - HANDED_OUT: полностью immutable (никто не может править)
CREATE OR REPLACE FUNCTION trg_orders_guard_after_ready_fn()
RETURNS trigger AS $$
DECLARE
  v_old TEXT;
  v_node TEXT;
  v_allow TEXT;
BEGIN
  SELECT status INTO v_old FROM order_statuses WHERE id = OLD.order_status_id;

  -- Узел‑инициатор
  v_node := COALESCE(current_setting('app.node_id', true), current_setting('application_name', true), 'UNKNOWN');

  -- Финальный статус: полная иммутабельность
  IF v_old = 'HANDED_OUT' THEN
    RAISE EXCEPTION 'Orders in HANDED_OUT are immutable';
  END IF;

  -- Владелец пункта выдачи: любые правки только через процессор событий
  IF v_old = 'READY_FOR_PICKUP' THEN
    v_allow := COALESCE(current_setting('app.allow_pickup_event', true), 'off');
    IF v_allow <> 'on' THEN
      RAISE EXCEPTION 'Orders in READY_FOR_PICKUP can only be updated by pickup event processor';
    END IF;
  END IF;

  -- Владелец Центр: правки разрешены только с узла CENTER
  IF v_old IN ('DRAFT','NEW','PAID','SHIPPED','CANCELLED','RETURNED_TO_WAREHOUSE') THEN
    IF v_node <> 'CENTER' THEN
      RAISE EXCEPTION 'Orders in status % can only be updated by CENTER (node=%)', v_old, v_node;
    END IF;
  END IF;

  RETURN NEW;
END; $$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_orders_guard_after_ready ON orders;
CREATE TRIGGER trg_orders_guard_after_ready
BEFORE UPDATE ON orders
FOR EACH ROW EXECUTE FUNCTION trg_orders_guard_after_ready_fn();

-- Функция обработки событий ПВЗ (вызывать на центре)
CREATE OR REPLACE FUNCTION process_pickup_events(p_limit INT DEFAULT 100) RETURNS INT AS $$
DECLARE
  r RECORD;
  cnt INT := 0;
BEGIN
  FOR r IN
    SELECT * FROM pickup_events WHERE processed = false ORDER BY ts LIMIT p_limit
  LOOP
    PERFORM set_config('app.allow_pickup_event','on', true);
    IF r.event_type = 'HANDED_OUT' THEN
      UPDATE orders SET order_status_id = (SELECT id FROM order_statuses WHERE status='HANDED_OUT')
      WHERE id = r.order_id;
    ELSIF r.event_type = 'CANCELLED_BY_CUSTOMER' THEN
      UPDATE orders SET order_status_id = (SELECT id FROM order_statuses WHERE status='RETURNED_TO_WAREHOUSE')
      WHERE id = r.order_id;
    END IF;
    UPDATE pickup_events SET processed = true, processed_at = now() WHERE id = r.id;
    cnt := cnt + 1;
  END LOOP;
  RETURN cnt;
END; $$ LANGUAGE plpgsql;

-- BEFORE DELETE ON orders → логирование удаления старых черновиков
CREATE OR REPLACE FUNCTION trg_orders_before_delete_cleanup_fn()
RETURNS trigger AS $$
DECLARE
  is_draft BOOLEAN;
BEGIN
  SELECT EXISTS (
    SELECT 1 FROM order_statuses s WHERE s.id = OLD.order_status_id AND s.status = 'DRAFT'
  ) INTO is_draft;

  IF is_draft AND OLD.created_at < now() - INTERVAL '30 days' THEN
    INSERT INTO orders_cleanup_log(order_id) VALUES (OLD.id);
  END IF;
  RETURN OLD;
END; $$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_orders_before_delete_cleanup ON orders;
CREATE TRIGGER trg_orders_before_delete_cleanup
BEFORE DELETE ON orders
FOR EACH ROW
EXECUTE FUNCTION trg_orders_before_delete_cleanup_fn();

-- ========= Дополнительные гварды владения (orders, order_lines) =========

-- BEFORE DELETE ON orders → разрешаем удаление только черновиков (DRAFT)
CREATE OR REPLACE FUNCTION trg_orders_guard_before_delete_fn()
RETURNS trigger AS $$
DECLARE
  v_old TEXT;
  v_node TEXT;
BEGIN
  SELECT status INTO v_old FROM order_statuses WHERE id = OLD.order_status_id;
  v_node := COALESCE(current_setting('app.node_id', true), current_setting('application_name', true), 'UNKNOWN');

  IF v_old <> 'DRAFT' THEN
    RAISE EXCEPTION 'Only DRAFT orders can be deleted';
  END IF;
  IF v_node <> 'CENTER' THEN
    RAISE EXCEPTION 'Only CENTER can delete DRAFT orders (node=%)', v_node;
  END IF;
  RETURN OLD;
END; $$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_orders_guard_before_delete ON orders;
CREATE TRIGGER trg_orders_guard_before_delete
BEFORE DELETE ON orders
FOR EACH ROW EXECUTE FUNCTION trg_orders_guard_before_delete_fn();

-- Запрет правок строк заказа, когда заказ у ПВЗ или завершён
--  - READY_FOR_PICKUP, HANDED_OUT: UPDATE/DELETE строк запрещены
-- (INSERT не блокируется — используется при инициализации и формировании заказов)
CREATE OR REPLACE FUNCTION trg_order_lines_guard_ud_fn()
RETURNS trigger AS $$
DECLARE
  v_status TEXT;
  v_order_id UUID;
  v_node TEXT;
BEGIN
  v_order_id := COALESCE(NEW.order_id, OLD.order_id);
  SELECT s.status INTO v_status
  FROM orders o
  JOIN order_statuses s ON s.id = o.order_status_id
  WHERE o.id = v_order_id;
  v_node := COALESCE(current_setting('app.node_id', true), current_setting('application_name', true), 'UNKNOWN');

  IF v_status IN ('READY_FOR_PICKUP','HANDED_OUT') THEN
    RAISE EXCEPTION 'Order lines cannot be modified when order is %', v_status;
  END IF;

   -- На стадиях, где владелец Центр, правки строк разрешены только с узла CENTER
  IF v_status IN ('DRAFT','NEW','PAID','SHIPPED','CANCELLED','RETURNED_TO_WAREHOUSE') THEN
    IF v_node <> 'CENTER' THEN
      RAISE EXCEPTION 'Order lines for orders in status % can only be modified by CENTER (node=%)', v_status, v_node;
    END IF;
  END IF;

  RETURN NEW;
END; $$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_order_lines_guard_update ON order_lines;
CREATE TRIGGER trg_order_lines_guard_update
BEFORE UPDATE ON order_lines
FOR EACH ROW EXECUTE FUNCTION trg_order_lines_guard_ud_fn();

DROP TRIGGER IF EXISTS trg_order_lines_guard_delete ON order_lines;
CREATE TRIGGER trg_order_lines_guard_delete
BEFORE DELETE ON order_lines
FOR EACH ROW EXECUTE FUNCTION trg_order_lines_guard_ud_fn();
