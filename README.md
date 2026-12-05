# USB 模式控制器（usb_mode）

[![Release](https://img.shields.io/github/v/release/kazaf080726/usb-mode-controller?style=flat-square)](https://github.com/kazaf080726/usb-mode-controller/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-5b8cff?style=flat-square)](LICENSE)
[![Android](https://img.shields.io/badge/Android-11%2B-3ddc97?style=flat-square)](#兼容性)
[![Root](https://img.shields.io/badge/Magisk%20%7C%20KernelSU%20%7C%20APatch-supported-9a6bff?style=flat-square)](#兼容性)

一个 **Magisk / KernelSU / APatch 模块**：每次开机自动设置 USB 用途，或者每次开机询问你；内置 **WebUI**，可在手机上直接切换和配置。

支持：**仅充电、文件传输（MTP）、传输照片（PTP）、MIDI、USB 网络共享（RNDIS / NCM）、仅调试（ADB）、自定义 functions**。

<p align="center">
  <img src="docs/preview-control.png" width="42%" alt="WebUI 控制页">
  <img src="docs/preview-boot.png" width="42%" alt="每次开机询问弹窗">
</p>

---

## 功能

- **每次开机询问**：开机后先进入安全临时模式（默认「仅充电」），发通知并尽量自动打开选择页；选完立即切换。
- **固定模式**：开机后自动应用所选 USB 模式；可选在 `post-fs-data` 用 `resetprop -n` 写入内存系统属性。
- **立即应用**：不重启也能切换当前 USB 模式。
- **ADB 开关**：MTP / PTP / MIDI 可尝试追加 `adb`；仅充电时开启会尝试要求 ADB。**Android 16+ 的 ADB 由系统「USB 调试」开关控制**，`svc` 不再接受 adb 组合，模块会自动只传数据功能。
- **多级回退**：`svc usb setFunctions` → `cmd usb setFunctions` → `setprop sys.usb.config` → NCM 回退，并校验实际状态。
- **诊断与日志**：WebUI 内查看 USB 属性、可用命令、configfs、resetprop、WebUI 宿主与运行日志。
- **配置持久**：配置和日志位于 `/data/adb/usb_mode`，升级模块不丢失。

---

## 兼容性

| 环境 | 开机脚本 | WebUI |
| --- | --- | --- |
| KernelSU / SukiSU / KernelSU-Next | ✅ | ✅ 管理器内直接打开 |
| APatch | ✅ | ✅ 管理器内直接打开（未真机验证） |
| MMRL | ✅ | ✅ 需要在 MMRL 中允许 `ksu.exec` |
| Magisk | ✅ | ⚠️ 需要安装 KsuWebUI 或 MMRL，Magisk 自身没有 WebUI |
| Android | 建议 Android 11+ | 建议 Android 11+ |
| Android 11–15 | ✅ `svc` 保留 adb 组合 | ✅ ADB 开关可用 |
| Android 16+ | ✅ `svc` 只传数据功能，ADB 由系统控制 | ✅ 已适配 `areSettableFunctions` |
| 无 `sys.usb.state` 的 ROM | ✅ 回退读取 configfs / `svc getFunctions` | ✅ |
| 厂商私有 functions（三星 `sec_*` 等） | ⚠️ 取决于 ROM，可用「自定义」填写 | ⚠️ |

USB 功能是否可用取决于内核、Gadget HAL 和厂商 ROM，尤其是 **USB 网络共享**。应用后模块会校验实际状态，失败会提示。

> 兼容性策略：Android 16+ 自动去掉 `svc` 的 adb 组合；旧版 Android 保留完整组合；完整组合被 ROM 拒绝时会自动回退纯数据功能；`sys.usb.state` 缺失时从 configfs / `svc getFunctions` 读取实际状态。不同厂商 ROM 的真机行为仍需实际验证。

---

## 安装

1. 从 [Releases](https://github.com/kazaf080726/usb-mode-controller/releases/latest) 下载 `USB-Mode-v1.0.3.zip`。
2. 在 KernelSU / APatch / Magisk / MMRL 中进入「模块」→「安装」，选择 zip。
3. 重启设备。
4. 打开管理器中的模块页面，点击「打开 WebUI」。

安装器会写入默认配置（`每次开机询问`），默认等待期间使用「仅充电」。

> WebUI 打不开时：确认是从 KernelSU / APatch / MMRL 的模块页面进入，或安装
> [KsuWebUI](https://github.com/5ec1cff/KsuWebUIStandalone/releases) 后从它的入口打开本模块。

### 管理器内自动更新

从 v1.0.3 起，`module.prop` 内置 `updateJson`，指向仓库根目录的
[`update.json`](https://raw.githubusercontent.com/kazaf080726/usb-mode-controller/main/update.json)。
Magisk / KernelSU / SukiSU / ReSukiSU / APatch 管理器打开模块页时会读取并比较
`versionCode`，发现新版本后可直接在管理器里下载安装，无需手动找 zip。

> 更新清单只包含版本号、zip 地址和 changelog 地址；管理器自身的检查频率和网络访问决定提示时机。SukiSU Nova 的模块页默认只加载列表，**下拉刷新**（或重新进入模块页）才会触发 `updateJson` 检查。

---

## 使用

### 1. 推荐流程

1. 在「USB 模式」中选择一个模式（例如「文件传输」）。
2. 在「开机行为」选择：
   - **每次询问**：每次开机提示选择；等待期间使用「等待选择期间先使用」的模式。
   - **固定模式**：开机后自动应用当前选择。
3. 点击「保存并应用」。

### 2. 模式说明

| 模式 | functions | 说明 |
| --- | --- | --- |
| 仅充电 | `none`（svc 传空函数） | 不暴露数据，最安全 |
| 文件传输 | `mtp`（可加 `adb`） | 电脑访问手机文件 |
| 传输照片 | `ptp`（可加 `adb`） | 相机 / 照片协议 |
| MIDI | `midi`（可加 `adb`） | 连接音乐设备 |
| USB 网络共享 | `rndis` / `ncm` | 把手机网络共享给电脑（实验性） |
| 仅调试 | `adb` | 只启用 ADB |
| 自定义 | 自定义 | 例如 `mtp,adb`、`ncm`、`audio_source`、`accessory` |

### 3. 关于“每次开机自动问”

模块本身不包含 Android App，因此不能弹出原生对话框。询问由 **通知 + WebUI** 实现：

- 安装 **KsuWebUI** 或 **MMRL** 后，模块可以尝试自动打开本模块 WebUI；
- 官方 KernelSU 管理器不支持脚本 deep-link 到模块页面，会退化为发通知 / 打开管理器；
- 锁屏或息屏时 Activity 可能不会显示，解锁后手动打开模块即可；待选择状态会保留。

### 4. ADB 说明

先区分两个开关：

- **模块的「同时开启 ADB」**：只是让模块在请求 USB functions 时带上 `adb`。
- **系统的「USB 调试」**（`adb_enabled`）：由 Android 自己决定是否在 USB 上暴露 ADB。

AOSP 在「USB 调试」开启时，会把仅充电（`FUNCTION_NONE`）映射为 ADB，也会在数据功能后附加 ADB。因此即使模块的 ADB 开关关闭，只要系统 USB 调试还开着，实际 `sys.usb.state` 仍可能是 `mtp,adb` / `midi,adb`。模块无法绕过这一系统行为；要彻底关闭 ADB，请在开发者选项关闭「USB 调试」。v1.0.3 的 WebUI 会在这种状态下标注「系统 ADB」，并在状态原始行显示 `系统ADB=开`。

**Android 16+ 额外变化**：`UsbService.areSettableFunctions` 只接受单个数据功能（MTP / PTP / RNDIS / MIDI / NCM / UVC），不再接受 `adb` 或 adb 组合。模块会给 `svc usb setFunctions` 传纯数据功能，ADB 由系统按「USB 调试」自动附加；传给 `sys.usb.config` 的回退值仍保留完整组合。Android 11–15 则保留完整组合，ADB 开关仍然生效。

---

## 高级选项

| 选项 | 默认 | 说明 |
| --- | --- | --- |
| 开机前写入系统默认 | 开 | 固定模式时在 `post-fs-data` 用 `resetprop -n` 写入 `persist.sys.usb.config` 的内存值，不写磁盘、不触发 init。无 `resetprop` 时跳过 |
| 强制保持 | 关 | 每 8 秒检查状态，被系统改回时重新应用（30 秒节流）；保存后重启生效 |
| 发送通知 | 开 | 询问、失败时提醒 |
| 开机提示方式 | 自动打开 WebUI，失败则打开管理器 | `0` 仅通知；`1` 只尝试 KsuWebUI / MMRL；`2` 失败后打开根管理器 |
| 开机后延迟 | 8 秒 | `sys.boot_completed=1` 后再等待的时间 |

`post-fs-data` 阶段禁止使用 `setprop`（Magisk 会死锁），模块只使用 `resetprop -n`，且只影响本次开机的内存属性。

---

## 工作原理

1. `post-fs-data.sh` → `usb_mode.sh early`：
   - 固定模式 + 开启「开机前写入系统默认」：用 `resetprop -n` 写入内存属性；
   - 询问 / 关闭该选项 / tether：不在该阶段写属性；
   - 卸载脚本同样只使用 `resetprop -n`。
2. `service.sh` 在后台调用 `usb_mode.sh boot`：
   - 等待 `sys.boot_completed=1`，延迟后应用；
   - **询问模式**：临时模式 → `boot.pending` → 通知 → 尝试打开 WebUI → 15 分钟临时守护；
   - **固定模式**：应用 + 约 40 秒内复查/重试 3 次；失败发通知；开启「强制保持」时启动看门狗。
3. 应用方法按以下顺序尝试并校验：
   `svc usb setFunctions` → `cmd usb setFunctions` → `setprop sys.usb.config` → tether 的 `cmd tethering start --usb` / NCM 回退。

数据目录：

```text
/data/adb/usb_mode/
├── config.conf                     # 用户配置
├── usb_mode.log                    # 运行日志
├── boot.pending                    # 本次开机待选择标记
├── last.conf                       # 最近一次应用结果
├── orig.persist.sys.usb.config     # persist 原值记录（含 boot_id）
├── watchdog.pid
└── pendingguard.pid
```

---

## 诊断 / 排查

WebUI →「诊断」→「运行诊断」，可查看：

- Android 版本、Root 类型、UID；
- `svc` / `cmd` / `resetprop` / `am` / `pm` / `monkey` 是否存在；
- `sys.usb.config`、`sys.usb.state`、`persist.sys.usb.config`；
- `svc usb getFunctions`、configfs、Gadget HAL；
- 是否安装了 KsuWebUI / MMRL / 各根管理器。

日志：WebUI →「日志」，或

```sh
su -c 'sh /data/adb/modules/usb_mode/usb_mode.sh log 200'
```

### 常见问题

**开机没有弹窗？**
- 「每次询问」在 `sys.boot_completed=1` 之后触发，最好等解锁/亮屏；
- 没装 KsuWebUI / MMRL 时系统只能发通知，不能强制弹出模块页面；
- 查看诊断里的「WebUI 宿主」和日志中的 `auto open webui failed`。

**选了「仅充电」但电脑还能 adb？**
见上文 ADB 说明：USB 调试开启时系统会保留 ADB；请关闭 USB 调试。

**电脑识别不到 MTP？**
检查线材/接口、解锁手机后再试；诊断中确认 `sys.usb.state` 是否为 `mtp` / `mtp,adb`；Windows 可能需要 MTP 驱动。

**USB 网络共享没有网络？**
该模式依赖系统 tethering 服务，部分 ROM 只设置 RNDIS 函数但不会自动启动共享；模块会先尝试 `cmd tethering start --usb`，再回退 `svc usb setFunctions rndis`。

**WebUI 显示「未检测到 WebUI 接口」？**
必须从 KernelSU / APatch 模块页或 KsuWebUI / MMRL 打开；MMRL 需在「设置 → 模块与权限 → 本模块」允许 `ksu.exec`。

**点「保存并应用」一直转圈？**
v1.0.2 已修复：旧版保存后同步启动后台看门狗，KsuWebUI 的 root shell 不返回。现在保存改为单条 `saveall` 命令，WebUI 不再同步启动守护进程；「强制保持」重启后由开机流程启动。

---

## 卸载

在管理器中卸载模块即可。卸载脚本会：

1. 停止看门狗 / 临时守护进程；
2. 用 `resetprop -n` 尝试恢复 `persist.sys.usb.config` 的内存值（不写磁盘）；
3. 删除 `/data/adb/usb_mode`。

---

## 开发与测试

```text
usb-mode-controller/
├── module/                  # 刷入包内容（zip 根目录）
│   ├── module.prop
│   ├── customize.sh
│   ├── post-fs-data.sh
│   ├── service.sh
│   ├── action.sh
│   ├── uninstall.sh
│   ├── usb_mode.sh          # 核心控制脚本
│   ├── config.example.conf
│   ├── webroot/             # WebUI
│   └── META-INF/            # Magisk 安装入口
├── tests/                   # PC 端测试（不进入 zip）
├── docs/                    # 预览图
├── build.ps1
└── LICENSE
```

构建：

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

输出 `dist/USB-Mode-v1.0.3.zip`。

测试：

```bash
# Shell 逻辑（用桩命令模拟 Android；Git Bash / WSL / Linux）
bash tests/run-tests.sh

# WebUI（Node.js + jsdom）
cd tests
npm install
node ui-test.js
```

---

## 限制与声明

- 模块不包含 Android App，无法在锁屏界面弹出原生对话框；「询问」通过通知 + WebUI 实现，最佳体验需要 KsuWebUI 或 MMRL。
- 不同厂商的 USB HAL、SELinux 策略差异较大，无法保证所有设备、所有模式都可用；请先用「诊断」确认。
- USB 网络共享标记为实验性，实际联网还取决于系统 tethering 服务。
- 修改 `persist.sys.usb.config` 会影响开机早期 USB 行为；模块在 `post-fs-data` 只使用 `resetprop -n` 写内存、不写磁盘。如果选择「仅充电」并开启该选项，开机阶段仍可能因「USB 调试」显示 ADB。可通过 Magisk 安全模式 / recovery 删除模块恢复。
- 本项目不联网、不收集数据、不包含预编译二进制；所有逻辑均可在源码中审阅。

详细中文手册见 [module/README.md](module/README.md)。

---

## License

[MIT](LICENSE)
