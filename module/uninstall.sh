#!/system/bin/sh
# ------------------------------------------------------------
# USB 模式控制器 - 卸载脚本
# 恢复被修改的 persist.sys.usb.config，并清理配置/日志/守护进程
# ------------------------------------------------------------
MODDIR=${0%/*}
if [ -f "$MODDIR/usb_mode.sh" ]; then
  sh "$MODDIR/usb_mode.sh" cleanup >/dev/null 2>&1
fi
exit 0
