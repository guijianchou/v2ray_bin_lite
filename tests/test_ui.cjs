const fs = require('fs'), vm = require('vm'), assert = require('assert');
const source = fs.readFileSync('shadowsocks/webs/Main_Ss_Content.asp', 'utf8');
const menu = fs.readFileSync('shadowsocks/res/ss-menu.js', 'utf8').replace(/<%[\s\S]*?%>/g,'');
new vm.Script(menu);
let blocks=0;
for(const m of source.replace(/<%[\s\S]*?%>/g,'').matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/gi)) {
 if(!m[1].trim()) continue;
 new vm.Script(m[1].replace(/<%[\s\S]*?%>/g,'')); blocks++;
}
function body(name) {
 const re = new RegExp('^function '+name+'\\([^\\n]*\\) \\{[\\s\\S]*?^\\}', 'm');
 const match=source.match(re); assert(match, name); return match[0];
}
const elements={};
function element(id,value='') {
 return elements[id]={value,checked:false,disabled:false,style:{},attrs:{},setAttribute(k,v){this.attrs[k]=v;},getAttribute(k){return this.attrs[k]||null;},removeAttribute(k){delete this.attrs[k]},focus(){this.focused=true;}};
}
const shown={};
const ctx={E:id=>elements[id],$:{trim:s=>s.trim()},showhide:(id,on)=>shown[id]=on,db_ss:{},Number};
vm.createContext(ctx);
vm.runInContext(['check_ssh_port_input','update_ssh_bypass_form','is_retired_koolgame_node','hasLegacyHy2Snapshot','is_hy2_node','apply_hy2_udp_limit','updateHy2GlobalForm'].map(body).join('\n'),ctx);
element('ss_basic_ssh_port');element('ss_basic_ssh_bypass');
for(const port of ['1','22','2222','65535',' 2222 ','']) {
 elements.ss_basic_ssh_port.value=port; assert(ctx.check_ssh_port_input(),port);
 assert.equal(elements.ss_basic_ssh_port.attrs['aria-invalid'],'false');
}
assert.equal(elements.ss_basic_ssh_port.value,'22');
for(const port of ['0','65536','022','22,2222','22-23','2e2','-22','22;echo test']) {
 elements.ss_basic_ssh_port.value=port; assert.equal(ctx.check_ssh_port_input(),false,port);
 assert.equal(shown.ss_basic_ssh_port_tip,true);
}
ctx.update_ssh_bypass_form();assert.equal(elements.ss_basic_ssh_port.disabled,true);
elements.ss_basic_ssh_bypass.checked=true;ctx.update_ssh_bypass_form();assert.equal(elements.ss_basic_ssh_port.disabled,false);
element('ssconf_basic_node','1');const udp=element('ss_basic_udp_sync','3');
const protocol=element('ss_basic_trojan_binary','Hysteria2');
ctx.db_ss.ssconf_basic_trojan_binary_1='Trojan';ctx.apply_hy2_udp_limit();
assert.equal(udp.value,'0');assert.equal(udp.disabled,true);assert.equal(shown.ss_basic_udp_sync_hy2_note,true);
// User explicitly retains save=0 while Hysteria2 is selected.
const inputList=source.match(/var params_input = (\[[^\n]+\]);/)[1];
const fields=vm.runInNewContext(inputList);assert(fields.includes('ss_basic_ssh_port'));assert(fields.includes('ss_basic_udp_sync'));
assert(source.includes('dbus[params_input[i]] = E(params_input[i]).value;'));
const payload={};for(const field of fields){if(elements[field])payload[field]=elements[field].value;}
assert.equal(payload.ss_basic_udp_sync,'0');
ctx.db_ss.ssconf_basic_trojan_binary_1='Hysteria2';protocol.value='Trojan';ctx.apply_hy2_udp_limit();
assert.equal(udp.disabled,false);assert.equal(udp.value,'3'); // existing within-page switch-back behavior is retained
protocol.value='Hysteria2';
ctx.db_ss.ssconf_basic_v2ray_use_json_1='0';
assert.equal(ctx.is_hy2_node(),false); // stale hidden selector cannot classify VLESS as HY2
delete ctx.db_ss.ssconf_basic_v2ray_use_json_1;
delete ctx.db_ss.ssconf_basic_trojan_binary_1;
assert.equal(ctx.is_hy2_node(),false); // same guard for plain SS
for(const id of ['ss_basic_hy2_obfs_type','ss_basic_hy2_cc_mode'])element(id);
ctx.db_ss.ssconf_basic_trojan_binary_1='Hysteria2';
elements.ss_basic_hy2_obfs_type.value='gecko';elements.ss_basic_hy2_cc_mode.value='brutal';ctx.updateHy2GlobalForm();
assert(shown.ss_basic_hy2_obfs_password_span&&shown.ss_basic_hy2_gecko_span&&shown.ss_basic_hy2_bandwidth_span);assert.equal(shown.ss_basic_hy2_bbr_profile_span,false);
assert.equal(shown.ss_basic_hy2_bandwidth_down_tr,true);
elements.ss_basic_hy2_obfs_type.value='';elements.ss_basic_hy2_cc_mode.value='bbr';ctx.updateHy2GlobalForm();
assert.equal(shown.ss_basic_hy2_gecko_span,false);assert.equal(shown.ss_basic_hy2_bandwidth_span,false);assert.equal(shown.ss_basic_hy2_bbr_profile_span,true);
assert.equal(shown.ss_basic_hy2_bandwidth_down_tr,false);
protocol.value='Trojan';ctx.updateHy2GlobalForm();
for(const [id, visible] of Object.entries(shown).filter(([id])=>id.startsWith('ss_basic_hy2_')))assert.equal(visible,false,id);
const account=source.slice(source.indexOf('<div id="tablet_1"'),source.indexOf('<!-- 节点面板 -->'));
const global=source.slice(source.indexOf('<div id="tablet_2"'),source.indexOf('<!--=====tablet_3=====-->'));
assert(account.includes('id="ss_basic_hy2_settings_tr"'));assert(!global.includes('id="ss_basic_hy2_settings_tr"'));
assert(account.indexOf('id="trojan_sni_basic_tr"')<account.indexOf('id="ss_basic_hy2_settings_tr"'));
const hy2Rows=[...account.matchAll(/<tr id="(ss_basic_hy2_[^"]+)" class="ss-hy2-row"[^>]*>([\s\S]*?)<\/tr>/g)];
assert.equal(hy2Rows.length,9);
for(const [,id,html] of hy2Rows){assert(html.includes('<th>'),id);assert(html.includes('<td>'),id);assert(!html.includes('<tr'),id);}
assert(!account.includes('class="ss-hy2"'));
assert.equal((source.match(/<colgroup><col class="ss-label-column"/g)||[]).length,5);
assert.equal((source.match(/id="ss_basic_hy2_global_json"/g)||[]).length,1);
assert(global.includes('id="ss_basic_ssh_port"'));
assert(!global.includes('id="ss_basic_ssh_port_note"'));
assert(global.includes('onclick="openssHint(121)"'));
assert(menu.includes('_caption = "SSH端口跳过";'));
assert(source.includes('"ss_basic_dns_hijack", "ss_basic_ssh_bypass"'));
assert(!source.includes('ss_online_action'));assert(!menu.includes('action == 13'));assert(!menu.includes('订阅'));
assert(!source.includes('id="ss_basic_update_proxy"'));
assert(source.includes('id="ss_status_shell"') && source.includes('id="ss_core_mem"') && source.includes('id="ss_core_tx"') && source.includes('id="ss_core_rx"'));
assert(source.includes('id="ss_apply_plugin_update"'));assert(source.includes('function applySsPackageUpdate'));
assert(source.includes('guijianchou/v2ray_bin_lite'));assert(!source.includes('cary-sas/v2ray_bin/main/380_armv5_packge'));
assert(source.includes('function add_ss_node_conf'));assert(source.includes('function edit_ss_node_conf'));assert(source.includes('function remove_conf_table'));assert(source.includes('function download_SS_node'));
assert(/\b9:\s*"恢复配置"/.test(menu));
assert(!source.includes('id="ss_state4_more"') && !source.includes('id="ss_state5_more"'));
const css = fs.readFileSync('shadowsocks/res/shadowsocks.css', 'utf8');
assert(css.includes('#FormTitle .apply_gen') && css.includes('background: transparent !important;'));
assert(css.includes('#ss_status1[data-off="true"] #ss_status_off') && css.includes('#ss_status1 .ss-p2a-grid'));
assert(css.includes('#ss_status1 #ss_exit_foreign[data-state="ready"]') && css.includes('#ss_status1 #ss_exit_domestic[data-state="ready"]'));
console.log(JSON.stringify({inlineScriptsCompiled:blocks,sshPortCases:14,udpForcedOffSave:'passed',hy2VisibilityAndSubforms:'passed',hy2SiblingRows:hy2Rows.length,sharedColumnTables:5}));
