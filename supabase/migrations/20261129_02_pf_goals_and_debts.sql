-- =====================================================================
-- Migration: Add Net Worth Assets, Valuations, Categories, Goals, and Debts
-- Created: 2026-11-29
-- =====================================================================

-- 1. Valuasi Aset (untuk emas, investasi, properti, dsb.)
create table if not exists asset_valuations (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  account_id uuid not null references accounts(id) on delete cascade,
  date date not null default current_date,
  value bigint not null default 0,
  quantity numeric(14,4),
  unit_price bigint,
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

-- 2. Target (Goals)
create table if not exists goals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null,
  type text not null check (type in ('savings','debt_payoff','emergency_fund','custom')),
  target_amount bigint,
  target_months int,
  target_quantity numeric(14,4),
  start_amount bigint not null default 0,
  start_date date not null default current_date,
  target_date date,
  icon text,
  color text,
  show_on_home boolean not null default false,
  status text not null default 'active' check (status in ('active','paused','achieved','archived')),
  achieved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists goal_accounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  goal_id uuid not null references goals(id) on delete cascade,
  account_id uuid not null references accounts(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (goal_id, account_id)
);

create table if not exists goal_milestones (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  goal_id uuid not null references goals(id) on delete cascade,
  percent int not null check (percent in (25, 50, 75, 100)),
  achieved_at timestamptz not null default now(),
  unique (goal_id, percent)
);

-- 3. Debts (Dashboard Hutang)
create table if not exists debts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null,
  kind text not null check (kind in ('cicilan','pinjol','paylater','kartu_kredit','hutang_orang','lainnya')),
  creditor text,
  total_owed bigint not null check (total_owed >= 0),
  installment_amount bigint,
  tenor_months int,
  due_day int check (due_day between 1 and 31),
  interest_note text,
  start_date date not null default current_date,
  status text not null default 'active' check (status in ('active','paid','paused')),
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists debt_entries (
  id uuid primary key default gen_random_uuid(),
  debt_id uuid not null references debts(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  entry_type text not null check (entry_type in ('charge','payment','adjustment')),
  amount bigint not null,
  direction smallint not null default 1 check (direction in (1,-1)),
  entry_date date not null default current_date,
  transaction_id uuid references transactions(id) on delete set null,
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

-- RLS
alter table asset_valuations enable row level security;
alter table goals enable row level security;
alter table goal_accounts enable row level security;
alter table goal_milestones enable row level security;
alter table debts enable row level security;
alter table debt_entries enable row level security;

drop policy if exists owner_only on asset_valuations;
create policy owner_only on asset_valuations for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

drop policy if exists owner_only on goals;
create policy owner_only on goals for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

drop policy if exists owner_only on goal_accounts;
create policy owner_only on goal_accounts for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

drop policy if exists owner_only on goal_milestones;
create policy owner_only on goal_milestones for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

drop policy if exists owner_only on debts;
create policy owner_only on debts for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

drop policy if exists owner_only on debt_entries;
create policy owner_only on debt_entries for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
