#!/system/bin/sh
# ------------------------------------------------------------
# USB 模式控制器 - late_start service
# 等待开机完成 -> 应用固定模式 / 发起“本次开机”询问
# 必须放到后台，避免拖慢开机流程。
# ------------------------------------------------------------
MODDIR=${0%/*}
if [ -f "$MODDIR/usb_mode.sh" ]; then
  ( sh "$MODDIR/usb_mode.sh" boot ) >/dev/null 2>&1 &
fi
exit 0
