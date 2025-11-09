-- Единый адрес для доставки (если отсутствует)
INSERT INTO addresses (id, postal_code, type_id, name, parent_id, valid_from, valid_to, reason_id, decree_reference, previous_name_id)
VALUES (
  '30000000-0000-0000-0000-000000000001',
  '123456',
  '22222222-2222-2222-2222-222222222222',
  'Moscow',
  NULL,
  '2020-01-01',
  '2099-12-31',
  NULL,
  NULL,
  NULL
)
ON CONFLICT DO NOTHING;

-- 1) Пользователи (20 шт.)
INSERT INTO users (id, email, password, first_name, last_name, updated_at, role_id, is_verified)
SELECT gen_random_uuid(),
       'user' || gs || '@example.com',
       'password_hash',
       'Name' || gs,
       'Surname' || gs,
       NOW(),
       1,
       TRUE
FROM generate_series(1,20) AS gs
ON CONFLICT DO NOTHING;

-- 2) Платежные методы по одному на пользователя
INSERT INTO payment_methods (id, user_id, payment_type_id, provider, account_number, expiry_date, is_default)
SELECT gen_random_uuid(), u.id,
       (SELECT id FROM payment_types ORDER BY random() LIMIT 1),
       CASE WHEN random() < 0.5 THEN 'VISA' ELSE 'MC' END,
       '**** ' || lpad((1000 + row_number() OVER () )::text, 4, '0'),
       '2030-12-31', TRUE
FROM users u
LEFT JOIN payment_methods pm ON pm.user_id = u.id
WHERE pm.user_id IS NULL;

-- 3) Вариации (Color/Size) и варианты (только Size: XS..XL)
-- Добавим вариации по заданному списку: Color (категории 1,2,3), Size (категории 1,2)
INSERT INTO variations (id, name, category_id, value_type)
VALUES
  (gen_random_uuid(), 'Color', 1, 'text'),
  (gen_random_uuid(), 'Color', 2, 'text'),
  (gen_random_uuid(), 'Color', 3, 'text'),
  (gen_random_uuid(), 'Size', 1, 'text'),
  (gen_random_uuid(), 'Size', 2, 'text')
ON CONFLICT DO NOTHING;

-- Варианты размеров для всех вариаций 'Size'
WITH sizes AS (
  SELECT unnest(ARRAY['XS','S','M','L','XL']) AS val
), size_vars AS (
  SELECT id FROM variations WHERE name='Size' AND category_id IN (1,2)
)
INSERT INTO variation_options (id, value, variation_id)
SELECT gen_random_uuid(), s.val, v.id
FROM sizes s CROSS JOIN size_vars v
ON CONFLICT DO NOTHING;

-- 4) Товары (фиксированный набор) и товарные позиции по данным
WITH prod_src(name, description, product_image, category_id) AS (
  VALUES
  ('Belt','It will always hold your pants','belt',11),
  ('Men T-Shirt','Very comfortable t-shirt. 100% cotton.','men_t_shirt',12),
  ('Men Sweater','Very comfortable sweater. 100% cotton.','men_sweater',13),
  ('Men Jeans','Very comfortable jeans.','men_jeans',14),
  ('Men Pants','Very comfortable pants','men_pants',15),
  ('Men Shorts','Very comfortable shorts','men_shorts',16),
  ('Men Sweatpants','Very comfortable sweatpants.','men_sweatpants',17),
  ('Men Jacket','Very comfortable jacket.','men_jacket',18),
  ('Men Coat','Very comfortable coat','men_coat',19),
  ('Men Blazer','Very comfortable blazer.','men_blazer',20),
  ('Women Blouse','Very comfortable blouse.','women_blouse',21),
  ('Women T-Shirt','Very comfortable t-shirt.','women_t_shirt',22),
  ('Women Sweater','Very comfortable sweater.','women_sweater',23),
  ('Women Jeans','Very comfortable jeans.','women_jeans',24),
  ('Women Pants','Very comfortable pants','women_pants',25),
  ('Women Skirt','Very comfortable skirt.','women_skirt',26),
  ('Baseball Cap','Very comfortable baseball_cap.','baseball_cap',27),
  ('Beanie','Very comfortable beanie.','beanie',28),
  ('Sun Hat','Very comfortable sun hat.','sun_hat',29),
  ('Backpack','Very comfortable backpack','backpack',30),
  ('Handback','Very comfortable handback.','handback',31)
), inserted_products AS (
  INSERT INTO products (id, name, description, product_image_url, category_id)
  SELECT gen_random_uuid(), name, description, product_image, category_id
  FROM prod_src
  RETURNING id, name, category_id
), items_src(sku, quantity_in_stock, price) AS (
  VALUES
    ('999_JRZ_682',4,  6.99::numeric),
    ('473_JHI_115',5,  7.99::numeric),
    ('010_RNK_498',3, 10.99::numeric),
    ('533_DOH_461',2, 12.99::numeric),
    ('364_GNJ_157',3,  9.99::numeric),
    ('190_ILR_299',1,  8.99::numeric),
    ('351_FMA_897',4,  4.99::numeric),
    ('652_XFD_829',8, 13.99::numeric),
    ('289_XTV_984',5,  8.99::numeric),
    ('140_EJL_189',1,  4.99::numeric),
    ('438_XEA_781',3, 12.99::numeric),
    ('429_UAG_536',4, 17.99::numeric),
    ('835_IGY_289',2,  5.99::numeric),
    ('655_SWX_813',3,  9.99::numeric),
    ('722_JIB_059',7,  8.99::numeric),
    ('075_XZC_445',6,  4.99::numeric),
    ('608_KCD_726',5, 12.99::numeric),
    ('989_USO_636',1,  3.99::numeric),
    ('422_VRR_938',2, 10.99::numeric),
    ('744_IVJ_876',3,  9.99::numeric),
    ('958_VQN_926',2,  4.99::numeric)
), numbered_products AS (
  SELECT ip.*, row_number() OVER (ORDER BY ip.name) AS rn
  FROM inserted_products ip
), numbered_items AS (
  SELECT *, row_number() OVER () AS rn FROM items_src
)
INSERT INTO product_items (id, sku, price, quantity_in_stock, product_image, product_id)
SELECT gen_random_uuid(), ni.sku, ni.price, ni.quantity_in_stock, NULL, np.id
FROM numbered_items ni
JOIN numbered_products np ON np.rn = ni.rn
ON CONFLICT (sku) DO NOTHING;

-- 5) Связи product_configurations: назначим опцию размера 'M' для товаров,
--    чья верхнеуровневая категория = Man(1) или Woman(2)
WITH RECURSIVE cat AS (
  SELECT id, parent_category_id, id AS root
  FROM product_categories
  WHERE parent_category_id IS NULL
  UNION ALL
  SELECT c.id, c.parent_category_id, cat.root
  FROM product_categories c
  JOIN cat ON cat.id = c.parent_category_id
), items AS (
  SELECT pi.id AS product_item_id, p.category_id
  FROM product_items pi
  JOIN products p ON p.id = pi.product_id
), items_root AS (
  SELECT i.product_item_id,
         (SELECT root FROM cat WHERE cat.id = i.category_id LIMIT 1) AS top_root
  FROM items i
), size_opt AS (
  WITH canon AS (
    SELECT category_id, (min(id::text))::uuid AS var_id
    FROM variations
    WHERE name='Size' AND category_id IN (1,2)
    GROUP BY category_id
  )
  SELECT vo.id AS option_id, c.category_id
  FROM canon c
  JOIN variation_options vo ON vo.variation_id = c.var_id AND vo.value='M'
)
INSERT INTO product_configurations (product_item_id, variation_option_id)
SELECT ir.product_item_id, so.option_id
FROM items_root ir
JOIN size_opt so ON so.category_id = ir.top_root
ON CONFLICT DO NOTHING;

-- 4) Заказы (200 шт.) и строки заказов по одной, с разными статусами и датами
WITH pm_ordered AS (
  SELECT user_id, id AS pm_id
  FROM payment_methods
  ORDER BY user_id
),
items_ordered AS (
  SELECT id AS item_id, price
  FROM product_items
  ORDER BY id
),
base AS (
  SELECT gs AS gid,
         gen_random_uuid() AS order_id,
         (SELECT user_id FROM pm_ordered OFFSET ((gs-1) % 20) LIMIT 1) AS user_id,
         (SELECT pm_id   FROM pm_ordered OFFSET ((gs-1) % 20) LIMIT 1) AS pm_id,
         (SELECT item_id FROM items_ordered OFFSET ((gs-1) % 10) LIMIT 1) AS item_id,
         (SELECT price   FROM items_ordered OFFSET ((gs-1) % 10) LIMIT 1) AS price
  FROM generate_series(1,200) AS gs
),
status_choice AS (
  SELECT gs AS gid,
         CASE 
           WHEN gs % 10 IN (0,1) THEN 0 -- DRAFT (старые)
           WHEN gs % 10 IN (2,3) THEN 2 -- PAID
           WHEN gs % 10 IN (4)   THEN 5 -- READY_FOR_PICKUP
           WHEN gs % 10 IN (5,6) THEN 3 -- SHIPPED
           WHEN gs % 10 IN (7)   THEN 4 -- CANCELLED
           ELSE 1                    -- NEW
         END AS status_id,
         CASE 
           WHEN gs % 10 IN (0,1) THEN (CURRENT_DATE - INTERVAL '60 days')
           WHEN gs % 10 IN (2,3) THEN (CURRENT_DATE - INTERVAL '7 days')
           WHEN gs % 10 IN (4)   THEN (CURRENT_DATE - INTERVAL '2 days')
           WHEN gs % 10 IN (5,6) THEN (CURRENT_DATE - INTERVAL '14 days')
           WHEN gs % 10 IN (7)   THEN (CURRENT_DATE - INTERVAL '20 days')
           ELSE CURRENT_DATE
         END AS dt
  FROM generate_series(1,200) AS gs
)
INSERT INTO orders (id, user_id, order_date, payment_method_id, shipping_address_id, shipping_method_id, order_total, order_status_id, pickup_address_id, created_at, updated_at, status_updated_at)
SELECT b.order_id,
       b.user_id,
       sc.dt::date,
       b.pm_id,
       '30000000-0000-0000-0000-000000000001',
       CASE WHEN b.gid % 2 = 0 THEN 1 ELSE 2 END,
       b.price,
       sc.status_id,
       '30000000-0000-0000-0000-000000000001',
       sc.dt::timestamp,
       sc.dt::timestamp,
       sc.dt::timestamp
FROM base b
JOIN status_choice sc ON sc.gid = b.gid
ON CONFLICT DO NOTHING;

INSERT INTO order_lines (id, product_item_id, rating_value, comment, created_at, updated_at, order_id, quantity, price, pickup_address_id)
SELECT gen_random_uuid(), pi.id, NULL, NULL, NOW(), NOW(), o.id, 1, pi.price, o.pickup_address_id
FROM orders o
JOIN LATERAL (
  SELECT id, price
  FROM product_items
  ORDER BY id
  OFFSET (ABS(('x' || substr(md5(o.id::text),1,8))::bit(32)::int) % 10)
  LIMIT 1
) pi ON TRUE
WHERE o.order_date >= CURRENT_DATE - INTERVAL '60 days'
ON CONFLICT DO NOTHING;

-- Дополнительные строки к части заказов, чтобы VIEW были богаче
-- Вторая строка: для ~50% заказов
INSERT INTO order_lines (id, product_item_id, rating_value, comment, created_at, updated_at, order_id, quantity, price, pickup_address_id)
SELECT gen_random_uuid(), pi2.id, NULL, NULL, NOW(), NOW(), o.id, 1, pi2.price, o.pickup_address_id
FROM orders o
JOIN LATERAL (
  SELECT id, price FROM product_items ORDER BY random() LIMIT 1
) pi2 ON TRUE
WHERE (ABS(('x' || substr(md5(o.id::text),1,8))::bit(32)::int) % 2) = 0
  AND o.order_date >= CURRENT_DATE - INTERVAL '60 days'
ON CONFLICT DO NOTHING;

-- Третья строка: для ~25% заказов
INSERT INTO order_lines (id, product_item_id, rating_value, comment, created_at, updated_at, order_id, quantity, price, pickup_address_id)
SELECT gen_random_uuid(), pi3.id, NULL, NULL, NOW(), NOW(), o.id, 1, pi3.price, o.pickup_address_id
FROM orders o
JOIN LATERAL (
  SELECT id, price FROM product_items ORDER BY random() LIMIT 1
) pi3 ON TRUE
WHERE (ABS(('x' || substr(md5(o.id::text),1,8))::bit(32)::int) % 4) = 0
  AND o.order_date >= CURRENT_DATE - INTERVAL '60 days'
ON CONFLICT DO NOTHING;
