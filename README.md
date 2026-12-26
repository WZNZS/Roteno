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
    ├─ Settings.swift                Settings（灵敏度/延迟/反转/音效开关）/ Records（最佳成绩）/ PracticeConfig
    ├─ AudioEngine.swift             AVAudioEngine+AVAudioPlayerNode PCM 播放，播放头换算游戏时钟、倍速与窗口切片
    ├─ Sfx.swift                     16 节点轮转音效池（AVAudioPCMBuffer，支持变调/音量）
    ├─ Sprites.swift                 音符/命中/星芒贴图（CGImage）加载与绘制
    ├─ RotationInput.swift           CoreMotion 设备姿态 → 绕重力轴偏航角 → 谱面旋转；拖动作等效输入
    ├─ SongSelectView.swift          选曲界面（↔ SongSelectView.java）：列表/曲绘/难度/设置/导入/练习/删除各面板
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
| `GyroController` | `RotationInput.swift`（`CMMotionManager` deviceMotion 四元数 → 偏航角积分） |
| `DebugShot` / `SnapReceiver` | 未移植（安卓侧仅调试用的截屏/快照通道；iOS 保留 `GameplayView.AUTOPLAY`、`FORCE_DRAG`、`debugSetRotation`） |

规则常量全部照搬：判定窗（Tap ±40/±80/±130/早 -170ms；Flick +80/+130；Slide ±130；Catch −170..+80ms & 11°/16°/25°；Rotate −170..+130ms & 250/200/100°/s）、
血条（Perfect+ 非 Slide +200/单位、Slide Perfect+ +50/单位、Perfect +200/单位、Miss −3% 或 Slide −0.75%，70% 通关）、
分数 `floor(1e6/(0.25S+O) × (1.01·ppNonSlide + perfect + 0.2525·(good+ppSlide)) + 1e-6)`、评级 EX+…F、FC/AP 灯、连击中央菱形（≥10 显示）、
结算成就（†All Perfect† / All Perfect / Full Combo / Clear / Fail）与横竖屏两套结算卡、练习模式分段+倍速切片。

## 构建与安装

云构建已打通（GitHub Actions macOS runner 上 `xcodebuild` 归档，未签名导出）：

- 仓库：<https://github.com/WZNZS/Roteno>（公开仓库，Actions 免费；`main` 为源码，构建配置见 `builder.json`：`ios.configuration = Release`）
- 构建命令（在工程目录）：`builder ios build --unsigned --timeout 45m --output E:\iOSDev\ipa`
- 已产出：`E:\iOSDev\ipa\RotenoIOS-d4799897.ipa`（Release 配置，12.3 MB，`Payload/Roteno.app`；bundle id `com.roteno.ios`，最低 iOS 14.0，仅横屏，`CFBundleDisplayName = Roteno`；内含 3 首 wav、12 张 .rot、10 个 sfx、15 张 png、2 个 ttf）
- 云端首次编译暴露并已修复的 2 处问题：`AVAudioFormat(standardFormatWithSampleRate:channels:)` 是可失败初始化器需 `!`（AudioEngine/Sfx）；CoreGraphics 没有 `textDrawingMode` 属性，改用 `ctx.setTextDrawingMode(.stroke/.fill)`（Ui.swift）。

剩余仅两步需手动/本人操作：

1. **签名安装**（需要 Apple ID 登录）：手机插到本机 USB，运行 `E:\iOSDev\tools\Sideloadly\sideloadly.exe`，把 `E:\iOSDev\ipa\RotenoIOS-d4799897.ipa` 拖入，Apple ID 一栏填本人账号，点 Start；首次需在 iPhone「设置 → 通用 → VPN与设备管理」信任开发者证书。免费签名 7 天有效，到期重装同一个 ipa 即可。
2. **真机验收**：曲库列表/难度/开始、陀螺仪旋转手感（设置里灵敏度/反转/延迟补偿）、六类音符判定与结算；有问题再修后重跑 `builder ios build --unsigned` 替换 ipa。

## 调试开关

- `GameplayView.AUTOPLAY`（静态变量，默认 `false`，每次进入游玩会被重置为 `false`）：自动全 Perfect+ 演奏，用于验证判定→计分→血条→结算链路。
- `GameplayView.FORCE_DRAG`：强制允许手指拖动旋转谱面（无陀螺仪或模拟器上验证用）。
- `GameplayView.debugSetRotation(_:)`：直接设定谱面角度。
