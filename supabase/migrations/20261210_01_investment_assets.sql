-- =====================================================================
-- Migration: Investment Assets per Product (Tahap 2 + Poin T)
-- Created: 2026-12-10
-- Additive-only. Does NOT modify or delete existing rows.
-- WAJIB: Cadangkan database & minta persetujuan pemilik sebelum dijalankan.
-- =====================================================================

-- 1. Izinkan kind 'aset' dan 'investasi' pada tabel accounts
alter table accounts drop constraint if exists accounts_kind_check;
alter table accounts add constraint accounts_kind_check
  check (kind in ('cash','bank','ewallet','aset','investasi'));

-- 2. Tambah kolom identitas & metadata produk investasi (semua nullable)
alter table accounts
  add column if not exists asset_key text,
  add column if not exists subtype text,
  add column if not exists platform text,
  add column if not exists quantity numeric(14,4),
  add column if not exists unit text;

create unique index if not exists idx_accounts_user_asset_key
  on accounts(user_id, asset_key)
  where asset_key is not null and deleted_at is null;

-- 3. Pastikan valuasi aset per (account_id, date) unik agar upsert onConflict aman
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'asset_valuations_account_id_date_key'
  ) then
    alter table asset_valuations
      add constraint asset_valuations_account_id_date_key unique (account_id, date);
  end if;
end $$;
