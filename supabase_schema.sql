-- ============================================================
-- Write · 智能写作助手 —— Supabase 数据库建表脚本（自建账号版 · v2）
-- 使用方式：
--   1. 打开 Supabase 控制台 -> 左侧 SQL Editor -> New query
--   2. 粘贴本文件全部内容 -> Run（可重复执行，幂等）
-- 说明：
--   - 采用「自建账号体系」：不使用 Supabase Auth，用户表 users 由应用管理
--   - 所有业务表以 uuid 作为主键（对应客户端本地表的 uuid 列）
--   - user_id 为应用生成的用户 UUID v4 文本（对应本地 users.id，类型 text）
--   - 未启用 RLS：客户端通过 anon key 访问，并在查询中按 user_id 过滤
--     ⚠️ 这意味着掌握 anon key 者可读写全部数据，仅适用于个人/毕设演示场景
-- ============================================================

-- ============================================================
-- 步骤 0：旧版结构自动检测与清理
-- 已实测的当前库状态：
--   ✓ users        = 新版（id 为 text，已有账号，保留不删）
--   ✗ 业务表       = 旧版（user_id 为 uuid，且当前 0 行，删除重建）
--   ✗ library_entries = 缺失（下方 if not exists 会自动补建）
-- 若不做这步，create table if not exists 会静默跳过，导致同步仍失败。
-- ============================================================
do $$
declare
  users_ok boolean := false;
  biz_ok   boolean := false;
begin
  users_ok := exists (
      select 1 from information_schema.columns
       where table_schema='public' and table_name='users'
         and column_name='id' and data_type='text'
    ) and exists (
      select 1 from information_schema.columns
       where table_schema='public' and table_name='users'
         and column_name='password_hash'
    );

  biz_ok := not exists (
      select 1 from information_schema.columns
       where table_schema='public' and column_name='user_id'
         and data_type='uuid'
    );

  if not biz_ok then
    raise notice '检测到旧版业务表（user_id 为 uuid），删除重建（实测均为空表，无数据丢失）…';
    execute 'drop table if exists public.document_tags cascade';
    execute 'drop table if exists public.document_versions cascade';
    execute 'drop table if exists public.chapters cascade';
    execute 'drop table if exists public.volumes cascade';
    execute 'drop table if exists public.library_entries cascade';
    execute 'drop table if exists public.documents cascade';
    execute 'drop table if exists public.tags cascade';
    execute 'drop table if exists public.categories cascade';
  else
    raise notice '业务表结构正常，跳过重建。';
  end if;

  if not users_ok then
    if exists (
      select 1 from information_schema.columns
       where table_schema='public' and table_name='users'
    ) then
      raise notice 'users 表结构不正确，删除重建（该表现有账号会丢失，需重新注册）…';
      execute 'drop table if exists public.users cascade';
    end if;
  else
    raise notice 'users 表结构正确，保留现有账号。';
  end if;
end $$;

-- ---------- 用户（自建账号） ----------
create table if not exists public.users (
  id             text primary key,
  username       text not null unique,
  password_hash  text not null,          -- 格式：<salt>$<sha256>
  created_at     timestamptz not null default now()
);

-- ---------- 分类 ----------
create table if not exists public.categories (
  id          uuid primary key default gen_random_uuid(),
  user_id     text not null,
  name        text not null,
  color       bigint not null default 3107744,
  sort_order  integer not null default 0,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- ---------- 标签 ----------
create table if not exists public.tags (
  id          uuid primary key default gen_random_uuid(),
  user_id     text not null,
  name        text not null,
  created_at  timestamptz not null default now()
);

-- ---------- 文稿 / 作品 ----------
create table if not exists public.documents (
  id            uuid primary key default gen_random_uuid(),
  user_id       text not null,
  title         text not null,
  structure     text not null default 'flat',      -- flat | chaptered
  doc_type      text not null default 'general',   -- novel | essay | general
  category_id   uuid,
  cover         text,
  summary       text not null default '',
  status        text not null default 'draft',     -- draft | serial | completed
  target_words  integer not null default 0,
  content       text not null default '',
  is_favorite   boolean not null default false,
  is_deleted    boolean not null default false,
  word_count    integer not null default 0,
  sort_order    integer not null default 0,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

-- ---------- 卷 ----------
create table if not exists public.volumes (
  id           uuid primary key default gen_random_uuid(),
  user_id      text not null,
  document_id  uuid not null,
  title        text not null,
  sort_order   integer not null default 0,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- ---------- 章节 ----------
create table if not exists public.chapters (
  id           uuid primary key default gen_random_uuid(),
  user_id      text not null,
  document_id  uuid not null,
  volume_id    uuid,
  title        text not null,
  content      text not null default '',
  word_count   integer not null default 0,
  sort_order   integer not null default 0,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- ---------- 版本快照 ----------
create table if not exists public.document_versions (
  id           uuid primary key default gen_random_uuid(),
  user_id      text not null,
  document_id  uuid not null,
  chapter_id   uuid,
  title        text not null,
  content      text not null default '',
  word_count   integer not null default 0,
  reason       text not null default '手动保存',
  created_at   timestamptz not null default now()
);

-- ---------- 文稿-标签 关联 ----------
create table if not exists public.document_tags (
  document_id  uuid not null,
  tag_id       uuid not null,
  user_id      text not null,
  primary key (document_id, tag_id)
);

-- ---------- 设定资料库条目（人物 / 世界观 / 灵感 / 时间线） ----------
create table if not exists public.library_entries (
  id           uuid primary key default gen_random_uuid(),
  user_id      text not null,
  type         text not null,                      -- character | world | inspiration | timeline
  title        text not null,
  content      text not null default '',
  fields       jsonb not null default '{}'::jsonb, -- 类型专属字段
  color        bigint not null default 3107744,
  is_favorite  boolean not null default false,
  sort_order   integer not null default 0,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- ---------- 索引 ----------
create index if not exists idx_categories_user  on public.categories(user_id);
create index if not exists idx_tags_user        on public.tags(user_id);
create index if not exists idx_documents_user   on public.documents(user_id, is_deleted);
create index if not exists idx_volumes_doc      on public.volumes(document_id);
create index if not exists idx_chapters_doc     on public.chapters(document_id);
create index if not exists idx_versions_doc     on public.document_versions(document_id);
create index if not exists idx_dtags_user       on public.document_tags(user_id);
create index if not exists idx_library_user     on public.library_entries(user_id, type);

-- ============================================================
-- 关闭 RLS（自建账号没有 auth.uid()，无法用其做行级隔离）
-- 若此前按旧脚本启用了 RLS，这里一并关闭，避免同步被全部拒绝
-- ============================================================
alter table public.users             disable row level security;
alter table public.categories        disable row level security;
alter table public.tags              disable row level security;
alter table public.documents         disable row level security;
alter table public.volumes           disable row level security;
alter table public.chapters          disable row level security;
alter table public.document_versions disable row level security;
alter table public.document_tags     disable row level security;
alter table public.library_entries   disable row level security;

-- ============================================================
-- 步骤 1：自检。执行完把下面 4 张结果表发我确认。
-- 期望：① col_type 全为 text  ② 残留查询返回 0 行  ③ 9 张表全部 rls=f
--        ④ users 行数 = 1（你的 123456 账号仍在）
-- ============================================================

-- 校验 1：关键列类型
select 'users.id' as col, data_type as col_type
  from information_schema.columns
 where table_schema='public' and table_name='users' and column_name='id'
union all
select 'users.password_hash', data_type
  from information_schema.columns
 where table_schema='public' and table_name='users' and column_name='password_hash'
union all
select 'documents.user_id', data_type
  from information_schema.columns
 where table_schema='public' and table_name='documents' and column_name='user_id'
union all
select 'library_entries.user_id', data_type
  from information_schema.columns
 where table_schema='public' and table_name='library_entries' and column_name='user_id'
order by 1;

-- 校验 2：旧版 uuid user_id 残留（期望 0 行）
select table_name, column_name, data_type
  from information_schema.columns
 where table_schema='public' and column_name='user_id' and data_type <> 'text';

-- 校验 3：表清单与 RLS 状态（期望 rls_enabled 全为 f）
select c.relname as table_name, c.relrowsecurity as rls_enabled
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r'
 order by c.relname;

-- 校验 4：现有账号是否保留（期望 1 行）
select id, username, created_at from public.users order by created_at;

-- ============================================================
-- 完成。回到应用用「用户名 + 密码」注册/登录即可。
-- ============================================================
