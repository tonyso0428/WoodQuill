# WoodQuill（木简）

> **像在周末午后阳光斜照的浅橡木书桌上，翻开一本圆角奶油纸手账，安静写下属于自己的故事。**  
> 一款面向年轻创作者的**现代简约温馨 · 生活艺术文具风**个人小说与故事写作空间（Android `.apk` / Flutter 3）。

## 立即下载体验（Android APK v1.4.0）

- **[点击直接下载 WoodQuill-v1.4.0-arm64-v8a.apk（推荐现代安卓手机/平板）](https://github.com/tonyso0428/WoodQuill/raw/main/releases/WoodQuill-v1.4.0-arm64-v8a.apk)**
- **系统要求**：Android 7.0 (API 24) 及以上，全离线运行、免注册登录，内置开源中文字体（霞鹜文楷 + 思源宋体）。

---

## 核心特性概览

- **3D 堆叠书脊书架与三视图切换**：支持「极简列表 / 紧凑 3 列原木网格 / 3D 堆叠书脊书架」一键切换。3D 书架以轻小说文库式斜列堆叠展示每一本竖排书脊，当前选中的书自然抬起前移；底部带进度滑条与 `01 / N` 计数器，并支持 360° 自由旋转翻看封面、书脊与封底。
- **全装帧自定义（封面 / 书脊 / 封底 + 主色调自动跟随）**：上传封面图或 PPT 多图拼贴后，自动提取封面主色调同步至书脊与封底（如黑色主色调封面会自动搭配深色书脊与封底）；也可在「装帧与封面」中分别上传书脊图 / 封底图、自定义颜色，并随时开启实时 3D 预览。
- **多文件批量导入归章与自动分章**：支持一次选择 10 个以上 `.txt` / `.docx` 文件批量导入同一部作品，内置中文与数字自然排序（自动将 `第一章`、`第二章`、`第十章` 或 `1.txt`、`2.txt`、`10.txt` 排好顺序），支持「每文件一章（可自动补齐第N章序号、拖拽调序、重命名）」与「合并后自动分章」双模式。
- **自定义应用内选字菜单**：正文长按选中文字时屏蔽系统原生弹窗，弹出双行深暖炭色自定义菜单，集成「复制 / 剪切 / 粘贴 / 全选 / 取消」与「留存 / 剪下留存 / 本章搜索 / 全书搜索」。
- **多章节无损合并 / 人物关系图 / 层级设定树**：支持按顺序多选章节无损合并、人物卡片关联并生成可拖拽编辑的人物关系图，以及支持无限嵌套与折叠展开的层级设定树。
- **留存匣 / 段落卡片拖拽重排 / 多版本分叉 Diff**：随时留存灵感句段、像卡片一样拖拽重排段落顺序，以及像图层一样复制分叉多版本剧情并高亮对比差异。
- **多格式离线汇出与备份**：支持导出标准 Word `.docx`、内嵌中文字体 `.pdf` 与 `.txt`，支持 `.wqbackup` 全量打包恢复与 WebDAV 同步。

---

## 视觉概念预览（现代简约温馨风）

| 浅白桦木现代温馨书架 | 燕麦奶油纸编辑器与侧滑设定速查卡 |
| :---: | :---: |
| ![现代温馨书架](./docs/assets/bookshelf_concept.jpg) | ![现代温馨编辑器](./docs/assets/editor_concept.jpg) |

---

## 项目规划与架构文档目录

完整的产品设计、底层代码架构与功能策划归档于 [`docs/`](./docs/) 目录：

1. **[《项目计划书与 UI/UX 整体设计方案》](./docs/01_PROJECT_PROPOSAL.md)**
2. **[《代码逻辑构成与底层技术架构书》](./docs/02_CODE_ARCHITECTURE.md)**
3. **[《功能向建议与作家需求深度分析报告》](./docs/03_FEATURE_ANALYSIS_REPORT.md)**
4. **[《v1.2 创作进阶功能整合策划与实现方案（留存匣 / 段落拖拽 / 多版本 Diff）》](./docs/04_V1_2_CRAFT_FEATURES_SPEC.md)**
5. **[《v1.3 书架三视图、3D 书架、合章、人物关系图、设定树与自定义选字菜单规划》](./docs/05_BOOKSHELF_VIEWS_AND_3D_PLAN.md)**

---

## 技术栈

- **Framework**: Flutter 3.x (Dart 3)
- **State Management**: Riverpod (`flutter_riverpod`)
- **Local Persistence**: Drift (`SQLite3` + `FTS5` Full-Text Search)
- **Rich Text Engine**: `flutter_quill` (Quill Delta JSON)
- **Export Pipeline**: Custom ECMA-376 OOXML Builder (`.docx`), `pdf` with embedded CJK typography (`.pdf`), UTF-8 Formatter (`.txt`)
- **Backup & Sync**: `.wqbackup` ZIP Archive & WebDAV (`webdav_client`)
