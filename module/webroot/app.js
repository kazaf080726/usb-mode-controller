/* ============================================================
   USB 模式控制器 - WebUI 逻辑
   通过 KernelSU / APatch / MMRL 提供的 ksu.exec 调用模块脚本
   ============================================================ */
(function () {
  'use strict';

  /* ------------------------------ 常量 ------------------------------ */
  var MODULE_ID = 'usb_mode';
  var MODULE_DIRS = [
    '/data/adb/modules/usb_mode',
    '/data/adb/modules_update/usb_mode'
  ];

  var MODES = [
    { id: 'charging', name: '仅充电', desc: '不传输数据，最安全', icon: 'bolt' },
    { id: 'mtp', name: '文件传输', desc: 'MTP，电脑访问文件', icon: 'folder' },
    { id: 'ptp', name: '传输照片', desc: 'PTP，相机 / 照片', icon: 'image' },
    { id: 'midi', name: 'MIDI', desc: '连接音乐 / 音频设备', icon: 'midi' },
    { id: 'tether', name: 'USB 网络共享', desc: '把手机网络共享给电脑', icon: 'globe', experimental: true },
    { id: 'adb', name: '仅调试 (ADB)', desc: '只启用 ADB，不传文件', icon: 'terminal' },
    { id: 'custom', name: '自定义', desc: '手动填写 functions', icon: 'sliders' }
  ];

  var ASK_DEFAULTS = [
    { value: 'charging', label: '仅充电' },
    { value: 'mtp', label: '文件传输 (MTP)' },
    { value: 'ptp', label: '传输照片 (PTP)' },
    { value: 'midi', label: 'MIDI' },
    { value: 'adb', label: '仅调试 (ADB)' }
  ];

  var ICONS = {
    bolt: '<path d="M13 2 4.9 13.1h5.8L10 22l8.1-11.1h-5.8L13 2Z"/>',
    folder: '<path d="M3.5 7.5a2 2 0 0 1 2-2h4l2 2h7a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2v-10Z"/>',
    image: '<rect x="3.5" y="4.5" width="17" height="15" rx="2.5"/><circle cx="9" cy="10" r="1.6"/><path d="m5 17 4.2-4.2 3.1 3.1 2.4-2.4L19 17"/>',
    midi: '<path d="M9 18V6l10-2v12"/><circle cx="6.5" cy="18" r="2.5"/><circle cx="16.5" cy="16" r="2.5"/>',
    globe: '<circle cx="12" cy="12" r="8.5"/><path d="M3.5 12h17M12 3.5c2.4 2.3 3.6 5.2 3.6 8.5s-1.2 6.2-3.6 8.5c-2.4-2.3-3.6-5.2-3.6-8.5S9.6 5.8 12 3.5Z"/>',
    terminal: '<rect x="3" y="4.5" width="18" height="15" rx="2.5"/><path d="m7 9 3 3-3 3M12.5 15H17"/>',
    sliders: '<path d="M4 7h9M17 7h3M4 17h3M11 17h9"/><circle cx="15" cy="7" r="2.2"/><circle cx="9" cy="17" r="2.2"/>'
  };

  var ASK_DEFAULT_VALUES = ASK_DEFAULTS.map(function (item) { return item.value; });

  /* ------------------------------ 元素 ------------------------------ */
  function $(id) { return document.getElementById(id); }

  var el = {
    brandSub: $('brandSub'),
    refreshBtn: $('refreshBtn'),
    bridgeBanner: $('bridgeBanner'),
    errorBanner: $('errorBanner'),
    errorText: $('errorText'),
    tabs: $('tabs'),
    panels: document.querySelectorAll('.panel'),
    currentMode: $('currentMode'),
    currentRaw: $('currentRaw'),
    statusBadge: $('statusBadge'),
    statusBadgeText: $('statusBadgeText'),
    persistValue: $('persistValue'),
    bootValue: $('bootValue'),
    deviceValue: $('deviceValue'),
    pendingHint: $('pendingHint'),
    pendingModeText: $('pendingModeText'),
    modeGrid: $('modeGrid'),
    customField: $('customField'),
    customInput: $('customInput'),
    adbRow: $('adbRow'),
    adbToggle: $('adbToggle'),
    adbHelp: $('adbHelp'),
    bootSeg: $('bootSeg'),
    askBox: $('askBox'),
    fixedBox: $('fixedBox'),
    askDefault: $('askDefault'),
    persistFix: $('persistFix'),
    keepMode: $('keepMode'),
    notifyOn: $('notifyOn'),
    autoOpen: $('autoOpen'),
    bootDelay: $('bootDelay'),
    saveApplyBtn: $('saveApplyBtn'),
    saveBtn: $('saveBtn'),
    applyBtn: $('applyBtn'),
    actionHint: $('actionHint'),
    logView: $('logView'),
    logRefresh: $('logRefresh'),
    logClear: $('logClear'),
    diagView: $('diagView'),
    diagRun: $('diagRun'),
    resetBtn: $('resetBtn'),
    notifyTest: $('notifyTest'),
    aboutVersion: $('aboutVersion'),
    bootModal: $('bootModal'),
    bootModalSub: $('bootModalSub'),
    bootModeGrid: $('bootModeGrid'),
    rememberChoice: $('rememberChoice'),
    modalLater: $('modalLater'),
    modalDismiss: $('modalDismiss'),
    busyOverlay: $('busyOverlay'),
    busyText: $('busyText'),
    toast: $('toast')
  };

  /* ------------------------------ 状态 ------------------------------ */
  var bridge = null;
  var moduleDir = null;
  var status = {};
  var selectedMode = 'mtp';
  var bootBehavior = 'ask';
  var dismissedPending = '';
  var busy = false;
  var toastTimer = 0;
  var lastRefresh = 0;
  var pollingTimer = 0;
  var hasBase64 = true;
  var sdkInt = 0;
  var adbEnabled = false;

  /* ------------------------------ 桥接 ------------------------------ */
  function detectBridge() {
    if (window.ksu && typeof window.ksu.exec === 'function') return 'ksu';
    if (typeof window.exec === 'function') return 'webui-next';
    return null;
  }

  function rawExec(cmd) {
    if (bridge === 'ksu') return window.ksu.exec(cmd);
    return window.exec(cmd);
  }

  function sh(cmd) {
    return new Promise(function (resolve) {
      if (!bridge) {
        resolve({ code: -1, out: '', err: 'no-bridge' });
        return;
      }
      var settled = false;
      var timer = setTimeout(function () {
        if (settled) return;
        settled = true;
        resolve({ code: -1, out: '', err: 'exec-timeout' });
      }, 30000);
      var result;
      try {
        result = rawExec(cmd);
      } catch (e) {
        clearTimeout(timer);
        settled = true;
        resolve({ code: -1, out: '', err: String(e) });
        return;
      }
      function finish(r) {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        if (typeof r === 'string') {
          resolve({ code: 0, out: r.trim(), err: '' });
          return;
        }
        if (r && typeof r === 'object') {
          resolve({
            code: Number(r.errno || 0),
            out: r.stdout == null ? '' : String(r.stdout).trim(),
            err: r.stderr == null ? '' : String(r.stderr).trim()
          });
          return;
        }
        resolve({ code: -1, out: '', err: 'bad-exec-result' });
      }
      if (result && typeof result.then === 'function') {
        result.then(finish).catch(function (e) {
          if (settled) return;
          settled = true;
          clearTimeout(timer);
          resolve({ code: -1, out: '', err: String(e) });
        });
      } else {
        finish(result);
      }
    });
  }

  function runScript(args) {
    if (!moduleDir) return Promise.resolve({ code: -1, out: '', err: 'module-not-found' });
    var cmd = "sh '" + moduleDir + "/usb_mode.sh' " + args;
    // 部分 WebUI 宿主（如 KsuWebUI/libsu fastCmd）只返回 stdout 的最后一行。
    // 用 base64 把多行输出压成一行，再由 JS 解码。
    if (hasBase64) {
      cmd += " | base64 | tr -d '\\n'";
    }
    return sh(cmd).then(function (r) {
      if (hasBase64 && r.out) {
        r.out = decodeBase64Text(r.out);
      }
      return r;
    });
  }

  function decodeBase64Text(text) {
    var s = String(text || '').replace(/\s+/g, '');
    if (!s) return '';
    try {
      var bin = window.atob(s);
      var bytes = new Uint8Array(bin.length);
      for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
      if (window.TextDecoder) {
        return new TextDecoder('utf-8').decode(bytes);
      }
      return decodeURIComponent(escape(bin));
    } catch (e) {
      return String(text);
    }
  }

  function detectBase64() {
    return sh("command -v base64 >/dev/null 2>&1 && echo YES").then(function (r) {
      hasBase64 = String(r.out || '').indexOf('YES') !== -1;
      return hasBase64;
    });
  }

  function resolveModuleDir() {
    // KernelSU / WebUI-Next 可直接返回模块目录
    if (window.ksu && typeof window.ksu.moduleInfo === 'function') {
      try {
        var rawInfo = window.ksu.moduleInfo();
        var info = typeof rawInfo === 'string' ? JSON.parse(rawInfo) : rawInfo;
        if (info && typeof info.moduleDir === 'string') {
          var infoDir = info.moduleDir.replace(/\/+$/, '');
          if (infoDir.indexOf('/data/adb') === 0 && infoDir.indexOf("'") === -1) {
            return Promise.resolve(infoDir);
          }
        }
      } catch (e) {
        /* 忽略，继续用候选路径 */
      }
    }
    var i;
    function tryNext() {
      if (i >= MODULE_DIRS.length) {
        return sh("find /data/adb/modules /data/adb/modules_update -maxdepth 2 -name usb_mode.sh 2>/dev/null | head -n 1")
          .then(function (r) {
            if (r.out) {
              var p = r.out.replace(/\/usb_mode\.sh\s*$/, '');
              if (p && p.indexOf('/data/adb') === 0 && p.indexOf("'") === -1 && !/[\r\n]/.test(p)) return p;
            }
            return null;
          });
      }
      var dir = MODULE_DIRS[i++];
      return sh("test -f '" + dir + "/usb_mode.sh' && echo OK").then(function (r) {
        if (r.out === 'OK') return dir;
        return tryNext();
      });
    }
    i = 0;
    return tryNext();
  }

  /* ------------------------------ 工具 ------------------------------ */
  function parseKV(text) {
    var out = {};
    String(text || '').split(/\r?\n/).forEach(function (line) {
      var idx = line.indexOf('=');
      if (idx <= 0) return;
      var key = line.slice(0, idx).trim();
      if (key) out[key] = line.slice(idx + 1).trim();
    });
    return out;
  }

  function modeById(id) {
    for (var i = 0; i < MODES.length; i++) {
      if (MODES[i].id === id) return MODES[i];
    }
    return null;
  }

  function isValidMode(id) {
    return !!modeById(id);
  }

  function modeLabel(id) {
    if (id === 'ask') return '每次询问';
    var m = modeById(id);
    return m ? m.name : (id || '未知');
  }

  function labelForFunctions(funcs) {
    var list = String(funcs || '').toLowerCase().split(',').filter(Boolean);
    var has = function (name) { return list.indexOf(name) !== -1; };
    if (!list.length || (list.length === 1 && (has('none') || has('charging')))) {
      return '仅充电';
    }
    var names = [];
    if (has('mtp')) names.push('文件传输');
    if (has('ptp')) names.push('传输照片');
    if (has('midi')) names.push('MIDI');
    if (has('rndis') || has('ncm')) names.push('USB 网络共享');
    if (has('audio_source') || has('uac1') || has('uac2')) names.push('USB 音频');
    if (has('accessory')) names.push('USB 配件');
    if (has('adb')) names.push('ADB');
    if (!names.length) return String(funcs);
    if (names.length === 1 && names[0] === 'ADB') return '仅充电 + ADB';
    return names.join(' + ');
  }

  function rootLabel(root) {
    switch (root) {
      case 'kernelsu': return 'KernelSU';
      case 'sukisu': return 'SukiSU';
      case 'apatch': return 'APatch';
      case 'magisk': return 'Magisk';
      default: return 'Root';
    }
  }

  function methodLabel(method) {
    switch (method) {
      case 'svc': return '系统 USB 服务';
      case 'cmd': return 'cmd 接口';
      case 'setprop': return '属性回退';
      case 'tethering': return 'tethering 服务';
      case 'svc-ncm': return 'NCM 回退';
      case 'already': return '已是该状态';
      default: return method || '';
    }
  }

  function errMsg(e) {
    if (!e) return '未知错误';
    if (typeof e === 'string') return e;
    return String(e.message || e);
  }

  function svgIcon(name) {
    var paths = ICONS[name] || ICONS.sliders;
    return '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" ' +
      'stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + paths + '</svg>';
  }

  function sleep(ms) {
    return new Promise(function (resolve) { setTimeout(resolve, ms); });
  }

  function paint() {
    return new Promise(function (resolve) {
      if (typeof requestAnimationFrame === 'function') {
        requestAnimationFrame(function () { setTimeout(resolve, 30); });
      } else {
        setTimeout(resolve, 30);
      }
    });
  }

  /* ------------------------------ Toast / Busy ------------------------------ */
  function toast(message, type) {
    if (!el.toast) return;
    el.toast.textContent = message;
    el.toast.className = 'toast show ' + (type || 'info');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () {
      el.toast.className = 'toast';
    }, 4200);
  }

  function setBusy(on, text) {
    busy = !!on;
    if (el.busyOverlay) el.busyOverlay.classList.toggle('hidden', !on);
    if (text && el.busyText) el.busyText.textContent = text;
    document.body.classList.toggle('is-busy', !!on);
  }

  function withBusy(label, fn) {
    if (busy) return Promise.resolve(undefined);
    setBusy(true, label);
    return paint().then(function () {
      return fn();
    }).then(function (result) {
      return result;
    }).catch(function (e) {
      toast(errMsg(e), 'error');
      return undefined;
    }).then(function (result) {
      setBusy(false);
      return result;
    });
  }

  /* ------------------------------ 渲染 ------------------------------ */
  function renderAskDefaults() {
    if (!el.askDefault) return;
    el.askDefault.innerHTML = ASK_DEFAULTS.map(function (item) {
      return '<option value="' + item.value + '">' + item.label + '</option>';
    }).join('');
  }

  function renderModeGrid() {
    if (!el.modeGrid) return;
    el.modeGrid.innerHTML = MODES.map(function (mode) {
      var selected = mode.id === selectedMode;
      return '<button type="button" class="mode-card' + (selected ? ' selected' : '') + '"' +
        ' data-mode="' + mode.id + '" aria-pressed="' + (selected ? 'true' : 'false') + '">' +
        '<span class="mode-icon">' + svgIcon(mode.icon) + '</span>' +
        '<span class="mode-info"><b>' + mode.name + '</b><small>' + mode.desc + '</small></span>' +
        (mode.experimental ? '<span class="mode-tag">实验</span>' : '') +
        (selected ? '<span class="mode-check">✓</span>' : '') +
        '</button>';
    }).join('');
  }

  function renderBootGrid() {
    if (!el.bootModeGrid) return;
    el.bootModeGrid.innerHTML = MODES.filter(function (mode) {
      return mode.id !== 'custom';
    }).map(function (mode) {
      return '<button type="button" class="mode-card" data-boot-mode="' + mode.id + '">' +
        '<span class="mode-icon">' + svgIcon(mode.icon) + '</span>' +
        '<span class="mode-info"><b>' + mode.name + '</b><small>' + mode.desc + '</small></span>' +
        (mode.experimental ? '<span class="mode-tag">实验</span>' : '') +
        '</button>';
    }).join('');
  }

  function updateModeUi() {
    renderModeGrid();

    var custom = selectedMode === 'custom';
    if (el.customField) el.customField.classList.toggle('hidden', !custom);

    var adbDisabled = selectedMode === 'tether' || selectedMode === 'custom' || selectedMode === 'adb';
    if (el.adbToggle) el.adbToggle.disabled = adbDisabled;
    if (el.adbRow) el.adbRow.classList.toggle('disabled', adbDisabled);

    if (el.adbHelp) {
      var help = '会在 functions 后追加 adb';
      if (selectedMode === 'charging') help = '系统开启 USB 调试时充电模式本身就会带 ADB；此开关会尝试要求 ADB';
      else if (selectedMode === 'mtp' || selectedMode === 'ptp' || selectedMode === 'midi') help = '会尝试要求 ADB';
      else if (selectedMode === 'tether') help = 'USB 网络共享由系统 tethering 服务管理';
      else if (selectedMode === 'custom') help = '自定义模式请自行填写 adb';
      else if (selectedMode === 'adb') help = '该模式本身就是仅启用 ADB';
      if (sdkInt >= 36 && selectedMode !== 'tether') {
        help += adbEnabled
          ? '（Android 16+：系统 USB 调试当前已开启，实际状态会带 ADB；关闭此开关不能移除系统 ADB）'
          : '（Android 16+：系统 USB 调试当前已关闭，ADB 由系统控制）';
      }
      el.adbHelp.textContent = help;
    }
  }

  function updateBootUi() {
    var isAsk = bootBehavior === 'ask';
    if (el.askBox) el.askBox.classList.toggle('hidden', !isAsk);
    if (el.fixedBox) el.fixedBox.classList.toggle('hidden', isAsk);
    if (el.bootSeg) {
      Array.prototype.forEach.call(el.bootSeg.querySelectorAll('button[data-boot]'), function (btn) {
        var on = btn.getAttribute('data-boot') === bootBehavior;
        btn.classList.toggle('active', on);
        btn.setAttribute('aria-pressed', on ? 'true' : 'false');
      });
    }
    if (el.actionHint) {
      el.actionHint.textContent = isAsk
        ? '每次询问：开机后通知并等待选择，期间先使用“等待选择期间”的模式。'
        : '固定模式：开机后自动应用所选模式；建议开启“强制保持”以防系统改回。';
    }
  }

  function applyStatusToUI() {
    sdkInt = parseInt(status.sdk, 10) || 0;
    adbEnabled = status.adb_enabled === '1';
    var pending = status.pending === '1';
    var state = status.state || '';
    var pendingMode = status.pending_mode || status.ask_default || 'charging';
    var requestedAdb = status.adb === '1' ||
      (status.mode === 'custom' && String(status.custom_functions || '').split(',').indexOf('adb') !== -1);
    var stateHasAdb = String(state).split(',').indexOf('adb') !== -1;

    if (el.currentMode) {
      var currentLabel = pending
        ? '待选择 · ' + labelForFunctions(pendingMode)
        : (state ? labelForFunctions(state) : '未知');
      if (!pending && stateHasAdb && adbEnabled && !requestedAdb) {
        currentLabel += '（系统 ADB）';
      }
      el.currentMode.textContent = currentLabel;
    }
    if (el.currentRaw) {
      el.currentRaw.textContent = 'functions=' + (state || '—') +
        ' · sys.config=' + (status.prop_sys || '—') +
        ' · 系统ADB=' + (adbEnabled ? '开' : '关');
    }
    if (el.statusBadge && el.statusBadgeText) {
      el.statusBadge.classList.remove('warn', 'idle');
      if (pending) {
        el.statusBadge.classList.add('warn');
        el.statusBadgeText.textContent = '待选择';
      } else if (state) {
        el.statusBadgeText.textContent = '已生效';
      } else {
        el.statusBadge.classList.add('idle');
        el.statusBadgeText.textContent = '未读取';
      }
    }
    if (el.persistValue) {
      el.persistValue.textContent = status.prop_persist ? labelForFunctions(status.prop_persist) : '—';
      el.persistValue.title = status.prop_persist || '';
    }
    if (el.bootValue) {
      if (status.mode === 'ask') {
        el.bootValue.textContent = pending ? '本次询问中' : '每次开机询问';
      } else {
        el.bootValue.textContent = '固定 · ' + modeLabel(status.mode) +
          (status.keep === '1' ? '（保持）' : '');
      }
    }
    if (el.deviceValue) {
      var bits = [];
      if (status.android) bits.push('Android ' + status.android);
      bits.push(rootLabel(status.root));
      el.deviceValue.textContent = bits.join(' · ');
    }
    if (el.pendingHint) el.pendingHint.classList.toggle('hidden', !pending);
    if (el.pendingModeText) el.pendingModeText.textContent = labelForFunctions(pendingMode);
    if (el.brandSub) {
      el.brandSub.textContent = 'Android ' + (status.android || '?') + ' · ' + rootLabel(status.root) +
        (status.model ? ' · ' + status.model : '');
    }
    if (el.aboutVersion && status.version) {
      el.aboutVersion.textContent = /^v/i.test(status.version) ? status.version : 'v' + status.version;
    }
  }

  function fillFormFromStatus(preserveSelection) {
    var fixedMode = isValidMode(status.mode);
    bootBehavior = status.mode === 'ask' ? 'ask' : (fixedMode ? 'fixed' : 'ask');

    if (fixedMode) {
      selectedMode = status.mode;
    } else if (preserveSelection && isValidMode(selectedMode)) {
      /* 保留用户当前的选择（ask 模式下列表只是“立即应用”的候选） */
    } else if (isValidMode(status.last_mode)) {
      selectedMode = status.last_mode;
    } else if (!isValidMode(selectedMode)) {
      selectedMode = 'mtp';
    }

    if (el.adbToggle) el.adbToggle.checked = status.adb === '1';
    if (el.askDefault) {
      el.askDefault.value = ASK_DEFAULT_VALUES.indexOf(status.ask_default) !== -1
        ? status.ask_default : 'charging';
    }
    if (el.persistFix) el.persistFix.checked = status.persist_fix !== '0';
    if (el.keepMode) el.keepMode.checked = status.keep === '1';
    if (el.notifyOn) el.notifyOn.checked = status.notify !== '0';
    if (el.autoOpen) {
      el.autoOpen.value = ['0', '1', '2'].indexOf(status.auto_open) !== -1 ? status.auto_open : '2';
    }
    if (el.bootDelay) {
      el.bootDelay.value = status.boot_delay != null && status.boot_delay !== '' ? status.boot_delay : '8';
    }
    if (el.customInput) el.customInput.value = status.custom_functions || '';

    updateModeUi();
    updateBootUi();
  }

  function refreshStatus(options) {
    var opts = options || {};
    if (!moduleDir) return Promise.reject(new Error('模块目录未找到'));
    return runScript('status').then(function (r) {
      if (!r.out) {
        throw new Error('无法读取模块状态（bridge=' + bridge + '，dir=' + moduleDir +
          '，err=' + String(r.err || 'empty').slice(0, 120) + '）');
      }
      status = parseKV(r.out);
      if (!status.module || status.module !== 'usb_mode' || status.result === 'fail') {
        var raw = String(r.out).replace(/\s+/g, ' ').slice(0, 200);
        throw new Error('状态数据无效（bridge=' + bridge + '，dir=' + moduleDir +
          '，out=' + raw + '，err=' + String(r.err || '').replace(/\s+/g, ' ').slice(0, 100) + '）');
      }
      lastRefresh = Date.now();
      applyStatusToUI();
      if (opts.syncForm !== false) fillFormFromStatus(opts.preserveSelection === true);
      maybeShowBootPrompt();
      hideError();
      return status;
    });
  }

  /* ------------------------------ 弹窗 ------------------------------ */
  function maybeShowBootPrompt() {
    if (!el.bootModal) return;
    if (status.pending !== '1') {
      hideBootModal();
      return;
    }
    var stamp = status.pending_time || '1';
    if (dismissedPending && dismissedPending === stamp) return;
    if (!el.bootModal.classList.contains('hidden')) return;

    renderBootGrid();
    if (el.bootModalSub) {
      el.bootModalSub.textContent = '等待选择期间临时使用：' +
        labelForFunctions(status.pending_mode || status.ask_default || 'charging');
    }
    el.bootModal.classList.remove('hidden');
    document.body.classList.add('modal-open');
  }

  function hideBootModal() {
    if (!el.bootModal) return;
    el.bootModal.classList.add('hidden');
    document.body.classList.remove('modal-open');
  }

  /* ------------------------------ 命令 ------------------------------ */
  function setConfigValue(key, value) {
    return runScript("set " + key + " '" + value + "'").then(function (r) {
      var kv = parseKV(r.out);
      if (kv.result !== 'ok') {
        throw new Error(kv.message || r.err || ('保存失败：' + key));
      }
      return kv;
    });
  }

  function clearPending() {
    return runScript('pending-clear').then(function (r) {
      if (!r.out) {
        throw new Error(r.err || '清除本次提醒失败');
      }
      var kv = parseKV(r.out);
      if (kv.result && kv.result !== 'ok') {
        throw new Error(kv.message || '清除本次提醒失败');
      }
      return true;
    });
  }

  function applyModeRaw(mode) {
    if (!isValidMode(mode)) return Promise.reject(new Error('未知 USB 模式'));
    return runScript("apply '" + mode + "'").then(function (r) {
      var res = parseKV(r.out);
      if (!res.result) {
        throw new Error(r.err || r.out || '执行失败');
      }
      return res;
    });
  }

  function showApplyResult(res) {
    if (!res) {
      toast('没有返回结果', 'error');
      return;
    }
    if (res.result === 'ok') {
      var msg = '已切换：' + labelForFunctions(res.effective || 'charging');
      if (res.method && res.method !== 'already') msg += '（' + methodLabel(res.method) + '）';
      if (res.adb_effective === '0') msg += ' · ADB 未生效，请检查 USB 调试';
      toast(msg, res.adb_effective === '0' ? 'info' : 'success');
    } else {
      toast(res.message || '切换失败', 'error');
    }
  }

  function collectForm() {
    var delay = parseInt(el.bootDelay.value, 10);
    if (!isFinite(delay)) delay = 8;
    delay = Math.max(0, Math.min(120, delay));
    return {
      mode: bootBehavior === 'fixed' ? selectedMode : 'ask',
      adb: el.adbToggle.checked ? '1' : '0',
      ask_default: el.askDefault.value,
      custom_functions: el.customInput.value.trim(),
      persist_fix: el.persistFix.checked ? '1' : '0',
      keep: el.keepMode.checked ? '1' : '0',
      notify: el.notifyOn.checked ? '1' : '0',
      auto_open: el.autoOpen.value,
      boot_delay: String(delay)
    };
  }

  function validateForm(cfg) {
    if (cfg.custom_functions && !/^[a-z0-9_]+(,[a-z0-9_]+)*$/.test(cfg.custom_functions)) {
      return { ok: false, message: '自定义 functions 只能包含小写字母、数字、下划线和英文逗号' };
    }
    if (cfg.mode === 'custom' && !cfg.custom_functions) {
      return { ok: false, message: '请先填写自定义 functions' };
    }
    if (ASK_DEFAULT_VALUES.indexOf(cfg.ask_default) === -1) {
      return { ok: false, message: '等待选择期间的模式不合法' };
    }
    if (['0', '1', '2'].indexOf(cfg.auto_open) === -1) {
      return { ok: false, message: '开机提示方式不合法' };
    }
    return { ok: true };
  }

  function writeConfig(cfg) {
    var order = ['adb', 'ask_default', 'custom_functions', 'persist_fix', 'keep', 'notify', 'auto_open', 'boot_delay', 'mode'];
    var pairs = order.map(function (key) {
      return "'" + key + "=" + cfg[key] + "'";
    }).join(' ');
    // 单条 saveall 命令：避免 KsuWebUI 为每个 set 新建 root shell 造成长时间卡住
    return runScript('saveall ' + pairs).then(function (r) {
      var kv = parseKV(r.out);
      if (kv.result !== 'ok') {
        throw new Error(kv.message || r.err || '保存设置失败');
      }
      return true;
    });
  }

  function doSaveOnly() {
    if (busy) return;
    var cfg = collectForm();
    var checked = validateForm(cfg);
    if (!checked.ok) {
      toast(checked.message, 'error');
      if (selectedMode === 'custom' && el.customInput) el.customInput.focus();
      return;
    }
    return withBusy('正在保存设置…', function () {
      return writeConfig(cfg).then(function () {
        return refreshStatus({ syncForm: true, preserveSelection: true });
      }).then(function () {
        toast('设置已保存', 'success');
      });
    });
  }

  function doSaveAndApply() {
    if (busy) return;
    var cfg = collectForm();
    var checked = validateForm(cfg);
    if (!checked.ok) {
      toast(checked.message, 'error');
      if (selectedMode === 'custom' && el.customInput) el.customInput.focus();
      return;
    }
    var target = selectedMode;
    return withBusy('正在保存设置…', function () {
      return writeConfig(cfg).then(function () {
        setBusy(true, '正在应用 USB 模式…');
        return paint();
      }).then(function () {
        return applyModeRaw(target);
      }).then(function (res) {
        return refreshStatus({ syncForm: true, preserveSelection: true }).then(function () {
          showApplyResult(res);
        });
      });
    });
  }

  function doApplyCurrent() {
    if (busy) return;
    var target = selectedMode;
    if (target === 'custom') {
      var custom = el.customInput.value.trim();
      if (!/^[a-z0-9_]+(,[a-z0-9_]+)*$/.test(custom)) {
        toast('自定义 functions 只能包含小写字母、数字、下划线和英文逗号', 'error');
        el.customInput.focus();
        return;
      }
    }
    return withBusy('正在切换 USB 模式…', function () {
      var adbWanted = el.adbToggle.checked ? '1' : '0';
      var chain = Promise.resolve();
      // “立即应用”也遵循界面上尚未保存的 ADB 开关
      if (status.adb !== adbWanted) {
        chain = setConfigValue('adb', adbWanted);
      }
      if (target === 'custom') {
        chain = chain.then(function () {
          return setConfigValue('custom_functions', el.customInput.value.trim());
        });
      }
      return chain.then(function () {
        return applyModeRaw(target);
      }).then(function (res) {
        return refreshStatus({ syncForm: false }).then(function () {
          showApplyResult(res);
        });
      });
    });
  }

  function chooseBootMode(mode) {
    if (busy || !isValidMode(mode) || mode === 'custom') return;
    var remember = !!(el.rememberChoice && el.rememberChoice.checked);
    var applied = null;
    var completed = false;
    return withBusy('正在切换 USB 模式…', function () {
      return applyModeRaw(mode).then(function (res) {
        applied = res;
        if (res.result !== 'ok') return null;
        if (remember) {
          return setConfigValue('mode', mode).catch(function (e) {
            return clearPending().then(function () {
              throw e;
            });
          });
        }
        return clearPending();
      }).then(function () {
        return refreshStatus({ syncForm: true, preserveSelection: true });
      }).then(function () {
        if (applied && applied.result === 'ok' && status.pending === '1') {
          throw new Error('USB 模式已切换，但本次开机提醒未能清除');
        }
        completed = true;
      });
    }).then(function () {
      if (!applied) return;
      if (applied.result === 'ok' && completed) {
        hideBootModal();
        dismissedPending = '';
        toast('本次开机使用：' + labelForFunctions(applied.effective), 'success');
      } else if (applied.result !== 'ok') {
        showApplyResult(applied);
      } else {
        toast('USB 模式已切换，但设置未完全保存，请重试', 'info');
      }
    });
  }

  /* ------------------------------ 日志 / 诊断 ------------------------------ */
  function loadLog() {
    if (!moduleDir) {
      if (el.logView) el.logView.textContent = '模块未就绪，无法读取日志';
      return Promise.resolve();
    }
    if (el.logView) el.logView.textContent = '加载中…';
    return runScript('log 300').then(function (r) {
      if (!el.logView) return;
      el.logView.textContent = r.out || r.err || '(暂无日志)';
      el.logView.scrollTop = el.logView.scrollHeight;
    }).catch(function (e) {
      if (el.logView) el.logView.textContent = errMsg(e);
    });
  }

  function runDiag() {
    if (busy) return;
    return withBusy('正在运行诊断…', function () {
      return runScript('diag').then(function (r) {
        if (el.diagView) el.diagView.textContent = r.out || r.err || '无输出';
      });
    });
  }

  /* ------------------------------ 两次确认 ------------------------------ */
  function twoStep(button, normalText, armedText, action) {
    var armed = false;
    var timer = 0;
    button.addEventListener('click', function () {
      if (!armed) {
        armed = true;
        button.textContent = armedText;
        clearTimeout(timer);
        timer = setTimeout(function () {
          armed = false;
          button.textContent = normalText;
        }, 3200);
        return;
      }
      armed = false;
      button.textContent = normalText;
      clearTimeout(timer);
      action();
    });
  }

  /* ------------------------------ 事件 ------------------------------ */
  function switchTab(name) {
    Array.prototype.forEach.call(document.querySelectorAll('.tab'), function (tab) {
      var on = tab.getAttribute('data-tab') === name;
      tab.classList.toggle('active', on);
      tab.setAttribute('aria-selected', on ? 'true' : 'false');
    });
    Array.prototype.forEach.call(el.panels, function (panel) {
      var on = panel.id === 'panel-' + name;
      panel.classList.toggle('active', on);
      panel.hidden = !on;
    });
    if (name === 'log') loadLog();
  }

  function bindEvents() {
    if (el.tabs) {
      el.tabs.addEventListener('click', function (ev) {
        var btn = ev.target.closest ? ev.target.closest('.tab') : null;
        if (btn && btn.getAttribute('data-tab')) switchTab(btn.getAttribute('data-tab'));
      });
    }

    if (el.refreshBtn) {
      el.refreshBtn.addEventListener('click', function () {
        if (!bridge || !moduleDir || busy) return;
        el.refreshBtn.classList.add('spin');
        refreshStatus({ syncForm: true }).then(function () {
          toast('已刷新', 'info');
        }).catch(function (e) {
          toast(errMsg(e), 'error');
        }).then(function () {
          el.refreshBtn.classList.remove('spin');
        });
      });
    }

    if (el.modeGrid) {
      el.modeGrid.addEventListener('click', function (ev) {
        var card = ev.target.closest ? ev.target.closest('.mode-card') : null;
        if (!card || !el.modeGrid.contains(card)) return;
        var mode = card.getAttribute('data-mode');
        if (!isValidMode(mode)) return;
        selectedMode = mode;
        updateModeUi();
      });
    }

    if (el.bootSeg) {
      el.bootSeg.addEventListener('click', function (ev) {
        var btn = ev.target.closest ? ev.target.closest('button[data-boot]') : null;
        if (!btn) return;
        bootBehavior = btn.getAttribute('data-boot') === 'fixed' ? 'fixed' : 'ask';
        updateBootUi();
      });
    }

    if (el.saveBtn) el.saveBtn.addEventListener('click', doSaveOnly);
    if (el.saveApplyBtn) el.saveApplyBtn.addEventListener('click', doSaveAndApply);
    if (el.applyBtn) el.applyBtn.addEventListener('click', doApplyCurrent);

    if (el.logRefresh) el.logRefresh.addEventListener('click', function () { loadLog(); });
    if (el.logClear) {
      twoStep(el.logClear, '清空', '再次点击确认', function () {
        withBusy('正在清空日志…', function () {
          return runScript('log-clear').then(function () {
            return loadLog();
          }).then(function () {
            toast('日志已清空', 'success');
          });
        });
      });
    }

    if (el.diagRun) el.diagRun.addEventListener('click', runDiag);

    if (el.resetBtn) {
      twoStep(el.resetBtn, '恢复默认配置', '再次点击确认', function () {
        withBusy('正在恢复默认…', function () {
          return runScript('reset').then(function () {
            dismissedPending = '';
            return refreshStatus({ syncForm: true });
          }).then(function () {
            toast('已恢复默认配置', 'success');
          });
        });
      });
    }

    if (el.notifyTest) {
      el.notifyTest.addEventListener('click', function () {
        withBusy('正在发送通知…', function () {
          return runScript('notify-test').then(function (r) {
            var kv = parseKV(r.out);
            if (kv.result === 'ok') toast('测试通知已发送', 'success');
            else toast(kv.message || '通知发送失败', 'error');
          });
        });
      });
    }

    if (el.bootModeGrid) {
      el.bootModeGrid.addEventListener('click', function (ev) {
        var card = ev.target.closest ? ev.target.closest('.mode-card') : null;
        if (!card) return;
        var mode = card.getAttribute('data-boot-mode');
        if (mode) chooseBootMode(mode);
      });
    }

    if (el.modalLater) {
      el.modalLater.addEventListener('click', function () {
        dismissedPending = status.pending_time || '1';
        hideBootModal();
        toast('可随时在控制页切换 USB 模式', 'info');
      });
    }

    if (el.modalDismiss) {
      el.modalDismiss.addEventListener('click', function () {
        if (busy) return;
        withBusy('正在关闭提醒…', function () {
          return clearPending().then(function () {
            return refreshStatus({ syncForm: false });
          }).then(function () {
            if (status.pending === '1') {
              throw new Error('提醒未能清除，请重试');
            }
            hideBootModal();
            toast('已关闭本次开机提醒', 'info');
          });
        });
      });
    }

    if (el.bootModal) {
      var scrim = el.bootModal.querySelector('.modal-scrim');
      if (scrim) {
        scrim.addEventListener('click', function () {
          dismissedPending = status.pending_time || '1';
          hideBootModal();
        });
      }
    }

    document.addEventListener('visibilitychange', function () {
      if (!document.hidden && bridge && moduleDir && !busy) {
        refreshStatus({ syncForm: false }).catch(function () {});
      }
    });
  }

  /* ------------------------------ 错误 / 无桥 ------------------------------ */
  function showError(message) {
    if (!el.errorBanner || !el.errorText) return;
    el.errorText.textContent = message;
    el.errorBanner.classList.remove('hidden');
  }

  function hideError() {
    if (el.errorBanner) el.errorBanner.classList.add('hidden');
  }

  function showNoBridge() {
    document.body.classList.add('readonly');
    if (el.bridgeBanner) el.bridgeBanner.classList.remove('hidden');
    if (el.currentMode) el.currentMode.textContent = '无法读取';
    if (el.currentRaw) el.currentRaw.textContent = '需要 KernelSU / APatch WebUI 环境';
    if (el.statusBadge && el.statusBadgeText) {
      el.statusBadge.classList.add('idle');
      el.statusBadgeText.textContent = '未连接';
    }
    renderModeGrid();
    renderAskDefaults();
    updateBootUi();
  }

  function showModuleMissing() {
    document.body.classList.add('readonly');
    showError('未找到模块脚本（/data/adb/modules/usb_mode/usb_mode.sh）。请确认模块已安装，并重启一次设备。');
    if (el.currentMode) el.currentMode.textContent = '模块未找到';
    if (el.statusBadge && el.statusBadgeText) {
      el.statusBadge.classList.add('idle');
      el.statusBadgeText.textContent = '不可用';
    }
  }

  /* ------------------------------ 初始化 ------------------------------ */
  function startPolling() {
    if (pollingTimer) clearInterval(pollingTimer);
    pollingTimer = setInterval(function () {
      if (!bridge || !moduleDir || busy || document.hidden) return;
      if (Date.now() - lastRefresh < 8000) return;
      refreshStatus({ syncForm: false }).catch(function () {});
    }, 20000);
  }

  function init() {
    bindEvents();
    renderAskDefaults();
    renderModeGrid();
    renderBootGrid();
    updateModeUi();
    updateBootUi();

    bridge = detectBridge();
    if (!bridge) {
      showNoBridge();
      return;
    }

    try {
      if (window.ksu && typeof window.ksu.fullScreen === 'function') {
        window.ksu.fullScreen(true);
      }
    } catch (e) {
      /* 忽略：部分宿主没有该接口 */
    }

    resolveModuleDir().then(function (dir) {
      if (!dir) {
        showModuleMissing();
        return null;
      }
      moduleDir = dir;
      return detectBase64().then(function () {
        return refreshStatus({ syncForm: true });
      }).then(function () {
        startPolling();
      });
    }).catch(function (e) {
      showError(errMsg(e));
      document.body.classList.add('readonly');
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
