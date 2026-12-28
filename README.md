# WoodQuill（木简）

> **像在周末午后阳光斜照的浅橡木书桌上，翻开一本圆角奶油纸手账，安静写下属于自己的故事。**  
> 一款面向年轻创作者的**现代简约温馨 · 生活艺术文具风**个人小说与故事写作空间（Android `.apk` / Flutter 3）。

## 立即下载体验（Android APK v1.2.0）

- **[点击直接下载 WoodQuill-v1.2.0-arm64-v8a.apk（53 MB，推荐现代安卓手机/平板）](https://github.com/tonyso0428/WoodQuill/raw/main/releases/WoodQuill-v1.2.0-arm64-v8a.apk)**
- **系统要求**：Android 7.0 (API 24) 及以上，全离线运行、免注册登录，内置开源中文字体（霞鹜文楷 + 思源宋体）。

---

## 核心特性概览

- **现代浅白桦木书架与 PPT 式自由封面画布**：燕麦奶油纸留白 (`#FAF6F0`) 搭配浅原木托板 (`#D8BE9E`)。封面初始默认纯色书皮 + 标题（内置全色域自由取色器）；支持整张封面图替换，或像做 PPT 一样自由添加多张图片拖拽、缩放、360° 旋转拼贴。
- **长文导入与自动分章**：支持直接导入 `.txt` / `.docx` 长小说文档，按章节标题智能切分、按字数切分或按自定义分隔符切分，导入前可实时预览与筛选。
- **全场景文字搜索**：支持跨全书搜索、单部作品内搜索，以及正文编辑器内查找高亮与上一处/下一处定位。
- **留存匣（剪贴簿）**：选中正文句段一键「留存」或「剪下留存」，支持本章 / 全书切换、原地修改与一键插回光标处。
- **段落卡片拖拽重排**：一键将当前章切为奶油纸段落卡片，按住手柄即可自由上下拖拽重排段落顺序，无损保留粗体与颜色样式。
- **章节多版本分叉与差异对比**：类似绘画图层，可复制当前章分叉出多条剧情线，随时切换、更新、设为主稿或删除，并支持单屏合流高亮查看版本差异（Diff）。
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

---

## 技术栈

- **Framework**: Flutter 3.x (Dart 3)
- **State Management**: Riverpod (`flutter_riverpod`)
- **Local Persistence**: Drift (`SQLite3` + `FTS5` Full-Text Search)
- **Rich Text Engine**: `flutter_quill` (Quill Delta JSON)
- **Export Pipeline**: Custom ECMA-376 OOXML Builder (`.docx`), `pdf` with embedded CJK typography (`.pdf`), UTF-8 Formatter (`.txt`)
- **Backup & Sync**: `.wqbackup` ZIP Archive & WebDAV (`webdav_client`)
