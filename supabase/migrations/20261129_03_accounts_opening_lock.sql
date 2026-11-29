-- =====================================================================
-- Migration: Add opening_date and opening_locked_at to accounts
-- Created: 2026-11-29
-- =====================================================================

alter table accounts add column if not exists opening_date date default current_date;
alter table accounts add column if not exists opening_locked_at timestamptz;
