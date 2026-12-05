#!/system/bin/sh
# ------------------------------------------------------------
# USB 模式控制器 - post-fs-data 阶段
# 固定模式 + persist_fix=1 时，尽早把 USB 配置注入系统属性，
# 让 init 在开机早期就按所选模式拉起 USB gadget。
# 本脚本必须快速返回，不做长时间等待。
# ------------------------------------------------------------
MODDIR=${0%/*}
if [ -f "$MODDIR/usb_mode.sh" ]; then
  sh "$MODDIR/usb_mode.sh" early
fi
exit 0
