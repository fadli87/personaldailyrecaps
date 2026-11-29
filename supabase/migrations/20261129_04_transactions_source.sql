-- =====================================================================
-- Migration: Add source_type and source_id to transactions
-- Created: 2026-11-29
-- =====================================================================

alter table transactions add column if not exists source_type text;
alter table transactions add column if not exists source_id text;

create index if not exists idx_transactions_source on transactions(source_type, source_id)
where deleted_at is null;

-- Perbarui view v_account_balance agar memperhitungkan opening_date
create or replace view v_account_balance as
with mv as (
  select 
    t.account_id as acc,
    case t.kind when 'income' then t.amount else -t.amount end as delta
  from transactions t
  join accounts a on a.id = t.account_id
  where t.deleted_at is null 
    and t.status = 'cleared'
    and t.tanggal >= coalesce(a.opening_date, '1970-01-01'::date)
  union all
  select 
    t.to_account_id as acc,
    t.amount as delta
  from transactions t
  join accounts a on a.id = t.to_account_id
  where t.deleted_at is null 
    and t.status = 'cleared' 
    and t.kind = 'transfer'
    and t.tanggal >= coalesce(a.opening_date, '1970-01-01'::date)
)
select 
  a.id as account_id,
  a.name,
  a.kind,
  a.wallet_key,
  a.opening_balance,
  a.opening_date,
  a.opening_locked_at,
  a.opening_balance + coalesce(sum(mv.delta), 0) as balance
from accounts a
left join mv on mv.acc = a.id
where a.deleted_at is null
group by a.id;
