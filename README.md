# WoodQuill（木简）

> **像在周末午后阳光斜照的浅橡木书桌上，翻开一本圆角奶油纸手账，安静写下属于自己的故事。**  
> 一款面向年轻创作者的**现代简约温馨 · 生活艺术文具风**个人小说与故事写作空间（Android `.apk` / Flutter 3）。

## 立即下载体验（Android APK v1.0.0）

- **[点击直接下载 WoodQuill-v1.0.0-arm64-v8a.apk（52 MB，推荐绝大多数现代安卓手机/平板）](https://github.com/tonyso0428/WoodQuill/raw/main/releases/WoodQuill-v1.0.0-arm64-v8a.apk)**
- **最低系统要求**：Android 7.0 (API 24) 及以上，全离线运行、免注册登录，内置开源中文字体（霞鹜文楷 + 思源宋体）。

---

## 核心特性概览

- **现代浅白桦木书架与 PPT 式自由封面画布（Bookshelf & CoverCanvas）**：燕麦奶油纸留白 (`#FAF6F0`) 搭配清透浅原木托板 (`#D8BE9E`)。封面初始默认极简纯粹（**纯色圆角书皮 + 标题**，配备全色域自由取色器）；同时支持**上传整张封面图直接取代**，或像做 **PPT 一样添加多张自定义图片自由拖拽位置、放大缩小、360° 旋转拼贴**。
- **故事工作台与设定本（Story Studio & Bible）**：每部作品内建 **「故事章节」** 与 **「胶囊标签式设定次区块」**（角色卡片、故事背景、场景地点、物品线索、剧情大纲），写正文时支持**右缘左滑拉出圆角角色速查小卡**。
- **奶油纸沉浸富文本编辑器（Cozy Paper Editor）**：配备悬浮拿铁色胶囊工具栏，支持**字体切换、无级字号、加粗/斜体、莫兰迪多色墨水标记**，内置中文创作快捷标点栏（同时支持现代轻小说常用的直角引号 `「」` 与 `“”`、`——`、`……`、一键缩进）。
- **多格式离线汇出（DOCX / PDF / TXT）**：自由勾选导出「正文」「设定本」或「全书合集」，支持「保留原色富文本版」与「纯净黑字交稿版」，纯本地离线生成标准 Word `.docx`、内嵌中文字体 `.pdf` 与干净排版 `.txt`。
- **离线优先与数据安全**：免注册即开即写，SQLite 事务级自动保存 + 章节时光机历史快照 + `.wqbackup` 全库备份包与可选 WebDAV 同步。

---

## 视觉概念预览（现代简约温馨风）

| 浅白桦木现代温馨书架 | 燕麦奶油纸编辑器与侧滑角色速查卡 |
| :---: | :---: |
| ![现代温馨书架](./docs/assets/bookshelf_concept.jpg) | ![现代温馨编辑器](./docs/assets/editor_concept.jpg) |

---

## 项目规划与架构文档目录

完整的产品设计、底层代码架构与创作者需求分析归档于 [`docs/`](./docs/) 目录：

1. **[《项目计划书与 UI/UX 整体设计方案（现代简约温馨版）》](./docs/01_PROJECT_PROPOSAL.md)**  
   面向年轻创作者的现代生活艺术美学、燕麦奶油纸与莫兰迪浅木 Design Tokens、三合一圆角手账封面系统、核心界面交互与五阶段 APK 交付路线图。
2. **[《代码逻辑构成与底层技术架构书》](./docs/02_CODE_ARCHITECTURE.md)**  
   Flutter 3 + Drift (SQLite/FTS5) + Riverpod + Quill 技术选型依据、四层解耦架构、完整目录树、数据库 ER 模型（含封面插画标识与双列富文本存储）、三级防丢稿状态机与统一 AST 多格式汇出管线（OOXML `.docx` / `dart_pdf` `.pdf` / `.txt`）。
3. **[《功能向建议与作家需求深度分析报告》](./docs/03_FEATURE_ANALYSIS_REPORT.md)**  
   年轻小说创作者五大日常痛点剖析、同类工具横评、P0/P1 增补功能建议（侧滑设定速查、随手灵感便签、`「」/“”` 双引号支持、时光机快照、双模式汇出等）、反膨胀“不做”清单及工程风险预案。

---

## 技术栈

- **Framework**: Flutter 3.x (Dart 3)
- **State Management**: Riverpod (`flutter_riverpod`)
- **Local Persistence**: Drift (`SQLite3` + `FTS5` Full-Text Search)
- **Rich Text Engine**: `flutter_quill` (Quill Delta JSON)
- **Export Pipeline**: Custom ECMA-376 OOXML Builder (`.docx`), `pdf` with embedded CJK typography (`.pdf`), UTF-8 Formatter (`.txt`)
- **Backup & Sync**: `.wqbackup` ZIP Archive & WebDAV (`webdav_client`)
