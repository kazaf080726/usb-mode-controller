#!/system/bin/sh
# ============================================================
#  USB 模式控制器 (usb_mode)  v1.0.3
#  兼容 Magisk / KernelSU / APatch
#
#  子命令：
#    status                 运行状态（key=value）
#    config                 当前配置
#    set <key> <value>      修改配置
#    apply [mode]           立即应用模式（默认读配置）
#    boot                   开机流程（service.sh 调用）
#    early                  post-fs-data 流程
#    pending-clear          清除“本次开机待选择”标记
#    pending-show           显示待选择标记
#    daemons-restart        按配置重启守护进程
#    diag                   环境诊断
#    log [n]                查看日志
#    reset                  恢复默认配置
#    webui-open             尝试打开 WebUI
#    notify-test            测试通知
#    restore-persist        恢复 persist.sys.usb.config
#    cleanup                卸载清理
#    version                版本号
# ============================================================

APP_DIR=${USB_MODE_APP_DIR:-/data/adb/usb_mode}
CONF="$APP_DIR/config.conf"
PENDING="$APP_DIR/boot.pending"
LAST="$APP_DIR/last.conf"
LOGF="$APP_DIR/usb_mode.log"
ORIG_PERSIST="$APP_DIR/orig.persist.sys.usb.config"
WATCH_PID="$APP_DIR/watchdog.pid"
GUARD_PID="$APP_DIR/pendingguard.pid"

MODULE_ID=usb_mode
SDK=$(getprop ro.build.version.sdk 2>/dev/null)
case "$SDK" in
  ''|*[!0-9]*) SDK=0 ;;
esac
VERSION=1.0.3
MAX_LOG=131072

PATH=/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:/system/bin:/system/xbin:$PATH
export PATH

# ------------------------------------------------------------
# 基础
# ------------------------------------------------------------
ensure_dir() {
  [ -d "$APP_DIR" ] || mkdir -p "$APP_DIR" 2>/dev/null
  chmod 700 "$APP_DIR" 2>/dev/null
}

write_default_conf() {
  ensure_dir
  cat > "$CONF" <<'EOF'
# USB 模式控制器配置（WebUI 会自动维护；也可手动编辑后执行 usb_mode.sh boot）
# mode: ask | charging | mtp | ptp | midi | tether | adb | custom
mode=ask
# 是否在所选功能后追加 adb（仅充电时表示“充电 + 调试”）
adb=0
# ask 模式：开机后等待选择期间先使用的模式
ask_default=charging
# mode=custom 时使用的 functions 串（逗号分隔）
custom_functions=
# 固定模式：是否在 post-fs-data 阶段把值注入 persist.sys.usb.config（更早生效）
persist_fix=1
# 固定模式：检测到系统改回时是否自动再次应用
keep=0
# 是否发送通知
notify=1
# 开机提示：0=仅通知 1=自动打开 WebUI(KsuWebUI/MMRL) 2=自动打开 WebUI，失败则打开管理器
auto_open=2
# sys.boot_completed=1 后延迟多少秒应用
boot_delay=8
# 自动打开 WebUI 前额外延迟
prompt_delay=12
EOF
  chmod 600 "$CONF" 2>/dev/null
}

ensure_conf() {
  ensure_dir
  [ -f "$CONF" ] || write_default_conf
}

conf_default() {
  case "$1" in
    mode) echo ask ;;
    adb) echo 0 ;;
    ask_default) echo charging ;;
    custom_functions) echo "" ;;
    persist_fix) echo 1 ;;
    keep) echo 0 ;;
    notify) echo 1 ;;
    auto_open) echo 2 ;;
    boot_delay) echo 8 ;;
    prompt_delay) echo 12 ;;
    *) echo "" ;;
  esac
}

conf_get() {
  _cg_key=$1
  _cg_val=""
  if [ -f "$CONF" ]; then
    _cg_val=$(sed -n "s/^${_cg_key}=//p" "$CONF" 2>/dev/null | head -n 1)
  fi
  if [ -z "$_cg_val" ]; then
    conf_default "$_cg_key"
  else
    printf '%s\n' "$_cg_val"
  fi
}

conf_set() {
  _cs_key=$1
  _cs_val=$2
  ensure_conf
  if grep -q "^${_cs_key}=" "$CONF" 2>/dev/null; then
    sed "s|^${_cs_key}=.*|${_cs_key}=${_cs_val}|" "$CONF" > "$CONF.tmp" 2>/dev/null
    if [ -s "$CONF.tmp" ]; then
      cat "$CONF.tmp" > "$CONF"
    fi
    rm -f "$CONF.tmp"
  else
    printf '%s=%s\n' "$_cs_key" "$_cs_val" >> "$CONF"
  fi
  chmod 600 "$CONF" 2>/dev/null
}

log_line() {
  ensure_dir
  if [ -f "$LOGF" ]; then
    _lg_sz=$(wc -c < "$LOGF" 2>/dev/null | tr -d ' ')
    case "$_lg_sz" in ''|*[!0-9]*) _lg_sz=0 ;; esac
    if [ "$_lg_sz" -gt "$MAX_LOG" ]; then
      tail -n 300 "$LOGF" > "$LOGF.tmp" 2>/dev/null && mv "$LOGF.tmp" "$LOGF" 2>/dev/null
    fi
  fi
  printf '%s [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$$" "$*" >> "$LOGF" 2>/dev/null
}

boot_id_value() {
  cat /proc/sys/kernel/random/boot_id 2>/dev/null | head -n 1
}

write_pid_file() {
  ensure_dir
  printf '%s\n%s\n' "$2" "$(boot_id_value)" > "$1" 2>/dev/null
  chmod 600 "$1" 2>/dev/null
}

# ------------------------------------------------------------
# 配置校验
# ------------------------------------------------------------
valid_key() {
  case "$1" in
    mode|adb|ask_default|custom_functions|persist_fix|keep|notify|auto_open|boot_delay|prompt_delay) return 0 ;;
  esac
  return 1
}

valid_value() {
  _vv_key=$1
  _vv_val=$2
  case "$_vv_key" in
    mode)
      case "$_vv_val" in ask|charging|mtp|ptp|midi|tether|adb|custom) return 0 ;; esac
      return 1 ;;
    adb|persist_fix|keep|notify)
      case "$_vv_val" in 0|1) return 0 ;; esac
      return 1 ;;
    auto_open)
      case "$_vv_val" in 0|1|2) return 0 ;; esac
      return 1 ;;
    ask_default)
      case "$_vv_val" in charging|mtp|ptp|midi|adb) return 0 ;; esac
      return 1 ;;
    boot_delay|prompt_delay)
      case "$_vv_val" in ''|*[!0-9]*) return 1 ;; esac
      [ "$_vv_val" -ge 0 ] 2>/dev/null && [ "$_vv_val" -le 300 ] 2>/dev/null && return 0
      return 1 ;;
    custom_functions)
      [ -z "$_vv_val" ] && return 0
      case "$_vv_val" in *[!a-z0-9_,]*) return 1 ;; esac
      [ "${#_vv_val}" -le 64 ] && return 0
      return 1 ;;
  esac
  return 1
}

# ------------------------------------------------------------
# USB 状态与方法
# ------------------------------------------------------------
sys_funcs() {
  # 优先读取 init 实际应用的 sys.usb.state；
  # 部分 ROM 不暴露该属性，则直接读 configfs（实际 gadget 配置），避免用
  # sys.usb.config 自证成功。
  _sf_state=$(getprop sys.usb.state 2>/dev/null)
  if [ -n "$_sf_state" ]; then
    printf '%s' "$_sf_state"
    return 0
  fi
  configfs_funcs
}

# 从 configfs 读取实际 functions；兼容不同函数目录名（如 midi.gs5）
configfs_funcs() {
  _cff_out=""
  for _cff_cfg in /config/usb_gadget/*/configs/*; do
    [ -d "$_cff_cfg" ] || continue
    for _cff_link in "$_cff_cfg"/f*; do
      [ -L "$_cff_link" ] || continue
      _cff_t=$(readlink "$_cff_link" 2>/dev/null)
      _cff_t=${_cff_t##*/}
      case "$_cff_t" in
        ffs.adb*) _cff_t=adb ;;
        ffs.mtp*) _cff_t=mtp ;;
        ffs.ptp*) _cff_t=ptp ;;
        ffs.midi*|midi.*) _cff_t=midi ;;
        ffs.rndis*|rndis.*) _cff_t=rndis ;;
        ffs.ncm*|ncm.*) _cff_t=ncm ;;
        ffs.uvc*|uvc.*) _cff_t=uvc ;;
        *) : ;;
      esac
      case ",$_cff_out," in
        *",$_cff_t,"*) : ;;
        *) _cff_out="${_cff_out}${_cff_out:+,}$_cff_t" ;;
      esac
    done
    [ -n "$_cff_out" ] && break
  done
  printf '%s' "$_cff_out"
}

svc_funcs() {
  _sv_out=""
  _sv_cur=""
  if command -v svc >/dev/null 2>&1; then
    _sv_out=$(svc usb getFunctions 2>&1 | tail -n 1)
    case "$_sv_out" in
      ''|*[!a-z0-9_,]*) : ;;
      *) _sv_cur=$_sv_out ;;
    esac
  fi
  if [ -z "$_sv_cur" ] && command -v cmd >/dev/null 2>&1; then
    _sv_out=$(cmd usb getFunctions 2>&1 | tail -n 1)
    case "$_sv_out" in
      ''|*[!a-z0-9_,]*) : ;;
      *) _sv_cur=$_sv_out ;;
    esac
  fi
  printf '%s' "$_sv_cur"
}

current_funcs() {
  _cf_cur=$(sys_funcs)
  [ -z "$_cf_cur" ] && _cf_cur=$(svc_funcs)
  [ -z "$_cf_cur" ] && _cf_cur=$(getprop sys.usb.config 2>/dev/null)
  printf '%s' "$_cf_cur"
}

target_requests_adb() {
  case "$1" in
    *adb*) return 0 ;;
  esac
  return 1
}

state_has_adb() {
  case ",$1," in
    *",adb,"*) return 0 ;;
  esac
  return 1
}

# Android 16 的 sys.usb.state 有时只反映数据功能，ADB 由 adb_enabled 控制
adb_available() {
  state_has_adb "$1" && return 0
  [ "$(settings get global adb_enabled 2>/dev/null)" = "1" ] && return 0
  return 1
}

# 目标 functions 是否已被满足（多函数时 adb 可缺省；target=adb 时要求精确 adb）
state_satisfies() {
  _ss_target=$1
  _ss_cur=$2
  case "$_ss_target" in
    ''|charging|none)
      # AOSP 在 USB 调试开启时会把 FUNCTION_NONE 映射为 ADB，
      # 因此 adb-only 也属于“仅充电”范畴（没有数据功能）。
      case "$_ss_cur" in ''|none|charging|adb) return 0 ;; esac
      return 1 ;;
  esac
  _ss_only_adb=1
  for _ss_t in $(printf '%s' "$_ss_target" | tr ',' ' '); do
    [ "$_ss_t" = "adb" ] && continue
    _ss_only_adb=0
    case ",$_ss_cur," in
      *",$_ss_t,"*) : ;;
      *) return 1 ;;
    esac
  done
  if [ "$_ss_only_adb" = "1" ]; then
    case "$_ss_cur" in
      adb) return 0 ;;
      *) return 1 ;;
    esac
  fi
  return 0
}

# 任一实际来源（init state / UsbManager）满足目标即算成功
state_ok_any() {
  _sa_target=$1
  _sa_cur=$(sys_funcs)
  [ -n "$_sa_cur" ] && state_satisfies "$_sa_target" "$_sa_cur" && return 0
  _sa_cur=$(svc_funcs)
  [ -n "$_sa_cur" ] && state_satisfies "$_sa_target" "$_sa_cur" && return 0
  _sa_cur=$(configfs_funcs)
  [ -n "$_sa_cur" ] && state_satisfies "$_sa_target" "$_sa_cur" && return 0
  return 1
}

mode_effective() {
  _me_mode=$1
  _me_target=$2
  case "$_me_mode" in
    tether)
      case ",$(sys_funcs)," in
        *,rndis,*|*,ncm,*) return 0 ;;
      esac
      case ",$(svc_funcs)," in
        *,rndis,*|*,ncm,*) return 0 ;;
      esac
      case ",$(configfs_funcs)," in
        *,rndis,*|*,ncm,*) return 0 ;;
      esac
      return 1 ;;
    *)
      state_ok_any "$_me_target" ;;
  esac
}

# 返回“最能代表当前实际模式”的 functions（优先满足目标的数据源）
effective_funcs() {
  _ef_target=$1
  _ef_sys=$(sys_funcs)
  if state_satisfies "$_ef_target" "$_ef_sys" && [ -n "$_ef_sys" ]; then
    printf '%s' "$_ef_sys"
    return 0
  fi
  _ef_svc=$(svc_funcs)
  if state_satisfies "$_ef_target" "$_ef_svc" && [ -n "$_ef_svc" ]; then
    printf '%s' "$_ef_svc"
    return 0
  fi
  _ef_cfg=$(configfs_funcs)
  if state_satisfies "$_ef_target" "$_ef_cfg" && [ -n "$_ef_cfg" ]; then
    printf '%s' "$_ef_cfg"
    return 0
  fi
  if [ -n "$_ef_sys" ]; then
    printf '%s' "$_ef_sys"
  elif [ -n "$_ef_svc" ]; then
    printf '%s' "$_ef_svc"
  else
    printf '%s' "$_ef_cfg"
  fi
}

strip_adb_funcs() {
  _stf_in=$1
  _stf_out=""
  for _stf_t in $(printf '%s' "$_stf_in" | tr ',' ' '); do
    [ "$_stf_t" = "adb" ] && continue
    _stf_out="${_stf_out}${_stf_out:+,}$_stf_t"
  done
  printf '%s' "$_stf_out"
}

build_funcs() {
  _bf_mode=$1
  _bf_adb=$2
  _bf_custom=$3
  FUNCS_SVC=""
  FUNCS_PROP=""
  VERIFY_TARGET=""
  case "$_bf_mode" in
    charging|ask)
      FUNCS_SVC=""
      FUNCS_PROP="none"
      ;;
    mtp)
      FUNCS_SVC="mtp"
      FUNCS_PROP="mtp"
      ;;
    ptp)
      FUNCS_SVC="ptp"
      FUNCS_PROP="ptp"
      ;;
    midi)
      FUNCS_SVC="midi"
      FUNCS_PROP="midi"
      ;;
    adb)
      FUNCS_SVC="adb"
      FUNCS_PROP="adb"
      ;;
    tether)
      FUNCS_SVC="rndis"
      FUNCS_PROP="rndis"
      ;;
    custom)
      FUNCS_SVC="$_bf_custom"
      FUNCS_PROP="$_bf_custom"
      ;;
    *)
      FUNCS_SVC=""
      FUNCS_PROP=""
      ;;
  esac
  if [ "$_bf_adb" = "1" ]; then
    case "$_bf_mode" in
      charging|ask|adb)
        FUNCS_SVC="adb"
        FUNCS_PROP="adb"
        ;;
      mtp|ptp|midi)
        FUNCS_SVC="${FUNCS_SVC},adb"
        FUNCS_PROP="${FUNCS_PROP},adb"
        ;;
      custom|tether)
        : # custom 由用户自行控制；tether 不强行混用 adb
        ;;
    esac
  fi
  # Android 16 (SDK 36) 的 UsbService.areSettableFunctions 只接受单个数据功能，
  # 不接受 adb 或 adb 组合；ADB 由系统根据 USB 调试开关单独处理。
  # Android 15 及更早版本仍使用完整组合，保留 ADB 开关的能力。
  SVC_ADB_MODE="full"
  if [ "$SDK" -ge 36 ]; then
    FUNCS_SVC=$(strip_adb_funcs "$FUNCS_SVC")
    SVC_ADB_MODE="stripped"
  fi
  case "$_bf_mode" in
    adb)
      VERIFY_TARGET="adb"
      ;;
    charging|ask)
      if [ "$_bf_adb" = "1" ]; then
        VERIFY_TARGET="adb"
      else
        VERIFY_TARGET=""
      fi
      ;;
    *)
      VERIFY_TARGET="$FUNCS_SVC"
      ;;
  esac
}

svc_try() {
  _st_target=$1
  _st_verify=${2:-$1}
  command -v svc >/dev/null 2>&1 || return 1
  svc usb setFunctions "$_st_target" >/dev/null 2>&1
  _st_i=0
  while [ "$_st_i" -lt 3 ]; do
    sleep 1
    state_ok_any "$_st_verify" && return 0
    _st_i=$((_st_i + 1))
  done
  return 1
}

cmd_try() {
  _ct_target=$1
  _ct_verify=${2:-$1}
  command -v cmd >/dev/null 2>&1 || return 1
  cmd usb setFunctions "$_ct_target" >/dev/null 2>&1
  _ct_i=0
  while [ "$_ct_i" -lt 3 ]; do
    sleep 1
    state_ok_any "$_ct_verify" && return 0
    _ct_i=$((_ct_i + 1))
  done
  return 1
}

prop_try() {
  _pt_target=$1
  _pt_verify=${2:-$1}
  setprop sys.usb.config "$_pt_target" >/dev/null 2>&1 || return 1
  _pt_i=0
  while [ "$_pt_i" -lt 3 ]; do
    sleep 1
    state_ok_any "$_pt_verify" && return 0
    _pt_i=$((_pt_i + 1))
  done
  return 1
}

tether_up() {
  command -v cmd >/dev/null 2>&1 || return 1
  _tu_help=$(cmd tethering help 2>&1)
  case "$_tu_help" in
    *--usb*) cmd tethering start --usb >/dev/null 2>&1 ;;
    *) return 1 ;;
  esac
  sleep 2
  _tu_cur=$(current_funcs)
  case ",$_tu_cur," in
    *,rndis,*|*,ncm,*) return 0 ;;
  esac
  return 1
}

maybe_stop_tethering() {
  [ "$(last_mode)" = "tether" ] || return 0
  command -v cmd >/dev/null 2>&1 || return 0
  _mt_help=$(cmd tethering help 2>&1)
  case "$_mt_help" in
    *--usb*) cmd tethering stop --usb >/dev/null 2>&1 ;;
  esac
  return 0
}

# ------------------------------------------------------------
# persist.sys.usb.config
# ------------------------------------------------------------
resetprop_bin() {
  for _rp_path in resetprop /data/adb/magisk/resetprop /data/adb/ksu/bin/resetprop /data/adb/ap/bin/resetprop /data/adb/modules/magisk/resetprop; do
    if command -v "$_rp_path" >/dev/null 2>&1; then
      printf '%s' "$_rp_path"
      return 0
    fi
  done
  return 1
}

save_orig_persist() {
  ensure_dir
  _so_val=$(getprop persist.sys.usb.config 2>/dev/null)
  _so_bid=$(boot_id_value)
  # 同一次开机只记录一次；跨开机时磁盘值才是新的“原始值”
  if [ -f "$ORIG_PERSIST" ]; then
    _so_oldbid=$(sed -n '2p' "$ORIG_PERSIST" 2>/dev/null)
    if [ -n "$_so_bid" ] && [ "$_so_oldbid" = "$_so_bid" ]; then
      return 0
    fi
  fi
  printf '%s\n%s\n' "$_so_val" "$_so_bid" > "$ORIG_PERSIST"
  chmod 600 "$ORIG_PERSIST" 2>/dev/null
}

# 仅用于 post-fs-data：Magisk 在该阶段使用 setprop 会死锁，必须用 resetprop -n。
# 写入的是 prop_area 内存值，不触发 init 属性事件，也不修改 /data/property 磁盘值。
inject_persist_early() {
  _ipe_val=$1
  _ipe_rp=$(resetprop_bin)
  if [ -z "$_ipe_rp" ]; then
    log_line "early: resetprop not found, skip injection"
    return 1
  fi
  save_orig_persist
  "$_ipe_rp" -n persist.sys.usb.config "$_ipe_val" >/dev/null 2>&1
  _ipe_now=$(getprop persist.sys.usb.config 2>/dev/null)
  if [ "$_ipe_now" = "$_ipe_val" ]; then
    log_line "early: injected via resetprop -n: $_ipe_val"
    return 0
  fi
  log_line "early: injection failed (now='$_ipe_now')"
  return 1
}

restore_persist() {
  [ -f "$ORIG_PERSIST" ] || return 0
  _rp_orig=$(sed -n '1p' "$ORIG_PERSIST" 2>/dev/null)
  _rp_bid=$(sed -n '2p' "$ORIG_PERSIST" 2>/dev/null)
  _rp_curbid=$(boot_id_value)
  if [ -n "$_rp_bid" ] && [ -n "$_rp_curbid" ] && [ "$_rp_bid" != "$_rp_curbid" ]; then
    log_line "persist restore skipped: stale record from previous boot"
    return 0
  fi
  _rp_cur=$(getprop persist.sys.usb.config 2>/dev/null)
  [ "$_rp_cur" = "$_rp_orig" ] && return 0
  _rp_bin=$(resetprop_bin)

  if [ -z "$_rp_orig" ]; then
    # 原值为空：尽量从内存和 /data/property 同时删除
    if [ -n "$_rp_bin" ]; then
      "$_rp_bin" -p --delete persist.sys.usb.config >/dev/null 2>&1
      if [ -z "$(getprop persist.sys.usb.config 2>/dev/null)" ]; then
        log_line "persist restored: <empty>"
        return 0
      fi
    fi
    setprop persist.sys.usb.config "" >/dev/null 2>&1
    if [ -z "$(getprop persist.sys.usb.config 2>/dev/null)" ]; then
      log_line "persist restored: <empty>"
      return 0
    fi
    log_line "persist restore failed (want empty)"
    return 1
  fi

  if [ -n "$_rp_bin" ]; then
    "$_rp_bin" persist.sys.usb.config "$_rp_orig" >/dev/null 2>&1
  fi
  # 再尝试 setprop：如果持久值曾被写入磁盘，磁盘也需要恢复
  setprop persist.sys.usb.config "$_rp_orig" >/dev/null 2>&1
  sleep 1
  if [ "$(getprop persist.sys.usb.config 2>/dev/null)" = "$_rp_orig" ]; then
    log_line "persist restored: $_rp_orig"
    return 0
  fi
  log_line "persist restore failed (want='$_rp_orig')"
  return 1
}

# 卸载清理专用：uninstall.sh 可能运行在 post-fs-data 阶段，
# 这里只能使用 resetprop -n（不写 /data/property、不触发 init），绝不能调用 setprop。
# Magisk resetprop 源码：-n 绕开 property_service 时不会持久化 persist.*，
# 只有额外传 -p 才会写存储；因此这里恢复内存值即可。
restore_persist_safe() {
  [ -f "$ORIG_PERSIST" ] || return 0
  _rps_orig=$(sed -n '1p' "$ORIG_PERSIST" 2>/dev/null)
  _rps_bid=$(sed -n '2p' "$ORIG_PERSIST" 2>/dev/null)
  _rps_curbid=$(boot_id_value)
  if [ -n "$_rps_bid" ] && [ -n "$_rps_curbid" ] && [ "$_rps_bid" != "$_rps_curbid" ]; then
    log_line "cleanup: stale persist record from previous boot, leave disk value"
    return 0
  fi
  _rps_cur=$(getprop persist.sys.usb.config 2>/dev/null)
  [ "$_rps_cur" = "$_rps_orig" ] && return 0
  _rps_bin=$(resetprop_bin)
  if [ -z "$_rps_bin" ]; then
    log_line "cleanup: resetprop unavailable, skip persist restore"
    return 1
  fi
  if [ -z "$_rps_orig" ]; then
    "$_rps_bin" -n --delete persist.sys.usb.config >/dev/null 2>&1
    if [ -z "$(getprop persist.sys.usb.config 2>/dev/null)" ]; then
      log_line "cleanup: persist memory restored to <empty>"
      return 0
    fi
  else
    "$_rps_bin" -n persist.sys.usb.config "$_rps_orig" >/dev/null 2>&1
    if [ "$(getprop persist.sys.usb.config 2>/dev/null)" = "$_rps_orig" ]; then
      log_line "cleanup: persist memory restored to $_rps_orig"
      return 0
    fi
  fi
  log_line "cleanup: persist memory restore not verified"
  return 1
}

# ------------------------------------------------------------
# 应用模式
# ------------------------------------------------------------
write_last() {
  ensure_dir
  printf 'mode=%s\ntime=%s\nmethod=%s\nfuncs=%s\n' "$1" "$(date '+%Y-%m-%d %H:%M:%S')" "$2" "$3" > "$LAST" 2>/dev/null
  chmod 600 "$LAST" 2>/dev/null
}

last_mode() {
  sed -n 's/^mode=//p' "$LAST" 2>/dev/null | head -n 1
}

last_method() {
  sed -n 's/^method=//p' "$LAST" 2>/dev/null | head -n 1
}

mode_label() {
  case "$1" in
    ask) echo "每次询问" ;;
    charging) echo "仅充电" ;;
    mtp) echo "文件传输" ;;
    ptp) echo "传输照片" ;;
    midi) echo "MIDI" ;;
    tether) echo "USB 网络共享" ;;
    adb) echo "仅调试" ;;
    custom) echo "自定义" ;;
    *) echo "$1" ;;
  esac
}

apply_mode() {
  _ap_mode=$1
  [ -z "$_ap_mode" ] && _ap_mode=$(conf_get mode)
  if [ "$_ap_mode" = "ask" ]; then
    _ap_mode=$(conf_get ask_default)
  fi
  _ap_adb=$(conf_get adb)
  _ap_custom=$(conf_get custom_functions)

  case "$_ap_mode" in
    charging|mtp|ptp|midi|tether|adb|custom) : ;;
    *)
      echo "result=fail"
      echo "mode=$_ap_mode"
      echo "message=未知模式"
      return 1
      ;;
  esac

  if [ "$_ap_mode" = "custom" ]; then
    if [ -z "$_ap_custom" ]; then
      echo "result=fail"
      echo "mode=custom"
      echo "message=自定义 functions 为空"
      return 1
    fi
    case "$_ap_custom" in
      *[!a-z0-9_,]*)
        echo "result=fail"
        echo "mode=custom"
        echo "message=自定义 functions 含非法字符"
        return 1
        ;;
    esac
  fi

  build_funcs "$_ap_mode" "$_ap_adb" "$_ap_custom"
  _ap_target_svc=$FUNCS_SVC
  _ap_target_prop=$FUNCS_PROP
  _ap_verify=$VERIFY_TARGET
  _ap_base_svc=$(strip_adb_funcs "$_ap_target_svc")
  log_line "apply start mode=$_ap_mode svc='${_ap_target_svc}' prop='${_ap_target_prop}' verify='${_ap_verify}'"

  _ap_cur=$(effective_funcs "$_ap_verify")
  _ap_already=0
  if mode_effective "$_ap_mode" "$_ap_verify"; then
    _ap_already=1
  fi
  # tether 需确保 tethering 服务也启动，不能只凭 functions 判定为已完成
  [ "$_ap_mode" = "tether" ] && _ap_already=0
  # 请求了 ADB 但当前没有 ADB 时，至少尝试一次添加
  if [ "$_ap_already" = "1" ] && target_requests_adb "$_ap_target_prop" && ! adb_available "$_ap_cur"; then
    _ap_already=0
  fi
  if [ "$_ap_already" = "1" ]; then
    write_last "$_ap_mode" "already" "$_ap_cur"
    log_line "apply already-effective mode=$_ap_mode current=$_ap_cur"
    echo "result=ok"
    echo "mode=$_ap_mode"
    echo "requested=$_ap_target_svc"
    echo "effective=$_ap_cur"
    echo "method=already"
    echo "message=已经是该模式"
    emit_adb_state "$_ap_target_prop" "$_ap_cur"
    return 0
  fi

  [ "$_ap_mode" != "tether" ] && maybe_stop_tethering

  _ap_used=""
  _ap_eff=""

  if [ "$_ap_mode" = "tether" ]; then
    if tether_up; then
      _ap_eff=$(effective_funcs "$_ap_verify")
      _ap_used="tethering"
      log_line "apply tether via cmd tethering, current=$_ap_eff"
    fi
  fi

  if [ -z "$_ap_used" ] && svc_try "$_ap_target_svc" "$_ap_verify"; then
    _ap_used="svc"
    _ap_eff=$(effective_funcs "$_ap_verify")
  fi
  # 某些 Android 16 衍生 ROM 会拒绝 adb 组合（即使 SDK 判断失败）。
  # 完整组合失败时再尝试纯数据功能，提高跨机型兼容性。
  if [ -z "$_ap_used" ] && [ -n "$_ap_base_svc" ] && [ "$_ap_base_svc" != "$_ap_target_svc" ]; then
    if svc_try "$_ap_base_svc" "$_ap_base_svc"; then
      _ap_used="svc-base"
      _ap_target_svc=$_ap_base_svc
      _ap_verify=$_ap_base_svc
      _ap_eff=$(effective_funcs "$_ap_verify")
    fi
  fi
  if [ -z "$_ap_used" ] && cmd_try "$_ap_target_svc" "$_ap_verify"; then
    _ap_used="cmd"
    _ap_eff=$(effective_funcs "$_ap_verify")
  fi
  if [ -z "$_ap_used" ] && [ -n "$_ap_base_svc" ] && [ "$_ap_base_svc" != "$_ap_target_svc" ]; then
    if cmd_try "$_ap_base_svc" "$_ap_base_svc"; then
      _ap_used="cmd-base"
      _ap_target_svc=$_ap_base_svc
      _ap_verify=$_ap_base_svc
      _ap_eff=$(effective_funcs "$_ap_verify")
    fi
  fi
  if [ -z "$_ap_used" ] && prop_try "$_ap_target_prop" "$_ap_verify"; then
    _ap_used="setprop"
    _ap_eff=$(effective_funcs "$_ap_verify")
  fi
  if [ -z "$_ap_used" ] && [ -n "$_ap_base_svc" ] && [ "$_ap_base_svc" != "$_ap_target_prop" ]; then
    if prop_try "$_ap_base_svc" "$_ap_base_svc"; then
      _ap_used="setprop-base"
      _ap_target_svc=$_ap_base_svc
      _ap_target_prop=$_ap_base_svc
      _ap_verify=$_ap_base_svc
      _ap_eff=$(effective_funcs "$_ap_verify")
    fi
  fi

  # USB 网络共享：部分新设备只支持 ncm
  if [ -z "$_ap_used" ] && [ "$_ap_mode" = "tether" ]; then
    if svc_try "ncm" "ncm"; then
      _ap_used="svc-ncm"
      _ap_target_svc="ncm"
      _ap_verify="ncm"
      _ap_eff=$(effective_funcs "$_ap_verify")
    fi
  fi

  _ap_eff=$(effective_funcs "$_ap_verify")
  if [ -n "$_ap_used" ] && mode_effective "$_ap_mode" "$_ap_verify"; then
    write_last "$_ap_mode" "$_ap_used" "$_ap_eff"
    log_line "apply ok mode=$_ap_mode method=$_ap_used current=$_ap_eff"
    echo "result=ok"
    echo "mode=$_ap_mode"
    echo "requested=$_ap_target_svc"
    echo "effective=$_ap_eff"
    echo "method=$_ap_used"
    echo "message=已切换为 $(mode_label "$_ap_mode")"
    emit_adb_state "$_ap_target_prop" "$_ap_eff"
    return 0
  fi

  write_last "$_ap_mode" "failed" "$_ap_eff"
  log_line "apply fail mode=$_ap_mode current=$_ap_eff"
  echo "result=fail"
  echo "mode=$_ap_mode"
  echo "requested=$_ap_target_svc"
  echo "effective=$_ap_eff"
  echo "method="
  echo "message=无法切换 USB 模式（设备可能不支持 svc 或受 SELinux 限制），请查看诊断日志"
  return 1
}

emit_adb_state() {
  case "$1" in
    *adb*)
      if adb_available "$2"; then
        echo "adb_effective=1"
      else
        echo "adb_effective=0"
      fi
      ;;
  esac
}

# ------------------------------------------------------------
# 等待 / 守护进程
# ------------------------------------------------------------
wait_boot_completed() {
  _wb_wait=0
  while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$_wb_wait" -lt 180 ]; do
    sleep 2
    _wb_wait=$((_wb_wait + 2))
  done
  if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
    return 0
  fi
  log_line "boot_completed wait timeout"
  return 1
}

wait_screen_awake() {
  _ws_i=0
  while [ "$_ws_i" -lt 15 ]; do
    _ws_power=$(dumpsys power 2>/dev/null)
    case "$_ws_power" in
      *"mWakefulness=Awake"*|*"mInteractive=true"*) return 0 ;;
    esac
    sleep 2
    _ws_i=$((_ws_i + 1))
  done
  return 1
}

kill_watchdog() {
  if [ -f "$WATCH_PID" ]; then
    _kw_pid=$(sed -n '1p' "$WATCH_PID" 2>/dev/null)
    _kw_bid=$(sed -n '2p' "$WATCH_PID" 2>/dev/null)
    # 只结束本次开机启动、且确实是本模块的进程，避免 PID 复用误杀
    if [ -n "$_kw_bid" ] && [ "$_kw_bid" = "$(boot_id_value)" ] && pid_is_ours "$_kw_pid"; then
      kill "$_kw_pid" 2>/dev/null
    fi
    rm -f "$WATCH_PID"
  fi
}

kill_guard() {
  if [ -f "$GUARD_PID" ]; then
    _kg_pid=$(sed -n '1p' "$GUARD_PID" 2>/dev/null)
    _kg_bid=$(sed -n '2p' "$GUARD_PID" 2>/dev/null)
    if [ -n "$_kg_bid" ] && [ "$_kg_bid" = "$(boot_id_value)" ] && pid_is_ours "$_kg_pid"; then
      kill "$_kg_pid" 2>/dev/null
    fi
    rm -f "$GUARD_PID"
  fi
}

pid_is_ours() {
  _pio_pid=$1
  case "$_pio_pid" in
    ''|*[!0-9]*) return 1 ;;
  esac
  [ -r "/proc/$_pio_pid/cmdline" ] || return 1
  grep -q 'usb_mode.sh' "/proc/$_pio_pid/cmdline" 2>/dev/null
}

start_watchdog() {
  kill_watchdog
  (
    _sw_last=0
    while :; do
      sleep 8
      [ "$(conf_get keep)" = "1" ] || break
      _sw_mode=$(conf_get mode)
      [ "$_sw_mode" = "ask" ] && break
      _sw_cur=$(getprop sys.usb.state 2>/dev/null)
      [ -z "$_sw_cur" ] && _sw_cur=$(getprop sys.usb.config 2>/dev/null)
      # 读不到实际状态时不反复强制切换
      [ -z "$_sw_cur" ] && continue
      if [ "$_sw_mode" = "tether" ]; then
        case ",$_sw_cur," in
          *,rndis,*|*,ncm,*) continue ;;
        esac
      else
        build_funcs "$_sw_mode" "$(conf_get adb)" "$(conf_get custom_functions)"
        state_satisfies "$VERIFY_TARGET" "$_sw_cur" && continue
      fi
      _sw_now=$(date +%s)
      [ $((_sw_now - _sw_last)) -lt 30 ] && continue
      _sw_last=$_sw_now
      log_line "watchdog reapply mode=$_sw_mode current=$_sw_cur"
      apply_mode "$_sw_mode" >/dev/null 2>&1
    done
  ) </dev/null >/dev/null 2>&1 &
  _sw_pid=$!
  write_pid_file "$WATCH_PID" "$_sw_pid"
  log_line "watchdog started pid=$_sw_pid"
}

start_pending_guard() {
  [ -f "$PENDING" ] || return 0
  kill_guard
  (
    _sg_end=$(( $(date +%s) + 900 ))
    _sg_last=0
    while [ -f "$PENDING" ]; do
      [ "$(date +%s)" -lt "$_sg_end" ] || break
      sleep 8
      [ -f "$PENDING" ] || break
      _sg_mode=$(conf_get ask_default)
      build_funcs "$_sg_mode" "$(conf_get adb)" "$(conf_get custom_functions)"
      _sg_cur=$(getprop sys.usb.state 2>/dev/null)
      [ -z "$_sg_cur" ] && _sg_cur=$(getprop sys.usb.config 2>/dev/null)
      [ -z "$_sg_cur" ] && continue
      if ! state_satisfies "$VERIFY_TARGET" "$_sg_cur"; then
        _sg_now=$(date +%s)
        if [ $((_sg_now - _sg_last)) -ge 30 ]; then
          _sg_last=$_sg_now
          log_line "pending guard reapply ask_default=$_sg_mode current=$_sg_cur"
          apply_mode "$_sg_mode" >/dev/null 2>&1
        fi
      fi
    done
  ) </dev/null >/dev/null 2>&1 &
  _sg_pid=$!
  write_pid_file "$GUARD_PID" "$_sg_pid"
  log_line "pending guard started pid=$_sg_pid"
}

# ------------------------------------------------------------
# 通知 / 打开 WebUI
# ------------------------------------------------------------
notify_raw() {
  command -v cmd >/dev/null 2>&1 || return 1
  _nt_title=$1
  _nt_body=$2
  cmd notification post -S bigtext -t "$_nt_title" "usb_mode" "$_nt_body" >/dev/null 2>&1 && return 0
  cmd notification post -t "$_nt_title" "usb_mode" "$_nt_body" >/dev/null 2>&1 && return 0
  return 1
}

notify() {
  [ "$(conf_get notify)" = "1" ] || return 0
  notify_raw "$@"
}

open_webui() {
  _ow_force=$1
  if [ "$_ow_force" = "force" ]; then
    _ow_level=2
  else
    _ow_level=$(conf_get auto_open)
  fi
  case "$_ow_level" in 0|1|2) : ;; *) return 1 ;; esac
  [ "$_ow_level" = "0" ] && return 1
  _ow_pkgs=""
  command -v pm >/dev/null 2>&1 && _ow_pkgs=$(pm list packages 2>/dev/null)
  command -v am >/dev/null 2>&1 || return 1

  case "$_ow_pkgs" in
    *io.github.a13e300.ksuwebui*)
      if am start -n "io.github.a13e300.ksuwebui/.WebUIActivity" -e id "$MODULE_ID" >/dev/null 2>&1; then
        log_line "webui opened via KsuWebUI"
        return 0
      fi
      ;;
  esac
  case "$_ow_pkgs" in
    *com.dergoogler.mmrl.wx*)
      if am start -n "com.dergoogler.mmrl.wx/.ui.activity.webui.WebUIActivity" -e MOD_ID "$MODULE_ID" >/dev/null 2>&1; then
        log_line "webui opened via MMRL WebUI-X Portable"
        return 0
      fi
      ;;
  esac
  case "$_ow_pkgs" in
    *com.dergoogler.mmrl*)
      if am start -n "com.dergoogler.mmrl/.ui.activity.webui.WebUIActivity" -e MOD_ID "$MODULE_ID" >/dev/null 2>&1; then
        log_line "webui opened via MMRL"
        return 0
      fi
      ;;
  esac

  [ "$_ow_level" = "2" ] || return 1
  command -v monkey >/dev/null 2>&1 || return 1
  for _ow_pkg in me.weishu.kernelsu com.suki.sukisu com.resukisu.resukisu com.sukisu.nova com.sukisu.ultra com.rifsxd.ksunext me.bmax.apatch com.topjohnwu.magisk roro.stellar.manager; do
    case "$_ow_pkgs" in
      *"$_ow_pkg"*)
        if monkey -p "$_ow_pkg" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; then
          log_line "manager opened: $_ow_pkg"
          return 0
        fi
        ;;
    esac
  done
  return 1
}

# ------------------------------------------------------------
# 开机流程
# ------------------------------------------------------------
write_pending() {
  ensure_dir
  {
    date '+%Y-%m-%d %H:%M:%S'
    printf '%s\n' "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
    printf '%s\n' "$1"
  } > "$PENDING"
  chmod 600 "$PENDING" 2>/dev/null
}

clear_pending() {
  rm -f "$PENDING" 2>/dev/null
  kill_guard
}

cmd_boot() {
  ensure_conf
  _bt_mode=$(conf_get mode)
  # late_start 阶段可以安全使用 setprop：清理不应该保留的 persist 覆盖值
  if [ "$_bt_mode" = "ask" ] || [ "$(conf_get persist_fix)" != "1" ] || [ "$_bt_mode" = "tether" ]; then
    restore_persist
  fi
  wait_boot_completed
  _bt_delay=$(conf_get boot_delay)
  case "$_bt_delay" in ''|*[!0-9]*) _bt_delay=8 ;; esac
  [ "$_bt_delay" -gt 120 ] && _bt_delay=120
  sleep "$_bt_delay"

  if [ "$_bt_mode" = "ask" ]; then
    _bt_def=$(conf_get ask_default)
    log_line "boot ask: default=$_bt_def"
    apply_mode "$_bt_def" >/dev/null 2>&1
    write_pending "$_bt_def"
    start_pending_guard
    notify "USB 模式 - 本次开机请选择" "等待你选择本次开机的 USB 用途。当前临时使用：$(mode_label "$_bt_def")。打开模块 WebUI 即可切换。"
    if [ "$(conf_get auto_open)" != "0" ]; then
      _bt_pd=$(conf_get prompt_delay)
      case "$_bt_pd" in ''|*[!0-9]*) _bt_pd=12 ;; esac
      [ "$_bt_pd" -gt 120 ] && _bt_pd=120
      sleep "$_bt_pd"
      wait_screen_awake
      open_webui || log_line "auto open webui failed"
    fi
  else
    log_line "boot fixed: mode=$_bt_mode"
    apply_mode "$_bt_mode" >/dev/null 2>&1
    _bt_i=0
    while [ "$_bt_i" -lt 3 ]; do
      sleep 10
      _bt_i=$((_bt_i + 1))
      _bt_cur=$(current_funcs)
      build_funcs "$_bt_mode" "$(conf_get adb)" "$(conf_get custom_functions)"
      if ! mode_effective "$_bt_mode" "$VERIFY_TARGET"; then
        log_line "boot reapply mode=$_bt_mode current=$_bt_cur"
        apply_mode "$_bt_mode" >/dev/null 2>&1
      fi
    done
    build_funcs "$_bt_mode" "$(conf_get adb)" "$(conf_get custom_functions)"
    if ! mode_effective "$_bt_mode" "$VERIFY_TARGET"; then
      log_line "boot fixed failed: mode=$_bt_mode current=$(current_funcs)"
      notify "USB 模式设置失败" "固定模式「$(mode_label "$_bt_mode")」未能生效，请打开模块 WebUI 运行诊断。"
    fi
    [ "$(conf_get keep)" = "1" ] && start_watchdog
  fi
  log_line "boot flow done (mode=$_bt_mode)"
}

cmd_early() {
  ensure_conf
  _ea_mode=$(conf_get mode)
  # 关键：post-fs-data 阶段不能调用 setprop（Magisk 会死锁），也不能在这里 restore。
  if [ "$_ea_mode" = "ask" ]; then
    log_line "early: ask mode, skip persist injection"
    return 0
  fi
  if [ "$(conf_get persist_fix)" != "1" ]; then
    log_line "early: persist_fix disabled"
    return 0
  fi
  if [ "$_ea_mode" = "tether" ]; then
    log_line "early: tether mode needs framework, skip persist injection"
    return 0
  fi
  build_funcs "$_ea_mode" "$(conf_get adb)" "$(conf_get custom_functions)"
  case "$FUNCS_PROP" in
    ''|*[!a-z0-9_,]*)
      log_line "early: invalid functions, skip"
      return 1
      ;;
  esac
  inject_persist_early "$FUNCS_PROP" || log_line "early: persist injection failed"
  return 0
}

# ------------------------------------------------------------
# 状态 / 诊断 / 维护
# ------------------------------------------------------------
detect_root() {
  if [ -d /data/adb/ksu ]; then
    echo kernelsu
  elif [ -d /data/adb/sukisu ]; then
    echo sukisu
  elif [ -d /data/adb/ap ]; then
    echo apatch
  elif [ -d /data/adb/magisk ]; then
    echo magisk
  else
    echo unknown
  fi
}

pid_alive() {
  _pa_file=$1
  [ -f "$_pa_file" ] || return 1
  _pa_pid=$(sed -n '1p' "$_pa_file" 2>/dev/null)
  _pa_bid=$(sed -n '2p' "$_pa_file" 2>/dev/null)
  case "$_pa_pid" in
    ''|*[!0-9]*) return 1 ;;
  esac
  if [ -n "$_pa_bid" ] && [ "$_pa_bid" != "$(boot_id_value)" ]; then
    return 1
  fi
  pid_is_ours "$_pa_pid" && return 0
  return 1
}

cmd_status() {
  ensure_conf
  _ss_state=$(current_funcs)
  _ss_pending=0
  _ss_pmode=""
  _ss_ptime=""
  if [ -f "$PENDING" ]; then
    _ss_pbid=$(sed -n '2p' "$PENDING" 2>/dev/null)
    _ss_curbid=$(boot_id_value)
    if [ -n "$_ss_pbid" ] && [ -n "$_ss_curbid" ] && [ "$_ss_pbid" != "$_ss_curbid" ]; then
      # 上一次开机遗留的标记
      rm -f "$PENDING" 2>/dev/null
      kill_guard
    else
      _ss_pending=1
      _ss_ptime=$(sed -n '1p' "$PENDING" 2>/dev/null)
      _ss_pmode=$(sed -n '3p' "$PENDING" 2>/dev/null)
    fi
  fi
  _ss_watch=0
  pid_alive "$WATCH_PID" && _ss_watch=1
  _ss_guard=0
  pid_alive "$GUARD_PID" && _ss_guard=1

  echo "module=usb_mode"
  echo "version=$VERSION"
  echo "android=$(getprop ro.build.version.release 2>/dev/null)"
  echo "sdk=$SDK"
  echo "model=$(getprop ro.product.model 2>/dev/null)"
  echo "device=$(getprop ro.product.device 2>/dev/null)"
  echo "brand=$(getprop ro.product.brand 2>/dev/null)"
  echo "root=$(detect_root)"
  echo "uid=$(id -u 2>/dev/null)"
  echo "state=$_ss_state"
  echo "svc_state=$(svc_funcs)"
  echo "configfs_state=$(configfs_funcs)"
  echo "adb_enabled=$(settings get global adb_enabled 2>/dev/null)"
  if [ "$SDK" -ge 36 ]; then echo "svc_adb=stripped"; else echo "svc_adb=full"; fi
  echo "prop_sys=$(getprop sys.usb.config 2>/dev/null)"
  echo "prop_state=$(getprop sys.usb.state 2>/dev/null)"
  echo "prop_persist=$(getprop persist.sys.usb.config 2>/dev/null)"
  echo "boot_completed=$(getprop sys.boot_completed 2>/dev/null)"
  echo "mode=$(conf_get mode)"
  echo "adb=$(conf_get adb)"
  echo "ask_default=$(conf_get ask_default)"
  echo "custom_functions=$(conf_get custom_functions)"
  echo "persist_fix=$(conf_get persist_fix)"
  echo "keep=$(conf_get keep)"
  echo "notify=$(conf_get notify)"
  echo "auto_open=$(conf_get auto_open)"
  echo "boot_delay=$(conf_get boot_delay)"
  echo "prompt_delay=$(conf_get prompt_delay)"
  echo "pending=$_ss_pending"
  echo "pending_mode=$_ss_pmode"
  echo "pending_time=$_ss_ptime"
  echo "last_mode=$(last_mode)"
  echo "last_method=$(last_method)"
  echo "watchdog=$_ss_watch"
  echo "guard=$_ss_guard"
  echo "module_dir=${0%/*}"
  echo "time=$(date '+%Y-%m-%d %H:%M:%S')"
}

cmd_diag() {
  ensure_conf
  echo "=== USB 模式控制器 诊断 ==="
  echo "版本: $VERSION"
  echo "时间: $(date '+%Y-%m-%d %H:%M:%S')"
  echo "设备: $(getprop ro.product.manufacturer 2>/dev/null) $(getprop ro.product.model 2>/dev/null)"
  echo "品牌: $(getprop ro.product.brand 2>/dev/null)"
  echo "系统: Android $(getprop ro.build.version.release 2>/dev/null) (SDK $SDK)"
  echo "Root: $(detect_root)  uid=$(id -u 2>/dev/null)"
  echo "模块目录: ${0%/*}"
  echo "svc ADB 策略: $([ "$SDK" -ge 36 ] && echo 'stripped (Android 16+ 由系统控制)' || echo 'full (旧版保留 adb 组合)')"
  echo "系统 USB 调试 adb_enabled: $(settings get global adb_enabled 2>/dev/null)"
  echo ""
  echo "[关键命令]"
  for _dg_c in svc cmd setprop getprop resetprop am pm monkey dumpsys; do
    _dg_p=$(command -v "$_dg_c" 2>/dev/null)
    echo "  $_dg_c: ${_dg_p:-未找到}"
  done
  _dg_rp=$(resetprop_bin 2>/dev/null)
  echo "  resetprop(探测): ${_dg_rp:-未找到（将跳过 post-fs-data 注入）}"
  echo ""
  echo "[USB 属性]"
  echo "  sys.usb.config      = $(getprop sys.usb.config 2>/dev/null)"
  echo "  sys.usb.state       = $(getprop sys.usb.state 2>/dev/null)"
  echo "  persist.sys.usb.config = $(getprop persist.sys.usb.config 2>/dev/null)"
  echo "  configfs functions  = $(configfs_funcs)"
  echo "  adb_enabled         = $(settings get global adb_enabled 2>/dev/null)"
  echo "  svc getFunctions    = $(svc usb getFunctions 2>&1)"
  echo "  cmd getFunctions    = $(cmd usb getFunctions 2>&1)"
  echo "  configfs            = $([ -d /config/usb_gadget/g1 ] && echo 存在 || echo 不存在)"
  echo "  UDC                 = $(cat /config/usb_gadget/g1/UDC 2>/dev/null || echo 不可读)"
  echo "  Gadget HAL          = $(svc usb getGadgetHalVersion 2>&1)"
  echo ""
  echo "[WebUI 宿主]"
  _dg_pkgs=$(pm list packages 2>/dev/null)
  for _dg_pkg in io.github.a13e300.ksuwebui com.dergoogler.mmrl com.dergoogler.mmrl.wx me.weishu.kernelsu com.suki.sukisu com.resukisu.resukisu com.sukisu.nova com.rifsxd.ksunext me.bmax.apatch com.topjohnwu.magisk roro.stellar.manager; do
    case "$_dg_pkgs" in
      *"$_dg_pkg"*) _dg_st="已安装" ;;
      *) _dg_st="未安装" ;;
    esac
    echo "  $_dg_pkg: $_dg_st"
  done
  echo ""
  echo "[当前配置]"
  sed 's/^/  /' "$CONF" 2>/dev/null
  echo ""
  echo "[日志末尾]"
  tail -n 15 "$LOGF" 2>/dev/null
}

cmd_log() {
  _cl_n=${1:-120}
  case "$_cl_n" in ''|*[!0-9]*) _cl_n=120 ;; esac
  [ "$_cl_n" -gt 500 ] && _cl_n=500
  tail -n "$_cl_n" "$LOGF" 2>/dev/null
}

cmd_reset() {
  ensure_conf
  write_default_conf
  restore_persist
  clear_pending
  kill_watchdog
  echo "result=ok"
  echo "message=已恢复默认配置"
}

cmd_set() {
  _csn_key=$1
  _csn_val=$2
  if [ -z "$_csn_key" ]; then
    echo "result=fail"
    echo "message=缺少参数"
    return 1
  fi
  if ! valid_key "$_csn_key"; then
    echo "result=fail"
    echo "message=未知配置项"
    return 1
  fi
  if ! valid_value "$_csn_key" "$_csn_val"; then
    echo "result=fail"
    echo "message=配置值不合法"
    return 1
  fi
  ensure_conf
  conf_set "$_csn_key" "$_csn_val"

  if [ "$_csn_key" = "mode" ]; then
    if [ "$_csn_val" = "ask" ]; then
      restore_persist
      kill_watchdog
    else
      clear_pending
      # 固定模式不注入 persist 或 tether 模式时，恢复旧的 persist 覆盖值
      if [ "$_csn_val" = "tether" ] || [ "$(conf_get persist_fix)" != "1" ]; then
        restore_persist
      fi
    fi
  fi

  echo "result=ok"
  echo "key=$_csn_key"
  echo "value=$_csn_val"
}

cmd_saveall() {
  ensure_conf
  if [ "$#" -eq 0 ]; then
    echo "result=fail"
    echo "message=缺少配置参数"
    return 1
  fi
  # 先完整校验，避免写到一半失败
  for _sv_pair in "$@"; do
    case "$_sv_pair" in
      *=*) : ;;
      *)
        echo "result=fail"
        echo "message=配置参数格式错误"
        return 1
        ;;
    esac
    _sv_k=${_sv_pair%%=*}
    _sv_v=${_sv_pair#*=}
    if ! valid_key "$_sv_k" || ! valid_value "$_sv_k" "$_sv_v"; then
      echo "result=fail"
      echo "message=配置值不合法: $_sv_k"
      return 1
    fi
  done
  for _sv_pair in "$@"; do
    _sv_k=${_sv_pair%%=*}
    _sv_v=${_sv_pair#*=}
    conf_set "$_sv_k" "$_sv_v"
  done
  _sv_final_mode=$(conf_get mode)
  if [ "$_sv_final_mode" = "ask" ]; then
    restore_persist
    kill_watchdog
  else
    clear_pending
    if [ "$_sv_final_mode" = "tether" ] || [ "$(conf_get persist_fix)" != "1" ]; then
      restore_persist
    fi
  fi
  echo "result=ok"
}

cmd_daemons_restart() {
  ensure_conf
  kill_watchdog
  kill_guard
  _dr_mode=$(conf_get mode)
  if [ -f "$PENDING" ]; then
    if [ "$_dr_mode" = "ask" ]; then
      start_pending_guard
    else
      rm -f "$PENDING" 2>/dev/null
    fi
  fi
  if [ "$_dr_mode" != "ask" ] && [ "$(conf_get keep)" = "1" ]; then
    start_watchdog
  fi
  echo "result=ok"
}

cmd_cleanup() {
  ensure_conf
  log_line "cleanup: uninstalling"
  kill_watchdog
  kill_guard
  restore_persist_safe
  rm -rf "$APP_DIR" 2>/dev/null
}

# ------------------------------------------------------------
# 入口
# ------------------------------------------------------------
if [ "$(id -u 2>/dev/null)" != "0" ]; then
  echo "result=fail"
  echo "message=需要 Root 权限（请从 KernelSU / APatch / MMRL 的 WebUI 打开）"
  exit 1
fi

case "$1" in
  status) cmd_status ;;
  config)
    ensure_conf
    cat "$CONF" 2>/dev/null
    ;;
  set)
    shift
    cmd_set "$1" "$2"
    ;;
  saveall)
    shift
    cmd_saveall "$@"
    ;;
  apply)
    shift
    apply_mode "$1"
    ;;
  boot) cmd_boot ;;
  early) cmd_early ;;
  diag) cmd_diag ;;
  log)
    shift
    cmd_log "$1"
    ;;
  log-clear)
    : > "$LOGF" 2>/dev/null
    chmod 600 "$LOGF" 2>/dev/null
    echo "result=ok"
    ;;
  reset) cmd_reset ;;
  daemons-restart) cmd_daemons_restart ;;
  pending-clear)
    clear_pending
    echo "result=ok"
    ;;
  pending-show)
    if [ -f "$PENDING" ]; then
      cat "$PENDING" 2>/dev/null
    else
      echo "none"
    fi
    ;;
  webui-open)
    if open_webui force; then
      echo "result=ok"
    else
      echo "result=fail"
      echo "message=未找到可用的 WebUI 宿主（可安装 KsuWebUI / MMRL）"
    fi
    ;;
  notify-test)
    if notify_raw "USB 模式控制器" "这是一条测试通知"; then
      echo "result=ok"
    else
      echo "result=fail"
      echo "message=通知发送失败"
    fi
    ;;
  restore-persist)
    restore_persist
    echo "result=ok"
    ;;
  cleanup) cmd_cleanup ;;
  version) echo "$VERSION" ;;
  *)
    echo "usage: usb_mode.sh <status|config|set|saveall|apply|boot|early|diag|log|log-clear|reset|daemons-restart|pending-clear|pending-show|webui-open|notify-test|restore-persist|cleanup|version>"
    exit 1
    ;;
esac
