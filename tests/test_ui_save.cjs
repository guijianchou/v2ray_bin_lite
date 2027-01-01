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
  for (const match of source.matchAll(/<input\b[^>]*>/gi)) {
    const id = /\bid="([^"]+)"/.exec(match[0]);
    if (id && /\btype="checkbox"/i.test(match[0])) E(id[1]).attrs.type = 'checkbox';
  }
  const context = {
    E, db_ss: {}, console: { log() {} }, Number, Date, JSON,
    Base64: { encode, decode: text => Buffer.from(String(text || ''), 'base64').toString('utf8') },
    alert(message) { context.alerts.push(message); },
    confirm() { return true; },
    alerts: [], posts: [], requests: [],
    showhide(id, shown) { E(id).style.display = shown ? '' : 'none'; },
    timers: [], setTimeout(callback) { context.timers.push(callback); }, clearTimeout() {}, showSSLoadingBar() {},
    do_js_beautify: text => text, pack_js: text => text,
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
      fadeIn() { E(id).style.display = ''; return this; },
      text(value) { E(id).innerHTML = value; return this; },
      prop(key, value) { E(id)[key] = value; return this; },
      addClass() { return this; }, removeClass() { return this; },
      find() { return this; }, remove() { return this; }, end() { return this; }, append() { return this; }, after() { return this; },
      css() { return this; }
    };
    return wrapper;
  }
  $.trim = text => String(text).trim();
  $.ajax = request => context.requests.push(request);
  $.param = data => new URLSearchParams(data).toString();
  $.globalEval = script => vm.runInContext(script, context);
  context.$ = $;
  vm.createContext(context);
  vm.runInContext(scripts, context);
  // Capture the request at the boundary after every production save validation.
  context.actualPushData = context.push_data;
  context.push_data = post => context.posts.push(context.configurationDelta(post));
  context.node_global_max = 4;
  context.checkss = 7;
  E('ss_state2').innerHTML = '国外连接正常';
  E('ss_state3').innerHTML = '国内连接正常';
  const values = {
    ssconf_basic_node: '1', ss_basic_mode: '2', ss_basic_server: 'example.com',
    ss_basic_port: '443', ss_basic_password: 'demo-password', ss_basic_method: 'aes-128-gcm',
    ss_basic_v2ray_uuid: '11111111-1111-4111-8111-111111111111',
    ss_basic_v2ray_network_tlshost: 'www.example.com',
    ss_basic_trojan_sni: 'www.example.com',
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
    ssconf_basic_trojan_sni_2: 'hy2.example.com',
    ssconf_basic_server_2: 'hy2.example.com', ssconf_basic_port_2: '443',
    ssconf_basic_password_2: encode('demo-password'), ssconf_basic_mode_2: '2',
    ssconf_basic_v2ray_use_json_3: '0', ssconf_basic_v2ray_protocol_3: 'vless',
    ssconf_basic_v2ray_uuid_3: '33333333-3333-4333-8333-333333333333',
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

test('Adjacent duplicate apply requests coalesce and a failed request can be retried', () => {
  const {context:c,E}=fixture('Trojan');
  c.push_data=c.actualPushData;c.showSSLoadingBar=()=>{};
  const writes=()=>c.requests.filter(r=>r.url==='/applydb.cgi?p=ss');
  c.save();c.save();
  assert.equal(writes().length,1);
  writes()[0].error({status:500});
  assert.equal(writes().length,1);
  c.save();assert.equal(writes().length,2);
  E('ss_basic_server').value='second.example.com';
  c.save();c.save();
  writes()[1].success('ok');assert.equal(writes().length,3);
  assert.equal(new URLSearchParams(writes()[2].data).get('ss_basic_server'),'second.example.com');
  writes()[2].success('ok');assert.equal(writes().length,3);
});

test('A different queued command separates matching applies, including stop requests', () => {
  const {context:c}=fixture();
  c.push_data=c.actualPushData;c.showSSLoadingBar=()=>{};
  const writes=()=>c.requests.filter(r=>r.url==='/applydb.cgi?p=ss');
  c.submit_ss_configuration({ss_basic_enable:'0'});c.submit_ss_configuration({ss_basic_enable:'0'});
  c.push_data({SystemCmd:'ss_v2ray_xray.sh',ss_binary_update:'2'});
  c.submit_ss_configuration({ss_basic_enable:'0'});
  writes()[0].success('ok');assert.equal(new URLSearchParams(writes()[1].data).get('SystemCmd'),'ss_v2ray_xray.sh');
  writes()[1].success('ok');assert.equal(new URLSearchParams(writes()[2].data).get('SystemCmd'),'ss_config.sh');
  writes()[2].success('ok');assert.equal(writes().length,3);
});

test('Pending main saves serialize and reverting to the original value remains an explicit write', () => {
  const {context:c,E}=fixture('Trojan');
  c.push_data=c.actualPushData;c.showSSLoadingBar=()=>{};
  c.db_ss.ss_basic_server='original.example.com';c.db_ss.ssconf_basic_server_1='original.example.com';
  E('ss_basic_server').value='first.example.com';c.save();
  E('ss_basic_server').value='original.example.com';c.save();
  assert.equal(c.requests.length,1);
  c.requests[0].success('ok');
  const writes=c.requests.filter(r=>r.url==='/applydb.cgi?p=ss');assert.equal(writes.length,2);
  const next=Object.fromEntries(new URLSearchParams(writes[1].data));
  assert.equal(next.ss_basic_server,'original.example.com');
  assert.equal(next.ssconf_basic_server_1,'original.example.com');
  writes[1].success('ok');assert.equal(c.db_ss.ss_basic_server,'original.example.com');
});

test('A failed save releases the queue without advancing the confirmed cache or form baseline', () => {
  const {context:c,E}=fixture('Trojan');c.push_data=c.actualPushData;c.showSSLoadingBar=()=>{};
  c.db_ss.ss_basic_server='old.example.com';const baseline=c.mainNodeBaseline;
  E('ss_basic_server').value='first.example.com';c.save();
  E('ss_basic_server').value='second.example.com';c.save();
  c.requests[0].error({status:500});
  assert.equal(c.requests.length,2);assert.equal(c.db_ss.ss_basic_server,'old.example.com');
  assert.equal(c.mainNodeBaseline,baseline);assert(c.alerts[0].includes('失败'));
  c.requests[1].success('ok');assert.equal(c.db_ss.ss_basic_server,'second.example.com');
});

test('Late editor A acknowledgement cannot clear a newly opened editor B', () => {
  const {context:c,E}=fixture('Trojan');
  c.edit_conf_table({id:'dd_node_2'});E('ss_node_table_server').value='saved-A.example.com';c.edit_ss_node_conf('trojan');
  const write=c.requests.find(r=>r.url==='/applydb.cgi?p=ssconf_basic');assert(write);c.db_ss.ssconf_basic_name_3='B';c.edit_conf_table({id:'dd_node_3'});
  E('ss_node_table_server').value='unsaved-B.example.com';E('ss_node_table_name').value='B draft';
  write.success('ok');
  assert.equal(E('ss_node_table_server').value,'unsaved-B.example.com');assert.equal(E('ss_node_table_name').value,'B draft');
  assert.equal(c.db_ss.ssconf_basic_server_2,'saved-A.example.com');
});

test('Node writes share the main-save queue and stale list reads cannot overwrite newer acknowledgements', () => {
  const {context:c,E}=fixture('Trojan');c.push_data=c.actualPushData;c.showSSLoadingBar=()=>{};
  E('ss_basic_server').value='main.example.com';c.save();
  c.edit_conf_table({id:'dd_node_2'});E('ss_node_table_server').value='node.example.com';c.edit_ss_node_conf('trojan');
  assert.equal(c.requests.filter(r=>r.url.includes('/applydb.cgi')).length,1);c.requests.find(r=>r.url==='/applydb.cgi?p=ss').success('ok');
  const nodeWrite=c.requests.find(r=>r.url==='/applydb.cgi?p=ssconf_basic');assert(nodeWrite);
  c.updateSs_node_listView();const stale=c.requests[c.requests.length-1];
  nodeWrite.success('ok');
  E('ss_basic_server').value='new.example.com';c.save();const latest=c.requests.filter(r=>r.url==='/applydb.cgi?p=ss').pop();latest.success('ok');
  stale.success('db_ss = {ss_basic_server:"stale.example.com"};');
  assert.equal(c.db_ss.ss_basic_server,'new.example.com');
});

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
  c.hy2FormState('ss_basic_').loadError = true;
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
  assert(Object.hasOwn(c.posts[0], 'ssconf_basic_hy2_json_1'));
  assert(!Object.keys(c.posts[0]).some(key => key.startsWith('ss_basic_hy2_')));
  assert.equal(E('ss_basic_udp_sync').disabled, true);
  assert.equal(c.checkss, 10001);
  assert(E('ss_state2').innerHTML.includes('正在应用'));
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
    if (flag === 'trojan') E('ss_node_table_trojan_sni').value='edited.example.com';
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


function installHy2Pair(c) {
  Object.assign(c.db_ss, {
    ssconf_basic_name_1: 'HY2 A', ssconf_basic_trojan_binary_1: 'Hysteria2',
    ssconf_basic_trojan_sni_1: 'a.example.com', ssconf_basic_trojan_sni_2: 'b.example.com',
    ssconf_basic_server_1: 'a.example.com', ssconf_basic_port_1: '443',
    ssconf_basic_password_1: encode('auth-A'), ssconf_basic_mode_1: '2',
    ssconf_basic_hy2_json_1: encode(JSON.stringify({obfs:{type:'gecko',gecko:{password:'secret-A',minPacketSize:600,maxPacketSize:1100}},bandwidth:{up:'15 mbps',down:'60 mbps'}})),
    ssconf_basic_hy2_cc_mode_1: 'brutal', ssconf_basic_hy2_fast_open_1: '1', ssconf_basic_hy2_lazy_1: '0',
    ssconf_basic_hy2_json_2: encode(JSON.stringify({obfs:{type:'salamander',salamander:{password:'secret-B'}},congestion:{type:'bbr',bbrProfile:'aggressive'}})),
    ssconf_basic_hy2_cc_mode_2: 'bbr', ssconf_basic_hy2_fast_open_2: '0', ssconf_basic_hy2_lazy_2: '1'
  });
}
function postedJson(post, node) { return JSON.parse(Buffer.from(post['ssconf_basic_hy2_json_'+node], 'base64').toString('utf8')); }

test('HY2 A/B selection loads each complete node form, including disabled switches and one-sided bandwidth', () => {
  const {context:c,E}=fixture('Hysteria2'); installHy2Pair(c);
  for(const [node,obfs,password,mode,fast,lazy] of [['1','gecko','secret-A','brutal','1','0'],['2','salamander','secret-B','bbr','0','1'],['1','gecko','secret-A','brutal','1','0']]) {
    E('ssconf_basic_node').value=node; c.ss_node_sel();
    assert.equal(E('ss_basic_hy2_obfs_type').value,obfs);
    assert.equal(E('ss_basic_hy2_obfs_password').value,password);
    assert.equal(E('ss_basic_hy2_cc_mode').value,mode);
    assert.equal(E('ss_basic_hy2_fast_open').value,fast);
    assert.equal(E('ss_basic_hy2_lazy').value,lazy);
    assert.equal(E('ss_basic_hy2_gecko_min').value,node==='1'?600:'');
    assert.equal(E('ss_basic_hy2_bbr_profile').value,node==='2'?'aggressive':'standard');
  }
  E('ss_basic_hy2_bandwidth_up_value').value='17'; E('ss_basic_hy2_bandwidth_down_value').value='';
  c.save(); assert.equal(c.posts.length,1);
  const post=c.posts[0]; assert.deepEqual(postedJson(post,1).bandwidth,{up:'17 mbps'});
  assert(!Object.keys(post).some(key=>key.startsWith('ss_basic_hy2_') || /hy2_.*_2$/.test(key)));
  c.cacheSavedNodeSettings(post);
  E('ssconf_basic_node').value='2';c.ss_node_sel(); E('ssconf_basic_node').value='1';c.ss_node_sel();
  assert.equal(E('ss_basic_hy2_bandwidth_up_value').value,'17');assert.equal(E('ss_basic_hy2_bandwidth_down_value').value,'');
});

test('Clearing obfs and selecting BBR standard saves explicit empty JSON and both switches zero', () => {
  const {context:c,E}=fixture('Hysteria2'); installHy2Pair(c); c.db_ss.ssconf_basic_hy2_lazy_1='1'; c.ss_node_sel();
  E('ss_basic_hy2_obfs_type').value='';E('ss_basic_hy2_cc_mode').value='bbr';E('ss_basic_hy2_bbr_profile').value='standard';
  E('ss_basic_hy2_fast_open').value='0';E('ss_basic_hy2_lazy').value='0'; c.save();
  const post=c.posts[0];assert.equal(post.ssconf_basic_hy2_json_1,'e30=');
  assert.equal(post.ssconf_basic_hy2_cc_mode_1,'bbr');assert.equal(post.ssconf_basic_hy2_fast_open_1,'0');assert.equal(post.ssconf_basic_hy2_lazy_1,'0');
  c.cacheSavedNodeSettings(post);c.loadHy2NodeForm('1');
  assert.equal(E('ss_basic_hy2_obfs_type').value,'');assert.equal(E('ss_basic_hy2_obfs_password').value,'');
  assert.equal(E('ss_basic_hy2_gecko_min').value,'');assert.equal(E('ss_basic_hy2_cc_mode').value,'bbr');
  assert.equal(E('ss_basic_hy2_fast_open').value,'0');assert.equal(E('ss_basic_hy2_lazy').value,'0');
});

test('Switching away from corrupt HY2 clears parse state and old form values', () => {
  const {context:c,E}=fixture('Hysteria2');installHy2Pair(c);c.db_ss.ssconf_basic_hy2_json_1=encode('{broken');
  c.ss_node_sel();assert(c.hy2FormState('ss_basic_').loadError);c.save();assert.equal(c.posts.length,0);
  E('ssconf_basic_node').value='2';c.ss_node_sel();assert.equal(c.hy2FormState('ss_basic_').loadError,false);
  c.save();assert.equal(c.posts.length,1);
  assert.equal(E('ss_basic_hy2_gecko_min').value,'');assert.equal(E('ss_basic_hy2_obfs_password').value,'secret-B');
});

test('Any independent HY2 field prevents legacy fallback while old nodes can preview shared values', () => {
  const {context:c,E}=fixture('Hysteria2');
  c.loadHy2NodeForm('1');assert.equal(E('ss_basic_hy2_bandwidth_up_value').value,'20');
  c.db_ss.ssconf_basic_hy2_fast_open_1='0';c.loadHy2NodeForm('1');
  assert.equal(E('ss_basic_hy2_fast_open').value,'0');assert.equal(E('ss_basic_hy2_bandwidth_up_value').value,'100');
  c.db_ss.ssconf_basic_hy2_json_1='e30=';c.loadHy2NodeForm('1');assert.equal(E('ss_basic_hy2_cc_mode').value,'bbr');
  c.db_ss.ssconf_basic_hy2_json_1='';c.loadHy2NodeForm('1');assert.equal(E('ss_basic_hy2_bandwidth_up_value').value,'100');
  c.loadHy2NodeForm('', 'ss_node_table_');assert.equal(E('ss_node_table_hy2_bandwidth_up_value').value,'100');
});

test('HY2 dialog edit preserves all unsaved main fields and writes only its own node settings', () => {
  const {context:c,E}=fixture('Hysteria2');installHy2Pair(c);c.ss_node_sel();
  E('ss_basic_hy2_obfs_password').value='main-unsaved';E('ss_basic_hy2_bandwidth_up_value').value='33';
  c.edit_conf_table({id:'dd_node_2'});
  assert.equal(E('ss_node_table_hy2_obfs_password').value,'secret-B');assert.equal(E('ss_node_table_hy2_fast_open').value,'0');
  assert.equal(E('ss_basic_hy2_obfs_password').value,'main-unsaved');assert.equal(E('ss_basic_hy2_bandwidth_up_value').value,'33');
  E('ss_node_table_hy2_obfs_type').value='gecko';E('ss_node_table_hy2_obfs_password').value='dialog-secret';
  E('ss_node_table_hy2_gecko_min').value='550';E('ss_node_table_hy2_gecko_max').value='1150';
  E('ss_node_table_hy2_cc_mode').value='reno';E('ss_node_table_hy2_lazy').value='0';
  c.edit_ss_node_conf('trojan');const writes=c.requests.filter(r=>r.url==='/applydb.cgi?p=ssconf_basic');assert.equal(writes.length,1);
  const post=Object.fromEntries(new URLSearchParams(writes[0].data));
  assert.deepEqual(postedJson(post,2),{obfs:{type:'gecko',gecko:{password:'dialog-secret',minPacketSize:550,maxPacketSize:1150}},congestion:{type:'reno'}});
  assert.equal(post.ssconf_basic_hy2_fast_open_2,'0');assert.equal(post.ssconf_basic_hy2_lazy_2,'0');
  assert(!Object.keys(post).some(key=>key.startsWith('ss_basic_hy2_') || /hy2_.*_1$/.test(key)));
  assert.equal(E('ss_basic_hy2_obfs_password').value,'main-unsaved');assert.equal(E('ss_basic_hy2_bandwidth_up_value').value,'33');
});

test('New HY2 dialog starts with per-node defaults and saves all four fields', () => {
  const {context:c,E}=fixture('Hysteria2');installHy2Pair(c);c.edit_conf_table({id:'dd_node_2'});c.Add_profile();c.tabclickhandler(4);c.trojan_change_off('Hysteria2');
  assert.equal(E('ss_node_table_hy2_obfs_type').value,'');assert.equal(E('ss_node_table_hy2_obfs_password').value,'');
  assert.equal(E('ss_node_table_hy2_bbr_profile').value,'standard');assert.equal(E('ss_node_table_hy2_cc_mode').value,'brutal');
  assert.equal(E('ss_node_table_hy2_bandwidth_up_value').value,'100');assert.equal(E('ss_node_table_hy2_bandwidth_down_value').value,'200');
  E('ss_node_table_name').value='New HY2';E('ss_node_table_server').value='new.example.com';E('ss_node_table_port').value='443';E('ss_node_table_password').value='new-auth';E('ss_node_table_trojan_sni').value='new.example.com';
  c.add_ss_node_conf('trojan');const writes=c.requests.filter(r=>r.url==='/applydb.cgi?p=ssconf_basic');assert.equal(writes.length,1);
  const post=Object.fromEntries(new URLSearchParams(writes[0].data));assert.deepEqual(postedJson(post,5),{bandwidth:{up:'100 mbps',down:'200 mbps'}});
  assert.equal(post.ssconf_basic_hy2_cc_mode_5,'brutal');assert.equal(post.ssconf_basic_hy2_fast_open_5,'1');assert.equal(post.ssconf_basic_hy2_lazy_5,'1');
});

test('Invalid new HY2 dialog rejects before consuming a node ID or posting', () => {
  const {context:c,E}=fixture('Hysteria2');c.Add_profile();c.tabclickhandler(4);c.trojan_change_off('Hysteria2');
  const count=c.node_global_max,requests=c.requests.length;c.add_ss_node_conf('trojan');assert.equal(c.node_global_max,count);assert.equal(c.requests.length,requests);
  assert(c.alerts[0].includes('服务器地址和认证密码'));
});

test('Unsaved protocol changes preserve HY2 fields, saved conversion and deletion clear node keys', () => {
  const {context:c,E}=fixture('Hysteria2');installHy2Pair(c);c.ss_node_sel();
  E('ss_basic_hy2_obfs_password').value='keep-unsaved';E('ss_basic_trojan_binary').value='Trojan';c.verifyFields();
  E('ss_basic_trojan_binary').value='Hysteria2';c.verifyFields();assert.equal(E('ss_basic_hy2_obfs_password').value,'keep-unsaved');
  E('ss_basic_trojan_binary').value='Trojan';c.save();
  for(const field of c.HY2_NODE_FIELDS) assert.equal(c.posts[0]['ssconf_basic_'+field+'_1'],'');
  assert(!Object.keys(c.posts[0]).some(key=>/hy2_.*_2$/.test(key)));
  c.edit_conf_table({id:'dd_node_2'});c.trojan_change_off('Trojan');c.edit_ss_node_conf('trojan');
  let post=Object.fromEntries(new URLSearchParams(c.requests.find(r=>r.url==='/applydb.cgi?p=ssconf_basic').data));
  for(const field of c.HY2_NODE_FIELDS) assert.equal(post['ssconf_basic_'+field+'_2'],'');
  c.requests.filter(r=>r.url==='/applydb.cgi?p=ssconf_basic').pop().success('ok');c.remove_conf_table({id:'td_node_2'});post=Object.fromEntries(new URLSearchParams(c.requests.find(r=>r.url.includes('use_rm=1')).data));
  for(const field of c.HY2_NODE_FIELDS) assert.equal(post['ssconf_basic_'+field+'_2'],'');
});

test('Node list exposes per-node HY2 settings without creating a legacy index-zero list entry', () => {
  const {context:c}=fixture('Hysteria2');installHy2Pair(c);
  c.db_ss.ssconf_basic_hy2_json_0='e30=';c.db_ss.ssconf_basic_name_0='Legacy snapshot';
  const confs=c.getAllConfigs();assert(!Object.hasOwn(confs,'0'));
  for(const field of c.HY2_NODE_FIELDS)assert.equal(confs['2'][field],c.db_ss['ssconf_basic_'+field+'_2']);
});

test('Applying a HY2 node from its list submits the selected settings during the click', () => {
  const {context:c,E}=fixture('Hysteria2');installHy2Pair(c);c.ss_node_sel();
  E('ss_basic_hy2_obfs_password').value='wrong-node-A';c.apply_this_ss_node({id:'apply_ss_node_2'});
  assert.equal(E('ssconf_basic_node').value,'2');assert.equal(E('ss_basic_hy2_obfs_password').value,'secret-B');
  assert.equal(c.posts.length,1);
  assert.equal(c.posts[0].ssconf_basic_node,'2');
  assert(!c.timers.includes('save();'));
});


test('Real main save success deletes cleared protocol markers and permits repeated HY2 saves and switching', () => {
  const {context:c,E}=fixture('Hysteria2');installHy2Pair(c);c.ss_node_sel();
  c.push_data=c.actualPushData;c.showSSLoadingBar=()=>{};
  E('ss_basic_hy2_bandwidth_up_value').value='29';c.save();
  let requests=c.requests.filter(r=>r.url==='/applydb.cgi?p=ss');assert.equal(requests.length,1);
  requests[0].success('ok');assert.equal(c.is_hy2_node(),true);
  for(const field of ['rss_protocol','koolgame_udp','naive_protocol','v2ray_use_json'])assert(!Object.hasOwn(c.db_ss,'ssconf_basic_'+field+'_1'),field);
  E('ss_basic_hy2_bandwidth_up_value').value='31';c.save();
  requests=c.requests.filter(r=>r.url==='/applydb.cgi?p=ss');assert.equal(requests.length,2);requests[1].success('ok');
  assert.equal(postedJson(Object.fromEntries(new URLSearchParams(requests[1].data)),1).bandwidth.up,'31 mbps');
  E('ssconf_basic_node').value='2';c.ss_node_sel();E('ssconf_basic_node').value='1';c.ss_node_sel();
  assert.equal(c.is_hy2_node(),true);assert.equal(E('ss_basic_hy2_bandwidth_up_value').value,'31');
  E('ss_basic_trojan_binary').value='Trojan';c.save();requests=c.requests.filter(r=>r.url==='/applydb.cgi?p=ss');requests[2].success('ok');
  for(const field of c.HY2_NODE_FIELDS)assert(!Object.hasOwn(c.db_ss,'ssconf_basic_'+field+'_1'));
});

test('Explicit non-HY2 type does not inherit legacy shared settings through a stale protocol field', () => {
  const {context:c,E}=fixture('Hysteria2');c.db_ss.ssconf_basic_type_1='3';c.loadHy2NodeForm('1');
  assert.equal(E('ss_basic_hy2_bandwidth_up_value').value,'100');
  c.db_ss.ssconf_basic_type_1='4';c.loadHy2NodeForm('1');assert.equal(E('ss_basic_hy2_bandwidth_up_value').value,'20');
});

test('Legacy current HY2 without a valid selected node uses index zero without creating a list name', () => {
  const {context:c,E}=fixture('Hysteria2');c.db_ss.ss_basic_type='4';c.db_ss.ss_basic_trojan_binary='Hysteria2';c.db_ss.ssconf_basic_node='0';E('ssconf_basic_node').value='';
  c.loadHy2GlobalForm();assert.equal(E('ss_basic_hy2_bandwidth_up_value').value,'20');c.save();
  assert.equal(c.posts.length,1);assert.equal(c.posts[0].ssconf_basic_node || c.db_ss.ssconf_basic_node,'0');assert.equal(c.posts[0].ssconf_basic_type_0,'4');
  assert.equal(postedJson(c.posts[0],0).bandwidth.up,'20 mbps');assert(!Object.hasOwn(c.posts[0],'ssconf_basic_name_0'));
});


test('Confirmed dialog save and list refresh keep the current main form draft', () => {
  const {context:c,E}=fixture('Hysteria2');installHy2Pair(c);c.ss_node_sel();
  E('ss_basic_hy2_obfs_password').value='draft-secret';E('ss_basic_hy2_bandwidth_up_value').value='47';E('ss_basic_server').value='draft.example.com';
  c.edit_conf_table({id:'dd_node_2'});E('ss_node_table_hy2_cc_mode').value='reno';c.edit_ss_node_conf('trojan');
  const write=c.requests.find(r=>r.url==='/applydb.cgi?p=ssconf_basic');write.success('ok');
  const read=c.requests.filter(r=>r.url==='/dbconf?p=ss').pop();assert(read);
  read.success('db_ss = '+JSON.stringify(c.db_ss)+';');
  assert.equal(E('ssconf_basic_node').value,'1');assert.equal(E('ss_basic_hy2_obfs_password').value,'draft-secret');
  assert.equal(E('ss_basic_hy2_bandwidth_up_value').value,'47');assert.equal(E('ss_basic_server').value,'draft.example.com');
  assert.equal(c.db_ss.ssconf_basic_hy2_cc_mode_2,'reno');
});


function finishDialogSave(c) {
  const write=c.requests.filter(r=>r.url==='/applydb.cgi?p=ssconf_basic').pop();assert(write);write.success('ok');
  const read=c.requests.filter(r=>r.url==='/dbconf?p=ss').pop();assert(read);read.success('db_ss = '+JSON.stringify(c.db_ss)+';');
}

test('Editing the current node updates clean main fields and the next main save cannot roll them back', () => {
  const {context:c,E}=fixture('Hysteria2');installHy2Pair(c);c.ss_node_sel();
  c.edit_conf_table({id:'dd_node_1'});E('ss_node_table_hy2_bandwidth_up_value').value='99';E('ss_node_table_hy2_fast_open').value='0';
  E('ss_node_table_server').value='changed.example.com';c.edit_ss_node_conf('trojan');finishDialogSave(c);
  assert.equal(E('ss_basic_hy2_bandwidth_up_value').value,'99');assert.equal(E('ss_basic_hy2_fast_open').value,'0');
  assert.equal(E('ss_basic_server').value,'changed.example.com');
  c.save();const post=c.posts[0];
  assert(!Object.hasOwn(post,'ssconf_basic_hy2_json_1'));assert(!Object.hasOwn(post,'ssconf_basic_hy2_fast_open_1'));
  assert(!Object.hasOwn(post,'ssconf_basic_server_1'));
});

test('Same-node dialog save preserves dirty main fields while merging untouched HY2 and endpoint fields', () => {
  const {context:c,E}=fixture('Hysteria2');installHy2Pair(c);c.ss_node_sel();
  E('ss_basic_hy2_bandwidth_up_value').value='47';E('ss_basic_trojan_sni').value='draft-sni.example.com';
  c.edit_conf_table({id:'dd_node_1'});E('ss_node_table_hy2_bandwidth_up_value').value='99';E('ss_node_table_hy2_bandwidth_down_value').value='88';
  E('ss_node_table_hy2_fast_open').value='0';E('ss_node_table_trojan_sni').value='dialog-sni.example.com';E('ss_node_table_server').value='saved.example.com';
  c.edit_ss_node_conf('trojan');finishDialogSave(c);
  assert.equal(E('ss_basic_hy2_bandwidth_up_value').value,'47');assert.equal(E('ss_basic_trojan_sni').value,'draft-sni.example.com');
  assert.equal(E('ss_basic_hy2_bandwidth_down_value').value,'88');assert.equal(E('ss_basic_hy2_fast_open').value,'0');assert.equal(E('ss_basic_server').value,'saved.example.com');
  c.save();assert.deepEqual(postedJson(c.posts[0],1).bandwidth,{up:'47 mbps',down:'88 mbps'});
  assert.equal(c.posts[0].ssconf_basic_trojan_sni_1,'draft-sni.example.com');assert(!Object.hasOwn(c.posts[0],'ssconf_basic_hy2_fast_open_1'));
});

test('Confirmed main saves advance the baseline without absorbing edits typed during the pending request', () => {
  const {context:c,E}=fixture('Hysteria2');installHy2Pair(c);c.ss_node_sel();c.push_data=c.actualPushData;c.showSSLoadingBar=()=>{};
  E('ss_basic_hy2_bandwidth_up_value').value='40';c.save();const save=c.requests.filter(r=>r.url==='/applydb.cgi?p=ss').pop();
  E('ss_basic_hy2_bandwidth_down_value').value='77';save.success('ok');
  c.edit_conf_table({id:'dd_node_1'});E('ss_node_table_hy2_bandwidth_up_value').value='55';E('ss_node_table_hy2_bandwidth_down_value').value='90';
  c.edit_ss_node_conf('trojan');finishDialogSave(c);
  assert.equal(E('ss_basic_hy2_bandwidth_up_value').value,'55');assert.equal(E('ss_basic_hy2_bandwidth_down_value').value,'77');
});

test('Full initialization preserves legacy index-zero endpoints and HY2 settings alongside ordinary nodes', () => {
  const {context:c,E}=fixture('Hysteria2');installHy2Pair(c);
  Object.assign(c.db_ss,{ssconf_basic_node:'0',ss_basic_type:'4',ss_basic_trojan_binary:'Hysteria2',ss_basic_server:'old.example.com',ss_basic_port:'8443',ss_basic_password:encode('old-auth'),ss_basic_trojan_sni:'old.example.com',ssconf_basic_hy2_json_0:encode('{"bandwidth":{"up":"7 mbps","down":"11 mbps"}}'),ssconf_basic_hy2_cc_mode_0:'brutal',ssconf_basic_hy2_fast_open_0:'0',ssconf_basic_hy2_lazy_0:'0'});
  for(const name of ['mount_node_dialog','show_menu','update_ssh_bypass_form','toggle_func','version_show','hook_event','detect','refresh_udp_runtime'])c[name]=()=>{};
  c.menu_hook=()=>{};c.init();
  assert.equal(E('ssconf_basic_node').value,'0');assert.equal(E('ss_basic_trojan_binary').value,'Hysteria2');assert.equal(c.is_hy2_node(),true);
  assert.equal(E('ss_basic_server').value,'old.example.com');assert.equal(E('ss_basic_port').value,'8443');assert.equal(E('ss_basic_password').value,'old-auth');
  assert.equal(E('ss_basic_hy2_bandwidth_up_value').value,'7');assert.equal(E('ss_basic_hy2_fast_open').value,'0');
  assert.equal(E('trojan_binary_basic_tr').style.display,'');assert.equal(E('trojan_sni_basic_tr').style.display,'');assert.equal(E('ss_v2ray_plugin').style.display,'none');assert.equal(c.is_ss_node(),false);
  assert(!Object.hasOwn(c.getAllConfigs(),'0'));
  E('ssconf_basic_node').value='2';c.ss_node_sel();E('ssconf_basic_node').value='0';c.ss_node_sel();
  assert.equal(E('ss_basic_server').value,'old.example.com');assert.equal(E('ss_basic_hy2_bandwidth_up_value').value,'7');
  c.save();assert.equal(c.posts.length,1);assert(!Object.hasOwn(c.posts[0],'ssconf_basic_name_0'));
});

test('Invalid zero selection cannot manufacture a normal node and a real legacy snapshot caches updated endpoints', () => {
  const {context:c,E}=fixture('Trojan');E('ssconf_basic_node').value='0';c.save();assert.equal(c.posts.length,0);
  Object.assign(c.db_ss,{ssconf_basic_node:'0',ss_basic_type:'4',ss_basic_trojan_binary:'Hysteria2',ss_basic_server:'old.example.com',ss_basic_password:encode('auth'),ss_basic_port:'443',ss_basic_trojan_sni:'old.example.com'});
  c.loadAllConfigs();E('ss_basic_server').value='new.example.com';c.push_data=c.actualPushData;c.showSSLoadingBar=()=>{};c.save();
  const save=c.requests.filter(r=>r.url==='/applydb.cgi?p=ss').pop();assert(save);save.success('ok');
  E('ssconf_basic_node').value='2';c.ss_node_sel();E('ssconf_basic_node').value='0';c.ss_node_sel();assert.equal(E('ss_basic_server').value,'new.example.com');
});


test('Explicit HY2 saves and protocol conversion clear only their target migration journal even when not cached', () => {
  const {context:c,E}=fixture('Hysteria2');installHy2Pair(c);c.ss_node_sel();c.db_ss.ssconf_basic_hy2_migrate_pending_2='keep-B';
  E('ss_basic_hy2_bandwidth_up_value').value='40';c.save();assert.equal(c.posts[0].ssconf_basic_hy2_migrate_pending_1,'');
  assert(!Object.hasOwn(c.posts[0],'ssconf_basic_hy2_migrate_pending_2'));
  E('ss_basic_trojan_binary').value='Trojan';c.save();assert.equal(c.posts[1].ssconf_basic_hy2_migrate_pending_1,'');
  c.edit_conf_table({id:'dd_node_2'});c.edit_ss_node_conf('trojan');
  let post=Object.fromEntries(new URLSearchParams(c.requests.find(r=>r.url==='/applydb.cgi?p=ssconf_basic').data));assert.equal(post.ssconf_basic_hy2_migrate_pending_2,'');
  c.requests.filter(r=>r.url==='/applydb.cgi?p=ssconf_basic').pop().success('ok');c.remove_conf_table({id:'td_node_2'});post=Object.fromEntries(new URLSearchParams(c.requests.find(r=>r.url.includes('use_rm=1')).data));assert.equal(post.ssconf_basic_hy2_migrate_pending_2,'');
  assert(!c.HY2_NODE_FIELDS.includes('hy2_migrate_pending'));
});


function installVlessPair(c) {
  Object.assign(c.db_ss, {
    ssconf_basic_name_1:'VLESS A', ssconf_basic_mode_1:'2', ssconf_basic_server_1:'original.example.com',
    ssconf_basic_port_1:'443', ssconf_basic_v2ray_protocol_1:'vless', ssconf_basic_v2ray_network_1:'tcp',
    ssconf_basic_v2ray_uuid_1:'22222222-2222-2222-2222-222222222222',
    ssconf_basic_v2ray_headtype_tcp_1:'http', ssconf_basic_v2ray_network_host_1:'header.example.com',
    ssconf_basic_v2ray_network_path_1:'/original', ssconf_basic_v2ray_network_security_1:'tls',
    ssconf_basic_v2ray_network_tlshost_1:'www.example.com',
    ssconf_basic_name_3:'VLESS B', ssconf_basic_v2ray_network_3:'tcp', ssconf_basic_v2ray_network_security_3:'tls',
    ssconf_basic_v2ray_network_tlshost_3:'www.example.com'
  });
}
const vmessImport = {add:'imported.example.com',port:'8443',id:'11111111-1111-1111-1111-111111111111',
  aid:'0',net:'ws',type:'none',host:'websocket.example.com',sni:'tls.example.com',path:'/ws',tls:'tls'};
const vmessLink = data => 'vmess://' + encode(JSON.stringify(data || vmessImport));
const lastNodePost = c => Object.fromEntries(new URLSearchParams(c.requests.filter(r=>r.url==='/applydb.cgi?p=ssconf_basic').pop().data));

test('Opening and saving TCP HTTP preserves loaded Host and transport drafts', () => {
  const {context:c,E}=fixture('VLESS');installVlessPair(c);c.ss_node_sel();
  c.edit_conf_table({id:'dd_node_1'});
  assert.equal(E('ss_node_table_v2ray_network_host').value,'header.example.com');
  c.flow_change_off('grpc');c.flow_change_off('tcp');
  c.edit_ss_node_conf('v2ray');const post=lastNodePost(c);
  assert.equal(post.ssconf_basic_v2ray_network_host_1,'header.example.com');
  assert.equal(post.ssconf_basic_v2ray_network_path_1,'/original');
});

test('Cancelled editor JSON cannot contaminate another node and unchecked stale text is ignored', () => {
  const {context:c,E}=fixture('VLESS');installVlessPair(c);
  c.edit_conf_table({id:'dd_node_1'});E('ss_node_table_v2ray_use_json').checked=true;
  E('ss_node_table_v2ray_json').value=vmessLink();c.cancel_add_rule();
  assert.equal(E('ss_node_table_v2ray_json').value,'');c.edit_conf_table({id:'dd_node_3'});
  assert.equal(E('ss_node_table_v2ray_json').value,'');assert.equal(E('ss_node_table_v2ray_use_json').checked,false);
  E('ss_node_table_v2ray_json').value=vmessLink();c.edit_ss_node_conf('v2ray');const post=lastNodePost(c);
  assert.equal(post.ssconf_basic_server_3,'vless.example.com');assert.equal(post.ssconf_basic_v2ray_protocol_3,'vless');
  assert.equal(post.ssconf_basic_v2ray_json_3,'');
});

test('VMess main save persists matching active and node fields, normalizes form only on success and survives reselection', () => {
  const {context:c,E}=fixture('VLESS');installVlessPair(c);c.ss_node_sel();
  E('ss_basic_v2ray_use_json').checked=true;E('ss_basic_v2ray_json').value=vmessLink();
  c.push_data=c.actualPushData;c.showSSLoadingBar=()=>{};c.save();
  const request=c.requests.filter(r=>r.url==='/applydb.cgi?p=ss').pop();assert(request);
  const post=Object.fromEntries(new URLSearchParams(request.data));
  for(const [key,value] of Object.entries({server:'imported.example.com',port:'8443',v2ray_protocol:'vmess',v2ray_network:'ws',v2ray_uuid:vmessImport.id,v2ray_network_host:vmessImport.host,v2ray_network_tlshost:vmessImport.sni})) {
    assert.equal(post['ss_basic_'+key],value);assert.equal(post['ssconf_basic_'+key+'_1'],value);
  }
  assert.equal(post.ss_basic_v2ray_use_json,'0');assert.equal(post.ssconf_basic_v2ray_use_json_1 || c.db_ss.ssconf_basic_v2ray_use_json_1,'0');
  assert.equal(E('ss_basic_server').value,'original.example.com');request.success('ok');
  assert.equal(E('ss_basic_server').value,'imported.example.com');assert.equal(E('ss_basic_v2ray_use_json').checked,false);
  assert.equal(E('ss_basic_v2ray_json').value,'');
  E('ssconf_basic_node').value='3';c.ss_node_sel();E('ssconf_basic_node').value='1';c.ss_node_sel();
  assert.equal(E('ss_basic_server').value,'imported.example.com');assert.equal(E('ss_basic_v2ray_network').value,'ws');
});

test('Adding and editing VMess use the same import without changing the other form', () => {
  for(const action of ['add','edit']) {
    const {context:c,E}=fixture('VLESS');installVlessPair(c);c.ss_node_sel();
    if(action==='edit')c.edit_conf_table({id:'dd_node_3'});
    E('ss_node_table_name').value='Imported';E('ss_node_table_v2ray_use_json').checked=true;E('ss_node_table_v2ray_json').value=vmessLink();
    c[action==='add'?'add_ss_node_conf':'edit_ss_node_conf']('v2ray');const post=lastNodePost(c),id=action==='add'?5:3;
    assert.equal(post['ssconf_basic_server_'+id],vmessImport.add);assert.equal(post['ssconf_basic_v2ray_use_json_'+id],'0');
    assert.equal(post['ssconf_basic_v2ray_network_tlshost_'+id],vmessImport.sni);
    assert.equal(E('ss_basic_server').value,'original.example.com');
  }
});

test('Malformed single-node inputs reject every entry without requests, node allocation or draft changes', () => {
  const invalid=['vmess://%%%','vmess://'+encode('{broken'),vmessLink({...vmessImport,port:'70000'}),vmessLink({...vmessImport,id:'bad'}),vmessLink({...vmessImport,add:''}),'{}','{invalid'];
  for(const action of ['main','add','edit'])for(const text of invalid) {
    const {context:c,E}=fixture('VLESS');installVlessPair(c);c.ss_node_sel();
    if(action==='edit')c.edit_conf_table({id:'dd_node_3'});
    const prefix=action==='main'?'ss_basic_':'ss_node_table_';
    E(prefix+'v2ray_use_json').checked=true;E(prefix+'v2ray_json').value=text;E('ss_node_table_name').value='Draft';
    const before=JSON.stringify(c.db_ss),max=c.node_global_max,server=E('ss_basic_server').value;
    c[action==='main'?'save':action==='add'?'add_ss_node_conf':'edit_ss_node_conf']('v2ray');
    assert.equal(c.posts.length,0,action+': '+text);assert.equal(c.requests.filter(r=>r.url.includes('applydb')).length,0,action+': '+text);assert.equal(c.node_global_max,max);
    assert.equal(JSON.stringify(c.db_ss),before);assert.equal(E('ss_basic_server').value,server);assert.equal(E(prefix+'v2ray_json').value,text);
    assert.equal(c.checkss,7);assert(c.alerts[0].includes('未保存'));
  }
});

test('Legacy h2/kcp and VMess REALITY reject all generated-config entries while custom JSON remains available', () => {
  for(const action of ['main','add','edit'])for(const fields of [{v2ray_network:'h2'}, {v2ray_network:'kcp'}, {v2ray_protocol:'vmess',v2ray_network_security:'reality'}]) {
    const {context:c,E}=fixture('VLESS');installVlessPair(c);c.ss_node_sel();if(action==='edit')c.edit_conf_table({id:'dd_node_3'});
    const prefix=action==='main'?'ss_basic_':'ss_node_table_';E('ss_node_table_name').value='Legacy';
    for(const [key,value]of Object.entries(fields))E(prefix+key).value=value;
    c[action==='main'?'save':action==='add'?'add_ss_node_conf':'edit_ss_node_conf']('v2ray');
    assert.equal(c.posts.length,0);assert.equal(c.requests.filter(r=>r.url.includes('applydb')).length,0);assert.equal(c.node_global_max,4);assert(c.alerts[0]);
    for(const [key,value]of Object.entries(fields))assert.equal(E(prefix+key).value,value);
    E(prefix+'v2ray_use_json').checked=true;E(prefix+'v2ray_json').value='{"outbounds":[{"protocol":"freedom"}]}';
    c[action==='main'?'save':action==='add'?'add_ss_node_conf':'edit_ss_node_conf']('v2ray');
    const post=action==='main'?c.posts[0]:lastNodePost(c);assert(post);
    const key='ssconf_basic_v2ray_json_'+(action==='main'?1:action==='edit'?3:5);
    assert.deepEqual(JSON.parse(Buffer.from(post[key],'base64').toString()),{outbounds:[{protocol:'freedom'}]});
  }
  for(const fields of [{net:'h2'}, {net:'kcp'}, {tls:'reality'}]) {
    const {context:c,E}=fixture('VLESS');installVlessPair(c);c.ss_node_sel();E('ss_basic_v2ray_use_json').checked=true;
    E('ss_basic_v2ray_json').value=vmessLink({...vmessImport,...fields});c.save();assert.equal(c.posts.length,0);assert(c.alerts[0]);
  }
});

test('REALITY availability tracks the selected protocol without silently rewriting legacy values', () => {
  const {context:c,E}=fixture('VLESS');installVlessPair(c);
  for(const prefix of ['ss_basic_','ss_node_table_']) {
    E(prefix+'v2ray_network_security').options=[{value:'none'},{value:'tls'},{value:'reality'}];
    E(prefix+'v2ray_network_security').value='reality';E(prefix+'v2ray_protocol').value='vmess';c.updateXrayCapabilities(prefix);
    assert.equal(E(prefix+'v2ray_network_security').options[2].disabled,true);assert.equal(E(prefix+'v2ray_network_security').value,'reality');
    E(prefix+'v2ray_protocol').value='vless';c.updateXrayCapabilities(prefix);assert.equal(E(prefix+'v2ray_network_security').options[2].disabled,false);
  }
});

test('Fragment rejects non-TLS generated configurations and is accepted with TLS', () => {
  for(const security of ['none','reality','tls']) {
    const {context:c,E}=fixture('VLESS');installVlessPair(c);c.ss_node_sel();E('ss_basic_fragment').checked=true;E('ss_basic_v2ray_network_security').value=security;c.save();
    assert.equal(c.posts.length,security==='tls'?1:0);if(security==='tls')assert.equal(c.posts[0].ss_basic_fragment,'1');
  }
});

test('Rule updates cannot advance the node baseline or erase an unsaved main draft after editor save', () => {
  const {context:c,E}=fixture('VLESS');installVlessPair(c);c.ss_node_sel();
  E('ss_basic_server').value='unsaved-main.example.com';c.push_data=c.actualPushData;c.showSSLoadingBar=()=>{};
  c.updatelist('all');const request=c.requests.filter(r=>r.url==='/applydb.cgi?p=ss').pop();request.success('ok');
  assert.equal(c.mainNodeBaseline.values.ss_basic_server,'original.example.com');
  c.edit_conf_table({id:'dd_node_1'});c.edit_ss_node_conf('v2ray');finishDialogSave(c);
  assert.equal(E('ss_basic_server').value,'unsaved-main.example.com');
});

test('Version checks run router-side via ss_update_check.sh with Update Style 1 feedback and API vs network error distinction', () => {
  const {context:c,E}=fixture('Trojan');c.db_ss.ss_basic_version_local='5.3.9';c.version_show();
  assert.equal(c.requests.length,0);assert.equal(E('ss_local_version_label').textContent,'v5.3.9');
  assert(c.ssComparePackageVersion('5.3.10','5.3.9') > 0);
  assert.equal(c.ssPackageVersion('v5.5.1\n'), '5.5.1');
  const html=()=>E('ss_update_feedback').innerHTML;
  const startCheck=()=>{
    c.requests.length=0;c.timers.length=0;
    c.checkSsPackageUpdate();
    const post=c.requests.shift();
    assert.equal(post.url,'/applydb.cgi?p=ss');
    const p=Object.fromEntries(new URLSearchParams(post.data));
    assert.equal(p.SystemCmd,'ss_update_check.sh');
    assert(p.ss_update_check_req);
    assert(E('ss_check_update').disabled);
    assert(html().includes('st-info') && html().includes('st-pulse') && html().includes('正在检查更新'));
    post.success('ok');
    return p.ss_update_check_req;
  };
  const deliver=(reqId, kv)=>{
    const poll=c.requests.shift();
    assert.equal(poll.url,'/dbconf?p=ss_runtime');
    c.db_ss_runtime={ss_runtime_update_check:`v=1 req=${reqId} ${kv} time=12:00:00`};
    poll.success();
  };
  // Live retry -> fallback -> latest
  let rid=startCheck();
  deliver(rid,'state=checking_proxy try=2 max=3');
  assert(E('ss_check_update').disabled && html().includes('代理重试 2/3'));
  c.timers.shift()();
  deliver(rid,'state=fallback_direct try=3 max=3');
  assert(E('ss_check_update').disabled && html().includes('改直连检查'));
  c.timers.shift()();
  deliver(rid,'state=latest local=5.3.9 remote=5.3.9 via=fallback_direct');
  assert(!E('ss_check_update').disabled && html().includes('st-ok') && html().includes('已是最新版本'));
  assert(E('ss_update_feedback').title.includes('回退直连'));

  // Ahead of repo
  rid=startCheck();
  deliver(rid,'state=ahead local=5.3.9 remote=5.3.8 via=proxy');
  assert(html().includes('st-ok') && html().includes('高于仓库 v5.3.8'));

  // Update available with package & .sha256
  rid=startCheck();
  c.checkSsPackageUpdate(); // duplicate click while disabled is ignored
  assert.equal(c.requests.length,1);
  deliver(rid,'state=update_available local=5.3.9 remote=5.3.10 release=5.3.10 tag=v5.3.10 asset=shadowsocks-5.3.10.tar.gz sha=1 via=proxy');
  assert(html().includes('st-warn') && html().includes('发现新版本 v5.3.10'));
  assert.equal(E('ss_update_download').href,'https://github.com/guijianchou/v2ray_bin_lite/releases/download/v5.3.10/shadowsocks-5.3.10.tar.gz');
  assert.equal(E('ss_update_download').textContent,'离线包 ↗');
  assert.equal(E('ss_update_download').style.display,'');
  assert.equal(E('ss_apply_plugin_update').style.display,'');

  // No published package yet
  rid=startCheck();
  deliver(rid,'state=no_release local=5.3.9 remote=5.3.10 release=- via=proxy');
  assert(html().includes('st-idle') && html().includes('暂无发布包'));
  assert.equal(E('ss_update_download').style.display,'none');
  assert.equal(E('ss_apply_plugin_update').style.display,'none');

  // GitHub API error (no direct fallback) vs network error (exhausted proxy 3x + direct)
  rid=startCheck();
  deliver(rid,'state=err_api local=5.3.9 remote=5.3.10 code=403 via=proxy');
  assert(html().includes('st-warn') && html().includes('GitHub API 限流 (403)'));
  assert(E('ss_update_feedback').title.includes('未回退直连'));
  assert.equal(E('ss_apply_plugin_update').style.display,'none');

  rid=startCheck();
  deliver(rid,'state=err_github local=5.3.9 code=503 via=proxy');
  assert(html().includes('st-warn') && html().includes('GitHub 返回错误 (503)'));
  assert(E('ss_update_feedback').title.includes('未回退直连'));

  rid=startCheck();
  deliver(rid,'state=err_network local=5.3.9 remote=- code=7 fallback=1 via=fallback_direct');
  assert(html().includes('st-crit') && html().includes('代理3次及直连均失败'));
});

test('Update proxy checkbox is removed from main form and ss_update_check_req is ephemeral', () => {
  const {context:c}=fixture('Trojan');
  c.posts.length=0;
  c.save();
  assert.equal(c.posts.pop().ss_basic_update_proxy, undefined);
  assert(!fs.readFileSync('shadowsocks/webs/Main_Ss_Content.asp','utf8').includes('ss_basic_update_proxy'));
  assert.equal(c.isEphemeralActionKey('ss_update_check_req'), true);
});

test('Online plugin update posts ss_update.sh and keeps the offline download link available', () => {
  const {context:c,E}=fixture('Trojan');
  c.confirm=()=>true;c.push_data=c.actualPushData;c.showSSLoadingBar=()=>{};
  E('ss_apply_plugin_update').style.display='';
  c.applySsPackageUpdate();
  const req=c.requests.filter(r=>r.url==='/applydb.cgi?p=ss').pop();
  const post=Object.fromEntries(new URLSearchParams(req.data));
  assert.equal(post.SystemCmd,'ss_update.sh');
  assert.equal(c.db_ss.ss_basic_action,'7');
  c.confirm=()=>false;c.requests=[];
  c.applySsPackageUpdate();
  assert.equal(c.requests.length,0);
});

test('Ephemeral one-shot action keys are never stripped or cached across repeated triggers', () => {
  const {context:c}=fixture('Trojan');c.push_data=c.actualPushData;c.showSSLoadingBar=()=>{};
  for (let i = 0; i < 2; i++) {
    c.push_data({SystemCmd:'ss_v2ray_xray.sh', action_mode:' Refresh ', current_page:'Main_Ss_Content.asp', ss_binary_update:'2'});
    const req = c.requests.filter(r => r.url === '/applydb.cgi?p=ss').pop();
    const post = Object.fromEntries(new URLSearchParams(req.data));
    assert.equal(post.ss_binary_update, '2');
    req.success('ok');
    assert.equal(c.db_ss.ss_binary_update, undefined);
  }
});

test('Apply snapshot omits deleted keys and scopes ssconf_basic to active node only', () => {
  const {context:c}=fixture('Trojan');
  c.db_ss.ssconf_basic_node='1';
  c.db_ss.ssconf_basic_server_1='active.example.com';
  c.db_ss.ssconf_basic_server_2='other.example.com';
  c.db_ss.ssconf_basic_v2ray_json_2='HUGE_UNUSED_NODE_JSON';
  c.db_ss.ss_acl_mode_1='2';
  c.db_ss.ss_acl_mode_2='5';
  const rec = JSON.parse(Buffer.from(c.configurationApplyRecord({ss_basic_enable:'1', ss_acl_mode_2:''}), 'base64').toString('utf8'));
  assert.equal(rec.ssconf_basic_node, '1');
  assert.equal(rec.ssconf_basic_server_1, 'active.example.com');
  assert.equal(rec.ssconf_basic_server_2, undefined);
  assert.equal(rec.ssconf_basic_v2ray_json_2, undefined);
  assert.equal(rec.ss_acl_mode_1, '2');
  assert.equal(rec.ss_acl_mode_2, undefined);
});

test('ACL addTr and delTr serialize with main save and sync db_ss into ss_config_apply', () => {
  const {context:c,E}=fixture('Trojan');c.push_data=c.actualPushData;c.showSSLoadingBar=()=>{};
  c.acl_node_max = 0;
  E('ss_acl_ip').value='192.168.1.50'; E('ss_acl_name').value='PC'; E('ss_acl_port').value='all'; E('ss_acl_mode').value='5';
  c.addTr();
  c.save();
  assert.equal(c.requests.filter(r => r.url.includes('/applydb.cgi')).length, 1);
  const aclReq = c.requests.find(r => r.url === '/applydb.cgi?p=ss_acl');
  assert(aclReq);
  aclReq.success('ok');
  assert.equal(c.db_ss.ss_acl_ip_1, '192.168.1.50');
  const saveReq = c.requests.find(r => r.url === '/applydb.cgi?p=ss');
  assert(saveReq);
  const post = Object.fromEntries(new URLSearchParams(saveReq.data));
  const rec = JSON.parse(Buffer.from(post.ss_config_apply, 'base64').toString('utf8'));
  assert.equal(rec.ss_acl_ip_1, '192.168.1.50');
  assert.equal(rec.ss_acl_mode_1, '5');
  saveReq.success('ok');
  c.delTr({id:'acl_del_1'});
  const delReq = c.requests.find(r => r.url === '/applydb.cgi?use_rm=1&p=ss_acl');
  assert(delReq);
  delReq.success('ok');
  assert.equal(c.db_ss.ss_acl_ip_1, undefined);
  assert.equal(c.db_ss.ss_acl_mode_1, undefined);
});

test('Lists and dnsmasq keep comments and directives; incorrect IPv4 or hostname points to the first bad line', () => {
  const {context:c,E}=fixture('Trojan');
  E('ss_dnsmasq').value='no-resolv\n# keep this config';
  E('ss_wan_white_ip').value='# comment\n1.2.3.4/32';
  E('ss_wan_white_domain').value='# comment only';
  c.save();
  assert.equal(Buffer.from(c.posts[0].ss_dnsmasq,'base64').toString(),E('ss_dnsmasq').value);
  assert.equal(Buffer.from(c.posts[0].ss_wan_white_domain,'base64').toString(),'# comment only');
  E('ss_wan_black_ip').value='1.2.3.4\n300.2.3.4/24';
  c.save(); assert.equal(c.posts.length,1); assert(c.alerts.pop().includes('第 2 行'));
  E('ss_wan_black_ip').value=''; E('ss_wan_black_domain').value='https://a.example';
  c.save(); assert.equal(c.posts.length,1); assert(E('ss_wan_black_domain').focused);
});

test('Rules and cron expose pending / request error, permit retry, and validate custom hours at both save entries', () => {
  const {context:c,E}=fixture('Trojan'); c.showSSLoadingBar=()=>{};
  E('ss_reboot_check').value='5'; E('ss_basic_custom').value='24,7';
  c.set_cron(1);c.save();assert.equal(c.requests.length+c.posts.length,0);
  E('ss_basic_custom').value='0,7,23';c.set_cron(1);
  const cron=c.requests.pop();
  assert.equal(Buffer.from(new URLSearchParams(cron.data).get('ss_basic_custom'),'base64').toString(),'0,7,23');
  cron.success();cron.complete();
  c.updatelist(1);c.updatelist(1);assert.equal(c.requests.length,1);
  const req=c.requests.pop();req.error();req.complete();
  assert.equal(E('ss_rules_save').disabled,false);assert(E('ss_rules_info').textContent.includes('未获确认'));
  c.updatelist(2);assert.equal(new URLSearchParams(c.requests[0].data).get('ss_basic_update_action'),'2');
});

test('Restore requires a selected backup and confirmation; stale upload callbacks cannot invoke a destructive action', () => {
  const {context:c,E}=fixture('Trojan'); let uploads=0, allow=false;
  c.window={confirm:()=>allow}; c.clearTimeout=()=>{}; E('ss_backup_upload').submit=()=>uploads++;
  c.upload_ss_backup();assert(E('ss_file_info').textContent.includes('请选择'));assert.equal(uploads,0);
  E('ss_file').value='router-backup.txt'; c.upload_ss_backup();c.remove_SS_node();assert.equal(uploads+c.requests.length,0);
  allow=true;c.upload_ss_backup();c.upload_ss_backup();c.remove_SS_node();assert.equal(uploads,1);assert.equal(c.requests.length,0);
  c.upload_ok(0);c.upload_ok(1);assert.equal(c.requests.length,0);assert(!E('ss_restore_button').disabled);
  c.upload_ss_backup();c.upload_ok(1);c.upload_ok(1);
  assert.equal(c.requests.length,1);assert.equal(new URLSearchParams(c.requests[0].data).get('SystemCmd'),'ss_conf_restore.sh');
});

test('Log reads discard late output and stop retrying after read failures', () => {
  const {context:c,E}=fixture('Trojan'); E('tablet_7').style.display='';
  c.get_log();c.get_log();const [old,current]=c.requests.splice(0);
  assert.equal(current.url,'/dbconf?p=koolss_log');
  const text='最近一次启停记录', body=encode(text);
  c.db_koolss_log={koolss_log_data:'123-1 0 0 '+body.length+':'+body};
  old.success();assert.equal(E('log_content1').value,'');
  current.success();assert.equal(E('log_content1').value,text);assert(!c.timers.length);
  c.get_realtime_log();
  for(let i=0;i<3;i++) {c.requests.pop().error(); if(i<2)c.timers.pop()();}
  assert(E('ss_command_log_info').textContent.includes('无法读取'));assert.equal(E('ok_button').style.display,'');
});

test('Apply opens immediately, ignores other command terminators and reports its own exit status', () => {
  const {context:c,E}=fixture(); c.push_data=c.actualPushData;
  const titles=[];c.showSSLoadingBar=action=>titles.push(action);c.refresh_udp_runtime=()=>{};
  c.save();assert.equal(titles.length,1);
  const post=c.requests.shift();
  const record=JSON.parse(Buffer.from(new URLSearchParams(post.data).get('ss_config_apply'),'base64'));
  const id=record.ss_runtime_apply_id;assert.match(id,/^\d+-\d+$/);
  c.timers.shift()();c.requests.shift().success('previous rule result\nXU6J03M6\n');
  assert.equal(E('log_content3').value,'');
  c.timers.shift()();assert.equal(c.requests[0].url,'/dbconf?p=koolss_log');
  c.db_koolss_log={koolss_log_data:id+' running'};c.requests.shift().success();
  c.timers.shift()();
  c.requests.shift().success('SS_APPLY '+id+'\nstill running XU6J03M6\n');
  assert.equal(E('log_content3').value,'still running XU6J03M6');
  c.timers.shift()();
  c.requests.shift().success('SS_APPLY '+id+'\nfailed\nSS_APPLY_END '+id+' 7\nXU6J03M6\n');
  assert.equal(E('log_content3').value,'failed');assert(E('ss_command_log_info').textContent.includes('7'));
  post.success();assert.equal(titles.length,1);
});

test('Identical log polls skip redraw and appending preserves manual scroll and selection', () => {
  const {context:c}=fixture();let writes=0, text='first line', selected;
  const area={get value(){return text},set value(x){writes++;text=x;this.scrollTop=0},
    scrollTop:30,scrollLeft:24,scrollHeight:400,clientHeight:100,selectionStart:3,selectionEnd:6,
    setSelectionRange(a,b){selected=[a,b]}};
  c.updateLogText(area,text);assert.equal(writes,0);
  c.updateLogText(area,text+'\nmore');assert.equal(writes,1);
  assert.equal(area.scrollTop,30);assert.equal(area.scrollLeft,24);assert.deepEqual(selected,[3,6]);
});

test('Recent command view keeps rule output and recognizes only a final firmware marker', () => {
  const {context:c,E}=fixture();E('ss_log_source').value='firmware';c.get_log();
  const first=c.requests.shift();assert.equal(first.url,'/cmdRet_check.htm');
  first.success('规则说明内的 XU6J03M6 文本');assert.equal(c.timers.length,1);
  c.timers.shift()();c.requests.shift().success('更新完成\nXU6J03M6\n');
  assert.equal(E('log_content1').value,'更新完成');assert(!c.timers.length);
  E('ss_log_source').value='apply';c.get_log();assert.equal(c.requests.shift().url,'/dbconf?p=koolss_log');
});

test('A busy router may keep the apply POST open through multiple failed reads', () => {
  const {context:c,E}=fixture();c.push_data=c.actualPushData;c.save();const post=c.requests.shift();
  const token=JSON.parse(Buffer.from(new URLSearchParams(post.data).get('ss_config_apply'),'base64')).ss_runtime_apply_id;
  for(let i=0;i<4;i++){c.timers.shift()();c.requests.shift().error();}
  assert(!E('ss_command_log_info').textContent.includes('无法读取'));post.success();
  c.timers.shift()();const pending=c.requests.find(r=>r.url==='/dbconf?p=koolss_log');assert(pending);
  c.db_koolss_log={koolss_log_data:token+' 9 0 0:'};pending.success();
  assert(E('ss_command_log_info').textContent.includes('9'));
});

test('Node table escapes stored text, labels controls, and protects the active row', () => {
  const {context:c}=fixture(); c.browser_compatibility1=()=>{};
  Object.assign(c.db_ss,{ssconf_basic_name_2:'Lab <East>',ssconf_basic_server_2:'foo&bar',ssconf_basic_node:'2',ss_basic_enable:'1'});
  const html=c.refresh_html();
  assert(html.includes('Lab &lt;East&gt;')); assert(html.includes('foo&amp;bar'));
  assert(/id="td_node_2"[^>]*disabled/.test(html)); assert(/id="apply_ss_node_2"[^>]*value="运行中"/.test(html));
});

test('Node editor retains a failed draft, rejects duplicate writes, and closes after acknowledgement', () => {
  const {context:c,E}=fixture(); c.edit_conf_table({id:'dd_node_2'});
  c.requests.length=0;
  E('ss_node_table_name').value='Retry HY2';
  c.edit_ss_node_conf('trojan'); c.edit_ss_node_conf('trojan');
  assert.equal(c.requests.length,1); assert.equal(E('edit_node').disabled,true);
  c.requests[0].error(); assert.equal(E('edit_node').disabled,false); assert.notEqual(E('vpnc_settings').style.display,'none');
  assert.equal(E('ss_node_table_name').value,'Retry HY2'); assert.match(E('ss_node_editor_status').innerHTML,/失败/);
  c.edit_ss_node_conf('trojan'); c.requests[1].success('ok'); assert.equal(E('vpnc_settings').style.display,'none');
});

test('Single-node speed tests ignore old scores and wait for their request token', () => {
  const {context:c,E}=fixture(); c.browser_compatibility1=()=>{};
  E('ssconf_basic_test_node').value='2'; c.db_ss.ssconf_basic_webtest_2='failed';
  c.web_test(); c.web_test(); assert.equal(c.requests.length,1);
  const token=new URLSearchParams(c.requests[0].data).get('ssconf_basic_test_request');
  c.requests[0].success('ok'); c.requests[1].success("db_ss.ss_runtime_test_done='old'");
  assert(E('ss_test_start').disabled); c.timers.pop()();
  c.requests[2].success('db_ss.ss_runtime_test_done='+JSON.stringify(token));
  assert.equal(E('ss_test_start').disabled,false); assert.match(E('ss_node_test_status').innerHTML,/已结束/);
});

test('ACL rejects invalid IPv4 before writing and switches fixed port fields to editable', () => {
  const {context:c,E}=fixture(); E('ss_acl_ip').value='192.168.1.999'; c.addTr();
  assert.equal(c.requests.length,0); assert(E('ss_acl_ip').focused);
  c.set_mode_2({id:'ss_acl_mode_2',value:'0'}); assert(E('ss_acl_port_2').readOnly);
  c.set_mode_2({id:'ss_acl_mode_2',value:'5'}); assert.equal(E('ss_acl_port_2').readOnly,false);
  c.set_mode_1(); E('ss_acl_mode').value='0'; c.set_mode_1(); assert(E('ss_acl_port').disabled);
});

test('ACL redraws preserve edits in existing rows and the new-rule controls', () => {
  const {context:c,E}=fixture();
  Object.assign(c.db_ss,{ss_acl_ip_3:'192.168.1.3',ss_acl_name_3:'Laptop',ss_acl_mode_3:'2',ss_acl_port_3:'443'});
  c.refresh_acl_table(); c.requests.pop().success('');
  E('ss_acl_name_3').value='Work laptop'; E('ss_acl_port_3').value='80,443';
  E('ss_acl_mode').value='5'; E('ss_acl_ip').value='192.168.1.9';
  c.refresh_acl_table(); c.requests.pop().success('');
  assert.equal(E('ss_acl_name_3').value,'Work laptop'); assert.equal(E('ss_acl_port_3').value,'80,443');
  assert.equal(E('ss_acl_ip').value,'192.168.1.9'); assert.equal(E('ss_acl_mode').value,'5');
});

test('Editor secrets start masked and are hidden again on protocol switch and close', () => {
  const {context:c,E}=fixture();
  for (const id of ['password','v2ray_uuid','hy2_obfs_password','rss_protocol_param'].map(key=>'ss_node_table_'+key)) {
    const tag=source.match(new RegExp('<input[^>]*id="'+id+'"[^>]*>'))[0];
    assert.match(tag,/type="password"/); assert(!/onfocus=/i.test(tag));
    const button=E(id+'_visibility'); button.setAttribute('aria-controls',id);
    c.setSecretVisibility(button,true); c.trojan_change_off('Hysteria2'); assert.equal(E(id).type,'password');
    c.setSecretVisibility(button,true); c.cancel_add_rule(); assert.equal(E(id).type,'password');
  }
});

test('Immediate stop works with an invalid draft and restores the switch after a failed request', () => {
  const {context:c, E} = fixture('VLESS');
  c.push_data = c.actualPushData;
  c.db_ss.ss_basic_enable = '1';
  E('ss_basic_enable').checked = false;
  E('ss_basic_v2ray_json').value = '{';
  E('ss_basic_ssh_bypass').checked = true;
  E('ss_basic_ssh_port').value = '022';
  c.serviceSwitchChanged();
  assert.equal(c.requests.length, 1);
  const post = new URLSearchParams(c.requests[0].data);
  assert.equal(post.get('ss_basic_enable'), '0');
  assert(!post.has('ss_basic_ssh_port'));
  assert(E('ss_basic_enable').disabled);
  c.requests[0].error();
  assert(E('ss_basic_enable').checked);
  assert(!E('ss_basic_enable').disabled);
});

test('Closing diagnostics ignores late responses and returns focus to the launcher', () => {
  const {context:c, E} = fixture();
  c.clearTimeout = () => {};
  E('detail_status').style.display = 'none';
  c.get_proc_status();
  assert(E('ss_diag_close').focused);
  c.requests[0].success();
  c.close_proc_status();
  c.requests[1].success('stale XU6J03M6');
  assert.equal(E('proc_status').value, '');
  assert(E('ss_diag_open').focused);
  c.get_proc_status();
  c.requests[2].success();
  const token = new URLSearchParams(c.requests[2].data).get('ss_runtime_diag_request');
  c.requests[3].success('SS_DIAG 10-1\nstale XU6J03M6');
  assert.equal(E('proc_status').value, '');
  c.timers.pop()();
  assert.equal(c.requests[4].url, '/cmdRet_check.htm');
  c.requests[4].success('SS_DIAG ' + token + '\ncollecting');
  assert.equal(E('proc_status').value, 'collecting');
  assert(E('ss_diag_refresh').disabled);
  c.timers.pop()();
  c.requests[5].success('firmware output\r\nSS_DIAG ' + token + '\r\nfresh\r\nSS_DIAG_END ' + token + '\r\nXU6J03M6');
  assert.equal(E('proc_status').value.trim(), 'fresh');
  assert.equal(E('ss_diag_refresh').disabled, false);
});

test('Connection status preserves Merlin latency and timestamp and accepts legacy probe markup', () => {
  const {context:c, E} = fixture();
  const old = c.connectionReading("国外链接 【2026-12-01 12:31:08】 <font color='#FF0000'> X</font>");
  assert(old.includes('连接失败') && old.includes('12:31:08') && old.includes('2026-12-01'));
  const current = c.connectionReading("国内链接 【2026-12-01 12:31:09】 <span class='ss-chip ss-chip-ok'>✓&nbsp;&nbsp;23 ms</span>");
  assert(current.includes('23 ms') && current.includes('12:31:09'));
  assert(c.connectionReading('国外链接 ✓&nbsp;&nbsp;0 ms').includes('0 ms'));
  assert(!c.connectionReading('国外连接 <img src=x>未知').includes('<img'));
  c.get_ss_status_data(); c.db_ss_basic_enable = {ss_basic_enable: '1'};
  c.requests[0].success(); c.requests[1].success(['', '国内链接 ✓ 20 ms']);
  assert(E('ss_state2').innerHTML.includes('等待检测') && E('ss_state3').innerHTML.includes('20 ms'));
});

test('Exit IPv4 values attach to the correct path and reject stale and malformed results', () => {
  const {context:c,E}=fixture();
  const dom=E('ss_exit_domestic'), foreign=E('ss_exit_foreign');
  function report(generation, ips) {
    c.showExitAddresses({ss_runtime_exit_generation:generation, ss_runtime_exit_report:ips});
  }
  report('21-1','21-1 1.2.3.4 5.6.7.8');
  assert(dom.innerHTML.includes('1.2.3.4') && dom.getAttribute('data-copy')==='1.2.3.4' && dom.getAttribute('data-state')==='ready');
  assert(foreign.innerHTML.includes('5.6.7.8') && foreign.getAttribute('data-copy')==='5.6.7.8' && foreign.getAttribute('data-state')==='ready');
  c.refresh_udp_runtime();c.refresh_udp_runtime();assert.equal(c.requests.length,1);
  c.resetExitAddresses();assert(dom.innerHTML.includes('检测中') && dom.getAttribute('data-state')==='pending');
  c.db_ss_runtime={ss_runtime_exit_generation:'21-1',ss_runtime_exit_report:'21-1 1.2.3.4 5.6.7.8'};
  c.requests[0].success();c.requests[0].complete();assert(foreign.innerHTML.includes('检测中'));
  report('21-1','21-1 1.2.3.4 5.6.7.8');assert(dom.innerHTML.includes('检测中'));
  report('21-2','21-1 1.2.3.4 5.6.7.8');assert(dom.innerHTML.includes('检测中'));
  report('21-2','21-2 - 8.8.4.4');assert(dom.innerHTML.includes('未确认') && dom.getAttribute('data-state')==='error');assert(foreign.innerHTML.includes('8.8.4.4'));
  report('21-2','21-2 1.2.3.999 <tag>');assert(dom.innerHTML.includes('未确认'));assert(foreign.innerHTML.includes('未确认'));
  c.showExitAddresses(null);assert(dom.innerHTML.includes('读取失败') && foreign.innerHTML.includes('读取失败'));
  c.showExitAddresses({
    ss_runtime_exit_generation:'21-2',
    ss_runtime_exit_report:'21-2 1.2.3.4 -',
    ss_runtime_exit_snapshot:'v=1 gen=21-2 cn_ip=1.2.3.4 fg_ip=- time=20:15:00 tool=ss-curl cn=bili:ok fg=cf1:curl_60_ca fg_fail=1',
    ss_runtime_exit_meta:'gen=21-2 time=20:15:00 tool=ss-curl cn=bili:ok fg=cf1:curl_60_ca fg_fail=1'
  });
  assert(dom.innerHTML.includes('1.2.3.4') && dom.title.includes('ss-curl'));
  assert(foreign.innerHTML.includes('未确认') && foreign.title.includes('TLS 证书验证失败'));
  // Torn-read guard: ready IPv4 must not display stale non-cached error reason.
  c.showExitAddresses({
    ss_runtime_exit_generation:'21-2',
    ss_runtime_exit_report:'21-2 1.2.3.4 5.6.7.8',
    ss_runtime_exit_snapshot:'v=1 gen=21-2 cn_ip=1.2.3.4 fg_ip=5.6.7.8 time=20:15:01 tool=ss-curl cn=bilibili:ok fg=dual:ok fg_fail=0',
    ss_runtime_exit_meta:'gen=21-2 time=20:15:01 tool=ss-curl cn=bilibili:ok fg=1.1.1.1:curl_28_timeout fg_fail=1'
  });
  assert(foreign.innerHTML.includes('5.6.7.8') && !foreign.title.includes('探测超时'));
  c.setStatusPower(true);assert(dom.hidden && foreign.hidden);assert.equal(foreign.innerHTML,'');assert.equal(foreign.getAttribute('data-state'),'off');
  c.setStatusPower(false);report('21-2','21-2 1.2.3.4 5.6.7.8');assert(dom.innerHTML.includes('检测中'));
  c.exitWaitingSince-=31000;report('21-2', '');assert(dom.innerHTML.includes('未确认'));
  report('21-3','21-3 8.8.4.4 -');assert(dom.innerHTML.includes('8.8.4.4'));assert(foreign.innerHTML.includes('未确认'));
});

test('Runtime summary displays mode-aligned TCP/UDP/Game pills and vertical dotted DNS tags with mode', () => {
  const {context:c, E} = fixture();
  // QUIC + Game shows TCP, UDP and Game pills.
  c.udp_runtime = {ss_runtime_udp_state: 'quic_game', ss_runtime_udp_probe: 'warn',
    ss_runtime_udp_pkts: '128', ss_runtime_udp_game_pkts: '0',
    ss_runtime_udp_probe_text: 'Game端口没有命中', ss_runtime_dns_state: 'default',
    ss_runtime_dns_fastlookup: 'want_but_off', ss_runtime_dns_query_state: 'degraded',
    ss_runtime_dns_mode: 'ChinaDNS-NG'};
  c.update_udp_indicator(); c.update_dns_indicator();
  assert(E('ss_state4').innerHTML.includes('核对游戏端口'));
  assert(E('ss_state4').innerHTML.includes('UDP') && E('ss_state4').innerHTML.includes('128'));
  assert(E('ss_state4').innerHTML.includes('Game') && E('ss_state4').innerHTML.includes('is-warn'));
  assert(E('ss_state4').title.includes('没有命中'));
  assert(E('ss_state5').innerHTML.includes('fastlookup 未生效') && E('ss_state5').innerHTML.includes('ChinaDNS-NG'));
  assert(E('ss_dns_status').innerHTML.includes('解析超时'));
  // QUIC-only or full UDP shows UDP pill without Game pill.
  c.udp_runtime = {ss_runtime_udp_state: 'quic', ss_runtime_udp_probe: 'flow',
    ss_runtime_udp_pkts: '55', ss_runtime_udp_game_pkts: '99'};
  c.update_udp_indicator();
  assert(E('ss_state4').innerHTML.includes('UDP') && E('ss_state4').innerHTML.includes('55'));
  assert(!E('ss_state4').innerHTML.includes('>Game<'));
  // Fallback parsing from probe text works when structured keys are absent.
  c.udp_runtime = {ss_runtime_udp_state: 'quic_game', ss_runtime_udp_probe: 'ok',
    ss_runtime_udp_probe_text: 'UDP链路就绪；插件TPROXY累计命中77包；Game端口入口累计19包'};
  c.update_udp_indicator();
  assert(E('ss_state4').innerHTML.includes('77') && E('ss_state4').innerHTML.includes('19'));
  // Off / disabled shows UDP 关闭, hides Game pill, and marks rows quiet.
  c.udp_runtime = {ss_runtime_udp_state: 'disabled', ss_runtime_dns_state: 'off', ss_runtime_dns_text:'插件未启用'};
  c.update_udp_indicator(); c.update_dns_indicator(); c.setStatusPower(true);
  assert.equal(E('ss_status1').getAttribute('data-off'), 'true');
  assert.equal(E('ss_state4_row').getAttribute('data-quiet'), 'true');
  assert.equal(E('ss_state5_row').getAttribute('data-quiet'), 'true');
  assert(E('ss_state4').innerHTML.includes('关闭') && !E('ss_state4').innerHTML.includes('>Game<'));
});

test('Apply POST sends apply_id/len, sets action-specific titles, falls back cleanly, and strips repeated XU6J03M6', () => {
  const {context:c, E} = fixture(); c.push_data = c.actualPushData;
  const take = url => {
    const idx = c.requests.findIndex(r => r.url === url);
    assert(idx >= 0, 'missing request ' + url);
    return c.requests.splice(idx, 1)[0];
  };
  const seenActions = [];
  c.showSSLoadingBar = (action, title) => seenActions.push([action, c.db_ss.ss_basic_action, title]);
  c.refresh_udp_runtime = () => {};
  // Starting from disabled shows 启动代理（大陆白名单模式）, not generic static title.
  c.db_ss.ss_basic_enable = '0';
  c.save();
  assert.deepEqual(seenActions, [['2', '2', '启动代理（大陆白名单模式）']]);
  assert.equal(E('loading_block3').textContent, '启动代理（大陆白名单模式）');
  const post = take('/applydb.cgi?p=ss');
  const params = new URLSearchParams(post.data);
  const rawRec = params.get('ss_config_apply');
  const rec = JSON.parse(Buffer.from(rawRec, 'base64').toString('utf8'));
  assert.equal(params.get('ss_runtime_apply_id'), rec.ss_runtime_apply_id);
  assert.equal(params.get('ss_runtime_apply_len'), String(rawRec.length));
  // Stale output observed while POST is pending becomes baseline and is not rendered.
  c.timers.shift()();
  take('/cmdRet_check.htm').success('old command output\nXU6J03M6\n');
  assert.equal(E('log_content3').value, '');
  // Complete POST, archive empty -> next stream sees another frame first (must ignore), then fresh unframed output.
  post.success('ok');
  c.timers.shift()();
  c.db_koolss_log = {};
  take('/dbconf?p=koolss_log').success();
  c.timers.shift()();
  take('/cmdRet_check.htm').success('SS_APPLY 111-222\nother request\n');
  assert.equal(E('log_content3').value, '');
  c.timers.shift()();
  take('/dbconf?p=koolss_log').success();
  c.timers.shift()();
  take('/cmdRet_check.htm').success('【2026】启动代理中...\n');
  assert.equal(E('log_content3').value, '【2026】启动代理中...\n');
  assert(E('ss_command_log_info').textContent.includes('正在实时输出日志'));
  c.timers.shift()();
  take('/cmdRet_check.htm').success('【2026】启动代理中...\n【2026】应用完成\nXU6J03M6\nXU6J03M6\n');
  assert.equal(E('log_content3').value, '【2026】启动代理中...\n【2026】应用完成');
  assert(E('ss_command_log_info').textContent.includes('操作已结束'));
  // Context-aware titles when already enabled: tab save, mode switch, node switch, disable.
  c.db_ss.ss_basic_enable = '1';
  c.markSettingsTab('show_btn2');
  assert.equal(c.resolveApplyTitle({ss_basic_enable: '1', ss_basic_mode: '2'}, '1'), '保存并应用全局设定');
  assert.equal(c.resolveApplyTitle({ss_basic_enable: '1', ss_basic_mode: '5'}, '1'), '切换为全局模式');
  assert.equal(c.resolveApplyTitle({ss_basic_enable: '1', ss_basic_mode: '2'}, '2'), '切换节点：HY2');
  assert.equal(c.resolveApplyTitle({ss_basic_enable: '0'}, undefined), '关闭代理');
});

test('Tool logs ignore stale SS_APPLY frames, show specific titles, and status polling refreshes odd ticks', () => {
  const {context:c, E} = fixture();
  const delays = [];
  c.setTimeout = (cb, ms) => { delays.push(ms); c.timers.push(cb); };
  const seen = [];
  c.showSSLoadingBar = (action, title) => seen.push([action, title]);
  // Tool action schedules get_realtime_log after 500ms, ignores stale SS_APPLY output, and strips repeated XU6J03M6.
  c.updatelist(2);
  c.requests.pop().success('ok');
  assert.deepEqual(seen, [['8', '立即更新规则']]);
  assert.equal(E('loading_block3').textContent, '立即更新规则');
  assert.equal(delays[0], 500);
  c.timers.shift()();
  c.requests.pop().success('SS_APPLY 999-1\nold apply log\nSS_APPLY_END 999-1 0\nXU6J03M6\n');
  assert.equal(E('log_content3').value, '');
  c.timers.shift()();
  c.requests.pop().success('规则更新成功\nXU6J03M6\nXU6J03M6\n');
  assert.equal(E('log_content3').value, '规则更新成功');
  // Status polling refreshes UDP runtime on odd ticks (1 and 3, not just 1 and 5).
  let refreshes = 0;
  c.refresh_udp_runtime = () => { refreshes++; };
  c.checkss = 0; c.exitPending = false; c.udp_poll_tick = 0;
  c.db_ss_basic_enable = {ss_basic_enable: '0'};
  for (let i = 0; i < 4; i++) {
    c.requests.length = 0;
    c.get_ss_status_data();
    c.requests[0].success();
  }
  assert.equal(refreshes, 2);
});

test('Xray sniffing checkbox saves cleanly and VLESS Vision warns on QUIC UDP and Mux conflicts', () => {
  const {context:c, E} = fixture('Trojan');
  E('ss_basic_xray_sniffing').checked = true;
  c.save();
  assert.equal(c.posts.pop().ss_basic_xray_sniffing, '1');
  // Switch node 1 to VLESS + xtls-rprx-vision + UDP QUIC -> Vision UDP warning appears; udp443 clears it.
  delete c.db_ss.ssconf_basic_trojan_binary_1;
  c.db_ss.ssconf_basic_v2ray_use_json_1 = '0';
  E('ss_basic_v2ray_use_json').checked = false;
  E('ss_basic_v2ray_protocol').value = 'vless';
  E('ss_basic_v2ray_network').value = 'tcp';
  E('ss_basic_v2ray_network_security').value = 'tls';
  E('ss_basic_v2ray_network_flow').value = 'xtls-rprx-vision';
  E('ss_basic_udp_sync').value = '2';
  c.apply_hy2_udp_limit();
  assert.notEqual(E('ss_basic_udp_sync_vision_note').style.display, 'none');
  E('ss_basic_v2ray_network_flow').value = 'xtls-rprx-vision-udp443';
  c.apply_hy2_udp_limit();
  assert.equal(E('ss_basic_udp_sync_vision_note').style.display, 'none');
  // Vision + Mux shows non-blocking hint in xray_capability_note.
  E('ss_basic_v2ray_mux_enable').checked = true;
  c.updateXrayCapabilities('ss_basic_');
  assert.equal(E('ss_basic_xray_capability_note').style.display, 'block');
  assert(E('ss_basic_xray_capability_note').textContent.includes('Mux'));
  E('ss_basic_v2ray_mux_enable').checked = false;
  c.updateXrayCapabilities('ss_basic_');
  assert.equal(E('ss_basic_xray_capability_note').style.display, 'none');
});

test('5.4.2 UI hardening: F04 unknown counts, DNS query meta, F02 REALITY/Vision matrix, ghost flow clear and trim', () => {
  const {context:c, E} = fixture('VLESS');
  installVlessPair(c);
  c.ss_node_sel();
  // F04: unknown or missing packet count renders — (never fabricated 0 or warn).
  c.udp_runtime = {ss_runtime_udp_state: 'quic_game', ss_runtime_udp_probe: 'ok',
    ss_runtime_udp_pkts: 'unknown', ss_runtime_udp_game_pkts: 'unknown',
    ss_runtime_udp_probe_text: 'UDP链路就绪；TPROXY计数本次读取失败',
    ss_runtime_dns_state: 'default', ss_runtime_dns_query_state: 'ready',
    ss_runtime_dns_query_source: 'recheck', ss_runtime_dns_query_time: '12:34:56'};
  c.update_udp_indicator(); c.update_dns_indicator();
  assert(E('ss_state4').innerHTML.includes('UDP') && !E('ss_state4').innerHTML.includes('>0<'));
  assert(E('ss_state4').innerHTML.includes('—') && !E('ss_state4').innerHTML.includes('is-warn'));
  assert(E('ss_state5').title.includes('复测 12:34:56'));
  // F02: ws + reality, tcp(http) + reality, bad REALITY publicKey/shortId, and non-numeric port/active-Mux concurrency are rejected.
  for (const bad of [
    {v2ray_network: 'ws', v2ray_network_security: 'reality', v2ray_headtype_tcp: 'none', xray_publicKey: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA', xray_shortId: ''},
    {v2ray_network: 'tcp', v2ray_network_security: 'reality', v2ray_headtype_tcp: 'http', xray_publicKey: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA', xray_shortId: ''},
    {v2ray_network: 'tcp', v2ray_network_security: 'reality', v2ray_headtype_tcp: 'none', xray_publicKey: '', xray_shortId: ''},
    {v2ray_network: 'tcp', v2ray_network_security: 'reality', v2ray_headtype_tcp: 'none', xray_publicKey: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA', xray_shortId: 'abc'},
    {v2ray_network: 'tcp', v2ray_network_security: 'tls', v2ray_headtype_tcp: 'none', port: '99999'},
    {v2ray_network: 'tcp', v2ray_network_security: 'tls', v2ray_headtype_tcp: 'none', v2ray_network_flow: '', v2ray_mux_enable: true, v2ray_mux_concurrency: 'bad'},
  ]) {
    c.posts.length = 0; c.alerts.length = 0;
    E('ss_basic_port').value = '443';
    E('ss_basic_v2ray_mux_enable').checked = false;
    E('ss_basic_v2ray_mux_concurrency').value = '';
    for (const [k, v] of Object.entries(bad)) {
      if (typeof v === 'boolean') E('ss_basic_' + k).checked = v;
      else E('ss_basic_' + k).value = v;
    }
    c.save();
    assert.equal(c.posts.length, 0, JSON.stringify(bad));
    assert(c.alerts.length > 0, JSON.stringify(bad));
  }
  E('ss_basic_v2ray_mux_enable').checked = false;
  // F02: Ghost Vision hidden on gRPC + REALITY and explicitly cleared on save; VLESS hides VMess-only v2ray_security row.
  c.db_ss.ss_basic_v2ray_network_flow = 'xtls-rprx-vision';
  c.db_ss.ssconf_basic_v2ray_network_flow_1 = 'xtls-rprx-vision';
  E('ss_basic_port').value = ' 443 ';
  E('ss_basic_v2ray_mux_concurrency').value = ' 8 ';
  E('ss_basic_v2ray_protocol').value = 'vless';
  E('ss_basic_v2ray_network').value = 'grpc';
  E('ss_basic_v2ray_headtype_tcp').value = 'none';
  E('ss_basic_v2ray_network_security').value = 'reality';
  E('ss_basic_xray_publicKey').value = ' AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA ';
  E('ss_basic_xray_shortId').value = ' a1b2 ';
  E('ss_basic_v2ray_network_flow').value = 'xtls-rprx-vision';
  c.verifyFields();
  assert.equal(E('v2ray_network_flow_basic_tr').style.display, 'none');
  assert.equal(E('v2ray_security_basic_tr').style.display, 'none');
  c.posts.length = 0; c.alerts.length = 0;
  c.save();
  assert.equal(c.posts.length, 1, c.alerts.join('; '));
  const saved = c.posts.pop();
  assert.equal(saved.ss_basic_v2ray_network_flow, '');
  assert.equal(saved.ssconf_basic_v2ray_network_flow_1, '');
  assert.equal(saved.ss_basic_xray_publicKey, 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA');
  assert.equal(saved.ss_basic_xray_shortId, 'a1b2');
  // Valid VLESS + TCP + REALITY + Vision preserves flow and shows row.
  c.db_ss.ss_basic_v2ray_network_flow = '';
  c.db_ss.ssconf_basic_v2ray_network_flow_1 = '';
  E('ss_basic_v2ray_network').value = 'tcp';
  E('ss_basic_v2ray_network_flow').value = 'xtls-rprx-vision';
  c.verifyFields();
  assert.equal(E('v2ray_network_flow_basic_tr').style.display, '');
  c.save();
  assert.equal(c.posts.pop().ss_basic_v2ray_network_flow, 'xtls-rprx-vision');
});

test('5.4.3 UI regressions: R3 active_node, R4 hidden mux, R5 raw password, R6 stale UDP token, 43-char REALITY key and Vision chip', () => {
  // R3: precheck failure leaves old node 1 running while saved candidate is node 2.
  const {context:c, E} = fixture('VLESS');
  c.browser_compatibility1 = () => {};
  installVlessPair(c);
  c.db_ss.ss_basic_enable = '1';
  c.db_ss.ssconf_basic_node = '2';
  c.db_ss.ss_runtime_active_node = '1';
  const html = c.refresh_html();
  assert(html.includes('id="apply_ss_node_1"') && html.includes('data-state="running" value="运行中"'));
  assert(html.includes('id="td_node_1"') && html.includes('disabled="disabled" title="请先切换节点或关闭代理"'));
  assert(html.includes('未生效（旧节点仍运行）'));
  assert(html.includes('id="apply_ss_node_2"') && html.includes('value="重试应用"'));

  // R4: hidden mux_concurrency 0 / -1 must NOT block valid Vision node when Mux is unchecked, and clears legacy bad DBus value.
  c.db_ss.ssconf_basic_node = '1';
  E('ssconf_basic_node').value = '1';
  c.ss_node_sel();
  for (const legacyConc of ['0', '-1']) {
    c.posts.length = 0; c.alerts.length = 0;
    c.db_ss.ss_basic_v2ray_mux_concurrency = legacyConc;
    c.db_ss.ssconf_basic_v2ray_mux_concurrency_1 = legacyConc;
    E('ss_basic_server').value = 'node.example.com';
    E('ss_basic_port').value = '443';
    E('ss_basic_v2ray_uuid').value = 'arbitrary-uuidv5-string';
    E('ss_basic_v2ray_protocol').value = 'vless';
    E('ss_basic_v2ray_network').value = 'tcp';
    E('ss_basic_v2ray_headtype_tcp').value = 'none';
    E('ss_basic_v2ray_network_security').value = 'reality';
    E('ss_basic_xray_publicKey').value = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
    E('ss_basic_xray_shortId').value = '1a2b';
    E('ss_basic_v2ray_network_flow').value = 'xtls-rprx-vision';
    E('ss_basic_v2ray_mux_enable').checked = false;
    E('ss_basic_v2ray_mux_concurrency').value = legacyConc;
    c.save();
    assert.equal(c.posts.length, 1, 'hidden mux_concurrency=' + legacyConc + ' blocked save: ' + c.alerts.join('; '));
    const savedR4 = c.posts.pop();
    assert.equal(savedR4.ss_basic_v2ray_mux_concurrency, '');
    assert.equal(savedR4.ssconf_basic_v2ray_mux_concurrency_1, '');
  }

  // Strict 43-char Base64URL REALITY publicKey + empty server/uuid checks + reality option disabled on ws.
  for (const bad of [
    {server: '   '},
    {v2ray_uuid: '   '},
    {xray_publicKey: 'AAAAAAAAAAAAAAAA'},
    {xray_publicKey: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA='},
    {xray_publicKey: '+//AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'},
  ]) {
    c.posts.length = 0; c.alerts.length = 0;
    E('ss_basic_server').value = 'node.example.com';
    E('ss_basic_port').value = '443';
    E('ss_basic_v2ray_uuid').value = '11111111-1111-4111-8111-111111111111';
    E('ss_basic_v2ray_network').value = 'tcp';
    E('ss_basic_v2ray_network_security').value = 'reality';
    E('ss_basic_xray_publicKey').value = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
    for (const [k, v] of Object.entries(bad)) E('ss_basic_' + k).value = v;
    c.save();
    assert.equal(c.posts.length, 0, JSON.stringify(bad));
    assert(c.alerts.length > 0, JSON.stringify(bad));
  }
  E('ss_basic_v2ray_network_security').options = [
    {value: 'none', disabled: false}, {value: 'tls', disabled: false}, {value: 'reality', disabled: false}
  ];
  E('ss_basic_v2ray_protocol').value = 'vless';
  E('ss_basic_v2ray_network').value = 'ws';
  E('ss_basic_v2ray_network_security').value = 'tls';
  c.updateXrayCapabilities('ss_basic_');
  const realityOpt = Array.from(E('ss_basic_v2ray_network_security').options).find(o => o.value === 'reality');
  assert.equal(realityOpt.disabled, true);
  E('ss_basic_v2ray_network').value = 'tcp';
  E('ss_basic_v2ray_headtype_tcp').value = 'http';
  c.updateXrayCapabilities('ss_basic_');
  assert.equal(realityOpt.disabled, true);
  E('ss_basic_v2ray_headtype_tcp').value = 'none';
  c.updateXrayCapabilities('ss_basic_');
  assert.equal(realityOpt.disabled, false);

  // R5: password with leading/trailing spaces is preserved verbatim on save(), edit_ss_node_conf() & add_ss_node_conf().
  const rawPw = ' secret with spaces ';
  const {context:cPw, E:EPw} = fixture('SS');
  cPw.db_ss.ssconf_basic_password_1 = encode(rawPw);
  EPw('ss_basic_password').value = rawPw;
  cPw.posts.length = 0;
  cPw.save();
  assert.equal(cPw.posts.pop().ss_basic_password, encode(rawPw));
  cPw.myid = '1';
  cPw.nodeEditorSession = 1;
  EPw('ss_node_table_name').value = 'Renamed SS';
  EPw('ss_node_table_server').value = 'ss.example.com';
  EPw('ss_node_table_port').value = '8388';
  EPw('ss_node_table_method').value = 'aes-256-gcm';
  EPw('ss_node_table_password').value = rawPw;
  cPw.requests.length = 0;
  cPw.edit_ss_node_conf('shadowsocks');
  assert.equal(lastNodePost(cPw).ssconf_basic_password_1, encode(rawPw));
  cPw.requests[0].success('ok');
  cPw.requests.length = 0;
  cPw.add_ss_node_conf('shadowsocks');
  assert.equal(lastNodePost(cPw)['ssconf_basic_password_' + cPw.node_global_max], encode(rawPw));

  // R6: rebuilding token or mismatched probe_token hides stale probe text/packet counts; Vision skip chip renders.
  c.udp_runtime = {
    ss_runtime_udp_state: 'quic_game', ss_runtime_udp_token: 'active-200-2-1',
    ss_runtime_udp_probe_token: 'active-100-1-1', ss_runtime_udp_probe: 'flow',
    ss_runtime_udp_probe_text: 'UDP链路就绪；插件TPROXY累计命中42包；Game端口入口累计12包',
    ss_runtime_udp_pkts: '', ss_runtime_udp_game_pkts: ''
  };
  c.update_udp_indicator();
  assert(E('ss_state4').innerHTML.includes('等待检测'));
  assert(!E('ss_state4').innerHTML.includes('>42<') && !E('ss_state4').innerHTML.includes('>12<'));
  c.udp_runtime = {
    ss_runtime_udp_state: 'degraded_node', ss_runtime_udp_token: 'active-300-3-1',
    ss_runtime_udp_probe_token: 'active-300-3-1', ss_runtime_udp_probe: 'unsupported',
    ss_runtime_udp_text: '已跳过 QUIC TPROXY：当前节点使用普通 xtls-rprx-vision'
  };
  c.update_udp_indicator();
  assert(E('ss_state4').innerHTML.includes('普通 Vision 跳过 QUIC'));
});

test('5.4.4 UI: QUIC auto-probe toggle, client-only Vision note, and runtime policy chips with generation guard', () => {
  const {context:c, E} = fixture('VLESS');
  installVlessPair(c);
  c.ss_node_sel();
  // Checkbox row shows on UDP tiers 2/3, hides on 0/1.
  E('ss_basic_server').value = 'node.example.com';
  E('ss_basic_port').value = '443';
  E('ss_basic_v2ray_uuid').value = '11111111-1111-4111-8111-111111111111';
  E('ss_basic_v2ray_protocol').value = 'vless';
  E('ss_basic_v2ray_network').value = 'tcp';
  E('ss_basic_v2ray_headtype_tcp').value = 'none';
  E('ss_basic_v2ray_network_security').value = 'reality';
  E('ss_basic_xray_publicKey').value = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
  E('ss_basic_v2ray_network_flow').value = 'xtls-rprx-vision';
  E('ss_basic_udp_sync').value = '1';
  c.apply_hy2_udp_limit();
  assert.equal(E('ss_basic_quic_auto_tr').style.display, 'none');
  E('ss_basic_udp_sync').value = '2';
  E('ss_basic_quic_auto').checked = false;
  c.apply_hy2_udp_limit();
  assert.notEqual(E('ss_basic_quic_auto_tr').style.display, 'none');
  assert.notEqual(E('ss_basic_udp_sync_vision_note').style.display, 'none');
  // Checking ss_basic_quic_auto hides the plain Vision conflict warning and saves '1'.
  E('ss_basic_quic_auto').checked = true;
  c.apply_hy2_udp_limit();
  assert.equal(E('ss_basic_udp_sync_vision_note').style.display, 'none');
  c.posts.length = 0;
  c.save();
  assert.equal(c.posts.pop().ss_basic_quic_auto, '1');
  // Source text no longer claims the server must configure -udp443.
  const asp = fs.readFileSync('shadowsocks/webs/Main_Ss_Content.asp', 'utf8');
  assert(!asp.includes('服务端同步支持'));
  assert(asp.includes('服务端保持普通 xtls-rprx-vision 即可'));
  assert(fs.readFileSync('shadowsocks/res/ss-menu.js', 'utf8').includes('itemNum == 123'));

  // Runtime QUIC auto chips & generation guard.
  const baseRt = {
    ss_runtime_udp_state: 'quic', ss_runtime_udp_token: 'active-500-1-1',
    ss_runtime_udp_probe_token: 'active-500-1-1', ss_runtime_udp_probe: 'ok',
    ss_runtime_exit_generation: '500-1',
  };
  const cases = [
    ['quic_allowed', 'passed', 'gen=500-1 target=cloudflare ver=3 code=200 ms=210 reason=ok time=20:01:00', 'QUIC 已放行', 'H3/200 210ms'],
    ['quic_allowed', 'suspect', 'gen=500-1 target=google ver=0 code=0 ms=0 reason=confirming time=20:02:00', 'QUIC 复核中', 'confirming'],
    ['quic_allowed', 'probe_error', 'gen=500-1 target=none ver=0 code=0 ms=0 reason=rule_drift_abort(ok) time=20:02:30', 'QUIC 已放行 · 探测/控制异常', 'rule_drift_abort'],
    ['prefer_tcp', 'pending', 'gen=500-1 target=none ver=0 code=0 ms=0 reason=initial time=20:00:00', 'QUIC 探测中 · 暂优先 TCP', 'initial'],
    ['prefer_tcp', 'recovering', 'gen=500-1 target=cloudflare ver=3 code=200 ms=190 reason=hysteresis_1 time=20:06:00', 'QUIC 恢复复核 · 暂优先 TCP', 'hysteresis_1'],
    ['prefer_tcp', 'path_failed', 'gen=500-1 target=google ver=0 code=0 ms=0 reason=h3_failed_tcp_ok time=20:03:00', 'QUIC 失败 · 已回退 TCP', 'h3_failed_tcp_ok'],
    ['prefer_tcp', 'node_down', 'gen=500-1 target=none ver=0 code=0 ms=0 reason=h3_and_tcp_failed time=20:04:00', '节点暂不可达', 'h3_and_tcp_failed'],
    ['prefer_tcp', 'probe_error', 'gen=500-1 target=none ver=0 code=0 ms=0 reason=no_http3_tool time=20:05:00', 'QUIC 探测异常 · 暂优先 TCP', 'no_http3_tool'],
    ['prefer_tcp', 'site_error', 'gen=500-1 target=google ver=3 code=403 ms=120 reason=cloudflare:http_403+google:http_403 time=20:05:30', 'QUIC 探测异常 · 暂优先 TCP', 'http_403'],
    ['unavailable', 'unsupported', 'gen=500-1 target=none ver=0 code=0 ms=0 reason=custom_json time=20:00:00', '自动 QUIC 不适用', 'custom_json'],
  ];
  for (const [policy, state, meta, chip, tipPart] of cases) {
    c.udp_runtime = Object.assign({}, baseRt, {
      ss_runtime_quic_policy: policy,
      ss_runtime_quic_state: state,
      ss_runtime_quic_meta: meta,
    });
    c.update_udp_indicator();
    assert(E('ss_state4').innerHTML.includes(chip), `${policy}/${state}: missing ${chip} in ${E('ss_state4').innerHTML}`);
    assert(E('ss_state4').title.includes(tipPart), `${policy}/${state}: missing ${tipPart} in ${E('ss_state4').title}`);
  }
  // Stale generation QUIC meta is discarded.
  c.udp_runtime = Object.assign({}, baseRt, {
    ss_runtime_quic_policy: 'quic_allowed',
    ss_runtime_quic_state: 'passed',
    ss_runtime_quic_meta: 'gen=499-9 target=cloudflare ver=3 code=200 ms=100 reason=ok time=19:59:00',
  });
  c.update_udp_indicator();
  assert(!E('ss_state4').innerHTML.includes('QUIC 已放行'));

  // 5.4.5 UI/UX regressions: compact aligned select widths, dark scrollbars, concise labels & refined callouts.
  const css = fs.readFileSync('shadowsocks/res/shadowsocks.css', 'utf8');
  assert(css.includes('#tablet_1 #ssconf_basic_node,\n#tablet_1 #ss_basic_mode') && css.includes('width: 220px !important;'));
  assert(css.includes('#tablet_2 #ss_basic_udp_sync') && css.includes('width: 260px;'));
  assert(css.includes('color-scheme: dark;') && css.includes('.ss-hint-tag') && css.includes('.ss-field-notice'));
  assert(!asp.includes('DNS劫持（原chromecast功能）'));
  assert(asp.includes('ss-hint-tag') && asp.includes('ss-field-notice'));
});

test('5.5.1 UI: plugin, rule, and core updates never submit removed ss_basic_update_proxy and pause polling while running', () => {
  const {context:c, E} = fixture('VLESS');
  installVlessPair(c);
  c.push_data = c.actualPushData;
  c.showSSLoadingBar = () => {};
  c.confirm = () => true;
  c.requests.length = 0;
  c.applySsPackageUpdate();
  assert.equal(E('ss_apply_plugin_update').disabled, true);
  assert(c.checkss >= 10000);
  const pkgReq = c.requests.filter(r => r.url === '/applydb.cgi?p=ss').pop();
  assert.equal(new URLSearchParams(pkgReq.data).get('ss_basic_update_proxy'), null);
  pkgReq.success('ok');
  assert.equal(E('ss_apply_plugin_update').disabled, false);

  c.requests.length = 0;
  c.updatelist(2);
  const ruleReq = c.requests.filter(r => r.url === '/applydb.cgi?p=ss').pop();
  assert.equal(new URLSearchParams(ruleReq.data).get('ss_basic_update_proxy'), null);
  ruleReq.success('ok');

  c.checkss = 0;
  c.requests.length = 0;
  c.require = (deps, cb) => cb({ confirm: (msg, opts, yes) => yes(1), close: () => {} });
  c.ss_binary_update(2);
  assert(c.checkss >= 10000);
  const coreReq = c.requests.filter(r => r.url === '/applydb.cgi?p=ss').pop();
  assert.equal(new URLSearchParams(coreReq.data).get('ss_basic_update_proxy'), null);
});

test('5.4.9 UI: tool log SS_TOOL_END failure halts countdown refresh and router version check clarifies release mismatch/sha', () => {
  const {context:c, E} = fixture('Trojan');
  c.refresh_udp_runtime = () => {};
  c.count_down_close = () => { c.countdownStarted = (c.countdownStarted || 0) + 1; };
  E('LoadingBar').style.visibility = 'visible';
  c.get_realtime_log();
  c.requests.pop().success('校验失败\nSS_TOOL_END 1\nXU6J03M6\n');
  assert.equal(E('log_content3').value, '校验失败');
  assert(E('ss_command_log_info').textContent.includes('失败'));
  assert(E('ss_command_log_info').textContent.includes('1'));
  assert.equal(c.countdownStarted || 0, 0);

  c.get_realtime_log();
  c.requests.pop().success('全部更新完成\nSS_TOOL_END 0\nXU6J03M6\n');
  assert.equal(E('log_content3').value, '全部更新完成');
  assert(E('ss_command_log_info').textContent.includes('已完成'));
  assert.equal(c.countdownStarted, 1);

  // Router-side version check clarifies actual Release version vs repo version and .sha256 presence.
  c.db_ss.ss_basic_version_local = '5.4.8';
  c.requests.length = 0;
  c.checkSsPackageUpdate();
  const post = c.requests.shift();
  const reqId = new URLSearchParams(post.data).get('ss_update_check_req');
  post.success('ok');
  c.db_ss_runtime = {
    ss_runtime_update_check: `v=1 req=${reqId} state=update_available local=5.4.8 remote=5.5.2 release=5.5.1 tag=v5.5.1 asset=shadowsocks-5.5.1.tar.gz sha=1 via=proxy time=12:00:00`
  };
  c.requests.shift().success();
  assert(E('ss_update_feedback').innerHTML.includes('发现新版本 v5.5.1'));
  assert(E('ss_update_feedback').title.includes('仓库版本 v5.5.2'));
  assert(!E('ss_update_feedback').title.includes('未检测到 .sha256'));
  assert.equal(E('ss_apply_plugin_update').style.display, '');

  // Missing .sha256 is noted in tooltip and API error distinguishes rate limit without fallback.
  c.requests.length = 0;
  c.checkSsPackageUpdate();
  const post2 = c.requests.shift();
  const reqId2 = new URLSearchParams(post2.data).get('ss_update_check_req');
  post2.success('ok');
  c.db_ss_runtime = {
    ss_runtime_update_check: `v=1 req=${reqId2} state=err_api local=5.4.8 remote=- code=429 via=proxy time=12:00:01`
  };
  c.requests.shift().success();
  assert(E('ss_update_feedback').innerHTML.includes('GitHub API 限流 (429)'));
  assert(E('ss_update_feedback').title.includes('未回退直连'));
  assert.equal(E('ss_apply_plugin_update').style.display, 'none');
});

test('5.4.9 UI: Reality defaults fingerprint to chrome, dialog enforces SNI, custom/vmess reject IPv6/empty SNI, dead core hides green QUIC badge', () => {
  const {context:c, E} = fixture('VLESS');
  installVlessPair(c);
  c.ss_node_sel();
  E('ss_node_table_fingerprint').value = '';
  c.reality_change_off('reality');
  assert.equal(E('ss_node_table_fingerprint').value, 'chrome');

  E('ss_basic_v2ray_network_security').id = 'ss_basic_v2ray_network_security';
  E('ss_basic_v2ray_network_security').value = 'reality';
  E('ss_basic_fingerprint').value = '';
  c.verifyFields(E('ss_basic_v2ray_network_security'));
  assert.equal(E('ss_basic_fingerprint').value, 'chrome');

  // Trojan/HY2/AnyTLS dialog add & edit reject empty SNI.
  for (const bin of ['Hysteria2', 'AnyTLS', 'Trojan']) {
    c.Add_profile(); c.tabclickhandler(4); c.trojan_change_off(bin);
    E('ss_node_table_name').value = 'NoSNI';
    E('ss_node_table_server').value = 'node.example.com';
    E('ss_node_table_port').value = '443';
    E('ss_node_table_password').value = 'secret';
    E('ss_node_table_trojan_sni').value = '';
    c.requests.length = 0; c.alerts.length = 0;
    assert.equal(c.add_ss_node_conf('trojan'), false);
    assert.equal(c.requests.length, 0);
    assert(c.alerts[0].includes('SNI'));
  }

  // vmess:// & Custom JSON reject IPv6 and empty TLS SNI, while Custom JSON TLS+WS accepts headers.Host fallback.
  E('ss_basic_v2ray_use_json').checked = true;
  E('ss_basic_v2ray_json').value = vmessLink({...vmessImport, add: '2001:db8::1'});
  assert.equal(c.readXrayForm('ss_basic_'), null);
  E('ss_basic_v2ray_json').value = vmessLink({...vmessImport, net: 'tcp', host: '', sni: '', tls: 'tls'});
  assert.equal(c.readXrayForm('ss_basic_'), null);
  E('ss_basic_v2ray_json').value = JSON.stringify({
    outbounds: [{
      protocol: 'vless',
      settings: {vnext: [{address: '2001:db8::1', port: 443, users: [{id: 'u'}]}]},
      streamSettings: {network: 'tcp', security: 'tls', tlsSettings: {serverName: 'a.example'}}
    }]
  });
  assert.equal(c.readXrayForm('ss_basic_'), null);
  E('ss_basic_v2ray_json').value = JSON.stringify({
    outbounds: [{
      protocol: 'vless',
      settings: {vnext: [{address: 'node.example', port: 443, users: [{id: 'u'}]}]},
      streamSettings: {network: 'ws', security: 'tls', tlsSettings: {}, wsSettings: {headers: {Host: 'ws.example'}}}
    }]
  });
  assert.notEqual(c.readXrayForm('ss_basic_'), null);

  // Dead core (udp_probe=fail) never displays green 'QUIC 已放行'; core_down displays crit chip.
  c.udp_runtime = {
    ss_runtime_udp_state: 'quic', ss_runtime_udp_token: 'active-600-1-1',
    ss_runtime_udp_probe_token: 'active-600-1-1', ss_runtime_udp_probe: 'fail',
    ss_runtime_exit_generation: '600-1',
    ss_runtime_quic_policy: 'quic_allowed', ss_runtime_quic_state: 'passed',
    ss_runtime_quic_meta: 'gen=600-1 target=cloudflare ver=3 code=200 ms=100 reason=ok time=20:00:00'
  };
  c.update_udp_indicator();
  assert(!E('ss_state4').innerHTML.includes('QUIC 已放行'));
  assert(E('ss_state4').innerHTML.includes('QUIC 状态待核心恢复'));

  c.udp_runtime.ss_runtime_quic_policy = 'prefer_tcp';
  c.udp_runtime.ss_runtime_quic_state = 'core_down';
  c.update_udp_indicator();
  assert(E('ss_state4').innerHTML.includes('核心异常 · QUIC 已回退 TCP'));
});

test('5.5.1 UI: P2-A status renders kernel-only core, session traffic, free memory readout, vertical DNS mode, exception banners, and off bar', () => {
  const {context:c, E} = fixture('VLESS');
  installVlessPair(c);
  c.db_ss.ss_basic_enable = '1';
  c.db_ss.ss_basic_mode = '2';
  c.db_ss.ssconf_basic_name_1 = 'Tokyo-Reality';
  c.setStatusPower(false);

  // Healthy Xray snapshot with session traffic (100M / 2.2G), memory (27.1M / 86M 空闲), TCP 1428, and DNS mode.
  c.udp_runtime = {
    ss_runtime_active_node: '1',
    ss_runtime_exit_generation: '900-1',
    ss_runtime_exit_snapshot: 'v=1 gen=900-1 cn_ip=114.242.19.82 fg_ip=104.28.210.14 time=19:42:08 tool=ss-curl cn=bili:ok fg=dual:ok fg_fail=0',
    ss_runtime_core_snapshot: 'v=1 gen=900-1 core=Xray ver=26.6.1 state=ok alive=1 tcp3333=1 socks23456=1 rss_kb=27750 free_kb=88064 limit_mb=60 up_s=223200 log_err=0 tcp_pkts=1428 tx_b=104857600 rx_b=2362232012 time=19:42:08',
    ss_runtime_udp_state: 'quic', ss_runtime_udp_probe: 'ok', ss_runtime_udp_pkts: '83',
    ss_runtime_dns_state: 'default', ss_runtime_dns_fastlookup: 'on',
    ss_runtime_dns_mode: 'ChinaDNS-NG', ss_runtime_dns_query_state: 'ready'
  };
  c.showExitAddresses(c.udp_runtime);
  c.update_core_indicator();
  c.update_udp_indicator();
  c.update_dns_indicator();
  c.update_p2a_connectors();
  c.update_status_banner();

  assert.equal(E('ss_core_name').innerHTML, 'Xray');
  assert(!E('ss_core_name').innerHTML.includes('VLESS'));
  assert.equal(E('ss_core_ver').innerHTML, 'v26.6.1');
  assert.equal(E('ss_core_uptime').innerHTML, '2d 14h');
  assert.equal(E('ss_core_tx').innerHTML, '100M');
  assert.equal(E('ss_core_rx').innerHTML, '2.2G');
  assert(E('ss_core_mem').innerHTML.includes('27.1M / 86M 空闲') && !E('ss_core_mem').innerHTML.includes('剩'));
  assert.equal(E('ss_core_status').innerHTML, '运行中');
  assert.equal(E('ss_core_alerts').style.display, 'none');
  assert.equal(E('ss_active_node_name').innerHTML, 'Tokyo-Reality');
  assert(E('ss_state5').innerHTML.includes('UDP/53') && E('ss_state5').innerHTML.includes('fastlookup') && E('ss_state5').innerHTML.includes('ChinaDNS-NG'));
  assert(E('ss_state4').innerHTML.includes('1428') && E('ss_state4').innerHTML.includes('83'));
  assert.equal(E('ss_status_banner').style.display, 'none');

  // Switching dropdown without applying must NOT trigger any unapplied-switch banner (user explicitly passed on it).
  E('ssconf_basic_node').value = '2';
  c.update_status_banner();
  assert.equal(E('ss_status_banner').style.display, 'none');

  // Core warning (memory >= 80% of 60MiB + log error) shows warn banner and 日志报错 pill.
  c.udp_runtime.ss_runtime_core_snapshot = 'v=1 gen=900-1 core=Xray ver=26.6.1 state=warn alive=1 tcp3333=1 socks23456=1 rss_kb=53452 free_kb=25600 limit_mb=60 up_s=3600 log_err=1 tcp_pkts=100 tx_b=1048576 rx_b=2097152 time=19:43:00';
  c.update_core_indicator(); c.update_status_banner();
  assert.equal(E('ss_core_status').innerHTML, '运行告警');
  assert(E('ss_core_alerts').innerHTML.includes('日志报错'));
  assert.equal(E('ss_status_banner').style.display, '');
  assert(E('ss_status_banner').className.includes('ss-banner-warn') && E('ss_status_banner').innerHTML.includes('错误日志非空'));

  // Dead core (alive=0, tcp3333=0) shows critical banner, :3333 丢失 pill, and dashed red connector.
  c.udp_runtime.ss_runtime_core_snapshot = 'v=1 gen=900-1 core=HY2 ver=2.14.1 state=crit alive=0 tcp3333=0 socks23456=0 rss_kb=0 free_kb=90112 limit_mb=0 up_s=0 log_err=1 tcp_pkts=0 tx_b=0 rx_b=0 time=19:44:00';
  c.update_core_indicator(); c.update_p2a_connectors(); c.update_status_banner();
  assert.equal(E('ss_core_name').innerHTML, 'HY2');
  assert.equal(E('ss_core_status').innerHTML, '进程异常');
  assert(E('ss_core_alerts').innerHTML.includes(':3333 丢失'));
  assert(E('ss_status_banner').className.includes('ss-banner-crit') && E('ss_status_banner').innerHTML.includes('TCP/3333 监听丢失'));
  assert.equal(E('ss_conn_1_line').getAttribute('stroke-dasharray'), '4 3');

  // Foreign probe failure shows critical foreign unreachable banner when core is healthy.
  c.udp_runtime.ss_runtime_core_snapshot = 'v=1 gen=900-1 core=HY2 ver=2.14.1 state=ok alive=1 tcp3333=1 socks23456=1 rss_kb=22528 free_kb=92160 limit_mb=0 up_s=900 log_err=0 tcp_pkts=50 tx_b=5242880 rx_b=15728640 time=19:45:00';
  c.update_core_indicator();
  c.checkss = 0; c.requests.length = 0;
  c.get_ss_status_data();
  c.db_ss_basic_enable = {ss_basic_enable: '1'};
  c.requests[0].success();
  c.requests[1].success(['国外链接 【2026-12-31 19:45:01】 X', '国内链接 【2026-12-31 19:45:01】 ✓ 14 ms']);
  assert(E('ss_status_banner').className.includes('ss-banner-crit') && E('ss_status_banner').innerHTML.includes('国外代理不可达'));
  assert.equal(E('ss_conn_fg_path').getAttribute('stroke-dasharray'), '4 3');
  assert(E('ss_fg_pip').className.includes('pip-crit'));

  // Off state collapses topology body and hides banner cleanly.
  c.setStatusPower(true);
  assert.equal(E('ss_status_off').style.display, 'flex');
  assert.equal(E('ss_p2a_body').style.display, 'none');
  assert.equal(E('ss_status_banner').style.display, 'none');
});

console.log(JSON.stringify({ completeSaveRegressions: passed }));
