# write · 智能写作助手

> 一个面向**长篇小说**与多文体写作的 Flutter 桌面应用：书架 → 小说工作台（卷 / 章 / 正文）→ AI 辅助创作 → 设定资料库，一站式完成从"有想法"到"写成书"的全过程。

个人毕业设计作品 · Windows 桌面端为主，同时保留 Android 工程。

<!-- 建议：把界面截图放到 docs/screenshots/ 后，用 ![](docs/screenshots/工作台.png) 这样的方式在这里展示 2~3 张图（书架 / 写作工作台 / AI 面板） -->

## 功能特性

### 写作工作台
- **书架与文稿**：按 `小说 / 文章 / 通用` 管理文稿，卡片式书架，支持收藏、分类、标签与排序
- **一本书 = 卷 + 章**：卷、章节的新增 / 重命名 / 删除 / 复制 / 合并 / 拖拽排序；每章可标 `草稿 / 已完稿 / 已发布`
- **字数与进度**：单章字数、全书进度条、每日码字目标；**码字统计**页查看写作日历
- **编辑器**：自动保存、查找替换、专注模式、阅读模式、灵感速记
- **版本历史**：保存章节快照，可回滚到任意历史版本
- **导出**：整本或单章导出为 TXT / Markdown / DOCX / PDF
- **全局搜索**：跨文稿搜索并定位到具体章节

### AI 助手（OpenAI 兼容接口，默认硅基流动）
- **基础动作**：续写、润色、扩写、缩写、总结提炼、改写风格、生成大纲、提取大纲、取名、赏析、自由对话
- **小说向增强**：生成全书大纲、按大纲写本章、设定一致性检查、角色卡 / 世界观卡 / 灵感卡
- **角色扮演**：以书中角色口吻对话
- **流式输出**：回答逐字出现，可中途停止
- **两种调用方式**：设置页填自己的 API Key 直连；或走 `supabase/functions/ai` 云端中转（Key 存服务端，不暴露给客户端）

### 设定资料库与创作工具
- **设定资料库**：人物 / 世界观 / 灵感 / 时间线，条目可关联到某一本书，也支持全局共用
- **创作工具**：人物关系图、时间线、大纲提取、取名器、线索追踪、白板

### 数据与同步
- **本地优先**：数据存本机 SQLite，断网也能写
- **云同步（可选）**：接入 Supabase 后按 `user_id` 双向同步，多设备可用
- **备份 / 恢复**：数据库一键备份到「文档/write备份」
- **主题**：浅色 / 深色

## 技术栈

| 层 | 选型 |
|---|---|
| 客户端 | Flutter / Dart 3（Windows 桌面、Android） |
| 状态管理 | provider |
| 路由 | go_router |
| 本地存储 | SQLite（sqflite / sqflite_common_ffi） |
| 云端 | Supabase（Postgres、Edge Function、supabase_flutter） |
| 大模型 | 硅基流动 SiliconFlow（DeepSeek / Qwen / GLM 等，OpenAI 兼容协议） |
| 其他 | http、crypto、pdf、archive、markdown_widget、intl、shared_preferences |

## 项目结构

```text
lib/
├── main.dart / app.dart        # 入口与 MaterialApp
├── routing/                    # go_router 路由表
├── providers/                  # Provider（认证 / 文稿 / 资料库 / 主题）
├── core/
│   ├── config/                 # secret_vault.dart（DPAPI 加密保险箱）、supabase_config.dart、ai_config.dart
│   ├── constants/ theme/ responsive/
│   └── utils/                  # 导出、备份、查找替换、TTS、错别字检查等
├── data/
│   ├── database/               # SQLite 建表与版本迁移
│   ├── models/                 # 文稿、卷、章节、标签、资料条目、版本快照…
│   ├── repositories/           # 数据访问
│   └── services/               # AuthService、SyncService、AiService、SupabaseService…
├── features/                   # 页面：home / documents / editor / novel / library / ai / search / stats / settings / auth
├── pages/ services/ models/    # 早期版本的页面与逻辑（保留兼容）
└── widgets/                    # 通用组件
supabase/
└── functions/ai/index.ts       # AI 中转 Edge Function（Deno）
supabase_schema.sql             # 云端建表脚本
supabase_migration_v5.sql       # 章节状态、设定归属、每日目标
supabase_migration_v6.sql       # 文稿题材字段
docs/superpowers/specs/         # 小说工作台设计文档
test/                           # 19 个单元 / 组件测试
```

## 快速开始

环境：Flutter 3.x（Dart ≥ 3.0），Windows 10/11 或 Android。

```bash
flutter pub get

# 首次运行：把密钥写进本机加密保险箱（Windows DPAPI，仅当前 Windows 账号可解密）
dart tool/secrets_tool.dart set

flutter run -d windows
```

`dart tool/secrets_tool.dart set` 会依次询问三项配置，回车即保留原值：

| 配置项 | 用途 | 不填会怎样 |
|---|---|---|
| 硅基流动 API Key | AI 调用的默认 Key | 可在 App「设置」页临时填写自己的 Key |
| Supabase URL | Supabase 项目地址 | 本地写作不受影响，云同步不可用 |
| Supabase publishable key | Supabase publishable key | 同上 |

密钥**不存放在项目目录**：工具用 Windows DPAPI 加密后写入 `%APPDATA%\write\secrets.dat`，只有当前 Windows 账号能解密；App 启动时由 `SecretVault.unlock()` 解密到内存。仓库、项目压缩包、Git 历史里都不含任何密钥（明文或密文）。

其他管理命令：

```bash
dart tool/secrets_tool.dart show     # 查看配置（打码）
dart tool/secrets_tool.dart status   # 是否已配置
dart tool/secrets_tool.dart clear    # 清除本机密钥
```

换电脑 / 换 Windows 账号后重新执行一次 `set` 即可；未配置时 App 仍可离线使用。

## 接入 Supabase（可选）

1. 新建一个 Supabase 项目，在 SQL Editor 依次执行 `supabase_schema.sql` → `supabase_migration_v5.sql` → `supabase_migration_v6.sql`
2. 执行 `dart tool/secrets_tool.dart set`，把 Project URL 与 publishable key 录入本机加密保险箱
3. 想让 AI 走云端中转：`supabase functions deploy ai`，再用 `supabase secrets set AI_API_KEY=... AI_BASE_URL=... AI_MODEL=...` 配置服务端密钥

> 建表脚本为演示方便对 9 张业务表关闭了 RLS，数据隔离靠查询里的 `user_id` 过滤。**请只放测试数据**；若要对公网开放服务，请再执行 `supabase_enable_rls.sql` 把 9 张表锁上（开启后客户端无法再直连读写，云同步需迁移到 Supabase Auth + RLS 策略后才能恢复）。

## 测试

```bash
flutter test
```

覆盖数据库迁移、同步、AI 服务、工作台布局与快捷键、搜索定位、统计页、手机布局等 19 个测试文件。

## 安全与已知限制

- 账号为**自建账号体系**（本地 `users` 表 + SHA-256 加盐哈希），未使用 Supabase Auth；密码哈希并非 bcrypt/argon2 等慢哈希，仅适合课程 / 毕设场景
- 仓库与项目目录内**不含**任何真实密钥：密钥由 Windows DPAPI 加密存于本机 `%APPDATA%\write\secrets.dat`，只有当前 Windows 账号能解密；DPAPI 可防项目打包分发、仓库公开、换账号/换电脑泄露，但无法防「已登录你 Windows 账号」的攻击者
- 公开仓库前请确认数据库已执行 `supabase_enable_rls.sql` 并检查策略；更彻底的做法是把 AI Key 只放在 Supabase Edge Function 的 secrets 里，客户端不持有任何上游 Key
- PDF 导出使用内置西文字体，中文可能显示为方块，推荐导出 DOCX
- 语音朗读仅在 Windows 下可用（调用系统 SAPI）
- AI 生成内容仅供参考，请自行校对

## License

本项目为个人毕业设计 / 学习作品，未附带开源许可证；代码仅供学习参考，转载请注明出处。
