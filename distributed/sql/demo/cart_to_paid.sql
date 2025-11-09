-- CENTER: Создание корзины (DRAFT) с несколькими позициями и оплата (PAID)
SET application_name = 'CENTER';
SET app.node_id = 'CENTER';

-- Получим новый идентификатор заказа и сохраним в переменную psql
SELECT gen_random_uuid() AS order_id \gset

-- Определим пользователя для заказа: если передан psql-параметр user_id, используем его, иначе возьмём случайного
\if :{?user_id}
  SELECT :'user_id'::uuid AS sel_user \gset
\else
  SELECT (SELECT user_id FROM payment_methods ORDER BY random() LIMIT 1) AS sel_user \gset
\endif

-- Подготовим 3 случайные позиции в корзине
CREATE TEMP TABLE IF NOT EXISTS _picked AS
SELECT id, price FROM product_items ORDER BY random() LIMIT 3;
TRUNCATE _picked;
INSERT INTO _picked
SELECT id, price FROM product_items ORDER BY random() LIMIT 3;

-- Создадим заказ в статусе DRAFT
INSERT INTO orders (id, user_id, order_date, payment_method_id, shipping_address_id, shipping_method_id,
                    order_total, order_status_id, pickup_address_id)
SELECT :'order_id',
       :'sel_user',
       CURRENT_DATE,
       (SELECT id FROM payment_methods WHERE user_id = :'sel_user' ORDER BY random() LIMIT 1),
       '30000000-0000-0000-0000-000000000001', -- адрес доставки (для демо совпадает с пунктом выдачи)
       1,
       (SELECT sum(price)::numeric(12,2) FROM _picked),
       (SELECT id FROM order_statuses WHERE status='DRAFT'),
       '30000000-0000-0000-0000-000000000001';

-- Добавим строки заказа по выбранным позициям
INSERT INTO order_lines (id, product_item_id, created_at, updated_at, order_id, quantity, price, pickup_address_id)
SELECT gen_random_uuid(), p.id, now(), now(), :'order_id', 1, p.price,
       '30000000-0000-0000-0000-000000000001'
FROM _picked p;

-- Переводим заказ в PAID
UPDATE orders
SET order_status_id = (SELECT id FROM order_statuses WHERE status='PAID')
WHERE id = :'order_id';

-- Выводим созданный ORDER_ID
SELECT :'order_id' AS created_order_id;
