-- Down migration for 20261201_01_cash_audits.sql
drop policy if exists owner_only on cash_audits;
drop index if exists idx_cash_audits_user;
drop index if exists idx_cash_audits_tanggal;
drop table if exists cash_audits;
