# Распределенная БД интернет‑магазина (CENTER ↔ PVZ) — демо без UI

Проект реализует распределенную БД PostgreSQL для интернет‑магазина, разделенную на два узла:
- CENTER (мастер): владеет каталогом и заказами до передачи; применяет события ПВЗ и финализирует заказы.
- PVZ (пункт выдачи): получает каталог и только «свои» заказы; публикует события пункта выдачи (выдан/отменен).

В репозитории — полная схема SQL, сид‑данные, триггеры, настройка логической репликации (в скрипте) и end‑to‑end демо со строгими правилами редактирования по стадиям жизненного цикла.

## Особенности
- Модель с `pickup_address_id` — связь заказов/строк с адресом пункта выдачи (таблица `addresses`).
- Логическая репликация (PostgreSQL 16):
  - CENTER → PVZ: каталог + заказы с row‑filter по `pickup_address_id`, и общие справочники (`users`, `addresses`, и др.).
  - PVZ → CENTER: `pickup_events` обратно на Центр.
- Строгие гварды по стадиям (триггеры):
  - До READY_FOR_PICKUP редактирует только Центр; ПВЗ управляет через события; HANDED_OUT — неизменяем; после возврата правит только Центр.
- One‑click демо: `scripts/run_demo.sh`.

## Роли
- Оператор Центра: оформляет/оплачивает, передает в ПВЗ, применяет события, смотрит отчеты.
- Сотрудник ПВЗ: видит только READY_FOR_PICKUP, пишет события (выдан/отменен).
- DBA: поднимает контейнеры, инициализирует схемы/сиды/миграции, настраивает публикации/подписки, диагностирует.

## Модель данных (кратко)
- Каталог: `product_categories` (иерархия), `products`, `product_items`, `variations`, `variation_options`, `product_configurations`.
- Заказы: `orders`, `order_lines`, `order_statuses`, `shipping_methods`, `payment_types`, `payment_methods`.
- Адреса: `addresses`, `address_types`, `liquidation_reasons`.
- ПВЗ: `pickup_address_id` в `orders` и `order_lines`; события — `pickup_events(pickup_address_id, order_id, event_type, payload, processed, processed_at)`.
- Логи: `orders_log`, `audit_log`, `orders_cleanup_log`.
- Представления: `v_pickup_inbox` — ожидающие выдачи.

## Триггеры и процедура (важное)
- `order_lines` наследуют `pickup_address_id` из заказа.
- Гвард заказов: блокирует правки в READY_FOR_PICKUP (кроме процессора событий), запрещает в HANDED_OUT, требует правки только на Центре в ранних/возвращенных статусах. Используются `app.node_id` / `application_name` и GUC `app.allow_pickup_event`.
- Гвард строк заказа: запрет правок в READY_FOR_PICKUP/HANDED_OUT; в остальных — правки только на Центре.
- `process_pickup_events(limit)`: применяет события (выдан/отмена), помечает их обработанными.

## Структура репозитория
- `distributed/sql/base/`
  - `extensions.sql` — расширения (pgcrypto, postgres_fdw)
  - `schema.sql` — ядро схемы (включая pickup)
  - `seed_full.sql`, `seed_bulk.sql` — эталонные справочники + демо‑данные
  - `triggers.sql` — гварды жизненного цикла, логи, процессор событий
- `distributed/sql/`
  - `init_schema.sql` — подключает базовые файлы (extensions/schema/triggers)
  - `seed_data.sql` — подключает seed_full/seed_bulk
  - `migrate_to_pickup_flow.sql` — вспомогательные миграции под сценарий ПВЗ
  - `views.sql` — представления (включая `v_pickup_inbox`)
  - `demo/cart_to_paid.sql` — создание «корзины» (DRAFT) и оплата (PAID)
- `scripts/run_demo.sh` — автоматизация полного сценария

## Быстрый старт (авто‑демо)
Требования: Docker + Docker Compose; свободны порты 5432 (CENTER) и 5433 (PVZ1).

- Запуск: `bash scripts/run_demo.sh`
- Скрипт делает:
  1) Полный reset и старт контейнеров (CENTER + PVZ)
  2) Инициализацию схем/сидов/миграций на CENTER и PVZ
  3) Настройку публикаций/подписок с фильтром по `pickup_address_id`
  4) Создание заказа из корзины (PAID) на Центре, перевод в READY_FOR_PICKUP
  5) Проверку: Центр не может править после передачи (ожидаем отказ триггера)
  6) Вставку события отмены на ПВЗ и применение на Центре
  7) Проверку: финальный статус `RETURNED_TO_WAREHOUSE`, ПВЗ не может править после возврата
- Ожидаемый итог: `SUCCESS: Scenario completed.`

Примечания:
- Скрипт ждет догонки справочников (addresses/users) и появления заказа на ПВЗ.
- Для повторных прогонов можно убрать полный reset (ускорит выполнение).

## Ручной сценарий (psql)
1) `docker compose up -d`
2) CENTER: `init_schema.sql`, `seed_data.sql`, `migrate_to_pickup_flow.sql`, `views.sql`
3) PVZ: `init_schema.sql`, `migrate_to_pickup_flow.sql`
4) Публикации/подписки (аналог DO‑блоков из скрипта):
   - `pub_catalog`, `pub_orders_pvz1` (row‑filter по `pickup_address_id`)
   - `pub_shared_refs` (общие справочники)
   - `pub_pvz_events` на ПВЗ; Центр подписывается на нее
5) Создать заказ: `distributed/sql/demo/cart_to_paid.sql`
6) CENTER: `UPDATE orders SET order_status_id=… READY_FOR_PICKUP` → попытка правки (ожидаемый отказ)
7) PVZ: `INSERT INTO pickup_events … CANCELLED_BY_CUSTOMER`
8) CENTER: `SELECT process_pickup_events();` → проверить `RETURNED_TO_WAREHOUSE`
9) PVZ: попытка правки (ожидаемый отказ)

## Диагностика
- Лаг подписок: `SELECT subname, received_lsn, latest_end_lsn, latest_end_time FROM pg_stat_subscription;`
- Ошибки FK при событиях: проверьте наличие адреса ПВЗ на ПВЗ (репликация shared refs).
- Неожиданные отказы правок: проверьте `app.node_id`/`application_name`; процессор событий сам выставляет `app.allow_pickup_event`.

## Примечания
Проект предназначен для демонстрации/обучения. UI отсутствует; взаимодействие через SQL и скрипт демо.
