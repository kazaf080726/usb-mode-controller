# Changelog

## v1.0.3 (2026-12-05)

- **多设备兼容**：按 Android SDK 自动选择 USB functions 策略。Android 11–15 的 `svc` 保留完整 `adb` 组合，Android 16+ 才去掉 adb；完整组合被 ROM 拒绝时自动回退纯数据功能。
- **状态读取兼容**：`sys.usb.state` 缺失时从 configfs 和 `svc/cmd usb getFunctions` 读取实际 functions，避免部分 ROM 校验失败。
- **ADB 显示说明**：区分「模块 ADB 开关」和「系统 USB 调试」。系统调试开启时 WebUI 会标注「系统 ADB」，状态行显示 `系统ADB=开`，不再让人误以为是模块强制加上的。
- **管理器自动更新**：`module.prop` 增加 `updateJson`，指向仓库 `update.json`。Magisk / KernelSU / SukiSU / ReSukiSU / APatch 管理器内可直接检查并更新。
- 补充更多根管理器 / WebUI 宿主识别（ReSukiSU、SukiSU、Stellar 等）。
- `build.ps1` 自动生成 `update.json`，避免版本号与更新清单不一致。

## v1.0.2 (2026-12-05)

- 修复 WebUI「保存并应用」一直卡住：旧版保存后同步调用 `daemons-restart` 启动后台看门狗，KsuWebUI 的 root shell 不返回，遮罩永久不消失。现在 WebUI 保存改为单条 `saveall` 命令，不再同步启动守护进程；看门狗只在开机流程启动。
- 「保存并应用」现在只有一条保存命令 + 一条应用命令，并在界面分阶段显示「正在保存设置… / 正在应用 USB 模式…」。
- 「强制保持」保存后改为重启生效，避免在 WebUI 中启动后台进程。
- 真机验证：仅充电 / MTP / PTP / MIDI / ADB / USB 网络共享 / 自定义、询问模式、固定开机、保存+应用、诊断、日志、通知、post-fs-data persist 注入、卸载清理全部通过（OnePlus PLC110 / Android 16 / SukiSU）。

## v1.0.1 (2026-12-05)

- 修复 Android 16 上 MTP / PTP / MIDI 无法切换：Android 16 的 `UsbService.areSettableFunctions` 只接受单个数据功能，不再接受 `adb` / 多函数组合。模块现在给 `svc usb setFunctions` 只传数据功能，ADB 由系统 USB 调试开关管理；完整值仍保留给 `sys.usb.config` 回退。
- 修复 KsuWebUI 中 WebUI 显示「状态数据无效」：部分 WebUI 宿主（KsuWebUI/libsu）只返回多行输出的最后一行。WebUI 现在用 base64 把命令输出压成单行，再在 JS 中解码。
- WebUI 增加 Android 16+ 的 ADB 说明；ADB 开关不再错误地强加给 `svc`。
- 版本号更新为 v1.0.1。

## v1.0.0 (2026-12-05)

首个版本。

- 开机自动应用 USB 模式：仅充电 / MTP / PTP / MIDI / USB 网络共享 / 仅调试 / 自定义。
- 开机询问模式：临时安全模式 + `boot.pending` + 通知 + 15 分钟守护 + WebUI 弹窗。
- WebUI：模式选择、ADB 开关、开机行为、高级选项、立即应用、日志、诊断、恢复默认。
- 多级回退：`svc usb setFunctions` → `cmd usb setFunctions` → `setprop sys.usb.config` → NCM 回退。
- 固定模式可选 `post-fs-data` 注入 `persist.sys.usb.config`，并保存/恢复原值。
- 可选「强制保持」看门狗。
- 卸载自动清理配置并恢复 `persist.sys.usb.config`。
