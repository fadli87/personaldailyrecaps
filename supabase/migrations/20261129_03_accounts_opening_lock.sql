-- =====================================================================
-- Migration: Add opening_date and opening_locked_at to accounts
-- Created: 2026-11-29
-- =====================================================================

alter table accounts add column if not exists opening_date date default current_date;
alter table accounts add column if not exists opening_locked_at timestamptz;

-- Update v_account_balance to respect opening_date (Point G)
CREATE OR REPLACE VIEW v_account_balance WITH (security_invoker = true) AS
WITH mv AS (
  SELECT t.account_id AS acc, CASE t.kind WHEN 'income' THEN t.amount ELSE -t.amount END AS delta
    FROM transactions t
    JOIN accounts a ON a.id = t.account_id
    WHERE t.deleted_at IS NULL AND t.status = 'cleared'
      AND t.tanggal >= COALESCE(a.opening_date, '1970-01-01'::date)
  UNION ALL
  SELECT t.to_account_id AS acc, t.amount AS delta
    FROM transactions t
    JOIN accounts a ON a.id = t.to_account_id
    WHERE t.deleted_at IS NULL AND t.status = 'cleared' AND t.kind = 'transfer'
      AND t.tanggal >= COALESCE(a.opening_date, '1970-01-01'::date)
)
SELECT a.id AS account_id, a.user_id, a.name, a.kind, a.wallet_key, a.opening_balance,
       a.opening_date, a.opening_locked_at,
       a.opening_balance + COALESCE(SUM(mv.delta), 0) AS balance
FROM accounts a
LEFT JOIN mv ON mv.acc = a.id
WHERE a.deleted_at IS NULL
GROUP BY a.id, a.user_id, a.name, a.kind, a.wallet_key, a.opening_balance, a.opening_date, a.opening_locked_at;

