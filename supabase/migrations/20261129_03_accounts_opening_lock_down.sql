-- Down migration: 20261129_03_accounts_opening_lock.sql
alter table accounts drop column if exists opening_locked_at;
alter table accounts drop column if exists opening_date;
