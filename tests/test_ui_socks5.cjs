const fs = require('fs'), vm = require('vm'), assert = require('assert');
const source = fs.readFileSync('shadowsocks/webs/Main_SsLocal_Content.asp', 'utf8');
const scripts = [...source.replace(/<%[\s\S]*?%>/g, '').matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/gi)].map(m => m[1]).join('\n');
function fixture(plugin = '0', enabled = true) {
  const elements = {}, requests = [], timers = [];
  const E = id => elements[id] ||= {
    value: '', style: {}, attrs: {}, checked: false, hidden: false,
    focus() { this.focused = true; }, setAttribute(k, v) { this.attrs[k] = v; },
    getAttribute(k) { return this.attrs[k]; }, removeAttribute(k) { delete this.attrs[k]; }
  };
  E('ss_local_password').type = 'password';
  const c = {E, db_ss: {ss_local_enable: enabled ? '1' : '0', ss_local_server: 'node.example',
    ss_local_port: '443', ss_local_proxyport: '1082', ss_local_timeout: '600', ss_local_password: 'demo',
    ss_local_method: 'aes-128-gcm', ss_local_v2ray_plugin: plugin, ss_local_v2ray_plugin_opts: 'obfs=http'},
    showhide: (id, on) => E(id).style.display = on ? '' : 'none',
    $: {ajax: obj => requests.push(obj), param: obj => new URLSearchParams(obj).toString()},
    setTimeout: fn => timers.push(fn), clearTimeout: () => {}};
  vm.createContext(c); vm.runInContext(scripts, c); c.conf2obj(); c.update_visibility();
  return {c, E, requests, timers};
}
assert.match(source, /<option[^>]*value="1"[^>]*disabled[^>]*>/);
for (const plugin of ['0', '2']) {
  const {c, requests} = fixture(plugin); c.save();
  assert.equal(new URLSearchParams(requests[0].data).get('ss_local_v2ray_plugin'), plugin);
}
{
  const {c, E, requests} = fixture('1'); c.save(); assert.equal(requests.length, 0);
  assert.equal(E('ss_local_plugin_note').style.display, '');
  assert.ok(E('local_status').textContent.includes('不提供 v2ray-plugin'));
  E('ss_local_enable').checked = false; c.save(); assert.equal(new URLSearchParams(requests[0].data).get('ss_local_enable'), '0');
}
{
  const {c, E, requests} = fixture('1'); E('ss_local_v2ray_plugin').value = '2'; c.update_visibility();
  c.save(); assert.equal(requests.length, 1); assert.equal(E('ss_local_plugin_note').style.display, 'none');
}
{
  const {c, E, requests} = fixture(); E('ss_local_proxyport').value = '65536'; c.save();
  assert.equal(requests.length, 0); assert.ok(E('ss_local_proxyport').focused);
  E('ss_local_proxyport').value = '1083'; E('ss_local_timeout').value = '0'; c.save();
  assert.ok(E('ss_local_timeout').focused); assert.equal(E('ss_local_proxyport').getAttribute('aria-invalid'), undefined);
}
{
  const {c, E} = fixture(); c.toggleLocalPassword(); assert.equal(E('ss_local_password').type, 'text');
  c.toggleLocalPassword(); assert.equal(E('ss_local_password').type, 'password');
  c.setLocalLog(true); assert.equal(E('local_log').hidden, false); c.setLocalLog(false); assert.ok(E('local_log').hidden);
}
{
  const {c, E, requests, timers} = fixture(); c.save(); c.save(); assert.equal(requests.length, 1);
  requests[0].success(); requests[1].success('SS_LOCAL stale OK\nXU6J03M6');
  assert.ok(E('cmdBtn').disabled); timers.shift()();
  requests[2].success('SS_LOCAL ' + c.submitId + ' BEGIN\nready\nSS_LOCAL ' + c.submitId + ' OK\nXU6J03M6\n');
  assert.ok(!E('cmdBtn').disabled); assert.ok(E('local_status').textContent.includes('已应用')); assert.equal(E('log_content3').value, 'ready');
}
{
  const {c, E, requests, timers} = fixture(); c.save(); requests[0].success();
  requests[1].error(); timers.shift()(); requests[2].error(); timers.shift()(); requests[3].error();
  assert.ok(!E('cmdBtn').disabled); assert.ok(!E('local_retry').hidden);
  c.startLocalPolling(); assert.equal(requests.filter(r => r.type === 'POST').length, 1);
  requests[4].success('SS_LOCAL ' + c.submitId + ' BEGIN\noccupied\nSS_LOCAL ' + c.submitId + ' ERROR\n');
  assert.ok(E('local_status').textContent.includes('失败')); assert.ok(!E('local_log').hidden); assert.equal(E('log_content3').value,'occupied');
}
console.log('SOCKS5 controls, validation, submit identity and log recovery passed.');
