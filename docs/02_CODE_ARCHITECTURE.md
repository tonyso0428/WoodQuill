# 木简 (WoodQuill) — 代码逻辑构成与底层技术架构书

> **架构目标**：成熟稳定、百万字级长篇不卡顿、断电/强退零丢稿、纯离线可靠汇出 `.docx` / `.pdf` / `.txt`。  
> **技术底座**：Flutter 3.x (Dart 3) + Riverpod + Drift (SQLite3 + FTS5) + Flutter Quill + Isolate 异步导出管线。

---

## 一、 核心技术栈选型与工程依据

为保证编译出的 Android `.apk` 长期稳定运行、避免冷门第三方插件断更导致的崩溃，所有核心能力均选用 Flutter 生态中经过大规模生产验证的一线组件或标准协议自研封装：

| 核心领域 | 选型方案 | 选型理由与稳定性保障 |
| :--- | :--- | :--- |
| **UI 与渲染引擎** | `Flutter 3.x` (Impeller) | 跨设备像素级一致，轻松绘制自定义暖木层板、纸张纤维微噪点与高帧率侧滑抽屉，无原生 WebView 闪烁问题。 |
| **状态管理与依赖注入** | `flutter_riverpod` | 编译期类型安全，天然支持异步数据流（`StreamProvider` 实时响应字数与目录变更），彻底隔离 UI 与业务逻辑。 |
| **本地数据库** | `drift` + `sqlite3_flutter_libs` | 基于成熟 ACID 事务的 SQLite 强类型 ORM。相比 JSON 文件或键值库，可做到**按单章按需读写**——即使全书达 200 万字，编辑器内存仅驻留当前章节（数 KB），书架启动耗时 < 50ms。 |
| **全文检索引擎** | `SQLite FTS5` | 内建于 SQLite 的全文索引虚拟表，实现毫秒级跨章节、跨设定集搜索与未来批量替换。 |
| **富文本编辑内核** | `flutter_quill` | 业界最成熟的 Quill Delta 结构化富文本方案，原生支持局部**字体、字号、加粗、斜体、下划线、文字颜色、背景高亮**，且数据结构为纯净 JSON，极易解析转换。 |
| **DOCX 导出引擎** | 自研轻量 `OOXML Builder` (`xml` + `archive`) | **关键架构决策**：不依赖脆弱的第三方黑盒 docx 库。`.docx` 本质是符合 ECMA-376 标准的 ZIP 压缩包（核心为 `word/document.xml`）。自己用 `xml` 构建标准节点并用 `archive` 打包，100% 精确控制字体、字号、粗体与颜色映射，完美兼容 Word / WPS / Google Docs。 |
| **PDF 导出引擎** | `pdf` (`dart_pdf`) | Flutter 官方推荐的纯 Dart PDF 生成库，内置中文字体（如思源宋体/霞鹜文楷 TTF）加载机制，彻底杜绝 Android 端导出 PDF 中文方块乱码。 |
| **TXT 导出与备份** | Dart `io` + `archive` + `webdav_client` | UTF-8 流式写入 `.txt`；全库快照打包为 `.wqbackup` (ZIP)，并支持标准 WebDAV 协议（坚果云 / Nextcloud 等）备份。 |

---

## 二、 整体分层架构（Feature-First Clean Architecture）

系统采用 **四层清晰解耦架构**，确保未来无论替换富文本组件还是新增 `EPUB / Markdown` 导出格式，都不影响核心业务与数据库层：

```mermaid
flowchart TB
    subgraph UI["表现层 Presentation Layer (Flutter Widgets)"]
        S1["BookshelfScreen\n木格书架主页"]
        S2["WorkStudioScreen\n作品工作台 (卷章 / 设定集 / 汇出)"]
        S3["PaperEditorScreen\n沉浸稿纸编辑器 + 快捷标点栏"]
        S4["CodexQuickPeekDrawer\n侧滑设定速查抽屉"]
        TH["WoodPaperTheme & GrainPainter\n暖木色板与程序化纸纹渲染器"]
    end

    subgraph APP["应用与状态层 Application Layer (Riverpod & Services)"]
        P1["Book & Chapter Notifiers"]
        P2["Codex Notifiers"]
        SV1["AutoSaveCoordinator\n防抖保存 + 生命周期强刷 + 快照触发"]
        SV2["ExportOrchestrator\nIsolate 后台多格式导出调度"]
        SV3["BackupSyncService\n.wqbackup 打包还原 & WebDAV"]
    end

    subgraph DOM["领域与转换层 Domain Layer (Pure Dart)"]
        M1["Entities: Book, Volume, Chapter, CodexEntry"]
        AST["DocumentAstConverter\nQuill Delta JSON -> 统一排版 AST 树"]
        EX1["DocxOoxmlExporter (.docx)"]
        EX2["PdfBookExporter (.pdf)"]
        EX3["TxtCleanExporter (.txt)"]
        WC["CjkWordCounter\n中英文混合精准字数统计器"]
    end

    subgraph DATA["数据基础设施层 Data Layer"]
        DB[("Drift SQLite Database\n+ FTS5 全文索引")]
        FS["Local FileSystem / SAF / SharePlus"]
        WD["WebDAV Remote Storage (Optional)"]
    end

    UI --> APP
    APP --> DOM
    APP --> DATA
    DOM --> DATA
```

---

## 三、 工程目录结构规范

```text
WoodQuill/
├── android/                         # Android 原生宿主配置、签名配置与文件权限声明
├── assets/
│   ├── fonts/                       # 内置精选开源文学字体（如霞鹜文楷 / 思源宋体，同时供编辑器与 PDF 引擎使用）
│   └── textures/                    # 极轻量无缝纸纹噪点图（可选，配合 CustomPainter 渲染）
├── docs/                            # 项目规划、架构与需求分析文档
├── lib/
│   ├── main.dart                    # 应用入口、全局异常捕获、生命周期监听
│   ├── app.dart                     # MaterialApp.router 与全局主题注入
│   ├── core/
│   │   ├── theme/
│   │   │   ├── wood_tokens.dart     # 暖木纸感色板、圆角、阴影与间距常量
│   │   │   ├── app_typography.dart  # 宋体/楷体/黑体排版预设
│   │   │   └── paper_background.dart# 纸张底色与微纤维噪点通用容器组件
│   │   ├── utils/
│   │   │   ├── cjk_word_counter.dart# 中文字符/英文词组/标点字数统计算法
│   │   │   └── punctuation_helper.dart # 成对引号、破折号、段首全角缩进处理
│   │   └── router/
│   │       └── app_router.dart      # 页面路由配置
│   ├── data/
│   │   ├── local/
│   │   │   ├── app_database.dart    # Drift 数据库主定义与 Schema 迁移策略
│   │   │   ├── tables/              # books, volumes, chapters, codex_entries, snapshots 表定义
│   │   │   └── daos/                # BookDao, ChapterDao, CodexDao, SnapshotDao, SearchDao
│   │   └── repositories/            # 数据仓库实现类
│   ├── domain/
│   │   ├── models/                  # 业务实体模型与枚举（CodexCategory, ExportFormat 等）
│   │   └── export/                  # 核心汇出引擎（纯 Dart，可在后台 Isolate 运行）
│   │       ├── export_options.dart  # 导出配置（范围：正文/设定/全书；模式：保留原色富文本 / 纯净投稿版）
│   │       ├── export_ast.dart      # 统一中间排版语法树（BookDoc -> Section -> StyledParagraph -> TextRun）
│   │       ├── delta_to_ast.dart    # Quill Delta JSON 解析器
│   │       ├── docx_exporter.dart   # 标准 OOXML (.docx) 构建与 ZIP 封装器
│   │       ├── pdf_exporter.dart    # dart_pdf 书籍排版与中文字体渲染器
│   │       └── txt_exporter.dart    # 标准网文格式 TXT 生成器
│   ├── services/
│   │   ├── autosave_service.dart    # 800ms 防抖写入 + 退后台同步 Flush + 定时快照服务
│   │   └── backup_service.dart      # 本地 .wqbackup 导出导入 + WebDAV 客户端封装
│   └── features/
│       ├── bookshelf/               # 一级界面：木格书架、作品封面组件、新建作品弹窗
│       ├── studio/                  # 二级界面：作品工作台（卷章树、设定集管理、汇出中心）
│       ├── codex/                   # 设定集次区块编辑器（人物/背景属性标签 + 富文本）
│       ├── editor/                  # 三级界面：沉浸稿纸编辑器、排版面板、快捷标点栏、侧滑速查小抄
│       └── settings/                # 全局外观（纸张切换/夜间暗木）、备份与恢复设置页
└── test/                            # 核心逻辑单元测试（字数统计、Delta 转 DOCX/PDF/TXT、数据库事务）
```

---

## 四、 数据库表结构设计（SQLite ER 模型）

### 4.1 实体关系图（ER Diagram）

```mermaid
erDiagram
    BOOKS ||--o{ VOLUMES : "包含分卷"
    BOOKS ||--o{ CHAPTERS : "包含章节"
    VOLUMES ||--o{ CHAPTERS : "归属章节 (可为空即无卷直属)"
    BOOKS ||--o{ CODEX_ENTRIES : "包含设定次区块"
    CHAPTERS ||--o{ CHAPTER_SNAPSHOTS : "保存历史快照"
    BOOKS ||--o{ WRITING_DAILY_STATS : "记录每日字数"

    BOOKS {
        string id PK "UUID"
        string title "书名 (如 海边邮局的信)"
        string author_name "署名/笔名"
        string synopsis "作品简介"
        string serial_status "ongoing | completed | draft (供书架胶囊筛选)"
        string cover_color_hex "自定义纯色封面底色 Hex (默认纯色模式)"
        string cover_title_color_hex "封面标题文字颜色 Hex"
        boolean show_title_on_cover "是否在封面上显示书名标题"
        string full_cover_image_path "可选：整张替换封面图本地路径"
        text cover_layers_json "可选：PPT式多图自由拼贴图层数组 JSON (坐标/缩放/旋转/层级)"
        string cover_snapshot_path "RepaintBoundary 渲染缓存缩略图 (保障书架120fps丝滑滚动)"
        string default_font_family "默认字体 (sans/serif/kai)"
        real default_font_size "默认字号 (如 16.0)"
        int total_word_count "全书正文总字数缓存"
        int sort_order "书架排序权重"
        boolean is_archived "是否归档/移入回收站"
        datetime created_at
        datetime updated_at
    }

    VOLUMES {
        string id PK "UUID"
        string book_id FK
        string title "分部/分卷名 (如 Part 1 · 梅雨季的来信)"
        string summary "本卷大纲摘要"
        int sort_order "卷排序索引"
        datetime created_at
    }

    CHAPTERS {
        string id PK "UUID"
        string book_id FK
        string volume_id FK "Nullable (支持不设卷直接建章)"
        string title "章节标题"
        text content_delta_json "Quill Delta JSON (完整保留粗体/颜色/字号)"
        text plain_text "冗余纯文本 (供 FTS5 搜索与极速摘要)"
        int word_count "本章精准字数"
        string status "draft | completed"
        int sort_order "章排序索引"
        datetime created_at
        datetime updated_at
    }

    CODEX_ENTRIES {
        string id PK "UUID"
        string book_id FK
        string category "character | world | location | item | outline | note"
        string title "词条名称 (如 林夏 / 街角木质咖啡馆)"
        string subtitle "一句话标签 (如 23岁·独立插画师)"
        text attributes_json "轻量胶囊标签键值对 JSON ([{key:性格,val:慢热温柔},...])"
        text tags_json "检索标签数组 JSON"
        text content_delta_json "详细设定富文本 Delta JSON"
        text plain_text "冗余纯文本"
        boolean is_pinned "是否在侧滑速查中置顶"
        int sort_order
        datetime updated_at
    }

    CHAPTER_SNAPSHOTS {
        int id PK "AutoIncrement"
        string chapter_id FK
        text content_delta_json "快照时刻富文本内容"
        int word_count "快照字数"
        string trigger_type "periodic | exit | manual | pre_restore"
        datetime created_at
    }

    WRITING_DAILY_STATS {
        string date_book_key PK "YYYY-MM-DD_bookId"
        string book_id FK
        string date_str "YYYY-MM-DD"
        int net_words "当日净增字数"
    }
```

### 4.2 为什么采用「`content_delta_json` + `plain_text` 双列存储」？
这是成熟富文本写作软件的核心工程技巧：
1. **`content_delta_json`**：存储 `flutter_quill` 标准 Delta 数组，例如：
   ```json
   [
     {"insert": "推开街角那扇有些年头的木门，"},
     {"insert": "风铃轻响了一声", "attributes": {"bold": true, "color": "#C96F53"}},
     {"insert": "，空气里混杂着烘焙咖啡豆的香气。\n"}
   ]
   ```
   它无损记录每一个字词的**加粗、斜体、墨色、字号、字体**，体积小且解析极快。
2. **`plain_text`**：每次保存时在内存中顺带提取纯文本写入该列并同步至 `FTS5` 索引。这样在**书架统计字数、目录预览首句、全局跨书搜索、导出纯文本 `.txt`** 时，数据库可直接利用 SQL 索引毫秒级返回，完全不需要反序列化整本书的 JSON！

---

## 五、 核心业务模块逻辑详解

### 5.1 零丢稿自动保存与时光机快照状态机（Auto-Save & Snapshot Pipeline）

小说作者最怕手机没电、系统杀后台或误删段落。我们设计**三级防护写入机制**：

```mermaid
sequenceDiagram
    participant Author as 作者输入
    participant Editor as QuillController (内存态)
    participant Saver as AutoSaveCoordinator
    participant DB as SQLite (Drift ACID)

    Author->>Editor: 敲击文字 / 修改字体颜色粗体
    Editor->>Saver: 触发 document.changes 流 (标记 isDirty = true)
    Note over Saver: 启动/重置 800ms 防抖计时器 (Debounce)
    Saver->>DB: 800ms 停顿后：单事务更新 chapters + 重算 books.total_word_count
    DB-->>Editor: 状态变为「已保存 ●」

    alt 突发切后台 / 锁屏 / 返回上一页 (AppLifecycleState.inactive / PopScope)
        Editor->>Saver: 立即拦截并调用 flushNow() 同步落盘
        Saver->>DB: 立即写入最新 Delta (0 延迟，不等防抖)
    end

    alt 距上次快照 > 10 分钟 且 字数变动 >= 150 字 (或退出章节时有改动)
        Saver->>DB: 插入 chapter_snapshots 历史快照，并自动清理超出 30 条的最早自动快照
    end
```

### 5.2 统一文档汇出引擎（Unified Multi-Format Export Pipeline）

作者希望将**故事正文**以及**人物、背景等设定次区块**一起或分别汇出为 `.docx`、`.pdf`、`.txt`，且保留所选字体、字号、颜色与粗体。  
为避免写三套重复的数据库遍历逻辑，我们构建 **“统一中间排版树（Export AST）+ 后台 Isolate 编码器”**：

1. **第一步：组装 `BookExportDocument` (AST)**
   - 根据用户在「汇出工坊」的勾选（如：`[✓] 作品简介与设定集` + `[✓] 第一卷~第三卷正文`），从 SQLite 读取对应记录。
   - `DeltaToAstConverter` 将每段 Quill Delta JSON 转换为标准化节点：
     - `DocHeading(level: 1|2|3, text)`（书名、设定集分类名、卷名、章名）
     - `DocAttributeTable(rows: Map<String, String>)`（人物卡的姓名/阵营/外貌等结构化属性表）
     - `DocParagraph(runs: List<DocTextRun>, indentFirstLine: bool)`
     - `DocTextRun(text, isBold, isItalic, isUnderline, colorHex, fontSizePt, fontKey)`
   - 若用户勾选了 **「纯净投稿模式」**，转换器在 AST 层一键将所有彩色标记墨水归一化为标准黑色 `#000000` 并统一字号；若选择 **「原样典藏模式」**，则完整保留所有颜色、粗体与字号设定。

2. **第二步：派发至后台 `Isolate.run(...)` 并行生成目标文件（不卡 UI 动画）**
   - **`.docx` 生成器 (`DocxOoxmlExporter`)**：
     - 构建标准 OpenXML 目录结构：
       - `[Content_Types].xml` & `_rels/.rels`
       - `word/styles.xml`（定义标题 1/2/3、正文行距与默认东亚字体 `<w:rFonts w:eastAsia="宋体"/>`）
       - `word/document.xml`：将每个 `DocParagraph` 转为 `<w:p>`，将每个 `DocTextRun` 转为 `<w:r>`：
         - `isBold` $\rightarrow$ `<w:b/>`
         - `colorHex` $\rightarrow$ `<w:color w:val="B84A39"/>`
         - `fontSizePt` $\rightarrow$ `<w:sz w:val="${pt * 2}"/>`（OpenXML 字号单位为半磅 half-point）
         - `fontKey` $\rightarrow$ `<w:rFonts w:ascii="..." w:eastAsia="..."/>`
         - 人物设定属性表 $\rightarrow$ `<w:tbl>` 标准精美边框表格！
     - 使用 `ZipEncoder` 压缩输出为 `.docx` 文件。
   - **`.pdf` 生成器 (`PdfBookExporter`)**：
     - 预加载内置开源中文字体（常规体 + 粗体，确保 `pw.TextStyle(fontWeight: pw.FontWeight.bold)` 在中文下真实加粗而非失效）。
     - 使用 `pw.MultiPage` 自动分页渲染扉页、设定集卡片网格、分卷页与章节正文，支持选择“纯白打印背景”或“`#F6EFE2` 暖宣纸背景”，底部自动绘制页码。
   - **`.txt` 生成器 (`TxtCleanExporter`)**：
     - 输出带 BOM 或标准 UTF-8 纯文本，自动添加 `====================` 卷章分隔线、格式化人物设定键值列表，并为正文每段自动补齐标准中文全角双空格缩进（`　　`）。

3. **第三步：文件落地与系统分享**
   - 导出完成后弹出底部温润卡片，提供两个直接动作：
     1. **「保存至手机本地目录」**（调用系统 SAF 文件选择器存入 `Downloads` 或指定文档目录）；
     2. **「直接分享/发送」**（调用 Android 原生 Share Sheet 一键发往微信、QQ、邮件或网盘）。

### 5.3 PPT 式多图层自由封面画布引擎（Freeform CoverCanvas Engine）

为完美支持“初始仅纯色书皮+标题 $\rightarrow$ 可自由取色 $\rightarrow$ 可上传整张封面取代 $\rightarrow$ 可像做 PPT 一样添加多张图片自由缩放/移动/旋转”的体验，封面画布固定采用标准书籍比例 `3 : 4`（例如逻辑基准视口 `300 x 400`），并分层渲染：

1. **三层渲染栈（`Stack` + `ClipRRect`）**：
   - **底层（Background Layer）**：若 `full_cover_image_path` 存在则 `BoxFit.cover` 铺满整张自定义封面图；否则渲染用户通过全色域取色器选定的 `cover_color_hex` 纯色书皮（配微纸纹质感）。
   - **中间层（Freeform Image Layers — PPT 自由图片层）**：遍历反序列化 `cover_layers_json`，每个元素结构如下：
     ```json
     {
       "id": "layer_01",
       "imagePath": "/data/.../book_assets/sticker_01.png",
       "normX": 0.52,
       "normY": 0.60,
       "scale": 1.25,
       "rotationRad": -0.18,
       "zIndex": 1
     }
     ```
     - **归一化相对坐标 (`normX`, `normY` $\in [0.0, 1.0]$)**：确保无论是在手机小书架缩略图、平板大书架还是封面全屏编辑画布中，所有贴图的位置与比例都 **100% 像素级等比对齐**。
     - **双操作交互支持**：编辑态下既支持**双指手势 (`GestureDetector.onScaleUpdate`)** 同时捏合缩放、旋转与拖拽平移，也提供选中虚线框 + **右下角拖拽缩放/旋转控制柄（PPT Control Handle）** + **右上角快捷删除/置顶按钮**，单手也能精准微调！
   - **顶层（Typography Title Layer）**：若 `show_title_on_cover == true`，渲染书籍标题（支持自定义字色与位置微调）。

2. **双态持久化（无损 JSON + 离屏缓存 PNG）**：
   - 点击保存封面时，一方面将 `cover_layers_json` 完整存入 SQLite `books` 表（支持日后随时打开封面像改 PPT 源文件一样继续挪动图片）；
   - 另一方面通过 `RepaintBoundary` 导出 `cover_snapshot_path` 高清缩略图缓存——书架列表直接展示单张合并缓存图，即使书架上有 100 本各含 10 个图层的书，滑动依然稳定满帧 `120 FPS`，且汇出 `.pdf` / `.docx` 时可直接将该封面作为全书扉页！

---

## 六、 APK 构建、体积控制与性能指标要求

| 质量维度 | 目标工程指标 | 实现手段 |
| :--- | :--- | :--- |
| **冷启动速度** | `< 400ms` 首屏渲染出书架 | 书架仅查询 `books` 单表元数据，延迟加载富文本编辑器与 PDF 字体资源 |
| **长篇编辑帧率** | 单章 2 万字、全书 100 万字保持 `60/120 FPS` | `flutter_quill` 基于 `SliverList` 按需构建可见段落；SQLite 单章独立读写 |
| **APK 安装包体积** | `arm64-v8a` 分架构包控制在 `18MB ~ 28MB` 左右 | 开启 R8 代码混淆压缩、`--split-per-abi`（或通用 fat APK 供方便直装），精选单一高质量可商用开源中文字体内置，其余字体支持本地导入 |
| **最低系统兼容** | Android 7.0 (`minSdkVersion 24`) 至 Android 16 (`compileSdk 36`) | 覆盖市面上 99% 以上安卓手机、墨水屏阅读器与安卓平板 |
