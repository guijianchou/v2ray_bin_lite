// Run with Node.js. Tests single-URI vless:// (JSON with Xray version probe -> flat/vnext)
// and hy2:// / hysteria2:// import, UI state isolation, and save pipeline in Main_Ss_Content.asp.
const fs = require('fs');
const vm = require('vm');
const assert = require('assert');

const source = fs.readFileSync('shadowsocks/webs/Main_Ss_Content.asp', 'utf8');
const scripts = [...source.replace(/<%[\s\S]*?%>/g, '').matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/gi)]
  .map(match => match[1]).filter(script => script.trim()).join('\n');
const encode = text => Buffer.from(String(text), 'utf8').toString('base64');
const decode = text => Buffer.from(String(text || ''), 'base64').toString('utf8');

const VALID_PBK = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQ'; // 43 chars Base64URL

function createFixture(initialDb = {}) {
  const elements = {};
  const E = id => elements[id] ||= {
    value: '', checked: false, disabled: false, options: [], style: {}, attrs: {}, innerHTML: '', className: '',
    setAttribute(key, value) { this.attrs[key] = value; },
    getAttribute(key) { return this.attrs[key] || null; },
    removeAttribute(key) { delete this.attrs[key]; },
    focus() { this.focused = true; }
  };
  for (const match of source.matchAll(/<input\b[^>]*>/gi)) {
    const id = /\bid="([^"]+)"/.exec(match[0]);
    if (id && /\btype="checkbox"/i.test(match[0])) E(id[1]).attrs.type = 'checkbox';
  }
  let nowMs = 1700000000000;
  class FakeDate extends Date {
    static now() { return nowMs; }
  }
  const timers = [];
  const context = {
    E,
    db_ss: Object.assign({ ssconf_basic_node: '1', ss_basic_mode: '2' }, initialDb),
    console: { log() {} },
    Number,
    Date: FakeDate,
    JSON,
    Math,
    isFinite,
    isNaN,
    parseInt,
    Base64: { encode, decode },
    alert(message) { context.alerts.push(message); },
    confirm() { return true; },
    alerts: [],
    requests: [],
    timers,
    advanceNow(ms) { nowMs += ms; },
    showhide(id, shown) { E(id).style.display = shown ? '' : 'none'; },
    setTimeout(callback, delay) {
      const token = { callback, delay, cleared: false };
      timers.push(token);
      return token;
    },
    clearTimeout(token) { if (token) token.cleared = true; },
    showSSLoadingBar() {},
    do_js_beautify: text => text,
    pack_js: text => text,
    isJSON(text) { try { JSON.parse(text); return true; } catch { return false; } },
  };
  function $(selector) {
    const id = typeof selector === 'string' && selector[0] === '#' ? selector.slice(1) : '';
    return {
      val(value) { if (value === undefined) return E(id).value; E(id).value = value; return this; },
      attr(key, value) {
        if (typeof selector === 'object') return selector[key];
        if (value !== undefined) { E(id).attrs[key] = value; return this; }
        return E(id).attrs[key];
      },
      html(value) { E(id).innerHTML = value; return this; },
      fadeOut() { E(id).style.display = 'none'; return this; },
      fadeIn() { E(id).style.display = ''; return this; },
      text(value) { E(id).innerHTML = value; return this; },
      prop(key, value) { E(id)[key] = value; return this; },
      addClass() { return this; }, removeClass() { return this; },
      find() { return this; }, remove() { return this; }, end() { return this; }, append() { return this; }, after() { return this; },
      css() { return this; }
    };
  }
  $.trim = text => String(text == null ? '' : text).trim();
  $.ajax = req => context.requests.push(req);
  $.param = data => new URLSearchParams(data).toString();
  $.globalEval = script => vm.runInContext(script, context);
  context.$ = $;
  vm.createContext(context);
  vm.runInContext(scripts, context);
  context.node_global_max = 1;
  return { c: context, E };
}

let passed = 0;
function test(name, fn) {
  fn();
  passed++;
  console.log('PASS ' + name);
}

test('VLESS + REALITY + Vision with cached Xray 26.6.1 emits flat JSON and passes save pipeline (even on fresh 0-node router)', () => {
  const { c, E } = createFixture({ ss_basic_xray_version: '26.6.1' });
  c.node_global_max = 0;
  c.poped = 0;
  c.Add_profile();
  assert.strictEqual(E('ss_uri_import_tr').style.display, '');
  const uri = `vless://11111111-1111-4111-8111-111111111111@vless.example.com:443?encryption=none&flow=xtls-rprx-vision&security=reality&sni=www.microsoft.com&fp=firefox&pbk=${VALID_PBK}&sid=ab12cd&spx=%2Fpath&pqv=pq-key-1&type=tcp#%F0%9F%9A%80%20Tokyo%20Node`;
  E('ss_uri_import_input').value = uri;
  assert.strictEqual(c.ssUriImportFromInput(), true);
  const probeReqs = c.requests.filter(r => r.url !== '/dbconf?p=ss');
  assert.strictEqual(probeReqs.length, 0, 'Cached Xray version must not trigger router probe');
  c.node_global_max = 1;
  assert.strictEqual(E('ss_node_table_v2ray_use_json').checked, true);
  assert.strictEqual(E('ss_node_table_name').value, '🚀 Tokyo Node');
  assert.strictEqual(E('ss_node_table_server').value, 'vless.example.com');
  assert.strictEqual(E('ss_node_table_port').value, '443');
  assert.ok(E('ss_uri_import_feedback').innerHTML.includes('Xray v26.6.1'));
  assert.ok(E('ss_uri_import_feedback').innerHTML.includes('flat'));

  const cfg = JSON.parse(E('ss_node_table_v2ray_json').value);
  const ob = cfg.outbounds[0];
  assert.strictEqual(ob.protocol, 'vless');
  assert.strictEqual(ob.settings.vnext, undefined);
  assert.strictEqual(ob.settings.address, 'vless.example.com');
  assert.strictEqual(ob.settings.port, 443);
  assert.strictEqual(ob.settings.id, '11111111-1111-4111-8111-111111111111');
  assert.strictEqual(ob.settings.encryption, 'none');
  assert.strictEqual(ob.settings.flow, 'xtls-rprx-vision');
  assert.strictEqual(ob.streamSettings.security, 'reality');
  assert.strictEqual(ob.streamSettings.realitySettings.serverName, 'www.microsoft.com');
  assert.strictEqual(ob.streamSettings.realitySettings.fingerprint, 'firefox');
  assert.strictEqual(ob.streamSettings.realitySettings.publicKey, VALID_PBK);
  assert.strictEqual(ob.streamSettings.realitySettings.shortId, 'ab12cd');
  assert.strictEqual(ob.streamSettings.realitySettings.spiderX, '/path');
  assert.strictEqual(ob.streamSettings.realitySettings.mldsa65Verify, 'pq-key-1');

  // Verify full add_ss_node_conf() save succeeds without alert and submits flat JSON
  c.add_ss_node_conf('v2ray');
  assert.deepStrictEqual(c.alerts, []);
  const saveReq = c.requests.find(r => r.url === '/applydb.cgi?p=ssconf_basic');
  assert.ok(saveReq, 'add_ss_node_conf must submit save request');
  const params = new URLSearchParams(saveReq.data);
  assert.strictEqual(params.get('ssconf_basic_type_2'), '3');
  assert.strictEqual(params.get('ssconf_basic_v2ray_use_json_2'), '1');
  assert.strictEqual(params.get('ssconf_basic_name_2'), '🚀 Tokyo Node');
  assert.strictEqual(params.get('ssconf_basic_server_2'), 'vless.example.com');
  assert.strictEqual(params.get('ssconf_basic_port_2'), '443');
  const savedCfg = JSON.parse(decode(params.get('ssconf_basic_v2ray_json_2')));
  assert.strictEqual(savedCfg.outbounds[0].settings.address, 'vless.example.com');
});

test('VLESS with cached legacy Xray 24.9.30 emits vnext JSON and normalizes empty REALITY fp to chrome', () => {
  const { c, E } = createFixture({ ss_basic_xray_version: '24.9.30' });
  c.Add_profile();
  E('ss_uri_import_input').value = `vless://11111111-1111-4111-8111-111111111111@198.51.100.5:8443?type=raw&security=reality&sni=example.org&pbk=${VALID_PBK}&fp=none&flow=xtls-rprx-vision-udp443#Legacy`;
  assert.strictEqual(c.ssUriImportFromInput(), true);
  const cfg = JSON.parse(E('ss_node_table_v2ray_json').value);
  const ob = cfg.outbounds[0];
  assert.strictEqual(ob.settings.address, undefined);
  assert.strictEqual(ob.settings.vnext[0].address, '198.51.100.5');
  assert.strictEqual(ob.settings.vnext[0].port, 8443);
  assert.strictEqual(ob.settings.vnext[0].users[0].flow, 'xtls-rprx-vision-udp443');
  assert.strictEqual(ob.streamSettings.network, 'tcp');
  assert.strictEqual(ob.streamSettings.realitySettings.fingerprint, 'chrome');
  assert.ok(E('ss_uri_import_feedback').innerHTML.includes('vnext'));
  assert.ok(E('ss_uri_import_feedback').innerHTML.includes('chrome'));
});

test('VLESS supports ws(?ed=), grpc(multi), xhttp/splithttp(extra), httpupgrade, and post-quantum encryption', () => {
  const { c, E } = createFixture({ ss_basic_xray_version: '26.12.31' });
  c.Add_profile();

  // WS + TLS (sni fallback to ws host) + ed=2048 + alpn + pcs
  E('ss_uri_import_input').value = 'vless://u1@ws.example.com:443?type=ws&security=tls&host=cdn.example.com&path=%2Fws%3Fed%3D2048&alpn=h2%2Chttp%2F1.1&pcs=deadbeef#WS';
  assert.strictEqual(c.ssUriImportFromInput(), true);
  let ob = JSON.parse(E('ss_node_table_v2ray_json').value).outbounds[0];
  assert.strictEqual(ob.streamSettings.network, 'ws');
  assert.strictEqual(ob.streamSettings.wsSettings.path, '/ws?ed=2048');
  assert.strictEqual(ob.streamSettings.wsSettings.host, 'cdn.example.com');
  assert.strictEqual(ob.streamSettings.tlsSettings.serverName, 'cdn.example.com');
  assert.deepStrictEqual(ob.streamSettings.tlsSettings.alpn, ['h2', 'http/1.1']);
  assert.strictEqual(ob.streamSettings.tlsSettings.pinnedPeerCertSha256, 'deadbeef');

  // gRPC multiMode + authority
  E('ss_uri_import_input').value = 'vless://u2@grpc.example.com:443?type=grpc&security=tls&sni=grpc.example.com&serviceName=mySvc&mode=multi&authority=auth.example.com#GRPC';
  assert.strictEqual(c.ssUriImportFromInput(), true);
  ob = JSON.parse(E('ss_node_table_v2ray_json').value).outbounds[0];
  assert.strictEqual(ob.streamSettings.grpcSettings.serviceName, 'mySvc');
  assert.strictEqual(ob.streamSettings.grpcSettings.multiMode, true);
  assert.strictEqual(ob.streamSettings.grpcSettings.authority, 'auth.example.com');

  // splithttp -> xhttp + extra JSON + post-quantum VLESS Encryption
  const extra = encodeURIComponent(JSON.stringify({ xPaddingBytes: '100-1000' }));
  E('ss_uri_import_input').value = `vless://u3@xhttp.example.com:443?type=splithttp&security=reality&sni=www.apple.com&pbk=${VALID_PBK}&fp=chrome&mode=auto&path=%2Fx&host=h.example.com&extra=${extra}&encryption=mlkem768x25519plus.native.0rtt.keydata#XHTTP`;
  assert.strictEqual(c.ssUriImportFromInput(), true);
  ob = JSON.parse(E('ss_node_table_v2ray_json').value).outbounds[0];
  assert.strictEqual(ob.settings.encryption, 'mlkem768x25519plus.native.0rtt.keydata');
  assert.strictEqual(ob.streamSettings.network, 'xhttp');
  assert.strictEqual(ob.streamSettings.xhttpSettings.mode, 'auto');
  assert.strictEqual(ob.streamSettings.xhttpSettings.path, '/x');
  assert.deepStrictEqual(ob.streamSettings.xhttpSettings.extra, { xPaddingBytes: '100-1000' });

  // httpupgrade + TLS + allowInsecure warning
  E('ss_uri_import_input').value = 'vless://u4@hu.example.com:443?type=httpupgrade&security=tls&sni=hu.example.com&host=hu.example.com&path=%2Fup&allowInsecure=1&foo=bar#HU';
  assert.strictEqual(c.ssUriImportFromInput(), true);
  ob = JSON.parse(E('ss_node_table_v2ray_json').value).outbounds[0];
  assert.strictEqual(ob.streamSettings.network, 'httpupgrade');
  assert.strictEqual(ob.streamSettings.httpupgradeSettings.path, '/up');
  assert.strictEqual(ob.streamSettings.tlsSettings.allowInsecure, true);
  assert.ok(E('ss_uri_import_feedback').innerHTML.includes('allowInsecure'));
  assert.ok(E('ss_uri_import_feedback').innerHTML.includes('foo'));
});

test('Uncached Xray version triggers dbconf refresh then ss_proc_status.sh probe and respects cancel race', () => {
  const { c, E } = createFixture({});
  c.Add_profile();
  E('ss_uri_import_input').value = `vless://u-probe@probe.example.com:443?security=reality&sni=www.cloudflare.com&pbk=${VALID_PBK}&fp=chrome#Probed`;
  assert.strictEqual(c.ssUriImportFromInput(), true);
  assert.strictEqual(E('ss_uri_import_btn').disabled, true);
  assert.strictEqual(c.requests.length, 1);
  assert.strictEqual(c.requests[0].url, '/dbconf?p=ss_basic_xray_version');

  // Empty dbconf -> dispatches lightweight ss_proc_status.sh probe
  c.db_ss_basic_xray_version = {};
  c.requests[0].success();
  assert.strictEqual(c.requests.length, 2);
  assert.strictEqual(c.requests[1].url, '/applydb.cgi?p=ss');
  const postParams = new URLSearchParams(c.requests[1].data);
  assert.strictEqual(postParams.get('SystemCmd'), 'ss_proc_status.sh');
  const reqId = postParams.get('ss_xray_probe_req');
  assert.ok(reqId);
  assert.strictEqual(c.isEphemeralActionKey('ss_xray_probe_req'), true);

  // Trigger poll timer -> router responds with v26.12.31 -> flat schema generated
  c.requests[1].success();
  const pollTimer = c.timers.find(t => !t.cleared);
  assert.ok(pollTimer);
  pollTimer.callback();
  assert.strictEqual(c.requests.length, 3);
  assert.strictEqual(c.requests[2].url, '/dbconf?p=ss_runtime');
  c.db_ss_runtime = { ss_runtime_xray_probe: `v=1 req=${reqId} ver=26.12.31` };
  c.requests[2].success();

  assert.strictEqual(E('ss_uri_import_btn').disabled, false);
  assert.strictEqual(c.db_ss.ss_basic_xray_version, '26.12.31');
  const cfg = JSON.parse(E('ss_node_table_v2ray_json').value);
  assert.strictEqual(cfg.outbounds[0].settings.address, 'probe.example.com');
  assert.strictEqual(cfg.outbounds[0].settings.vnext, undefined);

  // Cancel-during-probe race: closing modal discards stale async response
  const { c: c2, E: E2 } = createFixture({});
  c2.Add_profile();
  E2('ss_uri_import_input').value = `vless://u-race@race.example.com:443?security=reality&sni=www.cloudflare.com&pbk=${VALID_PBK}&fp=chrome#Race`;
  c2.ssUriImportFromInput();
  c2.cancel_add_rule();
  c2.db_ss_basic_xray_version = { ss_basic_xray_version: '26.6.1' };
  c2.requests[0].success();
  assert.strictEqual(E2('ss_node_table_v2ray_json').value, '', 'Cancelled probe must not mutate modal fields');
});

test('Probe failure falls back safely to vnext with amber warning', () => {
  const { c, E } = createFixture({});
  c.Add_profile();
  E('ss_uri_import_input').value = `vless://u-fb@fb.example.com:443?security=reality&sni=www.cloudflare.com&pbk=${VALID_PBK}&fp=chrome#FB`;
  c.ssUriImportFromInput();
  c.requests[0].error();
  c.requests[1].error();
  assert.strictEqual(E('ss_uri_import_btn').disabled, false);
  const cfg = JSON.parse(E('ss_node_table_v2ray_json').value);
  assert.strictEqual(cfg.outbounds[0].settings.vnext[0].address, 'fb.example.com');
  assert.ok(E('ss_uri_import_feedback').className.includes('is-warn'));
  assert.ok(E('ss_uri_import_feedback').innerHTML.includes('vnext'));
});

test('Hysteria2 (hy2:// and hysteria2://) preserves untrimmed auth, mport, obfs, warnings, and passes save', () => {
  const { c, E } = createFixture({});
  c.Add_profile();
  const uri = 'hy2://%20user%3Ap%40ss%20@hy2.example.com:443/?mport=20000-50000&sni=sni.example.com&obfs=salamander&obfs-password=obfs%40123%21&insecure=1&hopInterval=30s#HY2%20%E2%9A%A1';
  E('ss_uri_import_input').value = uri;
  assert.strictEqual(c.ssUriImportFromInput(), true);
  assert.strictEqual(E('ss_node_table_trojan_binary').value, 'Hysteria2');
  assert.strictEqual(E('ss_node_table_name').value, 'HY2 ⚡');
  assert.strictEqual(E('ss_node_table_server').value, 'hy2.example.com');
  assert.strictEqual(E('ss_node_table_port').value, '20000-50000');
  assert.strictEqual(E('ss_node_table_password').value, ' user:p@ss ', 'HY2 auth must not be trimmed');
  assert.strictEqual(E('ss_node_table_trojan_sni').value, 'sni.example.com');
  assert.strictEqual(E('ss_node_table_allowinsecure').checked, true);
  assert.strictEqual(E('ss_node_table_hy2_obfs_type').value, 'salamander');
  assert.strictEqual(E('ss_node_table_hy2_obfs_password').value, 'obfs@123!');
  assert.strictEqual(E('ss_node_table_hy2_cc_mode').value, 'brutal');
  assert.strictEqual(E('ss_node_table_hy2_bandwidth_up_value').value, '100');
  assert.strictEqual(E('ss_node_table_hy2_bandwidth_down_value').value, '200');
  assert.strictEqual(E('ss_node_table_hy2_fast_open').value, '1');
  assert.strictEqual(E('ss_node_table_hy2_lazy').value, '1');
  assert.ok(E('ss_uri_import_feedback').innerHTML.includes('hopInterval'));
  assert.ok(E('ss_uri_import_feedback').innerHTML.includes('透明 UDP'));

  // Save HY2 node cleanly through add_ss_node_conf
  c.add_ss_node_conf('trojan');
  assert.deepStrictEqual(c.alerts, []);
  const saveReq = c.requests.find(r => r.url === '/applydb.cgi?p=ssconf_basic');
  assert.ok(saveReq);
  const params = new URLSearchParams(saveReq.data);
  assert.strictEqual(params.get('ssconf_basic_type_2'), '4');
  assert.strictEqual(params.get('ssconf_basic_trojan_binary_2'), 'Hysteria2');
  assert.strictEqual(decode(params.get('ssconf_basic_password_2')), ' user:p@ss ');
  const hy2Json = JSON.parse(decode(params.get('ssconf_basic_hy2_json_2')));
  assert.strictEqual(hy2Json.obfs.type, 'salamander');
  assert.strictEqual(hy2Json.obfs.salamander.password, 'obfs@123!');
  saveReq.success('ok');

  // hysteria2:// scheme with default port 443 and domain SNI fallback
  c.Add_profile();
  E('ss_uri_import_input').value = 'hysteria2://mysecret@node2.example.com#Node2';
  assert.strictEqual(c.ssUriImportFromInput(), true);
  assert.strictEqual(E('ss_node_table_port').value, '443');
  assert.strictEqual(E('ss_node_table_trojan_sni').value, 'node2.example.com');
  assert.strictEqual(E('ss_node_table_allowinsecure').checked, false);
  assert.strictEqual(E('ss_node_table_hy2_obfs_type').value, '');
});

test('Rejects multi-line paste, subscription URLs, unsupported schemes, IPv6, removed transports, and HY2 pinSHA256', () => {
  const { c, E } = createFixture({ ss_basic_xray_version: '26.6.1' });
  c.Add_profile();
  const badCases = [
    ['vless://u@a.example:443#A\nvless://u@b.example:443#B', '单条'],
    ['https://sub.example.com/api/v1/client/subscribe?token=abc', '在线订阅'],
    ['ss://YWVzLTEyOC1nY206cHc=@a.example:443#SS', '仅支持 vless:// 与 hy2://'],
    ['trojan://pw@a.example:443#TR', '仅支持 vless:// 与 hy2://'],
    ['vmess://eyJ2IjoiMiJ9', '仅支持 vless:// 与 hy2://'],
    ['vless://u@[2001:db8::1]:443?security=none#V6', 'IPv6'],
    ['hy2://pw@[2001:db8::1]:443?sni=a.example#V6', 'IPv6'],
    ['vless://u@a.example:443?type=h2&security=tls&sni=a.example#H2', 'HTTP/2'],
    ['vless://u@a.example:443?type=kcp#KCP', 'mKCP'],
    ['vless://u@a.example:443?type=quic#QUIC', 'QUIC'],
    [`vless://u@a.example:443?type=ws&security=reality&sni=a.example&pbk=${VALID_PBK}#WSR`, 'WebSocket'],
    [`vless://u@a.example:443?type=tcp&headerType=http&security=reality&sni=a.example&pbk=${VALID_PBK}#HTTPR`, 'HTTP 伪装'],
    ['vless://u@a.example:443?type=ws&security=tls&sni=a.example&flow=xtls-rprx-vision#FlowWS', 'flow'],
    ['vless://u@198.51.100.1:443?security=tls#NoSNI', 'sni'],
    ['vless://u@a.example:443?security=reality&sni=a.example&pbk=short#BadPbk', 'pbk'],
    ['hy2://pw@a.example:443?sni=a.example&pinSHA256=AA:BB#Pin', 'pinSHA256'],
    ['hy2://pw@a.example:443?sni=a.example&obfs=salamander&obfs-password=123#ShortObfs', '4 字节'],
    ['hy2://pw@a.example:443?sni=a.example&mport=50000-20000#BadMport', 'mport'],
    ['hy2://pw@198.51.100.1:443#NoSniV4', 'sni'],
  ];
  for (const [uri, expectSub] of badCases) {
    E('ss_uri_import_input').value = uri;
    assert.strictEqual(c.ssUriImportFromInput(), false, `Expected failure for ${uri}`);
    assert.ok(E('ss_uri_import_feedback').className.includes('is-err'));
    assert.ok(E('ss_uri_import_feedback').innerHTML.includes(expectSub),
      `Expected "${expectSub}" in "${E('ss_uri_import_feedback').innerHTML}" for ${uri}`);
  }
});

test('UTF-8 decoding preserves malformed % literals and truncates Emoji names at 64 codepoints without splitting surrogate pairs', () => {
  const { c } = createFixture();
  assert.strictEqual(c.ssUriPercentDecode('100%25%ZZ%E4%B8%AD%F0%9F%87%AF%F0%9F%87%B5'), '100%%ZZ中🇯🇵');
  const longEmoji = '🚀'.repeat(70);
  const trunc = c.ssUriTruncateCodePoints(longEmoji, 64);
  assert.strictEqual([...trunc].length, 64);
  assert.strictEqual(trunc.length, 128, '64 astral Emoji codepoints equal 128 UTF-16 code units with no broken surrogate');
});

test('Modal UI lifecycle: hidden in edit mode, resets v2ray_use_json on reopen, and clears on continue_add', () => {
  const { c, E } = createFixture({
    ss_basic_xray_version: '26.6.1',
    ssconf_basic_name_1: 'Existing',
    ssconf_basic_server_1: 'old.example.com',
    ssconf_basic_port_1: '443',
    ssconf_basic_method_1: 'aes-128-gcm',
    ssconf_basic_password_1: encode('secret'),
    ssconf_basic_mode_1: '2',
  });
  c.Add_profile();
  E('ss_uri_import_input').value = `vless://u@a.example:443?security=reality&sni=www.cloudflare.com&pbk=${VALID_PBK}&fp=chrome#NodeA`;
  c.ssUriImportFromInput();
  assert.strictEqual(E('ss_node_table_v2ray_use_json').checked, true);

  // Edit mode hides & clears URI import row
  c.edit_conf_table({ id: 'dd_node_1' });
  assert.strictEqual(E('ss_uri_import_tr').style.display, 'none');
  assert.strictEqual(E('ss_uri_import_input').value, '');

  // Re-opening Add_profile resets v2ray_use_json back to unchecked
  c.Add_profile();
  assert.strictEqual(E('ss_uri_import_tr').style.display, '');
  assert.strictEqual(E('ss_node_table_v2ray_use_json').checked, false);

  // continue_add_box clears URI input and JSON textarea after save
  E('continue_add_box').checked = true;
  E('ss_uri_import_input').value = `vless://u@b.example:443?security=reality&sni=www.cloudflare.com&pbk=${VALID_PBK}&fp=chrome#NodeB`;
  c.ssUriImportFromInput();
  c.add_ss_node_conf('v2ray');
  const saveReq = c.requests.find(r => r.url === '/applydb.cgi?p=ssconf_basic');
  saveReq.success('ok');
  assert.strictEqual(E('ss_uri_import_input').value, '');
  assert.strictEqual(E('ss_node_table_v2ray_json').value, '');
  assert.strictEqual(E('ss_uri_import_input').focused, true);
});

test('ssUri* module uses strict ES5 syntax and widened maxlength attributes exist in HTML', () => {
  const start = source.indexOf('var SS_XRAY_FLAT_MIN_VERSION');
  const end = source.indexOf('var save_flag = "";');
  assert.ok(start > 0 && end > start);
  const block = source.slice(start, end);
  assert.ok(!/\b(?:const|let)\s+/.test(block), 'ssUri* block must stay ES5 (no const/let)');
  assert.ok(!/=>/.test(block), 'ssUri* block must stay ES5 (no arrow functions)');
  assert.ok(!/`/.test(block), 'ssUri* block must stay ES5 (no template literals)');
  assert.ok(!/\bnew\s+URL\s*\(/.test(block), 'ssUri* block must not depend on URL API');
  assert.ok(!/\bTextDecoder\b/.test(block), 'ssUri* block must not depend on TextDecoder');
  assert.ok(source.includes('maxlength="253" id="ss_node_table_server"'));
  assert.ok(source.includes('maxlength="128" id="ss_node_table_port"'));
  assert.ok(source.includes('maxlength="256" aria-label="节点密码" id="ss_node_table_password"'));
  assert.ok(source.includes('id="ss_basic_server" name="ss_basic_server" maxlength="253"'));
  assert.ok(source.includes('id="ss_basic_password" class="input_ss_table" autocomplete="off" autocorrect="off" autocapitalize="off" maxlength="256"'));
});

test('Calendar version 27.1.2 parses cleanly and compares newer than 5.5.1', () => {
  const { c } = createFixture();
  assert.strictEqual(c.ssPackageVersion('v27.1.2\n'), '27.1.2');
  assert.strictEqual(c.ssComparePackageVersion('27.1.2', '5.5.1'), 1);
  assert.strictEqual(c.ssComparePackageVersion('5.5.1', '27.1.2'), -1);
  assert.strictEqual(c.ssComparePackageVersion('27.1.2', '27.1.2'), 0);
});

console.log(`All ${passed} URI import UI tests passed.`);
