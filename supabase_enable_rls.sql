-- ============================================================
-- Write · 开启全部业务表的 RLS（行级安全）
-- 背景：supabase_schema.sql 为演示方便关闭了 RLS；关闭状态下，
--       任何人拿到 publishable key 都能读写整库。本脚本把它全部锁上。
--
-- 用法：Supabase Dashboard → SQL Editor → New query → 粘贴 → Run
-- 影响：开启后客户端用 publishable key 无法读写任何表（没有策略 = 拒绝），
--       因此「云同步」「换设备的云端登录」会失效；本地写作、本地账号、
--       AI 调用不受影响。
-- 注意：以后不要直接重跑 supabase_schema.sql（它会把 RLS 再关掉）。
-- ============================================================

alter table public.users              enable row level security;
alter table public.categories         enable row level security;
alter table public.tags                enable row level security;
alter table public.documents          enable row level security;
alter table public.volumes            enable row level security;
alter table public.chapters           enable row level security;
alter table public.document_versions  enable row level security;
alter table public.document_tags      enable row level security;
alter table public.library_entries    enable row level security;

-- 自检：应返回 9 行，rls_enabled 全部为 t（true）
select relname as table_name, relrowsecurity as rls_enabled
  from pg_class
 where relnamespace = 'public'::regnamespace
   and relkind = 'r'
 order by relname;

-- 自检：应返回 0 行（没有任何策略 = 匿名 key 什么也做不了）
select schemaname, tablename, policyname
  from pg_policies
 where schemaname = 'public';
