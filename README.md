# WoodQuill（木简）

> **像在周末午后阳光斜照的浅橡木书桌上，翻开一本圆角奶油纸手账，安静写下属于自己的故事。**  
> 一款面向年轻创作者的**现代简约温馨 · 生活艺术文具风**个人小说与故事写作空间（Android `.apk` / Flutter 3）。

## 立即下载体验（Android APK v1.5.0）

- **[点击直接下载 WoodQuill-v1.5.0-arm64-v8a.apk（推荐现代安卓手机/平板）](https://github.com/tonyso0428/WoodQuill/raw/main/releases/WoodQuill-v1.5.0-arm64-v8a.apk)**
- **系统要求**：Android 7.0 (API 24) 及以上，全离线运行、免注册登录，内置开源中文字体（霞鹜文楷 + 思源宋体）；自 `v1.5.0` 起支持**应用内自动检测更新、多线路下载并直接覆盖安装**，后续无需再手动前往 GitHub 下载。

---

## 核心特性概览

- **3D 图书馆书脊书架与三视图切换**：支持「极简列表 / 紧凑 3 列原木网格 / 3D 图书馆书脊书架」一键切换。3D 书架以图书馆并排斜列展示每一本正立竖排书脊标题与编号，当前选中的书轻抽出同时展示左侧书脊与斜向封面；支持底部滑条翻书与 360° 自由旋转。
- **全装帧自定义（封面 / 书脊 / 封底 + 边缘主色调自动跟随）**：上传封面图或 PPT 多图拼贴后，自动优先采样封面边框与书脊折痕主色调同步至书脊与封底（存量旧书自动回填）；也可在「装帧与封面」中分别上传书脊图 / 封底图、自定义颜色并实时 3D 预览。
- **应用内提示更新与内部覆盖安装（OTA）**：每日静默检查新版本（也可在「设置 → 版本与更新」随时手动检查），内置 GitHub 官方源与加速镜像自动切换、实时进度条与后台下载、SHA-256 完整性校验，安装前自动落盘 SQLite 并唤起系统无损覆盖更新。
- **多文件批量导入归章与自动分章**：支持一次选择多个 `.txt` / `.docx` 文件批量导入同一部作品，内置中文与数字自然排序，支持「每文件一章」与「合并后自动分章」双模式及拖拽调序。
- **自定义应用内选字菜单**：正文长按选中文字时屏蔽系统原生弹窗，弹出双行深暖炭色自定义菜单，集成「复制 / 剪切 / 粘贴 / 全选 / 取消」与「留存 / 剪下留存 / 本章搜索 / 全书搜索」。
- **多章节无损合并 / 人物关系图 / 层级设定树 / 留存匣 / 段落重排 / 多版本 Diff / 多格式离线汇出**。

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
