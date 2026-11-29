-- Down migration: 20261129_04_transactions_source.sql
drop index if exists idx_transactions_source;
alter table transactions drop column if exists source_id;
alter table transactions drop column if exists source_type;
