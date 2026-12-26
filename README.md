# ScreenFit

[English](README.en.md) · [官网首页](website/index.html) · [配置库](website/library/index.html) · [参与贡献](CONTRIBUTING.md) · [更新记录](CHANGELOG.md)

**连上 Mac，桌面自动适配。**

[下载 Mac 版 1.5.0](https://github.com/weiyouz/ScreenFit/releases/download/v1.5.0/ScreenFit-1.5.0-AppleSilicon.zip) · [SHA-256](https://github.com/weiyouz/ScreenFit/releases/download/v1.5.0/ScreenFit-1.5.0-AppleSilicon.zip.sha256) · [GitHub 发布记录](https://github.com/weiyouz/ScreenFit/releases)

适用于 Apple 芯片 Mac，要求 macOS 14 或更高版本。这是临时签名的预览版，尚未通过 Apple 公证。下载后在 Mac 上解压，先阅读包内的安装说明。

ScreenFit 是一个免费的 macOS 菜单栏应用。它在被控的 Mac 上运行，根据 UU 远程显示的控制端名称匹配设备档案，为当前设备创建对应的虚拟屏。断开连接后，它会先确认原屏可用，再清理临时屏并尝试恢复之前的显示器排列。

[设备与档案指南](docs/profiles.md) · [社区配置库方案](docs/community-profiles.md) · [安装说明](安装说明.html) · [MIT 许可](LICENSE)

[![ScreenFit 显示使用模拟设备的连接状态与设备档案](website/assets/screens/zh-Hans-light.avif)](website/index.html)

## 语言

默认跟随 macOS，也可在「本机设置 → 外观 → 界面语言」即时切换。当前支持简体中文、繁體中文、English、日本語、한국어、Deutsch、Français 和 Español。界面语言只保存在本机。UU 控制端名称与原有识别规则保持不变。详见[翻译与校验说明](docs/translations.md)。

## 目前支持的功能

- 15 款设备、17 块屏幕的离线规格库，按完整型号预填，折叠屏分别选择内外屏。
- 支持横竖屏、四种通用比例、自定义宽高、HiDPI、三档文字大小和上下留边。
- 已连接且恢复保护就绪时可试用新尺寸 20 秒，确认后才保存。超时自动尝试回退。
- 可手动添加、设置显示别名、为每台设备收藏最多八组显示方案。
- 多台控制端先后连接时交接虚拟屏。只有核对到视频屏和目标模式后才显示已适配。
- 支持内建屏和外接屏。默认保留多屏桌面，可单独开启多屏自动选屏。
- 个人配置支持选择性导入、导出与十份本机历史备份，可保存到自己的同步目录。
- 社区方案单独预览与导入导出，严格限制为公开显示参数。
- 提供恢复原屏快捷键、会话保护进程和最近的切换记录。

## 官网与社区

下载仓库后，在浏览器中打开 [website/index.html](website/index.html) 即可预览官网。可以先试试字号与留边，再进入[配置库](website/library/index.html)选择型号和屏幕，下载一份 JSON。在 ScreenFit 的设备编辑器中点「导入方案」，核对后试用或保存。

官网和应用共用厂商规格及尺寸计算。静态网站在本地工作。可选的[本机社区服务](community/README.md)支持主动投稿、审核、反馈统计和撤回。审核通过的方案按同一屏幕和方向分组，优先显示对应使用场景的结果。当前没有公开投稿站点。

[社区配置库方案](docs/community-profiles.md)保留了 1.2.0 阶段的原始设计。已实现的功能见[更新记录](CHANGELOG.md)。请勿把个人配置、设备列表、运行日志或恢复记录提交到仓库。

## 从源码构建

本预览版面向 Apple 芯片 Mac，需要 macOS 14 或更高版本、Swift 5.9 或更高版本以及 macOS SDK。在仓库根目录运行以下命令。

```sh
./scripts/build.sh
```

生成的应用位于 `dist/ScreenFit.app`。本地构建使用临时签名，未经过 Apple 公证。不要在使用临时屏远程操作时替换应用。首次使用时请在 Mac 旁完成以下设置。

1. 完全退出其他正在管理 UU 显示器的伴侣，把 ScreenFit 拖到「应用程序」中并打开。
2. 允许 ScreenFit 使用 macOS「设备控制和数据访问」或「辅助功能」，以便读取 UU 的控制端名称与被控详情。
3. 在 UU 打开「全部设备」，回到 ScreenFit 选择「从 UU 添加」，选择屏幕规格或填写可用像素。以 2560 × 1600 为例，2× HiDPI 下的逻辑桌面为 1280 × 800。
4. 从手机或平板连接。如果画面停留在原屏，在 UU 的「显示」中选择名称以 `ScreenFit · ` 开头的屏幕。
5. 如需自动选屏，先确认恢复保护就绪。切离原屏时 Mac 本地屏幕可能暂时变黑。镜像、第三方虚拟屏或无法核实的显示器会使自动切换暂停。

## 打包分享

运行 `./scripts/package.sh` 会重新构建 Apple 芯片版本并生成应用 ZIP，附带中英文上手说明、恢复脚本与许可证。脚本会解压归档，并再次验证签名。运行 `python3 scripts/package-site.py` 会把经过校验的安装包和校验文件放入离线官网 ZIP。使用 `--online` 可单独生成链接到 GitHub Releases 的轻量官网包。两个脚本都把文件和 SHA-256 校验文件放到 `dist/`，不会自动上传。

分享应用时请保留许可和安装说明，说明版本、适用系统、临时签名与未公证状态。请勿附上自己的配置目录。

## 如何恢复

按 **⌃⌥⌘9** 或在菜单栏选择「恢复原屏」。如果拔掉了原屏，请先接回。应用已退出时，可运行[恢复原屏脚本](scripts/恢复原屏.command)，也可在终端执行以下命令。

```sh
"/Applications/ScreenFit.app/Contents/MacOS/ScreenFit" --recover
```

将 `--recover` 换成 `--displays` 可以只读检查显示器类型和模式。原屏切换使用 macOS 非公开接口，UU 界面或操作系统更新后可能需要重新验证。请先在本机验证恢复路径。

## 本机数据

ScreenFit 保留 1.2.0 通用版的应用标识和数据位置，沿用 `~/Library/Application Support/UUAdaptive/` 下的设备配置与恢复记录。切换日志位于 `~/Library/Logs/UUAdaptive.log`。导出的设备档案包含设备名称，请妥善保管。应用不会自动上传设备、显示配置或反馈。

## 测试

```sh
swift scripts/validate-locales.swift
./scripts/test-connection.sh
./scripts/test-desktop.sh
./scripts/test-dashboard.sh
```

网站和社区测试需要 Python 3.9+ 与 Node.js 18+。执行 `./scripts/test-community.sh` 可验证官网、所有预设的跨端兼容、审核与撤回，在 Mac 上还会运行界面测试。详见[贡献指南](CONTRIBUTING.md)。

连接与恢复测试使用模拟事件和临时文件。桌面测试使用内存显示器，覆盖换机、断连、失败回退、多屏和热插拔。界面测试在系统 WebKit 中运行，使用隔离的数据，不操作实际屏幕。

## 项目来源

ScreenFit 基于 [AoyamaShou 的 UUyc companion v1.1.3](https://github.com/aoyamashou/UUyc-companion/tree/v1.1.3)（`f5e45dc6d8c5f5fcae2011774d5c735d25ab8fa1`），保留其 MIT 许可和版权声明。[虚拟显示器接口声明](Sources/CGVirtualDisplayBridge/include/CGVirtualDisplay.h) 来自上游标注的 [FreeDisplay](https://github.com/huberdf/FreeDisplay)。本项目是独立的社区工具，与网易官方无隶属关系。
