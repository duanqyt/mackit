<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/readme/logo-dark.svg">
    <img src="docs/assets/readme/logo.svg" width="220" alt="MacKit logo">
  </picture>
</p>

<h1 align="center">MacKit</h1>

<p align="center">
  macOS 菜单栏工具箱 —— 个人维护版，基于 <a href="https://github.com/vorssaint/vorssaint-utils">vorssaint/vorssaint-utils</a><br>
  保留上游全部功能，并加入快捷键速查、Finder 右键快捷操作、系统监控一页式面板等增强与修复。
</p>

> MacKit 是一个独立的个人修改版：有自己的名称、图标、Bundle ID（`com.dphonor.mackit`）、签名身份、更新源与 Git 仓库，与上游 Vorssaint 官方无关。安装包从本仓库的 GitHub Releases 下载（见「安装与从源码构建」）。

## 品牌与来源

- **名称**：MacKit（macOS 菜单栏工具箱），标志为粗体字母 M 与右上角的红色通知点。
- **Bundle ID**：正式版 `com.dphonor.mackit`；开发变体 `com.dphonor.mackit.dev`；访达扩展 `com.dphonor.mackit.finder-new-file`。
- **更新源**：本仓库 `duanqyt/mackit` 的 GitHub Releases（v3.4.7 起提供 DMG 安装包；应用内自动更新暂未接通，新版本请手动下载覆盖安装）。
- **上游归属**：源码来自 [Vorssaint](https://github.com/vorssaint/vorssaint-utils)（GPL-3.0-or-later）。源文件头部的原始版权声明按 GPL 要求原样保留；上游的商标与品牌资产约定见 [TRADEMARKS.md](TRADEMARKS.md)。本仓库的图标与标志为独立绘制，不再使用上游品牌图形。

## 本仓库相对上游的改动

### 新功能

- **快捷键速查** —— 在任意 App 中按住 `⌘` / `⌥` / `⌃`（可叠加 `⇧`）即可弹出快捷键面板，默认以总览模式把当前 App 的全部快捷键组合分组列全，用滚轮浏览。
  - 正在按住的组合排在最前、高亮并标注「当前按住」；顶部固定「组合」索引显示各组合及数量。
  - 当前组合没有绑定快捷键时会在首组明确提示「该组合没有绑定快捷键」。
  - 数据来源分三层并逐项标注：**菜单**（实时读取当前 App 菜单，包含 Apple 菜单与窗口平铺的 `fn` 组合；暂时置灰的命令仍会列出并标注「不可用」）、**应用**（访达、常见浏览器、常见终端的内置常见快捷键）、**通用**（macOS 系统快捷键、AppKit 常见约定、文本框与 Emacs 键位）。
  - 关闭「总览模式」后只显示当前按住的组合，并在右上角列出其他组合及数量。
  - 不拦截原快捷键、不抢焦点；轻点不触发；安全输入时自动隐藏；面板保持点击穿透。
- **Finder 右键快捷操作** —— 通过 MacKit 的访达扩展，在右键菜单中加入两个独立操作：
  - **在终端中打开**：文件夹进入自身；文件或包进入所在文件夹；窗口空白处进入当前文件夹；多选解析出多个目录时收进二级菜单。由主程序通过目录 URL 调用 `NSWorkspace` 打开终端，不拼接 shell 命令。
  - **复制绝对路径**：复制原始 POSIX 路径，多选按选择顺序每行一个、不附带换行；不解析符号链接、不做 shell 转义。剪贴板由沙盒内的扩展直接写入，主程序未运行时也能复制。

### 体验改进与修复

- **系统监控一页式仪表盘**：菜单栏面板的系统页改为单页仪表盘，采用活动监视器风格配色；顶部是整机状态摘要，下方 CPU / GPU / 内存读数与网络 / 磁盘 / 电源卡片同屏展示，点击任一读数会在原位展开详情，不再跳走总览；网络、磁盘、电源不再单独占页面标签。
- **Dynamic Island 系统页改为单页主从布局**：左侧实时列出全部读数与摘要，右侧显示当前选中项的详情、图表与占用最高的进程，切换不再跳出总览。
- **Dynamic Island 布局页画布自适应**：预览画布高度跟随当前岛预览高度，紧凑/宽敞尺寸下不再留出大片空白。
- **Dynamic Island 修复**：修复 macOS 27 下的关闭动画；从灵动岛启动上次使用的播放器；识别网易云音乐、汽水音乐与 QQ 音乐；通过 Now Playing 适配器启动已启动的播放器；关闭时保持页面可见。

## 功能速览（上游已有）

除以上改动外，上游 Vorssaint 的全部工具都保留在本仓库中，包括但不限于：

- **声音**：分应用音量混音（可超过 100%）、分应用输出、输出切换器、麦克风静音、音乐 App 拦截。
- **系统与监控**：CPU / GPU / 内存 / 温度 / 网络 / 磁盘 / 电池 / 风扇与功耗监控、菜单栏读数、网络测速、阈值提醒。
- **窗口与程序坞**：窗口切换器与预览、窗口吸附布局、Dock 预览、Dock 点击行为、最大化、固定调度中心顺序、关闭即退出、防误触 ⌘Q / ⌘W。
- **键盘与鼠标**：文本片段、平滑滚动、指针加速、线性滚动、鼠标跟随焦点、滚动方向、侧键与鼠标手势、中键点击、按键去抖、Super Key、全局快捷键管理。
- **剪贴板与文件**：剪贴板历史、自动清理、粘贴为纯文本、文件搁架、访达移动/重命名/新建文件、链接去跟踪参数、磁盘镜像安装器。
- **日常工具**：Dynamic Island（音乐、通知、日历、计时器、下载、AI Agent 跟踪等）、命令栏、快速面板、快捷开关、退出全部 App、环形菜单、草稿本、清洁模式。
- **截图、录屏与创作**：区域/窗口/整屏/滚动截图、标注与 OCR、屏幕录制与 GIF、摄像头预览、取色器、本地媒体压缩与转换。
- **应用管理**：应用更新检查、清理器、卸载器、Homebrew 管理、端口管理、消息下载整理。
- **能耗与显示**：保持唤醒、显示器亮度与音量控制、XDR 额外亮度、睡眠断开蓝牙。

上游完整介绍与更新日志见 [vorssaint/vorssaint-utils](https://github.com/vorssaint/vorssaint-utils) 和 [CHANGELOG.md](CHANGELOG.md)。本仓库不接入上游的在线反馈与临时分享链接服务器，相关功能在个人版中不会连接网络。

## 使用指南（本仓库新增功能）

### 快捷键速查

1. 打开 MacKit 设置（从 Dock 图标重新打开应用也可进入设置；或点击菜单栏图标 → 设置）。
2. 进入 **键盘快捷键 → 快捷键速查**；在侧边栏 `App` 分组下也有独立的「快捷键速查」入口。设置搜索或命令栏里搜「快捷键速查」/ `shortcut guide` 也可直达这一节。
3. 打开「启用快捷键速查」，并按提示在「辅助功能」权限中授予访问权限；可随时点「预览提示面板」先看效果。
4. 在任意 App 中按住 `⌘`、`⌥` 或 `⌃` 约 0.22 秒（可在 150–400 ms 间调整）即可展开；继续叠加 `⇧` 会切换当前组合。
5. 默认开启「总览模式：一次列出全部组合」：所有组合分组列出，按住的那一组排最前；列表过长时用滚轮向下浏览。关闭后回到「只显示当前组合 + 右上角其他组合提示」。
6. 松开修饰键、按任意非修饰键、切换 App 或锁屏时面板会立即隐藏；原快捷键不受影响。

### Finder 右键快捷操作

1. 在 MacKit 设置中进入 **文件 → Finder 右键快捷操作**。
2. 确认「显示“在终端中打开”」和「显示“复制绝对路径”」两个开关（默认均开启）。
3. 确保访达扩展已启用：**系统设置 → 通用 → 登录项与扩展 → 访达 → MacKit**；设置页顶部的快捷按钮可以直接跳到这一页。
4. 在访达中右键文件、文件夹或窗口空白处即可看到对应菜单项。如果右键菜单没有立刻刷新，可在扩展页把开关关掉再打开，或按住 `Option` 右键程序坞里的访达图标并选择「重新开启」。

### 系统监控一页式面板

菜单栏面板的系统页汇总整机状态与各项读数；点击某个读数会在它下方原位展开详情卡片，总览保持可见。网络、磁盘、电源的旧页面已合并进这一页，面板不再为它们单独保留标签。

### Dynamic Island 系统页与布局页

- 系统页左侧为读数列表，右侧为选中项的详情，切换即时生效。
- 设置 → Dynamic Island → 布局页的画布高度会跟随预览岛的高度，按钮紧跟预览下方。

更细的实现说明与边界见 [docs/SHORTCUT-GUIDE-AND-FINDER-ACTIONS.md](docs/SHORTCUT-GUIDE-AND-FINDER-ACTIONS.md)。

## 安装与从源码构建

**要求**：Apple Silicon Mac（M 系列芯片），macOS 14 Sonoma 或更新版本。

### 直接下载安装（推荐）

1. 到 [GitHub Releases](https://github.com/duanqyt/mackit/releases/latest) 下载 `MacKit-3.4.7.dmg`。
2. 双击打开 DMG，把 **MacKit** 拖到旁边的 **Applications**（应用程序）文件夹。
3. 第一次打开会提示「无法验证开发者」：打开 **系统设置 → 隐私与安全性**，往下找到 MacKit，点 **仍要打开**（需要输入开机密码）。之后就能正常双击打开了。
4. 首次启动会进入引导，按提示打开需要的权限（辅助功能用于快捷键速查和鼠标功能，屏幕录制用于窗口缩略图）。

> 安装包使用本地自签名身份 `MacKit Utils Signing`，没有 Apple 公证，所以第一次打开需要上面的「仍要打开」步骤；这一步只做一次。

### 从源码构建

只需 Xcode Command Line Tools。

```sh
git clone https://github.com/duanqyt/mackit.git
cd mackit

./build.sh                   # 构建 Release 产物到 build/stage/MacKit.app
./build.sh --install         # 构建并安装到 /Applications/MacKit.app
./build.sh --dev --install   # 构建独立的 Developer 变体（与正式版共存）
./Tools/make-dmg.sh          # 用已构建的 app 打包 dist/MacKit-<版本>.dmg
```

说明：

- 不提供 Homebrew cask；不想从源码构建就直接下载上面的 DMG。
- `--install` 会用本机稳定签名身份 `MacKit Utils Signing` 签名（不存在时会自动创建），辅助功能与访达扩展权限都绑定到该签名身份。更换签名身份后如权限显示异常，可执行 `tccutil reset Accessibility com.dphonor.mackit` 后重新授权。
- 访达扩展名为 `MacKitFinderNewFile.appex`（Bundle ID `com.dphonor.mackit.finder-new-file`）；主程序与扩展都在 `build/stage/MacKit.app` 内。

## 权限与隐私

- 本地优先：无账号、无遥测、无跟踪，不联网也能使用全部核心功能。
- **快捷键速查**只读取当前 App 的菜单快捷键、焦点控件类型与内置离线规则；不读取文本内容，不截获按键，不联网。
- **Finder 右键快捷操作**的扩展只写入系统剪贴板，并在选择「在终端中打开」时向主程序发送经校验的目录 URL 请求；不会改动任何文件。
- 其余权限用途见 [docs/PERMISSIONS.md](docs/PERMISSIONS.md)，数据处理说明见 [docs/PRIVACY.md](docs/PRIVACY.md)。

## 文档

- [快捷键速查与 Finder 右键快捷操作实现说明](docs/SHORTCUT-GUIDE-AND-FINDER-ACTIONS.md)
- [隐私说明](docs/PRIVACY.md) · [权限说明](docs/PERMISSIONS.md) · [故障排查](docs/TROUBLESHOOTING.md)
- [参与贡献](CONTRIBUTING.md) · [支持](SUPPORT.md) · [安全](SECURITY.md)
- [更新日志](CHANGELOG.md)

## 上游与许可

- 上游项目：[vorssaint/vorssaint-utils](https://github.com/vorssaint/vorssaint-utils)。MacKit 在其基础上做个人维护与修改，不代表上游官方立场。
- 许可证：[GPL 3.0 或更新版本](LICENSE)，上游版权归 2026 Vorssaint 所有，本仓库修改部分归 MacKit 维护者所有。
- 许可证覆盖源代码；上游 Vorssaint 的名称、图标与外观归上游所有，相关约定见 [TRADEMARKS.md](TRADEMARKS.md)。MacKit 使用独立的名称与自绘图形标识。
