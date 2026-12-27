# 木简 (WoodQuill)

> **如在午后暖阳下的胡桃木书案上，铺开一叠微黄温润的稿纸。**  
> 一款专为小说创作者打造的**暖木纸感、零干扰、离线优先**个人写作工坊（Android `.apk` / Flutter 3）。

---

## 核心特性概览

- **木格书架主页（Bookshelf）**：极简温润的胡桃木层板与矿物色线装题签封面，直观管理多部小说作品与字数进度。
- **作品工作台与设定集（Work Studio & Codex）**：每部作品内建 **「故事卷章」** 与 **「世界观设定次区块」**（人物档案、世界背景、地理势力、物品设定、大纲杂记），并在码字时支持**侧滑速查小抄**。
- **沉浸富文本稿纸编辑器（Paper Editor）**：暖宣纸纤维质感与烛火暗木夜间主题，支持**字体切换（宋/楷/黑）、无级字号、行距、加粗/斜体/下划线、多色文学墨水批注**，配备中文小说专属快捷标点栏（`“”` `「」` `——` `……` 一键缩进）。
- **多格式离线汇出（DOCX / PDF / TXT）**：自由勾选导出「正文」「设定集」或「全书合集」，支持「原样富文本典藏版」与「纯净黑字交稿版」，纯本地生成标准 Word `.docx`、内嵌中文字体 `.pdf` 与标准排版 `.txt`。
- **绝对数据安全**：SQLite ACID 事务毫秒级自动保存 + 章节时光机历史快照 + `.wqbackup` 全库压缩包备份与可选 WebDAV 云盘同步。

---

## 视觉概念预览

| 木格书架主页 | 沉浸稿纸编辑器与侧滑设定速查 |
| :---: | :---: |
| ![木格书架](./docs/assets/bookshelf_concept.jpg) | ![沉浸编辑器](./docs/assets/editor_concept.jpg) |

---

## 项目规划与架构文档目录

在正式进入代码实现与 APK 打包前，完整的产品设计、底层代码架构与作家需求分析均已归档于 [`docs/`](./docs/) 目录：

1. **[《项目计划书与 UI/UX 整体设计方案》](./docs/01_PROJECT_PROPOSAL.md)**  
   产品定位、暖木纸感 Design Tokens 色板、三层扁平信息架构、核心界面交互细节与五阶段 APK 交付路线图。
2. **[《代码逻辑构成与底层技术架构书》](./docs/02_CODE_ARCHITECTURE.md)**  
   Flutter 3 + Drift (SQLite/FTS5) + Riverpod + Quill 技术选型依据、四层解耦架构、完整目录树、数据库 ER 模型（双列富文本存储）、三级防丢稿状态机与统一 AST 多格式汇出管线（OOXML `.docx` / `dart_pdf` `.pdf` / `.txt`）。
3. **[《功能向建议与作家需求深度分析报告》](./docs/03_FEATURE_ANALYSIS_REPORT.md)**  
   小说作者五大痛点剖析、竞品生态位横评、P0/P1 增补功能建议（侧滑设定速查、时光机快照、双模式汇出等）、反膨胀“不做”清单及工程风险应对预案。

---

## 技术栈

- **Framework**: Flutter 3.x (Dart 3)
- **State Management**: Riverpod (`flutter_riverpod`)
- **Local Persistence**: Drift (`SQLite3` + `FTS5` Full-Text Search)
- **Rich Text Engine**: `flutter_quill` (Quill Delta JSON)
- **Export Pipeline**: Custom ECMA-376 OOXML Builder (`.docx`), `pdf` with embedded CJK typography (`.pdf`), UTF-8 Formatter (`.txt`)
- **Backup & Sync**: `.wqbackup` ZIP Archive & WebDAV (`webdav_client`)
