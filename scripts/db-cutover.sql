\set ON_ERROR_STOP on
-- Run on the promoted Cloud SQL database "orders" as postgres. Safe to run again.
-- Migrated objects belong to cloudsqlexternalsync, and users are not migrated.
GRANT cloudsqlexternalsync TO postgres;

SELECT 'CREATE ROLE shopapp LOGIN' WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'shopapp') \gexec
ALTER ROLE shopapp WITH LOGIN PASSWORD :'apppw';

GRANT CONNECT ON DATABASE orders TO shopapp;
GRANT USAGE ON SCHEMA public TO shopapp;
GRANT SELECT ON public.products TO shopapp;
GRANT SELECT, INSERT ON public.orders TO shopapp;

-- Replication copies rows, not the next order number. Without this, new orders would reuse old numbers.
SELECT 'next order number follows ' || setval(pg_get_serial_sequence('public.orders', 'order_id'),
  (SELECT max(order_id) FROM public.orders));

SELECT 'products=' || count(*) FROM public.products;
SELECT 'orders=' || count(*) || ' last=' || max(order_id) FROM public.orders;
