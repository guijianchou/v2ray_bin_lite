<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN" "http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd">
<html lang="zh-CN" xmlns="http://www.w3.org/1999/xhtml">
<head>
<meta http-equiv="X-UA-Compatible" content="IE=Edge">
<meta http-equiv="Content-Type" content="text/html; charset=utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<meta HTTP-EQUIV="Pragma" CONTENT="no-cache">
<meta HTTP-EQUIV="Expires" CONTENT="-1">
<link rel="shortcut icon" href="images/favicon.png">
<link rel="icon" href="images/favicon.png">
<title>Shadowsocks · SOCKS5 代理</title>
<link rel="stylesheet" type="text/css" href="index_style.css">
<link rel="stylesheet" type="text/css" href="form_style.css">
<link rel="stylesheet" type="text/css" href="css/element.css">
<link rel="stylesheet" type="text/css" href="/res/shadowsocks.css">
<script type="text/javascript" src="/state.js"></script>
<script type="text/javascript" src="/popup.js"></script>
<script type="text/javascript" src="/help.js"></script>
<script type="text/javascript" src="/validator.js"></script>
<script type="text/javascript" src="/js/jquery.js"></script>
<script type="text/javascript" src="/general.js"></script>
<script type="text/javascript" src="/switcherplugin/jquery.iphone-switch.js"></script>
<script type="text/javascript" src="/dbconf?p=ss&v=<% uptime(); %>"></script>
<script language="JavaScript" type="text/javascript" src="/client_function.js"></script>
<script type="text/javascript" src="/res/ss-menu.js"></script>
<script>
var localBusy = false;
var logTimer;
var logSerial = 0;
var logFailures = 0;
var logDeadline;
var submitId = "";
var params = ["ss_local_server", "ss_local_port", "ss_local_password", "ss_local_method", "ss_local_timeout", "ss_local_proxyport", "ss_local_v2ray_plugin", "ss_local_v2ray_plugin_opts", "ss_local_acl"];

function init() {
	show_menu(menu_hook);
	conf2obj();
	update_visibility();
}

function localStatus(message, failed) {
	var status = E("local_status");
	status.textContent = message;
	status.className = failed ? "ss-field-error" : "ss-field-help";
}

function fieldError(id, message) {
	var field = E(id);
	field.setAttribute("aria-invalid", "true");
	field.setAttribute("aria-describedby", "local_status");
	localStatus(message, true);
	field.focus();
	return false;
}

function validateLocal() {
	for (var i = 0; i < params.length; i++) {
		var field = E(params[i]);
		if (field.getAttribute("aria-invalid")) {
			field.removeAttribute("aria-invalid");
			field.removeAttribute("aria-describedby");
		}
	}
	if (!E("ss_local_enable").checked) return true;
	var plugin = E("ss_local_v2ray_plugin").value;
	if (plugin != "0" && plugin != "2") {
		return fieldError("ss_local_v2ray_plugin", "当前安装包不提供 v2ray-plugin，请选择 simple-obfs 或关闭插件。");
	}
	if (!/\S/.test(E("ss_local_server").value)) return fieldError("ss_local_server", "请填写 Shadowsocks 服务器地址。");
	var ports = ["ss_local_port", "ss_local_proxyport"];
	for (var p = 0; p < ports.length; p++) {
		var value = E(ports[p]).value;
		if (!/^[1-9]\d{0,4}$/.test(value) || Number(value) > 65535) {
			return fieldError(ports[p], (p ? "本地端口" : "服务器端口") + "应为 1 至 65535 的整数。");
		}
	}
	if (!E("ss_local_password").value) return fieldError("ss_local_password", "请填写服务器密码。");
	var timeout = E("ss_local_timeout").value;
	if (!/^[1-9]\d{0,9}$/.test(timeout) || Number(timeout) > 2147483647) return fieldError("ss_local_timeout", "连接超时时间应为 1 至 2147483647 之间的整数，单位为秒。");
	if (plugin == "2" && !/\S/.test(E("ss_local_v2ray_plugin_opts").value)) return fieldError("ss_local_v2ray_plugin_opts", "请填写 simple-obfs 参数，例如 obfs=http。");
	return true;
}

function save() {
	if (localBusy || !validateLocal()) return false;
	var dbus = {};
	for (var i = 0; i < params.length; i++) dbus[params[i]] = E(params[i]).value;
	dbus.SystemCmd = "ss_socks5.sh";
	dbus.action_mode = " Refresh ";
	dbus.current_page = "Main_SsLocal_Content.asp";
	dbus.ss_local_enable = E("ss_local_enable").checked ? "1" : "0";
	submitId = (new Date()).getTime().toString(36) + "-" + Math.floor(Math.random() * 16777216).toString(36);
	dbus.ss_local_submit_id = submitId;
	push_data(dbus);
	return false;
}

function setLocalBusy(busy) {
	localBusy = busy;
	E("cmdBtn").disabled = busy;
	E("cmdBtn").value = busy ? "正在应用…" : "应用设置";
}

function push_data(obj) {
	clearTimeout(logTimer);
	var serial = ++logSerial;
	setLocalBusy(true);
	setLocalLog(false);
	E("log_content3").value = "";
	E("local_log_buttons").hidden = true;
	E("local_retry").hidden = true;
	localStatus("正在提交 SOCKS5 设置…");
	$.ajax({
		type: "POST", url: "/applydb.cgi?p=ss", dataType: "text", timeout: 30000,
		data: $.param(obj),
		success: function() {
			if (serial != logSerial) return;
			E("local_log_buttons").hidden = false;
			startLocalPolling();
		},
		error: function() {
			if (serial != logSerial) return;
			setLocalBusy(false);
			E("local_log_buttons").hidden = false;
			E("local_retry").hidden = false;
			localStatus("未收到路由器确认。可重试读取日志，检查这次应用的结果。", true);
		}
	});
}

function conf2obj() {
	E("ss_local_enable").checked = db_ss.ss_local_enable == "1";
	for (var i = 0; i < params.length; i++) {
		if (db_ss[params[i]] !== undefined && db_ss[params[i]] !== "") E(params[i]).value = db_ss[params[i]];
	}
}

function update_visibility() {
	showhide("ss_v2ray_plugin_opts", E("ss_local_v2ray_plugin").value != "0");
	showhide("ss_local_plugin_note", E("ss_local_v2ray_plugin").value == "1");
	E("local_switch_text").textContent = E("ss_local_enable").checked ? "启用" : "关闭";
}

function toggleLocalPassword() {
	var field = E("ss_local_password"), show = field.type == "password";
	field.type = show ? "text" : "password";
	E("local_password_btn").textContent = show ? "隐藏" : "显示";
	E("local_password_btn").setAttribute("aria-label", show ? "隐藏密码" : "显示密码");
}

function setLocalLog(open) {
	E("local_log").hidden = !open;
	E("local_log_btn").setAttribute("aria-expanded", open ? "true" : "false");
	E("local_log_btn").textContent = open ? "收起日志" : "查看日志";
}

function startLocalPolling() {
	setLocalBusy(true);
	clearTimeout(logTimer);
	E("local_retry").hidden = true;
	logFailures = 0;
	logDeadline = (new Date()).getTime() + 120000;
	localStatus("正在等待路由器执行结果…");
	get_realtime_log(++logSerial);
}

function get_realtime_log(serial) {
	if (serial != logSerial) return;
	function again() {
		if (serial != logSerial) return;
		if (logFailures >= 3 || (new Date()).getTime() >= logDeadline) {
			setLocalBusy(false);
			E("local_retry").hidden = false;
			localStatus("暂时无法确认结果。请检查连接，再重试读取日志。", true);
		} else {
			logTimer = setTimeout(function() { get_realtime_log(serial); }, 1000);
		}
	}
	$.ajax({
		url: "/cmdRet_check.htm", dataType: "text", cache: false, timeout: 5000,
		error: function() { logFailures++; again(); },
		success: function(response) {
			if (serial != logSerial) return;
			logFailures = 0;
			// The firmware log is shared. Ignore records from older or unrelated commands.
			var key = "SS_LOCAL " + submitId + " ";
			var begin = response.indexOf(key + "BEGIN");
			if (begin < 0) { again(); return; }
			var lines = response.slice(begin).replace(/\r/g, "").split("\n");
			var result = "", content = [];
			for (var i = 1; i < lines.length; i++) {
				if (lines[i] == key + "OK" || lines[i] == key + "ERROR") {
					result = lines[i].slice(key.length); break;
				}
				content.push(lines[i]);
			}
			E("log_content3").value = content.join("\n");
			if (!result) { again(); return; }
			setLocalBusy(false);
			localStatus(result == "OK" ? "SOCKS5 设置已应用。" : "SOCKS5 设置应用失败，请查看日志。", result != "OK");
			if (result != "OK") setLocalLog(true);
		}
	});
}
</script>
<style type="text/css">
#local_settings .ss-local-wide { width: min(100%, 300px); max-width: 100%; }
#local_settings .ss-local-number { width: 112px; }
#local_settings select { width: 200px; }
.ss-local-line { display: flex; flex-wrap: wrap; align-items: center; gap: 8px; }
#local_settings input:focus, .ss-local-actions button:focus, .ss-local-line button:focus { outline: 2px solid var(--ss-accent-hi); outline-offset: 2px; }
.ss-local-actions { display: flex; flex-wrap: wrap; align-items: center; gap: 10px; margin: 14px 0 0; }
.ss-local-actions [hidden], #local_log[hidden] { display: none !important; }
#local_log textarea { width: 100%; min-height: 8em; box-sizing: border-box; resize: vertical; font-family: var(--ss-mono); }
.ss-local-line input[type="checkbox"] { width: 18px; height: 18px; }
#local_status { min-height: 1.5em; }
</style>
</head>
<body class="ss-plugin-page" onload="init();">
	<div id="TopBanner"></div>
	<div id="Loading" class="popup_bg"></div>
	<iframe name="hidden_frame" id="hidden_frame" src="" width="0" height="0" frameborder="0"></iframe>
	<input type="hidden" name="current_page" value="Main_SsLocal_Content.asp">
	<input type="hidden" name="next_page" value="Main_SsLocal_Content.asp">
	<input type="hidden" name="group_id" value="">
	<input type="hidden" name="modified" value="0">
	<input type="hidden" name="action_mode" value="">
	<input type="hidden" name="action_script" value="">
	<input type="hidden" name="action_wait" value="8">
	<input type="hidden" name="first_time" value="">
	<input type="hidden" name="preferred_lang" id="preferred_lang" value="<% nvram_get("preferred_lang"); %>">
	<input type="hidden" name="SystemCmd" value="">
	<input type="hidden" name="firmver" value="<% nvram_get("firmver"); %>">
	<table class="content" align="center" cellpadding="0" cellspacing="0">
		<tr>
			<td width="17">&nbsp;</td>
			<td valign="top" width="202">
				<div id="mainMenu"></div>
				<div id="subMenu"></div>
			</td>
			<td valign="top"><div id="tabMenu" class="submenuBlock"></div>
				<table width="98%" border="0" align="left" cellpadding="0" cellspacing="0">
					<tr>
						<td align="left" valign="top">
							<table width="760px" border="0" cellpadding="5" cellspacing="0" bordercolor="#6b8fa3" class="FormTitle" id="FormTitle">
								<tr>
									<td bgcolor="#4D595D" colspan="3" valign="top"><div>&nbsp;</div>
										<div class="formfonttitle">Shadowsocks · SOCKS5 代理</div>
										<div style="margin-left:5px;margin-top:10px;margin-bottom:10px"><img src="/images/New_ui/export/line_export.png"></div>
										<p class="SimpleNote">使用独立的 Shadowsocks 账号提供 SOCKS5 服务。客户端连接路由器的局域网地址和下方的本地端口。</p>
										<div style="margin-left:5px;margin-top:10px;margin-bottom:10px"><img src="/images/New_ui/export/line_export.png"></div>
										<table width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable ss-settings-table" id="local_settings">
											<colgroup><col class="ss-label-column"><col></colgroup>
											<thead>
												<tr>
													<td colspan="2">SOCKS5 设置</td>
												</tr>
											</thead>
                                        	<tr>
    <th scope="row"><label for="ss_local_enable">SOCKS5 服务</label></th>
                                            <td><label class="ss-local-line"><input id="ss_local_enable" type="checkbox" onchange="update_visibility()"><span id="local_switch_text">关闭</span></label></td>
                                        	</tr>
											<tr>
												<th scope="row"><label for="ss_local_server">服务器地址</label></th>
												<td>
													<input type="text" class="input_ss_table ss-local-wide" id="ss_local_server" name="ss_local_server" maxlength="100" value="">
												</td>
											</tr>
											<tr>
												<th scope="row"><label for="ss_local_port">服务器端口</label></th>
												<td>
													<input type="text" class="input_ss_table ss-local-number" id="ss_local_port" inputmode="numeric" name="ss_local_port" maxlength="100" value="">
												</td>
											</tr>
											<tr>
												<th scope="row"><label for="ss_local_password">密码</label></th>
													<td>
														<span class="ss-local-line"><input type="password" class="input_ss_table ss-local-wide" id="ss_local_password" name="ss_local_password" autocomplete="off" value=""><button type="button" class="ss_btn" id="local_password_btn" aria-label="显示密码" aria-controls="ss_local_password" onclick="toggleLocalPassword()">显示</button></span>
												</td>
											</tr>
											<tr>
												<th scope="row"><label for="ss_local_method">加密方法</label></th>
												<td>
													<select id="ss_local_method" name="ss_local_method" class="input_option">
														<option value="rc4-md5">rc4-md5</option>
														<option value="aes-128-gcm">aes-128-gcm</option>
														<option value="aes-192-gcm">aes-192-gcm</option>
														<option value="aes-256-gcm">aes-256-gcm</option>
														<option value="aes-128-cfb">aes-128-cfb</option>
														<option value="aes-192-cfb">aes-192-cfb</option>
														<option value="aes-256-cfb" selected>aes-256-cfb</option>
														<option value="aes-128-ctr">aes-128-ctr</option>
														<option value="aes-192-ctr">aes-192-ctr</option>
														<option value="aes-256-ctr">aes-256-ctr</option>
														<option value="camellia-128-cfb">camellia-128-cfb</option>
														<option value="camellia-192-cfb">camellia-192-cfb</option>
														<option value="camellia-256-cfb">camellia-256-cfb</option>
														<option value="bf-cfb">bf-cfb</option>
														<option value="salsa20">salsa20</option>
														<option value="chacha20">chacha20</option>
														<option value="chacha20-poly1305">chacha20-poly1305</option>
														<option value="chacha20-ietf">chacha20-ietf</option>
														<option value="chacha20-ietf-poly1305">chacha20-ietf-poly1305</option>
													</select>
												</td>
											</tr>
											<tr>
												<th scope="row"><label for="ss_local_timeout">连接超时</label></th>
												<td>
													<input type="text" class="input_ss_table ss-local-number" id="ss_local_timeout" inputmode="numeric" name="ss_local_timeout" maxlength="100" value="600"> 秒
												</td>
											</tr>
											<tr>
												<th scope="row"><label for="ss_local_proxyport">本地端口</label></th>
												<td>
													<input type="text" class="input_ss_table ss-local-number" id="ss_local_proxyport" inputmode="numeric" name="ss_local_proxyport" maxlength="100" value="1082">
												</td>
											</tr>
											<tr id="ss_v2ray_plugin">
												<th scope="row"><label for="ss_local_v2ray_plugin">传输插件</label></th>
												<td>
													<select id="ss_local_v2ray_plugin" name="ss_local_v2ray_plugin" class="input_option"  onchange="update_visibility();" >
														<option class="content_input_fd" value="0">关闭</option>
														<option class="content_input_fd" value="1" disabled>v2ray-plugin（此安装包不支持）</option>
														<option class="content_input_fd" value="2">simple-obfs</option>														
													</select>
<span id="ss_local_plugin_note" class="ss-field-help" style="display:none">已保存的 v2ray-plugin 配置无法启动，请明确选择支持的插件后保存。</span>
												</td>
											</tr>
											<tr id="ss_v2ray_plugin_opts">
												<th scope="row"><label for="ss_local_v2ray_plugin_opts">插件参数</label></th>
												<td>
													<input type="text" name="ss_local_v2ray_plugin_opts" id="ss_local_v2ray_plugin_opts" placeholder="obfs=http;obfs-host=example.com" class="input_ss_table ss-local-wide" maxlength="100" value="">
												</td>
											</tr>
											<tr id="acl_support">
												<th scope="row"><label for="ss_local_acl">访问规则</label></th>
												<td>
													<select name="ss_local_acl" id="ss_local_acl" class="input_option">
														<option value="0" selected>不使用</option>
														<option value="1">仅代理 GFWList 目标</option>
														<option value="2">绕过中国大陆地址</option>
													</select>
												</td>
											</tr>
										</table>
										<div class="ss-local-actions">
                                            <input class="button_gen" id="cmdBtn" onclick="save()" type="button" value="应用设置">
                                            <span id="local_log_buttons" hidden>
                                                <button type="button" class="ss_btn" id="local_log_btn" aria-controls="local_log" aria-expanded="false" onclick="setLocalLog(E('local_log').hidden)">查看日志</button>
                                                <button type="button" class="ss_btn" id="local_retry" hidden onclick="startLocalPolling()">重试读取日志</button>
                                            </span>
                                        </div>
                                        <p id="local_status" class="ss-field-help" role="status" aria-live="polite"></p>
                                        <div id="local_log" hidden><textarea id="log_content3" readonly aria-label="本次 SOCKS5 应用日志" spellcheck="false"></textarea></div>
										<div style="margin-left:5px;margin-top:10px;margin-bottom:10px"><img src="/images/New_ui/export/line_export.png"></div>
									</td>
								</tr>
							</table>
						</td>
					</tr>
				</table>
			</td>
			<td width="10" align="center" valign="top"></td>
		</tr>
	</table>
<div id="footer"></div>
</body>
</html>

