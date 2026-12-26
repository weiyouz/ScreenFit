# Contributing to ScreenFit

[中文指南](#参与-screenfit) · [English guide](#how-to-help)

## 参与 ScreenFit

欢迎补充屏幕规格、改进翻译、反馈远程画面或提交修复。请按一个明确的问题整理一次提交或合并请求，说明改动前后能看到的差异、验证方式和仍有疑问的地方。

### 提交屏幕规格

1. 优先查找厂商的公开技术规格，确认完整型号、代际、屏幕像素和系统。折叠设备的内屏和外屏各占一条。不要使用个人给设备起的名字或用户偏好的传输像素。
2. 在 [catalog.json](Sources/UUDisplay/UI/catalog.json) 中添加记录。`id` 是稳定的公开面板标识，`name` 以品牌开头。横屏基准下 `w ≥ h`。每条记录都要有 HTTPS 规格来源。别名只收录能唯一指向这一代型号的公开名称，保留 Plus 的 `+`。同一折叠设备的两个面板共用型号和别名。
3. 更新规格核对日期，运行 `python3 scripts/build-library.py`。同时提交生成的 `website/library/data.js`。为有歧义的名称补充测试，检查横屏、竖屏、每侧留边和 HiDPI 的预览。
4. 如果只是分享自己调好的显示参数，在设备编辑器里选择「预览分享」。确认只有一项公开方案。不要把个人备份提交到仓库。真实用户的评价须由本人主动提交。

### 报告问题

请写明 ScreenFit、macOS 和 UU 的版本，控制端的公开型号、面板和方向，是否开启 HiDPI 或自动选屏，传输像素、逻辑桌面、复现过程和实际结果。注明是否能恢复原屏，切屏或恢复异常时请先恢复，再在 Mac 旁排查。

提交前删除设备昵称、主机名、账户、文件路径、显示器编号、日志、远程画面、访问凭证和撤回码。优先使用模拟数据。涉及隐私或权限的问题请通过维护者允许的私有渠道反馈，公开讨论中只保留不敏感的说明。

### 开发和提交

先阅读 [屏幕与档案指南](docs/profiles.md)、[翻译指南](docs/translations.md) 和 [网站说明](website/README.md)。默认关闭自动选屏，多屏选项单独确认。不要让导入、更新或社区功能修改本机权限、原屏恢复策略或用户已经确认的默认配置。修改切屏状态时，至少覆盖正常交接、失败、超时、断开和恢复。

## How to help

Contributions can be small. A reproducible bug report, one verified model, an improved translation or a focused fix all help.

- For a new model, include the manufacturer's specification URL, full model and generation, native landscape dimensions, operating system and panel. Keep panel IDs stable and use a separate record for each foldable screen. Avoid generic aliases that also match other generations. Run `python3 scripts/build-library.py` and commit the generated library data.
- For a report, include app and OS versions, public model, panel, orientation, stream and desktop sizes, HiDPI and auto-select settings, steps, expected result, actual result and whether recovery worked. Use synthetic data. Leave private profiles, device nicknames, account names, logs, screen captures, IDs and withdrawal codes out of issues and commits.
- To translate, use [the translation guide](docs/translations.md). Match both app and website languages. Keep UU session labels independent from localized UI text.
- Explain the change and the checks you ran. Review behavior on disconnect, failed switching, timeout and recovery when changing the session controller. Keep auto-select opt-in. Preserve the current user's choices, offline behavior and separation between private backups and public presets.

## Checks

Run the checks relevant to your changes from the repository root. The app and WebKit tests require macOS. The web and review checks use Python 3.9+ and Node.js 18+ with no third-party packages. The desktop suite uses in-memory displays. Do the first real display test with physical access to the Mac.

```sh
./scripts/build.sh
./scripts/test-connection.sh
./scripts/test-desktop.sh
./scripts/test-community.sh
```

For a shorter UI-only pass use `./scripts/test-dashboard.sh`. For device matching and recovery details, see [the simulator](tests/desktop-simulation.swift) and [trial tests](tests/preview-simulation.swift).

Keep the [MIT license](LICENSE) and existing attribution in distributions. The optional [local review service](community/README.md) is a separate testing tool. Its database, local settings, binaries and signing assets stay out of Git.
