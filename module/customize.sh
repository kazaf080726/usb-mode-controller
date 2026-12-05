#!/system/bin/sh
# ------------------------------------------------------------
# USB 模式控制器 - 安装脚本
# 兼容 Magisk / KernelSU / APatch
# ------------------------------------------------------------

if ! command -v ui_print >/dev/null 2>&1; then
  ui_print() { echo "$1"; }
fi

# shellcheck disable=SC2034  # 由模块安装器读取
SKIPUNZIP=0

ui_print "*******************************"
ui_print "   USB 模式控制器 v1.0.0"
ui_print "*******************************"

if [ -z "$MODPATH" ]; then
  MODPATH="$(cd "${0%/*}" 2>/dev/null && pwd)"
fi

ui_print "- 安装目录: $MODPATH"
[ -f "$MODPATH/webroot/index.html" ] && ui_print "- WebUI: 已内置"

# 配置与日志放在模块目录之外，升级模块不会丢失
mkdir -p /data/adb/usb_mode 2>/dev/null
chmod 700 /data/adb/usb_mode 2>/dev/null
if [ ! -f /data/adb/usb_mode/config.conf ]; then
  if [ -f "$MODPATH/config.example.conf" ]; then
    cp -f "$MODPATH/config.example.conf" /data/adb/usb_mode/config.conf 2>/dev/null
    chmod 600 /data/adb/usb_mode/config.conf 2>/dev/null
    ui_print "- 已写入默认配置（开机询问）"
  fi
fi

# 脚本权限（webroot 的权限/SELinux 上下文交给管理器处理）
chmod 755 "$MODPATH"/*.sh 2>/dev/null
chmod 644 "$MODPATH/module.prop" 2>/dev/null

# KernelSU 会自行处理 webroot 的 SELinux 上下文，这里不要改
ui_print "- 安装完成"
ui_print "- 重启后在 KernelSU / APatch 的模块页打开 WebUI"
ui_print "- 默认每次开机询问；可在 WebUI 改为固定模式"
