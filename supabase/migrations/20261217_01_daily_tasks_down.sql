-- =====================================================================
-- Down Migration: Tahap 6 — Daily Task & Planner
-- Created: 2026-12-17
-- =====================================================================

drop policy if exists owner_only on task_subitems;
drop policy if exists owner_only on task_completions;
drop policy if exists owner_only on tasks;

drop table if exists task_subitems;
drop table if exists task_completions;
drop table if exists tasks;
