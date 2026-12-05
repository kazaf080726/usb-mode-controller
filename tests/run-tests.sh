#!/bin/bash
# 在 PC 上用桩命令模拟 Android 环境，验证 usb_mode.sh 的核心逻辑。
# 运行： bash tests/run-tests.sh
set -u

BASE=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT="$BASE/module/usb_mode.sh"
TMP=$(mktemp -d)
STUB="$TMP/bin"
STATE="$TMP/state"
APP="$TMP/app"
mkdir -p "$STUB" "$STATE"
export STUB_STATE="$STATE"
export USB_MODE_APP_DIR="$APP"
export PATH="$STUB:$PATH"

PASS=0
FAIL=0
check() {
  desc=$1
  shift
  if "$@"; then
    PASS=$((PASS + 1))
    echo "PASS: $desc"
  else
    FAIL=$((FAIL + 1))
    echo "FAIL: $desc"
  fi
}

run() {
  sh "$SCRIPT" "$@"
}

# ---------------- stubs ----------------
cat > "$STUB/id" <<'EOF'
#!/bin/sh
if [ "${1:-}" = "-u" ]; then echo 0; else echo "uid=0(root) gid=0(root)"; fi
EOF

cat > "$STUB/getprop" <<'EOF'
#!/bin/sh
P="$STUB_STATE/props"
[ -f "$P" ] || exit 0
if [ -z "${1:-}" ]; then cat "$P"; exit 0; fi
sed -n "s/^$1=//p" "$P" | head -n 1
EOF

cat > "$STUB/setprop" <<'EOF'
#!/bin/sh
P="$STUB_STATE/props"
name=$1
val=${2:-}
printf '%s=%s\n' "$name" "$val" >> "$STUB_STATE/setprop_calls"
grep -v "^$name=" "$P" > "$P.tmp" 2>/dev/null
mv "$P.tmp" "$P"
echo "$name=$val" >> "$P"
if [ "$name" = "sys.usb.config" ] || [ "$name" = "persist.sys.usb.config" ]; then
  grep -v "^sys.usb.state=" "$P" > "$P.tmp" 2>/dev/null; mv "$P.tmp" "$P"
  echo "sys.usb.state=$val" >> "$P"
  echo "$val" > "$STUB_STATE/usb"
fi
exit 0
EOF

cat > "$STUB/resetprop" <<'EOF'
#!/bin/sh
# 模拟 Magisk resetprop：-n 直接改 prop_area，不触发 sys.usb.state 变化
printf '%s\n' "$*" >> "$STUB_STATE/resetprop_calls"
del=0
while [ $# -gt 0 ]; do
  case "$1" in
    -n|-p) shift ;;
    --delete) del=1; shift ;;
    *) break ;;
  esac
done
P="$STUB_STATE/props"
name=$1
if [ "$del" = "1" ]; then
  grep -v "^$name=" "$P" > "$P.tmp" 2>/dev/null
  mv "$P.tmp" "$P"
  exit 0
fi
val=$2
grep -v "^$name=" "$P" > "$P.tmp" 2>/dev/null
mv "$P.tmp" "$P"
echo "$name=$val" >> "$P"
exit 0
EOF

cat > "$STUB/svc" <<'EOF'
#!/bin/sh
S="$STUB_STATE/usb"
P="$STUB_STATE/props"
[ -f "$STUB_STATE/svc_fail" ] && exit 1
set_state() {
  printf '%s\n' "$1" > "$S"
  grep -v '^sys.usb.state=' "$P" > "$P.tmp" 2>/dev/null; mv "$P.tmp" "$P"
  echo "sys.usb.state=$1" >> "$P"
}
case "${1:-} ${2:-}" in
  "usb getFunctions")
    [ -f "$S" ] && cat "$S" || echo none
    ;;
  "usb setFunctions")
    v=${3:-}
    [ -z "$v" ] && v=none
    printf '%s\n' "$v" >> "$STUB_STATE/svc_calls"
    if [ -f "$STUB_STATE/reject_adb" ]; then
      case ",$v," in *",adb,"*) exit 1 ;; esac
    fi
    if [ -f "$STUB_STATE/drop_adb" ]; then v=$(printf '%s' "$v" | sed 's/,adb//'); fi
    [ -z "$v" ] && v=none
    set_state "$v"
    ;;
  "usb getGadgetHalVersion")
    echo V1_2
    ;;
  "tethering help")
    echo "tethering start --usb"
    ;;
  *)
    ;;
esac
exit 0
EOF

cat > "$STUB/cmd" <<'EOF'
#!/bin/sh
S="$STUB_STATE/usb"
P="$STUB_STATE/props"
[ -f "$STUB_STATE/cmd_fail" ] && exit 1
set_state() {
  printf '%s\n' "$1" > "$S"
  grep -v '^sys.usb.state=' "$P" > "$P.tmp" 2>/dev/null; mv "$P.tmp" "$P"
  echo "sys.usb.state=$1" >> "$P"
}
case "${1:-}" in
  notification) exit 0 ;;
  usb)
    case "${2:-}" in
      getFunctions) [ -f "$S" ] && cat "$S" || echo none ;;
      setFunctions) v=${3:-}; [ -z "$v" ] && v=none; set_state "$v" ;;
    esac
    ;;
  tethering)
    case "${2:-}" in
      help) echo "tethering start --usb" ;;
      start) set_state "rndis" ;;
      stop) set_state "none" ;;
    esac
    ;;
esac
exit 0
EOF

cat > "$STUB/pm" <<'EOF'
#!/bin/sh
exit 0
EOF

cat > "$STUB/am" <<'EOF'
#!/bin/sh
exit 0
EOF

cat > "$STUB/monkey" <<'EOF'
#!/bin/sh
exit 0
EOF

cat > "$STUB/dumpsys" <<'EOF'
#!/bin/sh
echo "mWakefulness=Awake"
exit 0
EOF

chmod +x "$STUB"/*

# ---------------- initial state ----------------
cat > "$STATE/props" <<'EOF'
ro.build.version.release=16
ro.build.version.sdk=36
ro.product.model=Test Phone
ro.product.device=test
ro.product.manufacturer=Test
sys.boot_completed=1
sys.usb.state=none
sys.usb.config=charging
persist.sys.usb.config=adb
EOF
echo none > "$STATE/usb"

# ---------------- tests ----------------
out=$(run status)
check "status 包含 module=usb_mode" bash -c "echo \"$out\" | grep -q '^module=usb_mode$'"
check "status 读到 Android 16" bash -c "echo \"$out\" | grep -q '^android=16$'"
check "默认 mode=ask" bash -c "echo \"$out\" | grep -q '^mode=ask$'"
check "status 报告 state=none" bash -c "echo \"$out\" | grep -q '^state=none$'"

run set mode mtp >/dev/null
check "set mode mtp 持久化" bash -c "grep -q '^mode=mtp$' '$APP/config.conf'"

run set adb 1 >/dev/null
rm -f "$STATE/svc_calls"
out=$(run apply mtp)
check "apply mtp+adb 成功" bash -c "echo \"$out\" | grep -q '^result=ok$'"
check "apply mtp+adb method=svc" bash -c "echo \"$out\" | grep -q '^method=svc$'"
check "Android16 svc 只传 mtp（不带 adb）" bash -c "grep -qx 'mtp' '$STATE/svc_calls'"
check "Android16 svc 调用不含 adb" bash -c "! grep -q 'adb' '$STATE/svc_calls'"
check "ADB 不在 svc 时给出 adb_effective=0" bash -c "echo \"$out\" | grep -q '^adb_effective=0$'"
check "apply mtp+adb 实际状态 mtp" bash -c "cat '$STATE/usb' | grep -q '^mtp$'"
out=$(run status)
check "apply 后 status state=mtp" bash -c "echo \"$out\" | grep -q '^state=mtp$'"

run set adb 0 >/dev/null
out=$(run apply charging)
check "apply charging 成功" bash -c "echo \"$out\" | grep -q '^result=ok$'"
check "charging 实际状态 none" bash -c "cat '$STATE/usb' | grep -q '^none$'"

run set adb 1 >/dev/null
out=$(run apply charging)
check "充电+ADB 实际状态 adb" bash -c "cat '$STATE/usb' | grep -q '^adb$'"
run set adb 0 >/dev/null
out=$(run apply midi)
check "apply midi 成功" bash -c "echo \"$out\" | grep -q '^result=ok$'"
check "midi 实际状态" bash -c "cat '$STATE/usb' | grep -q '^midi$'"

out=$(run apply tether)
check "apply tether 成功" bash -c "echo \"$out\" | grep -q '^result=ok$'"
check "tether 实际状态 rndis" bash -c "cat '$STATE/usb' | grep -q '^rndis$'"

# functions 已经是 rndis 时也要重新尝试 tethering 服务，不能只报 already
out=$(run apply tether)
check "tether 不走 already 捷径" bash -c "echo \"$out\" | grep -q '^method=tethering$'"

run set mode custom >/dev/null
run set custom_functions "uac1" >/dev/null
out=$(run apply custom)
check "apply custom(uac1) 成功" bash -c "echo \"$out\" | grep -q '^result=ok$'"
check "custom 实际状态 uac1" bash -c "cat '$STATE/usb' | grep -q '^uac1$'"

# svc/cmd 都不可用时回退 setprop
touch "$STATE/svc_fail" "$STATE/cmd_fail"
out=$(run apply ptp)
check "回退 setprop 成功" bash -c "echo \"$out\" | grep -q '^result=ok$'"
check "回退 setprop method=setprop" bash -c "echo \"$out\" | grep -q '^method=setprop$'"
check "回退 setprop 实际状态 ptp" bash -c "cat '$STATE/usb' | grep -q '^ptp$'"
rm -f "$STATE/svc_fail" "$STATE/cmd_fail"

# ADB 未生效时给出 adb_effective=0（Android 16 上 svc 不再携带 adb）
run set adb 1 >/dev/null
rm -f "$STATE/svc_calls"
out=$(run apply midi)
check "ADB 不在 svc 时仍成功" bash -c "echo \"$out\" | grep -q '^result=ok$'"
check "ADB 未生效标记" bash -c "echo \"$out\" | grep -q '^adb_effective=0$'"
check "midi 实际状态" bash -c "cat '$STATE/usb' | grep -q '^midi$'"
run set adb 0 >/dev/null

# Android 15 及更早：svc 仍使用完整 adb 组合
setprop ro.build.version.release 15
setprop ro.build.version.sdk 35
run set adb 1 >/dev/null
rm -f "$STATE/svc_calls"
out=$(run apply midi)
check "Android15 svc 传 midi,adb" bash -c "grep -qx 'midi,adb' '$STATE/svc_calls'"
check "Android15 apply midi+adb 成功" bash -c "echo \"$out\" | grep -q '^result=ok$'"
check "Android15 实际状态 midi,adb" bash -c "cat '$STATE/usb' | grep -q '^midi,adb$'"

# Android 15 上某些 ROM 也拒绝 adb 组合：完整失败后应回退纯数据功能
touch "$STATE/reject_adb"
rm -f "$STATE/svc_calls"
out=$(run apply mtp)
check "adb 组合被拒时回退纯 mtp 成功" bash -c "echo \"$out\" | grep -q '^result=ok$'"
check "回退后 svc 包含 mtp" bash -c "grep -qx 'mtp' '$STATE/svc_calls'"
check "回退后状态 mtp" bash -c "cat '$STATE/usb' | grep -q '^mtp$'"
rm -f "$STATE/reject_adb"

# 恢复当前 Android 16 环境
setprop ro.build.version.release 16
setprop ro.build.version.sdk 36
run set adb 0 >/dev/null
run apply charging >/dev/null

run set mode ask >/dev/null
run set boot_delay 0 >/dev/null
run set prompt_delay 0 >/dev/null
run set auto_open 0 >/dev/null
run set persist_fix 1 >/dev/null
out=$(run boot)
check "boot ask 写入 pending" bash -c "[ -f '$APP/boot.pending' ]"
check "pending_mode=charging" bash -c "sed -n '3p' '$APP/boot.pending' | grep -q '^charging$'"
check "boot ask 默认充电" bash -c "cat '$STATE/usb' | grep -q '^none$'"
run pending-clear >/dev/null
check "pending-clear 删除标记" bash -c "[ ! -f '$APP/boot.pending' ]"

# 固定模式 + persist 注入（post-fs-data 必须只用 resetprop -n，不能有 setprop）
run set mode ptp >/dev/null
run set boot_delay 0 >/dev/null
rm -f "$STATE/setprop_calls" "$STATE/resetprop_calls"
out=$(run early)
check "early 注入 persist" bash -c "grep -q '^persist.sys.usb.config=ptp$' '$STATE/props'"
check "early 未调用 setprop（避免 Magisk 死锁）" bash -c "[ ! -s '$STATE/setprop_calls' ]"
check "early 使用 resetprop -n" bash -c "grep -q '^-n persist.sys.usb.config ptp$' '$STATE/resetprop_calls'"
check "early 不触发 sys.usb.state 变化" bash -c "grep -q '^sys.usb.state=none$' '$STATE/props'"

# 切回 ask 恢复原 persist
run set mode ask >/dev/null
check "切回 ask 恢复 persist=adb" bash -c "grep -q '^persist.sys.usb.config=adb$' '$STATE/props'"

# 非法配置拒绝
out=$(run set mode hack)
check "非法 mode 被拒绝" bash -c "echo \"$out\" | grep -q '^result=fail$'"
out=$(run set boot_delay abc)
check "非法 boot_delay 被拒绝" bash -c "echo \"$out\" | grep -q '^result=fail$'"

# 批量保存（WebUI 单条命令）
out=$(run saveall "mode=ptp" "adb=1" "keep=1" "auto_open=2" "boot_delay=5")
check "saveall 成功" bash -c "echo \"$out\" | grep -q '^result=ok$'"
check "saveall 写入 mode=ptp" bash -c "grep -q '^mode=ptp$' '$APP/config.conf'"
check "saveall 写入 adb=1" bash -c "grep -q '^adb=1$' '$APP/config.conf'"
check "saveall 写入 keep=1" bash -c "grep -q '^keep=1$' '$APP/config.conf'"
out=$(run saveall "mode=hack")
check "saveall 拒绝非法值" bash -c "echo \"$out\" | grep -q '^result=fail$'"
run set mode ask >/dev/null
run set adb 0 >/dev/null
run set keep 0 >/dev/null
run set boot_delay 8 >/dev/null

# 诊断/日志
out=$(run diag)
check "diag 输出 USB 属性段" bash -c "echo \"$out\" | grep -q '\\[USB 属性\\]'"
out=$(run log 20)
check "log 命令可执行" test -n "$out"

# 原值为空时也能恢复（删除内存属性）
printf '' > "$APP/orig.persist.sys.usb.config"
printf 'mtp\n' > "$STATE/usb"
"$STUB/setprop" persist.sys.usb.config "mtp" >/dev/null 2>&1
out=$(run restore-persist)
persist_now=$(getprop persist.sys.usb.config 2>/dev/null)
check "空原值恢复 persist 为空" test -z "$persist_now"
check "空原值恢复返回 ok" bash -c "echo \"$out\" | grep -q '^result=ok$'"

# 清理
run cleanup >/dev/null 2>&1
check "cleanup 删除数据目录" bash -c "[ ! -d '$APP' ]"

echo ""
echo "===================="
echo "PASS=$PASS FAIL=$FAIL"
echo "===================="
rm -rf "$TMP"
[ "$FAIL" -eq 0 ]
