const fs = require('fs'), vm = require('vm'), assert = require('assert');
const source = fs.readFileSync('shadowsocks/webs/Main_SsLocal_Content.asp', 'utf8');
const scripts = [...source.replace(/<%[\s\S]*?%>/g, '').matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/gi)].map(m=>m[1]).join('\n');
function fixture(plugin, enabled=true) {
  const elements={}, E=id=>elements[id]||=( {value:'',checked:false,style:{}} );
  const c={E,db_ss:{ss_local_enable:enabled?'1':'0',ss_local_v2ray_plugin:plugin,ss_local_v2ray_plugin_opts:'obfs=http;obfs-host=example.com'},alerts:[],posts:[],alert:m=>c.alerts.push(m),showhide:(id,on)=>E(id).style.display=on?'':'none'};
  vm.createContext(c);vm.runInContext(scripts,c);c.push_data=p=>c.posts.push(p);c.conf2obj();c.update_visibility();return {c,E};
}
assert.match(source, /<option[^>]*value="1"[^>]*disabled[^>]*>/);
for(const plugin of ['0','2']) {const {c}=fixture(plugin);c.save();assert.equal(c.posts.length,1);assert.equal(c.posts[0].ss_local_v2ray_plugin,plugin);}
{const {c,E}=fixture('1');assert.equal(E('ss_local_v2ray_plugin').value,'1');assert.equal(E('ss_local_plugin_note').style.display,'');c.save();assert.equal(c.posts.length,0);assert(c.alerts[0].includes('不提供 v2ray-plugin'));assert.equal(E('ss_local_v2ray_plugin').value,'1');}
{const {c,E}=fixture('1');E('ss_local_enable').checked=false;c.save();assert.equal(c.posts[0].ss_local_enable,'0');assert.equal(c.posts[0].ss_local_v2ray_plugin,'1');}
{const {c,E}=fixture('1');E('ss_local_v2ray_plugin').value='2';c.update_visibility();c.save();assert.equal(c.posts[0].ss_local_v2ray_plugin,'2');assert.equal(E('ss_local_plugin_note').style.display,'none');}
console.log(JSON.stringify({socks5UiChecks:6}));
