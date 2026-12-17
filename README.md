<div align="center">

<img src="Resources/AppIcon.png" width="128" height="128" alt="Melo App Icon" />

# Melo

**原生 macOS Spotify 灵动岛歌词与沉浸式歌词伴侣**

免费 · 开源 · 无广告 · 原生 Swift / SwiftUI + AppKit

![macOS](https://img.shields.io/badge/macOS-15.0%2B-000000?style=flat-square&logo=apple)
![Swift](https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white)
![License](https://img.shields.io/badge/License-MIT-1ED760?style=flat-square)

</div>

---

## 📸 界面预览

### 灵动岛收起态（动态提取封面配色渲染歌词）
<div align="center">
  <img src="docs/screenshots/notch-compact.png" width="520" alt="Melo 灵动岛收起态" />
</div>

### 灵动岛展开态（播放控制与多行滚动歌词）
<div align="center">
  <img src="docs/screenshots/notch-expanded.jpg" width="680" alt="Melo 灵动岛展开态" />
</div>

### 沉浸式大窗歌词（景深模糊与封面氛围背景）
<div align="center">
  <img src="docs/screenshots/full-lyrics.jpg" width="760" alt="Melo 沉浸式大窗歌词" />
</div>

---

## ✨ 核心特性

- **🎧 灵动岛歌词（Dynamic Island）**
  - **收起态**：贴合 MacBook 刘海或顶部居中显示，左侧圆角专辑封面、中间提取封面主色调的粉彩实时歌词、右侧动态声波条。
  - **展开态**：平滑弹簧形变展开双栏控制面板，左侧提供封面、进度条拖动、切歌与播放控制，右侧提供带渐变遮罩的多行滚动歌词（点击歌词跳转进度），顶部快捷开关悬浮窗、翻译、大窗歌词、设置与退出。
- **🌌 沉浸式大窗歌词（Full Lyrics Window）**
  - 点击展开态右上角或按下 `⌥⌘K` 一键呼出，采用专辑封面模糊氛围背景与透明标题栏。
  - 右侧仿 Apple Music 景深模糊滚动歌词，悬停去模糊、点击跳句；支持左下角一键译文开关与右下角搜索/导入/粘贴歌词。
- **🪟 桌面悬浮歌词窗（Floating Lyrics）**
  - 自由拖拽定位并记忆位置，支持锁定窗口开启鼠标点击穿透、鼠标经过自动半透明避让，以及字号、颜色、背景透明度自定义。
- **📊 菜单栏歌词（Menu Bar）**
  - 在顶部状态栏实时展示当前句歌词与控制菜单，不占屏幕空间。
- **🔎 多源自动匹配与繁体转简体**
  - 并发聚合 **LRCLIB**、**QQ 音乐**、**酷狗**、**网易云** 4 个公开歌词源，结合歌名/歌手繁简归一化（如 `倒帶` → `倒带`、`JOLIN 蔡依林` → `蔡依林`）与时长打分自动匹配最佳时间轴歌词。
  - 默认自动将繁体中文歌词与译文统一转换为**简体中文**（同时保留日文歌曲原词假名与汉字）。
  - 支持本地 `.lrc` 目录匹配、手动候选搜索、文件导入，以及**粘贴纯文本歌词自动按歌曲时长配时**。
- **🌐 多引擎实时翻译**
  - 优先保留歌词源自带双语译文，自动识别同语种歌曲并跳过冗余翻译。
  - 支持 **自动（Apple 系统离线翻译优先 + 在线兜底）**、**Apple 本地翻译（`Translation.framework`）**、**在线翻译** 与 **OpenAI 兼容大模型接口**，结果本地缓存。

---

## 💻 系统要求

- **macOS 15.0+**（在 macOS 26.2 Apple Silicon 上编译实测）
- **Swift 6.0+**（仅需安装 Apple Command Line Tools：`xcode-select --install`，无需完整 Xcode）
- **Spotify** macOS 桌面客户端

---

## 🚀 编译、打包与安装

### 1. 克隆仓库并运行单元测试

```bash
git clone https://github.com/<your-username>/Melo.git
cd Melo

swift test --disable-sandbox --enable-swift-testing --disable-xctest \
  -Xswiftc -F -Xswiftc /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
  -Xlinker -F -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
  -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks
```

### 2. 编译 `.app` 与 `.dmg` 安装包

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh --dmg
```

构建完成后会在 `dist/` 目录生成：
- `dist/Melo.app` — 可直接双击或在终端运行 `open dist/Melo.app`
- `dist/Melo-1.0.0.dmg` — 安装镜像，打开后将 `Melo.app` 拖入 `Applications` 即可完成安装

> **首次运行提示**：播放 Spotify 时，macOS 会弹出「Melo 想要控制 Spotify」自动化授权提示，请点击 **允许**。如果此前误拒，可前往「系统设置 → 隐私与安全性 → 自动化」开启 **Melo → Spotify**。

---

## ⌨️ 全局快捷键

| 快捷键 | 功能 |
| :--- | :--- |
| `⌥⌘D` | 显示 / 隐藏灵动岛 |
| `⌥⌘E` | 展开 / 收起灵动岛 |
| `⌥⌘B` | 显示 / 隐藏灵动岛实时歌词 |
| `⌥⌘K` | 打开 / 关闭沉浸式大窗歌词 |
| `⌥⌘F` | 显示 / 隐藏桌面悬浮窗 |
| `⌥⌘L` | 锁定 / 解锁悬浮窗（鼠标穿透） |
| `⌥⌘M` | 显示 / 隐藏菜单栏歌词 |
| `⌥⌘T` | 开启 / 关闭歌词翻译 |
| `⌥⌘[` / `⌥⌘]` | 歌词延后 / 提前 `0.5` 秒（按歌曲记忆偏移） |

---

## 🗂️ 项目结构

```text
Melo/
├── Package.swift
├── docs/
│   └── screenshots/              # README 界面预览截图
├── Resources/
│   ├── Info.plist
│   ├── AppIcon.png
│   └── AppIcon.icns
├── scripts/
│   ├── build-app.sh              # Release 编译、打包 .app 与 .dmg
│   └── generate-icns.swift       # macOS 圆角裁切与 .icns 生成脚本
├── Sources/
│   ├── MeloCore/                 # 跨平台核心库（LRC 解析、繁简转换、标题清洗与打分）
│   └── Melo/
│       ├── App/                  # 应用生命周期、AppState、UserDefaults 配置
│       ├── Services/             # Spotify 监听、多源歌词检索、翻译、封面取色、全局快捷键
│       └── UI/
│           ├── Notch/            # 刘海灵动岛面板与弹簧形变视图
│           ├── FullLyrics/       # 沉浸式大窗歌词视图
│           ├── Floating/         # 桌面悬浮歌词窗
│           ├── MenuBar/          # 状态栏歌词与菜单
│           └── Settings/         # 偏好设置与系统翻译桥接
└── Tests/
    └── MeloTests/                # LRC 解析、繁简转换与匹配打分单元测试
```

---

## 📄 开源协议与免责声明

- 本项目基于 [MIT License](LICENSE) 开源。
- 歌词与封面数据均来自公开第三方接口及 Spotify 客户端本地状态，仅用于个人学习与桌面歌词展示用途，相关内容版权归原权利人所有。
