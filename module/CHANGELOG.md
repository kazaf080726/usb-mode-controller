# Changelog

## v1.0.0 (2026-12-05)

首个版本。

- 开机自动应用 USB 模式：仅充电 / MTP / PTP / MIDI / USB 网络共享 / 仅调试 / 自定义。
- 开机询问模式：临时安全模式 + `boot.pending` + 通知 + 15 分钟守护 + WebUI 弹窗。
- WebUI：模式选择、ADB 开关、开机行为、高级选项、立即应用、日志、诊断、恢复默认。
- 多级回退：`svc usb setFunctions` → `cmd usb setFunctions` → `setprop sys.usb.config` → NCM 回退。
- 固定模式可选 `post-fs-data` 注入 `persist.sys.usb.config`，并保存/恢复原值。
- 可选「强制保持」看门狗。
- 卸载自动清理配置并恢复 `persist.sys.usb.config`。
