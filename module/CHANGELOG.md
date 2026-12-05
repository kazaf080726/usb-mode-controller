# Changelog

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
