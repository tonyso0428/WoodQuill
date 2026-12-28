# WoodQuill（木简）

> **像在周末午后阳光斜照的浅橡木书桌上，翻开一本圆角奶油纸手账，安静写下属于自己的故事。**  
> 一款面向年轻创作者的**现代简约温馨 · 生活艺术文具风**个人小说与故事写作空间（Android `.apk` / Flutter 3）。

## 立即下载体验（Android APK v1.3.0）

- **[点击直接下载 WoodQuill-v1.3.0-arm64-v8a.apk（推荐现代安卓手机/平板）](https://github.com/tonyso0428/WoodQuill/raw/main/releases/WoodQuill-v1.3.0-arm64-v8a.apk)**
- **系统要求**：Android 7.0 (API 24) 及以上，全离线运行、免注册登录，内置开源中文字体（霞鹜文楷 + 思源宋体）。

---

## 核心特性概览

- **书架三视图切换与 3D 现代实体书架**：支持「极简列表 / 紧凑 3 列原木网格 / 3D 互动轻小说书架」一键切换。3D 模式保持用户自定义封面与拼贴画布，书脊厚度随作品字数动态变化，支持 Coverflow 滑动与 360° 自由旋转翻看封底简介。
- **现代浅白桦木书架与 PPT 式自由封面画布**：燕麦奶油纸留白 (`#FAF6F0`) 搭配浅原木托板 (`#D8BE9E`)。封面初始默认纯色书皮 + 标题（内置全色域自由取色器）；支持整张封面图替换，或像做 PPT 一样自由添加多张图片拖拽、缩放、360° 旋转拼贴。
- **自定义应用内选字菜单**：正文长按选中文字时屏蔽杂乱的系统原生弹窗，弹出双行深暖炭色自定义菜单，集成「复制 / 剪切 / 粘贴 / 全选 / 取消」与「留存 / 剪下留存 / 本章搜索 / 全书搜索」。
- **长文导入分章与多章节无损合并**：支持导入 `.txt` / `.docx` 智能自动分章；支持在作品工作室按点击顺序多选章节一键无损合并（保留加粗/颜色等富文本格式，原章节自动安全移入回收站）。
- **人物关系设定与可编辑关系图**：可在人物卡内直接关联其他人物并生成可视化人物关系图，支持双指缩放、拖拽人物节点保存坐标、点击连线标签直接编辑/增删关系。
- **层级设定树（Lore Tree）**：支持为任意设定指定「上级设定」（如公司职级、国家地区、组织派系），在「设定」页一键切换卡片 / 树状层级视图，带树形连接线、折叠展开与就地添加下级设定。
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
