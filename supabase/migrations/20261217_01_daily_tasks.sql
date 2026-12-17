-- =====================================================================
-- Migration: Tahap 6 — Daily Task & Planner (tasks, task_completions, task_subitems)
-- Created: 2026-12-17
-- Additive-only. Does NOT modify existing finance/vehicle tables or data.
-- WAJIB: Cadangkan database & minta persetujuan pemilik sebelum dijalankan.
-- =====================================================================

create table if not exists tasks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  title text not null,
  notes text,
  category text not null default 'Pribadi',
  priority smallint not null default 1 check (priority between 0 and 2),
  due_date date not null default current_date,
  due_time text,
  repeat_rule text,
  remind_before_min int,
  status text not null default 'open' check (status in ('open','done','cancelled')),
  completed_at timestamptz,
  linked_type text,
  linked_id uuid,
  sort_order int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index if not exists idx_tasks_due_date on tasks(due_date) where deleted_at is null;
create index if not exists idx_tasks_user on tasks(user_id);

create table if not exists task_completions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  task_id uuid not null references tasks(id) on delete cascade,
  tanggal date not null,
  completed_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  constraint task_completions_task_id_tanggal_key unique (task_id, tanggal)
);

create index if not exists idx_task_completions_task on task_completions(task_id, tanggal);

create table if not exists task_subitems (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  task_id uuid not null references tasks(id) on delete cascade,
  title text not null,
  done boolean not null default false,
  sort_order int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index if not exists idx_task_subitems_task on task_subitems(task_id);

alter table tasks enable row level security;
alter table task_completions enable row level security;
alter table task_subitems enable row level security;

drop policy if exists owner_only on tasks;
create policy owner_only on tasks for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists owner_only on task_completions;
create policy owner_only on task_completions for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists owner_only on task_subitems;
create policy owner_only on task_subitems for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
