-- =====================================================================
-- Migration: Add cash_audits table for Audit Kas (pengganti Rekap Harian / petty cash)
-- Created: 2026-12-01
-- Additive-only. Does NOT touch daily_recap, daily_order, daily_extra, or petty_cash_item.
-- =====================================================================

create table if not exists cash_audits (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  tanggal date not null default current_date,
  physical_total bigint not null check (physical_total >= 0),
  ledger_total bigint not null,
  diff bigint not null,
  status text not null check (status in ('matched', 'adjusted')),
  transaction_id uuid references transactions(id) on delete set null,
  denominations_json text,
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index if not exists idx_cash_audits_tanggal on cash_audits(tanggal desc);
create index if not exists idx_cash_audits_user on cash_audits(user_id);

alter table cash_audits enable row level security;

drop policy if exists owner_only on cash_audits;
create policy owner_only on cash_audits for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
