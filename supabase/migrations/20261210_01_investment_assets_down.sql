-- =====================================================================
-- Down Migration: Investment Assets per Product (Tahap 2 + Poin T)
-- Created: 2026-12-10
-- =====================================================================

alter table asset_valuations
  drop constraint if exists asset_valuations_account_id_date_key;

drop index if exists idx_accounts_user_asset_key;

alter table accounts
  drop column if exists unit,
  drop column if exists quantity,
  drop column if exists platform,
  drop column if exists subtype,
  drop column if exists asset_key;

alter table accounts drop constraint if exists accounts_kind_check;
alter table accounts add constraint accounts_kind_check
  check (kind in ('cash','bank','ewallet'));
