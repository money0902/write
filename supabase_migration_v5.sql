-- ============================================================
-- Write · 小说工作台 升级脚本 v5
-- 日期：2026-10-17
-- 作用：只「加列 / 加索引」，不改表结构、不删数据、不动 RLS
-- 可重复执行（全部 if not exists）
-- 用法：Supabase 控制台 → SQL Editor → New query → 全选粘贴 → Run
-- ============================================================

-- 章节状态：draft（草稿）/ done（已完稿）/ published（已发布）
alter table public.chapters
  add column if not exists status text not null default 'draft';

-- 设定条目归属的书（NULL = 全局资料库条目）
alter table public.library_entries
  add column if not exists document_id uuid;

-- 每本书的每日码字目标（0 = 不设）
alter table public.documents
  add column if not exists daily_goal integer not null default 0;

-- 按书查询设定条目的索引
create index if not exists idx_library_document
  on public.library_entries(document_id);

-- ============================================================
-- 自检：执行后把结果发我。期望 3 行，col_type 分别为 text / uuid / integer
-- ============================================================
select 'chapters.status' as col, data_type as col_type
  from information_schema.columns
 where table_schema='public' and table_name='chapters' and column_name='status'
union all
select 'library_entries.document_id', data_type
  from information_schema.columns
 where table_schema='public' and table_name='library_entries' and column_name='document_id'
union all
select 'documents.daily_goal', data_type
  from information_schema.columns
 where table_schema='public' and table_name='documents' and column_name='daily_goal'
order by 1;
