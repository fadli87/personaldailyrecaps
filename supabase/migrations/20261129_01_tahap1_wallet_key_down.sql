-- Down migration: 20261129_01_tahap1_wallet_key.sql
drop index if exists idx_accounts_user_wallet_key;
alter table accounts drop column if exists wallet_key;
