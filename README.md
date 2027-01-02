# RotenoIOS — Roteno 的 iOS 原生重写（与 Android 版规则/界面一致）

纯 Swift + UIKit + CoreGraphics/CoreText + AVFoundation + CoreMotion 的原生 Xcode 工程，
不存在任何跨平台框架/第三方依赖，也不含任何外部作者/生成器署名。
1pt = 1dp，所有尺寸、配色、判定常量、计分/评级/血条公式与 `E:\Roteno`（Android 原生 Java 版）逐项对应。

## 目录

```
RotenoIOS/
├─ builder.json                      ios-builder 云构建配置（scheme=Roteno, bundleId=com.roteno.ios）
├─ .github/workflows/
│   ├─ ios-build.yml                 builder v0.11.0 init 生成：GitHub Actions macOS 构建未签名 .ipa
│   └─ ios-share.yml                 builder v0.11.0 init 生成：模拟器共享（可选）
├─ Roteno.xcodeproj/                 Xcode 工程（objectVersion 54，含共享 scheme Roteno）
└─ Roteno/
    ├─ App.swift                     @main AppDelegate / SceneDelegate / RootViewController（↔ MainActivity）
    ├─ Info.plist                    横屏 App、Scene 配置、启动屏底色 LaunchBg、不加密声明
    ├─ Assets.xcassets/              AppIcon（单张 1024 通用图标）、LaunchBg 颜色
    ├─ Resources/
    │   ├─ audio/                    astral_drift / neon_pulse / crystal_orbit（.wav，与安卓同一份素材）
    │   ├─ charts/                   12 张内置 .rot（3 曲 × 4 难度）
    │   ├─ sfx/                      10 个打击/界面音效 .wav
    │   ├─ notes/                    11 张音符贴图 png（含 star_gold / star_accent）
    │   └─ fonts/                    RobotoCondensed-Bold/Regular.ttf（数字窄体字形）
    ├─ Ui.swift / UiExt.swift        配色、字体、CoreText 文本、路径/圆弧/渐变/切角矩形绘制
    ├─ Models.swift                  NoteData / ChartData / RotChartParser（.rot 解析校验）/ Res（资源读取）
    ├─ SongLibrary.swift             SongEntry / SongLibrary（内置曲、导入谱面、按曲分组合并、逐难度删除/恢复）
    ├─ Settings.swift                Settings（延迟/反转/音效开关）/ Records（最佳成绩）/ PracticeConfig
    ├─ AudioEngine.swift             AVAudioEngine+AVAudioPlayerNode PCM 播放，播放头换算游戏时钟、倍速与窗口切片
    ├─ Sfx.swift                     16 节点轮转音效池（AVAudioPCMBuffer，支持变调/音量）
    ├─ Sprites.swift                 音符/命中/星芒贴图（CGImage）加载与绘制
    ├─ RotationInput.swift           CoreMotion 设备姿态 → 绕重力轴偏航角 → 谱面旋转；拖动作等效输入
    ├─ SongSelectView.swift          选曲界面（↔ SongSelectView.java）：列表/曲绘/难度/设置/导入/练习/删除各面板
    ├─ CalibrationView.swift         延迟校正助手（听音点击 6 次自动测延迟 + 双线重叠节拍可视化 + 滑杆微调）
    └─ GameplayView.swift            游玩界面（↔ GameplayView.java）：绘制、六类音符判定、血条、连击、暂停、结算
```

## 与 Android 版的对应关系

| Android (`E:/Roteno/app/src/main/java/com/roteno/game/`) | iOS (`Roteno/`) |
| --- | --- |
| `MainActivity` | `App.swift`（`RootViewController` 容器 + `UIDocumentPickerViewController` 导入文件） |
| `SongSelectView`（1913 行） | `SongSelectView.swift`（约 1760 行，四套面板 + 列表 + 面板绘制全量移植） |
| `GameplayView`（1925 行） | `GameplayView.swift`（约 1700 行，绘制/判定/结算全量移植） |
| `SongLibrary` / `SongEntry` | `SongLibrary.swift`（索引 `Documents/charts/chart_index.json`、删除记录 `chart_deleted.json`，文件名仍为 `<曲名>_<hex(key.hashCode()&0xFFFF)>_d<难度>.rot`） |
| `RotChartParser` / `ChartData` / `NoteData` | `Models.swift`（同样的 JSON 校验文案与宽松取值语义） |
| `Ui` / `UiDp` | `Ui.swift` / `UiExt.swift` |
| `Settings` / `Records` / `PracticeConfig` | `Settings.swift`（`UserDefaults` 存 `roteno_settings.*` / `roteno_records.r_<id>_<diff>`） |
| `AudioEngine` | `AudioEngine.swift`（WAV 解码、窗口切片、线性重采样倍速、播放头时间、节拍器兜底音轨） |
| `Sfx` | `Sfx.swift` |
| `Sprites` | `Sprites.swift`（贴图直接取自安卓包内同一批 PNG） |
| `GyroController` | `RotationInput.swift`（`CMMotionManager` deviceMotion 四元数 → 相对起始姿态的 swing-twist 扭转角；任意倾角下 1° 手机转动 = 1° 画面，无灵敏度倍率） |
| `DebugShot` / `SnapReceiver` | 未移植（安卓侧仅调试用的截屏/快照通道；iOS 保留 `GameplayView.AUTOPLAY`、`FORCE_DRAG`、`debugSetRotation`） |

规则常量全部照搬：判定窗（Tap ±40/±80/±130/早 -170ms；Flick +80/+130；Slide ±130；Catch −170..+80ms & 11°/16°/25°；Rotate −170..+130ms & 250/200/100°/s）、
血条（Perfect+ 非 Slide +200/单位、Slide Perfect+ +50/单位、Perfect +200/单位、Miss −3% 或 Slide −0.75%，70% 通关）、
分数 `floor(1e6/(0.25S+O) × (1.01·ppNonSlide + perfect + 0.2525·(good+ppSlide)) + 1e-6)`、评级 EX+…F、FC/AP 灯、连击中央菱形（≥10 显示）、
结算成就（†All Perfect† / All Perfect / Full Combo / Clear / Fail）与横竖屏两套结算卡、练习模式分段+倍速切片。

## 构建与安装

云构建已打通（GitHub Actions macOS runner 上 `xcodebuild` 归档，未签名导出）：

- 仓库：<https://github.com/WZNZS/Roteno>（公开仓库，Actions 免费；`main` 为源码，构建配置见 `builder.json`：`ios.configuration = Release`）
- 构建命令（在工程目录）：`builder ios build --unsigned --timeout 45m --output E:\iOSDev\ipa`
- 最新产出：`E:\iOSDev\ipa\RotenoIOS-499c7949.ipa`（Release 配置，11.7 MB，`Payload/Roteno.app`；bundle id `com.roteno.ios`，最低 iOS 14.0，仅横屏，`CFBundleDisplayName = Roteno`；内含 3 首 wav、12 张 .rot、10 个 sfx、15 张 png、2 个 ttf）
- 已修问题（云构建 + 真机截图反馈）：
  1. `AVAudioFormat(standardFormatWithSampleRate:channels:)` 是可失败初始化器需 `!`（AudioEngine/Sfx）；
  2. `CGContext` 没有 `textDrawingMode` 属性，改用 `ctx.setTextDrawingMode(.stroke/.fill)`（Ui.swift）；
  3. CoreText 文字上下颠倒：UIKit `draw(_:)` 上下文 y 轴向下，`ctx.textMatrix` 需设 `CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 0)` 翻转字形（Ui.drawText，一处修复全局生效）；
  4. 横屏刘海/灵动岛遮挡：SongSelectView 与 GameplayView 读取 `safeAreaInsets.left/right/bottom`，列表/工具栏/右侧面板/开始按钮/HUD/进度条/结算卡/暂停面板全部收进水平安全区（无刘海设备 inset=0，与安卓布局一致）。
  5. 音符近大远小（第一版线性缩放，已在第三轮改为原版透视，见下）；
  6. 圆盘比例对齐原版（按原版 iPhone 实机截图测得 R = 0.36 × 屏宽、圆心为整屏中心）：`applyLayout` 改为 `cx = W/2, cy = H/2, R = W*0.36`；
  7. 删除灵敏度调节：设置面板去掉「旋转灵敏度」分段控件，`RotationInput` 去掉 sensitivity 倍率，`Settings` 移除 `gyro_sensitivity`；
  8. 新增延迟校正（按示范视频实现 `CalibrationView`）：设置 → 延迟校正助手 → 听到拍音点击圆钮 6 次（取中间 4 次均值为延迟）→ 结果页两条竖线每拍重叠时响重音，可 −/+5ms、拖滑杆或重试，结束校正写入 `audioLatency` 并应用于 AudioEngine 判定时间轴。

### 第三轮真机反馈修复（陀螺仪倾斜变慢 + 近大远小变形）

**1. 越往垂直方向越慢、转得不顺手 → `RotationInput.swift` 改为「相对起始姿态的屏幕法线扭转角」**

- 旧实现取四元数的 Euler-ZYX 偏航角：手机平放时 1:1；但倾斜/立起来后，绕竖轴的自然转动被投影到屏幕平面，有效角速度只剩 `cos(倾角)`（数值验证：30°→0.89、45°→0.74、60°→0.54、75°→0.28、85°→0.10），越接近垂直越转不动——这就是「越往垂直方向越慢、不顺手」。
- 新实现：以开局姿态 `q0` 为基准求相对旋转 `q_rel = q ⊗ q0⁻¹`，取绕设备 z 轴（屏幕法线）的扭转角 `2·atan2(z, w)`。数值验证：绕竖轴（指南针式）与绕屏幕法线（方向盘式）两种转法在任意倾角下都严格 1:1（立起 80° 仍为 40°→40°）；设备自身俯仰/横滚不串入（40°→0°）；无万向节锁；相对姿态求解不靠积分，长时间不漂移。
- 手感：一阶平滑时间常数由 45ms（`k = dt·22`）降到 12ms（`k = 1 − e^(−dt/0.012)`），采样 120Hz；`RotationInput.spinRate()` 直接给出陀螺仪绕屏幕法线的角速度（顺时针为正，与 invert 无关），`GameplayView.update` 的 `devSpin` 改用它，Rotate 音符转速判定不再被平滑拖低。

**2. 近大远小变形 → 还原原版透视映射**

- 对原版截图里 8 个连续音符环做测量（圆心、外径）：距圆心距离 `r` 的倒数与编号严格线性，且外径 `d ∝ r`（`d/r = 0.45~0.47` 恒定）→ 原版是**真透视**而非线性缩放：
  `r(p) = R · s / (1 − (1 − s)·p)`，`s = 0.25`（第四轮实测修正为 `s = 0.11`，见下；出生在 `0.25R`、大小为判定圈处的 25%，`p=1` 到判定圈，过圈后迅速加速飞出屏幕）。
- 旧实现 `scale = 1.7 × p`、`r = p × R` 是匀速线性锥：圆心处缩成 0，中段（p≈0.5~0.75）音符比原版大 1.4~2.2 倍、与位置的比例关系不对，所以看起来「变形」。
- 新实现 `perspectiveRadius(p)` / `perspectiveScale`：位置与尺寸共用同一透视因子，`drawNotes`、BothTap 连线、Rotate 扩散环、边缘方向提示全部改用该半径；判定圈处尺寸保持 `NOTE_PERSPECTIVE = 1.7` 不变，命中特效基准不变。

### 第四轮：近大远小改成原版绝对值（`d = 0.457·r`，出生点 0.11R，出生→判定圈放大 9 倍）

- 第三轮只改了「半径随时间」的映射，尺寸仍是 `× min(W,H)` 旧基准且出生点取了 0.25R：判定圈处白环直径只有 `0.32R`（原版 0.457R），出生到判定圈只放大 4 倍（原版 9 倍）→ 近的没「大」、形变也不够猛，所以看着没变形。
- 原版实测（截图 8 枚等时距音符，编号 k=0…7）：`1/r` 与 k 严格线性、外推 r→∞ 落在 k=8.05，最左一枚 `r = 0.111R`；同时 `d/r` 恒定 0.450~0.467（均值 **0.457**，含 0.83R 处的大音符）。即 `s = 0.111`、`Δ = 0.14·travelTime`，公式 `r(p) = R·s/(1−(1−s)p)`。
- 新实现：`NOTE_SPAWN_R = 0.11`（原 0.25）；`size = NOTE_D_RATIO(0.457) × r / NOTE_RING_FILL(0.927)`（`NOTE_RING_FILL` 为贴图外白环占短边贴合框的比例，tap.png 230/248），不再依赖屏幕宽高比。
- 效果（iPhone 横屏 852×393，`R = 307`）：出生 0.11R 处直径 15pt → 判定圈 140pt（0.457R，占屏高 36%），放大 9 倍；半径曲线附 `Δ=0.14` 的等时距链复现原版截图（r/R：0.111/0.128/0.150/0.181/0.227/0.306/0.469/1.0），模拟渲染见工作区 `mock_chain_s011.png`。
- 命中特效基准 `base = 0.457·R / 0.927` 与判定圈处音符等大；顺带核对原版判定圈处音符为**正圆**（官方教程截图 154×161、反馈截图 224×227，宽高比 0.96~1.01，非椭圆），未做非等比拉伸。

给别人用（免费分享包，已打好，在 `E:\iOSDev\share\`）：

- `RotenoIOS-轻量包.zip`（60.3 MB）：ipa + Sideloadly 安装器 + 安装说明（对方电脑已有 iTunes 时用）。
- `RotenoIOS-完整包-含iTunes.zip`（253.4 MB）：再加 Apple 官方 iTunes 12.13 独立版（对方电脑没有任何 Apple 驱动时用）。
- 收件人流程：装 iTunes → 装 Sideloadly → 数据线连 iPhone 并信任 → 拖 ipa 进 Sideloadly → 填自己的免费 Apple ID + 验证码 → Start → 手机「设置 → 通用 → VPN与设备管理 → 开发者 App」信任 → iOS 16+ 打开开发者模式。7 天到期后连同一台电脑点一次 Start 重签即可（详见包内 `安装说明.txt`）。

剩余需本人操作：

1. **签名安装**：手机插本机 USB，运行 `E:\iOSDev\tools\Sideloadly\sideloadly.exe`，把 `E:\iOSDev\ipa\RotenoIOS-499c7949.ipa` 拖入，Apple ID 填本人账号点 Start；首次需在 iPhone「设置 → 通用 → VPN与设备管理」信任证书。
2. **真机验收**：文字是否正向、圆盘比例、音符近大远小、陀螺仪 1:1 旋转手感、设置里的延迟校正（6 次点击后双线重叠响重音、滑杆微调）、六类音符判定与结算；有问题再修后重跑 `builder ios build --unsigned` 替换 ipa。

## 调试开关

- `GameplayView.AUTOPLAY`（静态变量，默认 `false`，每次进入游玩会被重置为 `false`）：自动全 Perfect+ 演奏，用于验证判定→计分→血条→结算链路。
- `GameplayView.FORCE_DRAG`：强制允许手指拖动旋转谱面（无陀螺仪或模拟器上验证用）。
- `GameplayView.debugSetRotation(_:)`：直接设定谱面角度。
### 第五轮：拉伸修正——入场正圆、过圈渐拉宽 + 串向光柱（实测复核）

- 重新逐枚精测：入场音符为**正圆**（判定圈处 224×224、次环 148×152，宽高比 1.00~1.03），此前「1.15 径向拉伸」是网格放大图上的误读，已撤销。
- 拉伸发生在**飞过判定圈之后**：过圈音符沿半径方向越拉越宽（原版 p≈1.06 的过圈大音符宽 ≈1.24× 切向）。实现 `FLY_STRETCH=4`：`stretch = 1 + 4·(p−1)`，切向始终 = 0.457·r。已判定的 Tap/Both 不再消失，而是继续加速飞出盘外（越飞越大、自然离屏），`perspectiveRadius` 截断改为 p≤1.115（r→∞ 前）。
- **串向光柱**：同车道相邻音符之间的高亮蓝色连接束（原版实测 RGB≈0,147,255、厚度 ≈0.14×音符切向高度、由外向内渐细，双层描边：α0.30×2.1 宽 + α0.88 实芯）。Tap/Both 不再画旧的扇形轨道光束。
- 遮盖关系（原版）：**大的盖小的**——可见音符按半径从大到小排序绘制，外圈大音符压住内圈小音符（原先按谱面顺序画，小音符反盖在大音符上）。
- 新增 `Sprites.drawAniso`（各向异性绘制）：音符贴图随盘面旋转（deg=屏幕角+90，耳朵/中央光条垂直于半径方向），入场正圆、过圈沿径向拉伸。
- 音符间距说明：原版等时距音符 Δ≈0.06·travelTime（此前的 0.14 是归一化基准选错所致，仅影响模拟图，游戏内间距来自谱面数据，不受影响）。


### 第六轮：官方 APK 逆向——渲染模型整体对齐（完全照搬原版）

- 用户提供官方包《旋转音律_3.1.0.apk》（Unity IL2CPP）。工具链：Il2CppDumper 6.7.46（dump.cs / script.json / DummyDll）+ UnityPy 1.25.3（bundle 场景/贴图全量可读）+ capstone（ARM64 反汇编）。
- **运动模型（反汇编 MovementTypeDefaultNewNoFadeSpawn + RhythmGame.unity 场景）**：
  - 判定圈半径 **5.0**（z=0 平面，get_HitCircleRadius 硬编码）；音符出生半径 **2.5**、z=**20**（GetNoteStartPosition）；
  - 位置线性插值（GetNotePosition = lerp(start,end,p)），世界尺寸恒定（GetNoteScale 不随 p）——**近大远小全部来自真实透视**；
  - 场景相机 FOV **90°**、z=**-3.2**（直接读场景 Camera 组件）；
  - 屏幕半径比 = **0.5(1+p)·3.2 / (3.2 + 20(1−p))**（与 8 枚实测音符比例逐点吻合，p=1.16 时 depth→0 音符冲出屏幕）；
  - NoFadeSpawn：音符全程不透明（alpha 恒 255，"修复了平面音符移动模式被移除"即 3.1.0 的移动模式设置 Mode3D/Mode2D）。
- **轨道光柱 = TrackGuideManagerV2**：360 度每度一条、音符按 **±7.5°（15° 全宽）** 分配楔形 MeshRenderer（1DegTrackGuide），从圆心画到音符当前位置（UseNotePositionForTrailRender），音符判定前 **1.5s** 出现（TrackGuideAppearTime）、**0.1s** 淡入，sortingOrder **-20001** 垫底。
- **遮盖关系**：音符是 3D 对象按深度排序——越大（越近）越后画，自动"大的盖小的"。
- **判定文字**：原版命中显示 PERFECT+/PERFECT 等竖排评级文本（金币色、斜体、描边），已在 drawFx 中以原生文本复刻（P+ 金 / P 银 / GREAT 绿 / MISS 红）。
- 皮肤资源结构：NoteSkinSO（circular/circularlegacy/flat/long/classic）含 tilt3d、extraScaleValue=1.2 字段；命中特效、判定贴图由皮肤 SO 的 particlePrefabCollection 提供、官方音符预制体实锤（TapNote scale=(-1.7,1.4)：白环径向:切向=1.214 恒定、X 镜像、无过圈附加拉伸；Tap 精灵 260×260@PPU120=世界 2.1667）、官方 Rotate 配色（右/顺时针 #FF3380、左/逆时针 #55DFFF、spawnCircleRadius=3.0）、官方 RANK-01~10 徽章（709×709，EX+/EX、S+/S 共图）、Score Back 分数底板已接入（EX→01、S→03、A→05、B→06、C→07、D→08、E→09、F→10）、官方 Slide 刀形接入 Hold（圆环对齐判定半径、光刃拖向圆心）、Rotate 环对齐官方 30 段雪佛龙平铺。
- 逆向工作目录：E://Roteno//official（ext/libil2cpp.so、global-metadata.dat、dump.cs、bundle 场景 JSON、提取贴图）。

### 第七轮：官方 MuMu 实机对照——界面观感整体重对齐

- 把官方 APK 装进 MuMu（adb 安装 + TapTap 登录）截取真实游玩画面逐项对照（截图存 E:////Roteno////official////shots////）。
- 背景：由暗棕色平面改为**盘内星空星云 + 地平线暖光**（垂直渐变 + 底部橙色辉光 + 左上星云微光，裁剪进判定圆），盘外深蓝夜色；星空不再随盘面旋转（官方确认）。
- 判定圈：左右两侧补上**白色双弧括弧**（官方标志性元素）。
- 光轨：楔形由饱和蓝改为**柔和白蓝双层**（α0.20/0.16）+ **中央细亮线**（官方光轨中轴线，α0.85 白 + 光晕）。
- 中央菱形 = 纯暂停键（深色 + 白色双杠，点击暂停），连击数移到**右下角大数字**（官方位置），底部改屏幕最下沿青色进度条；移除右上暂停按钮；分数去掉两侧短横。
- 新增沿轨道的灰色 MISS 标记（失误音符角度处，1s 淡出）；音符新增青色辉光（越近判定圈越亮）。
- 构建 RotenoIOS-499c7949.ipa。

### 第八轮：Rotate 箭头修复——官方 RotateRing 原图

- 用户指出渲染图里的"倒三角"可疑。排查发现 app 里的 rotate_red/blue.png 切片 **alpha 全 0**（图集切片失败），真机上箭头一直是隐形的，此前渲染图里的三角是程序兜底画的。
- 从官方包提取真正的箭头贴图 RotateRing（103×200，自带粉红渐变的柔和雪佛龙），蓝版按官方 #55DFFF 做亮度映射生成。
- drawRotateNote 改为官方平铺方式：30 段（_MainTex tiling Y=-30），每段 200px 对应切向弧长 2πr/30、103px 对应径向厚度，尖端指向旋转方向（cw=粉顺时针 / ccw=青逆时针）。
- 同时校准 HUD 比例（Ui.dp=density 1.0=pt）：中央菱形 dp(56)→dp(38)、连击 dp(42)→dp(30) 右下、分数 dp(19)→dp(14)；音符辉光改径向渐变；判定圈去掉常驻红色底晕（只保留 Miss 瞬间红闪）。
- 构建 RotenoIOS-499c7949.ipa。

### 第九轮：光柱辉光按官方实机逐像素校准

- 用户反馈"音符中的光柱差太多""辉光有一段没有"。用官方实机截图（pg_6、教程 CATCH 页、参考图 bf2399bd）逐像素测量后重做：
- 楔形辉光：半角 7.5°→**10.7°**（底宽对齐音符切向高度），透明度 α0.10→**三层渐变 0.30/0.18/0.08**（内亮外柔的光锥，官方实机明显可见），恒定亮度不沿长度衰减。
- 细亮线：α0.85→**0.42**（官方实测白蓝 42%），**贯穿整条直径**——过圆心后远半段 0.26 渐隐（官方如此）。
- 渲染图中额外的 Hold 长光束为模拟图自加，官方无此元素（app 代码本就没有）已从预览移除；Hold 音符只保留官方刀形贴图自带的短光刃。
- 构建 RotenoIOS-499c7949.ipa。

### 第十轮：光柱结构按官方实机重做——贯穿直径的轨道线 + 张到判定圈的楔形

- 用户反馈"这么多没串音符的白条"。用官方实机截图逐像素重测后发现此前把结构理解错了：
- **楔形光束**：不是"圆心→音符当前位置"，而是**顶角在圆心、宽度∝半径、一直张到判定圈**——音符骑在光束中间，光束永远到达判定圈（教程页音符贴近圆心时光束依然贯穿到圈）。盘面半角实测约 9.7°（GUIDE_HALF_DEG 10.7→9.7）。
- **轨道细线**：不是"圆心→音符 + 圆心→反向 r 长度"，而是**一整条贯穿直径的直线**——两端到判定圈外缘、恒定亮度（0.42 核心 + 0.14 光晕），反向延长线与近段等亮，音符骑在线上，中段被暂停菱形压住（绘制顺序已正确）。
- **判定后轨道立即消失**：命中/MISS 后不再画光柱与细线（官方 TrackGuide 预制体随音符判定回收），不再有"线还在、音符没了"的残影。
- 构建 RotenoIOS-257dbf7.ipa。

### 第十一轮：Catch 轨道/捕捉区按官方重做

- 用户问"catch 音符有做吗"并发来官方教程页与实机截图。判定逻辑此前已有（转动盘面让音符进入左右捕捉区），但视觉是自创的粉弧刻度，与官方完全不同，按截图重做：
- **品红蝶形光束**：顶角在圆心、宽度∝半径，沿 Catch 轨道两个方向各张一片（半角约 7°，双层紫品红），两端判定圈处品红辉光（实测色 #D903B9）。
- **轨道线**：白色贯穿直径 + 品红亮核心线（官方教程页同款）。
- **捕捉区**：判定圈上白色发光圆（半径≈0.11R）+ 品红大辉光环（外径≈0.3R，脉动）；音符接近时点亮，出现前 4.5s 发紫光提示（官方 wiki："CATCH 音符出现前捕捉区会发光"）。
- **边缘箭头**：捕捉区外侧白色小箭头指向盘面（官方教程页 CATCH AREA 旁的箭头）。
- **Catch 音符尺寸**：实机实测仅为 Tap 音符的 ~0.44 倍，改为 0.44×并换淡白粉辉光（原青色辉光是 Tap 专用）。
- 构建 RotenoIOS-f5ef4859.ipa。

### 第十二轮：结算画面按官方现行版重做

- 网络搜索到的旧版结算图不对，由用户提供官方现行版结算截图（1450×819）作基准；配合 APK 内 SongResultV2Window 预制体（384 节点布局树）与 Shared Icons/Primitives 图集逆向（贴图本体在官方 CDN，几何原语用 CoreGraphics 程序化补齐；AP+ 徽章原图 ap+texture.png 已提取）。
- 实测关键几何：结算大圆与游玩界面同款压扁椭圆——圆心 (0.497W, 0.425H)、横半径 0.350W、纵半径 0.355H；难度色环 + 外圈 72 道刻度（每 6 道加长）。
- 布局按官方逐项还原：分数大字（白底黑描边）+ 下一评级分差（金色 +0007278 格式）；评级徽章（官方 RANK 图）圆内左中；难度 chip 与 Lv chip；左侧判定盒 Perfect+/Perfect/Good/Miss（官方英文，深色圆角块、青标签白数字）；底部 通关/全连/完美演奏 徽章行（点亮带框、未点置灰）；曲名+曲师居中；右上分享装饰；左下重试/右下返回按钮保留可点。
- 构建 RotenoIOS-f5ef4859.ipa。

### 第十三轮：结算观感对齐 + 重大工程修复（hud 贴图从未打包）

- 用户实测对比官方截图"差挺多"。排查发现**重大问题：Xcode 工程从未引用 Resources/hud 文件夹**——官方 RANK 徽章/暂停按钮/RotateRing 人字环/Slide 刀形/ScoreBack 等 21 张官方贴图一直没进 ipa，全部走了程序化兜底。已在 pbxproj 补上 hud folder reference（本次 ipa 已验证 21 张全部打进去）。
- 结算画面补齐：碟面内伪曲绘（主题色斜带×2 + 大圆环 + 星点 + 底部压暗渐变，与选曲曲绘同语言）、椭圆外暖色渐晕 + 两圈装饰外环、判定盒最高非零项左侧白色高亮条、Lv.0 时隐藏 Lv 显示、评级徽章去掉双重缩放。
- 构建 RotenoIOS-fc075c4e.ipa。

### 第十四轮：结算盘面修正为正圆（v3 预览确认后实施）

- 用户确认 v3 预览（result_preview_v3.png）后实施。关键纠错：官方结算盘面是**正圆**——圆心 (0.497W, 0.494H)、R=0.35W，上下出血被屏幕裁切（此前"扁椭圆 ry/rx=0.59"是曲绘辉光混入检测的假象，紫环像素可视化+圆方程验证：环上各点全部落在 R=508、圆心 (720,405) 的圆上）。
- 按预览实施：正圆盘+90 根刻度、暖灰粉棕模糊背景+渐晕、分数/下一评级分差左对齐、评级徽章 0.317W/0.52H、chip 0.185H、判定盒顶 0.514H 高 0.043H、徽章行 0.846H、曲名 0.922H、按钮 改官方位置（左下重试 0.052W/0.851H、右下返回 0.922W/0.851H）。
- Resources/hud 的 rank_01~10 替换为抠黑透明版（官方原图黑底会在碟面上显示黑方块）。
- 构建 RotenoIOS-c0fbe11b.ipa。

### 第十五轮：修复"紫色音符只有一半"——官方渐显 + 半透明暂停菱形

- 用户截图：紫色 Flick 音符只剩半环。测量证实：切口是垂直于轨道半径的直线，与暂停菱形左上边缘完全吻合——音符从中心出生、从暂停菱形底下钻出时被不透明菱形硬切一半。
- 官方 MuMu 教程实机截图（pg_1）给出标准答案：①官方暂停菱形是**半透明**的（淡描边+极淡填充，轨道线从底下穿过仍可见）；②**音符从中心出生时半透明，随飞行渐显到不透明**（越靠圆心越淡）。
- 实施：drawCenter 菱形填充 α0.92→0.28、描边 0.20→0.30、暂停双杠 0.90→0.55；音符 alpha = 0.15+0.85·clamp((p−0.08)/0.55)（辉光同步乘 alpha）。
- 构建 RotenoIOS-2e4cc50c.ipa。

### 第十六轮：Flick 音符缺半边真因修复（高贴图旋转绘制按行瓦片化）

- 用户反馈第十五轮修复后"还是一样"。重新逐像素测量用户截图（两张不同构建、不同距离的截图一致）：缺口不是暂停菱形遮挡——缺口是**贴图坐标系内**的一条水平直线（垂直于光刃/半径），位于贴图中心上方约 32px（≈ 源图第 160 行，顶部 160/384 行整体缺失）；两张截图贴着不同目标尺寸/距离，但换算回贴图源像素后切口都在同一行；而 Tap 贴图（248×248，解码 246KB 大于 Flick 的 308KB）在真机上旋转绘制完整——排除"图片解码截断"和"整块数据上限"。
- 结论：真机上一次旋转 `CGContext.draw(image, in:)` 绘制高贴图（200×384）只画出下半部，与代码中的 clip/坐标变换无关（变换已逐帧验证与原整图一致；工程内也没有任何会漏掉的 clip；且旧截图里方形 Tap 旋转绘制正常）。
- 修复（Sprites.swift）：①`drawRot` 对高贴图按源行切成 **32px 高瓦片**逐片按相同旋转坐标系绘制（像素映射与原整图严格一致，已数值验证到 1e-6；每片目标高度远小于丢行阈值，拼回整张 Flick 音符/光刃/击中特效）；②贴图加载时统一 `normalized()` 重绘成普通内存位图，强制完整解码，排除 ImageIO 懒加载图元的影响。
- 构建 RotenoIOS-ced6eb16.ipa。
