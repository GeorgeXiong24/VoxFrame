# 「VoxFrame 话影」项目介绍视频 — Three.js 电影级制作与技术实施计划

> **Windows 端执行交接文档**：本计划基于仓库中的真实 iOS SwiftUI 源代码架构编写，供 Windows 工作站（Node.js + Three.js + Playwright/Chromium + FFmpeg + GPU 加速）直接开发并逐帧渲染出片。
>
> **跨平台说明**：仓库中的所有 `.swift` 源文件、`Info.plist`、`Assets.xcassets/AppBrandIcon.imageset/AppBrandIcon.png` 与 `icon.png` 均为标准 UTF-8 文本或 PNG 资源，Windows 端可直接阅读、解析与引用；唯一未随 Git 提交的目录是体积较大的离线语音模型权重 `TTSModels/`（已列在 `.gitignore` 中）与本地密钥 `Local.xcconfig`。若需在 Windows 端实时合成「新离线神经女声」对比 WAV，可从 `k2-fsa/sherpa-onnx` Releases 下载 `matcha-icefall-zh-baker` 与 `vocos-22khz-univ.onnx`，或由开发者直接从真机/Mac 导出一段试听音频放入 `promo-video/assets/audio/tts_new_matcha.wav`。

---

## 1. 目标与核心决策总览

本视频旨在以 **2 分 30 秒（150 秒）** 的 Apple 发布会电影级节奏，全方位讲透 **「VoxFrame 话影」**（代码仓库：`PhotoChatMemoir`）的**人文初心、适老化交互设计、核心使用流程与底层前沿 AI / 离线神经语音工程架构**。

| 决策维度 | 已确认方案 |
| :--- | :--- |
| **对外品牌名** | **VoxFrame 话影**（副标：*通过照片对话，把珍贵往事留在时间线上*；片头/片尾/3D 手机界面统一使用此品牌名） |
| **核心引擎与管线** | **Three.js (WebGL2 + PostProcessing)** + 程序化高还原 Canvas UI 纹理 + Playwright 无头 Chromium 确定性逐帧抓取 + FFmpeg H.264 编码 |
| **画幅与规格** | **16:9 横屏 · 1920×1080 @ 60fps**（共 9,000 帧；支持参数切换 4K `3840×2160`） |
| **视觉叙事风格** | **「明暗双幕」Apple 发布会电影感**：人文与界面段落采用 App 同源**暖白宣纸 + 柿红暖光**；切入 AI 与语音架构时丝滑潜入**深炭黑 + 琥珀金 3D 光学空间**；尾声回归暖光首尾呼应 |
| **App 界面展示** | **100% 程序化高还原动态界面**（严格按仓库 SwiftUI 源码配色/圆角/文案用 HTML Canvas 实时绘制并绑定 `THREE.CanvasTexture`，零外部录屏依赖，完美 60fps 帧同步；复用仓库真实 `Assets.xcassets/AppBrandIcon.imageset/AppBrandIcon.png`，并预留用户老照片替换位） |
| **配音与声音设计** | **真人自配音预留版**：提供精准到秒的中文解说词、气口停顿、可自定义义工故事槽位、同步字幕轨道，以及「旧机械音 vs 新离线神经女声」听感对比槽位与 FFmpeg 一键混流脚本 |

---

## 2. 仓库核心源码架构索引（Windows 端开发参考）

Windows 端可直接阅读以下仓库内的纯文本 `.swift` 源文件，确保视频中所有 UI 细节、色彩与技术术语 100% 忠于真实实现：

| 模块 | 仓库相对路径 | 视频呈现要点 |
| :--- | :--- | :--- |
| **视觉主题与状态机** | `Models/AppModels.swift` | `AppTheme` 精确色值、会话/日记数据模型、按记录时间/回忆时间双维度排序逻辑 |
| **根布局与全屏右滑** | `ContentView.swift` | 全屏左向右滑呼出侧边栏、26pt Apple 视差位移、悬浮弹窗层级 |
| **零门槛启动与主对话** | `Views/LoginView.swift`, `Views/MainChatView.swift` | 游客模式一键进入、选照确认、**暖橙飞球凝聚升空动效**、可折叠 EXIF 照片顶栏、50/50 完成栏 |
| **语音输入与方言核对** | `Views/Components/VoiceCapableInputBar.swift`, `Views/Components/VoiceTranscriptReviewOverlay.swift`, `Models/Services/SpeechRecognizerService.swift` | 长按语音输入、每次录音重建 `AVAudioEngine` 解决 0Hz 失效、**AI 主动语音方言核对弹窗（洗胡→西湖）** |
| **日记时间轴与详情** | `Views/SidebarDrawerView.swift`, `Views/DiaryView.swift`, `Views/DiaryDetailView.swift` | 记录/回忆双排序、大字号宣纸阅读卡片、一键「听日记」、底部语音/文字再润色、分享 `.docx` |
| **AI 大脑与 5 大技能** | `Models/Services/CommandCodeAIService.swift`, `Models/Services/AISkills.swift`, `Models/Services/PhotoMetadataExtractor.swift` | CommandCode API 接入 `deepseek/deepseek-v4.1-flash`（原生视觉 + Default Thinking）、5 套低 Token `AISkills`、EXIF/GPS 逆地理编码、隐藏记忆标签 `[[MEM:{...}]]` |
| **离线神经语音破局** | `Models/Services/OfflineNeuralTTSEngine.swift`, `Models/Services/TextToSpeechService.swift`, `Views/Components/VoiceSettingsSheetView.swift` | 从机械 `AVSpeechSynthesizer` 升级为 **Sherpa-ONNX + Matcha-TTS 标贝中文女声 (`model-steps-3.onnx`) + Vocos 22kHz + FST 文本正则化**；0 联网/0 密钥/0.2-0.4s 出声/24 条内存 WAV 缓存/8ms 淡入淡出/3 档风格 |
| **纯原生 Word 导出** | `Models/Services/DocxGenerator.swift` | 零第三方库纯 Swift OOXML + IEEE CRC-32 ZIP 构建器，保留原图比例与 14pt 适老排版 |
| **品牌图标素材** | `Assets.xcassets/AppBrandIcon.imageset/AppBrandIcon.png`, `icon.png` | 真实品牌圆角图标，直接用于片头 3D 浮雕、App 界面与片尾定格 |

---

## 3. 视觉设计系统与「明暗双幕」色彩规范

严格提取自 `Models/AppModels.swift` 中的 `AppTheme`：

### 3.1 暖光幕（Light Act — 人文、痛点与 App 演示）
* **画布主色（暖白宣纸）**：`#F9F7F3` (`rgb(249, 247, 243)`)
* **次级暖石表面**：`#F4F1EC` (`rgb(244, 241, 236)`)
* **品牌主色（温润柿红/陶土橙）**：`#D6662B` → 渐变高亮 `#E88040`
* **高对比正文墨色**：`#212633`；次级暖灰 `#73737A`
* **3D 材质与光影**：低粗糙度陶瓷纸张质感地面、柔光三点棚拍（主暖阳 Key Light `3800K` + 顶部柔光箱 + 暖橘轮廓光）、缓慢漂浮的金色尘埃粒子（`InstancedMesh`）、带景深虚化的浮空 3D 拍立得相框。

### 3.2 深邃暗幕（Dark Tech Act — AI 引擎、语音破局与工程架构）
* **光学空间底色（深炭黑）**：`#0B0E14` → 径向微光 `#161B26`
* **神经数据流主光（琥珀金）**：`#E87A3E` + 辉光 Bloom (`UnrealBloomPass`)
* **对比/推理辅助光**：冰蓝 `#4DA6FF`（旧机械音冷硬锯齿波 / EXIF 视觉数据流）、翠绿 `#299E5C`（离线已就绪 / 0 联网状态徽章）
* **3D 材质与光影**：磨砂物理玻璃节点（`MeshPhysicalMaterial` with `transmission: 0.72, roughness: 0.15, ior: 1.45`）、发光贝塞尔脉冲光纤（自定义 GLSL Shader 沿管道流动光点）、实时 3D 声波频谱带。

---

## 4. 全片 7 幕分镜结构与电影级转场设计（2:30 / 150s）

### Act 1：初心与起因 — 义工经历与长辈的情感渴望（`0:00 – 0:22`，22s）
* **核心表达**：基于作者多次参与老年人义工项目的真实体验——长辈抽屉里塞满老照片，心里藏着说不完的故事，最渴望被倾听、把珍贵记忆留下来。
* **3D 画面**：暖白宣纸空间中，数张泛黄 3D 拍立得老照片（`assets/photos/` 可自定义替换，默认内置西湖秋游、家庭团圆饭、桂湾公园等高质量复古画面）缓缓悬浮旋转；时间年份刻度（`1988 · 2005 · 2019 · 今天`）微光串联，部分文字渐淡象征记忆消散的遗憾。
* **动效文字**：`0:04`「在一次次陪伴长辈的义工时光里」；`0:13`「他们最珍贵的，是相册里无人倾听的往事」。
* **高级转场（`0:21 – 0:23`）**：**相框穿镜转场（Match-Cut Dolly Through）**——镜头加速穿透半透明照片框，空间瞬间降温。

### Act 2：时代痛点 — 当最尖端的 AI 把长辈留在门外（`0:22 – 0:40`，18s）
* **核心表达**：前沿大模型产品迭代极快，但复杂注册、小字界面、Prompt 语法和打字门槛筑起数字鸿沟，老年人被悄悄留在 AI 时代门外。
* **3D 画面**：冷灰蓝调空间中，层层叠叠浮现 3D 玻璃拟态的「现代复杂 AI 界面碎片」（密集参数面板、`API Key`、微小键盘、Prompt 提示）造成压迫感；随后一束柿红暖光刺破迷雾。
* **动效文字**：`0:25`「AI 发展日新月异，却离长辈越来越远」；`0:33`「复杂门槛 · 小字打字 · 冰冷交互」（逐项碎裂消散）。
* **高级转场（`0:38 – 0:41`）**：**粒子坍缩凝聚转场（Orb Condensation）**——呼应 `MainChatView.swift` 的真实「暖橙飞球」动效，冰冷控件碎片向中心坍缩，融合为一颗温润发光的柿红 3D 能量球。

### Act 3：破题亮相 — VoxFrame 话影，把尖端 AI 藏进温暖陪伴（`0:40 – 0:52`，12s）
* **核心表达**：把最前沿的多模态 AI 与离线神经语音藏在幕后，留给长辈零门槛的温暖照片对话。
* **3D 画面**：柿红光球在暖白宣纸空间绽放，化作真实 `AppBrandIcon.png` 3D 立体浮雕图标，钛金属边框 **3D iPhone 16 Pro** 优雅升起旋转 30° 面向镜头；屏幕点亮重构的 `LoginView`（**VoxFrame 话影** + 「游客模式进入」）。
* **动效文字**：`0:43` 主标题定版：**`VoxFrame 话影`** / `把最尖端的 AI，变成最懂长辈的陪伴`。
* **高级转场（`0:51 – 0:52`）**：**平滑推镜聚焦（Smooth Orbit Lock-In）**——手机平滑左移至黄金分割位，右侧展开毛玻璃注解卡。

### Act 4：主界面与核心用法全景演示（`0:52 – 1:26`，34s）
* **3D 手机屏幕动态脚本（100% 程序化 `CanvasTexture` 复刻真实 SwiftUI）**：
  1. **`0:52 – 1:00` 零门槛进入与选照看图**：点击「游客模式进入」→ `MainChatView`（「你好，陈阿姨！今天想聊点啥？」）→ 选中「2019 年秋 · 杭州西湖」老照片 → 复刻**暖橙飞球凝聚升空动效** → 顶部展开可折叠照片卡片与 EXIF 胶囊（`2019年10月18日 · 浙江省杭州市西湖区`），AI 温柔夸赞并核对时间地点。
  2. **`1:00 – 1:11` 长按语音 + AI 主动方言核对（杀手级适老亮点）**：`VoiceCapableInputBar` 变柿红声波胶囊 → 松手弹出 `VoiceTranscriptReviewOverlay`（「核对一下您刚才的话」），以 **3D 分层悬浮卡片（Parallax Layer Lift）**浮出屏幕表面 12cm；展示将方言错字「洗胡 / 冬破肉」经 AI 温柔口头提问后，长辈按住回答即瞬间绿色高亮修正为「西湖 / 东坡肉」。
  3. **`1:11 – 1:19` 多轮倾听 → 50/50 暖心收尾 → 自动成文**：底部亮起 `差不多就这么多信息了 | 补充更多信息` 50/50 栏 → 一键生成《2019年秋 西湖漫步》并展示直达卡片。
  4. **`1:19 – 1:26` 侧边抽屉与图文日记详情**：全屏右滑拉开 `SidebarDrawerView`（26pt 视差位移）→ 进入 `DiaryView`（记录时间 / 回忆时间双维度排序）→ 切入 `DiaryDetailView`（大字宣纸排版、「听日记」、分享 `.docx`、底部语音再修改）。
* **高级转场（`1:25 – 1:27`）**：**芯片潜入转场（Acoustic-Core Dive）**——镜头推向 3D iPhone 扬声器微孔，机身化作半透明 X-Ray 拆解，背景瞬间由暖白宣纸坍缩切入**深邃炭黑 + 琥珀金 3D 光学空间**。

### Act 5：硬核科技 I — CommandCode + DeepSeek V4.1 Flash 多模态记忆架构（`1:26 – 1:50`，24s）
* **3D 架构可视化（暗幕 · 磨砂物理玻璃节点 + GLSL 发光脉冲光纤）**：
  * **输入层**：ImageIO 提取 **EXIF 时间 + GPS 逆地理编码**（`PhotoMetadataExtractor`）+ 等比缩放 1024px JPEG Base64 图像流 + 语音文本流。
  * **核心算力核**：立体发光核心 **`CommandCode API`** → **`DeepSeek V4.1 Flash (Native Vision + Default Thinking)`**。
  * **环绕 5 大低 Token 适老化 `AISkills` 卫星模块**：
    1. `Skill 1` 首看夸赞与时间地点核对
    2. `Skill 2` 温柔追问 + **记不清时的视觉线索贴心推测**（绝不逼问）
    3. `Skill 3` 第一人称温暖回忆录写作
    4. `Skill 4` 对话式日记增量润色
    5. `Skill 5A / 5B` 方言语音主动体检与口头纠错
  * **记忆沉淀层**：实时剥离回复末尾隐藏结构化标签 **`[[MEM:{time, location, people, facts}]]`**，织成金色动态记忆图谱（长辈口述永远优先于机器 EXIF）。
* **高级转场（`1:49 – 1:51`）**：**光纤顺流追焦（Data-Stream Whip Pan）**——镜头沿琥珀色光纤高速滑移至手机端侧声学核心。

### Act 6：硬核科技 II — 语音音色破局（从机械生硬到温暖人声）+ 纯本地工程（`1:50 – 2:16`，26s）
* **三段式视觉与听感高潮**：
  1. **`1:50 – 1:58` 痛点直击（Before）**：冰冷锯齿 3D 波形标注 **`旧方案：系统 AVSpeechSynthesizer`**（机械电子感重 · 未装增强包音色差 · 云端方案有延迟/隐私/密钥门槛）；`1:56–1:59` 预留 2.5s 旧机械音对比槽位。
  2. **`1:58 – 2:10` 架构破局（After — 100% 端侧离线神经语音管线）**：金色波纹将锯齿波重塑为丝绸 3D 流体声波带，立体展开 **`FST 文本正则化（date/number/phone.fst）` → `Sherpa-ONNX` → `Matcha-TTS 标贝中文女声（model-steps-3.onnx）` → `Vocos 22kHz 神经声码器`** + 8ms 淡入淡出 & 峰值归一化；核心指标大字悬浮：**`100% 本地离线`** · **`0 联网 / 0 密钥`** · **`0.2–0.4s 极速出声`** · **`24 条内存缓存 0ms 重播`**，浮现 `VoiceSettingsSheetView` 三档风格卡；`2:06–2:11` 预留 4.5s 真实 Matcha-TTS 温暖女声对比槽位。
  3. **`2:10 – 2:16` 端侧可靠性与纯原生 `.docx` 导出**：右侧亮出两张工程彩蛋卡——① 每次录音重建 `AVAudioEngine` 攻克 iOS 切换 TTS 后 0Hz 失效；② 纯 Swift 零依赖 OOXML + IEEE CRC-32 ZIP `.docx` 生成器（保留原图比例与 14pt 大字排版）。
* **高级转场（`2:15 – 2:17`）**：**文档破屏回归日光（Paper Unfold to Daylight）**——发光 3D `.docx` 文档展开为真实暖纸书页，背景由深炭黑平滑回暖至宣纸日光。

### Act 7：温暖尾声与愿景定格（`2:16 – 2:30`，14s）
* **3D 画面**：多篇图文日记与拍立得照片汇聚成发光时间轴长廊，3D iPhone 落回黄金位；屏幕淡入纯净暖白，真实品牌浮雕与大字定格：
  * **`VoxFrame 话影`**
  * `通过照片对话，让每一段珍贵往事，都被温柔留存`
  * 底部技术栈致谢：`SwiftUI · DeepSeek V4.1 Flash (CommandCode) · Sherpa-ONNX Matcha-TTS · Vocos 22kHz`
* 最后 2 秒柔和淡出至暖白宣纸 `#F9F7F3`。

---

## 5. 真人自配音中文解说词与时间轴脚本

> **配音建议**：按每分钟约 **190–210 字** 语速录制，每幕间保留 1.0–1.5s 气口；`[可自定义]` 处可填入具体义工经历。

| 时间码 | 幕次 | 建议真人中文旁白词（同步字幕来源） | 声音/音效与 BGM 提示 |
| :--- | :--- | :--- | :--- |
| `0:00 – 0:21` | **Act 1 初心** | 「在过去做老年人义工的经历里，[可自定义：比如在社区/养老院陪伴爷爷奶奶时]，我常发现，长辈们最珍贵的宝贝，往往是一沓泛黄的老照片。[停顿 0.8s] 他们心里藏着讲不完的故事，非常渴望被倾听、被记住；可很多珍贵的细节，正随着时间悄悄淡去。」 | 温暖独奏钢琴切入（-16 LUFS）；微弱纸张翻动与快门 SFX |
| `0:22 – 0:39` | **Act 2 痛点** | 「另一方面，今天的 AI 技术已经非常尖端，但复杂的账号注册、密密麻麻的小字和冰冷的打字交互，却把大多数老年人挡在了门外。[停顿 0.6s] 难道最前沿的科技，只能属于年轻人吗？」 | 钢琴短暂悬停，轻微低频脉冲与玻璃提示音 |
| `0:40 – 0:51` | **Act 3 亮相** | 「带着这个想法，我设计并开发了 **VoxFrame 话影**——一款专为长辈打造的 AI 照片回忆录软件，把最尖端的 AI 藏在背后，只留下最温柔、零门槛的陪伴。」 | 能量球凝聚低沉 Whoosh + 暖和弦回归 |
| `0:52 – 1:11` | **Act 4 用法(上)** | 「打开话影，长辈无需繁琐登录，一键就能进入暖纸大字界面。选一张珍藏的照片，系统会自动读取拍摄时间与地点，AI 像贴心晚辈一样先夸赞画面细节，再陪您慢慢聊起往事。[停顿 0.6s] 长辈只需按住输入框说话；更贴心的是，考虑到方言口音容易识别出错，松手后 AI 会主动用语音向长辈核对疑似错字，长辈口头应一声就能自动改准。」 | 轻快交互 Click、弹窗微风 SFX |
| `1:11 – 1:25` | **Act 4 用法(下)** | 「聊得差不多了，点一下完成，AI 就会把刚才的对话与原图自动整理成一篇温暖的图文回忆录。[停顿 0.5s] 在日记列表里，可以按记录时间或回忆时间回溯往事，随时用语音继续修改，或者一键听日记、导出分享给家人。」 | 书页舒展音 + 深潜低通滤波 Whoosh 切入暗幕 |
| `1:26 – 1:49` | **Act 5 AI 架构** | 「在极简温暖的界面之下，是一套严谨的现代 AI 工程架构。[停顿 0.5s] 我们通过 CommandCode 接口接入具备原生视觉与深度思考能力的 **DeepSeek V4.1 Flash**，结合五套专为适老场景设计的低 Token 技能模块——就算长辈一时忘了照片的年份地点，AI 也会根据衣着季节与画面线索温柔推测，绝不让长辈为难；同时在后台通过隐藏结构化标签，持续沉淀人物、时间与关键记忆点。」 | 温润电子弦乐 + 清脆脉冲粒子 SFX |
| `1:50 – 2:15` | **Act 6 音色破局** | 「而在语音体验上，我们曾遇到一个核心痛点：早期直接调用系统默认语音，音色机械生硬，长辈听着很冰冷——」<br/>*【`1:56–1:59` 停顿 3 秒，播放旧机械音对比片段】*<br/>「为了彻底解决这个问题，我们在手机本地完整集成了 **Sherpa-ONNX 推理引擎**、**Matcha-TTS 标贝中文神经女声**与 **Vocos 声码器**，实现百分之百离线、零联网、0.3 秒极速合成温暖人声——」<br/>*【`2:06–2:11` 停顿 5 秒，播放 Matcha-TTS 真实温暖女声片段】*<br/>「此外，项目还攻克了端侧录音路由切换失效难题，并用纯 Swift 零依赖实现了标准 `.docx` Word 文档封装，让珍贵回忆能真正打印成册。」 | 2.5s 旧机械音 vs 4.5s Matcha-TTS 真实温暖女声对比高光 |
| `2:16 – 2:30` | **Act 7 尾声** | 「科技不该制造隔阂，而应该传递温度。[停顿 0.6s] **VoxFrame 话影**，希望能借最前沿的 AI，为长辈留住一生最闪亮的时光。感谢观看。」 | 钢琴主旋律温暖收束、自然淡出 |

---

## 6. Windows 端 Three.js 视频工程目录与执行规范

```text
promo-video/
├── VIDEO_PRODUCTION_PLAN.md               # 本规划与交接文档
├── package.json                           # three, vite, playwright, typescript
├── index.html                             # 1920x1080 画布容器 + 中文字体
├── assets/
│   ├── photos/                            # 预留：可放入真实老照片（默认内置程序化替代图）
│   ├── audio/
│   │   ├── voiceover_user.wav             # 真人中文旁白（后期替换）
│   │   ├── tts_old_robotic.wav            # 对比样音：旧机械系统音
│   │   ├── tts_new_matcha.wav             # 对比样音：Matcha-TTS 标贝女声
│   │   ├── bgm_warm_piano.mp3             # 背景轻音乐
│   │   └── sfx/                           # 转场与交互音效
│   └── subtitles/script_zh.json           # 同步中文字幕时间码
├── src/
│   ├── main.ts                            # 暴露 window.__seekToTime(t) + 预览播放器
│   ├── core/                              # timeline.ts, cameraRig.ts, lightingSystem.ts, postProcessing.ts
│   ├── models/                            # iPhoneModel.ts, polaroidGallery.ts, archNodes3D.ts
│   ├── ui-canvas/                         # appScreenRenderer.ts, overlayHUD.ts, screens/*.ts
│   └── scenes/                            # act1Origin.ts .. act7WarmFinale.ts
└── scripts/
    ├── render-video.mjs                   # Playwright (D3D11 GPU) 确定性 9000 帧管道直连 FFmpeg
    ├── generate-matcha-demo.py            # 可选：调用 sherpa-onnx 生成真实 Matcha-TTS 试听 WAV
    └── mux-audio.ps1                      # PowerShell FFmpeg 一键混音（含 BGM 自动 Ducking）
```

### 关键工程约束
1. **纯时间确定性驱动**：禁用 `requestAnimationFrame` 与 `Date.now()` 推进动画，统一由 `window.__seekToTime(t)`（`t = frame / fps`）驱动场景、Shader `uTime`、粒子、Canvas UI 与字幕。
2. **Windows Direct3D 11 硬件加速**：Playwright 启动 Chromium 时使用 `--use-gl=angle --use-angle=d3d11 --enable-webgl --ignore-gpu-blocklist`，通过 `image2pipe` 流式写入 FFmpeg `stdin` 编码为 `CRF 16`、`yuv420p`、`60fps` MP4，避免几十 GB 临时图片占用磁盘。
3. **验证阶梯**：
   * `npm run dev` 交互预览（带进度条与 1–7 幕快捷键）
   * `--keyframes-only` 导出 14 张关键帧静图审核构图、配色与中文字体
   * `--fps 24 --scale 0.5` 快速出低清样片对口型与旁白气口
   * 全量 `1920x1080 @ 60fps` 出母带 + `mux-audio.ps1` 混音输出最终成品（`-14 LUFS`）。
