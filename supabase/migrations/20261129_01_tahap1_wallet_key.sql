-- =====================================================================
-- Migration: Add wallet_key to accounts
-- Created: 2026-11-29
-- =====================================================================

alter table accounts add column if not exists wallet_key text;

create unique index if not exists idx_accounts_user_wallet_key 
on accounts (user_id, wallet_key) 
where wallet_key is not null and deleted_at is null;
