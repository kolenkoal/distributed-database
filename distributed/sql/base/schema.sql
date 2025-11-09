CREATE TABLE IF NOT EXISTS roles (
  id INTEGER PRIMARY KEY,
  name VARCHAR(256) NOT NULL
);

CREATE TABLE IF NOT EXISTS users (
  id UUID PRIMARY KEY,
  email VARCHAR(256) NOT NULL,
  password VARCHAR(256) NOT NULL,
  first_name VARCHAR(256) NOT NULL,
  last_name VARCHAR(256) NOT NULL,
  updated_at TIMESTAMP NOT NULL DEFAULT now(),
  role_id INTEGER NOT NULL,
  is_verified BOOLEAN NOT NULL DEFAULT false,
  profile_image_url VARCHAR(1000),
  bio VARCHAR(2000),
  CONSTRAINT fk_users_role FOREIGN KEY (role_id) REFERENCES roles(id)
);

DO $$ BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_indexes WHERE schemaname = 'public' AND indexname = 'ux_users_email'
  ) THEN
    CREATE UNIQUE INDEX ux_users_email ON users(email);
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS address_types (
  id UUID PRIMARY KEY,
  level INTEGER NOT NULL,
  name VARCHAR(100) NOT NULL
);

CREATE TABLE IF NOT EXISTS liquidation_reasons (
  id UUID PRIMARY KEY,
  name VARCHAR(256) NOT NULL
);

CREATE TABLE IF NOT EXISTS addresses (
  id UUID PRIMARY KEY,
  postal_code VARCHAR(20) NOT NULL,
  type_id UUID NOT NULL,
  name VARCHAR(256) NOT NULL,
  parent_id UUID,
  valid_from DATE NOT NULL,
  valid_to DATE NOT NULL,
  reason_id UUID,
  decree_reference VARCHAR(2000),
  previous_name_id UUID,
  CONSTRAINT fk_addresses_type FOREIGN KEY (type_id) REFERENCES address_types(id),
  CONSTRAINT fk_addresses_parent FOREIGN KEY (parent_id) REFERENCES addresses(id),
  CONSTRAINT fk_addresses_reason FOREIGN KEY (reason_id) REFERENCES liquidation_reasons(id),
  CONSTRAINT fk_addresses_prev_name FOREIGN KEY (previous_name_id) REFERENCES addresses(id),
  CONSTRAINT chk_addresses_validity CHECK (valid_to > valid_from)
);

CREATE TABLE IF NOT EXISTS payment_types (
  id UUID PRIMARY KEY,
  name VARCHAR(256) NOT NULL
);

CREATE TABLE IF NOT EXISTS payment_methods (
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL,
  payment_type_id UUID NOT NULL,
  provider VARCHAR(256) NOT NULL,
  account_number VARCHAR(256) NOT NULL,
  expiry_date DATE NOT NULL,
  is_default BOOLEAN NOT NULL DEFAULT false,
  CONSTRAINT fk_payment_methods_user FOREIGN KEY (user_id) REFERENCES users(id),
  CONSTRAINT fk_payment_methods_type FOREIGN KEY (payment_type_id) REFERENCES payment_types(id)
);

CREATE TABLE IF NOT EXISTS product_categories (
  id INTEGER PRIMARY KEY,
  name VARCHAR(256) NOT NULL,
  parent_category_id INTEGER,
  CONSTRAINT fk_product_categories_parent FOREIGN KEY (parent_category_id) REFERENCES product_categories(id)
);

CREATE TABLE IF NOT EXISTS products (
  id UUID PRIMARY KEY,
  name VARCHAR(256) NOT NULL,
  description VARCHAR(2000),
  product_image_url VARCHAR(2000),
  category_id INTEGER NOT NULL,
  CONSTRAINT fk_products_category FOREIGN KEY (category_id) REFERENCES product_categories(id)
);

CREATE TABLE IF NOT EXISTS product_items (
  id UUID PRIMARY KEY,
  sku VARCHAR(20) NOT NULL,
  price NUMERIC(12,2) NOT NULL,
  quantity_in_stock INTEGER NOT NULL,
  product_image VARCHAR(2000),
  product_id UUID NOT NULL,
  CONSTRAINT fk_product_items_product FOREIGN KEY (product_id) REFERENCES products(id)
);

DO $$ BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_indexes WHERE schemaname='public' AND indexname='ux_product_items_sku'
  ) THEN
    CREATE UNIQUE INDEX ux_product_items_sku ON product_items(sku);
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS variations (
  id UUID PRIMARY KEY,
  name VARCHAR(256) NOT NULL,
  category_id INTEGER NOT NULL,
  value_type VARCHAR(50) NOT NULL,
  CONSTRAINT fk_variations_category FOREIGN KEY (category_id) REFERENCES product_categories(id)
);

CREATE TABLE IF NOT EXISTS variation_options (
  id UUID PRIMARY KEY,
  value VARCHAR(256) NOT NULL,
  variation_id UUID NOT NULL,
  CONSTRAINT fk_variation_options_variation FOREIGN KEY (variation_id) REFERENCES variations(id)
);

DO $$ BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_indexes WHERE schemaname='public' AND indexname='ux_variation_options_variation_value'
  ) THEN
    CREATE UNIQUE INDEX ux_variation_options_variation_value ON variation_options(variation_id, value);
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS product_configurations (
  product_item_id UUID NOT NULL,
  variation_option_id UUID NOT NULL,
  PRIMARY KEY (product_item_id, variation_option_id),
  CONSTRAINT fk_product_configurations_item FOREIGN KEY (product_item_id) REFERENCES product_items(id),
  CONSTRAINT fk_product_configurations_option FOREIGN KEY (variation_option_id) REFERENCES variation_options(id)
);

CREATE TABLE IF NOT EXISTS shipping_methods (
  id INTEGER PRIMARY KEY,
  name VARCHAR(256) NOT NULL,
  price NUMERIC(12,2) NOT NULL
);

CREATE TABLE IF NOT EXISTS order_statuses (
  id INTEGER PRIMARY KEY,
  status VARCHAR(40) NOT NULL
);

CREATE TABLE IF NOT EXISTS orders (
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL,
  order_date DATE NOT NULL,
  payment_method_id UUID NOT NULL,
  shipping_address_id UUID NOT NULL,
  shipping_method_id INTEGER NOT NULL,
  order_total NUMERIC(12,2) NOT NULL,
  order_status_id INTEGER NOT NULL,
  pickup_address_id UUID NOT NULL,
  created_at TIMESTAMP NOT NULL DEFAULT now(),
  updated_at TIMESTAMP NOT NULL DEFAULT now(),
  status_updated_at TIMESTAMP NOT NULL DEFAULT now(),
  CONSTRAINT fk_orders_user FOREIGN KEY (user_id) REFERENCES users(id),
  CONSTRAINT fk_orders_payment_method FOREIGN KEY (payment_method_id) REFERENCES payment_methods(id),
  CONSTRAINT fk_orders_shipping_address FOREIGN KEY (shipping_address_id) REFERENCES addresses(id),
  CONSTRAINT fk_orders_shipping_method FOREIGN KEY (shipping_method_id) REFERENCES shipping_methods(id),
  CONSTRAINT fk_orders_status FOREIGN KEY (order_status_id) REFERENCES order_statuses(id)
);

CREATE TABLE IF NOT EXISTS order_lines (
  id UUID PRIMARY KEY,
  product_item_id UUID NOT NULL,
  rating_value INTEGER,
  comment VARCHAR(2000),
  created_at TIMESTAMP NOT NULL DEFAULT now(),
  updated_at TIMESTAMP NOT NULL DEFAULT now(),
  order_id UUID NOT NULL,
  quantity INTEGER NOT NULL,
  price NUMERIC(12,2) NOT NULL,
  pickup_address_id UUID NOT NULL,
  CONSTRAINT fk_order_lines_order FOREIGN KEY (order_id) REFERENCES orders(id),
  CONSTRAINT fk_order_lines_item FOREIGN KEY (product_item_id) REFERENCES product_items(id)
);

-- Остатки
-- Остатки: в упрощённой модели статический остаток храним в product_items.quantity_in_stock

-- События пункта выдачи (для изменения статусов заказов на центре)
CREATE TABLE IF NOT EXISTS pickup_events (
  id UUID PRIMARY KEY,
  pickup_address_id UUID NOT NULL,
  order_id UUID NOT NULL,
  order_line_id UUID,
  event_type VARCHAR(50) NOT NULL, -- HANDED_OUT | CANCELLED_BY_CUSTOMER
  payload JSONB,
  ts TIMESTAMP NOT NULL DEFAULT now(),
  processed BOOLEAN NOT NULL DEFAULT false,
  processed_at TIMESTAMP
);

-- Внешние ключи на адреса для привязки к ПВЗ (ПВЗ отождествлён с адресом)
DO $$ BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.table_constraints 
    WHERE constraint_name = 'fk_orders_pickup_address' AND table_name = 'orders'
  ) THEN
    ALTER TABLE orders ADD CONSTRAINT fk_orders_pickup_address FOREIGN KEY (pickup_address_id) REFERENCES addresses(id);
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.table_constraints 
    WHERE constraint_name = 'fk_order_lines_pickup_address' AND table_name = 'order_lines'
  ) THEN
    ALTER TABLE order_lines ADD CONSTRAINT fk_order_lines_pickup_address FOREIGN KEY (pickup_address_id) REFERENCES addresses(id);
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.table_constraints 
    WHERE constraint_name = 'fk_pickup_events_address' AND table_name = 'pickup_events'
  ) THEN
    ALTER TABLE pickup_events ADD CONSTRAINT fk_pickup_events_address FOREIGN KEY (pickup_address_id) REFERENCES addresses(id);
  END IF;
END $$;
