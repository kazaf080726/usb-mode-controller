#!/system/bin/sh
# ------------------------------------------------------------
# 模块“操作”按钮（Magisk 28+ / KernelSU / APatch）
# 打印状态，并尝试打开 WebUI
# ------------------------------------------------------------
MODDIR=${0%/*}
if [ -f "$MODDIR/usb_mode.sh" ]; then
  sh "$MODDIR/usb_mode.sh" status
  echo ""
  echo "正在尝试打开 WebUI..."
  sh "$MODDIR/usb_mode.sh" webui-open
  echo ""
  echo "若没有自动打开，请到模块页点击「打开 WebUI」。"
fi
exit 0
