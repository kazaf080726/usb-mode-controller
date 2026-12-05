# USB 模式控制器（usb_mode）

一个 Magisk / KernelSU / APatch 模块：**每次开机自动设置 USB 用途**，或者**每次开机询问你**，并提供 WebUI 配置界面。

支持的模式：仅充电、文件传输（MTP）、传输照片（PTP）、MIDI、USB 网络共享（RNDIS / NCM）、仅调试（ADB）、自定义 functions。

> 版本：v1.0.3 · 模块 ID：`usb_mode`

---

## 1. 功能

- **每次开机询问**：开机后先使用一个安全的临时模式（默认「仅充电」），同时发送通知并尽量自动打开选择页；选择后立即切换。
- **固定模式**：开机后自动切换到所选 USB 模式，可选在 `post-fs-data` 用 `resetprop -n` 写入内存属性。
- **立即应用**：不重启也能切换当前 USB 模式。
- **ADB 开关**：MTP / PTP / MIDI 可尝试要求 `adb`；仅充电时开启会尝试要求 ADB。**Android 16+ 的 ADB 由系统「USB 调试」开关控制**，`svc` 不再接受 adb 组合，模块会自动只传数据功能。
- **多级回退**：优先调用系统 USB 服务，失败后依次尝试 `cmd`、`sys.usb.config` 属性，并对网络共享尝试 `ncm`。
- **诊断与日志**：WebUI 内查看设备 USB 属性、可用命令、configfs、resetprop、WebUI 宿主与运行日志。
- **配置持久**：配置和日志位于 `/data/adb/usb_mode`，升级模块不丢失。

---

## 2. 兼容性

| 环境 | 开机脚本 | WebUI |
| --- | --- | --- |
| KernelSU / SukiSU / KernelSU-Next | ✅ | ✅ 管理器内直接打开 |
| APatch | ✅ | ✅ 管理器内直接打开 |
| MMRL（模块管理器） | ✅ | ✅ 需在 MMRL 设置中允许 `ksu.exec` |
| Magisk | ✅ | 需要安装 KsuWebUI 或 MMRL；Magisk 自身没有 WebUI |
| Android 版本 | 建议 Android 11+ | 建议 Android 11+ |
| Android 11–15 | ✅ 保留 adb 组合 | ✅ ADB 开关可用 |
| Android 16+ | ✅ 自动去掉 adb 组合，ADB 由系统控制 | ✅ |
| 无 `sys.usb.state` | ✅ 回退 configfs / `svc getFunctions` | ✅ |

USB 功能的支持程度取决于内核和厂商 ROM，尤其是 **USB 网络共享**。模块会在应用后校验实际状态，并在失败时给出提示。

> 兼容策略：Android 16+ 自动从 `svc` 去掉 adb；旧版 Android 使用完整组合；ROM 拒绝 adb 组合时自动回退纯数据功能。厂商私有 functions 可用「自定义」填写。

---

## 3. 安装

1. 下载 `USB-Mode-v1.0.3.zip`。
2. 在 KernelSU / APatch / Magisk / MMRL 中进入「模块」→「安装」→ 选择 zip。
3. 重启设备。
4. 打开管理器中的模块页面，点击「打开 WebUI」。

安装器会把默认配置写入 `/data/adb/usb_mode/config.conf`，默认行为是**每次开机询问**。

> WebUI 打不开时：确认是从 KernelSU / APatch / MMRL 的模块页面进入，或安装
> [KsuWebUI](https://github.com/5ec1cff/KsuWebUIStandalone/releases) 后从它的入口打开本模块。

### 管理器内自动更新

从 v1.0.3 起 `module.prop` 增加了 `updateJson`，管理器会读取仓库根目录的
`update.json` 并比较 `versionCode`。发现新版本后可直接在 Magisk / KernelSU /
SukiSU / ReSukiSU / APatch 的模块页更新，无需手动下载 zip。

---

## 4. 使用

### 4.1 推荐配置流程

1. 在「USB 模式」中点选一个模式（例如「文件传输」）。
2. 选择「开机行为」：
   - **每次询问**：每次开机都提示你选择；等待期间使用下面「等待选择期间先使用」的模式。
   - **固定模式**：开机后自动应用当前选中的模式。
3. 点击「保存并应用」。

### 4.2 自动弹窗（可选项）

「每次询问」模式依赖 WebUI 宿主来弹出选择页：

- 安装 **KsuWebUI** 或 **MMRL** 后，模块可以通过 `am start` 直接打开本模块 WebUI；
- 也可以把「开机提示方式」设为「仅通知」，然后按通知提示手动打开模块 WebUI（通知本身没有按钮）；
- 官方 KernelSU 管理器**不支持**从脚本直接 deep-link 到模块 WebUI。选择「自动打开 WebUI，失败则打开管理器」时，会退化为打开管理器 App。

### 4.3 模式说明

| 模式 | functions | 说明 |
| --- | --- | --- |
| 仅充电 | `none`（svc 传空函数） | 不暴露数据，最安全 |
| 文件传输 | `mtp`（可加 `adb`） | 电脑访问手机文件 |
| 传输照片 | `ptp`（可加 `adb`） | 相机 / 照片协议 |
| MIDI | `midi`（可加 `adb`） | 连接音乐设备 |
| USB 网络共享 | `rndis` / `ncm` | 把手机网络共享给电脑（实验性） |
| 仅调试 | `adb`（Android 16+ 由系统控制） | 只启用 ADB |
| 自定义 | 自定义 | 例如 `mtp,adb`、`ncm`、`audio_source`、`accessory` |

### 4.4 命令行

```sh
su -c 'sh /data/adb/modules/usb_mode/usb_mode.sh status'
su -c 'sh /data/adb/modules/usb_mode/usb_mode.sh apply mtp'
su -c 'sh /data/adb/modules/usb_mode/usb_mode.sh set mode mtp'
su -c 'sh /data/adb/modules/usb_mode/usb_mode.sh set adb 1'
su -c 'sh /data/adb/modules/usb_mode/usb_mode.sh daemons-restart'
su -c 'sh /data/adb/modules/usb_mode/usb_mode.sh diag'
```

> 修改配置后如果需要立即让「强制保持」生效，执行一次 `daemons-restart`。

---

## 5. 高级选项

| 选项 | 默认 | 说明 |
| --- | --- | --- |
| 开机前写入系统默认 | 开 | 固定模式时，在 `post-fs-data` 用 `resetprop -n` 把 functions 注入 `persist.sys.usb.config` 的内存值（不触发 init 属性事件、不写磁盘）。该阶段禁止 `setprop`（Magisk 会死锁）；无 `resetprop` 时跳过，不影响运行时切换 |
| 强制保持 | 关 | 每 8 秒检查一次状态，被系统改回时重新应用（30 秒节流）。保存后重启生效 |
| 发送通知 | 开 | 询问、失败时发通知 |
| 开机提示方式 | 自动打开 WebUI，失败则打开管理器 | `0` 仅通知；`1` 只尝试 KsuWebUI / MMRL；`2` 失败后打开根管理器 |
| 开机后延迟 | 8 秒 | 等 `sys.boot_completed=1` 后再延迟这么久 |
| 弹窗延迟 | 12 秒 | 通知发出后，自动打开 WebUI 前再等待一会（配置文件字段 `prompt_delay`） |

---

## 6. 工作原理

### 开机流程

1. `post-fs-data.sh` 调用 `usb_mode.sh early`：
   - 固定模式 + 开启「开机前写入系统默认」时，用 `resetprop -n` 把目标 functions 写入 `persist.sys.usb.config` 的内存值（避开 Magisk 在 post-fs-data 阶段禁止 `setprop` 的死锁问题）；
   - 询问模式、关闭该选项或 tether 模式时，不在 post-fs-data 做任何属性写入；稍后在 late_start 安全恢复旧值；
2. `service.sh` 在后台调用 `usb_mode.sh boot`：
   - 等待 `sys.boot_completed=1`，再延迟 `boot_delay` 秒；
   - **询问模式**：应用「等待选择期间」的模式 → 写入 `boot.pending` → 通知 → 尝试打开 WebUI → 启动 15 分钟临时守护，防止系统改回；
   - **固定模式**：应用所选模式，并在约 40 秒内复查/重试 3 次；开启「强制保持」时启动看门狗。

### 应用方法与校验

按顺序尝试：

1. `svc usb setFunctions <functions>`（系统 USB 服务，最可靠）
2. `cmd usb setFunctions <functions>`
3. `setprop sys.usb.config <functions>`（init 触发）
4. USB 网络共享额外尝试 `cmd tethering start --usb` 和 `ncm`

每次写入后同时读取 `sys.usb.state` 与 `svc usb getFunctions` 校验，任一满足目标即视为成功；ADB 未生效会在 WebUI 中提示。

### 数据文件

```
/data/adb/usb_mode/
├── config.conf                     # 用户配置
├── usb_mode.log                    # 运行日志
├── boot.pending                    # 本次开机待选择标记
├── last.conf                       # 最近一次应用结果
├── orig.persist.sys.usb.config     # persist 属性原值（用于恢复）
├── watchdog.pid
└── pendingguard.pid
```

---

## 7. 诊断 / 排查

WebUI →「诊断」→「运行诊断」，会输出：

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
- 「每次询问」只在 `sys.boot_completed=1` 之后触发，且要先解锁/亮屏才容易看到 Activity；
- 没装 KsuWebUI / MMRL 时，系统只能发通知，不能强制弹出模块页面；
- 检查 WebUI 诊断里的「WebUI 宿主」一栏；日志中会有 `auto open webui failed`。

**ADB 开关关了，为什么还显示「+ADB」？**
模块的 ADB 开关只控制是否向 USB functions 请求 `adb`；系统的「USB 调试」（`adb_enabled`）开启时，Android 会自行把 ADB 附加到数据功能上。v1.0.3 的 WebUI 会标注「系统 ADB」并显示 `系统ADB=开`。要彻底关闭 ADB，请在开发者选项关闭「USB 调试」；**Android 16+ 的 `svc` 本身也不接受 adb 组合**。

**Android 15 / 16 的兼容策略？**
Android 11–15 保留完整 adb 组合，ADB 开关生效；Android 16+ 自动给 `svc` 去掉 adb，ADB 交给系统。若某些 ROM 在旧版本也拒绝 adb 组合，模块会自动回退纯数据功能；`sys.usb.state` 缺失时从 configfs / `svc getFunctions` 读取实际状态。

**WebUI 显示「状态数据无效」？**
v1.0.1 已修复：KsuWebUI 等宿主只返回多行输出的最后一行，WebUI 现在用 base64 单行传输再解码。

**点「保存并应用」一直转圈？**
v1.0.2 已修复：旧版保存后会同步启动后台看门狗，KsuWebUI 的 root shell 不返回。v1.0.2 改为单条 `saveall` 保存命令，WebUI 不再启动守护进程；「强制保持」在重启后由开机流程启动。

**电脑识别不到 MTP？**
- 可能是线材/接口问题；
- 部分 ROM 在锁屏状态下不暴露 MTP，解锁后再试；
- 在诊断中确认 `sys.usb.state` 是否为 `mtp` 或 `mtp,adb`；
- Windows 可能需要安装/更新 MTP 驱动。

**USB 网络共享没有网络？**
- 该模式依赖系统的 tethering 服务，部分 ROM 只设置 RNDIS 函数但不会自动启动共享；
- 模块会先尝试 `cmd tethering start --usb`（若该版本支持），否则退回 `svc usb setFunctions rndis`；
- 可在系统设置中确认「USB 网络共享」开关状态。

**WebUI 显示「未检测到 WebUI 接口」？**
- 必须从 KernelSU / APatch 模块页或 KsuWebUI / MMRL 打开；
- MMRL 需要在「设置 → 模块与权限 → 本模块」中允许 `ksu.exec`。

**修改 persist 属性失败？**
- 部分设备需要 `resetprop`（Magisk / 部分 KernelSU 分支提供）；没有 `resetprop` 时会跳过 post-fs-data 注入，运行时切换仍然有效。
- 失败会记录到日志，但运行时应用仍然有效。

---

## 8. 卸载

在管理器中卸载模块即可。卸载脚本会：

1. 停止看门狗 / 临时守护进程；
2. 用 `resetprop -n` 尝试恢复 `persist.sys.usb.config` 的内存值（卸载脚本可能运行在 post-fs-data，不能使用 `setprop`；模块不写该属性的磁盘值）；
3. 删除 `/data/adb/usb_mode` 下的配置与日志。

---

## 9. 构建与测试（开发）

```text
USB-Mode-Module/
├── module/                  # 打包进 zip 的内容（zip 根目录）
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
├── tests/                   # PC 端模拟测试（不进入 zip）
└── build.ps1
```

- 构建：

  ```powershell
  powershell -ExecutionPolicy Bypass -File .\build.ps1
  ```

  输出 `dist/USB-Mode-v1.0.3.zip`。

- Shell 逻辑测试（使用桩命令模拟 Android）：

  ```bash
  bash tests/run-tests.sh
  ```

- WebUI 测试（jsdom）：

  ```bash
  npm install jsdom
  node tests/ui-test.js
  ```

---

## 10. 限制与声明

- 模块不包含 Android App，因此无法在锁屏界面弹出真正的原生对话框；「询问」通过通知 + WebUI 实现，最佳体验需要 KsuWebUI 或 MMRL。
- 不同厂商的 USB HAL、SELinux 策略差异较大，无法保证所有设备、所有模式都可用；请先用「诊断」确认。
- USB 网络共享标记为实验性，实际联网还取决于系统 tethering 服务。
- 修改 `persist.sys.usb.config` 会影响开机早期 USB 行为；模块在 post-fs-data 只使用 `resetprop -n` 写内存、不写磁盘。如果选择「仅充电」并开启该选项，开机阶段仍可能因「USB 调试」显示 ADB。可通过 Magisk 安全模式 / recovery 删除模块恢复。
- 本项目不联网、不收集数据、不包含预编译二进制；所有逻辑均可在源码中审阅。

---

## 11. 致谢 / 参考

- [KernelSU Module WebUI 文档](https://kernelsu.org/guide/module-webui.html)
- [KsuWebUIStandalone](https://github.com/5ec1cff/KsuWebUIStandalone)
- [MMRL](https://github.com/MMRLApp/MMRL)
- AOSP `UsbCommand` / `UsbManager` / `init.usb.rc`

License: MIT
