-- ============================================================
-- Write v6：小说题材字段（与本地 dbVersion = 6 对应）
-- 在 Supabase SQL Editor 中执行一次即可；幂等，可重复运行。
-- 执行后，客户端上传/下载 documents 时才会带上 genre 列，
-- 否则 documents 同步会报「column documents.genre does not exist」。
-- ============================================================

alter table public.documents
  add column if not exists genre text not null default '';

-- 自检：应能看到 genre 行，type 为 text
select column_name, data_type, column_default
from information_schema.columns
where table_schema = 'public'
  and table_name = 'documents'
  and column_name = 'genre';
