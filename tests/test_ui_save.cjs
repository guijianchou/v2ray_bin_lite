// Run with Node.js. Execute the complete production ASP script and save() path.
// DOM, jQuery and request sinks are local mocks; no firmware/network is touched.
const fs = require('fs');
const vm = require('vm');
const assert = require('assert');
const source = fs.readFileSync('shadowsocks/webs/Main_Ss_Content.asp', 'utf8');
const scripts = [...source.replace(/<%[\s\S]*?%>/g, '').matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/gi)]
  .map(match => match[1]).filter(script => script.trim()).join('\n');
const encode = text => Buffer.from(String(text), 'utf8').toString('base64');

function fixture(kind = 'Trojan') {
  const elements = {};
  const E = id => elements[id] ||= {
    value: '', checked: false, disabled: false, options: [], style: {}, attrs: {}, innerHTML: '',
    setAttribute(key, value) { this.attrs[key] = value; },
    getAttribute(key) { return this.attrs[key] || null; },
    removeAttribute(key) { delete this.attrs[key]; },
    focus() { this.focused = true; }
  };
  const context = {
    E, db_ss: {}, console: { log() {} }, Number, Date, JSON,
    Base64: { encode, decode: text => Buffer.from(String(text || ''), 'base64').toString('utf8') },
    alert(message) { context.alerts.push(message); },
    alerts: [], posts: [], requests: [],
    showhide(id, shown) { E(id).style.display = shown ? '' : 'none'; },
    timers: [], setTimeout(callback) { context.timers.push(callback); }, do_js_beautify: text => text, pack_js: text => text,
    isJSON(text) { try { JSON.parse(text); return true; } catch { return false; } },
  };
  function $(selector) {
    const id = typeof selector === 'string' && selector[0] === '#' ? selector.slice(1) : '';
    const wrapper = {
      val(value) { if (value === undefined) return E(id).value; E(id).value = value; return this; },
      attr(key, value) {
        if (typeof selector === 'object') return selector[key];
        if (value !== undefined) { E(id).attrs[key] = value; return this; }
        // save() reads the final ACL entry's id to find the last dynamic rule.
        if (selector.startsWith('#ACL_table ') && key === 'id') return 'ss_acl_name_0';
        return E(id).attrs[key];
      },
      html(value) { E(id).innerHTML = value; return this; },
      fadeOut() { E(id).style.display = 'none'; return this; },
      css() { return this; }
    };
    return wrapper;
  }
  $.trim = text => String(text).trim();
  $.ajax = request => context.requests.push(request);
  $.param = data => new URLSearchParams(data).toString();
  context.$ = $;
  vm.createContext(context);
  vm.runInContext(scripts, context);
  // Capture the request at the boundary after every production save validation.
  context.push_data = post => context.posts.push(post);
  context.node_global_max = 4;
  context.checkss = 7;
  E('ss_state2').innerHTML = '国外连接正常';
  E('ss_state3').innerHTML = '国内连接正常';
  const values = {
    ssconf_basic_node: '1', ss_basic_mode: '2', ss_basic_server: 'example.com',
    ss_basic_port: '443', ss_basic_password: 'demo-password', ss_basic_method: 'aes-128-gcm',
    ss_basic_trojan_binary: kind === 'Hysteria2' ? kind : 'Trojan',
    ss_basic_udp_sync: '2', ss_basic_ssh_port: '22', ss_basic_hy2_cc_mode: 'brutal',
    ss_basic_hy2_fast_open: '1', ss_basic_hy2_lazy: '1',
    ss_basic_hy2_bandwidth_up_value: '100', ss_basic_hy2_bandwidth_down_value: '200',
  };
  for (const [key, value] of Object.entries(values)) E(key).value = value;
  E('ss_basic_enable').checked = true;
  context.db_ss = {
    ssconf_basic_node: '1', ss_basic_mode: '2', ss_basic_udp_sync: '2',
    ss_basic_hy2_global_json: encode('{"bandwidth":{"up":"20 mbps","down":"80 mbps"}}'),
    ss_basic_hy2_cc_mode: 'brutal', ss_basic_hy2_fast_open: '1', ss_basic_hy2_lazy: '1',
    ssconf_basic_trojan_binary_2: 'Hysteria2', ssconf_basic_name_2: 'HY2',
    ssconf_basic_server_2: 'hy2.example.com', ssconf_basic_port_2: '443',
    ssconf_basic_password_2: encode('demo-password'), ssconf_basic_mode_2: '2',
    ssconf_basic_v2ray_use_json_3: '0', ssconf_basic_v2ray_protocol_3: 'vless',
    ssconf_basic_server_3: 'vless.example.com', ssconf_basic_port_3: '443', ssconf_basic_mode_3: '2',
    ssconf_basic_method_4: 'aes-128-gcm', ssconf_basic_server_4: 'ss.example.com',
    ssconf_basic_port_4: '443', ssconf_basic_mode_4: '2', ss_reboot_check: '0'
  };
  if (kind === 'VLESS') context.db_ss.ssconf_basic_v2ray_use_json_1 = '0';
  else if (kind !== 'SS') context.db_ss.ssconf_basic_trojan_binary_1 = kind;
  E('ss_basic_hy2_global_json').value = '{"bandwidth":{"up":"20 mbps","down":"80 mbps"}}';
  return { context, E };
}

let passed = 0;
function test(name, run) {
  run(); passed++; console.log('PASS ' + name);
}

test('Non-HY2 saves ignore invalid hidden forms and preserve saved JSON and switches', () => {
  for (const kind of ['VLESS', 'Trojan', 'SS']) {
    const { context: c, E } = fixture(kind);
    E('ss_basic_hy2_obfs_type').value = 'salamander';
    E('ss_basic_hy2_obfs_password').value = '';
    E('ss_basic_hy2_cc_mode').value = 'bbr';
    E('ss_basic_hy2_fast_open').value = '0';
    E('ss_basic_hy2_lazy').value = '0';
    const saved = c.db_ss.ss_basic_hy2_global_json;
    c.save();
    assert.equal(c.posts.length, 1, kind);
    assert.equal(c.alerts.length, 0);
    assert.deepEqual(Object.keys(c.posts[0]).filter(key => key.startsWith('ss_basic_hy2_')), []);
    assert.equal(c.db_ss.ss_basic_hy2_global_json, saved);
  }
});

test('Corrupt saved HY2 JSON does not block a VLESS save', () => {
  const { context: c } = fixture('VLESS');
  c.hy2GlobalLoadError = true;
  c.db_ss.ss_basic_hy2_global_json = encode('{broken');
  c.save();
  assert.equal(c.posts.length, 1);
  assert(!Object.hasOwn(c.posts[0], 'ss_basic_hy2_global_json'));
});

test('Invalid HY2 form is rejected without stopping polling or changing status', () => {
  const { context: c, E } = fixture('Hysteria2');
  E('ss_basic_hy2_obfs_type').value = 'salamander';
  c.save();
  assert.equal(c.posts.length, 0);
  assert(c.alerts[0].includes('混淆密码'));
  assert.equal(c.checkss, 7);
  assert.equal(E('ss_state2').innerHTML, '国外连接正常');
});

test('Valid HY2 save normalizes UDP off even without an onchange callback', () => {
  const { context: c, E } = fixture('Trojan');
  E('ss_basic_trojan_binary').value = 'Hysteria2';
  E('ss_basic_udp_sync').value = '3';
  E('ss_basic_udp_sync_game_port').value = 'invalid';
  c.save();
  assert.equal(c.posts.length, 1);
  assert.equal(c.posts[0].ss_basic_udp_sync, '0');
  assert.equal(c.posts[0].ss_basic_trojan_binary, 'Hysteria2');
  assert(Object.hasOwn(c.posts[0], 'ss_basic_hy2_global_json'));
  assert.equal(E('ss_basic_udp_sync').disabled, true);
  assert.equal(c.checkss, 10001);
  assert(E('ss_state2').innerHTML.includes('Waiting'));
});

test('Current protocol selection drives immediate HY2 visibility and UDP exclusion', () => {
  const { context: c, E } = fixture('Trojan');
  E('ss_basic_trojan_binary').value = 'Hysteria2';
  c.verifyFields();
  assert.equal(E('ss_basic_hy2_settings_tr').style.display, '');
  assert.equal(E('ss_basic_udp_sync').disabled, true);
  assert.equal(E('ss_basic_udp_sync').value, '0');
  c.db_ss.ssconf_basic_trojan_binary_1 = 'Hysteria2';
  E('ss_basic_trojan_binary').value = 'Trojan';
  c.verifyFields();
  assert.equal(E('ss_basic_hy2_settings_tr').style.display, 'none');
  assert.equal(E('ss_basic_udp_sync').disabled, false);
  assert.equal(E('ss_basic_udp_sync').value, '2');
});

test('Actual node-switch callbacks update HY2, VLESS and SS forms', () => {
  const { context: c, E } = fixture('Trojan');
  for (const [node, expected] of [['2', true], ['3', false], ['2', true], ['4', false]]) {
    E('ssconf_basic_node').value = node;
    c.ss_node_sel();
    assert.equal(Boolean(c.is_hy2_node()), expected, node);
    assert.equal(E('ss_basic_udp_sync').disabled, expected, node);
    assert.equal(E('ss_basic_hy2_settings_tr').style.display, expected ? '' : 'none', node);
  }
});

test('HY2 conditional rows stay consistent across modes and protocol switches', () => {
  const { context: c, E } = fixture('Hysteria2');
  const visible = id => E(id).style.display !== 'none';
  E('ss_basic_hy2_obfs_type').value = 'gecko';
  c.verifyFields();
  for (const id of ['ss_basic_hy2_settings_tr', 'ss_basic_hy2_obfs_password_span',
    'ss_basic_hy2_gecko_span', 'ss_basic_hy2_cc_mode_tr', 'ss_basic_hy2_bandwidth_span',
    'ss_basic_hy2_bandwidth_down_tr', 'ss_basic_hy2_fast_open_tr', 'ss_basic_hy2_lazy_tr']) {
    assert(visible(id), id);
  }
  assert(!visible('ss_basic_hy2_bbr_profile_span'));
  E('ss_basic_hy2_cc_mode').value = 'bbr';
  E('ss_basic_hy2_obfs_type').value = 'salamander';
  c.updateHy2GlobalForm();
  assert(visible('ss_basic_hy2_bbr_profile_span'));
  assert(visible('ss_basic_hy2_obfs_password_span'));
  for (const id of ['ss_basic_hy2_gecko_span', 'ss_basic_hy2_bandwidth_span', 'ss_basic_hy2_bandwidth_down_tr']) assert(!visible(id), id);
  E('ss_basic_hy2_obfs_type').value = '';
  E('ss_basic_hy2_cc_mode').value = 'reno';
  c.updateHy2GlobalForm();
  assert(!visible('ss_basic_hy2_obfs_password_span'));
  assert(!visible('ss_basic_hy2_bbr_profile_span'));
  E('ss_basic_trojan_binary').value = 'AnyTLS';
  c.verifyFields();
  const rows = [...source.matchAll(/<tr id="(ss_basic_hy2_[^"]+)" class="ss-hy2-row"/g)].map(match => match[1]);
  assert.equal(rows.length, 9);
  for (const id of rows) assert(!visible(id), id);
});

test('A stale hidden HY2 selector cannot classify VLESS, SSR, Naive, koolgame or SS', () => {
  for (const field of ['v2ray_use_json', 'rss_protocol', 'naive_protocol', 'koolgame_udp', 'method']) {
    const { context: c, E } = fixture('SS');
    E('ss_basic_trojan_binary').value = 'Hysteria2';
    c.db_ss['ssconf_basic_' + field + '_1'] = '0';
    assert.equal(Boolean(c.is_hy2_node()), false, field);
  }
});

test('Invalid SSH port rejects save while preserving both connection statuses and polling', () => {
  const { context: c, E } = fixture('Trojan');
  E('ss_basic_ssh_bypass').checked = true;
  E('ss_basic_ssh_port').value = '022';
  c.save();
  assert.equal(c.posts.length, 0);
  assert(c.alerts[0].includes('SSH端口'));
  assert.equal(c.checkss, 7);
  assert.equal(E('ss_state2').innerHTML, '国外连接正常');
  assert.equal(E('ss_state3').innerHTML, '国内连接正常');
});

test('Late Xray JSON validation failure also preserves polling', () => {
  const { context: c, E } = fixture('VLESS');
  E('ss_basic_v2ray_use_json').checked = true;
  E('ss_basic_v2ray_json').value = '{invalid';
  c.save();
  assert.equal(c.posts.length, 0);
  assert.equal(c.checkss, 7);
  assert.equal(E('ss_state2').innerHTML, '国外连接正常');
});

test('Retired identity variants reject enabled saves before status, polling or requests change', () => {
  for (const legacy of [{ssconf_basic_koolgame_udp_1:'0'}, {ssconf_basic_koolgame_udp_1:'1'},
    {ssconf_basic_type_1:'2'}, {ss_basic_type:'2'}]) {
    const {context:c, E} = fixture('SS');
    Object.assign(c.db_ss, legacy);
    c.verifyFields();
    assert.equal(E('ss_basic_save').disabled, true);
    assert.equal(E('ss_basic_retired_node_note').style.display, '');
    assert.equal(c.is_ss_node(), false);
    const requestCount = c.requests.length;
    c.save();
    assert.equal(c.posts.length, 0);
    assert.equal(c.requests.length, requestCount);
    assert.equal(c.checkss, 7);
    assert.equal(E('ss_state2').innerHTML, '国外连接正常');
    assert(c.alerts[0].includes('已退役'));
  }
});

test('Direct edit, apply and obsolete add calls cannot bypass retired-node guards', () => {
  const {context:c, E} = fixture('SS');
  c.db_ss.ssconf_basic_type_9 = '2';
  const nodeCount = c.node_global_max;
  c.apply_this_ss_node({id:'apply_ss_node_9'});
  c.edit_conf_table({id:'dd_node_9'});
  c.myid = '9';
  c.edit_ss_node_conf('shadowsocks');
  c.myid = '1';
  c.edit_ss_node_conf('gameV2');
  c.add_ss_node_conf('gameV2');
  c.tabclickhandler(2);
  assert.equal(c.alerts.length, 6);
  assert.equal(c.posts.length + c.requests.length + c.timers.length, 0);
  assert.equal(c.node_global_max, nodeCount);
  assert.equal(E('ssconf_basic_node').value, '1');
});

test('Switching from the current retired node to a normal node restores saving', () => {
  const {context:c, E} = fixture('SS');
  c.db_ss.ss_basic_type = '2';
  E('ssconf_basic_node').value = '4';
  c.ss_node_sel();
  assert.equal(E('ss_basic_save').disabled, false);
  assert.equal(E('ss_basic_retired_node_note').style.display, 'none');
  c.save();
  assert.equal(c.posts.length, 1);
  assert.equal(c.posts[0].ss_basic_type, '0');
  assert.equal(c.posts[0].ssconf_basic_node, '4');
});

test('The current retired node can be turned off without validating or rewriting its old form', () => {
  const {context:c, E} = fixture('SS');
  c.db_ss.ss_basic_type = '2';
  E('ss_basic_enable').checked = false;
  E('ss_basic_ssh_bypass').checked = true;
  E('ss_basic_ssh_port').value = 'invalid';
  c.verifyFields();
  assert.equal(E('ss_basic_save').disabled, false);
  c.save();
  assert.equal(c.alerts.length, 0);
  assert.equal(c.posts.length, 1);
  assert.equal(c.posts[0].ss_basic_enable, '0');
  assert.equal(c.posts[0].SystemCmd, 'ss_config.sh');
  assert.deepEqual(Object.keys(c.posts[0]).filter(key => key.startsWith('ss')), ['ss_basic_enable']);
});

test('Deleting a current retired node removes all identity and legacy load-balance keys without restarting', () => {
  const {context:c} = fixture('SS');
  c.db_ss.ss_basic_type = '2';
  c.remove_conf_table({id:'td_node_1'});
  assert.equal(c.requests.length, 1);
  const request=c.requests[0], data=Object.fromEntries(new URLSearchParams(request.data));
  assert(request.url.includes('use_rm=1'));
  for(const key of ['koolgame_udp','type','use_lb','lbmode','weight','group']) assert.equal(data['ssconf_basic_'+key+'_1'],'');
  assert(!Object.hasOwn(data,'SystemCmd'));
  assert.equal(c.posts.length,0);
});

test('Supported SS and Trojan editor saves still submit their real updated values', () => {
  for(const [kind,flag,type] of [['SS','shadowsocks','0'],['Trojan','trojan','4']]) {
    const {context:c,E}=fixture(kind); c.myid='1';
    E('ss_node_table_name').value='Demo edited';
    E('ss_node_table_server').value='edited.example.com';
    E('ss_node_table_port').value='8443';
    c.edit_ss_node_conf(flag);
    const writes=c.requests.filter(request=>request.url.startsWith('/applydb.cgi'));
    assert.equal(writes.length,1);
    const data=Object.fromEntries(new URLSearchParams(writes[0].data));
    assert.equal(data.ssconf_basic_type_1,type);
    assert.equal(data.ssconf_basic_name_1,'Demo edited');
    assert.equal(data.ssconf_basic_port_1,'8443');
    assert.equal(c.alerts.length,0);
  }
});

test('Subscription groups remain available while unused load-balancer fields are no longer loaded', () => {
  const {context:c}=fixture('SS');
  Object.assign(c.db_ss, {ssconf_basic_name_1:'Demo subscription', ssconf_basic_mode_1:'2',
    ssconf_basic_group_1:'Demo provider', ssconf_basic_use_lb_1:'1',
    ssconf_basic_lbmode_1:'rr', ssconf_basic_weight_1:'10'});
  const node=c.getAllConfigs()['1'];
  assert.equal(node.group,'Demo provider');
  for(const key of ['use_lb','lbmode','weight']) assert(!Object.hasOwn(node,key),key);
});

console.log(JSON.stringify({ completeSaveRegressions: passed }));
