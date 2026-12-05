/* 用 jsdom 模拟 KernelSU WebUI 环境，检查 app.js 的渲染与交互。运行： node tests/ui-test.js */
'use strict';

const fs = require('fs');
const path = require('path');
const { JSDOM, VirtualConsole } = require('jsdom');

const WEBROOT = path.join(__dirname, '..', 'module', 'webroot');
const INDEX = path.join(WEBROOT, 'index.html');
const RESULTS = [];
let failures = 0;

function ok(desc, cond) {
  RESULTS.push((cond ? 'PASS' : 'FAIL') + ': ' + desc);
  if (!cond) failures += 1;
}

function wait(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function waitFor(fn, timeout = 4000) {
  const start = Date.now();
  while (Date.now() - start < timeout) {
    try {
      const value = await fn();
      if (value) return value;
    } catch (e) {
      /* 继续等待 */
    }
    await wait(25);
  }
  return null;
}

function makeMock(initial) {
  const state = {
    pending: initial.pending !== false,
    pendingTime: '2026-12-05 07:00:00',
    pendingMode: initial.pendingMode || 'charging',
    mode: initial.mode || 'ask',
    lastMode: initial.lastMode || 'mtp',
    adb: initial.adb || '0',
    custom: initial.custom || '',
    askDefault: initial.askDefault || 'charging',
    persistFix: initial.persistFix || '1',
    keep: initial.keep || '0',
    notify: initial.notify || '1',
    autoOpen: initial.autoOpen || '2',
    bootDelay: initial.bootDelay || '8',
    stateFuncs: initial.stateFuncs || 'none',
    adbEnabled: initial.adbEnabled !== undefined ? initial.adbEnabled : '1',
    calls: []
  };

  function funcsFor(mode) {
    if (mode === 'charging') return state.adb === '1' ? 'adb' : 'none';
    if (mode === 'adb') return 'adb';
    if (mode === 'tether') return 'rndis';
    if (mode === 'custom') return state.custom || 'uac1';
    return state.adb === '1' ? mode + ',adb' : mode;
  }

  function statusText() {
    const pairs = [
      ['module', 'usb_mode'],
      ['version', '1.0.3'],
      ['android', '16'],
      ['sdk', '36'],
      ['model', 'Test Phone'],
      ['device', 'test'],
      ['brand', 'TestBrand'],
      ['root', 'kernelsu'],
      ['uid', '0'],
      ['state', state.stateFuncs],
      ['prop_sys', state.stateFuncs === 'none' ? 'charging' : state.stateFuncs],
      ['prop_state', state.stateFuncs === 'none' ? 'charging' : state.stateFuncs],
      ['configfs_state', state.stateFuncs],
      ['adb_enabled', state.adbEnabled],
      ['svc_adb', 'stripped'],
      ['prop_persist', 'adb'],
      ['boot_completed', '1'],
      ['mode', state.mode],
      ['adb', state.adb],
      ['ask_default', state.askDefault],
      ['custom_functions', state.custom],
      ['persist_fix', state.persistFix],
      ['keep', state.keep],
      ['notify', state.notify],
      ['auto_open', state.autoOpen],
      ['boot_delay', state.bootDelay],
      ['prompt_delay', '12'],
      ['pending', state.pending ? '1' : '0'],
      ['pending_mode', state.pending ? state.pendingMode : ''],
      ['pending_time', state.pending ? state.pendingTime : ''],
      ['last_mode', state.lastMode],
      ['last_method', 'svc'],
      ['watchdog', '0'],
      ['guard', state.pending ? '1' : '0'],
      ['module_dir', '/data/adb/modules/usb_mode'],
      ['time', '2026-12-05 07:05:00']
    ];
    return pairs.map(([k, v]) => k + '=' + v).join('\n');
  }

  function rawExec(cmd) {
    state.calls.push(cmd);
    if (cmd.indexOf('command -v base64') !== -1) {
      return { errno: 0, stdout: 'YES\n', stderr: '' };
    }
    if (cmd.indexOf('test -f') === 0 || cmd.indexOf('test -f') !== -1) {
      return { errno: 0, stdout: 'OK\n', stderr: '' };
    }
    const marker = "usb_mode.sh' ";
    const at = cmd.indexOf(marker);
    const args = at >= 0 ? cmd.slice(at + marker.length).trim() : cmd.trim();
    const parts = args.split(/\s+/);

    if (parts[0] === 'status') {
      return { errno: 0, stdout: statusText() + '\n', stderr: '' };
    }
    if (parts[0] === 'config') {
      return { errno: 0, stdout: statusText() + '\n', stderr: '' };
    }
    if (parts[0] === 'set') {
      const key = parts[1];
      const m = args.match(/'([^']*)'/) || args.match(/\s(\S+)$/);
      const value = m ? m[1] : '';
      if (key === 'adb') state.adb = value;
      if (key === 'ask_default') state.askDefault = value;
      if (key === 'custom_functions') state.custom = value;
      if (key === 'persist_fix') state.persistFix = value;
      if (key === 'keep') state.keep = value;
      if (key === 'notify') state.notify = value;
      if (key === 'auto_open') state.autoOpen = value;
      if (key === 'boot_delay') state.bootDelay = value;
      if (key === 'mode') {
        state.mode = value;
        if (value !== 'ask') state.pending = false;
      }
      return { errno: 0, stdout: 'result=ok\nkey=' + key + '\nvalue=' + value + '\n', stderr: '' };
    }
    if (parts[0] === 'saveall') {
      for (let i = 1; i < parts.length; i++) {
        const pair = parts[i].replace(/'/g, '');
        const eq = pair.indexOf('=');
        if (eq <= 0) continue;
        const key = pair.slice(0, eq);
        const value = pair.slice(eq + 1);
        if (key === 'adb') state.adb = value;
        if (key === 'ask_default') state.askDefault = value;
        if (key === 'custom_functions') state.custom = value;
        if (key === 'persist_fix') state.persistFix = value;
        if (key === 'keep') state.keep = value;
        if (key === 'notify') state.notify = value;
        if (key === 'auto_open') state.autoOpen = value;
        if (key === 'boot_delay') state.bootDelay = value;
        if (key === 'mode') {
          state.mode = value;
          if (value !== 'ask') state.pending = false;
        }
      }
      return { errno: 0, stdout: 'result=ok\n', stderr: '' };
    }
    if (parts[0] === 'apply') {
      const m = args.match(/'([^']*)'/);
      const mode = m ? m[1] : '';
      state.stateFuncs = funcsFor(mode);
      state.lastMode = mode;
      return {
        errno: 0,
        stdout: [
          'result=ok',
          'mode=' + mode,
          'requested=' + (state.stateFuncs === 'none' ? '' : state.stateFuncs),
          'effective=' + state.stateFuncs,
          'method=svc',
          'message=已切换',
          'adb_effective=' + (state.adb === '1' ? '1' : '1')
        ].join('\n') + '\n',
        stderr: ''
      };
    }
    if (parts[0] === 'pending-clear') {
      state.pending = false;
      return { errno: 0, stdout: 'result=ok\n', stderr: '' };
    }
    if (parts[0] === 'daemons-restart') {
      return { errno: 0, stdout: 'result=ok\n', stderr: '' };
    }
    if (parts[0] === 'log') {
      return { errno: 0, stdout: '2026-12-05 07:00:00 [1] boot ask\n2026-12-05 07:00:10 [2] apply ok\n', stderr: '' };
    }
    if (parts[0] === 'log-clear') {
      return { errno: 0, stdout: 'result=ok\n', stderr: '' };
    }
    if (parts[0] === 'diag') {
      return { errno: 0, stdout: '=== 诊断 ===\nsvc: /system/bin/svc\n', stderr: '' };
    }
    if (parts[0] === 'reset') {
      state.mode = 'ask';
      state.adb = '0';
      state.custom = '';
      state.pending = false;
      return { errno: 0, stdout: 'result=ok\nmessage=已恢复默认配置\n', stderr: '' };
    }
    if (parts[0] === 'notify-test') {
      return { errno: 0, stdout: 'result=ok\n', stderr: '' };
    }
    return { errno: 0, stdout: 'result=ok\n', stderr: '' };
  }

  function exec(cmd) {
    var encoded = false;
    var marker = " | base64 | tr -d '\\n'";
    if (cmd.indexOf(marker) !== -1) {
      encoded = true;
      cmd = cmd.split(marker)[0];
    }
    var r = rawExec(cmd);
    if (encoded && r && typeof r.stdout === 'string') {
      r.stdout = Buffer.from(r.stdout, 'utf8').toString('base64');
    }
    return r;
  }

  return { state, exec };
}

async function bootUi(initial, options) {
  const opts = options || {};
  const mock = makeMock(initial || {});
  const errors = [];
  const virtualConsole = new VirtualConsole();
  virtualConsole.on('jsdomError', (e) => errors.push('jsdomError: ' + e.message));
  virtualConsole.on('error', (...args) => errors.push('console.error: ' + args.join(' ')));

  const dom = await JSDOM.fromFile(INDEX, {
    url: 'file://' + INDEX.replace(/\\/g, '/'),
    runScripts: 'dangerously',
    resources: 'usable',
    pretendToBeVisual: true,
    virtualConsole,
    beforeParse(window) {
      window.ksu = {
        exec: (cmd) => {
          const r = mock.exec(cmd);
          // WebUI-Next / 部分执行器只返回 stdout 字符串
          return opts.stringBridge ? (r.stdout || '') : r;
        },
        fullScreen: () => {}
      };
      window.addEventListener('error', (e) => errors.push('window.error: ' + e.message));
      window.addEventListener('unhandledrejection', (e) => {
        errors.push('unhandledrejection: ' + (e.reason && e.reason.message ? e.reason.message : e.reason));
      });
    }
  });

  const { document } = dom.window;
  await waitFor(() => document.getElementById('currentMode').textContent !== '读取中…');
  return { dom, document, mock, errors };
}

async function testAskWithPending() {
  const { dom, document, mock, errors } = await bootUi({ pending: true, mode: 'ask', stateFuncs: 'none' });
  const $ = (id) => document.getElementById(id);

  ok('ask: 状态卡显示待选择', $('currentMode').textContent.indexOf('待选择') === 0);
  ok('ask: 待选择提示可见', !$('pendingHint').classList.contains('hidden'));
  ok('ask: 弹窗自动出现', !$('bootModal').classList.contains('hidden'));
  ok('ask: 模式按钮 7 个', document.querySelectorAll('#modeGrid .mode-card').length === 7);
  ok('ask: 弹窗模式按钮 6 个', document.querySelectorAll('#bootModeGrid .mode-card').length === 6);
  ok('ask: 询问分段激活', document.querySelector('[data-boot="ask"]').classList.contains('active'));
  ok('ask: 默认等待模式为仅充电', $('askDefault').value === 'charging');

  // 点击弹窗里的“文件传输”，不勾选记住
  const mtpCard = document.querySelector('#bootModeGrid [data-boot-mode="mtp"]');
  ok('ask: 弹窗含文件传输选项', !!mtpCard);
  mtpCard.click();
  await waitFor(() => $('bootModal').classList.contains('hidden'), 3000);
  ok('ask: 选择后弹窗关闭', $('bootModal').classList.contains('hidden'));
  ok('ask: 选择后未保存固定 mode', mock.state.mode === 'ask');
  ok('ask: 选择后 pending 清除', mock.state.pending === false);
  ok('ask: 状态卡更新为文件传输', $('currentMode').textContent.indexOf('文件传输') !== -1);
  ok('ask: 无 JS 错误', errors.length === 0);

  dom.window.close();
}

async function testFixedSaveApply() {
  const { dom, document, mock, errors } = await bootUi({
    pending: false, mode: 'mtp', lastMode: 'mtp', stateFuncs: 'mtp', adb: '0'
  });
  const $ = (id) => document.getElementById(id);

  ok('fixed: 固定分段激活', document.querySelector('[data-boot="fixed"]').classList.contains('active'));
  ok('fixed: 固定选项可见', !$('fixedBox').classList.contains('hidden'));
  ok('fixed: 未显示询问弹窗', $('bootModal').classList.contains('hidden'));
  ok('fixed: 选中 mtp', $('currentMode').textContent.indexOf('文件传输') !== -1);

  // 选择 PTP 并开启 ADB
  document.querySelector('#modeGrid [data-mode="ptp"]').click();
  ok('fixed: 选中 PTP', document.querySelector('#modeGrid [data-mode="ptp"]').classList.contains('selected'));
  $('adbToggle').checked = true;

  $('saveApplyBtn').click();
  await waitFor(() => mock.state.mode === 'ptp' && mock.state.adb === '1', 3000);
  await waitFor(() => mock.state.stateFuncs === 'ptp,adb', 4000);
  await waitFor(() => $('busyOverlay').classList.contains('hidden'), 4000);
  ok('fixed: 保存了 mode=ptp', mock.state.mode === 'ptp');
  ok('fixed: 保存了 adb=1', mock.state.adb === '1');
  ok('fixed: 实际应用 ptp,adb', mock.state.stateFuncs === 'ptp,adb');
  ok('fixed: 操作后无弹窗', $('bootModal').classList.contains('hidden'));
  ok('fixed: 无 JS 错误', errors.length === 0);

  // 自定义模式
  document.querySelector('#modeGrid [data-mode="custom"]').click();
  ok('custom: 自定义输入框显示', !$('customField').classList.contains('hidden'));
  ok('custom: ADB 开关禁用', $('adbToggle').disabled === true);

  $('customInput').value = 'MTP ADB';
  $('applyBtn').click();
  await wait(150);
  ok('custom: 非法值被本地拦截', $('toast').textContent.indexOf('只能包含') !== -1);

  $('customInput').value = 'uac1';
  $('applyBtn').click();
  await waitFor(() => mock.state.stateFuncs === 'uac1', 3000);
  ok('custom: 合法值成功应用', mock.state.stateFuncs === 'uac1');
  ok('custom: 无 JS 错误（含交互）', errors.length === 0);

  dom.window.close();
}

async function testRememberChoice() {
  const { dom, document, mock, errors } = await bootUi({ pending: true, mode: 'ask', stateFuncs: 'none' });
  const $ = (id) => document.getElementById(id);

  ok('remember: 弹窗出现', !$('bootModal').classList.contains('hidden'));
  $('rememberChoice').checked = true;
  document.querySelector('#bootModeGrid [data-boot-mode="midi"]').click();
  await waitFor(() => $('bootModal').classList.contains('hidden'), 3000);
  ok('remember: 保存为固定 midi', mock.state.mode === 'midi');
  ok('remember: pending 清除', mock.state.pending === false);
  ok('remember: 分段切到固定', document.querySelector('[data-boot="fixed"]').classList.contains('active'));
  ok('remember: 无 JS 错误', errors.length === 0);

  dom.window.close();
}

async function testLogAndDiag() {
  const { dom, document, errors } = await bootUi({ pending: false, mode: 'mtp', stateFuncs: 'mtp' });
  const $ = (id) => document.getElementById(id);

  document.querySelector('.tab[data-tab="log"]').click();
  await waitFor(() => $('logView').textContent.indexOf('boot ask') !== -1, 3000);
  ok('log: 显示日志', $('logView').textContent.indexOf('boot ask') !== -1);

  document.querySelector('.tab[data-tab="diag"]').click();
  $('diagRun').click();
  await waitFor(() => $('diagView').textContent.indexOf('诊断') !== -1, 3000);
  ok('diag: 显示诊断输出', $('diagView').textContent.indexOf('诊断') !== -1);
  ok('tabs: 面板切换正常', document.getElementById('panel-diag').hidden === false);
  ok('tabs: 无 JS 错误', errors.length === 0);

  dom.window.close();
}

async function testSystemAdb() {
  const { dom, document, errors } = await bootUi({
    pending: false,
    mode: 'mtp',
    lastMode: 'mtp',
    stateFuncs: 'mtp,adb',
    adb: '0',
    adbEnabled: '1'
  });
  const $ = (id) => document.getElementById(id);
  ok('system-adb: 标注系统 ADB', $('currentMode').textContent.indexOf('系统 ADB') !== -1);
  ok('system-adb: 原始状态显示系统ADB=开', $('currentRaw').textContent.indexOf('系统ADB=开') !== -1);
  ok('system-adb: ADB 帮助说明系统控制', $('adbHelp').textContent.indexOf('系统 USB 调试') !== -1);
  ok('system-adb: 无 JS 错误', errors.length === 0);
  dom.window.close();
}

async function testNoBridge() {
  const errors = [];
  const virtualConsole = new VirtualConsole();
  virtualConsole.on('jsdomError', (e) => errors.push('jsdomError: ' + e.message));
  const dom = await JSDOM.fromFile(INDEX, {
    url: 'file://' + INDEX.replace(/\\/g, '/'),
    runScripts: 'dangerously',
    resources: 'usable',
    pretendToBeVisual: true,
    virtualConsole
  });
  const { document } = dom.window;
  await wait(200);
  ok('no-bridge: 显示提示条', !document.getElementById('bridgeBanner').classList.contains('hidden'));
  ok('no-bridge: 状态卡提示无法读取', document.getElementById('currentMode').textContent === '无法读取');
  ok('no-bridge: 模式按钮仍渲染', document.querySelectorAll('#modeGrid .mode-card').length === 7);
  ok('no-bridge: 无 JS 错误', errors.length === 0);
  dom.window.close();
}

async function testStringBridge() {
  const { dom, document, mock, errors } = await bootUi(
    { pending: false, mode: 'mtp', lastMode: 'mtp', stateFuncs: 'mtp,adb', adb: '1' },
    { stringBridge: true }
  );
  const $ = (id) => document.getElementById(id);
  ok('string-bridge: 状态正常渲染', $('currentMode').textContent.indexOf('文件传输') !== -1);
  ok('string-bridge: 没有落入错误提示', $('errorBanner').classList.contains('hidden'));
  ok('string-bridge: 无 JS 错误', errors.length === 0);
  dom.window.close();
}

(async function main() {
  await testAskWithPending();
  await testFixedSaveApply();
  await testRememberChoice();
  await testLogAndDiag();
  await testNoBridge();
  await testStringBridge();
  await testSystemAdb();

  RESULTS.forEach((line) => console.log(line));
  console.log('\n====================');
  console.log('UI TESTS: ' + (RESULTS.length - failures) + ' passed, ' + failures + ' failed');
  console.log('====================');
  process.exit(failures ? 1 : 0);
})().catch((e) => {
  console.error(e);
  process.exit(2);
});
