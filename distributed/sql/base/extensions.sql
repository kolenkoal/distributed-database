-- Общие расширения
CREATE EXTENSION IF NOT EXISTS pgcrypto;      -- gen_random_uuid()
CREATE EXTENSION IF NOT EXISTS postgres_fdw;  -- FDW (используется в распределённом сценарии)
