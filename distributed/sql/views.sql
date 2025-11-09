-- Представления для отчётных форм

-- 1) Количество заказов по статусам за 30 дней
CREATE OR REPLACE VIEW v_orders_by_status_30d AS
SELECT s.status, COUNT(*) AS orders_count
FROM orders o
JOIN order_statuses s ON s.id = o.order_status_id
WHERE o.order_date >= CURRENT_DATE - INTERVAL '30 days'
GROUP BY s.status
ORDER BY orders_count DESC;

-- 2) История заказов пользователя с суммой и методом оплаты
CREATE OR REPLACE VIEW v_user_order_history AS
SELECT u.email,
       o.id          AS order_id,
       o.order_date,
       o.order_total,
       s.status      AS order_status,
       pm.provider,
       pt.name       AS payment_type
FROM orders o
JOIN users u ON u.id = o.user_id
JOIN order_statuses s ON s.id = o.order_status_id
JOIN payment_methods pm ON pm.id = o.payment_method_id
JOIN payment_types pt ON pt.id = pm.payment_type_id
ORDER BY o.order_date DESC;

-- 3) Топ‑товары по обороту за 30 дней
CREATE OR REPLACE VIEW v_top_products_30d AS
SELECT p.name AS product,
       SUM(ol.quantity * ol.price) AS revenue,
       COUNT(*) AS lines
FROM order_lines ol
JOIN product_items pi ON pi.id = ol.product_item_id
JOIN products p ON p.id = pi.product_id
JOIN orders o ON o.id = ol.order_id
WHERE o.order_date >= CURRENT_DATE - INTERVAL '30 days'
GROUP BY p.name
ORDER BY revenue DESC;

-- 4) Средний чек по способам доставки
CREATE OR REPLACE VIEW v_avg_check_by_shipping AS
SELECT sm.name AS shipping_method,
       AVG(o.order_total) AS avg_total,
       COUNT(*) AS orders
FROM orders o
JOIN shipping_methods sm ON sm.id = o.shipping_method_id
GROUP BY sm.name
ORDER BY avg_total DESC;

-- 5) Использование типов оплаты
CREATE OR REPLACE VIEW v_payment_usage AS
SELECT pt.name AS payment_type, COUNT(*) AS cnt
FROM orders o
JOIN payment_methods pm ON pm.id = o.payment_method_id
JOIN payment_types pt ON pt.id = pm.payment_type_id
GROUP BY pt.name
ORDER BY cnt DESC;

-- 6) Черновики старше 30 дней (для очистки)
CREATE OR REPLACE VIEW v_drafts_over_30d AS
SELECT o.id, o.order_date, o.created_at
FROM orders o
WHERE o.order_status_id = 0
  AND o.created_at < NOW() - INTERVAL '30 days'
ORDER BY o.created_at ASC;

-- 7) Inbox пункта выдачи: заказы, ожидающие выдачи (READY_FOR_PICKUP)
CREATE OR REPLACE VIEW v_pickup_inbox AS
SELECT o.id AS order_id, o.order_date, u.email, o.order_total, o.pickup_address_id
FROM orders o
JOIN users u ON u.id = o.user_id
WHERE o.order_status_id = (SELECT id FROM order_statuses WHERE status='READY_FOR_PICKUP')
ORDER BY o.order_date DESC;
