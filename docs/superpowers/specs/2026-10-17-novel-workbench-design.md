# 设计文档：作家助手式小说创作工作台

- 日期：2026-10-17
- 项目：`D:\bishe\write`（Flutter 桌面端 · 智能写作助手）
- 状态：待用户审阅 → 转实现计划

---

## 1. 背景与目标

现有软件已能"建文稿 → 编辑 → AI 辅助"，但写作体验是**单篇文稿**模型，不符合小说的创作习惯：

1. 文稿按"一篇"管理，没有"一本书 → 卷 → 章"的结构。
2. 编辑器没有章节概念，`第一章 / 章节名 / 正文` 的分层。
3. 设定（人物/世界观/大纲）只有全局资料库，无法归属到某本书。
4. **数据安全隐患**：`AppDatabase._onUpgrade` 在版本号变化时 `DROP` 全部表；重新注册会生成新 UUID 导致旧文稿"看不见"。
5. AI 不知道"当前章节"和"本书设定"，续写/润色只看选中片段。

**目标**：模仿「作家助手」，做出 `书架 → 创建小说（可跳过的设定向导）→ 小说工作台（章节栏 + 编辑器）` 的完整小说创作流程，并修掉数据安全隐患。

## 2. 范围

### 做（用户已确认 9 项）
1. 章节管理：新增/重命名/删除/复制/移动到卷/合并/拖拽排序
2. 字数与进度：每章字数、全书进度条、每日目标 + 达成提醒
3. 章节状态标记：草稿 / 已完稿 / 已发布
4. AI 生成全书大纲 + 按大纲写本章
5. AI 设定一致性检查
6. 专注模式
7. 灵感速记
8. 版本历史与回滚
9. 阅读模式

### 不做（用户明确未选）
- 「AI 续写本章」独立功能（改为把章节上下文接入**现有**续写/润色，见 §13）
- 导出成书（TXT/MD/Word/PDF）—— 本期不做

### 保持不变
- 双入口：「＋新建小说」走向导；「＋新建文稿」走老的 `/editor`
- 全局「设定资料库」「AI 助手」「码字日历」「设置」页面保留
- 现有 AI 11 个动作、流式输出、Edge Function 中转、自建账号体系

## 3. 数据模型

**方针：复用现有表，只加列，不重写。** 数据概念映射：

| 概念 | 落地 |
|---|---|
| 一本小说 | `documents`（`doc_type='novel'`, `structure='chaptered'`） |
| 卷 | `volumes`（默认单卷，可加） |
| 章节 | `chapters` |
| 本章正文 | `chapters.content` |
| 章节状态 | `chapters.status`（**新增**） |
| 书内设定 / 大纲 / 灵感 | `library_entries` + `library_entries.document_id`（**新增**，NULL=全局） |
| 每日目标 | `documents.daily_goal`（**新增**） |
| 版本历史 | `document_versions`（已有 `chapter_id`，补按章筛选） |

### 3.1 本地 SQLite（`write.db`，`dbVersion: 4 → 5`）

```sql
ALTER TABLE chapters         ADD COLUMN status TEXT NOT NULL DEFAULT 'draft';
ALTER TABLE library_entries  ADD COLUMN document_id INTEGER;
ALTER TABLE documents        ADD COLUMN daily_goal INTEGER NOT NULL DEFAULT 0;
CREATE INDEX IF NOT EXISTS idx_library_document ON library_entries (document_id);
```

**必须修掉的 bug**：`_onUpgrade` 从"DROP 全部表"改为**增量迁移**（保留 `users` 与所有业务数据）。迁移按版本号逐级执行，`onCreate` 建立最终结构。

### 3.2 云端 Supabase（用户需执行一次 SQL）

```sql
alter table public.chapters        add column if not exists status text not null default 'draft';
alter table public.library_entries add column if not exists document_id uuid;
alter table public.documents       add column if not exists daily_goal integer not null default 0;
create index if not exists idx_library_document on public.library_entries(document_id);
```

**不改表结构、不删数据、不改 RLS**（RLS 已实测关闭）。

### 3.3 同步（`sync_service.dart`）

- `pushAll` / `pullAll` 的字段映射补上 `chapters.status`、`library_entries.document_id`、`documents.daily_goal`。
- 现有 push/pull 策略（pull 后 push、只增不删）不变。
- `document_versions` 已在同步列表内。

### 3.4 老数据迁移

现有文稿「我知道」（`novel` / `flat` / 156 字）自动转成**单章小说**：
- `structure` 改为 `chaptered`
- 创建一条 `chapters` 记录，`title='正文'`，`content` 原样搬入，`word_count` 保持
- 原 `documents.content` 清空（内容已搬进章节），**一字不丢**
- 迁移在 `onUpgrade` 中完成，仅对 `structure='flat' AND doc_type='novel'` 且无章节的文档执行

## 4. 页面与导航

### 4.1 我的文稿 → 书架（改造 `document_list_page.dart`）

- 卡片网格：封面 / 书名 / 题材标签 / 进度条（`当前字数 / target_words`）/ 章节数 / 最后编辑时间 / 状态徽标（连载·完结）
- 顶部：筛选（全部·小说·随笔·收藏·回收站）+ 搜索 + **「＋新建小说」「＋新建文稿」**
- 点击小说卡 → `/novel/:id`；点击普通文稿 → `/editor`

### 4.2 小说写作工作台 `/novel/:id`（新页面）

进入后**收起全局侧栏**，顶部留 `← 返回书架`。两栏布局：

```
┌──────────────┬─────────────────────────────────────┐
│ 书名 12.4万字 │  第一章            [保存中…] [AI▾]  │
│ ▓▓▓▓░ 62%    │  [ 初入宗门            ]            │
│ ▾ 第一卷      │                                     │
│   第一章 ●   │  正文区（原编辑器能力）              │
│   第二章 ●   │                                     │
│ + 新建章节    │                                     │
│ + 新建卷      │                                     │
└──────────────┴─────────────────────────────────────┘
```

- 左栏（可折叠，宽 ~240）：书籍信息头 + 卷/章树 + 底部「＋新建章节 / ＋新建卷」
- 右栏：编辑器（第一行自动编号 `第一章`、第二行章节名输入框、下方正文）
- 顶部工具条：保存状态 · **AI 菜单** · 专注模式 · 阅读模式 · 版本历史 · **本书设定**抽屉

### 4.3 路由

新增 `GoRoute('/novel/create')`（向导）与 `GoRoute('/novel/:id')`（工作台）。
- 注意：`/novel/create` **必须声明在 `/novel/:id` 之前**，否则会被 `:id` 抢先匹配成 id=`create`。
- `/editor` 保留（普通文稿）。
- 进入 `/novel/:id` 时**隐藏全局侧栏**：把 `/novel/:id` 与 `/novel/create` 移出 `ShellRoute`，页面内自带 `← 返回书架`。

## 5. 创建小说向导 `/novel/create`

4 步，**除书名外全部可跳过**，任意一步都能直接「开始写」：

1. **基本信息**：书名（空 → 「未命名小说」）、题材、连载状态、目标字数、标签
2. **人物**：主角/反派/配角（姓名、身份、性格、外貌）；可「✨ AI 帮我生成」；可引用全局资料库
3. **世界观 & 大纲**：时代背景、势力体系、主线梗概、故事大纲；可「✨ AI 生成全书大纲」
4. **开始写**：自动创建「第一卷 + 第一章」并进入工作台

每步写入：① 基本信息 → `documents`；② 人物 → `library_entries(document_id=本书, type='character')`；③ 世界观 → `type='world'`，大纲 → `type='outline'`。

## 6. 编辑器（`document_editor_page.dart` 改造/抽出）

- 第一行：`第一章` —— 由章节 `sort_order` **自动生成**，点击可改（`楔子`/`序章`/手动跳号）
- 第二行：章节名输入框（对应 `chapters.title`）
- 下方：正文（`chapters.content`），保留自动保存、字数、Markdown、AI 菜单
- 自动保存：防抖 1.5s 写 `chapters`，触发 `SyncService` 推送

## 7. 章节管理

- 左栏列表：拖拽排序（写回 `sort_order`）、右键菜单（重命名/复制/移动到卷/删除）
- 合并章节：选中相邻两章 → 内容与字数合并到前一章，后一章删除（删除走软删或直接删）
- 章节序号随 `sort_order` 自动重排
- 「＋新建卷」把当前章节之后的章节归入新卷；默认单卷不显示卷头

## 8. 字数与进度

- 左栏顶部：`当前总字数 / target_words` + 进度条
- 每章字数实时更新（`chapters.word_count`）
- 每日目标：`documents.daily_goal`（0 = 不设）；码字日历页显示**今日进度环**、连续打卡天数（现有 `_streak` 逻辑复用）
- 达成提醒：写满当日目标时 `SnackBar` 提示（当日只提示一次）

## 9. 章节状态

- 取值：`draft`（草稿）/ `done`（已完稿）/ `published`（已发布）
- 左栏章节项右侧小圆点 + 右键可切换
- 书架/工作台可按状态筛选

## 10. 本书设定 & 全局资料库

- 工作台右侧抽屉「本书设定」：人物 / 世界观 / 大纲 / 灵感 四个分区
- 条目 = `library_entries`，`document_id = 本书 id`
- **引用全局库**：从 `document_id IS NULL` 的条目复制一份进本书（或建立引用；本期采用**复制**，避免引用一致性复杂度）
- 全局「设定资料库」页：条目卡片加「引用到某本书」按钮

## 11. 灵感速记

- 入口：工作台底部 / 侧栏快捷入口
- 存为 `library_entries(type='inspiration')`；不选书则 `document_id = NULL`（全局速记）
- 每条操作：一键「插入到当前正文光标处」或「转为新章节」

## 12. 版本历史与回滚

- 已有 `document_versions`（按章快照）：`chapter_id`、`content`、`word_count`、`reason`
- 生成时机：手动「存快照」；切换章节/关闭编辑时自动存一次（可配置，默认自动）
- UI：`/novel/:id` 顶部「版本历史」→ 按章筛选的时间线 + 内容预览 + **一键回滚**（回滚前把当前内容再存一份快照）

## 13. AI 能力

### 13.1 生成全书大纲
- 输入：书名 + 题材 + 简介
- 输出：结构化 `[{volumeIndex, chapters:[{no, title, brief}]}]`，存 `library_entries(type='outline', fields jsonb)`
- 展示可编辑，可单章「按此纲要写」

### 13.2 按大纲写本章
- 取：本章纲要 + 上一章结尾（~500 字）+ 本书人物/世界观（超 ~3000 字先压缩为「名字 + 一句话」）
- 流式写入当前章节正文，默认**追加**（可选覆盖）

### 13.3 设定一致性检查
- 取：全书章节正文（每章前 800 字）+ 人物名册
- 输出：问题卡片 `[章节 · 原文片段 · 问题 · 建议]`，点击跳转到对应章节定位
- 只提示，不自动修改

### 13.4 改造现有续写/润色
- `ai_service.dart` 增加「按书组装上下文」方法（system + 本书设定 + 当前章节 + 前文摘要 + 指令）
- 编辑器 AI 菜单动作自动带上下文，而非只看选中片段

### 13.5 Edge Function
`supabase/functions/ai/index.ts` 增加 `action`：`outline_book` / `write_by_outline` / `consistency`，客户端直连与中转两条路径同步支持。

## 14. 持久化与数据安全（修复项）

| 问题 | 修复 |
|---|---|
| `_onUpgrade` DROP 全部表 | 改增量迁移，保留 `users` 与业务数据 |
| 重注册产生新 UUID → 旧文稿不可见 | 检测到本机已有其它 `user_id` 的本地文稿时，注册后弹窗询问是否**把它们迁移到新账号**（`UPDATE ... SET user_id=?`），避免数据孤立 |
| 本地库健康但用户以为丢数据 | 书架显示实际条数与上次同步时间 |

**实测基线（2026-10-17）**：`write.db` v4，`users`=1（`0f6c568e-…`），`documents`=1（「我知道」，uuid/user_id 齐全），`uuid` 缺失数全 0；云端 9 表齐全、`user_id` 全 `text`、RLS 已关、写入探针通过。

## 15. 需用户执行的操作

1. 在 Supabase SQL Editor 运行 §3.2 的 `ALTER TABLE` 脚本（我提供完整文件）
2. 硅基流动账户充值（当前 AI 报 402 余额不足）

## 16. 验收标准

- `flutter analyze` 无问题；`flutter test` 全绿（新增：迁移测试、章节排序/字数、大纲 JSON 解析）
- 新建小说（全跳过）→ 工作台 → 写正文 → 退出软件 → 重开：**内容、章节、设定均还在**
- 旧文稿「我知道」内容迁移后一字不差
- AI 生成大纲、按大纲写、一致性检查三条链路在填了 Key 的情况下可用
- 同步：本地新建章节 → 云端 `chapters` 出现对应行

## 17. 分期计划

| 期 | 内容 |
|---|---|
| **一（基础重构）** | §3 数据模型与迁移、§4 书架与工作台、§5 向导、§6 编辑器、§7 章节管理、§10 设定归属、SQL 脚本 |
| **二（写作增强）** | §8 字数与进度、§9 章节状态、§11 灵感速记、§12 版本历史与回滚 |
| **三（AI）** | §13 三个新能力 + 上下文改造 |
| **四（体验）** | §14 专注模式与阅读模式 |

> 说明：专注模式、阅读模式在 §2 列为"做"，但排在第四期实现。
