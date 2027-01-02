<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN" "http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd">
<html xmlns="http://www.w3.org/1999/xhtml">
<head>
<meta http-equiv="X-UA-Compatible" content="IE=Edge"/>
<meta http-equiv="Content-Type" content="text/html; charset=utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<meta HTTP-EQUIV="Pragma" CONTENT="no-cache"/>
<meta HTTP-EQUIV="Expires" CONTENT="-1"/>
<link rel="shortcut icon" href="images/favicon.png"/>
<link rel="icon" href="images/favicon.png"/>
<title>【Shadowsocks】</title>
<link rel="stylesheet" type="text/css" href="index_style.css"/>
<link rel="stylesheet" type="text/css" href="form_style.css"/>
<link rel="stylesheet" type="text/css" href="usp_style.css"/>
<link rel="stylesheet" type="text/css" href="css/element.css">
<link rel="stylesheet" type="text/css" href="/device-map/device-map.css">
<link rel="stylesheet" type="text/css" href="/res/shadowsocks.css">
<link rel="stylesheet" type="text/css" href="/res/ss-tables.css">
<link rel="stylesheet" type="text/css" href="/res/layer/theme/default/layer.css">
<style type="text/css">
	/* Merlin 静态资源不能统一追加查询参数。关键弹窗布局放在页面内，避免升级后
	   浏览器仍命中旧 shadowsocks.css 时退回 absolute 定位并被空节点面板裁切。 */
	#FormTitle {
		overflow: visible !important;
	}
	#vpnc_settings.contentM_qis {
		display: none;
		position: fixed !important;
		z-index: 1000 !important;
		top: 50% !important;
		left: 50% !important;
		width: 650px !important;
		max-width: calc(100vw - 24px) !important;
		max-height: calc(100vh - 24px) !important;
		height: auto !important;
		margin: 0 !important;
		overflow-x: hidden !important;
		overflow-y: auto !important;
		box-sizing: border-box !important;
		-webkit-transform: translate(-50%, -50%) !important;
		transform: translate(-50%, -50%) !important;
		-webkit-overflow-scrolling: touch;
	}
	#vpnc_settings > table,
	#vpnc_settings .FormTable {
		width: 100%;
		table-layout: fixed;
	}
	#vpnc_settings .FormTable th { width: 35%; overflow-wrap: anywhere; }
	#vpnc_settings .FormTable input,
	#vpnc_settings .FormTable select,
	#vpnc_settings .FormTable textarea {
		max-width: calc(100% - 4px);
		box-sizing: border-box;
	}
	#ss_uri_import_tr .ss-uri-import-bar { display: flex; flex-direction: column; gap: 6px; }
	#ss_uri_import_tr .ss-uri-import-input { width: 100% !important; min-height: 44px; resize: vertical; font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; font-size: 11.5px; line-height: 1.4; padding: 4px 6px; }
	#ss_uri_import_tr .ss-uri-import-actions { display: flex; gap: 6px; align-items: center; }
	#ss_uri_import_tr .ss-uri-import-actions .button_gen { height: 24px; line-height: 22px; padding: 0 10px; font-size: 11.5px; }
	#ss_uri_import_tr .ss-uri-import-feedback { margin-top: 6px; font-size: 11.5px; line-height: 1.45; word-break: break-word; }
	#ss_uri_import_tr .ss-uri-import-feedback.is-ok .ss-uri-fb-main { color: #6ad392; font-weight: 600; }
	#ss_uri_import_tr .ss-uri-import-feedback.is-warn .ss-uri-fb-main { color: #e5b74e; font-weight: 600; }
	#ss_uri_import_tr .ss-uri-import-feedback.is-err .ss-uri-fb-main { color: #f07c7c; font-weight: 600; }
	#ss_uri_import_tr .ss-uri-import-feedback.is-info .ss-uri-fb-main { color: #9eb0b8; }
	#ss_uri_import_tr .ss-uri-fb-note { color: #c7d4da; margin-top: 2px; }
	/* 同步保证浏览器缓存旧 shadowsocks.css 时，新版 P2-A 三段拓扑状态栏与检查更新样式仍完整对齐 */
	#ss_status_shell { background: #37464d; border: 1px solid rgba(255,255,255,.085); border-radius: 10px; box-shadow: inset 0 1px 0 rgba(255,255,255,.045), 0 8px 24px rgba(0,0,0,.20); overflow: hidden; box-sizing: border-box; margin-bottom: 10px; }
	#ss_switch_show .ss-p2a-head { display: flex; align-items: center; justify-content: space-between; background: #2b3940; padding: 8px 14px; border-bottom: 1px solid rgba(107,143,163,.55); }
	#ss_switch_show .ss-p2a-title { font-size: 12px; font-weight: 600; letter-spacing: .04em; color: #d2dce0; }
	#ss_switch_show .ss-p2a-head-actions { display: inline-flex; align-items: center; gap: 6px; }
	#FormTitle #ss_status_shell .ss-head-btn, #FormTitle #ss_status_shell .ss-ctrl-btn-xs { display: inline-flex; align-items: center; justify-content: center; height: 22px !important; padding: 0 8px !important; font-size: 11px !important; line-height: 1 !important; border-radius: 5px !important; text-decoration: none; white-space: nowrap; }
	#FormTitle #ss_status_shell .ss-ctrl-btn { display: inline-flex; align-items: center; justify-content: center; height: 25px !important; padding: 0 10px !important; font-size: 11.5px !important; line-height: 1 !important; border-radius: 5px !important; white-space: nowrap; }
	#ss_switch_show .ss-ctrl-bar { display: flex; flex-wrap: wrap; align-items: center; gap: 8px 11px; padding: 9px 14px; border-bottom: 1px solid rgba(255,255,255,.055); }
	#ss_switch_show .ss-ctrl-label { font-size: 12.5px; color: #9eb0b8 !important; border-bottom: none; }
	#ss_switch_show .ss-service-switch { display: inline-flex; align-items: center; gap: 7px; min-height: 22px; font-size: 12.5px; font-weight: 500; color: #f2f6f8; cursor: pointer; }
	#ss_switch_show .ss-switch-track { display: inline-block; position: relative; width: 32px; height: 17px; box-sizing: border-box; border: 1px solid rgba(158,176,184,.45); border-radius: 17px; background: #2b3940 !important; }
	#ss_switch_show input:checked + .ss-switch-track { background: #1d7cad !important; border-color: rgba(134,215,255,.65); }
	#ss_switch_show .ss-vsep { width: 1px; height: 13px; background: rgba(255,255,255,.085); }
	#ss_switch_show .ss-ver { font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; font-size: 12px; color: #9eb0b8 !important; }
	.ss-dot-status { display: inline-flex; align-items: center; gap: 5px; font-size: 11.5px; font-weight: 500; white-space: nowrap; line-height: 1.3; }
	.ss-dot-status::before { content: ""; width: 6px; height: 6px; border-radius: 999px; background: currentColor; flex: 0 0 auto; }
	.ss-dot-status.st-ok { color: #68bf8a; } .ss-dot-status.st-warn { color: #e5b74e; } .ss-dot-status.st-crit { color: #f28b82; } .ss-dot-status.st-info { color: #66b8e0; } .ss-dot-status.st-idle { color: #7b909a; }
	.ss-dot-status.st-pulse::before { background: transparent; box-shadow: inset 0 0 0 1.5px currentColor; }
	#ss_status1 { display: block; padding: 0; border-top: none; }
	#ss_status1 .ss-banner { display: flex; align-items: center; justify-content: space-between; gap: 10px; padding: 7px 14px; font-size: 12px; line-height: 1.45; border-bottom: 1px solid rgba(255,255,255,.055); }
	#ss_status1 .ss-banner-crit { background: rgba(242,139,130,.13); border-left: 3px solid #f28b82; color: #ffd9d6; }
	#ss_status1 .ss-banner-warn { background: rgba(229,183,78,.11); border-left: 3px solid #e5b74e; color: #f6e0a8; }
	#ss_status1 .ss-banner-info { background: rgba(102,184,224,.11); border-left: 3px solid #66b8e0; color: #d6eef9; }
	#ss_status1 .ss-off-bar { display: flex; align-items: center; justify-content: space-between; gap: 10px; padding: 12px 14px; font-size: 12px; color: #9eb0b8; }
	#ss_status1[data-off="true"] #ss_p2a_body, #ss_status1[data-off="true"] #ss_status_banner { display: none !important; }
	#ss_status1[data-off="true"] #ss_status_off { display: flex !important; }
	#ss_status1 .ss-p2a-body { padding: 10px 14px 11px; }
	#ss_status1 .ss-p2a-grid { display: grid; grid-template-columns: 176px 20px 176px 22px minmax(0, 1fr); align-items: stretch; }
	#ss_status1 .ss-p2a-conn { display: flex; align-items: center; justify-content: center; }
	#ss_status1 .ss-p2a-conn svg { width: 100%; height: 100%; display: block; }
	#ss_status1 .ss-p2a-exits { display: grid; grid-template-rows: 1fr auto; gap: 7px; min-width: 0; }
	#ss_status1 .ss-mcard { border-radius: 7px; background: rgba(20,30,36,.34); border: 1px solid rgba(255,255,255,.055); padding: 9px 11px; display: flex; flex-direction: column; gap: 7px; min-width: 0; box-sizing: border-box; }
	#ss_status1 .ss-mcard.is-warn { border-color: rgba(229,183,78,.42); background: rgba(229,183,78,.06); }
	#ss_status1 .ss-mcard.is-crit { border-color: rgba(242,139,130,.46); background: rgba(242,139,130,.08); }
	#ss_status1 .ss-exit-card-fg { padding: 8px 11px; gap: 5px; }
	#ss_status1 .ss-exit-card-cn { padding: 7px 11px; gap: 4px; }
	#ss_status1 .ss-mcard-head, #ss_status1 .ss-hero, #ss_status1 .ss-up-line, #ss_status1 .ss-traffic-row { display: flex; align-items: center; justify-content: space-between; gap: 6px; min-width: 0; }
	#ss_status1 .ss-mcard-k { font-size: 11px; font-weight: 600; color: #7b909a !important; border-bottom: none; white-space: nowrap; }
	#ss_status1 .ss-mid-block { display: flex; flex-direction: column; gap: 4px; min-width: 0; }
	#ss_status1 .ss-hero-val { font-size: 15px; font-weight: 600; color: #f2f6f8; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
	#ss_status1 .ss-hero-mono { font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; font-variant-numeric: tabular-nums; }
	#ss_status1 .ss-hero-crit { color: #f28b82; font-size: 13px; font-weight: 500; }
	#ss_status1 .ss-hero-idle { color: #7b909a; font-size: 13px; font-weight: 400; }
	#ss_status1 .ss-core-ver, #ss_status1 .ss-check-time { font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; font-size: 11px; color: #7b909a; font-variant-numeric: tabular-nums; white-space: nowrap; }
	#ss_status1 .ss-up-line, #ss_status1 .ss-traffic-row { font-size: 11.5px; color: #9eb0b8; }
	#ss_status1 .ss-up-val, #ss_status1 .ss-traffic-v { font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; color: #d2dce0; font-variant-numeric: tabular-nums; }
	#ss_status1 .ss-traffic-band { display: flex; flex-direction: column; gap: 3px; padding-top: 7px; border-top: 1px solid rgba(255,255,255,.055); margin-top: 2px; }
	#ss_status1 .ss-core-foot { display: flex; flex-direction: column; gap: 5px; padding-top: 6px; border-top: 1px solid rgba(255,255,255,.055); margin-top: auto; }
	#ss_status1 .ss-node-bold { font-size: 13.5px; font-weight: 700; color: #f2f6f8; line-height: 1.3; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
	#ss_status1 .ss-mode-line { font-size: 11.5px; color: #9eb0b8; line-height: 1.3; }
	#ss_status1 .ss-dns-stack { display: flex; flex-direction: column; align-items: flex-start; gap: 4px; padding-top: 7px; border-top: 1px solid rgba(255,255,255,.055); margin-top: 2px; }
	#ss_status1 .ss-dot-pill, #ss_status1 .ss-mpill { display: inline-flex; align-items: center; gap: 5px; height: 19px; padding: 0 7px; border-radius: 4px; background: rgba(255,255,255,.045); border: 1px solid rgba(255,255,255,.055); font-size: 11px; color: #d2dce0; white-space: nowrap; font-variant-numeric: tabular-nums; line-height: 1; }
	#ss_status1 .ss-dot-pill::before { content: ""; width: 5px; height: 5px; border-radius: 999px; background: #68bf8a; flex: 0 0 auto; }
	#ss_status1 .ss-dot-pill.dot-idle::before { background: #7b909a; } #ss_status1 .ss-dot-pill.dot-idle { color: #7b909a; }
	#ss_status1 .ss-dot-pill.dot-warn, #ss_status1 .ss-mpill.is-warn { background: rgba(229,183,78,.12); border-color: rgba(229,183,78,.32); color: #e5b74e; } #ss_status1 .ss-dot-pill.dot-warn::before { background: #e5b74e; }
	#ss_status1 .ss-dot-pill.dot-crit, #ss_status1 .ss-mpill.is-crit { background: rgba(242,139,130,.13); border-color: rgba(242,139,130,.34); color: #f28b82; } #ss_status1 .ss-dot-pill.dot-crit::before { background: #f28b82; }
	#ss_status1 .ss-exit-badge { display: inline-flex; align-items: center; gap: 5px; font-size: 11px; font-weight: 600; color: #9eb0b8 !important; border-bottom: none; white-space: nowrap; }
	#ss_status1 .ss-exit-pip { width: 5px; height: 5px; border-radius: 999px; } #ss_status1 .pip-fg { background: #66b8e0; } #ss_status1 .pip-cn { background: #6ac4cc; } #ss_status1 .pip-crit { background: #f28b82; }
	#ss_status1 .ss-exit-reading { display: inline-flex; align-items: center; gap: 7px; white-space: nowrap; }
	#ss_status1 .ss-foot-row { display: flex; flex-wrap: wrap; align-items: center; gap: 5px; padding-top: 5px; border-top: 1px solid rgba(255,255,255,.055); margin-top: auto; }
	#ss_status1 .ss-fg-pills { display: flex; flex-wrap: wrap; align-items: center; gap: 5px; }
	#FormTitle .apply_gen { background: transparent !important; background-color: transparent !important; border: 0 !important; box-shadow: none !important; }
	#FormTitle #apply_button.apply_gen { margin-top: 14px; padding: 12px 0 6px; border-top: 1px solid rgba(255, 255, 255, .055) !important; }
	#FormTitle #loading_icon.apply_gen { margin-top: 0; padding: 0; }
</style>
<script type="text/javascript" src="/state.js"></script>
<script type="text/javascript" src="/popup.js"></script>
<script type="text/javascript" src="/validator.js"></script>
<script type="text/javascript" src="/js/jquery.js"></script>
<script type="text/javascript" src="/general.js"></script>
<script type="text/javascript" src="/switcherplugin/jquery.iphone-switch.js"></script>
<script type="text/javascript" src="/client_function.js"></script>
<script type="text/javascript" src="/help.js"></script>
<script type="text/javascript" src="/res/ss-menu.js"></script>
<script type="text/javascript" src="/dbconf?p=ss&v=<% uptime(); %>"></script>
<script>
var isMenuopen = 0;
var noChange2 = 0;
var node_global_max = 0;
var myid;
var checkss = 0;
var poped = 0;
var x = 5;

function mount_node_dialog() {
	var dialog = E("vpnc_settings");
	var owner = document.forms["form"];
	if (dialog && owner && dialog.parentNode !== owner) {
		owner.appendChild(dialog);
	}
}

function init() {
	mount_node_dialog();
	show_menu(menu_hook);
	update_ss_ui(db_ss);
	setStatusPower(db_ss.ss_basic_enable === "0");
	loadAllConfigs();
	decode_show();
	update_ssh_bypass_form();
	toggle_func();
	version_show();
	hook_event();
	detect();
	refresh_udp_runtime();
	setTimeout("get_ss_status_data()", 500);
}

function hide_elem(){
	E("head_illustrate").style.display = "none";
	if (E("ss_status_shell")) E("ss_status_shell").style.display = "none";
	E("ss_switch_show").style.display = "none";
	E("ss_status1").style.display = "none";
	E("tablets").style.display = "none";
	E("tablet_1").style.display = "none";
	E("apply_button").style.display = "none";
}

function detect(){
	var jff2_scripts="<% nvram_get("jffs2_scripts"); %>";
	var sw_mode="<% nvram_get("sw_mode"); %>";
	var dnsfilter_enable="<% nvram_get("dnsfilter_enable"); %>";
	var fw_version="<% nvram_get("extendno"); %>";
	var fw_version=parseFloat("<% nvram_get("extendno"); %>".split("X")[1]).toFixed(1);
	if(jff2_scripts != 1){ //没有开启 JFFS scripts选项
		hide_elem();
		E("warn_msg_1").style.display = "";
		$('#warn_msg_1').html('<h2><font color="#FF9900">错误！</font></h2><h2>【Shadowsocks】插件不可用！因为你没有开启Enable JFFS custom scripts and configs选项！</h2><h2>请前往【系统管理】-<a href="Advanced_System_Content.asp"><u><em>【系统设置】</em></u></a>开启此选项再使用软件中心！！</h2>');
	}
	if(sw_mode != 1){ //使用的不是路由模式
		hide_elem();
		E("warn_msg_1").style.display = "";
		$('#warn_msg_1').html('<h2><font color="#FF9900">错误！</font></h2><h2>【Shadowsocks】插件不可用！因为你的设备工作在非路由模式下！</h2><h2>请前往【系统管理】-<a href="Advanced_OperationMode_Content.asp"><u><em>【操作模式】</em></u></a>中选择无线路由器模式！才能正常使用本插件！</h2>');
	}
	if(dnsfilter_enable == 1){ //开启了DNSFilter
		hide_elem();
		E("warn_msg_1").style.display = "";
		$('#warn_msg_1').html('<h2><font color="#FF9900">错误！</font></h2><h2>【Shadowsocks】插件不可用！因为开启了DNS过滤！</h2><h2>请前往【智能网络卫士】-<a href="DNSFilter.asp"><u><em>【DNS Filtering】</em></u></a>中关闭DNS过滤！才能正常使用本插件！</h2>');
	}
	if(fw_version < 7.2){ //固件版本过低，不兼容
		hide_elem();
		E("warn_msg_1").style.display = "";
		$('#warn_msg_1').html('<h2><font color="#FF9900">错误！</font></h2><h2>【Shadowsocks】插件不可用！因为你的固件版本低于X7.2！</h2><h2>请更新最新固件！</h2>');
	}
}

function hook_event() {
	$(window).on('resize', align_fastlookup_control);
	$("#ss_basic_enable").click(serviceSwitchChanged);
}

function serviceSwitchChanged() {
	var control = E("ss_basic_enable");
	if (!control.checked && db_ss.ss_basic_enable == "1") {
		control.disabled = true;
		db_ss.ss_basic_action = "0";
		submit_ss_configuration({ss_basic_enable: "0"}, undefined, "关闭代理");
		return;
	}
	verifyFields();
}

function pop_help() {
	require(['/res/layer/layer.js'], function(layer) {
		layer.open({
			type: 1, title: "Shadowsocks 帮助", shadeClose: true,
			area: [Math.min(480, document.documentElement.clientWidth - 32) + 'px'],
			btn: ['关闭'],
			content: '<div class="ss-help-body"><p>本插件适用于 Merlin 380。请在节点管理中添加配置，再选择节点并保存应用。</p><p>「同步 UDP 与 TCP」可按节点能力代理 QUIC 或游戏端口。Hysteria2 使用自己的 QUIC 连接，此选项固定为关闭。</p><p><a href="https://github.com/guijianchou/v2ray_bin_lite/wiki" target="_blank" rel="noopener noreferrer">使用文档</a> · <a href="https://github.com/guijianchou/v2ray_bin_lite/releases" target="_blank" rel="noopener noreferrer">下载离线安装包</a></p></div>'
		});
	});
}

function pop_node_add() {
	if (poped) return;
	poped = 1;
	require(['/res/layer/layer.js'], function(layer) {
		layer.confirm("尚未配置节点。可以添加第一个节点，也可以从备份恢复。", {
			title: "节点设置", btn: ["添加节点", "恢复备份"]
		}, function(index) {
			layer.close(index);
			selectSettingsTab("show_btn1_1");
			Add_profile();
		}, function(index) {
			layer.close(index);
			selectSettingsTab("show_btn6");
			E("ss_file").focus();
		});
	});
}

function isJSON(str) {
	if (typeof str == 'string' && str) {
		try {
			var obj = JSON.parse(str);
			if (typeof obj == 'object' && obj) {
				return true;
			} else {
				return false;
			}
		} catch (e) {
			console.log('error：' + str + '!!!' + e);
			return false;
		}
	}
	//console.log('It is not a string!')
}

function makeHy2Bandwidth(label, valueId) {
	var value = E(valueId) ? $.trim(E(valueId).value) : "";
	if (!value) {
		return "";
	}
	if (!/^[1-9][0-9]*$/.test(value)) {
		alert("错误！Hysteria2 " + label + "带宽必须是正整数！");
		return false;
	}
	return value + " mbps";
}

var HY2_DEFAULT_BANDWIDTH_UP = "100";
var HY2_DEFAULT_BANDWIDTH_DOWN = "200";
// 主面板与弹窗分别保留解析状态，编辑弹窗不会借用或覆盖主面板未保存值。
var hy2FormStates = {};
var HY2_NODE_FIELDS = ["hy2_json", "hy2_cc_mode", "hy2_fast_open", "hy2_lazy"];
var mainNodeBaseline = null;
var ssWriteQueue = [], ssWriteBusy = false, ssWriteEpoch = 0, nodeEditorSession = 0;
function isEphemeralActionKey(key) {
	return key == "ss_binary_update" || key == "ss_basic_update_action" || key == "ss_basic_reboot_action" || key == "ss_update_check_req" || key == "ss_xray_probe_req";
}
function configurationDelta(settings) {
	var delta = {};
	for (var key in settings) {
		if (!isEphemeralActionKey(key)) {
			if (db_ss[key] === settings[key]) continue;
			if (db_ss[key] === undefined && settings[key] === "" && !/^ssconf_basic_hy2_migrate_pending_[0-9]+$/.test(key)) continue;
		}
		delta[key] = settings[key];
	}
	return delta;
}
function configurationApplyRecord(settings, requestId) {
	var record = {}, key, val;
	for (key in db_ss) {
		if (db_ss[key] !== undefined && db_ss[key] !== "") record[key] = String(db_ss[key]);
	}
	for (key in settings) {
		val = settings[key];
		if (val === undefined || val === "") delete record[key];
		else record[key] = String(val);
	}
	var activeNode = String(record.ssconf_basic_node || "0");
	var nodeSuffix = "_" + activeNode;
	for (key in record) {
		if (!/^(ss_|ssconf_)/.test(key) || /^ss_runtime_/.test(key) || key == "ss_config_apply" ||
			isEphemeralActionKey(key) || /(?:_state_|_webtest_|_ping_|_version)/.test(key)) {
			delete record[key];
			continue;
		}
		if (key.indexOf("ssconf_") == 0 && key != "ssconf_basic_node" &&
			key.slice(-nodeSuffix.length) != nodeSuffix) {
			delete record[key];
		}
	}
	if (requestId) record.ss_runtime_apply_id = requestId;
	return Base64.encode(JSON.stringify(record));
}
function drainSsWrites() {
	if (ssWriteBusy || !ssWriteQueue.length) return;
	ssWriteBusy = true;
	ssWriteEpoch++;
	ssWriteQueue[0].send(function() {
		ssWriteQueue.shift();
		ssWriteBusy = false;
		drainSsWrites();
	});
}
function queueSsWrite(send, applyKey) {
	var last = ssWriteQueue[ssWriteQueue.length - 1];
	if (applyKey && last && last.applyKey === applyKey) return;
	ssWriteQueue.push({send: send, applyKey: applyKey});
	drainSsWrites();
}
function ssWriteAjax(options, prepare, applyKey) {
	queueSsWrite(function(done) {
		var success = options.success, error = options.error, finished = false;
		function finish() { if (!finished) { finished = true; done(); } }
		options.success = function(response) { try { if (success) success(response); } finally { finish(); } };
		options.error = function(xhr) {
			try { if (error) error(xhr); else alert("配置保存失败，请重试。"); } finally { finish(); }
		};
		try {
			if (prepare) prepare(options);
			$.ajax(options);
		} catch (err) { options.error(err); }
	}, applyKey);
}
var HY2_FORM_FIELDS = ["obfs_type", "obfs_password", "gecko_min", "gecko_max", "cc_mode", "bbr_profile",
	"bandwidth_up_value", "bandwidth_down_value", "fast_open", "lazy"];
function hasLegacyHy2Snapshot() {
	return !/^[1-9][0-9]*$/.test(String(db_ss.ssconf_basic_node || "")) &&
		db_ss.ss_basic_type == "4" && db_ss.ss_basic_trojan_binary == "Hysteria2";
}
function captureMainNodeForm() {
	var node = E("ssconf_basic_node").value, fields = ssconf_node2obj(node), values = {}, checks = {};
	var checkboxFields = ["v2ray_use_json", "v2ray_mux_enable", "allowinsecure", "fragment"];
	for (var i = 0; i < checkboxFields.length; i++) checks["ss_basic_" + checkboxFields[i]] = true;
	for (var j = 0; j < HY2_FORM_FIELDS.length; j++) fields["ss_basic_hy2_" + HY2_FORM_FIELDS[j]] = "";
	for (var key in fields) {
		if (key.indexOf("ss_basic_") == 0 && E(key)) values[key] = checks[key] ? E(key).checked : String(E(key).value);
	}
	return { node: node, values: values, checks: checks,
		hy2State: JSON.parse(JSON.stringify(hy2FormState("ss_basic_"))) };
}
function mergeSavedMainNode(node) {
	if (String(node) != E("ssconf_basic_node").value) return;
	var draft = captureMainNodeForm(), baseline = mainNodeBaseline;
	if (!baseline || baseline.node != draft.node) return;
	update_ss_ui(ssconf_node2obj(node), true);
	loadHy2NodeForm(node);
	mainNodeBaseline = captureMainNodeForm();
	var dirtyHy2 = false;
	for (var key in draft.values) {
		if (draft.values[key] === baseline.values[key]) continue;
		if (draft.checks[key]) E(key).checked = draft.values[key];
		else E(key).value = draft.values[key];
		if (key.indexOf("ss_basic_hy2_") == 0) dirtyHy2 = true;
	}
	if (dirtyHy2) hy2FormStates.ss_basic_ = draft.hy2State;
	verifyFields();
}
function hy2FormState(prefix) {
	return hy2FormStates[prefix] || (hy2FormStates[prefix] = { fallbackCongestion: null, loadError: false });
}
function hy2NodeSettings(node) {
	var settings = {}, independent = false;
	for (var i = 0; i < HY2_NODE_FIELDS.length; i++) {
		var field = HY2_NODE_FIELDS[i], key = "ssconf_basic_" + field + "_" + node;
		if (typeof(db_ss[key]) != "undefined") { settings[field] = String(db_ss[key]); independent = true; }
	}
	// 仅未迁移的旧 HY2 节点可预览旧共享值；新建节点不继承它们。
	var legacy = node === "0" ? db_ss.ss_basic_type == "4" && db_ss.ss_basic_trojan_binary == "Hysteria2" :
		db_ss["ssconf_basic_trojan_binary_" + node] == "Hysteria2" &&
		(typeof(db_ss["ssconf_basic_type_" + node]) == "undefined" || db_ss["ssconf_basic_type_" + node] == "4");
	if (!independent && legacy) {
		settings.hy2_json = db_ss.ss_basic_hy2_global_json;
		settings.hy2_cc_mode = db_ss.ss_basic_hy2_cc_mode;
		settings.hy2_fast_open = db_ss.ss_basic_hy2_fast_open;
		settings.hy2_lazy = db_ss.ss_basic_hy2_lazy;
	}
	return settings;
}
function writeHy2NodeSettings(target, node, prefix) {
	prefix = prefix || "ss_basic_";
	target["ssconf_basic_hy2_migrate_pending_" + node] = "";
	target["ssconf_basic_hy2_json_" + node] = Base64.encode(E(prefix + "hy2_global_json").value || "{}");
	for (var i = 1; i < HY2_NODE_FIELDS.length; i++) {
		var field = HY2_NODE_FIELDS[i];
		target["ssconf_basic_" + field + "_" + node] = E(prefix + field).value;
	}
}
function clearHy2NodeSettings(target, node) {
	target["ssconf_basic_hy2_migrate_pending_" + node] = "";
	for (var i = 0; i < HY2_NODE_FIELDS.length; i++) {
		var key = "ssconf_basic_" + HY2_NODE_FIELDS[i] + "_" + node;
		if (typeof(db_ss[key]) != "undefined") target[key] = "";
	}
}
function cacheSavedNodeSettings(settings) {
	for (var key in settings) {
		if (!/^ss(?:_|conf_)/.test(key) || isEphemeralActionKey(key)) continue;
		// applydb.cgi 将空值视作删除；保留空属性会被协议识别当成旧协议标记。
		if (settings[key] === "") delete db_ss[key];
		else db_ss[key] = settings[key];
	}
}

function isHy2PlainObject(value) {
	return !!value && Object.prototype.toString.call(value) == "[object Object]";
}

function hasOnlyHy2Keys(obj, allowed) {
	if (!isHy2PlainObject(obj)) {
		return false;
	}
	var keys = Object.keys(obj);
	for (var i = 0; i < keys.length; i++) {
		if (!allowed[keys[i]]) {
			return false;
		}
	}
	return true;
}

function hy2Utf8ByteLength(value) {
	try {
		return unescape(encodeURIComponent(value)).length;
	} catch (e) {
		return -1;
	}
}

function isValidHy2GlobalObject(obj) {
	var topAllowed = { obfs: true, congestion: true, bandwidth: true };
	if (!hasOnlyHy2Keys(obj, topAllowed)) {
		return false;
	}
	if (typeof(obj.obfs) != "undefined") {
		if (!isHy2PlainObject(obj.obfs) || (obj.obfs.type != "salamander" && obj.obfs.type != "gecko")) {
			return false;
		}
		var obfsAllowed = { type: true };
		obfsAllowed[obj.obfs.type] = true;
		if (!hasOnlyHy2Keys(obj.obfs, obfsAllowed) || Object.keys(obj.obfs).length != 2) {
			return false;
		}
		var obfsConfig = obj.obfs[obj.obfs.type];
		if (obj.obfs.type == "salamander") {
			if (!hasOnlyHy2Keys(obfsConfig, { password: true }) || Object.keys(obfsConfig).length != 1 ||
				typeof(obfsConfig.password) != "string" || hy2Utf8ByteLength(obfsConfig.password) < 4) {
				return false;
			}
		} else {
			if (!hasOnlyHy2Keys(obfsConfig, { password: true, minPacketSize: true, maxPacketSize: true }) ||
				typeof(obfsConfig.password) != "string" || hy2Utf8ByteLength(obfsConfig.password) < 4) {
				return false;
			}
			var minPacketSize = typeof(obfsConfig.minPacketSize) == "undefined" ? 512 : obfsConfig.minPacketSize;
			var maxPacketSize = typeof(obfsConfig.maxPacketSize) == "undefined" ? 1200 : obfsConfig.maxPacketSize;
			if (typeof(minPacketSize) != "number" || minPacketSize % 1 != 0 || minPacketSize <= 0 ||
				typeof(maxPacketSize) != "number" || maxPacketSize % 1 != 0 || maxPacketSize <= 0 ||
				minPacketSize > maxPacketSize || maxPacketSize > 2048) {
				return false;
			}
		}
	}
	if (typeof(obj.congestion) != "undefined") {
		if (!isHy2PlainObject(obj.congestion)) {
			return false;
		}
		if (obj.congestion.type == "bbr") {
			if (!hasOnlyHy2Keys(obj.congestion, { type: true, bbrProfile: true })) {
				return false;
			}
			if (typeof(obj.congestion.bbrProfile) != "undefined" &&
				obj.congestion.bbrProfile != "standard" && obj.congestion.bbrProfile != "conservative" &&
				obj.congestion.bbrProfile != "aggressive") {
				return false;
			}
		} else if (obj.congestion.type == "reno") {
			if (!hasOnlyHy2Keys(obj.congestion, { type: true }) || Object.keys(obj.congestion).length != 1) {
				return false;
			}
		} else {
			return false;
		}
	}
	if (typeof(obj.bandwidth) != "undefined") {
		if (!hasOnlyHy2Keys(obj.bandwidth, { up: true, down: true }) || Object.keys(obj.bandwidth).length == 0) {
			return false;
		}
		var bandwidthKeys = ["up", "down"];
		for (var j = 0; j < bandwidthKeys.length; j++) {
			var bandwidthKey = bandwidthKeys[j];
			if (typeof(obj.bandwidth[bandwidthKey]) != "undefined" &&
				(typeof(obj.bandwidth[bandwidthKey]) != "string" || !/^[1-9][0-9]*\s+mbps$/.test(obj.bandwidth[bandwidthKey]))) {
				return false;
			}
		}
	}
	return true;
}

function loadHy2Bandwidth(value, valueId) {
	if (!value) {
		return;
	}
	var match = String(value).match(/^\s*([0-9]+(?:\.[0-9]+)?)\s*([a-zA-Z]+)\s*$/);
	if (match && /^(mbps|mb|m)$/i.test(match[2])) {
		E(valueId).value = match[1];
	} else {
		E(valueId).value = value;
	}
}

function isValidHy2IPv4(host) {
	var octets = host.split(".");
	if (octets.length != 4) {
		return false;
	}
	for (var i = 0; i < octets.length; i++) {
		if (!/^(?:0|[1-9][0-9]{0,2})$/.test(octets[i]) || parseInt(octets[i], 10) > 255) {
			return false;
		}
	}
	return true;
}

function isIpv6NodeAddress(host) {
	host = String(host || "").replace(/^\s+|\s+$/g, "");
	if (!host) return false;
	if (host.charAt(0) == "[" && host.charAt(host.length - 1) == "]") return true;
	return host.indexOf(":") != -1;
}

function rejectIpv6NodeAddress(host) {
	if (!isIpv6NodeAddress(host)) return true;
	alert("本插件不支持 IPv6 节点地址，请改用域名或 IPv4。");
	return false;
}

function isValidHy2ServerHost(host) {
	if (!host || host.length > 254) {
		return false;
	}
	if (host.charAt(0) == "[" || host.charAt(host.length - 1) == "]") {
		if (!/^\[[0-9A-Fa-f:.]+\]$/.test(host)) {
			return false;
		}
		var ipv6 = host.substring(1, host.length - 1);
		if (ipv6.indexOf(".") != -1) {
			var ipv4Separator = ipv6.lastIndexOf(":");
			var ipv4Tail = ipv6.substring(ipv4Separator + 1);
			if (ipv4Separator == -1 || !isValidHy2IPv4(ipv4Tail)) {
				return false;
			}
			ipv6 = ipv6.substring(0, ipv4Separator) + ":0:0";
		}
		if (ipv6.indexOf(":") == -1 || ipv6.indexOf(":::") != -1) {
			return false;
		}
		var compressed = ipv6.indexOf("::") != -1;
		if (compressed && ipv6.indexOf("::") != ipv6.lastIndexOf("::")) {
			return false;
		}
		var ipv6Parts = ipv6.split(":");
		var groupCount = 0;
		for (var i = 0; i < ipv6Parts.length; i++) {
			if (!ipv6Parts[i]) {
				continue;
			}
			if (ipv6Parts[i].length > 4 || !/^[0-9A-Fa-f]+$/.test(ipv6Parts[i])) {
				return false;
			}
			groupCount++;
		}
		return compressed ? groupCount < 8 : groupCount == 8;
	}
	if (host.indexOf(":") != -1) {
		return false;
	}
	var domain = host.charAt(host.length - 1) == "." ? host.substring(0, host.length - 1) : host;
	if (!domain || domain.length > 253) {
		return false;
	}
	if (/^[0-9.]+$/.test(domain)) {
		return isValidHy2IPv4(domain);
	}
	var labels = domain.split(".");
	for (var k = 0; k < labels.length; k++) {
		if (labels[k].length < 1 || labels[k].length > 63 || !/^[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?$/.test(labels[k])) {
			return false;
		}
	}
	return true;
}

function validateHy2Endpoint(prefix) {
	prefix = prefix || "ss_basic_";
	if (!E(prefix + "trojan_binary") || E(prefix + "trojan_binary").value != "Hysteria2") {
		return true;
	}
	var server = E(prefix + "server") ? $.trim(E(prefix + "server").value) : "";
	var auth = E(prefix + "password") ? $.trim(E(prefix + "password").value) : "";
	var portSpec = E(prefix + "port") ? $.trim(E(prefix + "port").value) : "";
	if (!server || !auth) {
		alert("错误！Hysteria2 服务器地址和认证密码不能为空！");
		return false;
	}
	if (isIpv6NodeAddress(server)) {
		alert("本插件不支持 IPv6 节点地址，请改用域名或 IPv4。");
		return false;
	}
	if (!isValidHy2ServerHost(server)) {
		alert("错误！Hysteria2 服务器地址必须是合法域名或 IPv4，如 example.com、1.2.3.4！");
		return false;
	}
	if (!/^[0-9]+(?:-[0-9]+)?(?:,[0-9]+(?:-[0-9]+)?)*$/.test(portSpec)) {
		alert("错误！Hysteria2 端口必须是单端口或逗号分隔的端口段，如 443,20000-50000！");
		return false;
	}
	var ranges = portSpec.split(",");
	for (var i = 0; i < ranges.length; i++) {
		var bounds = ranges[i].split("-");
		var start = parseInt(bounds[0], 10);
		var end = bounds.length == 2 ? parseInt(bounds[1], 10) : start;
		if (start < 1 || start > 65535 || end < start || end > 65535) {
			alert("错误！Hysteria2 端口范围必须递增，且所有端点都在 1-65535！");
			return false;
		}
	}
	E(prefix + "server").value = server;
	E(prefix + "port").value = portSpec;
	return true;
}

function validateHy2GlobalJson(prefix) {
	prefix = prefix || "ss_basic_";
	var state = hy2FormState(prefix);
	if (state.loadError) {
		alert("错误！已保存的 Hysteria2 设定无法解析或结构不合法，请先检查或清除损坏的配置！");
		return false;
	}
	if (!validateHy2Endpoint(prefix)) {
		return false;
	}
	var obj = {};
	var obfsType = E(prefix + "hy2_obfs_type") ? E(prefix + "hy2_obfs_type").value : "";
	var obfsPassword = E(prefix + "hy2_obfs_password") ? $.trim(E(prefix + "hy2_obfs_password").value) : "";
	var geckoMin = E(prefix + "hy2_gecko_min") ? $.trim(E(prefix + "hy2_gecko_min").value) : "";
	var geckoMax = E(prefix + "hy2_gecko_max") ? $.trim(E(prefix + "hy2_gecko_max").value) : "";
	var ccMode = E(prefix + "hy2_cc_mode") ? E(prefix + "hy2_cc_mode").value : "brutal";
	var bbrProfile = E(prefix + "hy2_bbr_profile") ? E(prefix + "hy2_bbr_profile").value : "";
	var bandwidthUp = "";
	var bandwidthDown = "";
	var switches = [
		[prefix + "hy2_fast_open", "fastOpen"],
		[prefix + "hy2_lazy", "lazy"]
	];

	if (ccMode != "brutal" && ccMode != "bbr" && ccMode != "reno") {
		alert("错误！Hysteria2 拥塞控制模式不合法！");
		return false;
	}
	if (ccMode == "brutal") {
		bandwidthUp = makeHy2Bandwidth("上行", prefix + "hy2_bandwidth_up_value");
		bandwidthDown = makeHy2Bandwidth("下行", prefix + "hy2_bandwidth_down_value");
		if (bandwidthUp === false || bandwidthDown === false) {
			return false;
		}
		if (!bandwidthUp && !bandwidthDown) {
			alert("错误！Hysteria2 Brutal 模式至少需要填写一个方向的带宽！");
			return false;
		}
	}
	for (var i = 0; i < switches.length; i++) {
		var switchValue = E(switches[i][0]) ? E(switches[i][0]).value : "";
		if (switchValue != "0" && switchValue != "1") {
			alert("错误！Hysteria2 " + switches[i][1] + " 开关值不合法！");
			return false;
		}
	}
	if (obfsType != "" && obfsType != "salamander" && obfsType != "gecko") {
		alert("错误！Hysteria2 混淆类型不合法！");
		return false;
	}
	if (ccMode == "bbr" && bbrProfile != "standard" && bbrProfile != "conservative" && bbrProfile != "aggressive") {
		alert("错误！Hysteria2 BBR 模式不合法！");
		return false;
	}

	if (obfsType) {
		if (!obfsPassword) {
			alert("错误！启用 Hysteria2 混淆时必须填写混淆密码！");
			return false;
		}
		var passwordBytes = unescape(encodeURIComponent(obfsPassword)).length;
		if (passwordBytes < 4) {
			alert("错误！Hysteria2 混淆密码至少需要 4 字节！");
			return false;
		}
		obj.obfs = { type: obfsType };
		obj.obfs[obfsType] = { password: obfsPassword };
		if (obfsType == "gecko") {
			if (geckoMin) {
				if (!/^[1-9][0-9]*$/.test(geckoMin)) {
					alert("错误！Gecko 最小包大小必须是正整数！");
					return false;
				}
				obj.obfs.gecko.minPacketSize = parseInt(geckoMin, 10);
			}
			if (geckoMax) {
				if (!/^[1-9][0-9]*$/.test(geckoMax)) {
					alert("错误！Gecko 最大包大小必须是正整数！");
					return false;
				}
				obj.obfs.gecko.maxPacketSize = parseInt(geckoMax, 10);
			}
			var effectiveMin = obj.obfs.gecko.minPacketSize || 512;
			var effectiveMax = obj.obfs.gecko.maxPacketSize || 1200;
			if (effectiveMax < effectiveMin) {
				alert("错误！Gecko 最大包大小不能小于最小包大小！");
				return false;
			}
			if (effectiveMax > 2048) {
				alert("错误！Gecko 最大包大小不能超过 2048！");
				return false;
			}
		}
	}
	if (ccMode == "bbr" && bbrProfile != "standard") {
		obj.congestion = { type: "bbr", bbrProfile: bbrProfile };
	} else if (ccMode == "reno") {
		obj.congestion = { type: "reno" };
	} else if (ccMode == "brutal" && state.fallbackCongestion) {
		obj.congestion = state.fallbackCongestion;
	}
	if (ccMode == "brutal") {
		obj.bandwidth = {};
		if (bandwidthUp) {
			obj.bandwidth.up = bandwidthUp;
		}
		if (bandwidthDown) {
			obj.bandwidth.down = bandwidthDown;
		}
	}
	if (Object.keys(obj).length && !isValidHy2GlobalObject(obj)) {
		alert("错误！Hysteria2 设定结构或参数不合法！");
		return false;
	}
	E(prefix + "hy2_global_json").value = JSON.stringify(obj, null, 2);
	var text = E(prefix + "hy2_global_json").value;
	if (!text) {
		return true;
	}
	try {
		obj = JSON.parse(text);
		if (!isValidHy2GlobalObject(obj)) {
			alert("错误！Hysteria2设定结构或参数不合法！");
			return false;
		}
		E(prefix + "hy2_global_json").value = JSON.stringify(obj, null, 2);
		return true;
	} catch (e) {
		alert("错误！Hysteria2设定不是正确的 JSON 格式！");
		return false;
	}
}

function loadHy2NodeForm(node, prefix) {
	prefix = prefix || "ss_basic_";
	var state = hy2FormState(prefix), settings = hy2NodeSettings(String(node || ""));
	state.fallbackCongestion = null;
	state.loadError = false;
	var defaults = { obfs_type: "", obfs_password: "", gecko_min: "", gecko_max: "", bbr_profile: "standard",
		bandwidth_up_value: HY2_DEFAULT_BANDWIDTH_UP, bandwidth_down_value: HY2_DEFAULT_BANDWIDTH_DOWN,
		cc_mode: "brutal", fast_open: "1", lazy: "1", global_json: "{}" };
	for (var key in defaults) E(prefix + "hy2_" + key).value = defaults[key];
	for (var i = 2; i < HY2_NODE_FIELDS.length; i++) {
		var field = HY2_NODE_FIELDS[i];
		if (typeof(settings[field]) != "undefined" && settings[field] !== "") E(prefix + field).value = String(settings[field]);
	}
	var savedMode = settings.hy2_cc_mode || "";
	if (savedMode != "brutal" && savedMode != "bbr" && savedMode != "reno") savedMode = "";
	try {
		var text = settings.hy2_json ? Base64.decode(settings.hy2_json) : "";
		var obj = text ? JSON.parse(text) : {};
		if (!isValidHy2GlobalObject(obj)) throw new Error("invalid Hysteria2 node config");
		E(prefix + "hy2_global_json").value = JSON.stringify(obj, null, 2);
		// 显式 {} 表示 BBR standard；完全缺配置的新节点才使用 Brutal 示例值。
		var inferredMode = text ? "bbr" : "brutal";
		if (obj.bandwidth) inferredMode = "brutal";
		else if (obj.congestion) inferredMode = obj.congestion.type;
		var mode = savedMode || inferredMode;
		E(prefix + "hy2_cc_mode").value = mode;
		if (obj.obfs) {
			E(prefix + "hy2_obfs_type").value = obj.obfs.type;
			var obfs = obj.obfs[obj.obfs.type];
			E(prefix + "hy2_obfs_password").value = obfs.password;
			if (obj.obfs.type == "gecko") {
				E(prefix + "hy2_gecko_min").value = obfs.minPacketSize || "";
				E(prefix + "hy2_gecko_max").value = obfs.maxPacketSize || "";
			}
		}
		if (obj.congestion) {
			E(prefix + "hy2_bbr_profile").value = obj.congestion.bbrProfile || "standard";
			if (mode == "brutal") state.fallbackCongestion = obj.congestion;
		}
		if (obj.bandwidth) {
			E(prefix + "hy2_bandwidth_up_value").value = "";
			E(prefix + "hy2_bandwidth_down_value").value = "";
			loadHy2Bandwidth(obj.bandwidth.up, prefix + "hy2_bandwidth_up_value");
			loadHy2Bandwidth(obj.bandwidth.down, prefix + "hy2_bandwidth_down_value");
		}
	} catch (e) {
		state.loadError = true;
		E(prefix + "hy2_bandwidth_up_value").value = "";
		E(prefix + "hy2_bandwidth_down_value").value = "";
		console.log("Hysteria2 node config load error: " + e);
	}
	updateHy2GlobalForm(prefix);
}
function loadHy2GlobalForm() {
	loadHy2NodeForm(E("ssconf_basic_node").value || "0");
	mainNodeBaseline = captureMainNodeForm();
}

function updateHy2GlobalForm(prefix) {
	prefix = prefix || "ss_basic_";
	var hy2_on = prefix == "ss_basic_" ? is_hy2_node() :
		save_flag == "trojan" && E(prefix + "trojan_binary").value == "Hysteria2";
	var obfsType = E(prefix + "hy2_obfs_type").value;
	var ccMode = E(prefix + "hy2_cc_mode").value;
	var rows = [prefix + "hy2_settings_tr", prefix + "hy2_cc_mode_tr", prefix + "hy2_fast_open_tr", prefix + "hy2_lazy_tr"];
	for (var i = 0; i < rows.length; i++) showhide(rows[i], hy2_on);
	showhide(prefix + "hy2_obfs_password_span", hy2_on && !!obfsType);
	showhide(prefix + "hy2_gecko_span", hy2_on && obfsType == "gecko");
	showhide(prefix + "hy2_bbr_profile_span", hy2_on && ccMode == "bbr");
	showhide(prefix + "hy2_bandwidth_span", hy2_on && ccMode == "brutal");
	showhide(prefix + "hy2_bandwidth_down_tr", hy2_on && ccMode == "brutal");
}

// Single-node JSON/VMess compatibility input; parse before changing either form or DBus.
function xrayFlowAllowed(protocol, network, security, tcpHeader) {
	return protocol == "vless" && network == "tcp" && tcpHeader != "http" && (security == "tls" || security == "reality");
}
function xrayCapabilityError(protocol, network, security, fragment, tcpHeader) {
	if (network == "h2" || network == "kcp") return "当前 Xray 不支持此旧版 " + network + " 表单配置。请使用服务端支持的其他传输，或提供与当前核心兼容的自定义 JSON。";
	if (protocol == "vmess" && security == "reality") return "VMess 不支持 REALITY，请选择 TLS/关闭，或使用 VLESS。";
	if (security == "reality" && network == "ws") return "REALITY 仅支持 TCP 或 gRPC 传输，不支持 WebSocket。";
	if (security == "reality" && network == "tcp" && tcpHeader == "http") return "REALITY 不支持 TCP HTTP 伪装头，请将伪装类型改为 none。";
	if (fragment && security != "tls") return "片段功能仅支持 TLS 连接，请先关闭片段或选择 TLS。";
	return "";
}
function updateXrayCapabilities(prefix) {
	var protocol = E(prefix + "v2ray_protocol").value;
	var network = E(prefix + "v2ray_network").value;
	var tcpHeader = E(prefix + "v2ray_headtype_tcp") ? E(prefix + "v2ray_headtype_tcp").value : "none";
	var security = E(prefix + "v2ray_network_security");
	var realityAllowed = protocol == "vless" && network != "ws" && !(network == "tcp" && tcpHeader == "http");
	for (var i = 0; i < security.options.length; i++) {
		if (security.options[i].value == "reality") security.options[i].disabled = !realityAllowed;
	}
	var useJson = E(prefix + "v2ray_use_json").checked;
	var message = useJson ? "" : xrayCapabilityError(protocol,
		network, security.value, E(prefix + "fragment").checked, tcpHeader);
	if (!message && !useJson && xrayFlowAllowed(protocol, network, security.value, tcpHeader)) {
		var flowEl = E(prefix + "v2ray_network_flow"), muxEl = E(prefix + "v2ray_mux_enable");
		var flowVal = flowEl ? flowEl.value : "";
		if (flowVal && flowVal != "none" && muxEl && muxEl.checked) {
			message = "提示：VLESS 流控（" + flowVal + "）与 Mux 多路复用不兼容，生成配置时将自动关闭 Mux。";
		}
	}
	var note = E(prefix + "xray_capability_note");
	if (note) { note.textContent = message; note.style.display = message ? "block" : "none"; }
}
function readXrayForm(prefix) {
	try {
		function isV6(host) {
			if (typeof isIpv6NodeAddress === "function") return isIpv6NodeAddress(host);
			host = String(host || "").replace(/^\s+|\s+$/g, "");
			if (!host) return false;
			if (host.charAt(0) == "[" && host.charAt(host.length - 1) == "]") return true;
			return host.indexOf(":") != -1;
		}
		if (!E(prefix + "v2ray_use_json").checked) {
			var protocol = $.trim(E(prefix + "v2ray_protocol").value);
			var network = $.trim(E(prefix + "v2ray_network").value);
			var security = $.trim(E(prefix + "v2ray_network_security").value);
			var tcpHeader = E(prefix + "v2ray_headtype_tcp") ? $.trim(E(prefix + "v2ray_headtype_tcp").value) : "none";
			var message = xrayCapabilityError(protocol, network, security, E(prefix + "fragment").checked, tcpHeader);
			if (message) throw new Error(message);
			var server = $.trim(E(prefix + "server").value);
			var port = $.trim(E(prefix + "port").value);
			var uuid = $.trim(E(prefix + "v2ray_uuid").value);
			var alterid = $.trim(E(prefix + "v2ray_alterid").value);
			var concurrency = $.trim(E(prefix + "v2ray_mux_concurrency").value);
			var tlshost = $.trim(E(prefix + "v2ray_network_tlshost").value);
			var host = $.trim(E(prefix + "v2ray_network_host").value);
			var path = $.trim(E(prefix + "v2ray_network_path").value);
			var serviceName = $.trim(E(prefix + "v2ray_serviceName").value);
			var publicKey = $.trim(E(prefix + "xray_publicKey").value);
			var shortId = $.trim(E(prefix + "xray_shortId").value);
			var rawFlow = E(prefix + "v2ray_network_flow") ? $.trim(E(prefix + "v2ray_network_flow").value) : "";
			var effectiveFlow = xrayFlowAllowed(protocol, network, security, tcpHeader) ? rawFlow : "";
			if (effectiveFlow == "none") effectiveFlow = "";
			var muxChecked = E(prefix + "v2ray_mux_enable") && E(prefix + "v2ray_mux_enable").checked;
			var muxEffective = muxChecked && !effectiveFlow;
			if (!server) {
				throw new Error("服务器地址不能为空。");
			}
			if (isV6(server)) {
				throw new Error("本插件不支持 IPv6 节点地址，请改用域名或 IPv4。");
			}
			if (!/^[1-9][0-9]*$/.test(port) || Number(port) > 65535) {
				throw new Error("端口必须是 1-65535 的正整数（不能含前导零或空格）。");
			}
			if (!uuid) {
				throw new Error("用户 ID（UUID）不能为空。");
			}
			if (protocol == "vmess" && alterid !== "" && !/^[0-9]+$/.test(alterid)) {
				throw new Error("VMess alterId 必须是非负整数。");
			}
			if (muxEffective && concurrency !== "" && (!/^[1-9][0-9]*$/.test(concurrency) || Number(concurrency) > 1024)) {
				throw new Error("Mux 并发数必须是 1-1024 的正整数。");
			}
			if (!muxEffective && concurrency !== "" && (!/^[1-9][0-9]*$/.test(concurrency) || Number(concurrency) > 1024)) {
				concurrency = "";
			}
			if ((security == "tls" || security == "reality") && !tlshost && !(network == "ws" && host)) {
				throw new Error("TLS/REALITY 需要填写 SNI，不能为空。");
			}
			if (protocol == "vless" && security == "reality") {
				if (!/^[A-Za-z0-9_-]{43}$/.test(publicKey)) {
					throw new Error("REALITY 必须填写有效的 43 位无填充 Base64URL 公钥（publicKey）。");
				}
				if (shortId !== "" && !/^(?:[0-9a-fA-F]{2}){1,8}$/.test(shortId)) {
					throw new Error("REALITY shortId 必须为空或 2-16 位偶数长度十六进制字符串。");
				}
			}
			var result = {
				v2ray_use_json: "0", v2ray_json: "",
				server: server, port: port,
				v2ray_uuid: uuid, v2ray_alterid: alterid,
				v2ray_mux_concurrency: concurrency,
				v2ray_network_tlshost: tlshost,
				v2ray_network_host: host,
				v2ray_network_path: path,
				v2ray_serviceName: serviceName,
				v2ray_network_flow: effectiveFlow,
				xray_publicKey: publicKey,
				xray_shortId: shortId
			};
			if (protocol == "vless" && security == "reality") {
				var fp = E(prefix + "fingerprint") ? $.trim(E(prefix + "fingerprint").value) : "";
				if (!fp || fp == "none") {
					result.fingerprint = "chrome";
					if (E(prefix + "fingerprint")) E(prefix + "fingerprint").value = "chrome";
				}
			}
			return result;
		}
		var text = $.trim(E(prefix + "v2ray_json").value);
		if (/^vmess:\/\//i.test(text)) {
			var encoded = text.substring(8).replace(/-/g, "+").replace(/_/g, "/");
			if (!/^[A-Za-z0-9+/]+={0,2}$/.test(encoded)) throw new Error("VMess 链接必须包含单个有效的 Base64 配置。");
			while (encoded.length % 4) encoded += "=";
			var node = JSON.parse(Base64.decode(encoded));
			if (!node || typeof node != "object" || Array.isArray(node)) throw new Error("VMess 配置必须是对象。");
			function field(key, fallback) {
				var value = node[key];
				if (value === undefined || value === null) return fallback || "";
				if (typeof value != "string" && typeof value != "number") throw new Error("VMess 字段 " + key + " 格式错误。");
				return String(value);
			}
			var server = $.trim(field("add")), port = field("port"), uuid = $.trim(field("id"));
			if (!server || /\s/.test(server)) throw new Error("VMess 服务器地址不能为空或包含空白。");
			if (isV6(server)) throw new Error("本插件不支持 IPv6 节点地址，请改用域名或 IPv4。");
			if (!/^[0-9]+$/.test(port) || Number(port) < 1 || Number(port) > 65535) throw new Error("VMess 端口必须在 1-65535 之间。");
			if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(uuid)) throw new Error("VMess UUID 格式错误。");
			var network = field("net", "tcp"), security = field("tls", "none") || "none", alterid = field("aid", "0");
			if (!/^(tcp|ws|grpc|h2|kcp)$/.test(network)) throw new Error("VMess 传输类型不受此表单支持。");
			if (!/^(none|tls|reality)$/.test(security)) throw new Error("VMess 传输安全类型不受此表单支持。");
			if (!/^[0-9]+$/.test(alterid)) throw new Error("VMess alterId 格式错误。");
			var message = xrayCapabilityError("vmess", network, security, E(prefix + "fragment").checked, network == "tcp" ? field("type", "none") : "none");
			if (message) throw new Error(message);
			var vmessHost = $.trim(field("host")), vmessSni = $.trim(field("sni", field("tlshost")));
			if (security == "tls" && !vmessSni && !(network == "ws" && vmessHost)) {
				throw new Error("TLS 需要填写 SNI，不能为空。");
			}
			return {server: server, port: String(Number(port)), v2ray_uuid: uuid, v2ray_alterid: alterid,
				v2ray_protocol: "vmess", v2ray_security: field("scy", "auto"), v2ray_network: network,
				v2ray_headtype_tcp: network == "tcp" ? field("type", "none") : "none", v2ray_headtype_kcp: "none",
				v2ray_network_host: vmessHost, v2ray_network_path: field("path"),
				v2ray_serviceName: network == "grpc" ? field("serviceName", field("path")) : "",
				v2ray_network_tlshost: vmessSni, v2ray_network_flow: "",
				v2ray_network_security: security, xray_publicKey: "", xray_shortId: "",
				v2ray_use_json: "0", v2ray_json: ""};
		}
		var config = JSON.parse(text);
		var outs = (config && typeof config == "object" && !Array.isArray(config)) ?
			((Array.isArray(config.outbounds) && config.outbounds.length) ? config.outbounds :
			 (config.outbound && typeof config.outbound == "object" && !Array.isArray(config.outbound) ? [config.outbound] : null)) : null;
		if (!outs) {
			throw new Error("自定义 JSON 必须包含 outbound 对象或非空 outbounds 数组配置。");
		}
		var primary = null;
		for (var oi = 0; oi < outs.length; oi++) {
			var ob = outs[oi];
			if (!ob || typeof ob != "object" || Array.isArray(ob)) continue;
			if (ob.protocol === "freedom" && ob.tag === "fragment") continue;
			primary = ob;
			break;
		}
		if (primary) {
			var pProto = primary.protocol || "";
			var pSet = (primary.settings && typeof primary.settings == "object" && !Array.isArray(primary.settings)) ? primary.settings : {};
			var pAddr = "";
			if (pProto === "vless") {
				var vnext0 = (Array.isArray(pSet.vnext) && pSet.vnext.length && pSet.vnext[0] && typeof pSet.vnext[0] == "object") ? pSet.vnext[0] : null;
				if (vnext0 && typeof vnext0.address == "string" && $.trim(vnext0.address)) {
					pAddr = $.trim(vnext0.address);
				} else {
					var hasVnextKey = Object.prototype.hasOwnProperty.call(pSet, "vnext");
					var flatAddr = typeof pSet.address == "string" ? $.trim(pSet.address) : "";
					var flatPort = pSet.port;
					var flatPortOk = typeof flatPort == "number" && isFinite(flatPort) && Math.floor(flatPort) === flatPort && flatPort >= 1 && flatPort <= 65535;
					var flatId = typeof pSet.id == "string" ? $.trim(pSet.id) : "";
					if (!hasVnextKey && flatAddr && flatPortOk && flatId) {
						pAddr = flatAddr;
					} else {
						throw new Error("自定义 JSON 的 vless 主出站缺少有效节点结构（需要标准 settings.vnext[0].address 或 flat settings.address/port/id），请检查配置。");
					}
				}
			} else if (pProto === "vmess") {
				var vnext0m = (Array.isArray(pSet.vnext) && pSet.vnext.length && pSet.vnext[0] && typeof pSet.vnext[0] == "object") ? pSet.vnext[0] : null;
				if (!vnext0m || typeof vnext0m.address != "string" || !$.trim(vnext0m.address)) {
					throw new Error("自定义 JSON 的 vmess 主出站缺少标准 settings.vnext[0].address 结构（暂不支持简式 settings.address 写法），请改用标准 vnext/users 结构。");
				}
				pAddr = $.trim(vnext0m.address);
			} else if (pProto === "socks" || pProto === "trojan" || pProto === "trojan-go" || pProto === "shadowsocks") {
				var srv0 = (Array.isArray(pSet.servers) && pSet.servers.length && pSet.servers[0] && typeof pSet.servers[0] == "object") ? pSet.servers[0] : null;
				if (!srv0 || typeof srv0.address != "string" || !$.trim(srv0.address)) {
					throw new Error("自定义 JSON 的 " + pProto + " 主出站缺少标准 settings.servers[0].address 结构（暂不支持简式 settings.address 写法），请改用标准 servers 结构。");
				}
				pAddr = $.trim(srv0.address);
			}
			if (pAddr && isV6(pAddr)) {
				throw new Error("本插件不支持 IPv6 节点地址，请改用域名或 IPv4。");
			}
			var pStream = (primary.streamSettings && typeof primary.streamSettings == "object" && !Array.isArray(primary.streamSettings)) ? primary.streamSettings : {};
			var pSec = $.trim(String(pStream.security || "none"));
			if (pSec === "tls" || pSec === "reality") {
				var pSni = "";
				if (pSec === "tls") {
					var tlsSet = (pStream.tlsSettings && typeof pStream.tlsSettings == "object") ? pStream.tlsSettings : {};
					pSni = $.trim(String(tlsSet.serverName || ""));
					if (!pSni && (pStream.network || "") === "ws" && pStream.wsSettings && typeof pStream.wsSettings == "object") {
						var wsHdr = (pStream.wsSettings.headers && typeof pStream.wsSettings.headers == "object") ? pStream.wsSettings.headers : {};
						pSni = $.trim(String(pStream.wsSettings.host || wsHdr.Host || wsHdr.host || ""));
					}
				} else {
					var realSet = (pStream.realitySettings && typeof pStream.realitySettings == "object") ? pStream.realitySettings : {};
					pSni = $.trim(String(realSet.serverName || ""));
				}
				if (!pSni) {
					throw new Error("自定义 JSON 的 TLS/REALITY 出站缺少 SNI（serverName），请补全后再保存。");
				}
			}
		}
		return {v2ray_use_json: "1", v2ray_json: Base64.encode(JSON.stringify(config))};
	} catch (error) {
		alert("V2Ray 配置未保存：" + error.message);
		if (E(prefix + "v2ray_use_json").checked) E(prefix + "v2ray_json").focus();
		return null;
	}
}
function writeXrayForm(target, node, values, active) {
	for (var key in values) {
		target["ssconf_basic_" + key + "_" + node] = values[key];
		if (active) target["ss_basic_" + key] = values[key];
	}
}

function resolveApplyTitle(obj, savedNode, customTitle) {
	if (customTitle) return customTitle;
	if (obj && obj.ss_basic_enable === "0") return "关闭代理";
	var modeNames = {"1": "gfwlist 模式", "2": "大陆白名单模式", "3": "游戏模式", "5": "全局模式", "6": "回国模式"};
	var nextMode = String((obj && obj.ss_basic_mode) || db_ss.ss_basic_mode || "");
	var prevEnable = String(db_ss.ss_basic_enable || "0");
	if (prevEnable !== "1") return "启动代理" + (modeNames[nextMode] ? "（" + modeNames[nextMode] + "）" : "");
	if (nextMode && nextMode !== String(db_ss.ss_basic_mode || "") && modeNames[nextMode]) {
		return "切换为" + modeNames[nextMode];
	}
	if (savedNode !== undefined && String(savedNode) !== String(db_ss.ssconf_basic_node || "")) {
		var nodeName = db_ss["ssconf_basic_name_" + savedNode];
		return nodeName ? "切换节点：" + nodeName : "切换并应用节点";
	}
	var tabTitles = {
		show_btn1: "保存并应用节点配置",
		show_btn1_1: "切换并应用节点",
		show_btn2: "保存并应用全局设定",
		show_btn3: "保存并应用黑白名单",
		show_btn5: "保存并应用访问控制",
		show_btn6: "保存并应用附加功能"
	};
	return tabTitles[currentSettingsTab] || "保存并应用配置";
}

function openCommandDialog(action, title) {
	showSSLoadingBar(action, title);
	if (title && E("loading_block3")) E("loading_block3").textContent = title;
}

function save(customTitle) {
	var node_sel = E("ssconf_basic_node").value;
	if (!/^[1-9][0-9]*$/.test(node_sel) && is_hy2_node()) node_sel = "0";
	if (!/^[1-9][0-9]*$/.test(node_sel) && !(node_sel == "0" && is_hy2_node())) {
		alert("你尚未定义任何节点，提交失败！");
		return false
	}
	if (is_retired_koolgame_node(node_sel)) {
		if (E("ss_basic_enable").checked) {
			block_retired_koolgame_node(node_sel);
			return false;
		}
		// 允许关闭旧配置，但不重写旧节点数据，也不校验无关的隐藏表单。
		db_ss["ss_basic_action"] = "0";
		submit_ss_configuration({ss_basic_enable: "0"}, undefined, "关闭代理");
		return;
	}
	var xrayInput = null;
	if (typeof db_ss["ssconf_basic_v2ray_use_json_" + node_sel] != "undefined") {
		xrayInput = readXrayForm("ss_basic_");
		if (!xrayInput) return false;
	}
	var hy2_on = is_hy2_node();
	// 提交也按当前编辑的协议检查互斥，不能依赖先前触发过 onchange。
	apply_hy2_udp_limit();
	//remove blank before string (never trim password: leading/trailing spaces can be part of auth)
	E("ss_basic_server").value = $.trim($("#ss_basic_server").val());
	E("ss_basic_port").value = $.trim($("#ss_basic_port").val());
	if (E("ss_basic_trojan_sni")) E("ss_basic_trojan_sni").value = $.trim($("#ss_basic_trojan_sni").val());
	if (!rejectIpv6NodeAddress(E("ss_basic_server").value)) return false;
	if (E("trojan_sni_basic_tr") && E("trojan_sni_basic_tr").style.display != "none" && E("ss_basic_trojan_binary")) {
		var trojanSni = E("ss_basic_trojan_sni") ? $.trim(E("ss_basic_trojan_sni").value) : "";
		var trojanHost = E("ss_basic_v2ray_network_host") ? $.trim(E("ss_basic_v2ray_network_host").value) : "";
		if (!trojanSni && !(E("ss_basic_trojan_binary").value == "Trojan-Go" && trojanHost)) {
			alert("TLS 需要填写 SNI，不能为空。");
			return false;
		}
	}
	if (hy2_on && !validateHy2GlobalJson()) {
		return false;
	}
	if (E("ss_basic_ssh_bypass").checked && !check_ssh_port_input()) {
		alert("SSH端口必须是 1-65535 的单个端口，不能有前导零。");
		E("ss_basic_ssh_port").focus();
		return false;
	}
	// Game端口语法检查（仅代理QUIC+Game档）：非法则阻止保存并提示
	if (E("ss_basic_udp_sync").value == "3") {
		if (!check_game_port_input()) {
			alert("Game Port 格式错误！\n应为单端口或端口段（低-高），多个用英文逗号隔开，如：27015,7777-7778\n端口范围 1-65535，总槽位不超过15（端口段占2个槽位）。\n不能有前导零：请写 7777 而不是 07777（07777 会被 iptables 按八进制当成 4095）。");
			E("ss_basic_udp_sync_game_port").focus();
			return false;
		}
	}
	//define dbus object to save
	var dbus = {};
	//key define
	var params_input = ["ssconf_basic_node", "ss_basic_mode", "ss_basic_server", "ss_basic_port", "ss_basic_method", "ss_basic_ss_v2ray_plugin", "ss_basic_ss_v2ray_plugin_opts", "ss_basic_rss_protocol", "ss_basic_naive_protocol","ss_basic_naive_user","ss_basic_rss_protocol_param", "ss_basic_rss_obfs", "ss_basic_rss_obfs_param", "ssconf_basic_test_node", "ssconf_basic_test_domain", "ss_dns_china", "ss_dns_china_user", "ss_foreign_dns", "ss_dns2socks_user", "ss_chinadns_user", "ss_chinadns1_user",  "ss_sstunnel_user", "ss_direct_user", "ss_basic_rule_update", "ss_basic_rule_update_time", "ss_acl_default_port", "ss_acl_default_mode", "ss_basic_v2ray_uuid", "ss_basic_v2ray_alterid","ss_basic_v2ray_protocol", "ss_basic_v2ray_security", "ss_basic_v2ray_network", "ss_basic_v2ray_headtype_tcp", "ss_basic_v2ray_headtype_kcp", "ss_basic_v2ray_network_host", "ss_basic_v2ray_serviceName", "ss_basic_v2ray_network_path", "ss_basic_v2ray_network_tlshost", "ss_basic_trojan_sni", "ss_basic_trojan_binary", "ss_basic_trojan_network", "ss_basic_fingerprint", "ss_basic_v2ray_network_flow", "ss_basic_v2ray_network_security", "ss_basic_v2ray_mux_concurrency", "ss_basic_xray_publicKey", "ss_basic_xray_shortId",	"ss_reboot_check", "ss_basic_week", "ss_basic_day", "ss_basic_inter_min", "ss_basic_inter_hour", "ss_basic_inter_day", "ss_basic_inter_pre", "ss_basic_time_hour", "ss_basic_time_min", "ss_basic_tri_reboot_time", "ss_basic_tri_reboot_policy", "ss_basic_dnsmasq_fastlookup", "ss_basic_server_resolver", "ss_basic_server_resolver_user", "ss_basic_udp_sync", "ss_basic_udp_sync_game_port", "ss_basic_ssh_port"];
	var params_check = ["ss_basic_enable", "ss_basic_gfwlist_update", "ss_basic_chnroute_update", "ss_basic_cdn_update", "ss_basic_v2ray_use_json", "ss_basic_v2ray_mux_enable","ss_basic_allowinsecure", "ss_basic_fragment", "ss_basic_dns_hijack", "ss_basic_ssh_bypass", "ss_basic_xray_sniffing", "ss_basic_quic_auto"];
	var params_base64_a = ["ss_dnsmasq", "ss_wan_white_ip", "ss_wan_white_domain", "ss_wan_black_ip", "ss_wan_black_domain"];
	var params_base64_b = ["ss_basic_password", "ss_basic_custom"];
	// Hysteria2 扩展配置只写当前节点，非 HY2 仅清理该节点遗留字段。
	if (hy2_on) writeHy2NodeSettings(dbus, node_sel);
	else clearHy2NodeSettings(dbus, node_sel);
	// collect data from input
	for (var i = 0; i < params_input.length; i++) {
		if (E(params_input[i])) {
			dbus[params_input[i]] = E(params_input[i]).value;
		}
	}
	if (node_sel == "0") dbus.ssconf_basic_node = "0";
	// collect data from checkbox
	for (var i = 0; i < params_check.length; i++) {
		if (E(params_check[i])) {
			dbus[params_check[i]] = E(params_check[i]).checked ? '1' : '0';
		}
	}
	if (!validToolSettings()) return false;
	// Preserve blank lines, comments and valid dnsmasq directives such as no-resolv.
	for (var i = 0; i < params_base64_a.length; i++) {
		dbus[params_base64_a[i]] = Base64.encode(E(params_base64_a[i]).value);
	}
	// data need base64 encode, format b with plain text
	for (var i = 0; i < params_base64_b.length; i++) {
		dbus[params_base64_b[i]] = Base64.encode(E(params_base64_b[i]).value);
	}
	// node data: write node data under using from the main pannel incase of data change
	var params = ["server", "mode", "port", "method", "ss_v2ray_plugin", "ss_v2ray_plugin_opts", "rss_protocol","naive_protocol", "naive_user","rss_protocol_param", "rss_obfs", "rss_obfs_param", "v2ray_uuid", "v2ray_alterid", "v2ray_protocol", "v2ray_security", "v2ray_network", "v2ray_headtype_tcp", "v2ray_headtype_kcp", "v2ray_serviceName", "v2ray_network_host","v2ray_network_path", "v2ray_network_tlshost", "v2ray_network_flow", "v2ray_network_security", "v2ray_mux_concurrency","trojan_sni", "trojan_binary", "trojan_network", "fingerprint","xray_publicKey", "xray_shortId"];
	for (var i = 0; i < params.length; i++) {
		dbus["ssconf_basic_" + params[i] + "_" + node_sel] = E("ss_basic_" + params[i]).value;
	}
	// node data: checkbox
	dbus["ssconf_basic_v2ray_use_json_" + node_sel] = E("ss_basic_v2ray_use_json").checked ? '1' : '0';
	dbus["ssconf_basic_allowinsecure_" + node_sel] = E("ss_basic_allowinsecure").checked ? '1' : '0';
	dbus["ssconf_basic_fragment_" + node_sel] = E("ss_basic_fragment").checked ? '1' : '0';
	dbus["ssconf_basic_v2ray_mux_enable_" + node_sel] = E("ss_basic_v2ray_mux_enable").checked ? '1' : '0';
	// node data: base64
	dbus["ssconf_basic_password_" + node_sel] = Base64.encode(E("ss_basic_password").value);
	if (xrayInput) writeXrayForm(dbus, node_sel, xrayInput, true);
	// collect values in acl table
	var aclRows = getACLConfigs();
	for (var aclId in aclRows) {
		if (E("ss_acl_name_" + aclId)) {
			dbus["ss_acl_name_" + aclId] = E("ss_acl_name_" + aclId).value;
			dbus["ss_acl_mode_" + aclId] = E("ss_acl_mode_" + aclId).value;
			dbus["ss_acl_port_" + aclId] = E("ss_acl_port_" + aclId).value;
		}
	}
	// 切换支持的节点类型时清理其它协议和旧 koolgame 标记。
	if (typeof(db_ss["ssconf_basic_rss_protocol_" + node_sel]) != "undefined"){
			var remove_ssr = [ "ss_v2ray_plugin", "ss_v2ray_plugin_opts", "koolgame_udp","naive_protocol", "naive_user","v2ray_protocol", "v2ray_use_json", "v2ray_uuid", "v2ray_alterid", "v2ray_security", "v2ray_network", "v2ray_headtype_tcp", "v2ray_headtype_kcp", "v2ray_network_path", "v2ray_network_host","v2ray_network_tlshost","v2ray_network_flow", "v2ray_network_security", "allowinsecure","fragment","v2ray_mux_enable", "v2ray_mux_concurrency", "v2ray_json", "trojan_sni", "trojan_binary", "trojan_network","fingerprint","xray_publicKey","xray_shortId"];
			//console.log("use ssr");
			dbus["ss_basic_type"] = "1"
			dbus["ssconf_basic_type_" + node_sel] = "1"
			for (var i = 0; i < remove_ssr.length; i++) {
				dbus["ss_basic_" + remove_ssr[i]] = "";
				dbus["ssconf_basic_" + remove_ssr[i] + "_" + node_sel] = "";
			}
	} else if (typeof(db_ss["ssconf_basic_naive_protocol_" + node_sel]) != "undefined"){
			var remove_naive = [ "ss_v2ray_plugin", "ss_v2ray_plugin_opts", "koolgame_udp", "rss_protocol", "rss_protocol_param", "rss_obfs", "rss_obfs_param", "v2ray_protocol", "v2ray_use_json", "v2ray_uuid", "v2ray_alterid", "v2ray_security", "v2ray_network","v2ray_network_tlshost", "v2ray_headtype_tcp", "v2ray_headtype_kcp", "v2ray_network_path", "v2ray_network_host", "v2ray_network_flow","v2ray_network_security","allowinsecure", "fragment","v2ray_mux_enable", "v2ray_mux_concurrency", "v2ray_json", "trojan_sni", "trojan_binary", "trojan_network","fingerprint","xray_publicKey","xray_shortId"];
			//console.log("use NaiveProxy");
			dbus["ss_basic_type"] = "5"
			dbus["ssconf_basic_type_" + node_sel] = "5"
			for (var i = 0; i < remove_naive.length; i++) {
				dbus["ss_basic_" + remove_naive[i]] = "";
				dbus["ssconf_basic_" + remove_naive[i] + "_" + node_sel] = "";
			}		
	} else if (typeof(db_ss["ssconf_basic_v2ray_use_json_" + node_sel]) != "undefined"){
			var remove_v2ray = [ "naive_protocol", "naive_user", "koolgame_udp", "rss_protocol", "rss_protocol_param", "rss_obfs", "rss_obfs_param", "trojan_sni", "trojan_binary", "trojan_network"];
			//console.log("use v2ray");
			dbus["ss_basic_type"] = "3"
			dbus["ssconf_basic_type_" + node_sel] = "3"
			for (var i = 0; i < remove_v2ray.length; i++) {
				dbus["ss_basic_" + remove_v2ray[i]] = "";
				dbus["ssconf_basic_" + remove_v2ray[i] + "_" + node_sel] = "";
			}
	} else if (typeof(db_ss["ssconf_basic_trojan_binary_" + node_sel]) != "undefined" || (node_sel == "0" && hy2_on)) {
			    var remove_trojan = [ "koolgame_udp","naive_protocol", "naive_user", "rss_protocol", "rss_protocol_param", "rss_obfs", "rss_obfs_param", "v2ray_protocol", "v2ray_use_json", "v2ray_uuid", "v2ray_alterid", "v2ray_security", "v2ray_network", "v2ray_network_tlshost", "v2ray_headtype_tcp", "v2ray_headtype_kcp", "v2ray_network_security", "v2ray_network_flow", "v2ray_json","xray_publicKey","xray_shortId"];
                //console.log("use trojan");
                dbus["ss_basic_type"] = "4"
                dbus["ssconf_basic_type_" + node_sel] = "4"
                for (var i = 0; i < remove_trojan.length; i++) {
                    dbus["ss_basic_" + remove_trojan[i]] = "";
                    dbus["ssconf_basic_" + remove_trojan[i] + "_" + node_sel] = "";
                }
	} else {
				var remove_ss = [ "koolgame_udp","naive_protocol", "naive_user", "rss_protocol", "rss_protocol_param", "rss_obfs", "rss_obfs_param", "v2ray_protocol", "v2ray_use_json", "v2ray_uuid", "v2ray_alterid", "v2ray_security", "v2ray_network", "v2ray_network_host", "v2ray_network_tlshost", "v2ray_headtype_tcp", "v2ray_headtype_kcp", "v2ray_network_path", "v2ray_network_host", "v2ray_network_flow","v2ray_network_security", "v2ray_mux_enable", "v2ray_mux_concurrency", "v2ray_json","trojan_sni", "trojan_binary","trojan_network","fingerprint","allowinsecure","fragment","xray_publicKey","xray_shortId"];
				//console.log("use ss");
				dbus["ss_basic_type"] = "0"
				dbus["ssconf_basic_type_" + node_sel] = "0"
				for (var i = 0; i < remove_ss.length; i++) {
					dbus["ss_basic_" + remove_ss[i]] = "";
					dbus["ssconf_basic_" + remove_ss[i] + "_" + node_sel] = "";
				}
	} 

	if (E("ss_basic_enable").checked) {
		if (E("ss_basic_mode").value == "1") {
			db_ss["ss_basic_action"] = "1";
		} else if (E("ss_basic_mode").value == "2") {
			db_ss["ss_basic_action"] = "2";
		} else if (E("ss_basic_mode").value == "3") {
			db_ss["ss_basic_action"] = "3";
		} else if (E("ss_basic_mode").value == "5") {
			db_ss["ss_basic_action"] = "5";
		} else if (E("ss_basic_mode").value == "6") {
			db_ss["ss_basic_action"] = "6";
		}
	} else {
		db_ss["ss_basic_action"] = "0";
	}
	// 保存完整用户意图；真正发出请求时才与已确认的缓存计算差异。
	submit_ss_configuration(dbus, node_sel, resolveApplyTitle(dbus, node_sel, customTitle));
}

function submit_ss_configuration(post_dbus, savedNode, title) {
	post_dbus["SystemCmd"] = "ss_config.sh";
	post_dbus["action_mode"] = " Refresh ";
	post_dbus["current_page"] = "Main_Ss_Content.asp";
	// 所有校验完成且即将提交时才暂停轮询，拒绝保存不会留下永久 Waiting。
	checkss = 10001;
	resetExitAddresses();
	setStatusPower(false);
	connectionStatus("正在应用");
	push_data(post_dbus, savedNode, title);
}

function push_data(obj, savedNode, title) {
	var stoppingFromSwitch = obj.ss_basic_enable === "0" && E("ss_basic_enable").disabled;
	var submittedMain = savedNode !== undefined && String(savedNode) == E("ssconf_basic_node").value ? captureMainNodeForm() : null;
	var applyKey = obj.SystemCmd === "ss_config.sh" ? JSON.stringify([savedNode, obj]) : null;
	var requestId, action = db_ss.ss_basic_action;
	var dialogTitle = title || (applyKey ? resolveApplyTitle(obj, savedNode) : "");
	ssWriteAjax({
		type: "POST",
		url: '/applydb.cgi?p=ss',
		contentType: "application/x-www-form-urlencoded",
		dataType: 'text',
		error: function() {
			if (obj.SystemCmd === "ss_update.sh" && E("ss_apply_plugin_update")) {
				E("ss_apply_plugin_update").disabled = false;
			}
			if (requestId && ssCommandRequest === requestId && activeLogReads.command) {
				activeLogReads.command.pendingPost = false;
				activeLogReads.command.postDoneAt = Date.now();
				E("ss_command_log_info").textContent = "提交结果未获确认，正在检查路由器上的启停记录…";
			}
			if (stoppingFromSwitch) {
				E("ss_basic_enable").disabled = false;
				E("ss_basic_enable").checked = db_ss.ss_basic_enable == "1";
			}
			var wasPaused = checkss >= 10000;
			checkss = 0;
			if (wasPaused) setTimeout(get_ss_status_data, 4000);
			connectionStatus("配置保存失败，请重试", "crit");
			alert("配置保存失败，请重试。");
		},
		success: function(response) {
			if (obj.SystemCmd === "ss_update.sh" && E("ss_apply_plugin_update")) {
				E("ss_apply_plugin_update").disabled = false;
			}
			if (requestId && ssCommandRequest === requestId && activeLogReads.command) {
				activeLogReads.command.pendingPost = false;
				activeLogReads.command.postDoneAt = Date.now();
			}
			cacheSavedNodeSettings(obj);
			if (stoppingFromSwitch) E("ss_basic_enable").disabled = false;
			if (submittedMain && submittedMain.node == E("ssconf_basic_node").value) {
				mainNodeBaseline = submittedMain;
				mergeSavedMainNode(savedNode);
			}
			if (!requestId) {
				db_ss.ss_basic_action = action;
				openCommandDialog(action, dialogTitle);
				setTimeout(get_realtime_log, 500);
			}
		}
	}, function(options) {
		var delta = configurationDelta(obj);
		if (applyKey) {
			requestId = Date.now() + "-" + Math.floor(Math.random() * 1000000000);
			delta.ss_config_apply = configurationApplyRecord(obj, requestId);
			delta.ss_runtime_apply_id = requestId;
			delta.ss_runtime_apply_len = String(delta.ss_config_apply.length);
			ssCommandRequest = requestId;
			db_ss.ss_basic_action = action;
			openCommandDialog(action, dialogTitle);
			startApplyLog("command", requestId);
		}
		options.data = $.param(delta);
	}, applyKey);
}

function decode_show() {
	var temp_ss = ["ss_dnsmasq", "ss_wan_white_ip", "ss_wan_white_domain", "ss_wan_black_ip", "ss_wan_black_domain", "ss_basic_custom"];
	for (var i = 0; i < temp_ss.length; i++) {
		var el = E(temp_ss[i]);
		if (!el) {
			continue;
		}
		el.value = Base64.decode(el.value || "");
	}
	loadHy2GlobalForm();
}

function update_ss_ui(obj, nodeOnly) {
	//console.log("test2", obj);
	var node_sel = obj["ssconf_basic_node"];
	for (var field in obj) {
		//console.log("test3", field);
		var el = E(field);

		if (el != null && el.getAttribute("type") == "checkbox") {
			//console.log("param_check", el.id);
			if (obj[field] != "1") {
				el.checked = false;
			} else {
				el.checked = true;
			}
			continue;
		}

		if (el != null) {
		//console.log("param_others", el.id);
			el.value = obj[field];
		}
	}
	E("ss_basic_password").value = Base64.decode(E("ss_basic_password").value);
	E("ss_basic_v2ray_json").value = do_js_beautify(Base64.decode(E("ss_basic_v2ray_json").value));
}

var udp_runtime = null;
var udp_poll_tick = 0;
var runtimeRead = 0, runtimeReading = false;
var previousExitGeneration = "", observedExitGeneration = "", exitPending = true;
var exitWaitingSince = Date.now();
var p2aState = {
	coreTone: "idle", coreName: "", coreMemWarn: false, coreLogErr: false, coreTcpLost: false,
	coreMemMb: "", coreLimitMb: 0, coreTcpPkts: "—",
	dnsTone: "idle", dnsDetail: "", dnsFail: false, fastWantOff: false, dnsQueryBad: false,
	fgFailed: false, cnFailed: false, fgPending: true, fgReady: false
};

function udp_rt(key) {
	var source = udp_runtime || db_ss;
	return source[key];
}

function refresh_udp_runtime() {
	if (runtimeReading) return;
	runtimeReading = true;
	var read = ++runtimeRead;
	$.ajax({ url: "/dbconf?p=ss_runtime", dataType: "script", cache: false, timeout: 6000,
		success: function() {
			if (read !== runtimeRead || typeof db_ss_runtime === "undefined") return;
			udp_runtime = db_ss_runtime;
			showExitAddresses(udp_runtime);
		},
		error: function() {
			if (read === runtimeRead) showExitAddresses(null);
		},
		complete: function() {
			if (read !== runtimeRead) return;
			runtimeReading = false;
			update_core_indicator();
			update_udp_indicator();
			update_dns_indicator();
			update_p2a_connectors();
			update_status_banner();
		}
	});
}

function resetExitAddresses() {
	previousExitGeneration = observedExitGeneration || db_ss.ss_runtime_exit_generation || previousExitGeneration;
	runtimeRead++;
	runtimeReading = false;
	exitPending = true;
	exitWaitingSince = Date.now();
	showExitAddresses({});
}

function parseRuntimeMeta(text) {
	var out = {}, parts = String(text || "").split(/\s+/);
	for (var i = 0; i < parts.length; i++) {
		var idx = parts[i].indexOf("=");
		if (idx > 0) out[parts[i].slice(0, idx)] = parts[i].slice(idx + 1);
	}
	return out;
}

function exitReasonLabel(code) {
	if (!code) return "";
	if (code.indexOf("cached(") === 0) return "最近一次复测失败，暂沿用已确认结果：" + code.slice(7, -1);
	if (code.indexOf("curl_60_") !== -1) return "TLS 证书验证失败（证书不受信任、主机名不匹配或 CA 过旧）";
	if (code.indexOf("curl_35_tls") !== -1) return "TLS 握手失败";
	if (code.indexOf("curl_28_timeout") !== -1) return "探测超时";
	if (code.indexOf("curl_6_dns") !== -1) return "域名解析失败";
	if (code.indexOf("curl_7_connect") !== -1) return "连接被拒绝或不可达";
	if (code.indexOf("ip_mismatch") !== -1) return "双端点返回出口 IP 不一致";
	if (code.indexOf("loc_mismatch") !== -1) return "双端点返回国家码不一致";
	if (code.indexOf("ipv6_only") !== -1) return "仅返回 IPv6 出口地址";
	if (code.indexOf("socks") !== -1) return "本地 SOCKS 探测通道未就绪";
	return code;
}

function formatCoreUptime(secRaw) {
	if (secRaw === undefined || secRaw === null || secRaw === "" || secRaw === "-" || !/^\d+$/.test(String(secRaw))) return "—";
	var s = parseInt(secRaw, 10);
	if (s < 60) return s + "s";
	var m = Math.floor(s / 60);
	if (m < 60) return m + "m";
	var h = Math.floor(m / 60);
	m = m % 60;
	if (h < 24) return h + "h " + m + "m";
	var d = Math.floor(h / 24);
	h = h % 24;
	return d + "d " + h + "h";
}

function formatSessionBytes(raw) {
	if (raw === undefined || raw === null || raw === "" || raw === "-" || !/^\d+$/.test(String(raw))) return "—";
	var b = Number(raw);
	if (!isFinite(b) || b < 0) return "—";
	if (b < 1024) return Math.round(b) + "B";
	var kb = b / 1024;
	if (kb < 1024) return (kb < 10 ? kb.toFixed(1) : Math.round(kb)) + "K";
	var mb = kb / 1024;
	if (mb < 1024) return (mb < 100 ? mb.toFixed(1) : Math.round(mb)) + "M";
	var gb = mb / 1024;
	return (gb < 100 ? gb.toFixed(1) : Math.round(gb)) + "G";
}

function copyExitIp(el) {
	if (!el) return;
	var ip = el.getAttribute("data-copy");
	if (!ip || el.getAttribute("data-copying") === "1") return;
	function flash() {
		var orig = el.textContent || ip;
		el.setAttribute("data-copying", "1");
		el.textContent = "已复制 ✓";
		setTimeout(function() {
			el.removeAttribute("data-copying");
			if (el.getAttribute("data-copy") === ip) el.textContent = orig;
		}, 900);
	}
	if (typeof navigator !== "undefined" && navigator.clipboard && navigator.clipboard.writeText) {
		navigator.clipboard.writeText(ip).then(flash, flash);
		return;
	}
	if (typeof document !== "undefined" && document.createElement && document.body) {
		try {
			var ta = document.createElement("textarea");
			ta.value = ip;
			ta.style.position = "fixed";
			ta.style.opacity = "0";
			document.body.appendChild(ta);
			ta.select();
			document.execCommand("copy");
			document.body.removeChild(ta);
		} catch (e) {}
		flash();
	}
}

function resolveActiveNodeName() {
	var id = udp_rt("ss_runtime_active_node");
	if (!id || id === "0") id = db_ss.ssconf_basic_node;
	if (id && id !== "0") {
		var name = db_ss["ssconf_basic_name_" + id];
		if (name) return String(name);
		var host = db_ss["ssconf_basic_server_" + id];
		if (host) return String(host);
		return "节点 #" + id;
	}
	return db_ss.ss_basic_name || db_ss.ss_basic_server || "未选择节点";
}

function resolveFallbackCoreName() {
	var id = udp_rt("ss_runtime_active_node");
	if (!id || id === "0") id = db_ss.ssconf_basic_node;
	var type = (id && id !== "0" && typeof db_ss["ssconf_basic_type_" + id] !== "undefined") ? String(db_ss["ssconf_basic_type_" + id]) : String(db_ss.ss_basic_type || "");
	var tbin = (id && id !== "0" && typeof db_ss["ssconf_basic_trojan_binary_" + id] !== "undefined") ? String(db_ss["ssconf_basic_trojan_binary_" + id]) : String(db_ss.ss_basic_trojan_binary || "");
	var mth = (id && id !== "0" && typeof db_ss["ssconf_basic_method_" + id] !== "undefined") ? String(db_ss["ssconf_basic_method_" + id]) : String(db_ss.ss_basic_method || "");
	if (type === "4" || tbin) {
		if (tbin === "Hysteria2") return "HY2";
		if (tbin === "AnyTLS") return "AnyTLS";
		return "Xray";
	}
	if (type === "3" || (id && typeof db_ss["ssconf_basic_v2ray_use_json_" + id] !== "undefined")) return "Xray";
	if (type === "5" || (id && typeof db_ss["ssconf_basic_naive_protocol_" + id] !== "undefined")) return "Naive";
	if (type === "1" || (id && typeof db_ss["ssconf_basic_rss_protocol_" + id] !== "undefined")) return "SSR";
	if (mth && (mth.indexOf("2022-") === 0 || mth === "none")) return "Xray";
	return type ? "SS" : "—";
}

function resolveDnsModeName() {
	var mode = udp_rt("ss_runtime_dns_mode");
	if (mode) return String(mode);
	var map = {
		"1": "cdns", "2": "chinadns2", "3": "dns2socks", "4": "ss-tunnel",
		"5": "chinadns1", "6": "https_dns_proxy", "7": "v2ray_dns",
		"8": "直连DNS", "9": "SmartDNS", "10": "ChinaDNS-NG"
	};
	if (String(db_ss.ss_basic_mode) === "6") return "直连DNS";
	return map[String(db_ss.ss_foreign_dns || "3")] || "dns2socks";
}

function showExitAddresses(snapshot) {
	var off = E("ss_status1").getAttribute("data-off") === "true";
	var generation = snapshot && snapshot.ss_runtime_exit_generation;
	if (!off && generation && generation !== observedExitGeneration) {
		observedExitGeneration = generation;
		exitWaitingSince = Date.now();
	}
	var authority = snapshot && snapshot.ss_runtime_exit_snapshot;
	var meta = parseRuntimeMeta(authority);
	var fields = authority ? (meta.v === "1" ? [meta.gen, meta.cn_ip, meta.fg_ip] : []) :
		String(snapshot && snapshot.ss_runtime_exit_report || "").split(" ");
	var matched = /^\d+-\d+$/.test(generation) && generation !== previousExitGeneration &&
		fields.length === 3 && fields[0] === generation;
	// Old installations may expose only a report row. Never combine it with a separate meta read.
	var metaMatched = matched && meta.gen === generation;
	exitPending = !off && !matched && Date.now() - exitWaitingSince < 30000;
	p2aState.fgPending = exitPending && !p2aState.fgFailed;
	function set(id, address, metaKey) {
		var field = E(id);
		if (!field) return;
		field.hidden = off;
		if (off) {
			field.innerHTML = "";
			field.title = "";
			field.removeAttribute("data-copy");
			field.setAttribute("data-state", "off");
			return;
		}
		var ok = matched && isValidHy2IPv4(address);
		var state = ok ? "ready" : (snapshot && exitPending ? "pending" : "error");
		var value = ok ? address : (!snapshot ? "读取失败" : (state === "pending" ? "检测中…" : "未确认"));
		var reason = metaMatched ? (meta[metaKey] || "") : "";
		var metaNote = "";
		if (metaMatched) {
			var pieces = [];
			if (meta.time) pieces.push(meta.time);
			if (meta.tool) pieces.push(meta.tool);
			if (reason && reason.indexOf(":ok") === -1 && (!ok || reason.indexOf("cached(") === 0)) {
				pieces.push(exitReasonLabel(reason));
			}
			if (pieces.length) metaNote = "（" + pieces.join("，") + "）";
		}
		field.setAttribute("data-state", state);
		if (ok) {
			field.setAttribute("data-copy", address);
			field.className = "ss-exit-ip ss-hero-val ss-hero-mono";
			field.title = "点击复制出口 IPv4：" + address + metaNote;
		} else {
			field.removeAttribute("data-copy");
			field.className = "ss-exit-ip ss-hero-val " + (state === "pending" ? "ss-hero-idle" : "ss-hero-crit");
			if (!snapshot) field.title = "状态接口读取失败，稍后自动重试";
			else if (state === "pending") field.title = "正在检测出口 IPv4";
			else field.title = "出口 IPv4 暂未确认（不影响代理上网）" + metaNote;
		}
		field.innerHTML = tableText(value);
		if (id === "ss_exit_foreign") p2aState.fgReady = ok;
	}
	set("ss_exit_foreign", fields[2] || "", "fg");
	set("ss_exit_domestic", fields[1] || "", "cn");
	update_p2a_connectors();
	update_status_banner();
}

function statusChip(kind, label) {
	return '<span class="ss-chip ss-chip-' + kind + '">' + tableText(label) + '</span>';
}

function dotStatusHtml(tone, label, pulse) {
	return '<span class="ss-dot-status st-' + tone + (pulse ? ' st-pulse' : '') + '">' + tableText(label) + '</span>';
}

function dotPillHtml(label, cls) {
	return '<span class="ss-dot-pill' + (cls ? ' ' + cls : '') + '">' + tableText(label) + '</span>';
}

function runtimePacketCount(directKey, text, pattern, ready) {
	var raw = udp_rt(directKey);
	if (raw != null && String(raw) !== "") {
		if (/^\d+$/.test(String(raw))) return String(raw);
		if (String(raw) === "unknown") return "—";
	}
	if (text && pattern) {
		var m = pattern.exec(text);
		if (m) return m[1];
	}
	return "—";
}

function runtimeIndicator(id, html, detail, quiet) {
	if (!E(id)) return;
	E(id).innerHTML = html;
	E(id).title = detail || "";
	if (E(id + "_row")) E(id + "_row").setAttribute("data-quiet", quiet ? "true" : "false");
}

function update_core_indicator() {
	var off = E("ss_status1") && E("ss_status1").getAttribute("data-off") === "true";
	var raw = udp_rt("ss_runtime_core_snapshot") || "";
	var curGen = udp_rt("ss_runtime_exit_generation") || "";
	var m = raw ? parseRuntimeMeta(raw) : {};
	var valid = !off && m.v === "1" && m.core && (!curGen || !m.gen || m.gen === curGen);
	var coreName = valid ? m.core : resolveFallbackCoreName();
	var coreVer = (valid && m.ver && m.ver !== "-") ? ("v" + m.ver) : "";
	var state = valid ? (m.state || "ok") : "idle";
	var alive = valid ? m.alive === "1" : false;
	var tcp3333 = valid ? m.tcp3333 === "1" : false;
	var logErr = valid && m.log_err === "1";
	var rssKb = (valid && /^\d+$/.test(String(m.rss_kb || ""))) ? parseInt(m.rss_kb, 10) : -1;
	var freeKb = (valid && /^\d+$/.test(String(m.free_kb || ""))) ? parseInt(m.free_kb, 10) : -1;
	var limitMb = (valid && /^\d+$/.test(String(m.limit_mb || ""))) ? parseInt(m.limit_mb, 10) : 0;
	var memWarn = (limitMb > 0 && rssKb >= 0 && rssKb * 100 >= limitMb * 1024 * 80) || (freeKb >= 0 && freeKb < 30720);
	var memTone = !valid || !alive ? "idle" : (memWarn ? "warn" : "ok");
	var rssText = rssKb >= 0 ? (rssKb / 1024).toFixed(1) + "M" : "—";
	var freeText = freeKb >= 0 ? Math.round(freeKb / 1024) + "M 空闲" : "—";
	var memText = (rssKb < 0 && freeKb < 0) ? "—" : (rssText + " / " + freeText);
	var memColor = memTone === "warn" ? "#e5b74e" : (memTone === "idle" ? "#7b909a" : "#d2dce0");
	var upText = (valid && alive) ? formatCoreUptime(m.up_s) : "—";
	var txText = (valid && alive) ? formatSessionBytes(m.tx_b) : "—";
	var rxText = (valid && alive) ? formatSessionBytes(m.rx_b) : "—";
	var tcpText = (valid && alive && /^\d+$/.test(String(m.tcp_pkts || ""))) ? String(m.tcp_pkts) : "—";

	p2aState.coreTone = state;
	p2aState.coreName = coreName;
	p2aState.coreMemWarn = memWarn;
	p2aState.coreLogErr = logErr;
	p2aState.coreTcpLost = valid && (!alive || !tcp3333);
	p2aState.coreMemMb = rssKb >= 0 ? (rssKb / 1024).toFixed(1) + "M" : "";
	p2aState.coreLimitMb = limitMb;
	p2aState.coreTcpPkts = tcpText;

	if (E("ss_core_name")) E("ss_core_name").innerHTML = tableText(coreName);
	if (E("ss_core_ver")) E("ss_core_ver").innerHTML = tableText(coreVer);
	if (E("ss_core_uptime")) E("ss_core_uptime").innerHTML = tableText(upText);
	if (E("ss_core_tx")) E("ss_core_tx").innerHTML = tableText(txText);
	if (E("ss_core_rx")) E("ss_core_rx").innerHTML = tableText(rxText);
	if (E("ss_core_status")) {
		var label = state === "ok" ? "运行中" : (state === "warn" ? "运行告警" : (state === "crit" ? "进程异常" : "等待读取"));
		E("ss_core_status").className = "ss-dot-status st-" + state;
		E("ss_core_status").innerHTML = tableText(label);
	}
	if (E("ss_core_mem")) {
		E("ss_core_mem").className = "ss-dot-status st-" + memTone + " ss-mem-readout";
		E("ss_core_mem").innerHTML = '<span style="color:' + memColor + '">' + tableText(memText) + '</span>';
	}
	if (E("ss_core_alerts")) {
		var alertsHtml = "";
		if (p2aState.coreTcpLost) alertsHtml += dotPillHtml(":3333 丢失", "dot-crit");
		if (logErr) alertsHtml += dotPillHtml("日志报错", "dot-warn");
		E("ss_core_alerts").innerHTML = alertsHtml;
		E("ss_core_alerts").style.display = alertsHtml ? "" : "none";
	}
	if (E("ss_card_core")) {
		E("ss_card_core").className = "ss-mcard" + (state === "crit" ? " is-crit" : (state === "warn" ? " is-warn" : ""));
		var tip = [];
		if (valid) {
			tip.push("核心：" + coreName + (coreVer ? " " + coreVer : ""));
			tip.push("TCP/3333：" + (tcp3333 ? "监听正常" : "丢失"));
			if (limitMb > 0) tip.push("GOMEMLIMIT=" + limitMb + "MiB");
			if (m.time) tip.push("采样 " + m.time);
		} else {
			tip.push("等待核心状态采样");
		}
		E("ss_card_core").title = tip.join(" · ");
	}
}

function update_udp_indicator() {
	var state = udp_rt("ss_runtime_udp_state"), probe = udp_rt("ss_runtime_udp_probe");
	var token = udp_rt("ss_runtime_udp_token") || "", probeToken = udp_rt("ss_runtime_udp_probe_token") || "";
	var setting = udp_rt("ss_runtime_udp_text") || "", report = udp_rt("ss_runtime_udp_probe_text") || "";
	var time = udp_rt("ss_runtime_udp_probe_time");
	var staleProbe = /^rebuilding-/.test(token) || (token && probeToken && probeToken !== token);
	if (staleProbe) {
		probe = "pass";
		report = "";
		time = "";
	}
	var modes = {off: "关闭", disabled: "未启用", quic: "QUIC", quic_game: "QUIC+Game", full: "全量 UDP", game: "游戏模式"};
	var degraded = {
		degraded_node: ["warn", setting.indexOf("xtls-rprx-vision") !== -1 ? "普通 Vision 跳过 QUIC" : "节点不支持透明 UDP"],
		degraded_plugin: ["warn", "传输插件不支持 UDP"],
		degraded_kernel: ["crit", "透明代理规则异常"]
	};
	var stopped = state === "off" || state === "disabled";
	var result = degraded[state];
	var qPolicy = staleProbe ? "" : (udp_rt("ss_runtime_quic_policy") || "");
	var qState = staleProbe ? "" : (udp_rt("ss_runtime_quic_state") || "");
	var qMeta = parseRuntimeMeta(staleProbe ? "" : udp_rt("ss_runtime_quic_meta"));
	var exitGen = udp_rt("ss_runtime_exit_generation") || "";
	if (qMeta.gen && exitGen && qMeta.gen !== exitGen) {
		qPolicy = "";
		qState = "";
		qMeta = {};
	}
	var sockSample = staleProbe ? "" : String(udp_rt("ss_runtime_udp_socket_sample") || "");
	var sockParts = sockSample ? sockSample.split(/\s+/) : [];
	var sockDropDelta = (sockParts.length >= 6 && /^\d+$/.test(sockParts[5]) && parseInt(sockParts[5], 10) > 0) ? parseInt(sockParts[5], 10) : 0;

	var udpText = "", udpTone = "";
	var udpPkts = "", gamePkts = "", gameTone = "";
	if (result) {
		udpTone = result[0];
		udpText = result[1];
	} else if (stopped || !modes[state]) {
		udpText = stopped ? "关闭" : "未知";
	} else {
		if (probe === "fail") {
			udpTone = "crit";
			if (qPolicy === "quic_allowed") udpText = "QUIC 状态待核心恢复";
			else if (qPolicy === "prefer_tcp" && qState === "core_down") udpText = "核心异常 · QUIC 已回退 TCP";
			else if (qPolicy === "unavailable" && qState === "core_down") udpText = "核心异常 · QUIC 不可用";
			else udpText = "本机链路异常";
		} else if (qPolicy === "quic_allowed") {
			if (qState === "suspect") { udpTone = "warn"; udpText = "QUIC 复核中"; }
			else if (qState === "resource_pressure") { udpTone = "warn"; udpText = "QUIC 已放行 · 本机内存不足"; }
			else if (qState === "probe_error") { udpTone = "warn"; udpText = "QUIC 已放行 · 探测/控制异常"; }
			else udpText = state === "quic_game" ? "QUIC+Game" : "QUIC 已放行";
		} else if (qPolicy === "prefer_tcp") {
			if (qState === "core_down") { udpTone = "crit"; udpText = "核心异常 · QUIC 已回退 TCP"; }
			else if (qState === "pending") { udpText = "QUIC 探测中 · 暂优先 TCP"; }
			else if (qState === "recovering") { udpText = "QUIC 恢复复核 · 暂优先 TCP"; }
			else if (qState === "node_down") { udpTone = "crit"; udpText = "节点暂不可达"; }
			else if (qState === "resource_pressure") { udpTone = "warn"; udpText = "本机内存不足 · 暂优先 TCP"; }
			else if (qState === "probe_error" || qState === "stale" || qState === "site_error") { udpTone = "warn"; udpText = "QUIC 探测异常 · 暂优先 TCP"; }
			else { udpTone = "warn"; udpText = "QUIC 失败 · 已回退 TCP"; }
		} else if (qPolicy === "unavailable" && qState === "unsupported") {
			udpText = "自动 QUIC 不适用";
		} else if (qPolicy === "unavailable" && qState === "core_down") {
			udpTone = "crit";
			udpText = "核心异常 · QUIC 不可用";
		} else if (probe === "warn") {
			udpTone = "warn";
			udpText = "请核对游戏端口";
		} else if (probe === "pass" || !probe) {
			udpText = modes[state] + " · 等待检测";
		} else if (sockDropDelta > 0) {
			udpTone = "warn";
			udpText = "UDP 丢包(+" + sockDropDelta + ")";
		} else {
			udpText = modes[state];
		}

		if (state === "quic" && setting.indexOf("Game端口未配置") !== -1 && !udpTone) {
			udpTone = "warn";
			udpText += " · 游戏端口未生效";
		}
		if (probe !== "fail" && probe !== "unsupported") {
			var probed = probe === "ok" || probe === "flow" || probe === "warn";
			udpPkts = staleProbe ? "—" : runtimePacketCount("ss_runtime_udp_pkts", report, /TPROXY累计命中(\d+)包/, probed);
			if (state === "quic_game") {
				gamePkts = staleProbe ? "—" : runtimePacketCount("ss_runtime_udp_game_pkts", report, /Game端口入口累计(\d+)包/, probed);
				if (probe === "warn" && gamePkts === "0") gameTone = "warn";
			}
		}
	}

	var tcpVal = p2aState.coreTcpPkts || "—";
	var html = '<span class="ss-mpill" title="本次运行经 iptables REDIRECT 到 3333 的 TCP 新建连接数"><span class="ss-mpill-k">TCP</span><span class="ss-mpill-v ss-mpill-mono">' + tableText(tcpVal) + '</span></span>';
	var udpDisplay = udpPkts ? (udpText + " · " + udpPkts) : udpText;
	var udpPillCls = udpTone === "crit" ? " is-crit" : (udpTone === "warn" ? " is-warn" : "");
	html += '<span class="ss-mpill' + udpPillCls + '"><a class="ss-mpill-k ss-udp-hint" href="javascript:void(0);" onclick="openssHint(116)">UDP</a><span class="ss-mpill-v">' + tableText(udpDisplay) + '</span></span>';
	if (state === "quic_game" && probe !== "fail" && probe !== "unsupported" && gamePkts) {
		var gameCls = gameTone === "warn" ? " is-warn" : "";
		html += '<span class="ss-mpill' + gameCls + '" title="Game 端口入口累计命中包数' + (time ? "（" + tableText(time) + "）" : "") + '"><span class="ss-mpill-k">Game</span><span class="ss-mpill-v ss-mpill-mono">' + tableText(gamePkts) + '</span></span>';
	}

	var detail = setting;
	if (report && report !== setting) detail += (detail ? "\n" : "") + report;
	if (qPolicy && qPolicy !== "off" && !stopped) {
		var qParts = ["QUIC自动策略：" + qPolicy + (qState ? "（" + qState + "）" : "")];
		if (qMeta.target && qMeta.target !== "none") qParts.push("目标=" + qMeta.target + (qMeta.ver && qMeta.ver !== "0" ? " H" + qMeta.ver : "") + (qMeta.code && qMeta.code !== "0" ? "/" + qMeta.code : "") + (qMeta.ms && qMeta.ms !== "0" ? " " + qMeta.ms + "ms" : ""));
		if (qMeta.reason) qParts.push("原因=" + qMeta.reason);
		if (qMeta.time) qParts.push("时间=" + qMeta.time);
		detail += (detail ? "\n" : "") + qParts.join("，");
	}
	if (time && !stopped) detail += "\n最近检测 " + time;
	if (!state) detail = "应用配置后可读取实际档位与本机链路状态。";
	runtimeIndicator("ss_state4", html, detail, stopped);
}

function update_dns_indicator() {
	var state = udp_rt("ss_runtime_dns_state"), detail = udp_rt("ss_runtime_dns_text") || "";
	var fast = udp_rt("ss_runtime_dns_fastlookup");
	var dnsSnap = udp_rt("ss_runtime_dns_snapshot");
	var query = "", queryTime = "", querySource = "", queryReason = "";
	if (dnsSnap) {
		var m = parseRuntimeMeta(dnsSnap);
		var curRev = udp_rt("ss_runtime_config_revision") || "";
		var curGen = udp_rt("ss_runtime_exit_generation") || "";
		var validState = m.state === "ready" || m.state === "degraded" || m.state === "off" || m.state === "unknown";
		var revOk = !curRev || !m.rev || m.rev === "-" || m.rev === curRev;
		var genOk = !curGen || !m.gen || m.gen === "-" || m.gen === curGen;
		if (m.v === "1" && validState && revOk && genOk) {
			query = m.state;
			queryTime = (m.time && m.time !== "-") ? m.time : "";
			querySource = (m.source && m.source !== "-") ? m.source : "";
			queryReason = (m.reason && m.reason !== "-") ? m.reason : "";
		} else {
			// Invalid or stale snapshot must never fall back to separate legacy keys.
			query = "unknown";
		}
	} else {
		query = udp_rt("ss_runtime_dns_query_state");
		queryTime = udp_rt("ss_runtime_dns_query_time");
		querySource = udp_rt("ss_runtime_dns_query_source");
		queryReason = udp_rt("ss_runtime_dns_query_reason");
	}
	var sourceLabel = querySource === "recheck" ? "复测" : (querySource === "startup" ? "启动检测" : "");
	var metaText = (sourceLabel && queryTime) ? (sourceLabel + " " + queryTime) : (sourceLabel || queryTime || "");

	var activeNode = resolveActiveNodeName();
	if (E("ss_active_node_name")) {
		E("ss_active_node_name").innerHTML = tableText(activeNode);
		E("ss_active_node_name").title = activeNode;
	}
	var modeNames = {"1": "gfwlist 模式", "2": "大陆白名单模式", "3": "游戏模式", "5": "全局模式", "6": "回国模式"};
	if (E("mode_state")) {
		E("mode_state").textContent = modeNames[db_ss.ss_basic_mode] || "";
	}

	var dnsFail = state === "fail";
	var fastWantOff = fast === "want_but_off";
	var dnsQueryBad = query === "degraded" || query === "unknown";
	var coreDead = p2aState.coreTone === "crit";
	var dnsTone = "ok", dnsLabel = "正常";
	if (dnsFail) { dnsTone = "crit"; dnsLabel = "规则异常"; }
	else if (dnsQueryBad || fastWantOff) { dnsTone = "warn"; dnsLabel = query === "degraded" ? "解析超时" : (fastWantOff ? "挂载异常" : "待确认"); }
	else if (coreDead) { dnsTone = "warn"; dnsLabel = "待恢复"; }
	else if (state === "off") { dnsTone = "idle"; dnsLabel = "未劫持"; }
	else if (!state) { dnsTone = "idle"; dnsLabel = "等待读取"; }

	p2aState.dnsTone = dnsTone;
	p2aState.dnsFail = dnsFail;
	p2aState.fastWantOff = fastWantOff;
	p2aState.dnsQueryBad = dnsQueryBad;

	if (E("ss_dns_status")) {
		E("ss_dns_status").className = "ss-dot-status st-" + dnsTone;
		E("ss_dns_status").innerHTML = tableText(dnsLabel);
	}

	var html = "";
	if (state === "default") html += dotPillHtml("UDP/53", "");
	else if (state === "fail") html += dotPillHtml("UDP/53 规则异常", "dot-crit");
	else if (state === "off") html += dotPillHtml("未劫持", "dot-idle");
	else html += dotPillHtml("UDP/53", "dot-idle");

	if (fast === "on") html += dotPillHtml("fastlookup", "");
	else if (fast === "want_but_off") {
		html += dotPillHtml("fastlookup 未生效", "dot-crit");
		detail += "\n已请求替换 dnsmasq，但实际未挂载，请检查配置预检和挂载日志。";
	}

	var dnsMode = resolveDnsModeName();
	if (dnsMode) {
		var modeCls = (dnsQueryBad || coreDead) ? "dot-warn" : (state ? "" : "dot-idle");
		html += dotPillHtml(dnsMode, modeCls);
	}

	if (!state) detail = "应用配置后可读取 DNS 劫持状态。";
	if (query === "degraded") {
		detail += "\n本地 DNS 服务已启动，" + (sourceLabel ? sourceLabel + "时的" : "最近") + "实际解析超时、失败或未获得 IPv4" + (queryTime ? "（" + queryTime + "）" : "") + "。";
	} else if (query === "unknown") {
		detail += "\n最近一次 DNS 检测状态发布失败或快照无效，等待重新检测。";
	} else if (query === "ready" && metaText) {
		detail += "\n实际 DNS 解析正常（" + metaText + "）。";
	}
	if (queryReason && (query === "ready" || query === "degraded")) detail += "\nDNS 探测结果：" + queryReason;
	if (E("ss_state5_row")) {
		E("ss_state5_row").className = "ss-mcard" + (dnsTone === "crit" ? " is-crit" : (dnsTone === "warn" ? " is-warn" : ""));
	}
	runtimeIndicator("ss_state5", html, detail, state === "off" && fast !== "want_but_off" && fast !== "on" && !dnsQueryBad);
}

function update_p2a_connectors() {
	var l1 = p2aState.coreTone === "crit" ? "#f28b82" : (p2aState.coreTone === "warn" ? "#e5b74e" : "rgba(158,176,184,.42)");
	var fgColor = p2aState.fgFailed ? "#f28b82" : (p2aState.fgPending ? "#66b8e0" : "rgba(102,184,224,.62)");
	if (E("ss_conn_1_line")) {
		E("ss_conn_1_line").setAttribute("stroke", l1);
		if (p2aState.coreTone === "crit") E("ss_conn_1_line").setAttribute("stroke-dasharray", "4 3");
		else E("ss_conn_1_line").removeAttribute("stroke-dasharray");
	}
	if (E("ss_conn_1_dot")) E("ss_conn_1_dot").setAttribute("fill", l1);
	if (E("ss_conn_fg_path")) {
		E("ss_conn_fg_path").setAttribute("stroke", fgColor);
		if (p2aState.fgFailed || p2aState.fgPending) E("ss_conn_fg_path").setAttribute("stroke-dasharray", "4 3");
		else E("ss_conn_fg_path").removeAttribute("stroke-dasharray");
	}
	if (E("ss_conn_fg_dot")) E("ss_conn_fg_dot").setAttribute("fill", fgColor);
	if (E("ss_card_fg")) E("ss_card_fg").className = "ss-mcard ss-exit-card-fg" + (p2aState.fgFailed ? " is-crit" : "");
	if (E("ss_fg_pip")) E("ss_fg_pip").className = "ss-exit-pip " + (p2aState.fgFailed ? "pip-crit" : "pip-fg");
}

function update_status_banner() {
	var banner = E("ss_status_banner");
	if (!banner) return;
	var off = E("ss_status1") && E("ss_status1").getAttribute("data-off") === "true";
	if (off) {
		banner.style.display = "none";
		banner.innerHTML = "";
		return;
	}
	var kind = "", text = "", cta = "";
	if (p2aState.coreTone === "crit") {
		kind = "crit";
		text = (p2aState.coreName || "代理") + " 核心进程已退出（TCP/3333 监听丢失）— 代理已中断，请查看详细状态或重新应用";
		cta = "详细状态";
	} else if (p2aState.fgFailed) {
		kind = "crit";
		text = p2aState.cnFailed ? "国外与国内连通性均检测失败 — 请检查路由器上游网络" : "国外代理不可达（国内直连正常）— 请检查当前节点连通性或切换节点";
		cta = "详细状态";
	} else if (p2aState.coreTone === "warn") {
		kind = "warn";
		var reasons = [];
		if (p2aState.coreMemWarn) reasons.push(p2aState.coreLimitMb > 0 ? ("内存逼近 " + p2aState.coreLimitMb + "MiB 上限（" + p2aState.coreMemMb + "）") : "路由器可用内存偏低");
		if (p2aState.coreLogErr) reasons.push("错误日志非空");
		text = (p2aState.coreName || "代理核心") + " " + (reasons.length ? reasons.join("且") : "存在运行告警") + " — 建议打开详细状态排查";
		cta = "详细状态";
	} else if (p2aState.dnsFail || p2aState.fastWantOff || p2aState.dnsQueryBad) {
		kind = "warn";
		var dParts = [];
		if (p2aState.dnsFail) dParts.push("DNS 劫持规则异常");
		if (p2aState.fastWantOff) dParts.push("fastlookup 未挂载");
		if (p2aState.dnsQueryBad) dParts.push("本地 DNS 解析超时或未确认");
		text = dParts.join("且") + " — 可能导致域名解析异常";
		cta = "详细状态";
	} else if (p2aState.fgPending) {
		kind = "info";
		text = "正在探测出口 IP 与连通性…";
	}
	if (!kind) {
		banner.style.display = "none";
		banner.innerHTML = "";
		return;
	}
	banner.className = "ss-banner ss-banner-" + kind;
	banner.innerHTML = dotStatusHtml(kind, text, kind === "info") +
		(cta ? '<button type="button" class="ss-banner-cta" onclick="get_proc_status()">' + tableText(cta) + '</button>' : "");
	banner.style.display = "";
}

function is_retired_koolgame_node(node) {
	if (!node) return false;
	var marker = db_ss["ssconf_basic_koolgame_udp_" + node];
	return marker === "0" || marker === "1" || String(db_ss["ssconf_basic_type_" + node]) == "2" ||
		(String(db_ss["ssconf_basic_node"]) == String(node) && String(db_ss["ss_basic_type"]) == "2");
}

function block_retired_koolgame_node(node) {
	if (!is_retired_koolgame_node(node)) return false;
	alert("koolgame 节点已退役，只能删除。请改选普通节点后再保存或应用。");
	return true;
}

function valid_node_editor_type(flag) {
	if (["shadowsocks", "shadowsocksR", "naive", "v2ray", "trojan"].indexOf(flag) >= 0) return true;
	alert(flag == "gameV2" ? "koolgame 节点已退役，不能新增或编辑。" : "节点类型无效，未提交修改。");
	return false;
}

function is_ss_node() {
	// 游戏模式仅限SS协议(ss-libev)：SSR/koolgame/naive/v2ray/trojan节点及SS2022(经xray运行)均不支持
	var node_sel = E("ssconf_basic_node").value;
	if (node_sel == "0" && hasLegacyHy2Snapshot()) return false;
	if (is_retired_koolgame_node(node_sel)) return false;
	if (typeof(db_ss["ssconf_basic_rss_protocol_" + node_sel]) != "undefined") return false;
	if (typeof(db_ss["ssconf_basic_koolgame_udp_" + node_sel]) != "undefined") return false;
	if (typeof(db_ss["ssconf_basic_naive_protocol_" + node_sel]) != "undefined") return false;
	if (typeof(db_ss["ssconf_basic_v2ray_use_json_" + node_sel]) != "undefined") return false;
	if (typeof(db_ss["ssconf_basic_trojan_binary_" + node_sel]) != "undefined") return false;
	var mth = db_ss["ssconf_basic_method_" + node_sel];
	if (typeof(mth) == "undefined" && E("ss_basic_method")) mth = E("ss_basic_method").value;
	if (mth && (mth.indexOf("2022-") == 0 || mth == "none")) return false;
	return true;
}

// Game端口语法检查（与后端 validate_game_ports 同规则）：单端口或"低-高"段，逗号分隔，
// 端口1-65535，multiport总槽位≤15（端口段占2），首位必须1-9不允许前导零。
// 前导零必须在这里就拦住：iptables 的 xtables_strtoul 以 base 0 解析端口，07777 会被当成
// 八进制 4095 静默生效，08/09 则让 iptables 直接拒绝规则。parseInt(x,10) 看不出这个差别，
// 所以判断只能落在正则形状上，且必须与后端正则保持一致。
function game_port_syntax_ok(gp) {
	if (!/^[1-9]\d{0,4}(-[1-9]\d{0,4})?(,[1-9]\d{0,4}(-[1-9]\d{0,4})?)*$/.test(gp)) return false;
	var segs = gp.split(","), slots = 0;
	for (var gi = 0; gi < segs.length; gi++) {
		var pr = segs[gi].split("-");
		var lo = parseInt(pr[0], 10);
		var hi = pr.length > 1 ? parseInt(pr[1], 10) : lo;
		if (!(lo >= 1 && lo <= 65535 && hi >= 1 && hi <= 65535 && lo <= hi)) return false;
		slots += (pr.length > 1 ? 2 : 1);
	}
	return slots <= 15;
}

// Game端口失焦即时校验：非法时红框+行内提示；合法时去空格规范化写回。保存时复用。
function check_game_port_input() {
	var el = E("ss_basic_udp_sync_game_port");
	if (!el) return true;
	var tip = E("ss_basic_udp_sync_game_port_tip");
	var gp = el.value.replace(/\s+/g, "");
	el.value = gp;
	var ok = (gp == "" || game_port_syntax_ok(gp));
	el.style.borderColor = ok ? "" : "#F46";
	if (tip) tip.style.display = ok ? "none" : "";
	return ok;
}

// 与后端相同的单端口规则，防止 iptables 将前导零解释为八进制。
function check_ssh_port_input() {
	var el = E("ss_basic_ssh_port");
	var port = $.trim(el.value);
	if (!port) port = "22";
	el.value = port;
	var ok = /^[1-9]\d{0,4}$/.test(port) && Number(port) <= 65535;
	el.setAttribute("aria-invalid", ok ? "false" : "true");
	showhide("ss_basic_ssh_port_tip", !ok);
	return ok;
}

function update_ssh_bypass_form() {
	E("ss_basic_ssh_port").disabled = !E("ss_basic_ssh_bypass").checked;
}

// 节点【对话框】里正在编辑的那个节点是不是 SS 协议。
// 不能用 is_ss_node() —— 那读的是 ssconf_basic_node，即"当前生效节点"；
// 而"添加节点"时对话框里的节点还不存在，它的 ssconf_basic_*_<n> 键在 db_ss 里查不到，
// 于是 is_ss_node() 实际是拿【旧的生效节点】在判断：当前生效节点若是
// Hysteria2/V2Ray 之类，即便你正在添加的是 SS 节点，游戏模式也会被错误置灰。
// 对话框的类型由 tabclickhandler 写进 save_flag / #vpnc_type，这才是该看的东西。
function is_ss_node_dialog() {
	var t = (typeof(save_flag) != "undefined" && save_flag) ? save_flag : (E("vpnc_type") ? E("vpnc_type").value : "");
	// save_flag 取值：shadowsocks / shadowsocksR / naive / v2ray / trojan
	if (t != "shadowsocks") return false;
	// SS2022 与 none 经 xray 运行（type 3），同样不支持游戏模式
	var m = E("ss_node_table_method");
	if (m && m.value && (m.value.indexOf("2022-") == 0 || m.value == "none")) return false;
	return true;
}

function set_game_option(sel, ok) {
	if (!sel) return;
	for (var i = 0; i < sel.options.length; i++) {
		if (sel.options[i].value == "3") sel.options[i].disabled = !ok;
	}
	if (!ok && sel.value == "3") sel.value = "2";
}

function apply_game_mode_limit() {
	// 两处 select 的判断依据【不同】，此前共用 is_ss_node() 是错的：
	//   主界面的模式    -> 看【当前生效节点】
	//   节点对话框的模式 -> 看【对话框里正在编辑的节点】
	set_game_option(E("ss_basic_mode"), is_ss_node());
	set_game_option(E("ss_node_table_mode"), is_ss_node_dialog());
}

// 当前账号表单是否正在编辑 Hysteria2。先按节点字段判定协议族，
// 避免 SS/VLESS 页面隐藏的 Trojan 下拉框残值误判，再读取尚未保存的协议选择。
function is_hy2_node() {
	var node_sel = E("ssconf_basic_node").value;
	if (is_retired_koolgame_node(node_sel)) return false;
	if (!/^[1-9][0-9]*$/.test(node_sel)) return hasLegacyHy2Snapshot() && E("ss_basic_trojan_binary").value == "Hysteria2";
	var other_types = ["rss_protocol", "koolgame_udp", "naive_protocol", "v2ray_use_json"];
	for (var i = 0; i < other_types.length; i++) {
		if (typeof(db_ss["ssconf_basic_" + other_types[i] + "_" + node_sel]) != "undefined") return false;
	}
	var protocol = E("ss_basic_trojan_binary");
	return typeof(db_ss["ssconf_basic_trojan_binary_" + node_sel]) != "undefined" &&
		protocol && protocol.value == "Hysteria2";
}

// Hysteria2 节点下把「同步UDP与TCP」整档置 0 并禁用。
//
// 为什么是禁用而不是留着让用户选：hysteria 的 udpTProxy 在本固件内核上【结构性不可用】。
// 它只把每个 (src,dst) 的首包交给通配监听器，随后建一个 connected IP_TRANSPARENT socket，
// 指望内核把该四元组的后续包直接投递给它；这个接管靠 xt_TPROXY 的两段查找
// （先 established 后 listener），而 UDP 的 established 那段是 2.6.37 才进主线的，
// 本插件只支持的 Merlin AM380 内核是 2.6.36.4，没有。
// 于是每个包都落回通配监听器、每包新建一次会话，服务端按 SessionID 分配出站 socket，
// 游戏服务器看到的源端口每包都在变 —— 会话永远建不起来，同时几十个孤儿会话空转烧CPU。
// 后端 udp_tproxy_supported 已经不再把 Hysteria2 算作支持，界面留一个"选了也没用"的
// 下拉框只会让人以为是别处坏了，所以这里跟着置灰并写明原因。
function apply_hy2_udp_limit() {
	var sel = E("ss_basic_udp_sync");
	if (!sel) return;
	var hy2 = is_hy2_node();
	if (hy2) {
		// 仅供本页来回切换时恢复显示；Hysteria2 下提交仍保存 0，
		// 保留真机验证过的强制关闭行为，不把缓存值写入配置。
		if (sel.value != "0") sel.setAttribute("data-pre-hy2", sel.value);
		sel.value = "0";
	} else if (sel.disabled && sel.getAttribute("data-pre-hy2")) {
		// 从 hy2 切回 Xray 系节点：把锁定前的档位原样还回去。
		// 这里读的 sel.disabled 还是上一轮的状态，正好用来判断"刚才是锁着的"。
		sel.value = sel.getAttribute("data-pre-hy2");
		sel.removeAttribute("data-pre-hy2");
	}
	sel.disabled = hy2;
	// 禁用的 select 仍然可以被 E(id).value 读到，params_input 那套收集方式不受影响。
	showhide("ss_basic_udp_sync_hy2_note", hy2);
	if (E("ss_basic_udp_sync_vision_note")) {
		var nodeEl = E("ssconf_basic_node"), useJsonEl = E("ss_basic_v2ray_use_json");
		var protoEl = E("ss_basic_v2ray_protocol"), flowEl = E("ss_basic_v2ray_network_flow");
		var netEl = E("ss_basic_v2ray_network"), secEl = E("ss_basic_v2ray_network_security"), headEl = E("ss_basic_v2ray_headtype_tcp");
		var qAutoEl = E("ss_basic_quic_auto");
		var nodeSel = nodeEl ? nodeEl.value : "";
		var isV2ray = typeof(db_ss["ssconf_basic_v2ray_use_json_" + nodeSel]) != "undefined";
		var visionAllowed = xrayFlowAllowed(protoEl ? protoEl.value : "", netEl ? netEl.value : "", secEl ? secEl.value : "", headEl ? headEl.value : "");
		var qAutoTier = !hy2 && (sel.value == "2" || sel.value == "3");
		var qAutoOn = qAutoTier && qAutoEl && qAutoEl.checked;
		var visionConflict = !hy2 && isV2ray && useJsonEl && !useJsonEl.checked &&
			visionAllowed &&
			flowEl && flowEl.value == "xtls-rprx-vision" && sel.value != "0" && !qAutoOn;
		showhide("ss_basic_udp_sync_vision_note", visionConflict);
	}
	if (E("ss_basic_quic_auto_tr")) {
		showhide("ss_basic_quic_auto_tr", !hy2 && (sel.value == "2" || sel.value == "3"));
	}
}

function setSecretVisibility(button, reveal) {
	var input = E(button.getAttribute("aria-controls"));
	input.type = reveal ? "text" : "password";
	button.setAttribute("aria-pressed", String(reveal));
	button.textContent = reveal ? "隐藏" : "显示";
}

function maskAccountSecrets() {
	["ss_basic_password", "ss_basic_v2ray_uuid", "ss_basic_rss_protocol_param", "ss_basic_hy2_obfs_password"].forEach(function(id) {
		var button = E(id + "_visibility");
		if (button && button.getAttribute("aria-pressed") === "true") setSecretVisibility(button, false);
	});
}

function verifyFields(r) {
	if (r && r.id === "ss_node_table_v2ray_use_json") maskEditorSecrets();
	if (r && (r.id === "ss_basic_trojan_binary" || r.id === "ss_basic_v2ray_use_json")) maskAccountSecrets();
	if (r && r.id === "ss_basic_v2ray_network_security" && r.value === "reality" &&
		E("ss_basic_fingerprint") && (!E("ss_basic_fingerprint").value || E("ss_basic_fingerprint").value === "none")) {
		E("ss_basic_fingerprint").value = "chrome";
	}
	updateXrayCapabilities("ss_basic_");
	updateXrayCapabilities("ss_node_table_");
	// some variable
	var node_sel = E("ssconf_basic_node").value;
	var retired_node = is_retired_koolgame_node(node_sel);
	showhide("ss_basic_retired_node_note", retired_node);
	E("ss_basic_save").disabled = retired_node && E("ss_basic_enable").checked;
	apply_game_mode_limit();
	// 也在这里调一次：update_visibility() 只挂在标签页切换上，而换节点走的是 verifyFields。
	// 少了这句，用户在「全局设定」页里从 VLESS 切到 hy2，锁定要等切一次标签页才生效。
	apply_hy2_udp_limit();
	var ssmode = E("ss_basic_mode").value;
    var ss_on = false;
    var ssr_on = false;
    var v2ray_on = false;
    var trojan_on = false;
	var naive_on = false;
	if (node_sel == "0" && hasLegacyHy2Snapshot()) {
		trojan_on = true;
		$("#server_th").html('<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(2)">服务器</a>');
		$("#port_th").html('<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(3)">服务器端口</a>');
	}else if (typeof(db_ss["ssconf_basic_rss_protocol_" + node_sel]) != "undefined"){
        ssr_on = true;
		$("#server_th").html('<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(2)">服务器</a>');
		$("#port_th").html('<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(3)">服务器端口</a>');
	}else if(typeof(db_ss["ssconf_basic_koolgame_udp_" + node_sel]) != "undefined"){
		$("#server_th").html('<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(2)">服务器</a>');
		$("#port_th").html('<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(3)">服务器端口</a>');
	}else if(typeof(db_ss["ssconf_basic_naive_protocol_" + node_sel]) != "undefined"){
		naive_on = true;
		$("#server_th").html('<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(2)">服务器</a>');
		$("#port_th").html('<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(3)">服务器端口</a>');		
		$("#port_th").html('<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(3)">服务器端口</a>');
		$("#port_th").html('<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(3)">服务器端口</a>');		
	}else if(typeof(db_ss["ssconf_basic_v2ray_use_json_" + node_sel]) != "undefined"){
		v2ray_on = true;
		$("#server_th").html('<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(51)"><font color="#ffcc00">地址（address）</font></a>');
		$("#port_th").html('<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(50)"><font color="#ffcc00">端口（port）</font></a>');
	}else if (typeof(db_ss["ssconf_basic_trojan_binary_" + node_sel])  != "undefined") {
		trojan_on = true;
		$("#server_th").html('<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(2)">服务器</a>');
        $("#port_th").html('<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(3)">服务器端口</a>');			
	}else{
		ss_on = true;
		$("#server_th").html('<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(2)">服务器</a>');
		$("#port_th").html('<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(3)">服务器端口</a>');
	}
	
	// pop out node add
	if (node_global_max == 0 && poped == 0 && !hasLegacyHy2Snapshot()) {
		pop_node_add();
	}

	var modeNames = {"1": "gfwlist 模式", "2": "大陆白名单模式", "3": "游戏模式", "5": "全局模式", "6": "回国模式"};
	if (E("mode_state")) E("mode_state").textContent = modeNames[db_ss.ss_basic_mode] || "";
	update_core_indicator();
	update_udp_indicator();
	update_dns_indicator();
	update_p2a_connectors();
	update_status_banner();

	//ss-libev
	showhide("ss_v2ray_plugin", ss_on);
	showhide("ss_v2ray_plugin_opts", (ss_on && E("ss_basic_ss_v2ray_plugin").value != "0"));
	//ssr-libev
	showhide("ss_basic_rss_protocol_param_tr", (ssr_on));
	showhide("ss_basic_rss_protocol_tr", (ssr_on));
	showhide("ss_basic_rss_obfs_tr", (ssr_on));
	showhide("ss_basic_ticket_tr", (ssr_on));
	//naive
	showhide("ss_naive_protocol_tr", naive_on);
	showhide("ss_naive_user_tr", naive_on);
	showhide("ss_naive_binary_update_tr", naive_on);
	//v2ray
	var json_on = E("ss_basic_v2ray_use_json").checked == true;
	var json_off = E("ss_basic_v2ray_use_json").checked == false;
	var http_on = E("ss_basic_v2ray_network").value == "tcp" && E("ss_basic_v2ray_headtype_tcp").value == "http";
	var serviceName_on = E("ss_basic_v2ray_network").value == "grpc";
	//trojan-go also need use ws paramter
	var host_on = E("ss_basic_v2ray_network").value == "ws" || E("ss_basic_v2ray_network").value == "h2" || http_on || E("ss_basic_trojan_network").value == "1" ;
	var path_on = E("ss_basic_v2ray_network").value == "ws" || E("ss_basic_v2ray_network").value == "h2" || E("ss_basic_trojan_network").value == "1" || E("ss_basic_v2ray_network").value == "kcp";
	var trojan_binary_on = E("ss_basic_trojan_binary").value;
	var trojango_on = trojan_binary_on == "Trojan-Go";
	var hy2_on = trojan_binary_on == "Hysteria2";
	var tls_on =  E("ss_basic_v2ray_network_security").value == "tls";
	var reality_on = E("ss_basic_v2ray_protocol").value == "vless" && E("ss_basic_v2ray_network_security").value == "reality";
	var vision_on = xrayFlowAllowed(E("ss_basic_v2ray_protocol").value, E("ss_basic_v2ray_network").value, E("ss_basic_v2ray_network_security").value, E("ss_basic_v2ray_headtype_tcp").value);
		
	showhide("pass_tr", (!v2ray_on));
	showhide("method_tr", (!v2ray_on) && (!trojan_on) && (!naive_on));
	showhide("server_tr", (json_off));
	showhide("port_tr", (json_off));
	showhide("v2ray_use_json_basic_tr", v2ray_on);
	showhide("v2ray_uuid_basic_tr", (v2ray_on && json_off));
	showhide("v2ray_alterid_basic_tr", (v2ray_on && json_off && E("ss_basic_v2ray_protocol").value == "vmess"));
	showhide("v2ray_protocol_basic_tr", (v2ray_on && json_off));
	showhide("v2ray_security_basic_tr", (v2ray_on && json_off && E("ss_basic_v2ray_protocol").value == "vmess"));
	showhide("xray_publicKey_basic_tr", (v2ray_on && json_off && reality_on));
	showhide("xray_shortId_basic_tr", (v2ray_on && json_off && reality_on));
	showhide("v2ray_network_basic_tr", (v2ray_on && json_off));
	showhide("v2ray_headtype_tcp_basic_tr", (v2ray_on && json_off && E("ss_basic_v2ray_network").value == "tcp"));
	showhide("v2ray_headtype_kcp_basic_tr", (v2ray_on && json_off && E("ss_basic_v2ray_network").value == "kcp"));
	showhide("v2ray_serviceName_basic_tr", (v2ray_on && json_off && serviceName_on));
	showhide("v2ray_network_host_basic_tr", ((v2ray_on && json_off && host_on) || (trojan_on && trojango_on && host_on)));
	showhide("v2ray_network_path_basic_tr", ((v2ray_on && json_off && path_on) || (trojan_on && trojango_on && path_on)));
	showhide("v2ray_network_tlshost_basic_tr", (v2ray_on && json_off && (tls_on || reality_on)));
	showhide("v2ray_network_flow_basic_tr", (v2ray_on && json_off && vision_on));
	showhide("vision_flow_opt_basic" , (v2ray_on && json_off && vision_on));
	
	showhide("v2ray_network_security_basic_tr", (v2ray_on && json_off));
	showhide("v2ray_mux_enable_basic_tr", ((trojan_on && trojango_on)|| (v2ray_on && json_off)));
	showhide("v2ray_mux_concurrency_basic_tr", (((trojan_on && trojango_on) || (v2ray_on && json_off)) && E("ss_basic_v2ray_mux_enable").checked));
	showhide("v2ray_json_basic_tr", (v2ray_on && json_on));
	showhide("v2ray_binary_update_tr", v2ray_on);
	//trojan Hysteria2
	showhide("trojan_binary_basic_tr", trojan_on);
	showhide("trojan_network_basic_tr", (trojan_on && trojango_on));
	showhide("trojan_sni_basic_tr", trojan_on);
	showhide("ss_hysteria_binary_update_tr", (trojan_on && hy2_on));
	updateHy2GlobalForm();
	updateHy2GlobalForm("ss_node_table_");
	//mixed variables
	showhide("allowinsecure_basic_tr", ((trojan_on && !trojango_on) || (v2ray_on && json_off && tls_on)));
	showhide("fragment_basic_tr", ((trojan_on && trojan_binary_on == "Trojan") || (v2ray_on && json_off && (tls_on || E("ss_basic_fragment").checked))));
	showhide("fingerprint_basic_tr", (trojan_on && trojango_on) || (v2ray_on && json_off));
	
	// dns pannel
	showhide("dns_plan_foreign", true);
	//node add/edit pannel
	if (save_flag == "shadowsocks") {
		E('allowinsecure_tr').style.display = "none";
		E('fragment_tr').style.display = "none";
		showhide("ss_v2ray_plugin_support", ($("#ss_node_table_mode").val() != "3"));
		showhide("ss_v2ray_plugin_opts_support", ($("#ss_node_table_mode").val() != "3" && $("#ss_node_table_ss_v2ray_plugin").val() != "0"));
	}
	else if (save_flag == "trojan") {
		E('trojan_sni_tr').style.display = "";
		E('trojan_binary_tr').style.display = "";

		var trojan_binary_off_1 = E("ss_node_table_trojan_binary").value;
		var trojango_on_1 = trojan_binary_off_1 == "Trojan-Go";
		var anytls_on_1 = trojan_binary_off_1 == "AnyTLS";

		if (trojan_binary_off_1 == "Trojan" ) {
			E('allowinsecure_tr').style.display = "";
			E('fragment_tr').style.display = "";
			E('v2ray_mux_enable_tr').style.display = "none";
			E('v2ray_mux_concurrency_tr').style.display = "none";
		}else if (trojan_binary_off_1 == "Hysteria2" || anytls_on_1) {
			E('allowinsecure_tr').style.display = "";
			E('fragment_tr').style.display = "none";
			E('v2ray_mux_enable_tr').style.display = "none";
			E('v2ray_mux_concurrency_tr').style.display = "none";
		}
		else{
			E('allowinsecure_tr').style.display = "none";
			E('fragment_tr').style.display = "none";
			E('v2ray_mux_enable_tr').style.display = "";
			E('v2ray_mux_concurrency_tr').style.display = "";
			showhide("v2ray_mux_concurrency_tr", (E("ss_node_table_v2ray_mux_enable").checked));
		}
		
		showhide("trojan_network_tr", trojango_on_1);
		showhide("fingerprint_tr", trojango_on_1);
		var host_on_4 = E("ss_node_table_trojan_network").value == "1" ;
		var path_on_4 = E("ss_node_table_trojan_network").value == "1" ;	

//		showhide("method_tr", trojango_on_1);
//		showhide("ss_v2ray_plugin", trojango_on_1);
//		showhide("ss_v2ray_plugin_opts", trojango_on_1);
		showhide("v2ray_network_host_tr", (trojango_on_1 && host_on_4));
		showhide("v2ray_network_path_tr", (trojango_on_1 && path_on_4));
		showhide("allowinsecure_tr", !trojango_on_1);
		showhide("fragment_tr", trojan_binary_off_1 == "Trojan");
	}
	else if (save_flag == "v2ray") {
		if(E("ss_node_table_v2ray_use_json").checked){
			E('ss_server_support_tr').style.display = "none";
			E('ss_port_support_tr').style.display = "none";
			E('v2ray_uuid_tr').style.display = "none";
			E('v2ray_alterid_tr').style.display = "none";
			E('v2ray_protocol_tr').style.display = "none";
			E('v2ray_security_tr').style.display = "none";
			E('v2ray_network_tr').style.display = "none";
			E('v2ray_headtype_tcp_tr').style.display = "none";
			E('v2ray_headtype_kcp_tr').style.display = "none";
			E('v2ray_serviceName_tr').style.display = "none";
			E('v2ray_network_path_tr').style.display = "none";
			E('v2ray_network_host_tr').style.display = "none";
			E('v2ray_network_tlshost_tr').style.display = "none";
			E('v2ray_network_flow_tr').style.display = "none";
			E('v2ray_network_security_tr').style.display = "none";
			E('fragment_tr').style.display = "none";
			E('v2ray_mux_enable_tr').style.display = "none";
			E('v2ray_mux_concurrency_tr').style.display = "none";
			E('fingerprint_tr').style.display = "none";
			E('v2ray_json_tr').style.display = "";
		}else{
			E('ss_server_support_tr').style.display = "";
			E('ss_port_support_tr').style.display = "";
			E('v2ray_uuid_tr').style.display = "";
			E('v2ray_alterid_tr').style.display = "";
			E('v2ray_protocol_tr').style.display = "";
			E('v2ray_security_tr').style.display = "";
			E('v2ray_network_tr').style.display = "";
			E('v2ray_headtype_tcp_tr').style.display = "";
			E('v2ray_headtype_kcp_tr').style.display = "";
			E('v2ray_serviceName_tr').style.display = "";
			E('v2ray_network_path_tr').style.display = "";
			E('v2ray_network_host_tr').style.display = "";
			E('v2ray_network_tlshost_tr').style.display = "";
			E('v2ray_network_flow_tr').style.display = "";
			E('v2ray_network_security_tr').style.display = "";
			E('allowinsecure_tr').style.display = "";
			E('fragment_tr').style.display = "";
			E('v2ray_mux_enable_tr').style.display = "";
			E('v2ray_mux_concurrency_tr').style.display = "";
			E('v2ray_json_tr').style.display = "none";
			var http_on_2 = E("ss_node_table_v2ray_network").value == "tcp" && E("ss_node_table_v2ray_headtype_tcp").value == "http";
			var serviceName_on_2 = E("ss_node_table_v2ray_network").value == "grpc";
			var host_on_2 = E("ss_node_table_v2ray_network").value == "ws" || E("ss_node_table_v2ray_network").value == "h2" || http_on_2;
			var path_on_2 = E("ss_node_table_v2ray_network").value == "ws" || E("ss_node_table_v2ray_network").value == "h2" || E("ss_node_table_v2ray_network").value == "kcp" ;
			var tls_on_2 = E("ss_node_table_v2ray_network_security").value == "tls" ;
			var reality_on_2 = E("ss_node_table_v2ray_protocol").value == "vless" && E("ss_node_table_v2ray_network_security").value == "reality";
			var vision_on_2 = xrayFlowAllowed(E("ss_node_table_v2ray_protocol").value, E("ss_node_table_v2ray_network").value, E("ss_node_table_v2ray_network_security").value, E("ss_node_table_v2ray_headtype_tcp").value);

			showhide("v2ray_headtype_tcp_tr", (E("ss_node_table_v2ray_network").value == "tcp"));
			showhide("v2ray_headtype_kcp_tr", (E("ss_node_table_v2ray_network").value == "kcp"));
			showhide("v2ray_serviceName_tr", serviceName_on_2);
			showhide("v2ray_network_host_tr", host_on_2);
			showhide("v2ray_network_tlshost_tr", tls_on_2 || reality_on_2);
			showhide("allowinsecure_tr", tls_on_2);
			showhide("fragment_tr", tls_on_2 || E("ss_node_table_fragment").checked);
			showhide("v2ray_network_flow_tr", vision_on_2);
			showhide("vision_flow_opt" , vision_on_2);
			showhide("v2ray_network_path_tr", path_on_2);
			showhide("v2ray_mux_concurrency_tr", (E("ss_node_table_v2ray_mux_enable").checked));
			showhide("v2ray_json_tr", (E("ss_node_table_v2ray_use_json").checked));
			showhide("v2ray_alterid_tr", (E("ss_node_table_v2ray_protocol").value == "vmess"));
			showhide("v2ray_security_tr", (E("ss_node_table_v2ray_protocol").value == "vmess"));
			showhide("fingerprint_tr", true);
			showhide("xray_publicKey_tr", reality_on_2);
			showhide("xray_shortId_tr", reality_on_2);
		}
	}
	__ss_reboot_check=db_ss["ss_reboot_check"];
	if (__ss_reboot_check == "0") {
		E('_ss_basic_day_pre').style.display="none";
		E('_ss_basic_week_pre').style.display="none";
		E('_ss_basic_time_pre').style.display="none";
		E('_ss_basic_inter_pre').style.display="none";
		E('_ss_basic_custom_pre').style.display="none";
		E('_ss_basic_send_text').style.display="none";
	} else if(__ss_reboot_check	== "1")	{
		E('_ss_basic_week_pre').style.display="none";
		E('_ss_basic_day_pre').style.display="none";
		E('_ss_basic_time_pre').style.display="inline";
		E('_ss_basic_inter_pre').style.display="none";
		E('_ss_basic_custom_pre').style.display="none";
		E('_ss_basic_send_text').style.display="inline";
	} else if(__ss_reboot_check	== "2")	{
		E('_ss_basic_week_pre').style.display="inline";
		E('_ss_basic_day_pre').style.display="none";
		E('_ss_basic_time_pre').style.display="inline";
		E('_ss_basic_inter_pre').style.display="none";
		E('_ss_basic_custom_pre').style.display="none";
		E('_ss_basic_send_text').style.display="inline";
	} else if(__ss_reboot_check	== "3")	{
		E('_ss_basic_week_pre').style.display="none";
		E('_ss_basic_day_pre').style.display="inline";
		E('_ss_basic_time_pre').style.display="inline";
		E('_ss_basic_inter_pre').style.display="none";
		E('_ss_basic_custom_pre').style.display="none";
		E('_ss_basic_send_text').style.display="inline";
	} else if(__ss_reboot_check	== "4")	{
		E('_ss_basic_week_pre').style.display="none";
		E('_ss_basic_day_pre').style.display="none";
		E('_ss_basic_time_pre').style.display="none";
		E('_ss_basic_inter_pre').style.display="inline";
		E('_ss_basic_custom_pre').style.display="none";
		E('_ss_basic_send_text').style.display="inline";
		__ss_basic_inter_pre=db_ss["ss_basic_inter_pre"];
		if (__ss_basic_inter_pre ==	"1") {
			E('ss_basic_inter_min').style.display="inline";
			E('ss_basic_inter_hour').style.display="none";
			E('ss_basic_inter_day').style.display="none";
			E('_ss_basic_time_pre').style.display="none";
			E('_ss_basic_inter_pre').style.display="inline";
			E('_ss_basic_send_text').style.display="inline";
		} else if(__ss_basic_inter_pre == "2") {
			E('ss_basic_inter_min').style.display="none";
			E('ss_basic_inter_hour').style.display="inline";
			E('ss_basic_inter_day').style.display="none";
			E('_ss_basic_time_pre').style.display="none";
			E('_ss_basic_inter_pre').style.display="inline";
			E('_ss_basic_send_text').style.display="inline";
		} else if(__ss_basic_inter_pre == "3") {
			E('ss_basic_inter_min').style.display="none";
			E('ss_basic_inter_hour').style.display="none";
			E('ss_basic_inter_day').style.display="inline";
			E('_ss_basic_time_pre').style.display="inline";
			E('_ss_basic_inter_pre').style.display="inline";
			E('_ss_basic_send_text').style.display="inline";
		}
	} else if(__ss_reboot_check	== "5")	{
		E('_ss_basic_week_pre').style.display="none";
		E('_ss_basic_day_pre').style.display="none";
		E('_ss_basic_time_pre').style.display="inline";
		E('_ss_basic_inter_pre').style.display="none";
		E('_ss_basic_custom_pre').style.display="inline";
		E('_ss_basic_send_text').style.display="inline";
		E('ss_basic_time_hour').style.display="none";
	}
	
	refresh_acl_table();
}

// 分组表头的空组自动隐藏。
// "账号设置"那一页有 61 个设置行、其中 34 行按节点类型条件隐藏（update_visibility 里
// 「账号设置」原有 6 个分组表头，现只保留「节点」一个（真机反馈：其余是噪音）。
// 原先这里有个 update_group_headers()：从一个 .ss-group 往下扫到下一个 .ss-group，
// 中间没有可见行就把表头也隐藏，用来避免"空组留下孤立表头"。
// 【为什么删掉它】它挂在 update_visibility() 上，而 update_visibility 的 12 个调用点
// 全都发生在 tablet_1（账号设置）已经隐藏的时候（其它页签的 handler 与控件事件）。
// 那一刻 tablet_1 里所有行的 offsetParent 都是 null，于是它把仅存的「节点」表头
// 也判成空组、写上行内 display:none；而切回「账号设置」没有任何代码重算 ——
// 结果是用户点一次别的页签再回来，唯一该保留的标题就永久消失了。
// 只剩一个分组之后这套机制也没有存在意义：「节点」组下面紧跟节点选择与模式选择两行，
// 全项目没有任何 showhide 引用它们，该组不可能为空。
// 取当前页签的实际右边界，兼容固件字体、缩放及标签列宽差异。
function align_fastlookup_control() {
	var control = E("ss_basic_dnsmasq_fastlookup");
	var lastTab = E("show_btn7");
	if (!control || !lastTab || !control.offsetWidth) return;
	var rect = control.getBoundingClientRect();
	var tabRect = lastTab.getBoundingClientRect();
	var cell = control.parentNode;
	var cellStyle = window.getComputedStyle(cell);
	var cellRight = cell.getBoundingClientRect().right - (parseFloat(cellStyle.paddingRight) || 0);
	var right = Math.min(tabRect.right, cellRight);
	// 页签换行到控件左侧时，以当前单元格可用宽度为限。
	if (right <= rect.left) right = cellRight;
	control.style.width = Math.max(0, right - rect.left) + "px";
}

function update_visibility() {
	apply_game_mode_limit();
	apply_hy2_udp_limit();
	update_ssh_bypass_form();
	var a = E("ss_basic_rule_update").value == "1";
	var e = E("ss_dns_china").value == "12";
	var f = E("ss_foreign_dns").value;
	var g = E("ss_basic_tri_reboot_time").value;
	var h = E("ss_basic_server_resolver").value == "12";
	showhide("ss_basic_rule_update_time", a);
	showhide("update_choose", a);
	showhide("ss_basic_udp_sync_game_port_tr", E("ss_basic_udp_sync").value == "3");
	showhide("ss_dns_china_user", e);
	showhide("ss_basic_server_resolver_user", h);
	showhide("ss_chinadns_user", (f == "2"));
	showhide("ss_dns2socks_user", (f == "3"));
	showhide("ss_sstunnel_user", (f == "4"));
	showhide("ss_chinadns1_user", (f == "5" || f == "10"));
	showhide("ss_direct_user", (f == "8"));
	showhide("ss_basic_tri_reboot_time_note", (g != "0"));
	showhide("ss_basic_tri_reboot_policy", (g != "0"));
	if(f == "6"){
		$("#ss_foreign_dns_note").text("通过 Cloudflare 的 HTTPS 接口查询。");
	}else if(f == "7"){
		$("#ss_foreign_dns_note").text("适用于普通 Xray 节点。其他类型将使用 dns2socks。");
	}else if(f == "4"){
		$("#ss_foreign_dns_note").text("仅适用于未启用 simple-obfs 的 SS-libev 节点。其他类型将使用 dns2socks。");
	}else{
		$("#ss_foreign_dns_note").html('');
	}
}

function generate_lan_list(){
	ipaddr="<% nvram_get("lan_ipaddr"); %>";
	var ips = ipaddr.split(".");
	ip = ips[0] + "." + ips[1] + "." + ips[2] + ".";
	for (var i = 2; i < 255; i++) {
		$("#ss_acl_ip").append("<option value='" + ip + i + "'>" + ip + i + "</option>");
	}
}

function ssconf_node2obj(node_sel) {
	//alert(1)
	var p = "ssconf_basic";
	var obj = {};
	var params2 = ["password", "v2ray_json", "server", "mode", "port", "password", "method", "ss_v2ray_plugin", "ss_v2ray_plugin_opts", "rss_protocol", "rss_protocol_param", "rss_obfs", "rss_obfs_param", "v2ray_uuid", "v2ray_alterid", "v2ray_protocol", "v2ray_security", "v2ray_network", "v2ray_headtype_tcp", "v2ray_headtype_kcp",  "v2ray_serviceName","v2ray_network_path", "v2ray_network_host", "v2ray_network_tlshost", "v2ray_network_flow","allowinsecure","fragment","v2ray_mux_enable", "v2ray_network_security", "v2ray_mux_concurrency", "v2ray_use_json", "trojan_binary", "trojan_network", "trojan_sni","naive_protocol", "naive_user","fingerprint","xray_publicKey","xray_shortId"];

	for (var i = 0; i < params2.length; i++) {
		obj["ss_basic_" + params2[i]] = db_ss[p + "_" + params2[i] + "_" + node_sel] || "";
	}
//	var xy = db_ss[p + "_" + "v2ray_protocol" + "_" + node_sel];
//	if(xy=="vless"){
//		$("#use_uuid_on").text("用户id（id）")
//	}else if(xy=="vmess"){
//		$("#use_uuid_on").text("用户id（id）")
//	}else if(xy=="trojan"){
//		$("#use_uuid_on").text("密码")
//	}else{
//		$("#use_uuid_on").text("用户id（id）")
//	}
	
	var trojan_binary = db_ss[p + "_" + "trojan_binary" + "_" + node_sel]
	if(trojan_binary=="Trojan-Go"){
		obj["ss_basic_" + "trojan_binary"] = "Trojan-Go"
	}else if(trojan_binary=="Hysteria2"){
		obj["ss_basic_" + "trojan_binary"] = "Hysteria2"
	}else if(trojan_binary=="AnyTLS"){
		obj["ss_basic_" + "trojan_binary"] = "AnyTLS"
	}else{
		obj["ss_basic_" + "trojan_binary"] = "Trojan"
	}
	
	obj["ssconf_basic_node"] = node_sel;
	//console.log("test", obj);
	return obj;
}


//使用中节点改变
function protocol_change_on(xy){
	//alert(2)
//	if(xy=="vless"){
//		$("#use_uuid_on").text("用户id（id）")
//	}else if(xy=="vmess"){
//		$("#use_uuid_on").text("用户id（id）")
//	}else if(xy=="trojan"){
//		$("#use_uuid_on").text("密码")
//	}else{
//		$("#use_uuid_on").text("用户id（id）")
//	}
	if (xy == "vless") {
		E("ss_basic_v2ray_alterid").value = "";
	}
	verifyFields();
}

//非使用中节点改变
function protocol_change_off(xy){
	maskEditorSecrets();
	//alert(3)
//	if(xy=="vless"){
//		$("#use_uuid_off").text("用户id（id）")
//	}else if(xy=="vmess"){
//		$("#use_uuid_off").text("用户id（id）")
//	}else if(xy=="trojan"){
//		$("#use_uuid_off").text("密码")
//	}else{
//		$("#use_uuid_off").text("用户id（id）")
//	}
	if (xy == "vless") {
		E("ss_node_table_v2ray_alterid").value = "";
	}
	verifyFields();
}



//非使用中节点改变
function trojan_change_off(xy){
	maskEditorSecrets();
    if (xy == "Trojan-Go") {
        E("ss_node_table_trojan_binary").value = "Trojan-Go";
    } else if (xy == "Hysteria2") {
        E("ss_node_table_trojan_binary").value = "Hysteria2";
    } else if (xy == "AnyTLS") {
        E("ss_node_table_trojan_binary").value = "AnyTLS";
    } else {
        E("ss_node_table_trojan_binary").value = "Trojan";
    }
	if (xy == "Trojan" || xy == "Hysteria2" || xy == "AnyTLS") {
        E("ss_node_table_v2ray_network_path").value = "";
        E("ss_node_table_v2ray_network_host").value = "";
        E("ss_node_table_fingerprint").value = "";
    }
    verifyFields();
}

function network_change_off(xy){
	if(xy=="1"){
		E("ss_node_table_trojan_network").value = "1";
	}else{
		E("ss_node_table_trojan_network").value = "0";
	}
	verifyFields();
}
function flow_change_off(xy){
	// Hidden transport fields are drafts; switching/loading must not erase them.
	verifyFields();
}
function reality_change_off(xy){
	if (xy != "reality") {
		E("ss_node_table_xray_publicKey").value = "";
		E("ss_node_table_xray_shortId").value = "";
	} else if (E("ss_node_table_fingerprint") && (!E("ss_node_table_fingerprint").value || E("ss_node_table_fingerprint").value == "none")) {
		E("ss_node_table_fingerprint").value = "chrome";
	}
	verifyFields();
}

function ss_node_sel(s) {
	maskAccountSecrets();
	if(!s){
		var node_sel = E("ssconf_basic_node").value;
		if (node_sel == "0" && hasLegacyHy2Snapshot()) {
			// 编号 0 只有 HY2 扩展快照；端点来自旧 ss_basic 配置。
			var current = {};
			for (var key in ssconf_node2obj("0")) {
				if (key.indexOf("ss_basic_") == 0) current[key] = db_ss[key] || "";
			}
			update_ss_ui(current, true);
			loadHy2NodeForm("0");
			mainNodeBaseline = captureMainNodeForm();
			verifyFields();
			return;
		}
		if (!/^[1-9][0-9]*$/.test(node_sel)) return;
		if (is_retired_koolgame_node(node_sel)) {
			verifyFields();
			return false;
		}
		var obj = ssconf_node2obj(node_sel);
		update_ss_ui(obj, true);
		loadHy2NodeForm(node_sel);
		mainNodeBaseline = captureMainNodeForm();
	}
	verifyFields();
}

function getAllConfigs() {
	var dic = {};
	for (var field in db_ss) {
		names = field.split("ssconf_basic_name_");
		dic[names[names.length - 1]] = 'ok';
	}
	confs = {};
	//console.log("456", dic)
	var p = "ssconf_basic";
	for (var field in dic) {
		if (!/^[1-9][0-9]*$/.test(field)){
			continue;
		}
		var obj = {};
		//节点名
		if (typeof db_ss[p + "_name_" + field] == "undefined") {
			obj["name"] = '节点' + field;
		} else {
			obj["name"] = db_ss[p + "_name_" + field];
		}
		obj["webtest"] = db_ss[p + "_webtest_" + field] || "";

		if (typeof db_ss[p + "_server_" + field] == "undefined") {
			if(db_ss[p + "_v2ray_use_json_" + field] ==  "1"){
				obj["server"] = "v2ray json";
			}else{
				obj["server"] = '';
			}
		} else {
			obj["server"] = db_ss[p + "_server_" + field];
		}

		if (typeof db_ss[p + "_port_" + field] == "undefined") {
			if(db_ss[p + "_v2ray_use_json_" + field] ==  "1"){
				obj["port"] = "json";
			}else{
				obj["port"] = '';
			}
		} else {
			obj["port"] = db_ss[p + "_port_" + field];
		}

		if (typeof db_ss[p + "_method_" + field] == "undefined") {
			if(db_ss[p + "_v2ray_use_json_" + field] ==  "0"){
				obj["method"] = db_ss[p + "_v2ray_security_" + field];
			}else if(db_ss[p + "_v2ray_use_json_" + field] ==  "1"){
				obj["method"] = "v2ray json";
			}else{
				obj["method"] = '';
			}
		} else {
			obj["method"] = db_ss[p + "_method_" + field];
		}

		var params = ["password", "mode", "ss_v2ray_plugin", "ss_v2ray_plugin_opts", "koolgame_udp", "rss_protocol", "rss_protocol_param", "rss_obfs", "rss_obfs_param", "group", "v2ray_uuid", "v2ray_alterid", "v2ray_protocol", "v2ray_security", "v2ray_network", "v2ray_headtype_tcp", "v2ray_headtype_kcp", "v2ray_serviceName", "v2ray_network_path", "v2ray_network_host", "v2ray_network_tlshost" ,"trojan_sni", "trojan_binary", "trojan_network", "v2ray_network_flow", "v2ray_network_security", "v2ray_mux_concurrency", "v2ray_json", "v2ray_use_json", "v2ray_mux_enable","allowinsecure","fragment","naive_protocol", "naive_user","fingerprint", "xray_publicKey","xray_shortId"];
		params = params.concat(HY2_NODE_FIELDS);
		for (var i = 0; i < params.length; i++) {
			var ofield = p + "_" + params[i] + "_" + field;
			if (typeof db_ss["ssconf_basic_mode_" + field] == "undefined") {
				obj[params[i]] = '';
			}else{
				obj[params[i]] = db_ss[ofield];
			}
		}
		if (obj != null) {
			var node_i = parseInt(field);
			if (node_i > node_global_max) {
				node_global_max = node_i;
			}
			obj["node"] = field;
			confs[field] = obj;
		}
	}
	//console.log(confs)
	return confs;
}

function loadBasicOptions(confs, preserveMain) {
	var option = $("#ssconf_basic_node");
	var option2 = $("#ssconf_basic_test_node");
	var selectedNode = E("ssconf_basic_node").value;
	var selectedTestNode = E("ssconf_basic_test_node").value;

	option.find('option').remove().end();
	option2.find('option').remove().end();
	var legacySnapshot = hasLegacyHy2Snapshot();
	if (legacySnapshot) option.append($("<option>", { value: "0", text: "【Hysteria2】当前旧配置" }));

	option2.append($("<option>", {
		value: 0,
		text: "全部节点"
	}));
	for (var field in confs) {
		var c = confs[field];
		if (is_retired_koolgame_node(field)) {
			option.append($("<option>", {value: field, text: "【已退役 koolgame】" + c.name, disabled: true}));
			continue;
		}
		if (c.rss_protocol) {  //判断节点为SSR
			if (c.group) {
				option.append($("<option>", {
					value: field,
					text: "【SSR】" + c.group + " - " + c.name
				}));
			} else {
				option.append($("<option>", {
					value: field,
					text: "【SSR】" + c.name
				}));
			}
		} else if (c["v2ray_protocol"] || c["v2ray_use_json"] == "0" || c["v2ray_use_json"] == "1") { //判断节点为v2ray
					option.append($("<option>", {
						value: field,
						text: "【V2Ray】" + c.name
					}));
		} else if (c["trojan_binary"]) { // 其余为 Trojan 节点
                    option.append($("<option>", {
                        value: field,
                        text: "【" + c.trojan_binary + "】" + c.name
                    }));
		} else if (c["naive_protocol"]) { // 其余为 Naive 节点
                    option.append($("<option>", {
                        value: field,
                        text: "【Naive】" + c.name
                    }));				
					
		} else  {  //判断节点为SS 
					option.append($("<option>", {
						value: field,
						text: "【SS】" + c.name
					}));
		}

		option2.append($("<option>", {
			value: field,
			text: c.name
		}));
	}
	if (selectedTestNode && confs[selectedTestNode] && !is_retired_koolgame_node(selectedTestNode)) option2.val(selectedTestNode);
	if (preserveMain && (confs[selectedNode] || (selectedNode == "0" && legacySnapshot))) {
		// 弹窗保存只刷新节点选项，不重载主面板尚未保存的字段。
		option.val(selectedNode);
	} else if (legacySnapshot) {
		option.val("0");
		ss_node_sel();
	} else if (node_global_max > 0) {
		var node_sel = "1";
		if (typeof db_ss.ssconf_basic_node != "undefined") {
			node_sel = db_ss.ssconf_basic_node;
		}
		option.val(node_sel);
		ss_node_sel();
	}else{
		ss_node_sel("1");
	}
}

function loadAllConfigs(preserveMain) {
	confs = getAllConfigs();
	loadBasicOptions(confs, preserveMain);
}

function updateSs_node_listView() {
	var readEpoch = ssWriteEpoch;
	$.ajax({
		url: '/dbconf?p=ss',
		dataType: 'html',
		error: function(xhr) {},
		success: function(response) {
			if (readEpoch !== ssWriteEpoch || ssWriteBusy) return;
			$.globalEval(response);
			loadAllConfigs(true);
		}
	});
}

var savingEditorSession = -1, nodeEditorOpener = "";
function maskEditorSecrets() {
	["password", "rss_protocol_param", "v2ray_uuid", "hy2_obfs_password"].forEach(function(field) {
		var button = E("ss_node_table_" + field + "_visibility");
		if (button && button.getAttribute("aria-pressed") === "true") setSecretVisibility(button, false);
	});
}
function beginNodeEditor(opener) {
	maskEditorSecrets();
	nodeEditorSession++;
	nodeEditorOpener = opener;
	setNodeEditorState(false, "");
}
function setNodeEditorState(busy, message) {
	savingEditorSession = busy ? nodeEditorSession : -1;
	E("ss_node_editor_fields").disabled = busy;
	E("continue_add_box").disabled = busy;
	E("add_node").disabled = E("edit_node").disabled = busy;
	$("#ss_node_editor_status").text(message);
}
function nodeSaveError(session) {
	if (session == nodeEditorSession) setNodeEditorState(false, "保存失败。已保留输入，请重试。");
}

function Add_profile() { //点击节点页面内添加节点动作
	poped = 1;
	beginNodeEditor("add_ss_node");
	loadHy2NodeForm("", "ss_node_table_");
	if (E("ss_node_table_v2ray_use_json")) E("ss_node_table_v2ray_use_json").checked = false;
	tabclickhandler(0); //默认显示添加ss节点
	E("ss_node_table_name").value = "";
	E("ss_node_table_server").value = "";
	E("ss_node_table_port").value = "";
	E("ss_node_table_password").value = "";
	E("ss_node_table_method").value = "none";
	E("ss_node_table_mode").value = "1";
	E("ss_node_table_ss_v2ray_plugin").value = "0"
	E("ss_node_table_ss_v2ray_plugin_opts").value = "";
	E("ss_node_table_rss_protocol").value = "origin";
	E("ss_node_table_naive_protocol").value = "https";
	E("ss_node_table_naive_user").value = "";
	E("ss_node_table_rss_protocol_param").value = "";
	E("ss_node_table_rss_obfs").value = "plain";
	E("ss_node_table_rss_obfs_param").value = "";
	E("ss_node_table_v2ray_uuid").value = "";
	E("ss_node_table_v2ray_alterid").value = "";
	E("ss_node_table_v2ray_network").value = "tcp";
	E("ss_node_table_v2ray_json").value = "";
	E("ss_node_table_v2ray_serviceName").value = "";
	E("ss_node_table_v2ray_network_path").value = "";
	E("ss_node_table_v2ray_network_flow").value = "";
	E("ss_node_table_v2ray_network_tlshost").value = "";
	E("ss_node_table_xray_publicKey").value = "";
	E("ss_node_table_xray_shortId").value = "";
	E("ss_node_table_trojan_sni").value = "";
	E("ss_node_table_trojan_binary").value = "Trojan";
	E("ss_node_table_trojan_network").value = "0";
	E("ss_node_table_fingerprint").value = "";
	E("ss_node_table_v2ray_network_security").value = "none";
	E("ss_node_table_v2ray_headtype_tcp").value = "none";
	E("ssTitle").style.display = "";
	E("ssrTitle").style.display = "none";
	E("v2rayTitle").style.display = "";
	E("trojanTitle").style.display = "";
	E("naiveTitle").style.display = "none";
	E("add_node").style.display = "";
	E("edit_node").style.display = "none";
	E("continue_add").style.display = "";
	E("ss_node_table_v2ray_protocol").value = "vmess";
	$("#vpnc_settings").fadeIn(200);
	$("#use_uuid_off").text("用户id（id）");
	$("#ssTitle").text("Shadowsocks");
	$("#v2rayTitle").text("Xray");
	$("#trojanTitle").text("Trojan / HY2 / AnyTLS");
	$("#ss_node_table_v2ray_mux_enable").prop("checked",false);
	$("#ss_node_table_allowinsecure").prop("checked",false);
	$("#ss_node_table_fragment").prop("checked",false);
	$("#continue_add_box").prop("checked",false);
	E("ss_node_table_v2ray_mux_concurrency").value = "";
	ssUriResetImportUI(true);
	E("ss_node_table_name").focus();
}

function cancel_add_rule() { //点击添加节点面板上的返回
	maskEditorSecrets();
	nodeEditorSession++;
	ssUriResetImportUI(false);
	E("ss_node_table_v2ray_json").value = "";
	E("vpnc_settings").style.display = "none";
	var opener = nodeEditorOpener && (E(nodeEditorOpener) || E("add_ss_node"));
	if (opener) opener.focus();
}

// Single-URI protocol import (v1: vless:// -> Xray JSON with version-probed flat/vnext; hy2:// / hysteria2:// -> HY2 form).
var SS_XRAY_FLAT_MIN_VERSION = "25.9.11";
var ssUriProbeSeq = 0;
var ssUriProbeTimer = null;

function ssUriSetFeedback(tone, summary, details) {
	var box = E("ss_uri_import_feedback");
	if (!box) return;
	box.className = "ss-uri-import-feedback" + (tone ? (" is-" + tone) : "");
	if (!summary && (!details || !details.length)) {
		box.innerHTML = "";
		return;
	}
	var parts = [];
	if (summary) parts.push('<div class="ss-uri-fb-main">' + tableText(summary) + '</div>');
	if (details && details.length) {
		for (var i = 0; i < details.length; i++) {
			if (details[i]) parts.push('<div class="ss-uri-fb-note">• ' + tableText(details[i]) + '</div>');
		}
	}
	box.innerHTML = parts.join("");
}

function ssUriCancelProbe() {
	ssUriProbeSeq++;
	if (ssUriProbeTimer) {
		clearTimeout(ssUriProbeTimer);
		ssUriProbeTimer = null;
	}
	if (E("ss_uri_import_btn")) E("ss_uri_import_btn").disabled = false;
}

function ssUriResetImportUI(showRow) {
	ssUriCancelProbe();
	if (E("ss_uri_import_tr")) E("ss_uri_import_tr").style.display = showRow ? "" : "none";
	if (E("ss_uri_import_input")) E("ss_uri_import_input").value = "";
	ssUriSetFeedback("", "", []);
}

function ssUriClearImport() {
	ssUriCancelProbe();
	if (E("ss_uri_import_input")) {
		E("ss_uri_import_input").value = "";
		E("ss_uri_import_input").focus();
	}
	ssUriSetFeedback("", "", []);
}

function ssUriNormalizeVersion(raw) {
	var s = $.trim(String(raw || ""));
	if (!s || s === "null" || s === "-" || s === "unknown") return "";
	var m = s.match(/(?:^|[\s/vV])(\d+(?:\.\d+)+)/);
	return m ? m[1] : "";
}

function ssUriCompareVersion(a, b) {
	var pa = String(a || "0").split(".");
	var pb = String(b || "0").split(".");
	var n = pa.length > pb.length ? pa.length : pb.length;
	for (var i = 0; i < n; i++) {
		var va = i < pa.length && pa[i] !== "" ? parseInt(pa[i], 10) : 0;
		var vb = i < pb.length && pb[i] !== "" ? parseInt(pb[i], 10) : 0;
		if (isNaN(va)) va = 0;
		if (isNaN(vb)) vb = 0;
		if (va !== vb) return va > vb ? 1 : -1;
	}
	return 0;
}

function ssUriSelectVlessSchema(rawVersion) {
	var ver = ssUriNormalizeVersion(rawVersion);
	if (!ver) return { schema: "vnext", version: "", probed: false };
	var useFlat = ssUriCompareVersion(ver, SS_XRAY_FLAT_MIN_VERSION) >= 0;
	return { schema: useFlat ? "flat" : "vnext", version: ver, probed: true };
}

function ssUriCachedXrayVersion() {
	if (typeof db_ss !== "undefined" && db_ss) {
		var cached = ssUriNormalizeVersion(db_ss.ss_basic_xray_version);
		if (cached) return cached;
	}
	if (typeof udp_rt === "function" && typeof parseRuntimeMeta === "function") {
		var snap = udp_rt("ss_runtime_core_snapshot") || "";
		if (snap) {
			var meta = parseRuntimeMeta(snap);
			if (meta && meta.v === "1" && meta.core === "Xray") {
				var snapVer = ssUriNormalizeVersion(meta.ver);
				if (snapVer) return snapVer;
			}
		}
	}
	return "";
}

function ssUriResolveXrayVersion(callback) {
	var cached = ssUriCachedXrayVersion();
	if (cached) {
		callback(cached, "cache");
		return;
	}
	ssUriCancelProbe();
	var seq = ssUriProbeSeq;
	var savedSession = nodeEditorSession;
	var btn = E("ss_uri_import_btn");
	if (btn) btn.disabled = true;
	ssUriSetFeedback("info", "正在探测路由器 Xray 版本…", []);

	function done(ver, source) {
		if (seq !== ssUriProbeSeq || savedSession !== nodeEditorSession) return;
		if (ssUriProbeTimer) {
			clearTimeout(ssUriProbeTimer);
			ssUriProbeTimer = null;
		}
		if (btn) btn.disabled = false;
		var norm = ssUriNormalizeVersion(ver);
		if (norm && typeof db_ss !== "undefined" && db_ss) {
			db_ss.ss_basic_xray_version = norm;
		}
		callback(norm, norm ? source : "fallback");
	}

	function triggerRouterProbe() {
		if (seq !== ssUriProbeSeq || savedSession !== nodeEditorSession) return;
		var reqId = String(Date.now()) + "-" + String(seq);
		var deadline = Date.now() + 4000;
		function poll() {
			if (seq !== ssUriProbeSeq || savedSession !== nodeEditorSession) return;
			$.ajax({
				url: "/dbconf?p=ss_runtime", dataType: "script", cache: false, timeout: 2500,
				success: function() {
					if (seq !== ssUriProbeSeq || savedSession !== nodeEditorSession) return;
					var raw = typeof db_ss_runtime !== "undefined" && db_ss_runtime ? db_ss_runtime.ss_runtime_xray_probe : "";
					var m = raw && typeof parseRuntimeMeta === "function" ? parseRuntimeMeta(raw) : {};
					if (m && m.v === "1" && m.req === reqId) {
						done(m.ver === "unknown" ? "" : m.ver, "probed");
						return;
					}
					if (Date.now() >= deadline) done("", "fallback");
					else ssUriProbeTimer = setTimeout(poll, 300);
				},
				error: function() {
					if (seq !== ssUriProbeSeq || savedSession !== nodeEditorSession) return;
					if (Date.now() >= deadline) done("", "fallback");
					else ssUriProbeTimer = setTimeout(poll, 300);
				}
			});
		}
		$.ajax({
			type: "POST", url: "/applydb.cgi?p=ss", contentType: "application/x-www-form-urlencoded",
			dataType: "text", timeout: 4000,
			data: $.param({
				SystemCmd: "ss_proc_status.sh",
				action_mode: " Refresh ",
				current_page: "Main_Ss_Content.asp",
				ss_xray_probe_req: reqId
			}),
			success: function() {
				if (seq !== ssUriProbeSeq || savedSession !== nodeEditorSession) return;
				ssUriProbeTimer = setTimeout(poll, 250);
			},
			error: function() { done("", "fallback"); }
		});
	}

	if (typeof $ === "undefined" || typeof $.ajax !== "function") {
		done("", "fallback");
		return;
	}
	$.ajax({
		url: "/dbconf?p=ss_basic_xray_version", dataType: "script", cache: false, timeout: 3000,
		success: function() {
			if (seq !== ssUriProbeSeq || savedSession !== nodeEditorSession) return;
			var fresh = (typeof db_ss_basic_xray_version !== "undefined" && db_ss_basic_xray_version) ?
				ssUriNormalizeVersion(db_ss_basic_xray_version.ss_basic_xray_version) : "";
			if (fresh) done(fresh, "dbconf");
			else triggerRouterProbe();
		},
		error: function() { triggerRouterProbe(); }
	});
}

function ssUriHexVal(code) {
	if (code >= 48 && code <= 57) return code - 48;
	if (code >= 65 && code <= 70) return code - 55;
	if (code >= 97 && code <= 102) return code - 87;
	return -1;
}

function ssUriPercentDecode(str) {
	var input = String(str == null ? "" : str);
	var out = "";
	var i = 0, len = input.length;
	while (i < len) {
		if (input.charCodeAt(i) !== 37) {
			out += input.charAt(i);
			i++;
			continue;
		}
		var bytes = [];
		var rawSeqs = [];
		var j = i;
		while (j + 2 < len && input.charCodeAt(j) === 37) {
			var hi = ssUriHexVal(input.charCodeAt(j + 1));
			var lo = ssUriHexVal(input.charCodeAt(j + 2));
			if (hi < 0 || lo < 0) break;
			bytes.push((hi << 4) | lo);
			rawSeqs.push(input.substring(j, j + 3));
			j += 3;
		}
		if (!bytes.length) {
			out += "%";
			i++;
			continue;
		}
		var k = 0;
		while (k < bytes.length) {
			var b0 = bytes[k];
			if (b0 < 0x80) {
				out += String.fromCharCode(b0);
				k++;
			} else if ((b0 & 0xE0) === 0xC0 && k + 1 < bytes.length) {
				var b1 = bytes[k + 1];
				var cp2 = ((b0 & 0x1F) << 6) | (b1 & 0x3F);
				if ((b1 & 0xC0) === 0x80 && cp2 >= 0x80) {
					out += String.fromCharCode(cp2);
					k += 2;
				} else {
					out += rawSeqs[k];
					k++;
				}
			} else if ((b0 & 0xF0) === 0xE0 && k + 2 < bytes.length) {
				var c1 = bytes[k + 1], c2 = bytes[k + 2];
				var cp3 = ((b0 & 0x0F) << 12) | ((c1 & 0x3F) << 6) | (c2 & 0x3F);
				if ((c1 & 0xC0) === 0x80 && (c2 & 0xC0) === 0x80 && cp3 >= 0x800 && (cp3 < 0xD800 || cp3 > 0xDFFF)) {
					out += String.fromCharCode(cp3);
					k += 3;
				} else {
					out += rawSeqs[k];
					k++;
				}
			} else if ((b0 & 0xF8) === 0xF0 && k + 3 < bytes.length) {
				var d1 = bytes[k + 1], d2 = bytes[k + 2], d3 = bytes[k + 3];
				var cp4 = ((b0 & 0x07) << 18) | ((d1 & 0x3F) << 12) | ((d2 & 0x3F) << 6) | (d3 & 0x3F);
				if ((d1 & 0xC0) === 0x80 && (d2 & 0xC0) === 0x80 && (d3 & 0xC0) === 0x80 && cp4 >= 0x10000 && cp4 <= 0x10FFFF) {
					var off = cp4 - 0x10000;
					out += String.fromCharCode(0xD800 + (off >> 10), 0xDC00 + (off & 0x3FF));
					k += 4;
				} else {
					out += rawSeqs[k];
					k++;
				}
			} else {
				out += rawSeqs[k];
				k++;
			}
		}
		i = j;
	}
	return out;
}

function ssUriTruncateCodePoints(str, maxLen) {
	var s = String(str == null ? "" : str);
	var count = 0, i = 0, len = s.length;
	while (i < len) {
		var c = s.charCodeAt(i);
		var step = (c >= 0xD800 && c <= 0xDBFF && i + 1 < len && s.charCodeAt(i + 1) >= 0xDC00 && s.charCodeAt(i + 1) <= 0xDFFF) ? 2 : 1;
		if (count + 1 > maxLen) return s.substring(0, i);
		count++;
		i += step;
	}
	return s;
}

function ssUriUtf8ByteLength(str) {
	var s = String(str == null ? "" : str);
	var bytes = 0, i = 0, len = s.length;
	while (i < len) {
		var c = s.charCodeAt(i);
		if (c < 0x80) {
			bytes += 1;
			i += 1;
		} else if (c < 0x800) {
			bytes += 2;
			i += 1;
		} else if (c >= 0xD800 && c <= 0xDBFF && i + 1 < len && s.charCodeAt(i + 1) >= 0xDC00 && s.charCodeAt(i + 1) <= 0xDFFF) {
			bytes += 4;
			i += 2;
		} else {
			bytes += 3;
			i += 1;
		}
	}
	return bytes;
}

function ssUriIsIpv4(host) {
	var parts = String(host || "").split(".");
	if (parts.length !== 4) return false;
	for (var i = 0; i < 4; i++) {
		if (!/^(?:0|[1-9][0-9]*)$/.test(parts[i])) return false;
		var n = parseInt(parts[i], 10);
		if (n < 0 || n > 255) return false;
	}
	return true;
}

function ssUriIsValidDomain(host) {
	var h = String(host || "");
	if (!h || h.indexOf(":") !== -1 || /[\s/]/.test(h)) return false;
	var domain = h.charAt(h.length - 1) === "." ? h.substring(0, h.length - 1) : h;
	if (!domain || domain.length > 253 || /^[0-9.]+$/.test(domain)) return false;
	var labels = domain.split(".");
	for (var i = 0; i < labels.length; i++) {
		if (labels[i].length < 1 || labels[i].length > 63 || !/^[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?$/.test(labels[i])) {
			return false;
		}
	}
	return true;
}

function ssUriValidatePortNumber(portStr) {
	if (!/^[1-9][0-9]*$/.test(String(portStr || ""))) return 0;
	var n = parseInt(portStr, 10);
	return (n >= 1 && n <= 65535) ? n : 0;
}

function ssUriValidateHy2PortSpec(spec) {
	var s = $.trim(String(spec || ""));
	if (!/^[0-9]+(?:-[0-9]+)?(?:,[0-9]+(?:-[0-9]+)?)*$/.test(s)) return false;
	var ranges = s.split(",");
	for (var i = 0; i < ranges.length; i++) {
		var bounds = ranges[i].split("-");
		var start = ssUriValidatePortNumber(bounds[0]);
		var end = bounds.length === 2 ? ssUriValidatePortNumber(bounds[1]) : start;
		if (!start || !end || end < start) return false;
	}
	return true;
}

function ssUriParseGeneric(rawInput) {
	var trimmed = $.trim(String(rawInput == null ? "" : rawInput));
	if (!trimmed) throw new Error("请先粘贴单条节点链接。");
	var rawLines = trimmed.split(/[\r\n]+/);
	var lines = [];
	for (var li = 0; li < rawLines.length; li++) {
		var line = $.trim(rawLines[li]);
		if (line) lines.push(line);
	}
	if (lines.length > 1) throw new Error("首版仅支持单条节点链接，请每次粘贴一条。");
	var uri = lines[0];
	var schemeMatch = uri.match(/^([A-Za-z][A-Za-z0-9+.-]*):\/\//);
	if (!schemeMatch) throw new Error("链接格式无效，需要以 vless://、hy2:// 或 hysteria2:// 开头。");
	var scheme = schemeMatch[1].toLowerCase();
	if (scheme === "http" || scheme === "https") {
		throw new Error("本插件不支持在线订阅链接，请直接粘贴单条 vless:// 或 hy2:// 节点链接。");
	}
	if (scheme !== "vless" && scheme !== "hy2" && scheme !== "hysteria2") {
		throw new Error("首版链接导入仅支持 vless:// 与 hy2://（hysteria2://）；其余协议请手动填写，或在 Xray JSON 框直接粘贴 vmess://。");
	}
	var rest = uri.substring(schemeMatch[0].length);
	var fragment = "";
	var hashIdx = rest.indexOf("#");
	if (hashIdx !== -1) {
		fragment = ssUriPercentDecode(rest.substring(hashIdx + 1));
		rest = rest.substring(0, hashIdx);
	}
	var query = {}, queryRawNames = {};
	var qIdx = rest.indexOf("?");
	if (qIdx !== -1) {
		var qStr = rest.substring(qIdx + 1);
		rest = rest.substring(0, qIdx);
		if (qStr) {
			var pairs = qStr.split("&");
			for (var qi = 0; qi < pairs.length; qi++) {
				if (!pairs[qi]) continue;
				var eqIdx = pairs[qi].indexOf("=");
				var rawKey = eqIdx === -1 ? pairs[qi] : pairs[qi].substring(0, eqIdx);
				var rawVal = eqIdx === -1 ? "" : pairs[qi].substring(eqIdx + 1);
				var decKey = ssUriPercentDecode(rawKey);
				if (!decKey) continue;
				var lowKey = decKey.toLowerCase();
				query[lowKey] = ssUriPercentDecode(rawVal);
				if (!queryRawNames[lowKey]) queryRawNames[lowKey] = decKey;
			}
		}
	}
	var slashIdx = rest.indexOf("/");
	var authority = slashIdx === -1 ? rest : rest.substring(0, slashIdx);
	var path = slashIdx === -1 ? "" : ssUriPercentDecode(rest.substring(slashIdx));
	var atIdx = authority.lastIndexOf("@");
	if (atIdx === -1) throw new Error("链接缺少认证/用户标识（缺少 @ 分隔符）。");
	var rawUserinfo = authority.substring(0, atIdx);
	var hostport = authority.substring(atIdx + 1);
	if (!hostport) throw new Error("链接缺少服务器地址。");
	if (hostport.charAt(0) === "[") {
		throw new Error("本插件不支持 IPv6 节点地址，请改用域名或 IPv4。");
	}
	var firstColon = hostport.indexOf(":");
	var lastColon = hostport.lastIndexOf(":");
	if (firstColon !== lastColon) {
		throw new Error("本插件不支持 IPv6 节点地址，请改用域名或 IPv4。");
	}
	var rawHost = firstColon === -1 ? hostport : hostport.substring(0, firstColon);
	var portStr = firstColon === -1 ? "" : $.trim(hostport.substring(firstColon + 1));
	var host = $.trim(ssUriPercentDecode(rawHost));
	if (!host) throw new Error("链接缺少服务器地址。");
	if (!ssUriIsIpv4(host) && !ssUriIsValidDomain(host)) {
		throw new Error("服务器地址无效（必须是合法域名或 IPv4）：" + host);
	}
	return {
		scheme: scheme,
		rawUserinfo: rawUserinfo,
		userinfo: ssUriPercentDecode(rawUserinfo),
		host: host,
		portStr: portStr,
		path: path,
		query: query,
		queryRawNames: queryRawNames,
		fragment: fragment
	};
}

function ssUriParseVless(parsed, schemaInfo) {
	var id = $.trim(parsed.userinfo);
	if (!id) throw new Error("VLESS 链接缺少用户 ID（UUID）。");
	var portNum = ssUriValidatePortNumber(parsed.portStr);
	if (!portNum) throw new Error("VLESS 链接缺少有效端口（需为 1–65535 整数）。");

	var usedKeys = {};
	var warnings = [];
	function q(name) {
		var k = name.toLowerCase();
		usedKeys[k] = true;
		return Object.prototype.hasOwnProperty.call(parsed.query, k) ? parsed.query[k] : "";
	}

	var encryption = $.trim(q("encryption")) || "none";
	var flow = $.trim(q("flow"));
	if (flow && flow !== "xtls-rprx-vision" && flow !== "xtls-rprx-vision-udp443") {
		throw new Error("不支持的 VLESS flow 参数：" + flow + "（仅支持 xtls-rprx-vision 或 xtls-rprx-vision-udp443）。");
	}

	var rawType = $.trim(q("type")).toLowerCase() || "tcp";
	var network = rawType;
	if (network === "raw") network = "tcp";
	else if (network === "splithttp") network = "xhttp";
	if (network === "h2" || network === "http") {
		throw new Error("包内 Xray 26.x 已移除 HTTP/2 (h2) 传输，请改用 xhttp / grpc / ws / tcp。");
	}
	if (network === "kcp" || network === "mkcp") {
		throw new Error("本插件不支持 mKCP (kcp) 传输，请改用 tcp / ws / grpc / xhttp / httpupgrade。");
	}
	if (network === "quic") {
		throw new Error("包内 Xray 26.x 已移除 QUIC 传输，请改用 tcp / ws / grpc / xhttp / httpupgrade。");
	}
	if (network !== "tcp" && network !== "ws" && network !== "grpc" && network !== "xhttp" && network !== "httpupgrade") {
		throw new Error("不支持的 VLESS 传输协议：" + rawType + "。");
	}

	var headerType = $.trim(q("headertype")).toLowerCase();
	if (network === "tcp" && headerType && headerType !== "none" && headerType !== "http") {
		throw new Error("不支持的 TCP 伪装类型 headerType：" + headerType + "（仅支持 none 或 http）。");
	}

	var security = $.trim(q("security")).toLowerCase() || "none";
	if (security === "xtls") {
		throw new Error("Xray 已移除旧版 xtls 安全层，请改用 tls 或 reality + xtls-rprx-vision。");
	}
	if (security !== "none" && security !== "tls" && security !== "reality") {
		throw new Error("不支持的 VLESS 传输安全类型：" + security + "。");
	}

	if (security === "reality") {
		if (network === "ws") throw new Error("REALITY 不支持与 WebSocket (ws) 组合使用。");
		if (network === "httpupgrade") throw new Error("REALITY 不支持与 HTTPUpgrade 组合使用。");
		if (network === "tcp" && headerType === "http") throw new Error("REALITY 不支持与 TCP HTTP 伪装组合使用。");
	}
	if (flow && !(network === "tcp" && headerType !== "http" && (security === "tls" || security === "reality"))) {
		throw new Error("VLESS flow（" + flow + "）仅支持搭配 tcp（无 HTTP 伪装）+ tls/reality 使用。");
	}

	var hostParam = $.trim(q("host"));
	var pathParam = $.trim(q("path"));
	var streamSettings = { network: network, security: security };

	if (network === "tcp") {
		if (headerType === "http") {
			var pathList = [];
			if (pathParam) {
				var rawPaths = pathParam.split(",");
				for (var pi = 0; pi < rawPaths.length; pi++) {
					var pItem = $.trim(rawPaths[pi]);
					if (pItem) pathList.push(pItem);
				}
			}
			if (!pathList.length) pathList.push("/");
			var reqObj = { path: pathList };
			if (hostParam) {
				var hostList = [];
				var rawHosts = hostParam.split(",");
				for (var hi = 0; hi < rawHosts.length; hi++) {
					var hItem = $.trim(rawHosts[hi]);
					if (hItem) hostList.push(hItem);
				}
				if (hostList.length) reqObj.headers = { Host: hostList };
			}
			streamSettings.tcpSettings = { header: { type: "http", request: reqObj } };
		}
	} else if (network === "ws") {
		var wsSet = {};
		if (pathParam) wsSet.path = pathParam;
		if (hostParam) wsSet.host = hostParam;
		if (Object.keys(wsSet).length) streamSettings.wsSettings = wsSet;
	} else if (network === "grpc") {
		var svcName = $.trim(q("servicename")) || pathParam.replace(/^\/+/, "");
		var grpcMode = $.trim(q("mode")).toLowerCase();
		var authority = $.trim(q("authority")) || hostParam;
		var grpcSet = { serviceName: svcName };
		if (grpcMode === "multi") grpcSet.multiMode = true;
		else if (grpcMode && grpcMode !== "gun") warnings.push("gRPC mode=" + grpcMode + " 未识别，已按默认 gun 处理。");
		if (authority) grpcSet.authority = authority;
		streamSettings.grpcSettings = grpcSet;
	} else if (network === "xhttp") {
		var xMode = $.trim(q("mode"));
		var xExtra = $.trim(q("extra"));
		var xSet = {};
		if (hostParam) xSet.host = hostParam;
		if (pathParam) xSet.path = pathParam;
		if (xMode) xSet.mode = xMode;
		if (xExtra) {
			var parsedExtra;
			try {
				parsedExtra = JSON.parse(xExtra);
			} catch (e) {
				throw new Error("xhttp extra 参数不是合法 JSON 对象。");
			}
			if (!parsedExtra || typeof parsedExtra !== "object" || Array.isArray(parsedExtra)) {
				throw new Error("xhttp extra 参数必须是 JSON 对象。");
			}
			xSet.extra = parsedExtra;
		}
		if (Object.keys(xSet).length) streamSettings.xhttpSettings = xSet;
	} else if (network === "httpupgrade") {
		var huSet = {};
		if (hostParam) huSet.host = hostParam;
		if (pathParam) huSet.path = pathParam;
		if (Object.keys(huSet).length) streamSettings.httpupgradeSettings = huSet;
	}

	if (security === "tls") {
		var tlsSni = $.trim(q("sni"));
		if (!tlsSni) {
			if (network === "ws" && hostParam) {
				tlsSni = hostParam;
				warnings.push("TLS 未指定 sni，已回退使用 WS host（" + tlsSni + "）。");
			} else if (!ssUriIsIpv4(parsed.host)) {
				tlsSni = parsed.host;
				warnings.push("TLS 未指定 sni，已回退使用服务器域名（" + tlsSni + "）。");
			} else {
				throw new Error("TLS 节点使用 IPv4 地址且未提供 sni 参数，请补全后再导入。");
			}
		}
		var tlsSet = { serverName: tlsSni };
		var tlsFp = $.trim(q("fp"));
		if (tlsFp && tlsFp.toLowerCase() !== "none") tlsSet.fingerprint = tlsFp;
		var alpnRaw = $.trim(q("alpn"));
		if (alpnRaw) {
			var alpnArr = [];
			var alpnParts = alpnRaw.split(",");
			for (var ai = 0; ai < alpnParts.length; ai++) {
				var aItem = $.trim(alpnParts[ai]);
				if (aItem) alpnArr.push(aItem);
			}
			if (alpnArr.length) tlsSet.alpn = alpnArr;
		}
		var allowInsec = ($.trim(q("allowinsecure")) || $.trim(q("insecure"))).toLowerCase();
		if (allowInsec === "1" || allowInsec === "true") {
			tlsSet.allowInsecure = true;
			warnings.push("已开启 allowInsecure（跳过 TLS 证书校验），存在中间人风险。");
		}
		var pcs = $.trim(q("pcs"));
		if (pcs) tlsSet.pinnedPeerCertSha256 = pcs;
		streamSettings.tlsSettings = tlsSet;
	} else if (security === "reality") {
		var realSni = $.trim(q("sni"));
		if (!realSni) throw new Error("REALITY 链接缺少必填参数 sni。");
		var pbk = $.trim(q("pbk"));
		if (!/^[A-Za-z0-9_-]{43}$/.test(pbk)) {
			throw new Error("REALITY 缺少有效公钥 pbk（需为 43 位无填充 Base64URL）。");
		}
		var sid = $.trim(q("sid"));
		if (sid && !/^(?:[0-9a-fA-F]{2}){1,8}$/.test(sid)) {
			throw new Error("REALITY shortId (sid) 格式无效（需为偶数位十六进制，最多 16 位）。");
		}
		var realFp = $.trim(q("fp"));
		if (!realFp || realFp.toLowerCase() === "none") {
			realFp = "chrome";
			warnings.push("REALITY 未指定有效指纹 fp，已自动设为 chrome。");
		}
		var realSet = {
			serverName: realSni,
			fingerprint: realFp,
			publicKey: pbk,
			shortId: sid
		};
		var spx = q("spx");
		if (spx) realSet.spiderX = spx;
		var pqv = $.trim(q("pqv"));
		if (pqv) realSet.mldsa65Verify = pqv;
		streamSettings.realitySettings = realSet;
	}

	var unknownKeys = [];
	for (var qk in parsed.query) {
		if (!Object.prototype.hasOwnProperty.call(parsed.query, qk)) continue;
		if (!usedKeys[qk]) unknownKeys.push(parsed.queryRawNames[qk] || qk);
	}
	if (unknownKeys.length) {
		warnings.push("已忽略未映射参数：" + unknownKeys.join(", ") + "。");
	}

	var schema = (schemaInfo && schemaInfo.schema === "flat") ? "flat" : "vnext";
	var settings;
	if (schema === "flat") {
		settings = {
			address: parsed.host,
			port: portNum,
			id: id,
			encryption: encryption,
			level: 0
		};
		if (flow) settings.flow = flow;
	} else {
		var userObj = {
			id: id,
			encryption: encryption,
			level: 0
		};
		if (flow) userObj.flow = flow;
		settings = {
			vnext: [{
				address: parsed.host,
				port: portNum,
				users: [userObj]
			}]
		};
	}

	var config = {
		outbounds: [{
			tag: "proxy",
			protocol: "vless",
			settings: settings,
			streamSettings: streamSettings
		}]
	};
	var name = ssUriTruncateCodePoints($.trim(parsed.fragment) || (parsed.host + ":" + portNum), 64);
	return {
		kind: "vless",
		name: name,
		host: parsed.host,
		port: String(portNum),
		schema: schema,
		xrayVersion: schemaInfo ? (schemaInfo.version || "") : "",
		probed: schemaInfo ? !!schemaInfo.probed : false,
		jsonText: JSON.stringify(config, null, 2),
		warnings: warnings
	};
}

function ssUriParseHy2(parsed) {
	var auth = parsed.userinfo;
	if (!auth || !$.trim(auth)) {
		throw new Error("Hysteria2 链接缺少认证密码（auth）。");
	}
	var usedKeys = {};
	var warnings = [];
	function q(name) {
		var k = name.toLowerCase();
		usedKeys[k] = true;
		return Object.prototype.hasOwnProperty.call(parsed.query, k) ? parsed.query[k] : "";
	}

	var pinSha = $.trim(q("pinsha256"));
	if (pinSha) {
		throw new Error("当前插件暂不支持 Hysteria2 pinSHA256 证书指纹钉扎，为避免证书校验降级已阻止导入。");
	}

	var mport = $.trim(q("mport"));
	var portSpec = "";
	if (parsed.portStr && !ssUriValidatePortNumber(parsed.portStr)) {
		throw new Error("Hysteria2 链接端口无效（需为 1–65535 整数）。");
	}
	if (mport) {
		if (!ssUriValidateHy2PortSpec(mport)) {
			throw new Error("Hysteria2 mport 端口跳跃格式无效（需为 1–65535 端口或递增端口段，如 20000-50000）。");
		}
		portSpec = mport;
		if (parsed.portStr) warnings.push("已采用 mport 端口跳跃规格（" + mport + "），替代链接默认端口 " + parsed.portStr + "。");
	} else {
		portSpec = parsed.portStr || "443";
	}

	var sni = $.trim(q("sni")) || $.trim(q("peer"));
	if (!sni) {
		if (!ssUriIsIpv4(parsed.host)) {
			sni = parsed.host;
			warnings.push("未指定 sni，已回退使用服务器域名（" + sni + "）。");
		} else {
			throw new Error("Hysteria2 使用 IPv4 地址且未提供 sni 参数，请补全后再导入。");
		}
	}

	var insecRaw = ($.trim(q("insecure")) || $.trim(q("allowinsecure"))).toLowerCase();
	var allowInsecure = (insecRaw === "1" || insecRaw === "true");
	if (allowInsecure) {
		warnings.push("已开启跳过 TLS 证书校验（insecure=1），存在中间人风险。");
	}

	var obfsType = $.trim(q("obfs")).toLowerCase();
	var obfsPwd = q("obfs-password") || q("obfs_password");
	if (!obfsType || obfsType === "none") {
		obfsType = "";
		obfsPwd = "";
	} else if (obfsType === "salamander" || obfsType === "gecko") {
		if (!obfsPwd || ssUriUtf8ByteLength(obfsPwd) < 4) {
			throw new Error("Hysteria2 " + obfsType + " 混淆密码至少需要 4 字节。");
		}
	} else {
		throw new Error("不支持的 Hysteria2 混淆类型：" + obfsType + "（仅支持 salamander 或 gecko）。");
	}

	var hopInterval = $.trim(q("hopinterval"));
	if (hopInterval) {
		warnings.push("已忽略 hopInterval（" + hopInterval + "），插件将使用默认跳跃间隔。");
	}

	var unknownKeys = [];
	for (var qk in parsed.query) {
		if (!Object.prototype.hasOwnProperty.call(parsed.query, qk)) continue;
		if (!usedKeys[qk]) unknownKeys.push(parsed.queryRawNames[qk] || qk);
	}
	if (unknownKeys.length) {
		warnings.push("已忽略未映射参数：" + unknownKeys.join(", ") + "。");
	}
	warnings.push("提示：Merlin 380 固件已禁用 HY2 透明 UDP 转发（仅代理 TCP），默认 Brutal 100/200 Mbps、fastOpen=开、lazy=开，保存前可调整。");

	var name = ssUriTruncateCodePoints($.trim(parsed.fragment) || (parsed.host + ":" + portSpec), 64);
	return {
		kind: "hy2",
		name: name,
		host: parsed.host,
		port: portSpec,
		auth: auth,
		sni: sni,
		allowInsecure: allowInsecure,
		obfsType: obfsType,
		obfsPwd: obfsPwd,
		warnings: warnings
	};
}

function ssUriApplyVlessResult(res) {
	tabclickhandler(3);
	if (E("ss_node_table_v2ray_protocol")) E("ss_node_table_v2ray_protocol").value = "vless";
	if (E("ss_node_table_v2ray_use_json")) {
		E("ss_node_table_v2ray_use_json").checked = true;
		verifyFields(E("ss_node_table_v2ray_use_json"), 1);
	}
	E("ss_node_table_name").value = res.name;
	E("ss_node_table_server").value = res.host;
	E("ss_node_table_port").value = res.port;
	E("ss_node_table_v2ray_json").value = res.jsonText;
	var details = res.warnings.slice();
	var tone = details.length ? "warn" : "ok";
	var summary;
	if (res.probed && res.xrayVersion) {
		summary = "已导入 VLESS 自定义 JSON（已探测 Xray v" + res.xrayVersion + " → " + res.schema + " 格式），核对后点击「添加」保存。";
	} else {
		tone = "warn";
		summary = "已导入 VLESS 自定义 JSON（未能探测路由器 Xray 版本，已按兼容格式 vnext 生成），核对后点击「添加」保存。";
	}
	ssUriSetFeedback(tone, summary, details);
}

function ssUriApplyHy2Result(res) {
	loadHy2NodeForm("", "ss_node_table_");
	tabclickhandler(4);
	if (E("ss_node_table_trojan_binary")) {
		E("ss_node_table_trojan_binary").value = "Hysteria2";
		trojan_change_off("Hysteria2");
	}
	E("ss_node_table_name").value = res.name;
	E("ss_node_table_server").value = res.host;
	E("ss_node_table_port").value = res.port;
	E("ss_node_table_password").value = res.auth;
	E("ss_node_table_trojan_sni").value = res.sni;
	if (E("ss_node_table_allowinsecure")) E("ss_node_table_allowinsecure").checked = !!res.allowInsecure;
	if (E("ss_node_table_hy2_obfs_type")) E("ss_node_table_hy2_obfs_type").value = res.obfsType;
	if (E("ss_node_table_hy2_obfs_password")) E("ss_node_table_hy2_obfs_password").value = res.obfsPwd;
	if (E("ss_node_table_hy2_cc_mode")) E("ss_node_table_hy2_cc_mode").value = "brutal";
	if (E("ss_node_table_hy2_bandwidth_up_value")) E("ss_node_table_hy2_bandwidth_up_value").value = HY2_DEFAULT_BANDWIDTH_UP;
	if (E("ss_node_table_hy2_bandwidth_down_value")) E("ss_node_table_hy2_bandwidth_down_value").value = HY2_DEFAULT_BANDWIDTH_DOWN;
	if (E("ss_node_table_hy2_fast_open")) E("ss_node_table_hy2_fast_open").value = "1";
	if (E("ss_node_table_hy2_lazy")) E("ss_node_table_hy2_lazy").value = "1";
	updateHy2GlobalForm("ss_node_table_");
	ssUriSetFeedback(res.allowInsecure ? "warn" : "ok", "已导入 Hysteria2 节点配置，核对后点击「添加」保存。", res.warnings);
}

function ssUriImportFromInput() {
	if (savingEditorSession == nodeEditorSession) return false;
	var input = E("ss_uri_import_input");
	var raw = input ? input.value : "";
	var parsed;
	try {
		parsed = ssUriParseGeneric(raw);
	} catch (err) {
		ssUriSetFeedback("err", "解析失败：" + err.message, []);
		return false;
	}
	if (parsed.scheme === "hy2" || parsed.scheme === "hysteria2") {
		try {
			var hy2Res = ssUriParseHy2(parsed);
			ssUriApplyHy2Result(hy2Res);
			return true;
		} catch (hy2Err) {
			ssUriSetFeedback("err", "解析失败：" + hy2Err.message, []);
			return false;
		}
	}
	// Pre-validate VLESS link synchronously before kicking off any router version probe.
	try {
		ssUriParseVless(parsed, { schema: "vnext", version: "", probed: false });
	} catch (preErr) {
		ssUriSetFeedback("err", "解析失败：" + preErr.message, []);
		return false;
	}
	ssUriResolveXrayVersion(function(ver) {
		try {
			var schemaInfo = ssUriSelectVlessSchema(ver);
			var vlessRes = ssUriParseVless(parsed, schemaInfo);
			ssUriApplyVlessResult(vlessRes);
		} catch (vErr) {
			ssUriSetFeedback("err", "解析失败：" + vErr.message, []);
		}
	});
	return true;
}

var save_flag = ""; //type of Saving profile
function tabclickhandler(_type) {
	if (savingEditorSession == nodeEditorSession) return false;
	maskEditorSecrets();
	if (_type == 2) {
		alert("koolgame 节点已退役，不能新增或编辑。");
		return false;
	}
	E('ssTitle').className = "vpnClientTitle_td_unclick";
	E('ssrTitle').className = "vpnClientTitle_td_unclick";
	E('v2rayTitle').className = "vpnClientTitle_td_unclick";
	E('trojanTitle').className = "vpnClientTitle_td_unclick";
	E('naiveTitle').className = "vpnClientTitle_td_unclick";
	if (_type == 0) {
		save_flag = "shadowsocks";
		E("vpnc_type").value = "shadowsocks";
		E('ssTitle').className = "vpnClientTitle_td_click";
		E('v2ray_use_json_tr').style.display = "none";
		E('ss_name_support_tr').style.display = "";
		E('ss_server_support_tr').style.display = "";
		E('ss_port_support_tr').style.display = "";
		E('ss_passwd_support_tr').style.display = "";
		E('ss_method_support_tr').style.display = "";
		E('ssr_protocol_tr').style.display = "none";
		E('ssr_protocol_param_tr').style.display = "none";
		E('ssr_obfs_tr').style.display = "none";
		E('ssr_obfs_param_tr').style.display = "none";
		E('v2ray_uuid_tr').style.display = "none";
		E('v2ray_alterid_tr').style.display = "none";
		E('v2ray_protocol_tr').style.display = "none";
		E('v2ray_security_tr').style.display = "none";
		E('xray_publicKey_tr').style.display = "none";
		E('xray_shortId_tr').style.display = "none";
		E('v2ray_network_tr').style.display = "none";
		E('v2ray_headtype_tcp_tr').style.display = "none";
		E('v2ray_headtype_kcp_tr').style.display = "none";
		E('v2ray_serviceName_tr').style.display = "none";		
		E('v2ray_network_path_tr').style.display = "none";
		E('v2ray_network_host_tr').style.display = "none";
		E('v2ray_network_flow_tr').style.display = "none";
		E('v2ray_network_tlshost_tr').style.display = "none";
		E('v2ray_network_security_tr').style.display = "none";
		E('allowinsecure_tr').style.display = "none";
		E('fragment_tr').style.display = "none";
		E('v2ray_mux_enable_tr').style.display = "none";
		E('v2ray_mux_concurrency_tr').style.display = "none";
		E('v2ray_json_tr').style.display = "none";
		E('trojan_sni_tr').style.display = "none";
		E('trojan_binary_tr').style.display = "none";
		E('trojan_network_tr').style.display = "none";
		E('fingerprint_tr').style.display = "none";
		E('naive_protocol_tr').style.display = "none";
		E('naive_user_tr').style.display = "none";
		showhide("ss_v2ray_plugin_support", ($("#ss_node_table_mode").val() != "3"));
		showhide("ss_v2ray_plugin_opts_support", ($("#ss_node_table_mode").val() != "3" && $("#ss_node_table_ss_v2ray_plugin").val() != "0"));
	} else if (_type == 1) {
		save_flag = "shadowsocksR";
		E("vpnc_type").value = "shadowsocksR";
		E('ssrTitle').className = "vpnClientTitle_td_click";
		E('v2ray_use_json_tr').style.display = "none";
		E('ss_name_support_tr').style.display = "";
		E('ss_server_support_tr').style.display = "";
		E('ss_port_support_tr').style.display = "";
		E('ss_passwd_support_tr').style.display = "";
		E('ss_method_support_tr').style.display = "";
		E('ss_v2ray_plugin_support').style.display = "none";
		E('ss_v2ray_plugin_opts_support').style.display = "none";
		E('ssr_protocol_tr').style.display = "";
		E('ssr_protocol_param_tr').style.display = "";
		E('ssr_obfs_tr').style.display = "";
		E('ssr_obfs_param_tr').style.display = "";
		E('v2ray_uuid_tr').style.display = "none";
		E('v2ray_alterid_tr').style.display = "none";
		E('v2ray_protocol_tr').style.display = "none";
		E('v2ray_security_tr').style.display = "none";
		E('xray_publicKey_tr').style.display = "none";
		E('xray_shortId_tr').style.display = "none";
		E('v2ray_network_tr').style.display = "none";
		E('v2ray_headtype_tcp_tr').style.display = "none";
		E('v2ray_headtype_kcp_tr').style.display = "none";
		E('v2ray_serviceName_tr').style.display = "none";	
		E('v2ray_network_path_tr').style.display = "none";
		E('v2ray_network_host_tr').style.display = "none";
		E('v2ray_network_tlshost_tr').style.display = "none";
		E('v2ray_network_security_tr').style.display = "none";
		E('allowinsecure_tr').style.display = "none";
		E('fragment_tr').style.display = "none";
		E('v2ray_mux_enable_tr').style.display = "none";
		E('v2ray_mux_concurrency_tr').style.display = "none";
		E('v2ray_json_tr').style.display = "none";
		E('trojan_sni_tr').style.display = "none";
		E('trojan_binary_tr').style.display = "none";
		E('trojan_network_tr').style.display = "none";
		E('fingerprint_tr').style.display = "none";
		E('naive_protocol_tr').style.display = "none";
		E('naive_user_tr').style.display = "none";
	} else if (_type == 3) {
		save_flag = "v2ray";
		E("vpnc_type").value = "v2ray";
		E('v2rayTitle').className = "vpnClientTitle_td_click";
		E('v2ray_use_json_tr').style.display = "";
		E('ss_name_support_tr').style.display = "";
		E('ss_passwd_support_tr').style.display = "none";
		E('ss_method_support_tr').style.display = "none";
		E('ss_v2ray_plugin_support').style.display = "none";
		E('ss_v2ray_plugin_opts_support').style.display = "none";
		E('ssr_protocol_tr').style.display = "none";
		E('ssr_protocol_param_tr').style.display = "none";
		E('ssr_obfs_tr').style.display = "none";
		E('ssr_obfs_param_tr').style.display = "none";
		E('trojan_sni_tr').style.display = "none";
		E('trojan_binary_tr').style.display = "none";
		E('trojan_network_tr').style.display = "none";
		E('naive_protocol_tr').style.display = "none";
		E('naive_user_tr').style.display = "none";
		if(E("ss_node_table_v2ray_use_json").checked){
			E('ss_server_support_tr').style.display = "none";
			E('ss_port_support_tr').style.display = "none";
			E('v2ray_uuid_tr').style.display = "none";
			E('v2ray_alterid_tr').style.display = "none";
			E('v2ray_protocol_tr').style.display = "none";
			E('v2ray_security_tr').style.display = "none";
			E('v2ray_network_tr').style.display = "none";
			E('v2ray_headtype_tcp_tr').style.display = "none";
			E('v2ray_headtype_kcp_tr').style.display = "none";
			E('xray_publicKey_tr').style.display = "none";
			E('xray_shortId_tr').style.display = "none";
			E('v2ray_serviceName_tr').style.display = "none";	
			E('v2ray_network_path_tr').style.display = "none";
			E('v2ray_network_host_tr').style.display = "none";
			E('v2ray_network_tlshost_tr').style.display = "none";
			E('v2ray_network_flow_tr').style.display = "none";
			E('v2ray_network_security_tr').style.display = "none";
			E('allowinsecure_tr').style.display = "none";
			E('fragment_tr').style.display = "none";
			E('v2ray_mux_enable_tr').style.display = "none";
			E('v2ray_mux_concurrency_tr').style.display = "none";
			E('v2ray_json_tr').style.display = "";
			E('fingerprint_tr').style.display = "none";
		}else{
			E('ss_server_support_tr').style.display = "";
			E('ss_port_support_tr').style.display = "";
			E('v2ray_uuid_tr').style.display = "";
			E('v2ray_alterid_tr').style.display = "";
			E('v2ray_protocol_tr').style.display = "";
			E('v2ray_security_tr').style.display = "";
			E('v2ray_network_tr').style.display = "";
			E('v2ray_headtype_tcp_tr').style.display = "";
			E('v2ray_headtype_kcp_tr').style.display = "";
			E('xray_publicKey_tr').style.display = "";
			E('xray_shortId_tr').style.display = "";
			E('v2ray_serviceName_tr').style.display = "";	
			E('v2ray_network_path_tr').style.display = "";
			E('v2ray_network_host_tr').style.display = "";
			E('v2ray_network_tlshost_tr').style.display = "";
			E('v2ray_network_flow_tr').style.display = "";
			E('v2ray_network_security_tr').style.display = "";
			E('allowinsecure_tr').style.display = "";
			E('fragment_tr').style.display = "";
			E('v2ray_mux_enable_tr').style.display = "";
			E('v2ray_mux_concurrency_tr').style.display = "";
			E('v2ray_json_tr').style.display = "none";
			var http_on_2 = E("ss_node_table_v2ray_network").value == "tcp" && E("ss_node_table_v2ray_headtype_tcp").value == "http";
			var host_on_2 = E("ss_node_table_v2ray_network").value == "ws" || E("ss_node_table_v2ray_network").value == "h2" || http_on_2;
			var serviceName_on_2 =  E("ss_node_table_v2ray_network").value == "grpc";
			var path_on_2 = E("ss_node_table_v2ray_network").value == "ws" || E("ss_node_table_v2ray_network").value == "h2" || E("ss_node_table_v2ray_network").value == "kcp";
			var tlshost_on_2 = E("ss_node_table_v2ray_network_security").value == "tls";
			var visionhost_on_2 = xrayFlowAllowed(E("ss_node_table_v2ray_protocol").value, E("ss_node_table_v2ray_network").value, E("ss_node_table_v2ray_network_security").value, E("ss_node_table_v2ray_headtype_tcp").value);
			var realityhost_on_2 = E("ss_node_table_v2ray_protocol").value == "vless" && E("ss_node_table_v2ray_network_security").value == "reality";
			showhide("v2ray_headtype_tcp_tr", (E("ss_node_table_v2ray_network").value == "tcp"));
			showhide("v2ray_headtype_kcp_tr", (E("ss_node_table_v2ray_network").value == "kcp"));
			showhide("v2ray_network_host_tr", host_on_2);
			showhide("v2ray_serviceName_tr", serviceName_on_2);
			showhide("v2ray_network_path_tr", path_on_2);
			showhide("v2ray_network_tlshost_tr", tlshost_on_2 || realityhost_on_2);
			showhide("xray_publicKey_tr", realityhost_on_2);
			showhide("xray_shortId_tr", realityhost_on_2);
			showhide("v2ray_network_flow_tr", visionhost_on_2);
			showhide("vision_flow_opt", visionhost_on_2);
			showhide("allowinsecure_tr", tlshost_on_2 );
			showhide("fragment_tr", E("ss_node_table_v2ray_network_security").value == "tls" || E("ss_node_table_fragment").checked);
			showhide("v2ray_mux_concurrency_tr", (E("ss_node_table_v2ray_mux_enable").checked));
			showhide("v2ray_json_tr", (E("ss_node_table_v2ray_use_json").checked));
			showhide("v2ray_alterid_tr", (E("ss_node_table_v2ray_protocol").value == "vmess"));
			showhide("v2ray_security_tr", (E("ss_node_table_v2ray_protocol").value == "vmess"));
			showhide("fingerprint_tr", true);
		}
	}else if (_type == 4) {
	    // 添加 Trojan 节点的界面
	    save_flag = "trojan";
        E("vpnc_type").value = "trojan";
        E('trojanTitle').className = "vpnClientTitle_td_click";

        // 显示别名、地址、端口和密码（公用 ss 的）
        E('ss_name_support_tr').style.display = "";
		E('ss_server_support_tr').style.display = "";
		E('ss_port_support_tr').style.display = "";
		E('ss_passwd_support_tr').style.display = "";
		E('trojan_binary_tr').style.display = "";
	//	E('trojan_network_tr').style.display = "";
		E('trojan_sni_tr').style.display = "";

		var trojan_binary_off_3 = E("ss_node_table_trojan_binary").value;
		var trojango_on_3 = trojan_binary_off_3 == "Trojan-Go";
		var anytls_on_3 = trojan_binary_off_3 == "AnyTLS";

		if(trojan_binary_off_3 == "Trojan" ){
			E('allowinsecure_tr').style.display = "";
			E('fragment_tr').style.display = "";
			E('v2ray_mux_enable_tr').style.display = "none";
			E('v2ray_mux_concurrency_tr').style.display = "none";
		}	
		else if(trojan_binary_off_3 == "Hysteria2" || anytls_on_3){
			E('allowinsecure_tr').style.display = "";
			E('fragment_tr').style.display = "none";
			E('v2ray_mux_enable_tr').style.display = "none";
			E('v2ray_mux_concurrency_tr').style.display = "none";
		}
		else{
			E('allowinsecure_tr').style.display = "none";
			E('fragment_tr').style.display = "none";
			E('v2ray_mux_enable_tr').style.display = "";
			E('v2ray_mux_concurrency_tr').style.display = "";
			showhide("v2ray_mux_concurrency_tr", (E("ss_node_table_v2ray_mux_enable").checked));
		}

		showhide("trojan_network_tr", trojango_on_3);
		showhide("fingerprint_tr", trojango_on_3);
		var host_on_3 = E("ss_node_table_trojan_network").value == "1" ;
		var path_on_3 = E("ss_node_table_trojan_network").value == "1" ;
		showhide("v2ray_network_host_tr", (trojango_on_3 && host_on_3));
		showhide("v2ray_network_path_tr", (trojango_on_3 && path_on_3));
//		showhide("ss_method_support_tr", trojango_on_3 );
//		showhide("ss_v2ray_plugin_support", trojango_on_3 );
//		showhide("ss_v2ray_plugin_opts_support", trojango_on_3 );
		
        // 不显示 ss 相关条目
        E('v2ray_use_json_tr').style.display = "none";
		E('ss_method_support_tr').style.display = "none";
		E('ss_v2ray_plugin_support').style.display = "none";
		E('ss_v2ray_plugin_opts_support').style.display = "none";
		E('ssr_protocol_tr').style.display = "none";
		E('ssr_protocol_param_tr').style.display = "none";
		E('ssr_obfs_tr').style.display = "none";
		E('ssr_obfs_param_tr').style.display = "none";
		// 不显示 v2ray 相关条目
		E('v2ray_protocol_tr').style.display = "none";
        E('v2ray_uuid_tr').style.display = "none";
        E('v2ray_alterid_tr').style.display = "none";
        E('v2ray_security_tr').style.display = "none";
        E('v2ray_network_tr').style.display = "none";
        E('v2ray_headtype_tcp_tr').style.display = "none";
        E('v2ray_headtype_kcp_tr').style.display = "none";
		E('v2ray_serviceName_tr').style.display = "none";	
		E('xray_publicKey_tr').style.display = "none";
		E('xray_shortId_tr').style.display = "none";
    //   E('v2ray_network_path_tr').style.display = "none";
    //   E('v2ray_network_host_tr').style.display = "none";
		E('v2ray_network_security_tr').style.display = "none";
		E('v2ray_json_tr').style.display = "none";
		E('v2ray_network_tlshost_tr').style.display = "none";
		E('v2ray_network_flow_tr').style.display = "none";
		// 不显示 naive 相关条目	
		E('naive_protocol_tr').style.display = "none";
		E('naive_user_tr').style.display = "none";
	} 
	updateHy2GlobalForm("ss_node_table_");
	// 切换"添加SS/V2Ray/Trojan…"页签会改变 save_flag，也就改变了对话框里节点的类型，
	// 必须重算游戏模式选项的可用性 —— 否则从非SS页签切到SS页签时它还是灰的。
	apply_game_mode_limit();
	return save_flag;
}

function add_ss_node_conf(flag) { //点击添加按钮动作
	if (savingEditorSession == nodeEditorSession || !valid_node_editor_type(flag)) return false;
	var xrayInput = flag == "v2ray" ? readXrayForm("ss_node_table_") : null;
	if (flag == "v2ray" && !xrayInput) return false;
	var hy2_on = flag == "trojan" && E("ss_node_table_trojan_binary").value == "Hysteria2";
	if (hy2_on && !validateHy2GlobalJson("ss_node_table_")) return false;
	if (!rejectIpv6NodeAddress(E("ss_node_table_server") ? E("ss_node_table_server").value : "")) return false;
	if (flag == "trojan") {
		var trojanBin = E("ss_node_table_trojan_binary") ? E("ss_node_table_trojan_binary").value : "";
		var trojanSni = E("ss_node_table_trojan_sni") ? $.trim(E("ss_node_table_trojan_sni").value) : "";
		var trojanHost = E("ss_node_table_v2ray_network_host") ? $.trim(E("ss_node_table_v2ray_network_host").value) : "";
		if (!trojanSni && !(trojanBin == "Trojan-Go" && trojanHost)) {
			alert("TLS 需要填写 SNI，不能为空。");
			if (E("ss_node_table_trojan_sni")) E("ss_node_table_trojan_sni").focus();
			return false;
		}
	}
	var savedSession = nodeEditorSession;
	var ns = {};
	var p = "ssconf_basic";
	var params1 = ["mode", "name", "server", "port", "method", "ss_v2ray_plugin", "ss_v2ray_plugin_opts"]; //for ss
	var params2 = ["mode", "name", "server", "port", "method", "rss_protocol", "rss_protocol_param", "rss_obfs", "rss_obfs_param"]; //for ssr
	var params4_1 = ["mode", "name", "server", "port", "v2ray_uuid", "v2ray_alterid", "v2ray_protocol", "v2ray_security", "v2ray_network", "v2ray_headtype_tcp", "v2ray_headtype_kcp", "v2ray_serviceName", "v2ray_network_path", "v2ray_network_host", "v2ray_network_tlshost", "v2ray_network_flow", "v2ray_network_security", "v2ray_mux_concurrency","fingerprint","xray_publicKey", "xray_shortId"]; //for v2ray
	var params4_2 = ["v2ray_use_json", "v2ray_mux_enable","allowinsecure","fragment"]; //for v2ray
	var paramsTrojan = ["name", "server", "mode", "port","v2ray_network_path", "v2ray_network_host","trojan_sni","trojan_binary","trojan_network","allowinsecure","v2ray_mux_concurrency","fingerprint"]; //for trojan
	var params5 = ["mode", "name", "server", "port", "naive_protocol", "naive_user"]; //for naive
	
	if(!$.trim($('#ss_node_table_name').val())){
		$("#ss_node_editor_status").text("请填写节点名。");
		E("ss_node_table_name").focus();
		return false;
	}
	node_global_max += 1;
	//for-trojan
/**	if($.trim($('#ss_node_table_v2ray_protocol').val())=="trojan"){
		if($.trim($('#ss_node_table_v2ray_network_security').val())=="none"){
			//alert("trojan必须填写[底层传输安全],如不清楚,默认请选择tls")
			E('ss_node_table_v2ray_network_security').value="tls"
		}
	}
**/	
	if (flag == 'shadowsocks') {
		for (var i = 0; i < params1.length; i++) {
			ns[p + "_" + params1[i] + "_" + node_global_max] = $.trim($('#ss_node_table' + "_" + params1[i]).val());
		}
		ns[p + "_password_" + node_global_max] = Base64.encode($("#ss_node_table_password").val());
		ns[p + "_type_" + node_global_max] = "0";
	} else if (flag == 'shadowsocksR') {
		for (var i = 0; i < params2.length; i++) {
			ns[p + "_" + params2[i] + "_" + node_global_max] = $.trim($('#ss_node_table' + "_" + params2[i]).val());
		}
		ns[p + "_password_" + node_global_max] = Base64.encode($("#ss_node_table_password").val());
		ns[p + "_type_" + node_global_max] = "1";
	} else if (flag == 'naive') {
		for (var i = 0; i < params5.length; i++) {
			ns[p + "_" + params5[i] + "_" + node_global_max] = $.trim($('#ss_node_table' + "_" + params5[i]).val());
		}
		ns[p + "_password_" + node_global_max] = Base64.encode($("#ss_node_table_password").val());
		ns[p + "_type_" + node_global_max] = "5";		
	} else if (flag == 'v2ray') {
		//normal value
		for (var i = 0; i < params4_1.length; i++) {
			ns[p + "_" + params4_1[i] + "_" + node_global_max] = $.trim($('#ss_node_table' + "_" + params4_1[i]).val());
		}
		//checkbox value
		for (var i = 0; i < params4_2.length; i++) {
			ns[p + "_" + params4_2[i] + "_" + node_global_max] = E(("ss_node_table_" + params4_2[i])).checked ? '1' : '0';
		}
		writeXrayForm(ns, node_global_max, xrayInput, false);
		ns[p + "_type_" + node_global_max] = "3";
	}else if(flag == 'trojan') {
        for (var i = 0; i < paramsTrojan.length; i++) {
            ns[p + "_" + paramsTrojan[i] + "_" + node_global_max] = $.trim($('#ss_node_table' + "_" + paramsTrojan[i]).val());
        }
		//checkbox value
		for (var i = 1; i < params4_2.length; i++) {
			ns[p + "_" + params4_2[i] + "_" + node_global_max] = E(("ss_node_table_" + params4_2[i])).checked ? '1' : '0';
		}
        ns[p + "_password_" + node_global_max] = Base64.encode($("#ss_node_table_password").val());
        ns[p + "_type_" + node_global_max] = "4";
    }
	if (hy2_on) writeHy2NodeSettings(ns, node_global_max, "ss_node_table_");
	else clearHy2NodeSettings(ns, node_global_max);
	setNodeEditorState(true, "正在保存节点…");
	ssWriteAjax({
		url: '/applydb.cgi?p=ssconf_basic',
		contentType: "application/x-www-form-urlencoded",
		dataType: 'text',
		data: $.param(ns),
		error: function() { nodeSaveError(savedSession); },
		success: function(response) {
			cacheSavedNodeSettings(ns);
			refresh_table();
			updateSs_node_listView();
			if (savedSession !== nodeEditorSession) return;
			setNodeEditorState(false, "已添加节点。");
			$("#ss_node_status").text("已添加节点。");
			E("ss_node_table_server").value = "";
			if (E("continue_add_box").checked) {
				ssUriResetImportUI(true);
				if (E("ss_node_table_v2ray_use_json") && E("ss_node_table_v2ray_use_json").checked) {
					E("ss_node_table_v2ray_json").value = "";
					if (E("ss_uri_import_input")) E("ss_uri_import_input").focus();
				} else if (E("ss_node_table_server")) {
					E("ss_node_table_server").focus();
				}
			} else cancel_add_rule();
		}
	});
}

function refresh_table() {
	var readEpoch = ssWriteEpoch;
	$.ajax({
		url: '/dbconf?p=ss',
		dataType: 'html',
		error: function(xhr) {},
		success: function(response) {
			if (readEpoch !== ssWriteEpoch || ssWriteBusy) return;
			$.globalEval(response);
			$("#ss_node_list_table_main").find("tr:gt(0)").remove();
			$('#ss_node_list_table_main tr:last').after(refresh_html());
		}
	});
}

function tableText(value) {
	return String(value == null ? "" : value).replace(/&/g, "&amp;").replace(/</g, "&lt;")
		.replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#39;");
}

function nodeProtocol(node) {
	if (node.rss_protocol) return "SSR";
	if (node.naive_protocol) return "Naive";
	if (node.v2ray_use_json == "1") return "Xray JSON";
	if (node.v2ray_protocol) return node.v2ray_protocol.toUpperCase();
	if (node.v2ray_use_json == "0") return "Xray";
	return node.trojan_binary || "SS";
}

function confirmRemoveNode(button) {
	var id = button.id.split("_").pop();
	var name = db_ss["ssconf_basic_name_" + id] || "节点 " + id;
	if (confirm("删除节点「" + name + "」？")) remove_conf_table(button);
}

function refresh_html() {
	browser_compatibility1();
	confs = getAllConfigs();
	var modes = {"1": ["gfw", "gfwlist 模式"], "2": ["chn", "大陆白名单模式"],
		"3": ["game", "游戏模式"], "5": ["all", "全局模式"]};
	var html = "", count = 0;
	var runtimeActiveNode = udp_rt("ss_runtime_active_node");
	var activeNode = runtimeActiveNode || db_ss.ssconf_basic_node;
	for (var id in confs) {
		var node = confs[id], retired = is_retired_koolgame_node(id);
		var running = !retired && id == activeNode && db_ss.ss_basic_enable == "1";
		var pendingCandidate = !retired && db_ss.ss_basic_enable == "1" && runtimeActiveNode && id == db_ss.ssconf_basic_node && id != activeNode;
		var mode = modes[node.mode];
		var name = tableText(node.name), server = tableText(node.server || "—");
		var modeCell = !retired && mode ? '<img src="/res/' + mode[0] + '.png" alt="' + mode[1] + '" title="' + mode[1] + '">' : '—';
		var score = node.webtest == "failed" ? "失败" : node.webtest == "timeout" ? "超时" : node.webtest || "—";
		var protoText = retired ? "已退役" : nodeProtocol(node) + (pendingCandidate ? " · 未生效（旧节点仍运行）" : "");
		html += '<tr><td>' + modeCell + '</td>';
		html += '<td id="ss_node_name_' + id + '" title="' + name + '"><span class="ss-node-name">' + name + '</span><small class="ss-node-protocol">' + tableText(protoText) + '</small></td>';
		html += '<td id="ss_node_server_' + id + '" title="' + server + '">' + server + '</td>';
		html += '<td id="ss_node_port_' + id + '">' + tableText(node.port || "—") + '</td>';
		html += '<td id="ss_node_webtest_' + id + '">' + (retired ? "不支持" : tableText(score)) + '</td>';
		var edit = retired ? 'disabled="disabled" title="已退役节点只能删除"' : 'onclick="edit_conf_table(this)" title="编辑节点"';
		var remove = running ? 'disabled="disabled" title="请先切换节点或关闭代理"' : 'onclick="confirmRemoveNode(this)" title="删除节点"';
		var apply = 'aria-label="应用 ' + name + '" onclick="apply_this_ss_node(this)" value="' + (pendingCandidate ? '重试应用' : '应用') + '"' + (pendingCandidate ? ' title="新配置未通过校验，当前仍运行旧节点；修改后可重新应用"' : '');
		if (retired) apply = 'disabled="disabled" value="已退役"';
		if (running) apply = 'disabled="disabled" data-state="running" value="运行中"';
		html += '<td><button id="dd_node_' + id + '" type="button" class="button_gen ss-row-action" aria-label="编辑 ' + name + '" ' + edit + '>编辑</button></td>';
		html += '<td><button id="td_node_' + id + '" type="button" class="button_gen ss-row-action ss-danger" aria-label="删除 ' + name + '" ' + remove + '>删除</button></td>';
		html += '<td><input id="apply_ss_node_' + id + '" type="button" class="ss_btn" ' + apply + '></td></tr>';
		count++;
	}
	var list = E("ss_node_list_table_main");
	list.style.maxHeight = count > 13 ? "520px" : "";
	list.style.overflow = "auto";
	E("ss_node_list_table_th").style.display = "none";
	E("hide_when_folw").style.display = "";
	return html || '<tr><td class="ss-empty-nodes" colspan="8">暂无节点。点击下方「添加节点」开始配置。</td></tr>';
}

function apply_this_ss_node(s) { //应用此节点
	var node_sel = $(s).attr("id").split("_").pop();
	if (block_retired_koolgame_node(node_sel)) return false;
	markSettingsTab('show_btn1');
	cancel_add_rule(); //隐藏节点编辑面板
	E("tablets").style.display = "";
	E("tablet_1").style.display = "";
	E("apply_button").style.display = "";
	E("ss_node_list_table_th").style.display = "none";
	E("ss_node_list_table_td").style.display = "none";
	E("ss_node_list_table_btn").style.display = "none";
	confs = getAllConfigs();
	var option = $("#ssconf_basic_node");
	option.find('option').remove().end();
	for (var field in confs) {
		var c = confs[field];
		if (is_retired_koolgame_node(field)) {
			option.append($("<option>", {value: field, text: "【已退役 koolgame】" + c.name, disabled: true}));
			continue;
		}
		if (c.rss_protocol) {
			option.append($("<option>", {
				value: field,
				text: "【SSR】" + c.name
			}));
		} else if (c.naive_protocol) { //判断节点为 naive
				option.append($("<option>", {
					value: field,
					text: "【Naive】" + c.name
				}));		
		} else if(c["v2ray_protocol"] || c["v2ray_use_json"] == "0" || c["v2ray_use_json"] == "1") { //判断节点为v2ray
					option.append($("<option>", {
						value: field,
						text: "【V2Ray】" + c.name
					}));
		} else if (c["trojan_binary"]){  // Trojan 节点
                    option.append($("<option>", {
                        value: field,
                        text: "【" + c.trojan_binary + "】" + c.name
                    }));
				} else { //判断节点为SS 
					option.append($("<option>", {
						value: field,
						text: "【SS】" + c.name
					}));
		} 
	}
	
	if (node_global_max > 0) {
		var node_sel = "1";
		if (typeof db_ss.ssconf_basic_node != "undefined") {
			node_sel = db_ss.ssconf_basic_node;
		}
		option.val(node_sel);
	}

	//ss_node_info_return();
	var node = $(s).attr("id");
	var nodes = node.split("_");
	node = nodes[nodes.length - 1];
	var node_sel = node;
	var obj = ssconf_node2obj(node_sel);
	E("ssconf_basic_node").value = node;
	update_ss_ui(obj, true);
	loadHy2NodeForm(node_sel);
	mainNodeBaseline = captureMainNodeForm();
	verifyFields();
	var appliedName = db_ss["ssconf_basic_name_" + node_sel];
	save(appliedName ? "切换节点：" + appliedName : "切换并应用节点");
}

function remove_conf_table(o) { //删除节点功能
	var id = $(o).attr("id");
	var ids = id.split("_");
	var p = "ssconf_basic";
	id = ids[ids.length - 1];
	var ns = {};
	var params = ["name", "server", "server_ip", "mode", "port", "password", "method", "rss_protocol", "naive_protocol", "naive_user", "rss_protocol_param", "rss_obfs", "rss_obfs_param", "ss_v2ray_plugin", "ss_v2ray_plugin_opts", "koolgame_udp", "ping", "webtest", "webtest_profile", "use_lb", "lbmode", "weight", "group", "v2ray_uuid", "v2ray_alterid", "v2ray_protocol", "v2ray_security", "v2ray_network", "v2ray_headtype_tcp", "v2ray_headtype_kcp","v2ray_serviceName","v2ray_network_path", "v2ray_network_host", "v2ray_network_tlshost","v2ray_network_flow", "v2ray_network_security", "v2ray_mux_concurrency", "v2ray_json", "v2ray_use_json", "v2ray_mux_enable","allowinsecure","fragment", "type","trojan_sni","trojan_binary", "trojan_network","fingerprint","xray_publicKey", "xray_shortId"];
	params = params.concat(HY2_NODE_FIELDS);
	params.push("hy2_migrate_pending");
	for (var i = 0; i < params.length; i++) {
		ns[p + "_" + params[i] + "_" + id] = "";
	}
	ssWriteAjax({
		url: '/applydb.cgi?use_rm=1&p=ssconf_basic',
		contentType: "application/x-www-form-urlencoded",
		dataType: 'text',
		data: $.param(ns),
		error: function(xhr) {
			$("#ss_node_status").text("删除失败，请重试。");
		},
		success: function(response) {
			cacheSavedNodeSettings(ns);
			$("#ss_node_status").text("已删除节点。");
			refresh_table();
			updateSs_node_listView();
		}
	});
}

function edit_conf_table(o) { //编辑节点功能，显示编辑面板
	var id = $(o).attr("id");
	var ids = id.split("_");
	var p = "ssconf_basic";
	id = ids[ids.length - 1];
	if (block_retired_koolgame_node(id)) return false;
	beginNodeEditor($(o).attr("id"));
	confs = getAllConfigs();
	var c = confs[id];
	var params1_check = ["v2ray_use_json", "v2ray_mux_enable","allowinsecure","fragment"];
	var params1_input = ["name", "server", "mode", "port", "method", "ss_v2ray_plugin", "ss_v2ray_plugin_opts", "rss_protocol", "rss_protocol_param", "rss_obfs", "rss_obfs_param", "v2ray_uuid", "v2ray_alterid", "v2ray_protocol", "v2ray_security", "v2ray_network", "v2ray_headtype_tcp", "v2ray_headtype_kcp","v2ray_serviceName", "v2ray_network_path", "v2ray_network_host", "v2ray_network_tlshost", "v2ray_network_flow", "v2ray_network_security", "v2ray_mux_concurrency", "trojan_sni", "fingerprint", "naive_protocol", "naive_user","xray_publicKey", "xray_shortId"];
	E("ss_node_table_v2ray_json").value = c["v2ray_json"] ? do_js_beautify(Base64.decode(c["v2ray_json"])) : "";
	E("ss_node_table_password").value = c.password ? Base64.decode(c.password) : "";
// First reset all checkboxes to unchecked
for (var i = 0; i < params1_check.length; i++) {
    var checkbox = E("ss_node_table_" + params1_check[i]);
    if (checkbox) {
        checkbox.checked = false;  // Reset to unchecked
    }
}

// Then set checkbox states based on values
for (var i = 0; i < params1_check.length; i++) {
    if (c[params1_check[i]]) {
        var checkbox = E("ss_node_table_" + params1_check[i]);
        if (checkbox) {
            checkbox.checked = c[params1_check[i]] == "1";
        }
    }
}
// First clear all inputs
for (var i = 0; i < params1_input.length; i++) {
    E("ss_node_table_" + params1_input[i]).value = "";
}

// Then set values from data
for (var i = 0; i < params1_input.length; i++) {
    if(c[params1_input[i]]){
        E("ss_node_table_" + params1_input[i]).value = c[params1_input[i]];
    }
}
	//编辑时恢复文字
	protocol_change_off(c["v2ray_protocol"])
	trojan_change_off(c["trojan_binary"])
	network_change_off(c["trojan_network"])
	flow_change_off(c["v2ray_network"])
	reality_change_off(c["v2ray_network_security"])
	E("cancelBtn").style.display = "";
	E("add_node").style.display = "none";
	E("edit_node").style.display = "";
	E("continue_add").style.display = "none";
	ssUriResetImportUI(false);

    E("ssTitle").style.display = "none";
    E("ssrTitle").style.display = "none";
    E("v2rayTitle").style.display = "none";
    E("trojanTitle").style.display = "none";
    E("naiveTitle").style.display = "none";

	if (c["rss_protocol"]) { //判断节点为SSR
		$("#vpnc_settings").fadeIn(200);
		E("ssrTitle").style.display = "";
		$("#ssrTitle").html("编辑SSR账号");
		tabclickhandler(1);
	} else if (c["naive_protocol"]) { //判断节点为naive
			$("#vpnc_settings").fadeIn(200);
			E("naiveTitle").style.display = "";
			$("#naiveTitle").html("编辑Naive账号");
			tabclickhandler(5);
	} else if(c["v2ray_protocol"] || c["v2ray_use_json"] == "0" || c["v2ray_use_json"] == "1") { //判断节点为v2ray
				$("#vpnc_settings").fadeIn(200);
				E("v2rayTitle").style.display = "";
				$("#v2rayTitle").html("编辑v2ray账号");
				tabclickhandler(3);
	} else if(c["trojan_binary"] == "Trojan" || c["trojan_binary"] == "Hysteria2" || c["trojan_binary"] == "Trojan-Go" || c["trojan_binary"] == "AnyTLS" ) { // Trojan 节点
                $("#vpnc_settings").fadeIn(200);
                E("trojanTitle").style.display = "";
                $("#trojanTitle").text("编辑 " + c.trojan_binary + " 节点");
                tabclickhandler(4);
	} else  { //判断节点为SS 
				$("#vpnc_settings").fadeIn(200);
                E("ssTitle").style.display = "";
				$("#ssTitle").html("编辑SS账号");
				tabclickhandler(0);
	}

	myid = id;
	loadHy2NodeForm(id, "ss_node_table_");
	E("ss_node_table_name").focus();
}

function edit_ss_node_conf(flag) { //编辑节点功能，数据重写
	if (savingEditorSession == nodeEditorSession || block_retired_koolgame_node(myid) || !valid_node_editor_type(flag)) return false;
	var editedNode = String(myid);
	var xrayInput = flag == "v2ray" ? readXrayForm("ss_node_table_") : null;
	if (flag == "v2ray" && !xrayInput) return false;
	var hy2_on = flag == "trojan" && E("ss_node_table_trojan_binary").value == "Hysteria2";
	if (hy2_on && !validateHy2GlobalJson("ss_node_table_")) return false;
	if (!rejectIpv6NodeAddress(E("ss_node_table_server") ? E("ss_node_table_server").value : "")) return false;
	if (flag == "trojan") {
		var trojanBin = E("ss_node_table_trojan_binary") ? E("ss_node_table_trojan_binary").value : "";
		var trojanSni = E("ss_node_table_trojan_sni") ? $.trim(E("ss_node_table_trojan_sni").value) : "";
		var trojanHost = E("ss_node_table_v2ray_network_host") ? $.trim(E("ss_node_table_v2ray_network_host").value) : "";
		if (!trojanSni && !(trojanBin == "Trojan-Go" && trojanHost)) {
			alert("TLS 需要填写 SNI，不能为空。");
			if (E("ss_node_table_trojan_sni")) E("ss_node_table_trojan_sni").focus();
			return false;
		}
	}
	var savedSession = nodeEditorSession;
	var ns = {};
	var p = "ssconf_basic";
	var params1 = ["name", "server", "mode", "port", "method", "ss_v2ray_plugin", "ss_v2ray_plugin_opts"]; //for ss
	var params2 = ["name", "server", "mode", "port", "method", "rss_protocol", "rss_protocol_param", "rss_obfs", "rss_obfs_param"]; //for ssr
	var params4_1 = ["mode", "name", "server", "port", "v2ray_uuid", "v2ray_alterid", "v2ray_protocol", "v2ray_security", "v2ray_network", "v2ray_headtype_tcp", "v2ray_headtype_kcp", "v2ray_serviceName","v2ray_network_path", "v2ray_network_host", "v2ray_network_tlshost", "v2ray_network_flow", "v2ray_network_security", "v2ray_mux_concurrency","fingerprint","xray_publicKey", "xray_shortId"]; //for v2ray
	var params4_2 = ["v2ray_use_json", "v2ray_mux_enable","allowinsecure","fragment"]; //for v2ray
	var paramsTrojan = ["name", "server", "mode", "port","trojan_binary", "trojan_network", "v2ray_network_path", "v2ray_network_host", "trojan_sni", "fingerprint", "allowinsecure","fragment", "v2ray_mux_concurrency"]; //for trojan
	var params5 = ["name", "server", "mode", "port", "naive_protocol", "naive_user"]; //for naive
	if (flag == 'shadowsocks') {
		for (var i = 0; i < params1.length; i++) {
			ns[p + "_" + params1[i] + "_" + myid] = $.trim($('#ss_node_table' + "_" + params1[i]).val());
		}
		ns[p + "_password_" + myid] = Base64.encode($("#ss_node_table_password").val());
		ns[p + "_type_" + myid] = "0";
	} else if (flag == 'shadowsocksR') {
		for (var i = 0; i < params2.length; i++) {
			ns[p + "_" + params2[i] + "_" + myid] = $.trim($('#ss_node_table' + "_" + params2[i]).val());
		}
		ns[p + "_password_" + myid] = Base64.encode($("#ss_node_table_password").val());
		ns[p + "_type_" + myid] = "1";
	} else if (flag == 'naive') {
		for (var i = 0; i < params5.length; i++) {
			ns[p + "_" + params5[i] + "_" + myid] = $.trim($('#ss_node_table' + "_" + params5[i]).val());
		}
		ns[p + "_password_" + myid] = Base64.encode($("#ss_node_table_password").val());
		ns[p + "_type_" + myid] = "5";
	} else if (flag == 'v2ray') {
		//normal value
		for (var i = 0; i < params4_1.length; i++) {
			ns[p + "_" + params4_1[i] + "_" + myid] = $.trim($('#ss_node_table' + "_" + params4_1[i]).val());
		}
		//checkbox value
		for (var i = 0; i < params4_2.length; i++) {
			ns[p + "_" + params4_2[i] + "_" + myid] = E(("ss_node_table_" + params4_2[i])).checked ? '1' : '0';
		}
		writeXrayForm(ns, myid, xrayInput, false);
		ns[p + "_type_" + myid] = "3";
	}else if (flag == 'trojan') {
		for (var i = 0; i < paramsTrojan.length; i++) {
			ns[p + "_" + paramsTrojan[i] + "_" + myid] = $.trim($('#ss_node_table' + "_" + paramsTrojan[i]).val());
		}
		//checkbox value
		for (var i = 1; i < params4_2.length; i++) {
			ns[p + "_" + params4_2[i] + "_" + myid] = E(("ss_node_table_" + params4_2[i])).checked ? '1' : '0';
		}
		ns[p + "_password_" + myid] = Base64.encode($("#ss_node_table_password").val());
	    ns[p + "_type_" + myid] = "4";
	} 
	if (hy2_on) writeHy2NodeSettings(ns, myid, "ss_node_table_");
	else clearHy2NodeSettings(ns, myid);
	setNodeEditorState(true, "正在保存节点…");
	ssWriteAjax({
		url: '/applydb.cgi?p=ssconf_basic',
		contentType: "application/x-www-form-urlencoded",
		dataType: 'text',
		data: $.param(ns),
		error: function() { nodeSaveError(savedSession); },
		success: function(response) {
			cacheSavedNodeSettings(ns);
			mergeSavedMainNode(editedNode);
			refresh_table();
			updateSs_node_listView();
			if (savedSession !== nodeEditorSession) return;
			setNodeEditorState(false, "");
			$("#ss_node_status").text("已保存节点。");
			cancel_add_rule();
		}
	});
}


function validRestartHours() {
	if (E("ss_reboot_check").value != "5") return true;
	var field = E("ss_basic_custom");
	if (/^(?:[0-9]|1[0-9]|2[0-3])(?:,(?:[0-9]|1[0-9]|2[0-3]))*$/.test(field.value)) return true;
	alert("自定义重启时间请填写 0 至 23 的小时，用英文逗号分隔，例如 0,8,20。");
	field.focus();
	return false;
}

function validToolSettings() {
	var lists = [["ss_wan_white_ip", "IP/CIDR 白名单"], ["ss_wan_black_ip", "IP/CIDR 黑名单"],
		["ss_wan_white_domain", "域名白名单"], ["ss_wan_black_domain", "域名黑名单"]];
	for (var i = 0; i < lists.length; i++) {
		var field = E(lists[i][0]), lines = field.value.split(/\r?\n/);
		for (var n = 0; n < lines.length; n++) {
			var value = $.trim(lines[n]);
			if (!value || value.charAt(0) == "#") continue;
			var ok = true;
			if (i < 2) {
				// The firmware reads whitespace-separated IPv4 networks.
				var entries = value.split(/\s+/);
				for (var j = 0; j < entries.length; j++) {
					var ip = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(?:\/(\d{1,2}))?$/.exec(entries[j]);
					if (!ip || +ip[1] > 255 || +ip[2] > 255 || +ip[3] > 255 || +ip[4] > 255 || +ip[5] > 32) { ok = false; break; }
				}
			} else {
				value = $.trim(value.split("#")[0]).replace(/\.$/, "");
				ok = value.length <= 253 && value.indexOf(".") != -1 && !/^[0-9.]+$/.test(value) &&
					/^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/i.test(value);
			}
			if (!ok) { alert(lists[i][1] + "第 " + (n + 1) + " 行格式有误，请修改后再保存。"); field.focus(); return false; }
		}
	}
	return validRestartHours();
}

function download_SS_node() {
	location.href = 'ss_conf_backup.txt';
}

var ssToolBusy = {}, ssUploadWaiting = false, ssUploadTimer;
function toolNotice(id, message) {
	var el = E(id);
	el.textContent = message;
	el.style.display = "";
}

function submitToolAction(group, status, buttons, action, data, title) {
	if (ssToolBusy[group]) return;
	ssToolBusy[group] = true;
	function pending(value) {
		for (var i = 0; i < buttons.length; i++) E(buttons[i]).disabled = value;
	}
	pending(true);
	toolNotice(status, "正在提交…");
	ssWriteAjax({
		type: "POST", url: "/applydb.cgi?p=ss", dataType: "text",
		success: function() {
			cacheSavedNodeSettings(data);
			db_ss.ss_basic_action = action;
			toolNotice(status, "请求已提交，请查看运行日志。");
			openCommandDialog(action, title);
			setTimeout(get_realtime_log, 500);
		},
		error: function() { toolNotice(status, "请求未获确认，请检查连接和运行日志。"); },
		complete: function() { delete ssToolBusy[group]; pending(false); }
	}, function(options) { options.data = $.param(configurationDelta(data)); });
}

function upload_ss_backup() {
	if (ssUploadWaiting || ssToolBusy.backup) return false;
	var file = E("ss_file");
	if (!file.value || (file.files && file.files.length && file.files[0].size === 0)) {
		toolNotice("ss_file_info", "请选择非空的配置备份文件。"); file.focus(); return false;
	}
	if (!window.confirm("恢复备份将停止插件，并替换当前节点和设置。继续恢复？")) return false;
	ssUploadWaiting = true;
	E("ss_restore_button").disabled = E("ss_clear_button").disabled = true;
	E("loadingicon").style.display = "";
	toolNotice("ss_file_info", "正在上传备份…");
	ssUploadTimer = setTimeout(function() {
		if (!ssUploadWaiting) return;
		ssUploadWaiting = false;
		E("loadingicon").style.display = "none";
		toolNotice("ss_file_info", "上传结果未知，请刷新页面后重试。");
	}, 60000);
	try { E("ss_backup_upload").submit(); } catch (err) { upload_ok(0); }
	return false;
}


function upload_ok(isok) {
	if (!ssUploadWaiting) return;
	ssUploadWaiting = false;
	clearTimeout(ssUploadTimer);
	E("loadingicon").style.display = "none";
	E("ss_restore_button").disabled = E("ss_clear_button").disabled = false;
	if (isok == 1) restore_ss_conf();
	else toolNotice("ss_file_info", "上传失败，请重新选择备份文件。");
}

function restore_ss_conf() {
	var dbus = {};
	dbus["SystemCmd"] = "ss_conf_restore.sh";
	dbus["action_mode"] = " Refresh ";
	dbus["current_page"] = "Main_Ss_Content.asp";
	submitToolAction("backup", "ss_file_info", ["ss_clear_button", "ss_restore_button"], "9", dbus, "恢复配置");
}

function remove_SS_node() {
	if (ssToolBusy.backup || ssUploadWaiting || !window.confirm("清空配置会删除全部节点和插件设置，并关闭代理。继续清空？")) return;
	var dbus = {};
	dbus["SystemCmd"] = "ss_conf_remove.sh";
	dbus["action_mode"] = " Refresh ";
	dbus["current_page"] = "Main_Ss_Content.asp";
	submitToolAction("backup", "ss_clear_info", ["ss_clear_button", "ss_restore_button"], "10", dbus, "清空配置");
}

var activeWebtest = null;
function nodeTestState(job, message) {
	activeWebtest = job;
	E("ss_test_start").disabled = E("ss_test_clear").disabled = !!job;
	$("#ss_node_test_status").text(message);
}

function pollNodeTest(job) {
	if (activeWebtest !== job) return;
	if (new Date().getTime() >= job.deadline) {
		nodeTestState(null, "等待路由器结果超时，可刷新节点列表查看。");
		return;
	}
	function next() { setTimeout(function() { pollNodeTest(job); }, 3000); }
	var epoch = ssWriteEpoch;
	$.ajax({
		url: '/dbconf?p=ss', dataType: 'html', cache: false, timeout: 10000,
		error: next,
		success: function(response) {
			if (activeWebtest !== job) return;
			if (epoch !== ssWriteEpoch || ssWriteBusy) { next(); return; }
			$.globalEval(response);
			if (db_ss.ss_runtime_test_busy == job.id) {
				nodeTestState(null, "路由器正在处理另一项测速操作，请稍后重试。");
				return;
			}
			if (db_ss.ss_runtime_test_error == job.id) {
				nodeTestState(null, "路由器执行失败，请重试。");
				return;
			}
			$("#ss_node_list_table_main").find("tr:gt(0)").remove();
			$("#ss_node_list_table_main tr:last").after(refresh_html());
			if (db_ss.ss_runtime_test_done == job.id) nodeTestState(null, job.clear ? "已清空测速结果。" : "本轮测试已结束。");
			else next();
		}
	});
}

function submitNodeTest(clear) {
	if (activeWebtest) return;
	var nodes = getAllConfigs(), target = E("ssconf_basic_test_node").value, count = 0;
	for (var id in nodes) if ((target == "0" || target == id) && !is_retired_koolgame_node(id)) count++;
	if (!clear && !count) { nodeTestState(null, "请先添加可测速的节点。"); return; }
	if (clear && !confirm("清空全部节点的测速结果？")) return;
	var now = new Date().getTime();
	var job = {id: String(now) + "-" + Math.floor(Math.random() * 1000000), clear: clear,
		deadline: now + (clear ? 60000 : 60000 + count * 45000)};
	var fields = {SystemCmd: clear ? "ss_webtest_remove.sh" : "ss_webtest.sh", action_mode: " Refresh ",
		current_page: "Main_Ss_Content.asp", ssconf_basic_test_request: job.id};
	if (!clear) {
		fields.ssconf_basic_test_node = target;
		fields.ssconf_basic_test_domain = E("ssconf_basic_test_domain").value;
	}
	nodeTestState(job, clear ? "正在清空结果…" : "正在测试所选节点…");
	$.ajax({
		type: "POST", url: '/applydb.cgi?p=ss', contentType: "application/x-www-form-urlencoded",
		dataType: "text", data: $.param(fields), timeout: Math.max(30000, job.deadline - now),
		success: function() { pollNodeTest(job); },
		error: function() { nodeTestState(null, "提交失败，请重试。"); }
	});
}
function web_test() { submitNodeTest(false); }
function remove_test() { submitNodeTest(true); }

function updatelist(action) {
	db_ss["ss_basic_action"] = "8";
	var dbus = {};
	dbus["SystemCmd"] = "ss_rule_update.sh";
	dbus["action_mode"] = " Refresh ";
	dbus["current_page"] = "Main_Ss_Content.asp";
	dbus["ss_basic_update_action"] = action;
	dbus["ss_basic_rule_update"] = E("ss_basic_rule_update").value;
	dbus["ss_basic_rule_update_time"] = E("ss_basic_rule_update_time").value;
	dbus["ss_basic_gfwlist_update"] = E("ss_basic_gfwlist_update").checked ? '1' : '0';
	dbus["ss_basic_chnroute_update"] = E("ss_basic_chnroute_update").checked ? '1' : '0';
	dbus["ss_basic_cdn_update"] = E("ss_basic_cdn_update").checked ? '1' : '0';
	submitToolAction("rules", "ss_rules_info", ["ss_rules_save", "ss_rules_update"], "8", dbus,
		action == 1 ? "保存规则更新计划" : "立即更新规则");
}

function version_show() {
	var label = E("ss_local_version_label");
	if (label) {
		var ver = db_ss["ss_basic_version_local"];
		label.textContent = ver ? ("v" + String(ver).replace(/^v/, "")) : "v未知";
	}
}

// The package builder publishes numeric X.Y.Z versions. Compare components (5.3.10 > 5.3.9).
function ssPackageVersion(text) {
	var value = $.trim(String(text || ""));
	return /^v?(?:0|[1-9]\d{0,5})\.(?:0|[1-9]\d{0,5})\.(?:0|[1-9]\d{0,5})$/.test(value) ? value.replace(/^v/, "") : "";
}
function ssComparePackageVersion(a, b) {
	var aa = a.split("."), bb = b.split(".");
	for (var i = 0; i < 3; i++) if (+aa[i] != +bb[i]) return +aa[i] > +bb[i] ? 1 : -1;
	return 0;
}

var ssUpdateCheckSeq = 0, ssUpdateCheckTimer = null;
function checkSsPackageUpdate() {
	var button = E("ss_check_update"), status = E("ss_update_feedback"), link = E("ss_update_download");
	var online = E("ss_apply_plugin_update");
	if (!button || button.disabled) return;
	var local = ssPackageVersion(db_ss.ss_basic_version_local);
	if (link) {
		link.style.display = "none";
		link.removeAttribute("href");
	}
	if (online) online.style.display = "none";
	if (!local) {
		if (status) {
			status.innerHTML = dotStatusHtml("crit", "无法识别本机版本");
			status.title = "无法识别本机版本，请刷新页面后重试";
		}
		return;
	}
	var seq = ++ssUpdateCheckSeq;
	if (ssUpdateCheckTimer != null) { clearTimeout(ssUpdateCheckTimer); ssUpdateCheckTimer = null; }
	var reqId = String(Date.now()) + "-" + Math.floor(Math.random() * 1000000);
	var deadline = Date.now() + 45000, pollErrors = 0;
	button.disabled = true;
	button.textContent = "检查中…";
	if (status) {
		status.innerHTML = dotStatusHtml("info", "正在检查更新…", true);
		status.title = "默认通过本机代理检查，连续 3 次网络失败后自动回退直连";
	}
	function viaLabel(via) {
		if (via === "proxy") return "经本机代理";
		if (via === "fallback_direct") return "代理连续 3 次失败后已回退直连";
		if (via === "direct") return "直连（本机代理未监听）";
		return "";
	}
	function finish(html, tip) {
		if (seq !== ssUpdateCheckSeq) return;
		if (ssUpdateCheckTimer != null) { clearTimeout(ssUpdateCheckTimer); ssUpdateCheckTimer = null; }
		if (status) {
			status.innerHTML = html;
			status.title = tip || "";
		}
		button.disabled = false;
		button.textContent = "检查更新";
	}
	function applyMeta(m) {
		var st = m.state || "";
		var via = viaLabel(m.via);
		if (st === "checking_proxy") {
			var t = m["try"] || "1", mx = m.max || "3";
			if (status) {
				status.innerHTML = dotStatusHtml("info", t !== "1" ? ("代理重试 " + t + "/" + mx + "…") : "正在检查更新…", true);
				status.title = "正通过本机代理检查 GitHub 更新（第 " + t + "/" + mx + " 次）";
			}
			return false;
		}
		if (st === "fallback_direct") {
			if (status) {
				status.innerHTML = dotStatusHtml("info", "代理3次失败，改直连检查…", true);
				status.title = "本机代理连续 3 次连接失败，已自动回退直连检查";
			}
			return false;
		}
		if (st === "checking_direct") {
			if (status) {
				status.innerHTML = dotStatusHtml("info", "正在直连检查更新…", true);
				status.title = "本机代理未监听，正直接连接 GitHub 检查更新";
			}
			return false;
		}
		if (st === "latest") {
			finish(dotStatusHtml("ok", "已是最新版本"), "当前 v" + local + " 已是最新版本" + (via ? "（" + via + "）" : ""));
			return true;
		}
		if (st === "ahead") {
			var aheadRem = m.remote && m.remote !== "-" ? m.remote : "";
			finish(dotStatusHtml("ok", aheadRem ? ("高于仓库 v" + aheadRem) : "已是最新版本"),
				"本机版本 v" + local + (aheadRem ? " 高于仓库版本 v" + aheadRem : "") + (via ? "（" + via + "）" : ""));
			return true;
		}
		if (st === "update_available") {
			var rel = m.release && m.release !== "-" ? m.release : (m.remote || "");
			var tag = m.tag && m.tag !== "-" ? m.tag : ("v" + rel);
			var asset = m.asset && m.asset !== "-" ? m.asset : "";
			var shaOk = m.sha === "1";
			if (link && asset) {
				link.href = "https://github.com/guijianchou/v2ray_bin_lite/releases/download/" +
					encodeURIComponent(tag) + "/" + encodeURIComponent(asset);
				link.textContent = "离线包 ↗";
				link.title = "下载 " + asset + (shaOk ? "（含 SHA256 校验）" : "（未检测到 .sha256 校验文件，在线更新将校验后决定是否安装）");
				link.style.display = "";
			}
			if (online) online.style.display = "";
			var note = "发现可升级 Release v" + rel +
				(m.remote && m.remote !== "-" && m.remote !== rel ? "（仓库版本 v" + m.remote + "）" : "") +
				(shaOk ? "" : "；未检测到 .sha256 校验文件") + (via ? "（" + via + "）" : "");
			finish(dotStatusHtml("warn", "发现新版本 v" + rel), note);
			return true;
		}
		if (st === "no_release") {
			var nrRem = m.remote && m.remote !== "-" ? m.remote : "";
			finish(dotStatusHtml("idle", nrRem ? ("仓库 v" + nrRem + " · 暂无发布包") : "暂无可升级发布包"),
				(nrRem ? "仓库版本 v" + nrRem + " 尚无已发布的离线包" : "暂无可升级的已发布离线包") + (via ? "（" + via + "）" : ""));
			return true;
		}
		if (st === "err_api") {
			var apiCode = m.code && m.code !== "-" ? m.code : "";
			var apiMsg = (apiCode === "403" || apiCode === "429") ? ("GitHub API 限流 (" + apiCode + ")") :
				((apiCode === "invalid_json" || apiCode === "invalid_version") ? "GitHub API 响应异常" :
					("GitHub API 异常" + (apiCode ? " (" + apiCode + ")" : "")));
			finish(dotStatusHtml("warn", apiMsg),
				"GitHub API 接口异常（" + (apiCode || "未知") + "），未回退直连，请稍后重试" + (via ? "（" + via + "）" : ""));
			return true;
		}
		if (st === "err_github") {
			var ghCode = m.code && m.code !== "-" ? m.code : "";
			var ghMsg = ghCode === "invalid_version" ? "GitHub 版本格式无效" : ("GitHub 返回错误" + (ghCode ? " (" + ghCode + ")" : ""));
			finish(dotStatusHtml("warn", ghMsg),
				"GitHub 服务端返回错误（" + (ghCode || "未知") + "），未回退直连，请稍后重试" + (via ? "（" + via + "）" : ""));
			return true;
		}
		if (st === "err_network") {
			var fb = m.fallback === "1";
			var netCode = m.code && m.code !== "-" ? m.code : "";
			finish(dotStatusHtml("crit", fb ? "代理3次及直连均失败" : "网络连接失败"),
				(fb ? "本机代理连续 3 次失败后回退直连仍失败" : "无法连接 GitHub，请检查路由器网络") + (netCode ? "（curl=" + netCode + "）" : ""));
			return true;
		}
		if (st === "err_local") {
			var lc = m.code || "";
			finish(dotStatusHtml("crit", lc === "no_version" ? "无法识别本机版本" : "本机检查环境异常"),
				"路由器本地检查环境异常（" + (lc || "unknown") + "）");
			return true;
		}
		return false;
	}
	function schedule() {
		if (seq !== ssUpdateCheckSeq) return;
		if (Date.now() >= deadline) {
			finish(dotStatusHtml("crit", "检查更新超时"), "路由器未在 45 秒内返回检查结果，请稍后重试");
			return;
		}
		ssUpdateCheckTimer = setTimeout(poll, 700);
	}
	function poll() {
		if (seq !== ssUpdateCheckSeq) return;
		$.ajax({
			url: "/dbconf?p=ss_runtime", dataType: "script", cache: false, timeout: 6000,
			success: function() {
				if (seq !== ssUpdateCheckSeq) return;
				pollErrors = 0;
				var raw = typeof db_ss_runtime !== "undefined" ? db_ss_runtime.ss_runtime_update_check : "";
				var m = raw ? parseRuntimeMeta(raw) : {};
				if (m.v === "1" && m.req === reqId) {
					if (applyMeta(m)) return;
				}
				schedule();
			},
			error: function() {
				if (seq !== ssUpdateCheckSeq) return;
				if (++pollErrors >= 3) finish(dotStatusHtml("crit", "状态读取失败"), "无法读取路由器检查结果，请稍后重试");
				else schedule();
			}
		});
	}
	$.ajax({
		type: "POST", url: "/applydb.cgi?p=ss", contentType: "application/x-www-form-urlencoded",
		dataType: "text", timeout: 15000,
		data: $.param({
			SystemCmd: "ss_update_check.sh",
			action_mode: " Refresh ",
			current_page: "Main_Ss_Content.asp",
			ss_update_check_req: reqId
		}),
		success: function() {
			if (seq !== ssUpdateCheckSeq) return;
			poll();
		},
		error: function() {
			finish(dotStatusHtml("crit", "提交检查请求失败"), "路由器后台请求失败，请检查网络连接后重试");
		}
	});
}

function applySsPackageUpdate() {
	var online = E("ss_apply_plugin_update");
	if (online && online.disabled) return;
	if (!confirm("在线更新会下载并安装本项目发布包，过程中代理可能短暂中断。请不要刷新页面。继续？")) return;
	db_ss.ss_basic_action = "7";
	checkss = 10001;
	if (online) online.disabled = true;
	push_data({SystemCmd: "ss_update.sh",
		action_mode: " Refresh ", current_page: "Main_Ss_Content.asp"}, undefined, "在线更新插件");
}

function setStatusPower(off) {
	var root = E("ss_status1");
	if (!root) return;
	var wasOff = root.getAttribute("data-off") === "true";
	root.setAttribute("data-off", off ? "true" : "false");
	if (E("ss_status_off")) E("ss_status_off").style.display = off ? "flex" : "none";
	if (E("ss_p2a_body")) E("ss_p2a_body").style.display = off ? "none" : "";
	if (off) {
		p2aState.fgFailed = false;
		p2aState.cnFailed = false;
		p2aState.fgPending = false;
	}
	if (off !== wasOff) resetExitAddresses();
	update_core_indicator();
	update_p2a_connectors();
	update_status_banner();
}

function connectionStatus(text, kind) {
	var html = dotStatusHtml(kind || "idle", text);
	if (E("ss_state2")) E("ss_state2").innerHTML = html;
	if (E("ss_state3")) E("ss_state3").innerHTML = html;
}

// Merlin's /ss_status returns the two nvram strings written by the cron scripts.
// Both the original <font> format and the newer chip format contain plain probe values.
function parseConnectionReading(line) {
	var text = typeof line === "string" ? line.replace(/<[^>]*>/g, "").replace(/&nbsp;|&#160;|\u00a0/g, " ").trim() : "";
	var stamp = /【([^】]+)】/.exec(text);
	var latency = /(\d+(?:\.\d+)?)\s*ms\b/i.exec(text);
	var outcome = text.replace(/【[^】]*】/, "").replace(/^(?:国外|国内)(?:链接|连接)[\s·:：-]*/, "").trim();
	var html, failed = false, ok = false;
	if (/(?:^|\s)[xX×✗✘](?:\s|$)|失败|超时/.test(outcome)) {
		failed = true;
		html = dotStatusHtml("crit", "连接失败");
	} else if (latency) {
		ok = true;
		html = dotStatusHtml("ok", latency[1] + " ms");
	} else if (/✓|✔/.test(outcome)) {
		ok = true;
		html = dotStatusHtml("ok", "可访问");
	} else {
		html = dotStatusHtml("idle", outcome || "等待检测");
	}
	if (stamp) {
		var full = stamp[1], parts = /^(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2})$/.exec(full);
		html += '<span class="ss-check-time" title="检测时间 ' + tableText(full) + '">' + tableText(parts ? parts[2] : full) + '</span>';
	}
	return {html: html, failed: failed, ok: ok};
}

function connectionReading(line) {
	return parseConnectionReading(line).html;
}

function get_ss_status_data() {
	if (checkss >= 10000) return;
	function next() {
		if (checkss >= 10000) return;
		if ((++udp_poll_tick % 2) === 1 || exitPending) refresh_udp_runtime();
		setTimeout(get_ss_status_data, 4000 + Math.floor(Math.random() * 4000));
	}
	function failed() {
		if (checkss < 10000) {
			setStatusPower(false);
			p2aState.fgFailed = false;
			p2aState.cnFailed = false;
			connectionStatus("读取失败，稍后重试", "warn");
			update_p2a_connectors();
			update_status_banner();
		}
	}
	$.ajax({ url: "/dbconf?p=ss_basic_enable", dataType: "script", cache: false, timeout: 6000,
		error: function() { failed(); next(); },
		success: function() {
			if (checkss >= 10000) return;
			var off = db_ss_basic_enable.ss_basic_enable !== "1";
			setStatusPower(off);
			if (off) {
				connectionStatus("代理已关闭");
				next();
				return;
			}
			$.ajax({ url: "/ss_status", dataType: "json", timeout: 6000, cache: false,
				success: function(lines) {
					if (checkss >= 10000) return;
					var fg = parseConnectionReading(lines && lines[0]);
					var cn = parseConnectionReading(lines && lines[1]);
					E("ss_state2").innerHTML = fg.html;
					E("ss_state3").innerHTML = cn.html;
					p2aState.fgFailed = fg.failed;
					p2aState.cnFailed = cn.failed;
					p2aState.fgPending = exitPending && !fg.failed;
					update_p2a_connectors();
					update_status_banner();
				}, error: failed, complete: next });
		}
	});
}

var currentSettingsTab = "show_btn1";
var settingsPanels = {
	show_btn1: "tablet_1", show_btn1_1: "ss_node_list_table_td", show_btn2: "tablet_2",
	show_btn3: "tablet_3", show_btn4: "tablet_4", show_btn5: "tablet_5", show_btn6: "tablet_6", show_btn7: "tablet_7"
};

function markSettingsTab(id) {
	currentSettingsTab = id;
	Object.keys(settingsPanels).forEach(function(key) {
		var tab = E(key), selected = key === id;
		$(tab)[selected ? "addClass" : "removeClass"]("active");
		tab.setAttribute("aria-selected", selected ? "true" : "false");
		tab.tabIndex = selected ? 0 : -1;
	});
}

function selectSettingsTab(id) {
	if (!settingsPanels[id]) return;
	if (id !== "show_btn7") cancelLogRead("panel");
	markSettingsTab(id);
	Object.keys(settingsPanels).forEach(function(key) {
		E(settingsPanels[key]).style.display = key === id ? "" : "none";
	});
	var nodes = id === "show_btn1_1";
	E("apply_button").style.display = nodes || id === "show_btn4" || id === "show_btn7" ? "none" : "";
	if (nodes) {
		E("ss_node_list_table_btn").style.display = "";
		refresh_table();
		return;
	}
	ss_node_info_return();
	switch (id) {
	case "show_btn1":
		verifyFields();
		break;
	case "show_btn3":
		var showBlacklist = E("ss_basic_mode").value !== "5";
		showhide("ss_wan_black_ip_tr", showBlacklist);
		showhide("ss_wan_black_domain_tr", showBlacklist);
		break;
	case "show_btn5":
		showDropdownClientList('setClientIP', 'ip', 'all', 'ClientList_Block', 'pull_arrow', 'online');
		refresh_acl_table();
		update_visibility();
		break;
	case "show_btn6":
		update_visibility();
		align_fastlookup_control();
		break;
	case "show_btn7":
		E("log_content").style.display = "";
		get_log();
		break;
	default:
		update_visibility();
	}
}

function toggle_func() {
	var keys = Object.keys(settingsPanels);
	keys.forEach(function(id, index) {
		var tab = E(id);
		$(tab).click(function() { selectSettingsTab(id); });
		tab.onkeydown = function(event) {
			var target;
			switch (event.keyCode) {
			case 37: target = (index + keys.length - 1) % keys.length; break;
			case 39: target = (index + 1) % keys.length; break;
			case 36: target = 0; break;
			case 35: target = keys.length - 1; break;
			default: return;
			}
			event.preventDefault();
			selectSettingsTab(keys[target]);
			E(keys[target]).focus();
		};
	});
	markSettingsTab("show_btn1");
}

function ss_node_info_return() {
	cancel_add_rule();
	E("ss_node_list_table_th").style.display = "none";
	E("ss_node_list_table_td").style.display = "none";
	E("ss_node_list_table_btn").style.display = "none";
}

var ssLogReads = {panel: 0, command: 0}, activeLogReads = {}, ssCommandRequest = "";
function cancelLogRead(source) {
	var job = activeLogReads[source];
	++ssLogReads[source];
	delete activeLogReads[source];
	if (!job) return;
	if (job.timer != null) clearTimeout(job.timer);
	if (job.xhr && typeof job.xhr.abort == "function") job.xhr.abort();
}

function updateLogText(area, text) {
	if (area.value === text) return;
	var top = area.scrollTop, left = area.scrollLeft, start = area.selectionStart, end = area.selectionEnd;
	var follow = !area.value || area.scrollHeight - top - area.clientHeight < 8;
	area.value = text;
	if (start != null && end > start && area.setSelectionRange) {
		area.setSelectionRange(start, end);
		follow = false;
	}
	area.scrollTop = follow ? area.scrollHeight : top;
	area.scrollLeft = left;
}

function parseApplyStream(output, id) {
	var lines = output.replace(/\r\n/g, "\n").split("\n");
	var start = lines.indexOf("SS_APPLY " + id);
	if (start < 0) return null;
	var body = lines.slice(start + 1);
	// Firmware may append its own terminator after the wrapper exits.
	while (body.length && (body[body.length-1] === "" || body[body.length-1] === "XU6J03M6")) body.pop();
	var end = /^SS_APPLY_END ([0-9]+-[0-9]+) ([0-9]+)$/.exec(body[body.length-1]);
	var status = null;
	if (end && end[1] === id) { body.pop(); status = Number(end[2]); }
	return {text: body.join("\n"), status: status};
}

function get_log() {
	startApplyLog("panel", null, E("ss_log_source").value === "firmware");
}
function get_realtime_log() {
	startApplyLog("command", null);
}
function startApplyLog(source, id, firmwareLog) {
	cancelLogRead(source);
	var seq = ssLogReads[source], command = source === "command", legacy = firmwareLog || (command && !id);
	var area = E(command ? "log_content3" : "log_content1");
	var info = E(command ? "ss_command_log_info" : "ss_log_info");
	var job = activeLogReads[source] = {timer: null, xhr: null, pendingPost: command && !legacy, postDoneAt: 0};
	var startedAt = Date.now(), deadline = startedAt + 300000, failures = 0, known = false, baseline = null;
	info.style.display = "";
	info.textContent = command ? "正在等待实时日志…" : firmwareLog ? "正在读取最近命令…" : "正在读取最近一次启停日志…";
	function current() { return seq === ssLogReads[source] && (command ?
		E("LoadingBar").style.visibility !== "hidden" : E("tablet_7").style.display !== "none"); }
	function finish(message, rc) {
		if (!current()) return;
		delete activeLogReads[source];
		info.textContent = message;
		if (!command) return;
		E("ok_button").style.display = "";
		E("ok_button1").value = "关闭";
		x = -1;
		if (rc === 0 && (typeof ssCommandPaused === "undefined" || !ssCommandPaused)) {
			x = 3;
			count_down_close(seq);
		}
		if (rc != null) refresh_udp_runtime();
	}
	function next(fn, ms) {
		if (!current()) return;
		if (Date.now() >= deadline) { finish("读取超时，可重新读取最近一次启停日志。"); return; }
		job.timer = setTimeout(fn, ms);
	}
	function error(retry) {
		if (!current()) return;
		if (job.pendingPost) next(retry, 1000);
		else if (++failures >= 3) finish("无法读取日志，请检查连接后重新读取。");
		else next(retry, 750);
	}
	function done(rc) {
		finish(rc === 0 ? "本次操作已完成。" : rc === 75 ? "本次操作已被后续请求取代。" : "操作失败（退出码 " + rc + "）。", rc);
	}
	function archive() {
		if (!current()) return;
		job.xhr = $.ajax({url: "/dbconf?p=koolss_log", dataType: "script", cache: false, timeout: 4000,
			success: function() {
				if (!current()) return;
				var raw = typeof db_koolss_log !== "undefined" && db_koolss_log.koolss_log_data;
				var record = /^([0-9]+-[0-9]+) (running|[0-9]+)(?: (missing|[01])(?: ([0-9]+):([A-Za-z0-9+/=]*))?)?$/.exec(raw || "");
				if (!record) {
					if (!command) {
						if (raw) { error(archive); return; }
						updateLogText(area, ""); finish("还没有网页启停记录，可切换到「最近命令」查看路由器最近输出。"); return;
					}
					next(stream, 200); return;
				}
				if (id && record[1] !== id) {
					if (known) { finish("已有更新的启停记录。"); return; }
					next(stream, 200); return;
				}
				id = record[1];
				known = true;
				if (record[2] === "running") { failures = 0; next(stream, 200); return; }
				if (record[3] === "missing") { finish("操作已结束（退出码 " + record[2] + "），路由器未能保存日志。"); return; }
				if (record[4] === undefined || Number(record[4]) !== record[5].length) { error(archive); return; }
				updateLogText(area, (record[3] === "1" ? "（仅保留最近的日志）\n" : "") + Base64.decode(record[5]));
				done(Number(record[2]));
			}, error: function() { error(archive); }});
	}
	function stream() {
		if (!current()) return;
		job.xhr = $.ajax({url: "/cmdRet_check.htm", dataType: "text", cache: false, timeout: 4000,
			success: function(output) {
				if (!current()) return;
				failures = 0;
				var norm = output.replace(/\r\n/g, "\n");
				if (legacy) {
					// 工具类命令（更新规则/核心/恢复配置等）绝不会打印 SS_APPLY 帧；
					// 若 /cmdRet_check.htm 仍残留上一次配置应用的日志，等待新命令覆写。
					if (command && !firmwareLog && /^SS_APPLY [0-9]+-[0-9]+$/m.test(norm) && Date.now() - startedAt < 8000) {
						info.textContent = "正在等待实时日志…";
						next(stream, 200);
						return;
					}
					var marker = /(?:(?:^|\n)XU6J03M6\s*)+$/.exec(norm);
					var body = marker ? norm.slice(0, marker.index) : norm;
					var toolEnd = /(?:^|\n)SS_TOOL_END ([0-9]+)\s*$/.exec(body);
					if (toolEnd) body = body.slice(0, toolEnd.index);
					updateLogText(area, body);
					if (marker) {
						if (toolEnd) done(Number(toolEnd[1]));
						else finish("本次操作已完成。", 0);
						return;
					}
					if (firmwareLog && !norm) { finish("当前命令日志为空。"); return; }
				} else {
					var read = parseApplyStream(output, id);
					if (!read) {
						if (job.pendingPost) {
							if (baseline === null) baseline = norm;
							next(archive, 200);
							return;
						}
						var otherFrame = /^SS_APPLY [0-9]+-[0-9]+$/m.test(norm);
						var fallbackReady = !known && !!norm && !otherFrame && (
							(baseline !== null && norm !== baseline) ||
							(baseline === null && job.postDoneAt > 0 && Date.now() - job.postDoneAt >= 4000)
						);
						if (fallbackReady) {
							var fallbackMarker = /(?:(?:^|\n)XU6J03M6\s*)+$/.exec(norm);
							updateLogText(area, fallbackMarker ? norm.slice(0, fallbackMarker.index) : norm);
							if (fallbackMarker) { finish("操作已结束（未捕获结构化日志标记）。", 0); return; }
							info.textContent = "正在实时输出日志…";
							next(stream, 200);
							return;
						}
						next(archive, 200);
						return;
					}
					known = true;
					updateLogText(area, read.text);
					if (read.status !== null) { done(read.status); return; }
				}
				info.textContent = command ? "正在实时输出日志…" : "正在读取最近命令…";
				next(stream, 200);
			}, error: function() { error(legacy ? stream : archive); }});
	}
	// Give the POST the first HTTP connection on old single-threaded firmware.
	if (command && !legacy) next(stream, 0);
	else if (legacy) stream();
	else archive();
}

function count_down_close(seq) {
	if (seq !== ssLogReads.command || x < 0 || E("LoadingBar").style.visibility == "hidden") return;
	if (x == 0) { hideSSLoadingBar(); return; }
	E("ok_button1").value = "自动关闭（" + x-- + "）";
	setTimeout(function() { count_down_close(seq); }, 1000);
}


function getACLConfigs() {
	var dict = {};
	acl_node_max = 0;
	for (var field in db_ss) {
		var match = /^ss_acl_ip_([1-9][0-9]*)$/.exec(field);
		if (match) {
			dict[match[1]] = true;
			acl_node_max = Math.max(acl_node_max, Number(match[1]));
		}
	}
	acl_confs = {};
	var p = "ss_acl";
	var params = ["ip", "port", "mode"];
	for (var field in dict) {
		var obj = {};
		if (typeof db_ss[p + "_name_" + field] == "undefined") {
			obj["name"] = db_ss[p + "_ip_" + field];
		} else {
			obj["name"] = db_ss[p + "_name_" + field];
		}
		for (var i = 0; i < params.length; i++) {
			var ofield = p + "_" + params[i] + "_" + field;
			if (typeof db_ss[ofield] == "undefined") {
				obj = null;
				break;
			}
			obj[params[i]] = db_ss[ofield];
		}
		if (obj != null) {
			obj["acl_node"] = field;
			acl_confs[field] = obj;
		}
	}
	return acl_confs;
}

function addTr() {
	if (E("ss_acl_add").disabled) return;
	getACLConfigs();
	var ip = $.trim(E("ss_acl_ip").value);
	if (!isValidHy2IPv4(ip)) {
		$("#ss_acl_status").text("请填写有效的主机 IPv4 地址。");
		E("ss_acl_ip").focus();
		return;
	}
	var acls = {};
	var p = "ss_acl";
	var newId = ++acl_node_max;
	var params = ["ip", "name", "port", "mode"];
	for (var i = 0; i < params.length; i++) {
		acls[p + "_" + params[i] + "_" + newId] = $('#' + p + "_" + params[i]).val();
	}
	acls[p + "_ip_" + newId] = ip;
	E("ss_acl_add").disabled = true;
	ssWriteAjax({
		url: '/applydb.cgi?p=ss_acl',
		contentType: "application/x-www-form-urlencoded",
		dataType: 'text',
		data: $.param(acls),
		error: function() {
			E("ss_acl_add").disabled = false;
			$("#ss_acl_status").text("添加失败。已保留输入，请重试。");
		},
		success: function(response) {
			cacheSavedNodeSettings(acls);
			E("ss_acl_add").disabled = false;
			$("#ss_acl_status").text("已添加规则，保存并应用后生效。");
			if (E("ss_acl_ip").value == ip && E("ss_acl_name").value == acls[p + "_name_" + newId]) {
				E("ss_acl_ip").value = E("ss_acl_name").value = "";
			}
			refresh_acl_table();
		}
	});
	aclid = 0;
}

function confirmRemoveAcl(button) {
	var id = button.id.split("_").pop();
	if (confirm("删除 " + db_ss["ss_acl_ip_" + id] + " 的这条访问规则？")) delTr(button);
}

function delTr(o) {
	var id = $(o).attr("id");
	var ids = id.split("_");
	var p = "ss_acl";
	id = ids[ids.length - 1];
	var acls = {};
	var params = ["ip", "name", "port", "mode"];
	for (var i = 0; i < params.length; i++) {
		acls[p + "_" + params[i] + "_" + id] = "";
	}
	ssWriteAjax({
		url: '/applydb.cgi?use_rm=1&p=ss_acl',
		error: function() { $("#ss_acl_status").text("删除失败，请重试。"); },
		contentType: "application/x-www-form-urlencoded",
		dataType: 'text',
		data: $.param(acls),
		success: function(response) {
			cacheSavedNodeSettings(acls);
			$("#ss_acl_status").text("已删除规则，保存并应用后生效。");
			refresh_acl_table();
		}
	});
}

var aclRenderedValues = {};
function refresh_acl_table() {
	var readEpoch = ssWriteEpoch;
	$.ajax({
		url: '/dbconf?p=ss',
		dataType: 'html',
		success: function(response) {
			if (readEpoch !== ssWriteEpoch || ssWriteBusy) return;
			var drafts = {};
			for (var key in aclRenderedValues) {
				var input = E(key);
				if (input && input.value !== aclRenderedValues[key]) drafts[key] = input.value;
			}
			$.globalEval(response);
			$("#ACL_table").find("tr:gt(1)").remove();
			$('#ACL_table tr:last').after(refresh_acl_html());
			aclRenderedValues = {};
			function fill(key, value) {
				var input = E(key);
				if (!input) return;
				input.value = value;
				aclRenderedValues[key] = input.value;
				if (drafts[key] !== undefined) input.value = drafts[key];
			}
			for (var id in acl_confs) {
				var node = acl_confs[id], modeKey = "ss_acl_mode_" + id;
				fill(modeKey, node.mode);
				fill("ss_acl_name_" + id, db_ss["ss_acl_name_" + id] || "");
				fill("ss_acl_port_" + id, node.port);
				var mode = E(modeKey).value, port = E("ss_acl_port_" + id);
				port.readOnly = mode == "0" || mode == "3";
				port.title = port.readOnly ? "此模式使用全部端口" : "";
				if (port.readOnly) port.value = "all";
			}
			var mainMode = E("ss_basic_mode").value, saved = db_ss.ss_acl_default_mode;
			fill("ss_acl_default_mode", saved == "0" || saved == mainMode ? saved : mainMode);
			fill("ss_acl_default_port", db_ss.ss_acl_default_port || "all");
			set_default_port();
		}
	});
}

function updateAclPort(mode, port, isSelect) {
	var fixed = mode == "0" || mode == "3";
	if (isSelect) port.disabled = fixed;
	else port.readOnly = fixed;
	port.title = fixed ? "此模式使用全部端口" : "";
	port.value = fixed ? "all" : mode == "1" ? "80,443" : mode == "6" ? "all" : "22,80,443";
}
function set_mode_1() {
	updateAclPort(E("ss_acl_mode").value, E("ss_acl_port"), true);
}
function set_mode_2(select) {
	var id = select.id.split("_").pop();
	updateAclPort(select.value, E("ss_acl_port_" + id), false);
}

function set_default_port() {
	if ($('#ss_acl_default_mode').val() == 3) {
		$("#ss_acl_default_port").val("all");
		E("ss_acl_default_port").readOnly = true;
		E("ss_acl_default_port").title = "不可更改，游戏模式下默认全端口";
	} else {
		E("ss_acl_default_port").readOnly = false;
		E("ss_acl_default_port").title = "";
	}
}

function refresh_acl_html() {
	acl_confs = getACLConfigs();
	var n = 0;
	for (var i in acl_confs) {
		n++;
	} //获取节点的数目
	var code = '';
	for (var field in acl_confs) {
		var ac = acl_confs[field];
		code = code + '<tr>';
		code = code + '<td>' + tableText(ac["ip"]) + '</td>';
		code = code + '<td>';
		code = code + '<input type="text" placeholder="' + ac["acl_node"] + '号机" id="ss_acl_name_' + ac["acl_node"] + '" name="ss_acl_name_' + ac["acl_node"] + '" class="input_option_2" maxlength="50" style="width:140px;" placeholder="" />';
		code = code + '</td>';
		code = code + '<td>';
		code = code + '<select id="ss_acl_mode_' + ac["acl_node"] + '" name="ss_acl_mode_' + ac["acl_node"] + '" style="width:160px;margin:0px 0px 0px 2px;" class="input_option_2" onchange="set_mode_2(this);">';
		if ($("#ss_basic_mode").val() == 6) {
			code = code + '<option value="0">不通过代理</option>';
			code = code + '<option value="6">回国模式</option>';
		} else {
			code = code + '<option value="0">不通过代理</option>';
			code = code + '<option value="1">gfwlist模式</option>';
			code = code + '<option value="2">大陆白名单模式</option>';
			if (is_ss_node()) code = code + '<option value="3">游戏模式</option>';
			code = code + '<option value="5">全局代理模式</option>';
			code = code + '<option value="6">回国模式</option>';
		}
		code = code + '</select>'
		code = code + '</td>';
		code = code + '<td>';
		if (ac["mode"] == 3) {
			code = code + '<input type="text" id="ss_acl_port_' + ac["acl_node"] + '" name="ss_acl_port_' + ac["acl_node"] + '" class="input_option_2 ss-acl-port" maxlength="50" style="width:100%;margin:0;box-sizing:border-box;" title="不可更改，游戏模式下默认全端口" readonly = "readonly" />';
		} else if (ac["mode"] == 0) {
			code = code + '<input type="text" id="ss_acl_port_' + ac["acl_node"] + '" name="ss_acl_port_' + ac["acl_node"] + '" class="input_option_2 ss-acl-port" maxlength="50" style="width:100%;margin:0;box-sizing:border-box;" title="不可更改，不通过SS下默认全端口" readonly = "readonly" />';
		} else {
			code = code + '<input type="text" id="ss_acl_port_' + ac["acl_node"] + '" name="ss_acl_port_' + ac["acl_node"] + '" class="input_option_2 ss-acl-port" maxlength="50" style="width:100%;margin:0;box-sizing:border-box;" placeholder="" />';
		}
		code = code + '</td>';
		code = code + '<td>';
		code += '<button id="acl_node_' + ac["acl_node"] + '" class="button_gen ss-row-action ss-danger" type="button" aria-label="删除此条访问规则" title="删除此条访问规则" onclick="confirmRemoveAcl(this)">删除</button>';
		code = code + '</td>';
		code = code + '</tr>';
	}
	code = code + '<tr>';
	if (n == 0) {
		code = code + '<td>所有主机</td>';
	} else {
		code = code + '<td>其它主机</td>';
	}
	code = code + '<td>默认规则</td>';
	ssmode = E("ss_basic_mode").value;
	if (n == 0) {
		if (ssmode == 0) {
			code = code + '<td>SS关闭</td>';
		} else if (ssmode == 1) {
			code = code + '<td>gfwlist模式</td>';
		} else if (ssmode == 2) {
			code = code + '<td>大陆白名单模式</td>';
		} else if (ssmode == 3) {
			code = code + '<td>游戏模式</td>';
		} else if (ssmode == 5) {
			code = code + '<td>全局模式</td>';
		} else if (ssmode == 6) {
			code = code + '<td>回国模式</td>';
		}
	} else {
		code = code + '<td>';
		code = code + '<select id="ss_acl_default_mode" name="ss_acl_default_mode" style="width:160px;margin:0px 0px 0px 2px;" class="input_option_2" onchange="set_default_port();">';
		if (ssmode == 0) {
			code += '<option value="0">不通过代理</option>';
		} else if (ssmode == 1) {
			code = code + '<option value="0">不通过代理</option>';
			code = code + '<option value="1" selected>gfwlist模式</option>';
		} else if (ssmode == 2) {
			code = code + '<option value="0">不通过代理</option>';
			code = code + '<option value="2" selected>大陆白名单模式</option>';
		} else if (ssmode == 3) {
			code = code + '<option value="0">不通过代理</option>';
			code = code + '<option value="3" selected>游戏模式</option>';
		} else if (ssmode == 5) {
			code = code + '<option value="0">不通过代理</option>';
			code = code + '<option value="5" selected>全局代理模式</option>';
		} else if (ssmode == 6) {
			code = code + '<option value="0">不通过代理</option>';
			code = code + '<option value="6" selected>回国模式</option>';
		}
		code = code + '</select>';
		code = code + '</td>';
	}
	code = code + '<td>';
	code = code + '<input type="text" id="ss_acl_default_port" name="ss_acl_default_port" class="input_option_2 ss-acl-port" maxlength="50" style="width:100%;margin:0;box-sizing:border-box;" placeholder="" />';
	code = code + '</td>';
	code = code + '<td>';
	code = code + '</td>';
	code = code + '</tr>';
	return code;

}

function setClientIP(ip, name, mac) {
	E("ss_acl_ip").value = ip;
	E("ss_acl_name").value = name;
	hideClients_Block();
}

function pullLANIPList(obj) {
	var element = E('ClientList_Block');
	var isMenuopen = element.offsetWidth > 0 || element.offsetHeight > 0;
	if (isMenuopen == 0) {
		// 箭头由 CSS 画（#pull_arrow::before），开合只切 class，不再换固件的红色 GIF
		obj.className = "ss-acl-ip-trigger is-open";
		obj.setAttribute("aria-expanded", "true");
		element.style.display = 'block';
	} else{
		hideClients_Block();
	}
}

function hideClients_Block() {
	E("pull_arrow").className = "ss-acl-ip-trigger";
	E("pull_arrow").setAttribute("aria-expanded", "false");
	E('ClientList_Block').style.display = 'none';
	validator.validIPForm(document.form.ss_acl_ip, 0);
}

var diagnosticRead = 0, diagnosticTimer;

function close_proc_status() {
	diagnosticRead++;
	clearTimeout(diagnosticTimer);
	E("detail_status").style.display = "none";
	E("ss_diag_overlay").style.display = "none";
	E("ss_diag_open").focus();
}

function get_proc_status() {
	var seq = ++diagnosticRead, deadline = Date.now() + 55000, sawReport = false;
	var token = Date.now() + "-" + Math.floor(Math.random() * 1000000000);
	var header = "\nSS_DIAG " + token + "\n", end = "\nSS_DIAG_END " + token + "\n", failure = "\nSS_DIAG_ERROR " + token + "\n";
	var dialog = E("detail_status"), output = E("proc_status"), info = E("ss_diag_info");
	clearTimeout(diagnosticTimer);
	E("ss_diag_overlay").style.display = "";
	if (dialog.style.display === "none") {
		dialog.style.display = "block";
		E("ss_diag_close").focus();
	}
	E("ss_diag_refresh").disabled = true;
	info.textContent = "正在提交检测请求…";
	output.placeholder = "正在等待路由器返回进程与路由信息…";
	output.value = "";
	function finish(message) {
		if (seq !== diagnosticRead) return;
		info.textContent = message;
		if (!output.value) output.placeholder = message;
		E("ss_diag_refresh").disabled = false;
	}
	function again() {
		if (seq !== diagnosticRead) return;
		if (Date.now() >= deadline) finish(sawReport ? "报告未读完，可重新检测。" : "未收到本次诊断输出，可重新检测。");
		else diagnosticTimer = setTimeout(read, 850);
	}
	function read() {
		if (seq !== diagnosticRead) return;
		$.ajax({ url: "/cmdRet_check.htm", dataType: "text", cache: false, timeout: 3500,
			success: function(report) {
				if (seq !== diagnosticRead) return;
				report = "\n" + report.replace(/\r\n/g, "\n") + "\n";
				var start = report.indexOf(header);
				if (start === -1) { again(); return; }
				sawReport = true;
				report = report.slice(start + header.length);
				var completed = report.indexOf(end), failed = report.indexOf(failure);
				var body = completed >= 0 ? report.slice(0, completed) : failed >= 0 ? report.slice(0, failed) : report.trim();
				if (body !== output.value) output.value = body;
				info.textContent = "正在收集进程与路由信息…";
				if (failed >= 0) finish("检测失败，请查看输出后重试。");
				else if (completed >= 0) finish("检测完成");
				else again();
			}, error: again });
	}
	dialog.onkeydown = function(event) {
		if (event.keyCode === 27) { event.preventDefault(); close_proc_status(); }
		if (event.keyCode !== 9) return;
		var first = E("ss_diag_close"), last = E("ss_diag_refresh").disabled ? output : E("ss_diag_refresh");
		if (event.shiftKey && document.activeElement === first) { event.preventDefault(); last.focus(); }
		else if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first.focus(); }
	};
	$.ajax({ type: "POST", url: "/applydb.cgi?p=ss", dataType: "text", timeout: 30000,
		data: $.param({current_page: "Main_Ss_Content.asp", action_mode: " Refresh ",
			SystemCmd: "ss_proc_status.sh", ss_runtime_diag_request: token}),
		success: function() {
			if (seq !== diagnosticRead) return;
			info.textContent = "等待读取本次报告…";
			read();
		}, error: function() { finish("检测请求失败，可以重试。"); } });
}

function ss_binary_update(binary_update) {
	var core = {2: "Xray", 3: "NaiveProxy", 4: "Hysteria2"}[binary_update];
	if (!core) return;
	require(['/res/layer/layer.js'], function(layer) {
		layer.confirm("更新 " + core + " 核心时，已运行的代理会短暂中断。", {
			title: "更新代理核心", btn: ["检查并更新", "取消"]
		}, function(index) {
			layer.close(index);
			db_ss.ss_basic_action = "15";
			checkss = 10001;
			push_data({SystemCmd: "ss_v2ray_xray.sh", ss_binary_update: binary_update,
				action_mode: " Refresh ", current_page: "Main_Ss_Content.asp"}, undefined, "更新 " + core + " 核心");
		});
	});
}

function status_onchange(){
    var __ss_reboot_check="";
    var ___ss_basic_inter_pre="";
    __ss_reboot_check=E("ss_reboot_check").value;
    ___ss_basic_inter_pre=E("ss_basic_inter_pre").value;
    //alert(__ss_reboot_check)
    if (__ss_reboot_check == "0") {
        E('_ss_basic_day_pre').style.display="none";
        E('_ss_basic_week_pre').style.display="none";
        E('_ss_basic_time_pre').style.display="none";
        E('_ss_basic_inter_pre').style.display="none";
        E('_ss_basic_custom_pre').style.display="none";
        E('_ss_basic_send_text').style.display="none";
    } else if(__ss_reboot_check == "1"){
        E('_ss_basic_week_pre').style.display="none";
        E('_ss_basic_day_pre').style.display="none";
        E('_ss_basic_time_pre').style.display="inline";
        E('_ss_basic_inter_pre').style.display="none";
        E('_ss_basic_custom_pre').style.display="none";
        E('_ss_basic_send_text').style.display="inline";
        E('ss_basic_time_hour').style.display="inline";
    } else if(__ss_reboot_check == "2"){
        E('_ss_basic_week_pre').style.display="inline";
        E('_ss_basic_day_pre').style.display="none";
        E('_ss_basic_time_pre').style.display="inline";
        E('_ss_basic_inter_pre').style.display="none";
        E('_ss_basic_custom_pre').style.display="none";
        E('ss_basic_time_hour').style.display="inline";
        E('_ss_basic_send_text').style.display="inline";
    } else if(__ss_reboot_check == "3"){
        E('_ss_basic_week_pre').style.display="none";
        E('_ss_basic_day_pre').style.display="inline";
        E('_ss_basic_time_pre').style.display="inline";
        E('_ss_basic_inter_pre').style.display="none";
        E('_ss_basic_custom_pre').style.display="none";
        E('ss_basic_time_hour').style.display="inline";
        E('_ss_basic_send_text').style.display="inline";
    } else if(__ss_reboot_check == "4"){
        E('_ss_basic_week_pre').style.display="none";
        E('_ss_basic_day_pre').style.display="none";
        E('_ss_basic_time_pre').style.display="none";
        E('_ss_basic_inter_pre').style.display="inline";
        E('_ss_basic_custom_pre').style.display="none";
        E('_ss_basic_send_text').style.display="inline";
        if (___ss_basic_inter_pre == "1") {
            E('ss_basic_inter_min').style.display="inline";
            E('ss_basic_inter_hour').style.display="none";
            E('ss_basic_inter_day').style.display="none";
            E('_ss_basic_time_pre').style.display="none";
            E('_ss_basic_inter_pre').style.display="inline";
            E('_ss_basic_send_text').style.display="inline";
        } else if(___ss_basic_inter_pre == "2"){
            E('ss_basic_inter_min').style.display="none";
            E('ss_basic_inter_hour').style.display="inline";
            E('ss_basic_inter_day').style.display="none";
            E('_ss_basic_time_pre').style.display="none";
            E('_ss_basic_inter_pre').style.display="inline";
            E('_ss_basic_send_text').style.display="inline";
        } else if(___ss_basic_inter_pre == "3"){
            E('ss_basic_inter_min').style.display="none";
            E('ss_basic_inter_hour').style.display="none";
            E('ss_basic_inter_day').style.display="inline";
            E('_ss_basic_time_pre').style.display="inline";
            E('_ss_basic_inter_pre').style.display="inline";
            E('_ss_basic_send_text').style.display="inline";
            E('ss_basic_time_hour').style.display="inline";
        }
    } else if(__ss_reboot_check == "5"){
        E('_ss_basic_week_pre').style.display="none";
        E('_ss_basic_day_pre').style.display="none";
        E('_ss_basic_time_pre').style.display="inline";
        E('_ss_basic_inter_pre').style.display="none";
        E('_ss_basic_custom_pre').style.display="inline";
        E('_ss_basic_send_text').style.display="inline";
        E('ss_basic_time_hour').style.display="none";
    }
}
function inter_pre_onchange(){
    var __ss_basic_inter_pre="";
    __ss_basic_inter_pre=E("ss_basic_inter_pre").value;
    if (__ss_basic_inter_pre == "1") {
        E('ss_basic_inter_min').style.display="inline";
        E('ss_basic_inter_hour').style.display="none";
        E('ss_basic_inter_day').style.display="none";
        E('_ss_basic_time_pre').style.display="none";
        E('_ss_basic_inter_pre').style.display="inline";
        E('_ss_basic_send_text').style.display="inline";
    } else if(__ss_basic_inter_pre == "2"){
        E('ss_basic_inter_min').style.display="none";
        E('ss_basic_inter_hour').style.display="inline";
        E('ss_basic_inter_day').style.display="none";
        E('_ss_basic_time_pre').style.display="none";
        E('_ss_basic_inter_pre').style.display="inline";
        E('_ss_basic_send_text').style.display="inline";
    } else if(__ss_basic_inter_pre == "3"){
        E('ss_basic_inter_min').style.display="none";
        E('ss_basic_inter_hour').style.display="none";
        E('ss_basic_inter_day').style.display="inline";
        E('_ss_basic_time_pre').style.display="inline";
        E('_ss_basic_inter_pre').style.display="inline";
        E('_ss_basic_send_text').style.display="inline";
    }
}

function set_cron(action) {
	if (action == 1 && !validRestartHours()) return false;
	var dbus = {};
	dbus["SystemCmd"] = "ss_reboot_job.sh";
	dbus["action_mode"] = " Refresh ";
	dbus["current_page"] = "Main_Ss_Content.asp";
	dbus["ss_basic_reboot_action"] = action;
	if(action == 1){
		//设定定时重启
		db_ss["ss_basic_action"] = "16";
		var cron_params1 = ["ss_reboot_check", "ss_basic_week", "ss_basic_day", "ss_basic_inter_min", "ss_basic_inter_hour", "ss_basic_inter_day", "ss_basic_inter_pre", "ss_basic_custom", "ss_basic_time_hour", "ss_basic_time_min"]; //for ss
		for (var i = 0; i < cron_params1.length; i++) {
			dbus[cron_params1[i]] = E(cron_params1[i]).value;
		}
		
		if (!E("ss_basic_custom").value) {
			dbus["ss_basic_custom"] = "";
		} else {
			dbus["ss_basic_custom"] = Base64.encode(E("ss_basic_custom").value);
		}
	}else if(action == 2){
		//设定触发重启
		db_ss["ss_basic_action"] = "17";
		var cron_params2 = ["ss_basic_tri_reboot_time", "ss_basic_tri_reboot_policy"]; //for ss
		for (var i = 0; i < cron_params2.length; i++) {
			dbus[cron_params2[i]] = E(cron_params2[i]).value;
		}
	}
	var button = action == 1 ? "ss_schedule_save" : "ss_trigger_save";
	submitToolAction(button, button + "_info", [button], action == 1 ? "16" : "17", dbus,
		action == 1 ? "设置定时重启" : "设置触发重启");
}

</script>
</head>
<body class="ss-plugin-page" onload="init();">
<div id="TopBanner"></div>
<div id="Loading" class="popup_bg"></div>
<div id="LoadingBar" class="ss-command-overlay" role="dialog" aria-modal="true" aria-hidden="true" aria-labelledby="loading_block3" onkeydown="ssCommandKeys(event)">
	<section id="loadingBarBlock">
		<h2 id="loading_block3">运行日志</h2>
		<span id="ss_command_log_info" role="status"></span>
		<textarea id="log_content3" aria-label="运行日志" wrap="soft" readonly="readonly" cols="50" rows="12" onfocus="pauseCommandCountdown()" onclick="pauseCommandCountdown()"></textarea>
		<div id="ok_button"><input id="ok_button1" class="ss_btn" type="button" onclick="hideSSLoadingBar()" value="关闭"></div>
	</section>
</div>
<iframe name="hidden_frame" id="hidden_frame" src="" width="0" height="0" frameborder="0"></iframe>
<form method="post" id="ss_backup_upload" enctype="multipart/form-data" action="/ssupload.cgi?a=/tmp/ss_conf_backup.txt" target="hidden_frame"></form>
<form method="post" name="form" action="/applydb.cgi?p=ss" target="hidden_frame">
<input type="hidden" name="current_page" value="Main_Ss_Content.asp"/>
<input type="hidden" name="next_page" value="Main_Ss_Content.asp"/>
<input type="hidden" name="group_id" value=""/>
<input type="hidden" name="modified" value="0"/>
<input type="hidden" name="action_mode" value=""/>
<input type="hidden" name="action_script" value=""/>
<input type="hidden" name="action_wait" value="6"/>
<input type="hidden" name="first_time" value=""/>
<input type="hidden" id="vpnc_type" name="vpnc_type" value="">
<input type="hidden" name="preferred_lang" id="preferred_lang" value="<% nvram_get("preferred_lang"); %>"/>
<input type="hidden" name="SystemCmd" value=""/>
<input type="hidden" name="firmver" value="<% nvram_get("firmver"); %>"/>
<table class="content" align="center" cellpadding="0" cellspacing="0">
	<tr>
		<td width="17">&nbsp;</td>
		<!--=====Beginning of Main Menu=====-->
		<td valign="top" width="202">
			<div id="mainMenu"></div>
			<div id="subMenu"></div>
		</td>
		<td valign="top">
			<div id="tabMenu" class="submenuBlock"></div>
			<!--=====Beginning of Main Content=====-->
			<table width="98%" border="0" align="left" cellpadding="0" cellspacing="0" id="table_for_all" style="display: block;">
				<tr>
					<td align="left" valign="top">
						<div>
							<table width="760px" border="0" cellpadding="5" cellspacing="0" bordercolor="#6b8fa3" class="FormTitle" id="FormTitle">
								<tr>
									<td bgcolor="#4D595D" colspan="3" valign="top">
										<div class="ss-page-header" id="head_illustrate">
											<h1>Shadowsocks</h1>
											<div class="ss-header-actions">
												<button type="button" class="button_gen" onclick="pop_help()">插件帮助</button>
												<a id="return_btn" href="/Main_Soft_center.asp" aria-label="返回软件中心" title="返回软件中心"><img src="/images/backprev.png" width="40" height="40" alt=""></a>
											</div>
										</div>
										<div id="cmdDesc"></div>
										<div id="ss_diag_overlay" aria-hidden="true" style="display:none"></div>
										<div id="detail_status" class="content_status" role="dialog" aria-modal="true" aria-labelledby="ss_diag_title" style="display:none">
											<div class="ss-dialog-heading"><h2 id="ss_diag_title">进程与路由状态</h2><button id="ss_diag_close" type="button" class="button_gen" onclick="close_proc_status()">关闭</button></div>
											<label class="ss-visually-hidden" for="proc_status">诊断输出</label>
											<textarea id="proc_status" readonly wrap="off" spellcheck="false"></textarea>
											<div class="ss-dialog-actions"><span role="status" id="ss_diag_info"></span><button type="button" class="button_gen" id="ss_diag_refresh" onclick="get_proc_status()">重新检测</button></div>
										</div>
										<div id="ss_status_shell">
											<div id="ss_switch_show">
												<div class="ss-p2a-head">
													<span class="ss-p2a-title" id="ss_runtime_title">服务状态</span>
													<div class="ss-p2a-head-actions">
														<a class="button_gen ss-head-btn" href="https://ip111.cn/" target="_blank" rel="noopener noreferrer" title="在新窗口打开 ip111.cn">分流检测 ↗</a>
														<button id="ss_diag_open" type="button" class="button_gen ss-head-btn" aria-haspopup="dialog" onclick="get_proc_status()">详细状态</button>
													</div>
												</div>
												<div class="ss-ctrl-bar">
													<a id="ss_switch" class="hintstyle ss-ctrl-label" href="javascript:void(0);" onclick="openssHint(10)">代理开关</a>
													<label class="ss-service-switch" title="开启后需保存应用，关闭会立即生效"><input id="ss_basic_enable" class="switch ss-visually-hidden" type="checkbox" aria-label="启用 Shadowsocks"><span class="ss-switch-track" aria-hidden="true"></span><span class="ss-switch-text" aria-hidden="true"></span></label>
													<span class="ss-vsep" aria-hidden="true"></span>
													<span id="ss_local_version_label" class="ss-ver">v<% dbus_get_def("ss_basic_version_local", "未知"); %></span>
													<button id="ss_check_update" type="button" class="button_gen ss-ctrl-btn" onclick="checkSsPackageUpdate()">检查更新</button>
													<span id="ss_update_feedback" role="status"></span>
													<button id="ss_apply_plugin_update" type="button" class="ss_btn ss-ctrl-btn-xs" style="display:none" onclick="applySsPackageUpdate()">在线更新</button>
													<a id="ss_update_download" class="button_gen ss-ctrl-btn-xs" style="display:none" target="_blank" rel="noopener noreferrer">离线包 ↗</a>
												</div>
											</div>
											<section id="ss_status1" aria-labelledby="ss_runtime_title">
												<div id="ss_status_banner" class="ss-banner" role="status" style="display:none"></div>
												<div id="ss_status_off" class="ss-off-bar" style="display:none">
													<span class="ss-dot-status st-idle">代理已关闭 · 局域网按常规网络直连</span>
													<span>开启上方开关并点击底部「保存&amp;应用」启动</span>
												</div>
												<div id="ss_p2a_body" class="ss-p2a-body">
													<div class="ss-p2a-grid">
														<div class="ss-mcard" id="ss_card_core">
															<div class="ss-mcard-head">
																<span class="ss-mcard-k">代理核心</span>
																<span id="ss_core_status" class="ss-dot-status st-idle">等待读取</span>
															</div>
															<div class="ss-mid-block">
																<div class="ss-hero">
																	<span id="ss_core_name" class="ss-hero-val">—</span>
																	<span id="ss_core_ver" class="ss-core-ver"></span>
																</div>
																<div class="ss-up-line">
																	<span>已运行</span>
																	<span id="ss_core_uptime" class="ss-up-val">—</span>
																</div>
															</div>
															<div class="ss-traffic-band" title="自本次节点启动以来的代理隧道累计流量（含协议开销）">
																<div class="ss-traffic-row">
																	<span class="ss-traffic-k"><span class="ss-traffic-arr">↑</span>上传</span>
																	<span id="ss_core_tx" class="ss-traffic-v">—</span>
																</div>
																<div class="ss-traffic-row">
																	<span class="ss-traffic-k"><span class="ss-traffic-arr">↓</span>下载</span>
																	<span id="ss_core_rx" class="ss-traffic-v">—</span>
																</div>
															</div>
															<div class="ss-core-foot">
																<span id="ss_core_mem" class="ss-dot-status st-idle ss-mem-readout">—</span>
																<div id="ss_core_alerts" class="ss-core-alerts" style="display:none"></div>
															</div>
														</div>
														<div class="ss-p2a-conn" aria-hidden="true">
															<svg viewBox="0 0 20 128" preserveAspectRatio="none" fill="none">
																<line id="ss_conn_1_line" x1="0" y1="64" x2="18" y2="64" stroke="rgba(158,176,184,.42)" stroke-width="1.25"/>
																<circle id="ss_conn_1_dot" cx="18" cy="64" r="2" fill="rgba(158,176,184,.42)"/>
															</svg>
														</div>
														<div class="ss-mcard" id="ss_state5_row">
															<div class="ss-mcard-head">
																<a class="hintstyle ss-mcard-k" href="javascript:void(0);" onclick="openssHint(106)">分流与 DNS</a>
																<span id="ss_dns_status" class="ss-dot-status st-idle">等待读取</span>
															</div>
															<div class="ss-mid-block">
																<div id="ss_active_node_name" class="ss-node-bold">—</div>
																<div id="mode_state" class="ss-mode-line"></div>
															</div>
															<div id="ss_state5" class="ss-dns-stack">等待读取</div>
														</div>
														<div class="ss-p2a-conn" aria-hidden="true">
															<svg viewBox="0 0 22 128" preserveAspectRatio="none" fill="none">
																<path id="ss_conn_fg_path" d="M0 64 C11 64, 9 37, 20 37" stroke="rgba(102,184,224,.62)" stroke-width="1.25"/>
																<path d="M0 64 C11 64, 9 104, 20 104" stroke="rgba(106,196,204,.55)" stroke-width="1.25"/>
																<circle id="ss_conn_fg_dot" cx="20" cy="37" r="2" fill="rgba(102,184,224,.62)"/>
																<circle cx="20" cy="104" r="2" fill="rgba(106,196,204,.55)"/>
															</svg>
														</div>
														<div class="ss-p2a-exits">
															<div class="ss-mcard ss-exit-card-fg" id="ss_card_fg">
																<div class="ss-mcard-head">
																	<a class="hintstyle ss-exit-badge" href="javascript:void(0);" onclick="openssHint(0)"><span id="ss_fg_pip" class="ss-exit-pip pip-fg"></span>国外代理</a>
																	<span id="ss_state2" class="ss-exit-reading"><span class="ss-dot-status st-idle">等待读取</span></span>
																</div>
																<div class="ss-hero">
																	<span id="ss_exit_foreign" class="ss-exit-ip ss-hero-val ss-hero-idle" data-state="pending" onclick="copyExitIp(this)">检测中…</span>
																</div>
																<div class="ss-foot-row" id="ss_state4_row">
																	<div id="ss_state4" class="ss-fg-pills">等待读取</div>
																</div>
															</div>
															<div class="ss-mcard ss-exit-card-cn" id="ss_card_cn">
																<div class="ss-mcard-head">
																	<a class="hintstyle ss-exit-badge" href="javascript:void(0);" onclick="openssHint(0)"><span class="ss-exit-pip pip-cn"></span>国内直连</a>
																	<span id="ss_state3" class="ss-exit-reading"><span class="ss-dot-status st-idle">等待读取</span></span>
																</div>
																<div class="ss-hero">
																	<span id="ss_exit_domestic" class="ss-exit-ip ss-hero-val ss-hero-idle" data-state="pending" onclick="copyExitIp(this)">检测中…</span>
																</div>
															</div>
														</div>
													</div>
												</div>
											</section>
										</div>
										<div id="tablets" role="tablist" aria-label="插件设置">
											<button type="button" role="tab" id="show_btn1" class="show-btn1" aria-controls="tablet_1">账号设置</button>
											<button type="button" role="tab" id="show_btn1_1" class="show-btn1_1" aria-controls="ss_node_list_table_td">节点管理</button>
											<button type="button" role="tab" id="show_btn2" class="show-btn2" aria-controls="tablet_2">全局设定</button>
											<button type="button" role="tab" id="show_btn3" class="show-btn3" aria-controls="tablet_3">黑白名单</button>
											<button type="button" role="tab" id="show_btn4" class="show-btn4" aria-controls="tablet_4">更新管理</button>
											<button type="button" role="tab" id="show_btn5" class="show-btn5" aria-controls="tablet_5">访问控制</button>
											<button type="button" role="tab" id="show_btn6" class="show-btn6" aria-controls="tablet_6">附加功能</button>
											<button type="button" role="tab" id="show_btn7" class="show-btn7" aria-controls="tablet_7">查看日志</button>
										</div>
										<div id="vpnc_settings" role="dialog" aria-label="节点配置" onkeydown="if (event.keyCode == 27) cancel_add_rule();" class="contentM_qis" style="box-shadow: 3px 3px 10px #000;margin-top: 50px;">
											<fieldset id="ss_node_editor_fields">
											<table class="QISform_wireless" border=0 align="center" cellpadding="5" cellspacing="0">
												<tr style="height:32px;">
													<td>		
														<table width="100%" border="0" align="left" cellpadding="0" cellspacing="0" class="vpnClientTitle">
															<tr>
													<td width="33%" align="center" role="button" tabindex="0" onkeydown="if (event.keyCode == 13 || event.keyCode == 32) { this.click(); return false; }" id="ssTitle" onclick="tabclickhandler(0);">添加SS配置</td>
													<td width="33%" align="center" role="button" tabindex="0" onkeydown="if (event.keyCode == 13 || event.keyCode == 32) { this.click(); return false; }" id="v2rayTitle" onclick="tabclickhandler(3);">添加V2Ray配置</td>
													<td width="34%" align="center" role="button" tabindex="0" onkeydown="if (event.keyCode == 13 || event.keyCode == 32) { this.click(); return false; }" id="trojanTitle" onclick="tabclickhandler(4);">添加Trojan配置</td>
											<!-- 旧协议入口已移除：以下仅在编辑存量节点时由 show_ss_config 显示 -->
											<td width="34%" align="center" id="ssrTitle" style="display:none;">SSR配置</td>
											<td width="34%" align="center" id="naiveTitle" style="display:none;">Naive配置</td>
															</tr>
														</table>
													</td>
												</tr>
												<tr>
													<td>
														<!-- vpnc_pptp/l2tp start  -->
														<div>
														<table width="100%" border="1" align="center" cellpadding="4" cellspacing="0" class="FormTable">
															<tr id="ss_uri_import_tr" style="display: none;">
																<th width="35%"><label for="ss_uri_import_input">链接导入（单条）</label></th>
																<td>
																	<div class="ss-uri-import-bar">
																		<textarea id="ss_uri_import_input" rows="2" class="input_ss_table ss-uri-import-input" placeholder="粘贴单条 vless:// 或 hy2:// / hysteria2:// 节点链接" autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false" onkeydown="if (event.keyCode == 13 && !event.shiftKey) { event.preventDefault(); ssUriImportFromInput(); }"></textarea>
																		<div class="ss-uri-import-actions">
																			<button type="button" id="ss_uri_import_btn" class="button_gen" onclick="ssUriImportFromInput();">解析导入</button>
																			<button type="button" id="ss_uri_import_clear" class="button_gen" onclick="ssUriClearImport();">清空</button>
																		</div>
																	</div>
																	<div id="ss_uri_import_feedback" class="ss-uri-import-feedback" aria-live="polite"></div>
																</td>
															</tr>
															<tr id="ss_node_table_mode_tr">
																<th>使用模式</th>
																<td>
																	<select id="ss_node_table_mode" name="ss_node_table_mode" class="input_option" style="width:350px;margin:0px 0px 0px 2px;" onchange="verifyFields(this, 1);">
																		<option value="1">【1】 gfwlist模式</option>
																		<option value="2">【2】 大陆白名单模式</option>
																		<option value="3">【3】 游戏模式</option>
																		<option value="5">【4】 全局代理模式</option>
																		<option value="6">【5】 回国模式</option>
																	</select>
																</td>
															</tr>
															<tr id="v2ray_use_json_tr" style="display: none;">
																<th width="35%">
																	使用 JSON 配置<a class="hintstyle ss-hint-tag" href="javascript:void(0);" onclick="openssHint(27)">说明</a>
																</th>
																<td>
																	<input type="checkbox" id="ss_node_table_v2ray_use_json" name="ss_node_table_v2ray_use_json" onclick="verifyFields(this, 1);" >
																</td>
															</tr>
															<tr id="ss_name_support_tr" style="display: none;">
																<th>节点别名</th>
																<td>
																  	<input type="text" maxlength="64" id="ss_node_table_name" name="ss_node_table_name" value="" class="input_ss_table" style="width:342px;float:left;" autocorrect="off" autocapitalize="off"/>
																</td>
															</tr>
															<tr id="naive_protocol_tr" style="display: none;">
																<th width="35%">NaiveProxy 协议</th>
																<td>
																	<select id="ss_node_table_naive_protocol" name="ss_node_table_naive_protocol" style="width:350px;margin:0px 0px 0px 2px;" class="input_option" >
																		<option value="https">https</option>
																		<option value="quic">quic</option>
																	</select>
																</td>
															</tr>
															<tr id="v2ray_protocol_tr" style="display: none;">
																<th width="35%">协议protocol（vmess/vless）</th>
																<td>
																	<!-- <input type="text" name="ss_node_table_v2ray_protocol" id="ss_node_table_v2ray_protocol"  class="input_ss_table" style="width:342px;" maxlength="300" value=""/> -->
																	<select id="ss_node_table_v2ray_protocol" name="ss_node_table_v2ray_protocol" style="width:350px;margin:0px 0px 0px 2px;" class="input_option" onchange="protocol_change_off(this.value);">
																		<option value="vmess">vmess</option>
																		<option value="vless">vless</option>														
																	</select>
																</td>
															</tr>
															<tr id="trojan_binary_tr" style="display: none;">
																<th width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(108)">协议（Trojan/Trojan-Go/Hysteria2/AnyTLS）</a></th>
																<td>
																	<select id="ss_node_table_trojan_binary" name="ss_node_table_trojan_binary" style="width:350px;margin:0px 0px 0px 2px;" class="input_ss_table" onchange="trojan_change_off(this.value);">
																		<option value="Trojan" >Trojan</option>
																		<option value="Trojan-Go">Trojan-Go</option>
																		<option value="Hysteria2">Hysteria2</option>
																		<option value="AnyTLS">AnyTLS</option>
																	</select>
																</td>
															</tr>
															<tr id="ss_server_support_tr" style="display: none;">
																<th>服务器地址</th>
																<td>
																	<input type="text" maxlength="253" id="ss_node_table_server" name="ss_node_table_server" value="" class="input_ss_table" style="width:342px;float:left;" autocorrect="off" autocapitalize="off"/>
																</td>
															</tr>
															<tr id="ss_port_support_tr" style="display: none;">
																<th>服务器端口</th>
																<td>
																	<input type="text" maxlength="128" id="ss_node_table_port" name="ss_node_table_port" value="" class="input_ss_table" style="width:342px;float:left;" autocomplete="off" autocorrect="off" autocapitalize="off"/>
																</td>
															</tr>
															<tr id="naive_user_tr" style="display: none;">
																<th>账户</th>
																<td>
																  	<input type="text" maxlength="64" id="ss_node_table_naive_user" name="ss_node_table_naive_user" value="" class="input_ss_table" style="width:342px;float:left;" autocomplete="off" autocorrect="off" autocapitalize="off"/>
																</td>
															</tr>
															<tr id="ss_passwd_support_tr" style="display: none;">
																<th>密码</th>
																<td>
																	<div class="ss-secret-field"><input type="password" maxlength="256" aria-label="节点密码" id="ss_node_table_password" name="ss_node_table_password" value="" class="input_ss_table" autocomplete="off" autocorrect="off" autocapitalize="off"/><button type="button" class="button_gen ss-secret-toggle" id="ss_node_table_password_visibility" aria-label="显示节点密码" aria-controls="ss_node_table_password" aria-pressed="false" onclick="setSecretVisibility(this, this.getAttribute('aria-pressed') !== 'true')">显示</button></div>
																</td>
															</tr>
															<tr id="trojan_network_tr" style="display: none;">
																<th width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(119)">Trojan Go 混淆</a></th>
																<td>
																	<select id="ss_node_table_trojan_network" name="ss_node_table_trojan_network" style="width:350px;margin:0px 0px 0px 2px;" class="input_ss_table" onchange="network_change_off(this.value);">
																		<option value="0" selected >none</option>
																		<option value="1">websocket</option>
																	</select>
																</td>
															</tr>
															<tr id="ss_method_support_tr" style="display: none;">
																<th>加密方式</th>
																<td>
																	<select id="ss_node_table_method" name="ss_node_table_method" class="input_option" style="width:350px;margin:0px 0px 0px 2px;" onchange="verifyFields(this, 1);">
																		<option value="none" selected>none</option>
																		<option value="rc4">rc4</option>
																		<option value="rc4-md5">rc4-md5</option>
																		<option value="rc4-md5-6">rc4-md5-6</option>
																		<option value="aes-128-gcm">AEAD_AES_128_GCM</option>
																		<option value="aes-192-gcm">AEAD_AES_192_GCM</option>
																		<option value="aes-256-gcm">AEAD_AES_256_GCM</option>
																		<option value="aes-128-cfb">aes-128-cfb</option>
																		<option value="aes-192-cfb">aes-192-cfb</option>
																		<option value="aes-256-cfb">aes-256-cfb</option>
																		<option value="aes-128-ctr">aes-128-ctr</option>
																		<option value="aes-192-ctr">aes-192-ctr</option>
																		<option value="aes-256-ctr">aes-256-ctr</option>
																		<option value="camellia-128-cfb">camellia-128-cfb</option>
																		<option value="camellia-192-cfb">camellia-192-cfb</option>
																		<option value="camellia-256-cfb">camellia-256-cfb</option>
																		<option value="bf-cfb">bf-cfb</option>
																		<option value="cast5-cfb">cast5-cfb</option>
																		<option value="idea-cfb">idea-cfb</option>
																		<option value="rc2-cfb">rc2-cfb</option>
																		<option value="seed-cfb">seed-cfb</option>
																		<option value="salsa20">salsa20</option>
																		<option value="chacha20">chacha20</option>
																		<option value="chacha20-ietf">chacha20-ietf</option>
																		<option value="chacha20-ietf-poly1305">chacha20-ietf-poly1305</option>
																		<option value="xchacha20-ietf-poly1305">xchacha20-ietf-poly1305</option>
																		<option value="2022-blake3-aes-128-gcm">2022-blake3-aes-128-gcm</option>
																		<option value="2022-blake3-aes-256-gcm">2022-blake3-aes-256-gcm</option>
																		<option value="2022-blake3-chacha20-poly1305">2022-blake3-chacha20-poly1305</option>																		
																	</select>
																</td>	
															</tr>
															<tr id="ss_v2ray_plugin_support" style="display: none;">
																<th>SIP003 plugin</th>
																<td>
																	<select name="ss_node_table_ss_v2ray_plugin" id="ss_node_table_ss_v2ray_plugin" class="input_option" style="width:350px;margin:0px 0px 0px 2px;" onchange="verifyFields(this, 1);">
																		<option value="0" selected>关闭</option>
																		
																		<option value="2">simple-obfs</option>																		
																	</select>
																</td>
															</tr>
															<tr id="ss_v2ray_plugin_opts_support" style="display: none;">
																<th>SIP003 plugin参数</th>
																<td>
																	<input type="text" name="ss_node_table_ss_v2ray_plugin_opts" id="ss_node_table_ss_v2ray_plugin_opts" placeholder="tls;host=cloudfront.com"  class="input_ss_table" style="width:342px;" maxlength="100" value=""/>
																</td>
															</tr>
															<tr id="ssr_protocol_tr" style="display: none;">
																<th width="35%"><a href="https://github.com/breakwa11/shadowsocks-rss/wiki/Server-Setup" target="_blank"><u>协议 (protocol)</u></a></th>
																<td>
																	<select id="ss_node_table_rss_protocol" name="ss_node_table_rss_protocol" style="width:350px;margin:0px 0px 0px 2px;" class="input_option">
																		<option value="origin" selected>origin</option>
																		<option value="verify_simple">verify_simple</option>
																		<option value="verify_sha1">verify_sha1</option>
																		<option value="auth_sha1">auth_sha1</option>
																		<option value="auth_sha1_v2">auth_sha1_v2</option>
																		<option value="auth_sha1_v4">auth_sha1_v4</option>
																		<option value="auth_aes128_md5">auth_aes128_md5</option>
																		<option value="auth_aes128_sha1">auth_aes128_sha1</option>
																		<option value="auth_chain_a">auth_chain_a</option>
																		<option value="auth_chain_b">auth_chain_b</option>
																		<option value="auth_chain_c">auth_chain_c</option>
																		<option value="auth_chain_d">auth_chain_d</option>
																		<option value="auth_chain_e">auth_chain_e</option>
																		<option value="auth_chain_f">auth_chain_f</option>
																	</select>
																</td>
															</tr>
															<tr id="ssr_protocol_param_tr" style="display: none;">
																<th width="35%"><a href="https://github.com/breakwa11/shadowsocks-rss/wiki/Server-Setup" target="_blank"><u>协议参数 (protocol_param)</u></a></th>
																<td>
																	<div class="ss-secret-field"><input type="password" maxlength="64" aria-label="协议参数" id="ss_node_table_rss_protocol_param" name="ss_node_table_rss_protocol_param" value="" class="input_ss_table" autocomplete="off" autocorrect="off" autocapitalize="off"/><button type="button" class="button_gen ss-secret-toggle" id="ss_node_table_rss_protocol_param_visibility" aria-label="显示协议参数" aria-controls="ss_node_table_rss_protocol_param" aria-pressed="false" onclick="setSecretVisibility(this, this.getAttribute('aria-pressed') !== 'true')">显示</button></div>
																</td>
															</tr>
															<tr id="ssr_obfs_tr" style="display: none;">
																<th width="35%"><a href="https://github.com/breakwa11/shadowsocks-rss/wiki/Server-Setup" target="_blank"><u>混淆 (obfs)</u></a></th>
																<td>
																	<select id="ss_node_table_rss_obfs" name="ss_node_table_rss_obfs" style="width:350px;margin:0px 0px 0px 2px;" class="input_option">
																		<option value="plain">plain</option>
																		<option value="http_simple">http_simple</option>
																		<option value="http_post">http_post</option>
																		<option value="tls1.2_ticket_auth">tls1.2_ticket_auth</option>
																	</select>
																</td>
															</tr>
															<tr id="ssr_obfs_param_tr" style="display: none;">
																<th width="35%"><a href="https://github.com/breakwa11/shadowsocks-rss/blob/master/ssr.md" target="_blank"><u>混淆参数 (obfs_param)</u></a></th>
																<td>
																	<input type="text" name="ss_node_table_rss_obfs_param" id="ss_node_table_rss_obfs_param" placeholder="cloudflare.com"  class="input_ss_table" style="width:342px;" maxlength="300" value=""/>
																</td>
															</tr>
										      				<!--===================================v2ray===========================================-->			
															<tr id="v2ray_uuid_tr" style="display: none;">
																<th width="35%" id="use_uuid_off">用户id（id）</th>
																<td>
																	<div class="ss-secret-field"><input autocomplete="off" type="password" aria-label="用户 ID" name="ss_node_table_v2ray_uuid" id="ss_node_table_v2ray_uuid"  class="input_ss_table" maxlength="300" value=""/><button type="button" class="button_gen ss-secret-toggle" id="ss_node_table_v2ray_uuid_visibility" aria-label="显示用户 ID" aria-controls="ss_node_table_v2ray_uuid" aria-pressed="false" onclick="setSecretVisibility(this, this.getAttribute('aria-pressed') !== 'true')">显示</button></div>
																</td>
															</tr>															
															<tr id="v2ray_alterid_tr" style="display: none;">
																<th width="35%">额外ID (Alterld)</th>
																<td>
																	<input type="text" name="ss_node_table_v2ray_alterid" id="ss_node_table_v2ray_alterid"  class="input_ss_table" style="width:342px;" maxlength="300" value=""/>
																</td>
															</tr>																
															<tr id="v2ray_security_tr" style="display: none;">
																<th width="35%">加密方式 (security)</th>
																<td>
																	<select id="ss_node_table_v2ray_security" name="ss_node_table_v2ray_security" style="width:350px;margin:0px 0px 0px 2px;" class="input_option">
																		<option value="auto">自动</option>
																		<option value="aes-128-cfb">aes-128-cfb</option>
																		<option value="aes-128-gcm">aes-128-gcm</option>
																		<option value="chacha20-poly1305">chacha20-poly1305</option>
																		<option value="none">不加密</option>
																	</select>
																</td>
															</tr>
															<tr id="v2ray_network_tr" style="display: none;">
																<th width="35%">传输协议 (network)</th>
																<td>
																	<select id="ss_node_table_v2ray_network" name="ss_node_table_v2ray_network" style="width:350px;margin:0px 0px 0px 2px;" class="input_option" onchange="flow_change_off(this.value);">
																		<option value="tcp">tcp</option>
																		<option value="kcp" disabled>kcp（旧配置不受当前核心支持）</option>
																		<option value="ws">ws</option>
																		<option value="h2" disabled>h2（旧配置不受当前核心支持）</option>
																		<option value="grpc">grpc</option>
																	</select>
<span id="ss_node_table_xray_capability_note" class="ss-field-notice" style="display:none;"></span>
																</td>
															</tr>
															<tr id="v2ray_headtype_tcp_tr" style="display: none;">
																<th width="35%">tcp伪装类型 (type)</th>
																<td>
																	<select id="ss_node_table_v2ray_headtype_tcp" name="ss_node_table_v2ray_headtype_tcp" style="width:350px;margin:0px 0px 0px 2px;" class="input_option" onchange="verifyFields(this, 1);">
																		<option value="none">不伪装</option>
																		<option value="http">伪装http</option>
																	</select>
																</td>
															</tr>
															<tr id="v2ray_headtype_kcp_tr" style="display: none;">
																<th width="35%">kcp伪装类型 (type)</th>
																<td>
																	<select id="ss_node_table_v2ray_headtype_kcp" name="ss_node_table_v2ray_headtype_kcp" style="width:350px;margin:0px 0px 0px 2px;" class="input_option" onchange="verifyFields(this, 1);">
																		<option value="none">不伪装</option>
																		<option value="srtp">伪装视频通话(srtp)</option>
																		<option value="utp">伪装BT下载(uTP)</option>
																		<option value="wechat-video">伪装微信视频通话</option>
																	</select>
																</td>
															</tr>
															<tr id="v2ray_network_host_tr" style="display: none;">
																<th width="35%">伪装域名 (host)</th>
																<td>
																	<input type="text" name="ss_node_table_v2ray_network_host" id="ss_node_table_v2ray_network_host"  class="input_ss_table" placeholder="没有请留空" style="width:342px;" maxlength="300" value=""/>
																</td>
															</tr>
															<tr id="v2ray_serviceName_tr" style="display: none;">
																<th width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(120)">serviceName</a></th>
																<td>
																	<input type="text" name="ss_node_table_v2ray_serviceName" id="ss_node_table_v2ray_serviceName"  class="input_ss_table" placeholder="没有请留空" style="width:342px;" maxlength="300" value=""/>
																</td>
															</tr>															
															<tr id="v2ray_network_path_tr" style="display: none;">
																<th width="35%">路径 (path) | kcp seed</th>
																<td>
																	<input type="text" name="ss_node_table_v2ray_network_path" id="ss_node_table_v2ray_network_path"  class="input_ss_table" placeholder="没有请留空" style="width:342px;" maxlength="300" value=""/>
																</td>
															</tr>
															<tr id="v2ray_network_security_tr" style="display: none;">
																<th width="35%">底层传输安全</th>
																<td>
																	<select id="ss_node_table_v2ray_network_security" name="ss_node_table_v2ray_network_security" onchange="reality_change_off(this.value);" style="width:350px;margin:0px 0px 0px 2px;" class="input_option">
																		<option value="none">关闭</option>
																		<option value="tls">tls</option>
																		<option value="reality">reality</option>
																	</select>
																</td>
															</tr>
															<tr id="v2ray_network_flow_tr" style="display: none;">
																<th width="35%">流控 (flow)</th>
																<td>
																	<select id="ss_node_table_v2ray_network_flow" name="ss_node_table_v2ray_network_flow" onchange="verifyFields(this, 1);" style="width:350px;margin:0px 0px 0px 2px;" class="input_option">
																		<option value=""></option>
																		<optgroup label="xtls-vision" id="vision_flow_opt">
																			<option value="xtls-rprx-vision">xtls-rprx-vision</option>
																			<option value="xtls-rprx-vision-udp443">xtls-rprx-vision-udp443</option>
																		</optgroup>	
																	</select>
																</td>
															</tr>
															<tr id="v2ray_network_tlshost_tr" style="display: none;">
																<th width="35%">
																	<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(110)">tls/xtls域名 (SNI)</a>
																</th>
																<td>
																	<input type="text" name="ss_node_table_v2ray_network_tlshost" id="ss_node_table_v2ray_network_tlshost" class="input_ss_table"  placeholder="必填（WS 可回退伪装域名）"  style="width:342px;" maxlength="300" value="" />
																</td>
															</tr>
															<tr id="xray_publicKey_tr" style="display: none;">
																<th width="35%">
																	<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(113)">公钥 (publicKey)</a>
																</th>
																<td>
																	<input type="text" name="ss_node_table_xray_publicKey" id="ss_node_table_xray_publicKey" class="input_ss_table"  placeholder="必填：43位 Base64URL 公钥"  style="width:342px;" maxlength="300" value="" />
																</td>
															</tr>
															<tr id="xray_shortId_tr" style="display: none;">
																<th width="35%">
																	<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(115)">shortId</a>
																</th>
																<td>
																	<input type="text" name="ss_node_table_xray_shortId" id="ss_node_table_xray_shortId" class="input_ss_table"  placeholder="可选（偶数位十六进制，最多16位）"  style="width:342px;" maxlength="300" value="" />
																</td>
															</tr>
															<tr id="trojan_sni_tr" style="display: none;">
																<th width="35%">
																	<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(110)">tls/xtls域名 (SNI)</a>
																</th>
																<td>
																	<input type="text" name="ss_node_table_trojan_sni" id="ss_node_table_trojan_sni" class="input_ss_table"  placeholder="必填：服务端证书域名 (SNI)"  style="width:342px;" maxlength="300" value="" />
																</td>
															</tr>
												<tr id="ss_node_table_hy2_settings_tr" class="ss-hy2-row" style="display:none;">
													<th><label for="ss_node_table_hy2_obfs_type">Hysteria2 混淆</label><a class="hintstyle ss-hint-tag" href="javascript:void(0);" onclick="openssHint(118)">说明</a></th>
													<td>
														<select id="ss_node_table_hy2_obfs_type" name="ss_node_table_hy2_obfs_type" class="input_option" onchange="updateHy2GlobalForm('ss_node_table_');">
															<option value="">关闭</option>
															<option value="salamander">salamander</option>
															<option value="gecko">gecko</option>
														</select>
													</td>
												</tr>
												<tr id="ss_node_table_hy2_obfs_password_span" class="ss-hy2-row" style="display:none;">
													<th><label for="ss_node_table_hy2_obfs_password">混淆密码</label></th>
													<td>
														<div class="ss-secret-field"><input autocomplete="off" type="password" class="input_ss_table" aria-label="混淆密码" id="ss_node_table_hy2_obfs_password" name="ss_node_table_hy2_obfs_password" placeholder="混淆密码" value=""><button type="button" class="button_gen ss-secret-toggle" id="ss_node_table_hy2_obfs_password_visibility" aria-label="显示混淆密码" aria-controls="ss_node_table_hy2_obfs_password" aria-pressed="false" onclick="setSecretVisibility(this, this.getAttribute('aria-pressed') !== 'true')">显示</button></div>
													</td>
												</tr>
												<tr id="ss_node_table_hy2_gecko_span" class="ss-hy2-row" style="display:none;">
													<th>gecko 包大小</th>
													<td>
														<div class="ss-hy2-controls">
															<input type="text" class="input_ss_table ss-hy2-number" id="ss_node_table_hy2_gecko_min" name="ss_node_table_hy2_gecko_min" aria-label="gecko 最小包大小" placeholder="512" value="">
															<span>—</span>
															<input type="text" class="input_ss_table ss-hy2-number" id="ss_node_table_hy2_gecko_max" name="ss_node_table_hy2_gecko_max" aria-label="gecko 最大包大小" placeholder="1200" value="">
														</div>
													</td>
												</tr>
												<tr id="ss_node_table_hy2_cc_mode_tr" class="ss-hy2-row" style="display:none;">
													<th><label for="ss_node_table_hy2_cc_mode">拥塞控制</label></th>
													<td>
														<select id="ss_node_table_hy2_cc_mode" name="ss_node_table_hy2_cc_mode" class="input_option" onchange="updateHy2GlobalForm('ss_node_table_');">
															<option value="brutal" selected>Brutal（默认）</option>
															<option value="bbr">BBR</option>
															<option value="reno">Reno</option>
														</select>
													</td>
												</tr>
												<tr id="ss_node_table_hy2_bbr_profile_span" class="ss-hy2-row" style="display:none;">
													<th><label for="ss_node_table_hy2_bbr_profile">BBR 模式</label></th>
													<td>
														<select id="ss_node_table_hy2_bbr_profile" name="ss_node_table_hy2_bbr_profile" class="input_option">
															<option value="standard">standard</option>
															<option value="conservative">conservative</option>
															<option value="aggressive">aggressive</option>
														</select>
													</td>
												</tr>
												<tr id="ss_node_table_hy2_bandwidth_span" class="ss-hy2-row" style="display:none;">
													<th><label for="ss_node_table_hy2_bandwidth_up_value">Brutal 上行带宽</label></th>
													<td>
														<div class="ss-hy2-controls">
															<input type="text" class="input_ss_table ss-hy2-number" id="ss_node_table_hy2_bandwidth_up_value" name="ss_node_table_hy2_bandwidth_up_value" placeholder="100" value="100">
															<span>Mbps</span>
														</div>
													</td>
												</tr>
												<tr id="ss_node_table_hy2_bandwidth_down_tr" class="ss-hy2-row" style="display:none;">
													<th><label for="ss_node_table_hy2_bandwidth_down_value">Brutal 下行带宽</label></th>
													<td>
														<div class="ss-hy2-controls">
															<input type="text" class="input_ss_table ss-hy2-number" id="ss_node_table_hy2_bandwidth_down_value" name="ss_node_table_hy2_bandwidth_down_value" placeholder="200" value="200">
															<span>Mbps</span>
														</div>
													</td>
												</tr>
												<tr id="ss_node_table_hy2_fast_open_tr" class="ss-hy2-row" style="display:none;">
													<th><label for="ss_node_table_hy2_fast_open">fastOpen</label></th>
													<td>
														<select id="ss_node_table_hy2_fast_open" name="ss_node_table_hy2_fast_open" class="input_option">
															<option value="0">关闭</option>
															<option value="1" selected>打开</option>
														</select>
													</td>
												</tr>
												<tr id="ss_node_table_hy2_lazy_tr" class="ss-hy2-row" style="display:none;">
													<th><label for="ss_node_table_hy2_lazy">lazy</label></th>
													<td>
														<select id="ss_node_table_hy2_lazy" name="ss_node_table_hy2_lazy" class="input_option">
															<option value="0">关闭</option>
															<option value="1" selected>打开</option>
														</select>
														<textarea id="ss_node_table_hy2_global_json" name="ss_node_table_hy2_global_json" style="display:none;"></textarea>
													</td>
												</tr>

															<tr id="fingerprint_tr" style="display: none;">
																<th width="35%">
																	<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(114)">指纹 (fingerprint)</a>
																</th>															
																<td>
																	<select id="ss_node_table_fingerprint" name="ss_node_table_fingerprint" onchange="verifyFields(this, 1);" style="width:350px;margin:0px 0px 0px 2px;" class="input_option">
																		<option value="">关闭</option>
																		<option value="firefox">firefox</option>
																		<option value="chrome">chrome</option>
																		<option value="ios">ios</option>
																		<option value="safari">safari</option>
																		<option value="android">android</option>
																		<option value="edge">edge</option>
																		<option value="360">360</option>
																		<option value="qq">qq</option>
																		<option value="random">random</option>
																		<option value="randomized">randomized</option>
																	</select>
																</td>
															</tr>	
															<tr id="allowinsecure_tr" style="display: none;">
																<th width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(112)">允许不安全</a></th>
																<td>
																	<input type="checkbox" id="ss_node_table_allowinsecure" name="ss_node_table_allowinsecure" onclick="verifyFields(this, 1);" value="0">
																</td>
															</tr>	
															<tr id="fragment_tr" style="display: none;">
																<th width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(117)">开启片段</a></th>
																<td>
																	<input type="checkbox" id="ss_node_table_fragment" name="ss_node_table_fragment" onclick="verifyFields(this, 1);" value="0">
																</td>
															</tr>																													
															<tr id="v2ray_mux_enable_tr" style="display: none;">
																<th width="35%">多路复用 (Mux)</th>
																<td>
																	<input type="checkbox" id="ss_node_table_v2ray_mux_enable" name="ss_node_table_v2ray_mux_enable" onclick="verifyFields(this, 1);" value="0">
																</td>
															</tr>
															<tr id="v2ray_mux_concurrency_tr" style="display: none;">
																<th width="35%">Mux并发连接数</th>
																<td>
																	<input type="text" name="ss_node_table_v2ray_mux_concurrency" id="ss_node_table_v2ray_mux_concurrency"  class="input_ss_table" style="width:342px;" maxlength="300" value=""/>
																</td>
															</tr>
															<tr id="v2ray_json_tr" style="display: none;">
																<th width="35%">v2ray json</th>
																<td>
																	<textarea placeholder="# 此处填入 Xray/V2Ray 自定义 JSON（仅提取 outbounds 或旧版 outbound）
																	# 主运行与测速统一由插件接管 inbounds/log/policy，不保留顶层 routing/dns/stats
																	# ------------------------------------
																	# 同样支持 vmess:// 链接填入，格式如下：
																	vmess://ew0KICAidiI6ICIyIiwNCiAgInBzIjogIjIzMyIsDQogICJhZGQiOiAiMjMzLjIzMy4yMzMuMjMzIiwNCiAgInBvcnQiOiAiMjMzIiwNCiAgImlkIjogImFlY2EzYzViLTc0NzktNDFjMy1hMWUzLTAyMjkzYzg2Y2EzOCIsDQogICJhaWQiOiAiMjMzIiwNCiAgIm5ldCI6ICJ3cyIsDQogICJ0eXBlIjogIm5vbmUiLA0KICAiaG9zdCI6ICJ3d3cuMjMzLmNvbSIsDQogICJwYXRoIjogIi8yMzMiLA0KICAidGxzIjogInRscyINCn0=" rows="12" style="width:99%; font-family:'Lucida Console'; font-size:12px;background:#475A5F;color:#FFFFFF;" id="ss_node_table_v2ray_json" name="ss_node_table_v2ray_json" autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false" title=""></textarea>
																</td>
															</tr>
															</table>
												 		</div>
													</td>
												</tr>

											</table>
											</fieldset>
											<div class="ss-editor-actions">
												<input class="button_gen" type="button" onclick="cancel_add_rule();" id="cancelBtn" value="取消">
												<input id="add_node" class="ss_btn" type="button" onclick="add_ss_node_conf(save_flag);" value="添加">
													<input id="edit_node" style="display: none;" class="ss_btn" type="button" onclick="edit_ss_node_conf(save_flag);" value="保存修改">
												<label id="continue_add" style="display:none;"><input id="continue_add_box" type="checkbox" />连续添加</label>
												<span id="ss_node_editor_status" class="ss-table-feedback" role="status" aria-live="polite"></span>
											</div>	
										      <!--===================================Ending of vpnc setting Content===========================================-->			
										</div>
										
										<!--=====bacic show =====-->
										<div id="tablet_1" role="tabpanel" aria-labelledby="show_btn1">
											<table style="margin:-1px 0px 0px 0px;" width="100%" border="0" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable ss-settings-table" >
											<colgroup><col class="ss-label-column" /><col /></colgroup>
												<tr class="ss-group"><td colspan="2">节点</td></tr>
												<tr id="node_select">
													<th width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(15)">节点选择</a></th>
													<td>
														<select aria-label="节点选择" id="ssconf_basic_node" name="ssconf_basic_node" style="width:auto;min-width:164px;max-width:300px;margin:0px 0px 0px 2px;" class="input_option" onchange="ss_node_sel();" ></select>
													</td>
												<!--== <th width="15%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(15)">分享节点</a></th>===-->
												</tr>
												<tr id="mode_select">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(1)">模式</a>
														</th>
													<td>
														<select aria-label="模式" id="ss_basic_mode" name="ss_basic_mode" style="width:164px;margin:0px 0px 0px 2px;" class="input_option" onchange="verifyFields(this, 1);" >
															<option value="1">【1】 gfwlist模式</option>
															<option value="2">【2】 大陆白名单模式</option>
															<option value="3">【3】 游戏模式</option>
															<option value="5">【4】 全局代理模式</option>
															<option value="6">【5】 回国模式</option>
														</select>
													</td>
												</tr>
												<tr id="v2ray_use_json_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(27)"><font color="#ffcc00">使用 JSON 配置</font></a>
													</th>
													<td>
														<input aria-label="使用 JSON 配置" type="checkbox" id="ss_basic_v2ray_use_json" name="ss_basic_v2ray_use_json" onclick="verifyFields(this, 1);" value="0">
													</td>
												</tr>
												<tr id="ss_naive_protocol_tr" style="display: none;">
													<th width="35%">NaiveProxy 协议</th>
													<td>
														<select aria-label="NaiveProxy 协议" id="ss_basic_naive_protocol" name="ss_basic_naive_protocol" style="width:164px;margin:0px 0px 0px 2px;" class="input_option">
															<option value="https">https</option>
															<option value="quic">quic</option>
														</select>
													</td>
												</tr>								
												<tr id="v2ray_protocol_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(109)"><font color="#ffcc00">Xray 协议</font></a>
													</th>
													<td>
														<!-- <input aria-label="Xray 协议" type="text" name="ss_basic_v2ray_protocol" id="ss_basic_v2ray_protocol"  class="input_ss_table" maxlength="300" value=""/>-->
														<select aria-label="Xray 协议" id="ss_basic_v2ray_protocol" name="ss_basic_v2ray_protocol" style="width:164px;margin:0px 0px 0px 2px;" class="input_option"  onchange="protocol_change_on(this.value);">
															<option value="vmess">vmess</option>
															<option value="vless">vless</option>
														<!--	<option value="trojan">trojan</option>-->
														</select>
													</td>
												</tr>
												<tr id="trojan_binary_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(108)"><font color="#ffcc00">节点协议</font></a>
													</th>
													<td>
														<select aria-label="节点协议" id="ss_basic_trojan_binary" name="ss_basic_trojan_binary" style="width:164px;margin:0px 0px 0px 2px;" class="input_option"  onchange="verifyFields(this, 1);">
															<option value="Trojan">Trojan</option>
															<option value="Trojan-Go">Trojan-Go</option>
															<option value="Hysteria2">Hysteria2</option>
															<option value="AnyTLS">AnyTLS</option>
														</select>
													</td>
												</tr>
												<tr id="server_tr">
													<th id="server_th" width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(2)">服务器</a></th>
													<td>
														<input aria-label="服务器" type="text" class="input_ss_table" id="ss_basic_server" name="ss_basic_server" maxlength="253" value=""/>
													</td>
												</tr>
												<tr id="port_tr">
													<th id="port_th" width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(3)">服务器端口</a></th>
													<td>
														<input aria-label="服务器端口" type="text" class="input_ss_table" id="ss_basic_port" name="ss_basic_port" maxlength="128" value="" />
													</td>
												</tr>
												<tr id="ss_naive_user_tr" style="display: none;">
													<th width="35%">账户</th>
													<td>
														<input aria-label="账户" type="text" name="ss_basic_naive_user" id="ss_basic_naive_user"  class="input_ss_table" maxlength="100" value="" />
													</td>
												</tr>
												<tr id="pass_tr">
													<th id="pass_th" width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(4)">密码</a></th>
													<td>
														<div class="ss-secret-field"><input aria-label="密码" type="password" name="ss_basic_password" id="ss_basic_password" class="input_ss_table" autocomplete="off" autocorrect="off" autocapitalize="off" maxlength="256" value=""/><button type="button" class="button_gen ss-secret-toggle" id="ss_basic_password_visibility" aria-label="显示节点密码" aria-controls="ss_basic_password" aria-pressed="false" onclick="setSecretVisibility(this, this.getAttribute('aria-pressed') !== 'true')">显示</button></div>
													</td>
												</tr>											
												<tr id="method_tr">
													<th width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(5)">加密方式</a></th>
													<td>
														<select aria-label="加密方式" id="ss_basic_method" name="ss_basic_method" style="width:300px;margin:0px 0px 0px 2px;" class="input_option" onchange="verifyFields(this, 1);">
															<option value="none" selected>none</option>
															<option value="rc4">rc4</option>
															<option value="rc4-md5">rc4-md5</option>
															<option value="rc4-md5-6">rc4-md5-6</option>
															<option value="aes-128-gcm">AEAD_AES_128_GCM</option>
															<option value="aes-192-gcm">AEAD_AES_192_GCM</option>
															<option value="aes-256-gcm">AEAD_AES_256_GCM</option>
															<option value="aes-128-cfb">aes-128-cfb</option>
															<option value="aes-192-cfb">aes-192-cfb</option>
															<option value="aes-256-cfb">aes-256-cfb</option>
															<option value="aes-128-ctr">aes-128-ctr</option>
															<option value="aes-192-ctr">aes-192-ctr</option>
															<option value="aes-256-ctr">aes-256-ctr</option>
															<option value="camellia-128-cfb">camellia-128-cfb</option>
															<option value="camellia-192-cfb">camellia-192-cfb</option>
															<option value="camellia-256-cfb">camellia-256-cfb</option>
															<option value="bf-cfb">bf-cfb</option>
															<option value="cast5-cfb">cast5-cfb</option>
															<option value="idea-cfb">idea-cfb</option>
															<option value="rc2-cfb">rc2-cfb</option>
															<option value="seed-cfb">seed-cfb</option>
															<option value="salsa20">salsa20</option>
															<option value="chacha20">chacha20</option>
															<option value="chacha20-ietf">chacha20-ietf</option>
															<option value="chacha20-ietf-poly1305">chacha20-ietf-poly1305</option>
															<option value="xchacha20-ietf-poly1305">xchacha20-ietf-poly1305</option>
															<option value="2022-blake3-aes-128-gcm">2022-blake3-aes-128-gcm</option>
															<option value="2022-blake3-aes-256-gcm">2022-blake3-aes-256-gcm</option>
															<option value="2022-blake3-chacha20-poly1305">2022-blake3-chacha20-poly1305</option>
														</select>
													</td>
												</tr>
												<tr id="ss_v2ray_plugin">
													<th width="35%">SIP003 plugin</th>
													<td>
														<select aria-label="SIP003 plugin" id="ss_basic_ss_v2ray_plugin" name="ss_basic_ss_v2ray_plugin" style="width:164px;margin:0px 0px 0px 2px;" class="input_option"  onchange="verifyFields(this, 1);" >
															<option class="content_input_fd" value="0">关闭</option>
																
															<option class="content_input_fd" value="2">simple-obfs</option>
														</select>
													</td>
												</tr>
												<tr id="ss_v2ray_plugin_opts">
													<th width="35%">SIP003 plugin参数</th>
													<td>
														<input aria-label="SIP003 plugin参数" type="text" name="ss_basic_ss_v2ray_plugin_opts" id="ss_basic_ss_v2ray_plugin_opts" placeholder="tls;host=cloudfront.com"  class="input_ss_table" style="width:300px;" maxlength="100" value=""/>
													</td>
												</tr>
												
												<tr id="ss_basic_rss_protocol_tr">
													<th width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(8)">协议 (protocol)</a></th>
													<td>
														<select aria-label="协议 (protocol)" id="ss_basic_rss_protocol" name="ss_basic_rss_protocol" style="width:164px;margin:0px 0px 0px 2px;" class="input_option" onchange="verifyFields(this, 1);" >
															<option class="content_input_fd" value="origin">origin</option>
															<option class="content_input_fd" value="verify_simple">verify_simple</option>
															<option class="content_input_fd" value="verify_sha1">verify_sha1</option>
															<option class="content_input_fd" value="auth_sha1">auth_sha1</option>
															<option class="content_input_fd" value="auth_sha1_v2">auth_sha1_v2</option>
															<option class="content_input_fd" value="auth_sha1_v4">auth_sha1_v4</option>
															<option value="auth_aes128_md5">auth_aes128_md5</option>
															<option value="auth_aes128_sha1">auth_aes128_sha1</option>
															<option value="auth_chain_a">auth_chain_a</option>
															<option value="auth_chain_b">auth_chain_b</option>
															<option value="auth_chain_c">auth_chain_c</option>
															<option value="auth_chain_d">auth_chain_d</option>
															<option value="auth_chain_e">auth_chain_e</option>
															<option value="auth_chain_f">auth_chain_f</option>
														</select>
														<span id="ss_basic_rss_protocol_alert" style="margin-left:5px;margin-top:-20px;margin-bottom:0px"></span>
													</td>
												</tr>
												<tr id="ss_basic_rss_protocol_param_tr">
													<th width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(54)">协议参数 (protocol_param)</a></th>
													<td>
														<div class="ss-secret-field"><input aria-label="协议参数 (protocol_param)" autocomplete="off" type="password" name="ss_basic_rss_protocol_param" id="ss_basic_rss_protocol_param" placeholder="id:password"  class="input_ss_table" maxlength="100" value=""/><button type="button" class="button_gen ss-secret-toggle" id="ss_basic_rss_protocol_param_visibility" aria-label="显示协议参数" aria-controls="ss_basic_rss_protocol_param" aria-pressed="false" onclick="setSecretVisibility(this, this.getAttribute('aria-pressed') !== 'true')">显示</button></div>
													</td>
												</tr>
												<tr id="ss_basic_rss_obfs_tr">
													<th width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(9)">混淆 (obfs)</a></th>
													<td>
														<select aria-label="混淆 (obfs)" id="ss_basic_rss_obfs" name="ss_basic_rss_obfs" style="width:164px;margin:0px 0px 0px 2px;" class="input_option"  onchange="verifyFields(this, 1);" >
															<option class="content_input_fd" value="plain">plain</option>
															<option class="content_input_fd" value="http_simple">http_simple</option>
															<option class="content_input_fd" value="http_post">http_post</option>
															<option class="content_input_fd" value="tls1.2_ticket_auth">tls1.2_ticket_auth</option>
														</select>
														<span id="ss_basic_rss_obfs_alert" style="margin-left:5px;margin-top:-20px;margin-bottom:0px"></span>
													</td>
												</tr>
												<tr id="ss_basic_ticket_tr">
													<th width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(11)">混淆参数 (obfs_param)</a></th>
													<td>
														<input aria-label="混淆参数 (obfs_param)" type="text" name="ss_basic_rss_obfs_param" id="ss_basic_rss_obfs_param" placeholder="cloudflare.com"  class="input_ss_table" maxlength="300" value=""/>
													</td>
												</tr>
										      	<!--===================================v2ray===========================================-->			
												<tr id="v2ray_uuid_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(49)"><font color="#ffcc00" id="use_uuid_on">用户 ID</font></a>
													</th>
													<td>
														<div class="ss-secret-field"><input aria-label="用户 ID" autocomplete="off" type="password" name="ss_basic_v2ray_uuid" id="ss_basic_v2ray_uuid"  class="input_ss_table" style="width:300px;" maxlength="300" value=""/><button type="button" class="button_gen ss-secret-toggle" id="ss_basic_v2ray_uuid_visibility" aria-label="显示用户 ID" aria-controls="ss_basic_v2ray_uuid" aria-pressed="false" onclick="setSecretVisibility(this, this.getAttribute('aria-pressed') !== 'true')">显示</button></div>
													</td>
												</tr>															
												<tr id="v2ray_alterid_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(48)"><font color="#ffcc00">额外ID (Alterld)</font></a>
													</th>
													<td>
														<input aria-label="额外ID (Alterld)" type="text" name="ss_basic_v2ray_alterid" id="ss_basic_v2ray_alterid"  class="input_ss_table" maxlength="300" value=""/>
													</td>
												</tr>			
												<tr id="v2ray_security_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(47)"><font color="#ffcc00">加密方式 (security)</font></a>
													</th>
													<td>
														<select aria-label="加密方式 (security)" id="ss_basic_v2ray_security" name="ss_basic_v2ray_security" style="width:164px;margin:0px 0px 0px 2px;" class="input_option">
															<option value="none">不加密</option>
															<option value="auto">自动</option>
															<option value="aes-128-cfb">aes-128-cfb</option>
															<option value="aes-128-gcm">aes-128-gcm</option>
															<option value="chacha20-poly1305">chacha20-poly1305</option>
														</select>
													</td>
												</tr>
												<tr id="v2ray_network_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(35)"><font color="#ffcc00">传输协议 (network)</font></a>
													</th>
													<td>
														<select aria-label="传输协议 (network)" id="ss_basic_v2ray_network" name="ss_basic_v2ray_network" style="width:164px;margin:0px 0px 0px 2px;" class="input_option" onchange="verifyFields(this, 1);">
															<option value="tcp">tcp</option>
															<option value="kcp" disabled>kcp（旧配置不受当前核心支持）</option>
															<option value="ws">ws</option>
															<option value="h2" disabled>h2（旧配置不受当前核心支持）</option>
															<option value="grpc">grpc</option>
														</select>
<span id="ss_basic_xray_capability_note" class="ss-field-notice" style="display:none;"></span>
													</td>
												</tr>
												<tr id="trojan_network_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(119)"><font color="#ffcc00">Trojan 混淆</font></a>
													</th>
													<td>
														<select aria-label="Trojan 混淆" id="ss_basic_trojan_network" name="ss_basic_trojan_network" style="width:164px;margin:0px 0px 0px 2px;" class="input_option"  onchange="verifyFields(this, 1);">
															<option value="0">none</option>
															<option value="1">websocket</option>
														</select>
													</td>
												</tr>
												<tr class="ss-sub" id="v2ray_headtype_tcp_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(36)"><font color="#ffcc00">tcp伪装类型 (type)</font></a>
													</th>
													<td>
														<select aria-label="tcp伪装类型 (type)" id="ss_basic_v2ray_headtype_tcp" name="ss_basic_v2ray_headtype_tcp" style="width:164px;margin:0px 0px 0px 2px;" class="input_option" onchange="verifyFields(this, 1);">
															<option value="none">不伪装</option>
															<option value="http">伪装http</option>
														</select>
													</td>
												</tr>
												<tr class="ss-sub" id="v2ray_headtype_kcp_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(37)"><font color="#ffcc00">kcp伪装类型 (type)</font></a>
													</th>
													<td>
														<select aria-label="kcp伪装类型 (type)" id="ss_basic_v2ray_headtype_kcp" name="ss_basic_v2ray_headtype_kcp" style="width:164px;margin:0px 0px 0px 2px;" class="input_option" onchange="verifyFields(this, 1);">
															<option value="none">不伪装</option>
															<option value="srtp">伪装视频通话(srtp)</option>
															<option value="utp">伪装BT下载(uTP)</option>
															<option value="wechat-video">伪装微信视频通话</option>
														</select>
													</td>
												</tr>
												<tr class="ss-sub" id="v2ray_network_host_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(28)"><font color="#ffcc00">伪装域名 (host)</font></a>
													</th>
													<td>
														<input aria-label="伪装域名 (host)" type="text" name="ss_basic_v2ray_network_host" id="ss_basic_v2ray_network_host" class="input_ss_table" style="width:300px;" placeholder="没有请留空" maxlength="300" value=""/>
													</td>
												</tr>
												<tr class="ss-sub" id="v2ray_network_path_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(29)"><font color="#ffcc00">路径 (path) | kcp seed</font></a>
													</th>
													<td>
														<input aria-label="路径 (path) | kcp seed" type="text" name="ss_basic_v2ray_network_path" id="ss_basic_v2ray_network_path" class="input_ss_table" style="width:300px;" placeholder="没有请留空" maxlength="300" value=""/>
													</td>
												</tr>
												<tr class="ss-sub" id="v2ray_serviceName_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(120)"><font color="#ffcc00">服务名称 (ServiceName)</font></a>
													</th>
													<td>
														<input aria-label="服务名称 (ServiceName)" type="text" name="ss_basic_v2ray_serviceName" id="ss_basic_v2ray_serviceName" class="input_ss_table"  maxlength="300" value=""/>
													</td>
												</tr>
												<tr id="v2ray_network_security_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(30)"><font color="#ffcc00">底层传输安全</font></a>
													</th>
													<td>
														<select aria-label="底层传输安全" id="ss_basic_v2ray_network_security" name="ss_basic_v2ray_network_security" onchange="verifyFields(this, 1);" style="width:164px;margin:0px 0px 0px 2px;" class="input_option">
															<option value="none">关闭</option>
															<option value="tls">tls</option>
															<option value="reality">reality</option>
														</select>
													</td>
												</tr>
												<tr id="v2ray_network_flow_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);"onclick="openssHint(111)"><font color="#ffcc00">流控 (flow)</font></a>
													</th>
													<td>
														<select aria-label="流控 (flow)" id="ss_basic_v2ray_network_flow" name="ss_basic_v2ray_network_flow" onchange="verifyFields(this, 1);" style="width:164px;margin:0px 0px 0px 2px;" class="input_option">
															<option value=""></option>
															<optgroup label="xtls-vision" id="vision_flow_opt_basic">
																<option value="xtls-rprx-vision">xtls-rprx-vision</option>
																<option value="xtls-rprx-vision-udp443">xtls-rprx-vision-udp443</option>
															</optgroup>	
														</select>
													</td>
												</tr>
												<tr id="xray_publicKey_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(113)"><font color="#ffcc00">公钥 (publicKey)</font></a>
													</th>
													<td>
														<input aria-label="公钥 (publicKey)" type="text" name="ss_basic_xray_publicKey" id="ss_basic_xray_publicKey" class="input_ss_table" style="width:300px;" placeholder="必填：43位 Base64URL 公钥" maxlength="300" value=""/>
													</td>
												</tr>
												<tr id="xray_shortId_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(115)"><font color="#ffcc00">shortId</font></a>
													</th>
													<td>
														<input aria-label="shortId" type="text" name="ss_basic_xray_shortId" id="ss_basic_xray_shortId" class="input_ss_table" style="width:300px;" placeholder="可选（偶数位十六进制，最多16位）" maxlength="300" value=""/>
													</td>
												</tr>
												<tr id="v2ray_network_tlshost_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(110)"><font color="#ffcc00">TLS / XTLS 域名（SNI）</font></a>
													</th>
													<td>
														<input aria-label="TLS / XTLS 域名（SNI）" type="text" name="ss_basic_v2ray_network_tlshost" id="ss_basic_v2ray_network_tlshost" class="input_ss_table" style="width:300px;" placeholder="必填（WS 可回退伪装域名）" maxlength="300" value=""/>
													</td>
												</tr>

												<tr id="trojan_sni_basic_tr" style="display: none;">												
													<th width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(110)">TLS / XTLS 域名（SNI）</a></th>
													<td>
														<input aria-label="TLS / XTLS 域名（SNI）" type="text" name="ss_basic_trojan_sni" id="ss_basic_trojan_sni" class="input_ss_table"  style="width:300px;" placeholder="必填：服务端证书域名 (SNI)" maxlength="300" value=""/>
													</td>
												</tr>
												<tr id="ss_basic_hy2_settings_tr" class="ss-hy2-row" style="display:none;">
													<th><label for="ss_basic_hy2_obfs_type">Hysteria2 混淆</label><a class="hintstyle ss-hint-tag" href="javascript:void(0);" onclick="openssHint(118)">说明</a></th>
													<td>
														<select id="ss_basic_hy2_obfs_type" name="ss_basic_hy2_obfs_type" class="input_option" onchange="updateHy2GlobalForm();">
															<option value="">关闭</option>
															<option value="salamander">salamander</option>
															<option value="gecko">gecko</option>
														</select>
													</td>
												</tr>
												<tr id="ss_basic_hy2_obfs_password_span" class="ss-hy2-row" style="display:none;">
													<th><label for="ss_basic_hy2_obfs_password">混淆密码</label></th>
													<td>
														<div class="ss-secret-field"><input autocomplete="off" type="password" class="input_ss_table" id="ss_basic_hy2_obfs_password" name="ss_basic_hy2_obfs_password" placeholder="混淆密码" value=""><button type="button" class="button_gen ss-secret-toggle" id="ss_basic_hy2_obfs_password_visibility" aria-label="显示混淆密码" aria-controls="ss_basic_hy2_obfs_password" aria-pressed="false" onclick="setSecretVisibility(this, this.getAttribute('aria-pressed') !== 'true')">显示</button></div>
													</td>
												</tr>
												<tr id="ss_basic_hy2_gecko_span" class="ss-hy2-row" style="display:none;">
													<th>gecko 包大小</th>
													<td>
														<div class="ss-hy2-controls">
															<input type="text" class="input_ss_table ss-hy2-number" id="ss_basic_hy2_gecko_min" name="ss_basic_hy2_gecko_min" aria-label="gecko 最小包大小" placeholder="512" value="">
															<span>—</span>
															<input type="text" class="input_ss_table ss-hy2-number" id="ss_basic_hy2_gecko_max" name="ss_basic_hy2_gecko_max" aria-label="gecko 最大包大小" placeholder="1200" value="">
														</div>
													</td>
												</tr>
												<tr id="ss_basic_hy2_cc_mode_tr" class="ss-hy2-row" style="display:none;">
													<th><label for="ss_basic_hy2_cc_mode">拥塞控制</label></th>
													<td>
														<select id="ss_basic_hy2_cc_mode" name="ss_basic_hy2_cc_mode" class="input_option" onchange="updateHy2GlobalForm();">
															<option value="brutal" selected>Brutal（默认）</option>
															<option value="bbr">BBR</option>
															<option value="reno">Reno</option>
														</select>
													</td>
												</tr>
												<tr id="ss_basic_hy2_bbr_profile_span" class="ss-hy2-row" style="display:none;">
													<th><label for="ss_basic_hy2_bbr_profile">BBR 模式</label></th>
													<td>
														<select id="ss_basic_hy2_bbr_profile" name="ss_basic_hy2_bbr_profile" class="input_option">
															<option value="standard">standard</option>
															<option value="conservative">conservative</option>
															<option value="aggressive">aggressive</option>
														</select>
													</td>
												</tr>
												<tr id="ss_basic_hy2_bandwidth_span" class="ss-hy2-row" style="display:none;">
													<th><label for="ss_basic_hy2_bandwidth_up_value">Brutal 上行带宽</label></th>
													<td>
														<div class="ss-hy2-controls">
															<input type="text" class="input_ss_table ss-hy2-number" id="ss_basic_hy2_bandwidth_up_value" name="ss_basic_hy2_bandwidth_up_value" placeholder="100" value="100">
															<span>Mbps</span>
														</div>
													</td>
												</tr>
												<tr id="ss_basic_hy2_bandwidth_down_tr" class="ss-hy2-row" style="display:none;">
													<th><label for="ss_basic_hy2_bandwidth_down_value">Brutal 下行带宽</label></th>
													<td>
														<div class="ss-hy2-controls">
															<input type="text" class="input_ss_table ss-hy2-number" id="ss_basic_hy2_bandwidth_down_value" name="ss_basic_hy2_bandwidth_down_value" placeholder="200" value="200">
															<span>Mbps</span>
														</div>
													</td>
												</tr>
												<tr id="ss_basic_hy2_fast_open_tr" class="ss-hy2-row" style="display:none;">
													<th><label for="ss_basic_hy2_fast_open">快速打开（fastOpen）</label></th>
													<td>
														<select id="ss_basic_hy2_fast_open" name="ss_basic_hy2_fast_open" class="input_option">
															<option value="0">关闭</option>
															<option value="1" selected>打开</option>
														</select>
													</td>
												</tr>
												<tr id="ss_basic_hy2_lazy_tr" class="ss-hy2-row" style="display:none;">
													<th><label for="ss_basic_hy2_lazy">延迟连接（lazy）</label></th>
													<td>
														<select id="ss_basic_hy2_lazy" name="ss_basic_hy2_lazy" class="input_option">
															<option value="0">关闭</option>
															<option value="1" selected>打开</option>
														</select>
														<textarea id="ss_basic_hy2_global_json" name="ss_basic_hy2_global_json" style="display:none;"></textarea>
													</td>
												</tr>
												<tr id="fingerprint_basic_tr" style="display: none;">
													<th width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(114)">指纹 (fingerprint)</a></th>							
													<td>
														<select aria-label="指纹 (fingerprint)" id="ss_basic_fingerprint" name="ss_basic_fingerprint" onchange="verifyFields(this, 1);" style="width:164px;margin:0px 0px 0px 2px;" class="input_option">
															<option value="">关闭</option>
															<option value="firefox">firefox</option>
															<option value="chrome">chrome</option>
															<option value="ios">ios</option>
															<option value="safari">safari</option>
															<option value="android">android</option>
															<option value="edge">edge</option>
															<option value="360">360</option>
															<option value="qq">qq</option>
															<option value="random">random</option>
															<option value="randomized">randomized</option>
														</select>
													</td>
												</tr>
												<tr id="allowinsecure_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(112)">允许不安全</a>
													</th>
													<td>
														<input aria-label="允许不安全" type="checkbox" id="ss_basic_allowinsecure" name="ss_basic_allowinsecure" onclick="verifyFields(this, 1);" value="0">
													</td>
												</tr>
												<tr id="fragment_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(117)">开启片段</a>
													</th>
													<td>
														<input aria-label="开启片段" type="checkbox" id="ss_basic_fragment" name="ss_basic_fragment" onclick="verifyFields(this, 1);" value="0">
													</td>
												</tr>
												<tr id="v2ray_mux_enable_basic_tr" style="display: none;">
													<th width="35%">
														<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(31)"><font color="#ffcc00">多路复用 (Mux)</font></a>
													</th>
													<td>
														<input aria-label="多路复用 (Mux)" type="checkbox" id="ss_basic_v2ray_mux_enable" name="ss_basic_v2ray_mux_enable" onclick="verifyFields(this, 1);" value="0">
													</td>
												</tr>
												<tr id="v2ray_mux_concurrency_basic_tr" style="display: none;">
													<th width="35%">
													<a class="hintstyle" href="javascript:void(0);" onclick="openssHint(32)"><font color="#ffcc00">Mux并发连接数</font></a>
													</th>
													<td>
														<input aria-label="Mux并发连接数" type="text" name="ss_basic_v2ray_mux_concurrency" id="ss_basic_v2ray_mux_concurrency"  class="input_ss_table" maxlength="300" value=""/>
													</td>
												</tr>
												<tr id="v2ray_json_basic_tr" style="display: none;">
													<th width="35%"><label for="ss_basic_v2ray_json">自定义 JSON</label></th>
													<td>
														<textarea placeholder="粘贴包含 outbounds/outbound 的 JSON 配置（主运行与测速均只提取出站，不保留顶层 routing/dns/policy/stats），或 vmess:// 链接。" rows="12" style="width:99%; font-family:'Lucida Console'; font-size:12px;background:#475A5F;color:#FFFFFF;" id="ss_basic_v2ray_json" name="ss_basic_v2ray_json" autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false" title=""></textarea>
													</td>
												</tr>
												<tr id="v2ray_binary_update_tr" style="display: none;">
													<th>代理核心</th>
													<td>
														<button type="button" class="button_gen" onclick="ss_binary_update(2)">更新 Xray 核心</button>
													</td>
												</tr>
												<tr id="ss_naive_binary_update_tr" style="display: none;">
													<th>代理核心</th>
													<td>
														<button type="button" class="button_gen" onclick="ss_binary_update(3)">更新 NaiveProxy 核心</button>
													</td>
												</tr>	
												<tr id="ss_hysteria_binary_update_tr" style="display: none;">
													<th>代理核心</th>
													<td>
														<button type="button" class="button_gen" onclick="ss_binary_update(4)">更新 Hysteria2 核心</button>
													</td>
												</tr>	
											</table>
										</div>
										<!-- 节点面板 -->
										<div id="ss_node_list_table_th" style="display: none; height:40px;margin:-1px 0px 0px 0px">
											<table style="margin:-1px 0px 0px 0px;table-layout:fixed;" width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable1">
												<tr height="40px">
													<th style="width:40px;"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(16)">模式</a></th>
													<th style="width:150px;"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(17)">节点名称</a></th>
													<th style="width:120px;"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(18)">服务器地址</a></th>
													<th style="width:61px;">端口</th>
													<th style="width:86px;"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(19)">延迟评分</a></th>
													<th style="width:33px;"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(21)">编辑</a></th>
													<th style="width:33px;"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(22)">删除</a></th>
													<th style="width:65px;"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(23)">使用</a></th>
												</tr>
											</table>
										</div>
										<div id="ss_node_list_table_td" role="tabpanel" aria-labelledby="show_btn1_1" style="display: none;">
											<div id="ss_node_list_table_main" style="width:748px;">
												<table id="ss_node_list_table" style="margin:-1px 0px 0px 0px;" width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable1">
													<tr id="hide_when_folw" height="40px" style="display: none;">
														<th style="width:40px;"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(16)">模式</a></th>
														<th style="width:150px;"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(17)">节点名称</a></th>
														<th style="width:120px;"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(18)">服务器地址</a></th>
														<th style="width:61px;">端口</th>
														<th style="width:86px;"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(19)">延迟评分</a></th>
														<th style="width:33px;"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(21)">编辑</a></th>
														<th style="width:33px;"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(22)">删除</a></th>
														<th style="width:65px;"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(23)">使用</a></th>
													</tr>
												</table>
											</div>
										</div>
										<div id="ss_node_list_table_btn" style="display: none;width: 100%;">
											<table width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable">
												<tr>
													<th style="width:20%;">延迟测试</th>
													<td>
														<select aria-label="测速节点" id="ssconf_basic_test_node" name="ssconf_basic_test_node" style="width:124px;margin:0px 0px 0px 2px;" class="input_option">
														</select>
														<select aria-label="测速目标" id="ssconf_basic_test_domain" name="ssconf_basic_test_domain" style="width:160px;margin:0px 0px 0px 2px;" class="input_option">
															<option class="content_input_fd" value="https://www.google.com.hk/">google</option>
															<option class="content_input_fd" value="https://www.gstatic.com/generate_204">gstatic</option>
														</select>
														<input id="ss_test_clear" class="button_gen" onClick="remove_test()" type="button" value="清空结果"/>
														<input id="ss_test_start" class="ss_btn" onClick="web_test()" type="button" value="开始测试"/>
														<span id="ss_node_test_status" class="ss-table-feedback" role="status" aria-live="polite"></span>
													</td>
												</tr>
											</table>
											<div id="node_return_button" class="ss-node-actions">
												<input id="add_ss_node" class="button_gen" onClick="Add_profile()" type="button" value="添加节点"/>
												<span id="ss_node_status" class="ss-table-feedback" role="status" aria-live="polite"></span>
											</div>
										</div>
										<!--=====tablet_2=====-->
										<div id="tablet_2" role="tabpanel" aria-labelledby="show_btn2" style="display: none;">
											<table style="margin:-1px 0px 0px 0px;" width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable ss-settings-table">
											<colgroup><col class="ss-label-column" /><col /></colgroup>
												<tr id="dns_plan_china">
													<th width="20%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(25)">选择中国 DNS</a></th>
													<td id="dns_plan_china_td">
														<select id="ss_dns_china" name="ss_dns_china" class="input_option" onchange="update_visibility();" >
															<option value="1" selected>运营商DNS【自动获取】</option>
															<option value="2">阿里DNS1【223.5.5.5】</option>
															<option value="3">阿里DNS2【223.6.6.6】</option>
															<option value="4">114DNS1【114.114.114.114】</option>
															<option value="5">114DNS1【114.114.115.115】</option>
															<option value="6">cnnic DNS【1.2.4.8】</option>
															<option value="7">cnnic DNS【210.2.4.8】</option>
															<option value="8">oneDNS1【117.50.11.11】</option>
															<option value="9">oneDNS2【117.50.22.22】</option>
															<option value="10">百度DNS【180.76.76.76】</option>
															<option value="11">DNSpod DNS【119.29.29.29】</option>
															<option value="12">自定义</option>
															<option value="13">SmartDNS</option>
														</select>
														<input type="text" class="input_ss_table" id="ss_dns_china_user" name="ss_dns_china_user" value="">
													</td>
												</tr>
												<tr id="dns_plan_foreign">
													<th width="20%">
														选择外国 DNS<a class="hintstyle ss-hint-tag" href="javascript:void(0);" onclick="openssHint(26)">说明</a>
													</th>
													<td>
														<div class="ss-foreign-dns-controls">
															<select id="ss_foreign_dns" name="ss_foreign_dns" class="input_option" onchange="update_visibility();" >
																<option value="3" selected="">dns2socks</option>
																<option value="4">ss-tunnel</option>
																<option value="1">cdns</option>
																<option value="5">chinadns1</option>
																<option value="2">chinadns2</option>
																<option value="6">https_dns_proxy</option>
																<option value="7">v2ray_dns</option>
																<option value="8">直连</option>
																<option value="9">SmartDNS</option>
																<option value="10">ChinaDNS-NG</option>
															</select>
															<input type="text" class="input_ss_table" id="ss_dns2socks_user" name="ss_dns2socks_user" style="width:160px" placeholder="需端口号如：8.8.8.8:53" value="8.8.8.8:53">
															<input type="text" class="input_ss_table" id="ss_chinadns1_user" name="ss_chinadns1_user" style="width:160px" placeholder="需端口号如：8.8.8.8:53" value="8.8.8.8:53">
															<input type="text" class="input_ss_table" id="ss_chinadns_user" name="ss_chinadns_user" style="width:160px" placeholder="114.114.114.114,8.8.8.8" value="8.8.8.8:53" aria-label="ChinaDNS 上游地址，可用英文逗号分隔">
															<input type="text" class="input_ss_table" id="ss_sstunnel_user" name="ss_sstunnel_user" style="width:160px" placeholder="需端口号如：8.8.8.8:53" value="8.8.8.8:53">
															<input type="text" class="input_ss_table" id="ss_direct_user" name="ss_direct_user" style="width:160px" placeholder="需端口号如：8.8.8.8#53" value="8.8.8.8#53">
														</div>
														<span id="ss_foreign_dns_note"></span>
													</td>
												</tr>
												<tr>
											<th>DNS 劫持<a class="hintstyle ss-hint-tag" href="javascript:void(0);" onclick="openssHint(106)">说明</a></th>
											<td>
												<label class="ss-check-label" for="ss_basic_dns_hijack"><input type="checkbox" id="ss_basic_dns_hijack" name="ss_basic_dns_hijack" checked onclick="verifyFields(this, 1);" />确认启用默认模式（劫持 UDP/53，原 Chromecast 功能）</label>
											</td>
												</tr>
												<tr>
													<th>节点域名解析 DNS<a class="hintstyle ss-hint-tag" href="javascript:void(0);" onclick="openssHint(107)">说明</a></th>
													<td>
														<select id="ss_basic_server_resolver" name="ss_basic_server_resolver" class="input_option" onchange="update_visibility();" >
															<option value="1" selected>运营商DNS【自动获取】</option>
															<option value="2">阿里DNS1【223.5.5.5】</option>
															<option value="3">阿里DNS2【223.6.6.6】</option>
															<option value="4">114DNS1【114.114.114.114】</option>
															<option value="5">114DNS1【114.114.115.115】</option>
															<option value="6">cnnic DNS【1.2.4.8】</option>
															<option value="7">cnnic DNS【210.2.4.8】</option>
															<option value="8">oneDNS1【117.50.11.11】</option>
															<option value="9">oneDNS2【117.50.22.22】</option>
															<option value="10">百度DNS【180.76.76.76】</option>
															<option value="11">DNSpod DNS【119.29.29.29】</option>
															<option value="12">自定义</option>
														</select>
														<input type="text" class="input_ss_table" id="ss_basic_server_resolver_user" name="ss_basic_server_resolver_user" value="">
													</td>
												</tr>
												<tr>
												<th width="20%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(34)">自定义 dnsmasq</a></th>
													<td>
														<textarea placeholder="# 填入自定义的dnsmasq设置，一行一个
# 例如hosts设置：
address=/weibo.com/2.2.2.2
# 防DNS劫持设置：
bogus-nxdomain=220.250.64.18" rows="8" style="width:99%; font-family:'Lucida Console'; font-size:12px;background:#475A5F;color:#FFFFFF;" id="ss_dnsmasq" name="ss_dnsmasq" autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false" title=""></textarea>
													</td>
												</tr>
												<tr id="ss_basic_ssh_bypass_tr">
													<th><label for="ss_basic_ssh_bypass">SSH 端口跳过</label><a class="hintstyle ss-hint-tag" href="javascript:void(0);" onclick="openssHint(121)">说明</a></th>
													<td>
														<div class="ss-inline-fields">
															<label class="ss-check-label"><input type="checkbox" id="ss_basic_ssh_bypass" name="ss_basic_ssh_bypass" value="0" onchange="update_ssh_bypass_form();" />开启</label>
															<label for="ss_basic_ssh_port">目标 TCP 端口</label>
															<input type="text" id="ss_basic_ssh_port" name="ss_basic_ssh_port" class="input_ss_table" value="22" maxlength="5" inputmode="numeric" disabled="disabled" onblur="check_ssh_port_input();" aria-describedby="ss_basic_ssh_port_tip" />
														</div>
														<span id="ss_basic_ssh_port_tip" class="ss-field-error" style="display:none;" role="alert">请输入 1-65535 的单个端口，不要填写前导零。</span>
													</td>
												</tr>
												<tr>
													<th>同步 UDP 与 TCP<a class="hintstyle ss-hint-tag" href="javascript:void(0);" onclick="openssHint(116)">说明</a></th>
													<td>
														<select id="ss_basic_udp_sync" name="ss_basic_udp_sync" class="input_option" onchange="verifyFields(this, 1);update_visibility();">
															<option value="0">关闭</option>
															<option value="2">仅代理 QUIC（低负载，推荐）</option>
															<option value="3">QUIC + Game（含自定义 UDP 端口）</option>
															<option value="1">全量 UDP（高负载）</option>
														</select>
														<span id="ss_basic_udp_sync_hy2_note" class="ss-field-notice" style="display:none;">Hysteria2 在本固件上不支持透明 UDP，当前强制关闭，保存时也会写入关闭。TCP 代理照常；需要 QUIC 或游戏 UDP 代理时请切换到支持的 Xray 节点。</span>
														<span id="ss_basic_udp_sync_vision_note" class="ss-field-notice" style="display:none;">提示：当前 VLESS 流控为普通 xtls-rprx-vision，Xray 会主动拒绝 UDP/443（QUIC）；插件会自动跳过 UDP/443 不进 TPROXY，并由跨模式 filter 守卫拒绝应代理的 QUIC 促浏览器快速回退 TCP，【QUIC+Game/全量UDP】档仍正常代理非 443 UDP。如需尝试代理 QUIC，可勾选下方【QUIC 优先探测，失败自动回退 TCP】，或在客户端流控改选 xtls-rprx-vision-udp443（服务端保持普通 xtls-rprx-vision 即可）。</span>
													</td>
												</tr>
												<tr id="ss_basic_quic_auto_tr" style="display:none;">
													<th><label for="ss_basic_quic_auto">QUIC 优先探测</label><a class="hintstyle ss-hint-tag" href="javascript:void(0);" onclick="openssHint(123)">说明</a></th>
													<td>
														<label class="ss-check-label"><input type="checkbox" id="ss_basic_quic_auto" name="ss_basic_quic_auto" value="0" onchange="apply_hy2_udp_limit();" />开启 QUIC 优先探测，失败自动回退 TCP（VLESS + Vision 节点，含单主出站自定义 JSON）</label>
														<div class="ss-field-help">TCP 保留节点原流控，UDP 内部使用客户端 xtls-rprx-vision-udp443 出站（服务端保持普通 xtls-rprx-vision 即可）；启动先以 TCP 优先，实测 HTTP/3 通过后放行 QUIC，连续失败自动关闭 UDP/443 接管并回退 TCP，Game 端口继续保留代理。</div>
													</td>
												</tr>
												<tr id="ss_basic_udp_sync_game_port_tr" style="display:none;">
													<th>Game Port（UDP）<span class="ss-field-help" style="margin-top:2px;">仅 QUIC+Game 档生效</span></th>
													<td>
														<input type="text" id="ss_basic_udp_sync_game_port" name="ss_basic_udp_sync_game_port" class="input_option" style="width:260px;" maxlength="100" placeholder="如 7777-7778,27015" autocomplete="off" onblur="check_game_port_input();" />
														<span id="ss_basic_udp_sync_game_port_tip" class="ss-field-error" style="display:none;">格式错误：应如 27015,7777-7778（端口1-65535，总槽位≤15，段占2；不能有前导零，写 7777 而非 07777）</span>
														<span class="ss-field-help">游戏的 UDP 端口，单端口或端口段（-），多个用英文逗号隔开；按国内外分流，境外服务器走代理。443 无需填写（QUIC 已默认代理，重复填写亦无碍）。</span>
													</td>
												</tr>
												<tr id="ss_basic_xray_sniffing_tr">
													<th><label for="ss_basic_xray_sniffing">Xray 流量嗅探</label><a class="hintstyle ss-hint-tag" href="javascript:void(0);" onclick="openssHint(122)">说明</a></th>
													<td>
														<label class="ss-check-label"><input type="checkbox" id="ss_basic_xray_sniffing" name="ss_basic_xray_sniffing" value="0" />启用 HTTP / TLS 域名嗅探（仅 Xray 系节点生效）</label>
													</td>
												</tr>

											</table>
										</div>
										<!--=====tablet_3=====-->
										<div id="tablet_3" role="tabpanel" aria-labelledby="show_btn3" style="display: none;">
											<table style="margin:-1px 0px 0px 0px;" width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable ss-settings-table">
											<colgroup><col class="ss-label-column" /><col /></colgroup>
												<tr id="ss_wan_white_ip_tr">
													<th width="20%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(38)">IP/CIDR 白名单</a><span class="ss-th-sub">不走代理的外网 IP/网段</span></th>
													<td>
														<textarea placeholder="# 填入不需要走代理的外网ip地址，一行一个，格式（IP/CIDR）如下
2.2.2.2
3.3.3.3
4.4.4.4/24" cols="50" rows="5" id="ss_wan_white_ip" name="ss_wan_white_ip" style="width:99%; font-family:'Lucida Console'; font-size:12px;background:#475A5F;color:#FFFFFF;" autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false"></textarea>
													</td>
												</tr>
												<tr id="ss_wan_white_domain_tr">
													<th width="20%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(39)">域名白名单</a><span class="ss-th-sub">不走代理的域名</span></th>
													<td>
														<textarea placeholder="# 填入不需要走代理的域名，一行一个，格式如下：
google.com
facebook.com
# 需要清空电脑DNS缓存，才能立即看到效果。" cols="50" rows="5" id="ss_wan_white_domain" name="ss_wan_white_domain" style="width:99%; font-family:'Lucida Console'; font-size:12px;background:#475A5F;color:#FFFFFF;" autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false"></textarea>
													</td>
												</tr>
												<tr id="ss_wan_black_ip_tr">
													<th width="20%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(40)">IP/CIDR 黑名单</a><span class="ss-th-sub">强制走代理的外网 IP/网段</span></th>
													<td>
														<textarea placeholder="# 填入需要强制走代理的外网ip地址，一行一个，格式（IP/CIDR）如下：
5.5.5.5
6.6.6.6
7.7.7.7/8" cols="50" rows="5" id="ss_wan_black_ip" name="ss_wan_black_ip" style="width:99%; font-family:'Lucida Console'; font-size:12px;background:#475A5F;color:#FFFFFF;" autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false"></textarea>
													</td>
												</tr>
												<tr id="ss_wan_black_domain_tr">
													<th width="20%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(41)">域名黑名单</a><span class="ss-th-sub">强制走代理的域名</span></th>
													<td>
														<textarea placeholder="# 填入需要强制走代理的域名，一行一个，格式如下：
baidu.com
taobao.com
# 需要清空电脑DNS缓存，才能立即看到效果。" cols="50" rows="5" id="ss_wan_black_domain" name="ss_wan_black_domain" style="width:99%; font-family:'Lucida Console'; font-size:12px;background:#475A5F;color:#FFFFFF;" autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false"></textarea>
													</td>
												</tr>
											</table>
										</div>
										<div id="tablet_4" role="tabpanel" aria-labelledby="show_btn4" style="display: none;">
											<table style="margin:-1px 0px 0px 0px;" width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable ss-settings-table" >
											<colgroup><col class="ss-label-column" /><col /></colgroup>
												<tr  id="gfw_number">
													<th id="gfw_nu1" width="35%">gfwlist域名数量</th>
													<td id="gfw_nu2">
															<% nvram_get("ipset_numbers"); %>&nbsp;条，最后更新版本：
															<a href="https://github.com/qxzg/Actions/tree/master/fancyss_rules/gfwlist.conf" target="_blank">
																<i><% nvram_get("update_ipset"); %></i>
														</a>
													</td>
												</tr>
												<tr  id="chn_number">
													<th id="chn_nu1" width="35%">大陆白名单IP段数量</th>
												<td id="chn_nu2">
													<p>
														<% nvram_get("chnroute_numbers"); %>&nbsp;行，最后更新版本：
														<a href="https://github.com/qxzg/Actions/tree/master/fancyss_rules/chnroute.txt" target="_blank">
															<i><% nvram_get("update_chnroute"); %></i>
														</a>
													</p>
												</td>
												</tr>
												<tr  id="cdn_number">		
													<th id="cdn_nu1" width="35%">国内域名数量（cdn名单）</th>		
													<td id="cdn_nu2">		
														<p>		
														<% nvram_get("cdn_numbers"); %>&nbsp;条，最后更新版本：		
															<a href="https://github.com/qxzg/Actions/tree/master/fancyss_rules/cdn.txt" target="_blank">		
																<i><% nvram_get("update_cdn"); %></i>		
															</a>		
														</p>		
													</td>		
												</tr>
												<tr id="update_rules">
													<th width="35%"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(44)">规则定时更新任务</a></th>
													<td>
														<select id="ss_basic_rule_update" name="ss_basic_rule_update" class="input_option" onchange="update_visibility();" >
															<option value="0">禁用</option>
															<option value="1">开启</option>
														</select>
														<select id="ss_basic_rule_update_time" name="ss_basic_rule_update_time" class="input_option" title="选择规则列表自动更新时间，更新后将自动重启SS" onchange="update_visibility();" >
															<option value="0">00:00点</option>
															<option value="1">01:00点</option>
															<option value="2">02:00点</option>
															<option value="3">03:00点</option>
															<option value="4">04:00点</option>
															<option value="5">05:00点</option>
															<option value="6">06:00点</option>
															<option value="7">07:00点</option>
															<option value="8">08:00点</option>
															<option value="9">09:00点</option>
															<option value="10">10:00点</option>
															<option value="11">11:00点</option>
															<option value="12">12:00点</option>
															<option value="13">13:00点</option>
															<option value="14">14:00点</option>
															<option value="15">15:00点</option>
															<option value="16">16:00点</option>
															<option value="17">17:00点</option>
															<option value="18">18:00点</option>
															<option value="19">19:00点</option>
															<option value="20">20:00点</option>
															<option value="21">21:00点</option>
															<option value="22">22:00点</option>
															<option value="23">23:00点</option>
														</select>
															&nbsp;
														<span id="update_choose">
															<label><input type="checkbox" id="ss_basic_gfwlist_update">gfwlist</label>
															<label><input type="checkbox" id="ss_basic_chnroute_update">chnroute</label>
															<label><input type="checkbox" id="ss_basic_cdn_update">CDN</label>
														</span>
														<button type="button" class="ss_btn" id="ss_rules_save" onclick="updatelist(1)">保存定时设置</button>
														<button type="button" class="ss_btn" id="ss_rules_update" onclick="updatelist(2)">立即更新全部规则</button>
														<span id="ss_rules_info" role="status"></span>
													</td>
												</tr>
											</table>
										</div>
										<!--====LAN ACL=====-->
										<div id="tablet_5" role="tabpanel" aria-labelledby="show_btn5" style="display: none;">
											<table id="ACL_table" style="margin:-1px 0px 0px 0px;" width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable" >
													<tr>
														<th style="width:180px;">主机IP地址</th>
														<th style="width:160px;">主机别名</th>
														<th style="width:160px;">访问控制</th>
														<th style="width:160px;">目标端口</th>
														<th style="width:60px;">添加/删除</th>
													</tr>
													<tr>
												<td class="ss-acl-ip-cell">
													<div class="ss-acl-ip-control">
														<input type="text" maxlength="15" class="input_15_table" aria-label="主机 IPv4 地址" placeholder="192.168.1.10" id="ss_acl_ip" name="ss_acl_ip" align="left" onkeypress="return validator.isIPAddr(this, event)" autocomplete="off" onClick="hideClients_Block();" autocorrect="off" autocapitalize="off">
												<button type="button" id="pull_arrow" aria-label="选择局域网主机" aria-controls="ClientList_Block" aria-expanded="false" class="ss-acl-ip-trigger" onclick="pullLANIPList(this);" title="<#select_IP#>"><span class="ss-acl-ip-arrow"></span></button>
													</div>
													<div id="ClientList_Block" class="clientlist_dropdown"></div>
														</td>
														<td>
															<input type="text" aria-label="主机别名" id="ss_acl_name" name="ss_acl_name" class="input_ss_table" maxlength="50" style="width:140px;" placeholder="可选" />
														</td>
														<td>
															<select aria-label="访问模式" id="ss_acl_mode" name="ss_acl_mode" style="width:160px;margin:0px 0px 0px 2px;" class="input_option" onchange="set_mode_1(this);">
																<option value="0">不通过代理</option>
																<option value="1" selected="selected">gfwlist模式</option>
																<option value="2">大陆白名单模式</option>
																<option value="3">游戏模式</option>
																<option value="5">全局代理模式</option>
																<option value="6">回国模式</option>
															</select>
														</td>
														<td>
															<select aria-label="目标端口" id="ss_acl_port" name="ss_acl_port" style="width:100%;margin:0;box-sizing:border-box;" class="input_option ss-acl-port">
																<option value="80,443">80,443</option>
																<option value="22,80,443">22,80,443</option>
																<option value="all">all</option>
															</select>
														</td>
														<td style="width:66px">
														<button type="button" id="ss_acl_add" class="button_gen ss-row-action" aria-label="添加访问规则" title="添加访问规则" onclick="addTr()">添加</button>
														</td>
													</tr>
											</table>
											<div id="ss_acl_status" class="ss-table-feedback" role="status" aria-live="polite"></div>
											<div id="ACL_note">
												未添加主机规则时，所有局域网主机使用当前节点模式。添加规则后，其他主机按表格底部的默认规则处理。

											</div>
										</div>
										<!--===== addon =====-->
										<div id="tablet_6" role="tabpanel" aria-labelledby="show_btn6" style="display: none;">
											<table style="margin:-1px 0px 0px 0px;" width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable ss-settings-table" >
											<colgroup><col class="ss-label-column" /><col /></colgroup>
												<tr>
													<th style="width:20%;"><a class="hintstyle" href="javascript:void(0);" onclick="openssHint(24)">导出SS配置</a></th>
													<td>
														<input type="button" class="ss_btn" style="cursor:pointer;" onclick="download_SS_node();" value="导出配置">
														<input type="button" id="ss_clear_button" class="ss_btn" onclick="remove_SS_node();" value="清空配置">
														<span id="ss_clear_info" role="status"></span>
													</td>
												</tr>
												<tr>
													<th style="width:20%;"><label for="ss_file">恢复配置备份</label></th>
													<td>
														<input form="ss_backup_upload" id="ss_file" type="file" name="file" accept=".txt,text/plain"/>
														<img id="loadingicon" style="margin-left:5px;margin-right:5px;display:none;" src="/images/InternetScan.gif"/>
														<input type="button" id="ss_restore_button" class="ss_btn" onclick="upload_ss_backup();" value="恢复配置"/>
														<span id="ss_file_info" role="status"></span>
													</td>
												</tr>
												<tr>
													<th	width="20%">插件定时重启设定（实验）</th>
													<td>
														<select	id="ss_reboot_check" name="ss_reboot_check"	style="margin:0px 0px 0px 2px;"	class="input_option" onchange="status_onchange();" >
															<option	value="0" selected>关闭</option>
															<option	value="1">每天</option>
															<option	value="2">每周</option>
															<option	value="3">每月</option>
															<option	value="4">每隔</option>
															<option	value="5">自定义</option>
														</select>
														<span id="_ss_basic_week_pre" style="display: none;">
															<select	id="ss_basic_week" name="ss_basic_week"	style="margin:0px 0px 0px 2px;"	class="input_option" >
																<option	value="1">一</option>
																<option	value="2">二</option>
																<option	value="3">三</option>
																<option	value="4">四</option>
																<option	value="5">五</option>
																<option	value="6">六</option>
																<option	value="7">日</option>
															</select>
														</span>
														<span id="_ss_basic_day_pre" style="display: none;">
															<select	id="ss_basic_day" name="ss_basic_day" style="margin:0px	0px	0px	2px;" class="input_option" >
																<option	value="1">1日</option>
																<option	value="2">2日</option>
																<option	value="3">3日</option>
																<option	value="4">4日</option>
																<option	value="5">5日</option>
																<option	value="6">6日</option>
																<option	value="7">7日</option>
																<option	value="8">8日</option>
																<option	value="9">9日</option>
																<option	value="10">10日</option>
																<option	value="11">11日</option>
																<option	value="12">12日</option>
																<option	value="13">13日</option>
																<option	value="14">14日</option>
																<option	value="15">15日</option>
																<option	value="16">16日</option>
																<option	value="17">17日</option>
																<option	value="18">18日</option>
																<option	value="19">19日</option>
																<option	value="20">20日</option>
																<option	value="21">21日</option>
																<option	value="22">22日</option>
																<option	value="23">23日</option>
																<option	value="24">24日</option>
																<option	value="25">25日</option>
																<option	value="26">26日</option>
																<option	value="27">27日</option>
																<option	value="28">28日</option>
																<option	value="29">29日</option>
																<option	value="30">30日</option>
																<option	value="31">31日</option>
															</select>
														</span>
														<span id="_ss_basic_inter_pre" style="display: none;">
															<select	id="ss_basic_inter_min"	name="ss_basic_inter_min" style="margin:0px	0px	0px	2px;" class="input_option" >
																<option	value="1">1</option>
																<option	value="5">5</option>
																<option	value="10">10</option>
																<option	value="15">15</option>
																<option	value="20">20</option>
																<option	value="25">25</option>
																<option	value="30">30</option>
															</select>
															<select	id="ss_basic_inter_hour" name="ss_basic_inter_hour"	style="display:	none; margin:0px 0px 0px 2px;" class="input_option"	>
																<option	value="1">1</option>
																<option	value="2">2</option>
																<option	value="3">3</option>
																<option	value="4">4</option>
																<option	value="5">5</option>
																<option	value="6">6</option>
																<option	value="7">7</option>
																<option	value="8">8</option>
																<option	value="9">9</option>
																<option	value="10">10</option>
																<option	value="11">11</option>
																<option	value="12">12</option>
															</select>
															<select	id="ss_basic_inter_day"	name="ss_basic_inter_day" style="display: none;	margin:0px 0px 0px 2px;" class="input_option" >
																<option	value="1">1</option>
																<option	value="2">2</option>
																<option	value="3">3</option>
																<option	value="4">4</option>
																<option	value="5">5</option>
																<option	value="6">6</option>
																<option	value="7">7</option>
																<option	value="8">8</option>
																<option	value="9">9</option>
																<option	value="10">10</option>
																<option	value="11">11</option>
																<option	value="12">12</option>
																<option	value="13">13</option>
																<option	value="14">14</option>
																<option	value="15">15</option>
																<option	value="16">16</option>
																<option	value="17">17</option>
																<option	value="18">18</option>
																<option	value="19">19</option>
																<option	value="20">20</option>
																<option	value="21">21</option>
																<option	value="22">22</option>
																<option	value="23">23</option>
																<option	value="24">24</option>
																<option	value="25">25</option>
																<option	value="26">26</option>
																<option	value="27">27</option>
																<option	value="28">28</option>
																<option	value="29">29</option>
																<option	value="30">30</option>
															</select>
															<select	id="ss_basic_inter_pre"	name="ss_basic_inter_pre" style="margin:0px	0px	0px	2px;" class="input_option" onchange="inter_pre_onchange();"	>
																<option	value="1">分钟</option>
																<option	value="2">小时</option>
																<option	value="3">天</option>
															</select>
														</span>
														<span id="_ss_basic_custom_pre"	style="display:	none;">
															<input type="text" id="ss_basic_custom"	name="ss_basic_custom" class="input_6_table" maxlength="50"	title="填写说明：&#13;此处填写0-23之间任意小时&#13;小时间用逗号间隔，如：&#13;当天的8点、10点、15点则填入：8,10,15" placeholder="8,10,15" style="width:150px;" /> 小时
														</span>
														<span id="_ss_basic_time_pre" style="display: none;">
															<select	id="ss_basic_time_hour"	name="ss_basic_time_hour" style="margin:0px	0px	0px	2px;" class="input_option" >
																<option	value="0">0时</option>
																<option	value="1">1时</option>
																<option	value="2">2时</option>
																<option	value="3">3时</option>
																<option	value="4">4时</option>
																<option	value="5">5时</option>
																<option	value="6">6时</option>
																<option	value="7">7时</option>
																<option	value="8">8时</option>
																<option	value="9">9时</option>
																<option	value="10">10时</option>
																<option	value="11">11时</option>
																<option	value="12">12时</option>
																<option	value="13">13时</option>
																<option	value="14">14时</option>
																<option	value="15">15时</option>
																<option	value="16">16时</option>
																<option	value="17">17时</option>
																<option	value="18">18时</option>
																<option	value="19">19时</option>
																<option	value="20">20时</option>
																<option	value="21">21时</option>
																<option	value="22">22时</option>
																<option	value="23">23时</option>
															</select>
															<select	id="ss_basic_time_min" name="ss_basic_time_min"	style="margin:0px 0px 0px 2px;"	class="input_option" >
																<option	value="0">0分</option>
																<option	value="1">1分</option>
																<option	value="2">2分</option>
																<option	value="3">3分</option>
																<option	value="4">4分</option>
																<option	value="5">5分</option>
																<option	value="6">6分</option>
																<option	value="7">7分</option>
																<option	value="8">8分</option>
																<option	value="9">9分</option>
																<option	value="10">10分</option>
																<option	value="11">11分</option>
																<option	value="12">12分</option>
																<option	value="13">13分</option>
																<option	value="14">14分</option>
																<option	value="15">15分</option>
																<option	value="16">16分</option>
																<option	value="17">17分</option>
																<option	value="18">18分</option>
																<option	value="19">19分</option>
																<option	value="20">20分</option>
																<option	value="21">21分</option>
																<option	value="22">22分</option>
																<option	value="23">23分</option>
																<option	value="24">24分</option>
																<option	value="25">25分</option>
																<option	value="26">26分</option>
																<option	value="27">27分</option>
																<option	value="28">28分</option>
																<option	value="29">29分</option>
																<option	value="30">30分</option>
																<option	value="31">31分</option>
																<option	value="32">32分</option>
																<option	value="33">33分</option>
																<option	value="34">34分</option>
																<option	value="35">35分</option>
																<option	value="36">36分</option>
																<option	value="37">37分</option>
																<option	value="38">38分</option>
																<option	value="39">39分</option>
																<option	value="40">40分</option>
																<option	value="41">41分</option>
																<option	value="42">42分</option>
																<option	value="43">43分</option>
																<option	value="44">44分</option>
																<option	value="45">45分</option>
																<option	value="46">46分</option>
																<option	value="47">47分</option>
																<option	value="48">48分</option>
																<option	value="49">49分</option>
																<option	value="50">50分</option>
																<option	value="51">51分</option>
																<option	value="52">52分</option>
																<option	value="53">53分</option>
																<option	value="54">54分</option>
																<option	value="55">55分</option>
																<option	value="56">56分</option>
																<option	value="57">57分</option>
																<option	value="58">58分</option>
																<option	value="59">59分</option>
															</select>
														</span>
														<span id="_ss_basic_send_text" style="display: none;">重启插件</span>
														<button type="button" class="ss_btn" id="ss_schedule_save" onclick="set_cron(1)">保存定时重启</button>
														<span id="ss_schedule_save_info" role="status"></span>
													</td>
												</tr>
												<tr>
													<th>插件触发重启设定（实验）</th>
													<td>
														<select	id="ss_basic_tri_reboot_time" name="ss_basic_tri_reboot_time" style="margin:0px	0px	0px	2px;" class="input_option" onchange="update_visibility();">
															<option	value="0" selected>关闭</option>
															<option	value="2">每隔2分钟</option>
															<option	value="5">每隔5分钟</option>
															<option	value="10">每隔10分钟</option>
															<option	value="15">每隔15分钟</option>
															<option	value="20">每隔20分钟</option>
															<option	value="25">每隔25分钟</option>
															<option	value="30">每隔30分钟</option>
														</select>
														<span id="ss_basic_tri_reboot_time_note">解析服务器IP，如果发生变更，则重启</span>
														<select	id="ss_basic_tri_reboot_policy" name="ss_basic_tri_reboot_policy" style="margin:0px 0px 0px 2px;" class="input_option" >
															<option	value="1" selected>整个插件</option>
															<option	value="2">dnsmasq</option>
														</select>
														<button type="button" class="ss_btn" id="ss_trigger_save" onclick="set_cron(2)">保存触发条件</button>
														<span id="ss_trigger_save_info" role="status"></span>
													</td>
												</tr>
												<tr>
													<th>替换为 dnsmasq-fastlookup<a class="hintstyle ss-hint-tag" href="javascript:void(0);" onclick="openssHint(105)">说明</a></th>
													<td>
														<select	id="ss_basic_dnsmasq_fastlookup" name="ss_basic_dnsmasq_fastlookup" style="margin:0px 0px 0px 2px;" class="input_option" onchange="update_visibility();">
															<option	value="0" selected>【0】不替换</option>
															<option	value="1">【1】插件开启后替换，插件关闭后恢复原版dnsmasq</option>
															<option	value="2">【2】在用到cdn.conf时替换，插件关闭后恢复原版dnsmasq</option>
															<option	value="3">【3】插件开启后替换，插件关闭后保持替换，不恢复原版dnsmasq</option>
														</select>
													</td>
												</tr>
											</table>
										</div>
										<!--log_content-->
										<div id="tablet_7" role="tabpanel" aria-labelledby="show_btn7" style="display: none;">
												<div id="log_content" style="margin-top:-1px;display:none;overflow:hidden;outline: 1px solid #222;">
												<select id="ss_log_source" class="input_option" aria-label="日志来源" onchange="get_log()"><option value="apply">最近启停</option><option value="firmware">最近命令</option></select>
												<button type="button" class="ss_btn" onclick="get_log()">重新读取</button> <span id="ss_log_info" role="status"></span>
													<textarea cols="63" rows="36" wrap="off" readonly="readonly" id="log_content1" style="width:97%; padding-left:4px; padding-right:37px; border:0px solid #222; font-family:'Lucida Console'; font-size:11px; background:#475A5F; color:#FFFFFF;outline:none;overflow-x:hidden;" autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false"></textarea>
												</div>
										</div>		

										<div class="apply_gen" id="loading_icon">
											<img id="loadingIcon" style="display:none;" src="/images/InternetScan.gif">
										</div>
										<div id="ss_basic_retired_node_note" class="ss-field-help" style="display:none;" role="status">koolgame 节点已退役，只能在节点管理中删除。请选择普通节点后再保存或应用。</div>
										<div id="apply_button" class="apply_gen">
											<input id="ss_basic_save" class="button_gen" type="button" onclick="save()" value="保存并应用">
											<!--<input class="button_gen" type="button" onclick="save(1)" value="保存">-->
										</div>
										<div id="warn_msg_1" style="display: none;text-align:center; line-height: 4em;"><i></i></div>
										<div id="warn_msg_2" style="display: none;text-align:center; line-height: 4em;"><i></i></div>
									</td>
								</tr>
							</table>
						</div>
					</td>
				</tr>
			</table>
		<!--=====End of Main Content=====-->
		</td>
		<td width="10" align="center" valign="top"></td>
	</tr>
</table>
</form>
<div id="footer"></div>
</body>
</html>
