INSERT INTO roles (id, name) VALUES
  (1, 'customer'),
  (2, 'admin'),
  (3, 'pvz_staff')
ON CONFLICT DO NOTHING;

-- Категории (иерархия: верхний уровень, подкатегории, под‑подкатегории)
INSERT INTO product_categories (id, name, parent_category_id) VALUES
  -- Верхний уровень
  (1,  'Man',         NULL),
  (2,  'Woman',       NULL),
  (3,  'Accessories', NULL),
  -- Подкатегории (ссылаются на 1..3)
  (4,  'Tops',      1),
  (5,  'Bottoms',   1),
  (6,  'Outerwear', 1),
  (7,  'Tops',      2),
  (8,  'Bottoms',   2),
  (9,  'Hats',      3),
  (10, 'Bags',      3),
  (11, 'Belts',     3),
  -- Под‑подкатегории (ID 12.., родитель = соответствующая подкатегория)
  (12, 'T-shirts',   4),
  (13, 'Sweaters',   4),
  (14, 'Jeans',      5),
  (15, 'Pants',      5),
  (16, 'Shorts',     5),
  (17, 'Sweatpants', 5),
  (18, 'Jackets',    6),
  (19, 'Coats',      6),
  (20, 'Blazers',    6),
  (21, 'Blouses',    7),
  (22, 'T-shirts',   7),
  (23, 'Sweaters',   7),
  (24, 'Jeans',      8),
  (25, 'Pants',      8),
  (26, 'Skirts',     8),
  (27, 'Baseball Caps', 9),
  (28, 'Beanines',   9),
  (29, 'Sun hats',   9),
  (30, 'Backpacks', 10),
  (31, 'Handbacks', 10)
ON CONFLICT DO NOTHING;

INSERT INTO liquidation_reasons (id, name) VALUES
  ('10000000-0000-0000-0000-000000000000', 'deprecated')
ON CONFLICT DO NOTHING;

INSERT INTO address_types (id, level, name) VALUES
  ('11111111-1111-1111-1111-111111111111', 1, 'Region'),
  ('22222222-2222-2222-2222-222222222222', 2, 'City'),
  ('aaaa1111-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 3, 'District'),
  ('33333333-3333-3333-3333-333333333333', 4, 'Street'),
  ('44444444-4444-4444-4444-444444444444', 5, 'House')
ON CONFLICT DO NOTHING;

INSERT INTO order_statuses (id, status) VALUES
  (0, 'DRAFT'),
  (1, 'NEW'),
  (2, 'PAID'),
  (3, 'SHIPPED'),
  (4, 'CANCELLED'),
  (5, 'READY_FOR_PICKUP'),
  (6, 'HANDED_OUT'),
  (7, 'CANCELLED_BY_CUSTOMER'),
  (8, 'RETURNED_TO_WAREHOUSE')
ON CONFLICT DO NOTHING;

INSERT INTO shipping_methods (id, name, price) VALUES
  (1, 'Standard', 5.00),
  (2, 'Express', 12.50)
ON CONFLICT DO NOTHING;

INSERT INTO payment_types (id, name) VALUES
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'card'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'bank_transfer'),
  ('cccccccc-cccc-cccc-cccc-cccccccccccc', 'cash'),
  ('dddddddd-dddd-dddd-dddd-dddddddddddd', 'apple_pay'),
  ('eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee', 'google_pay'),
  ('ffffffff-ffff-ffff-ffff-ffffffffffff', 'mir'),
  ('11111111-2222-3333-4444-555555555555', 'paypal'),
  ('22222222-3333-4444-5555-666666666666', 'sberpay')
ON CONFLICT DO NOTHING;

INSERT INTO variations (id, name, category_id, value_type) VALUES
  ('99999999-9999-9999-9999-999999999999', 'Size', 1, 'text')
ON CONFLICT DO NOTHING;
