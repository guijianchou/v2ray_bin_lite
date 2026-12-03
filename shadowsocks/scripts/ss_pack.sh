#!/bin/sh

# shadowsocks script for AM380 merlin firmware
# by sadog (sadoneli@gmail.com) from koolshare.cn

TARGET_BIN=$(cat /koolshare/ss/binaries.list) || exit 1
[ -n "$TARGET_BIN" ] || exit 1
for binary in $TARGET_BIN; do
	if [ ! -f "/koolshare/bin/$binary" ];then
		echo "缺少 $binary，不能生成完整安装包。"
		exit 1
	fi
done

rm -rf /tmp/shadowsocks*

echo "开始打包..."
echo "请等待一会儿..."

cd /tmp
mkdir shadowsocks
mkdir shadowsocks/bin
mkdir shadowsocks/scripts
mkdir shadowsocks/webs
mkdir shadowsocks/res

TARGET_FOLDER=/tmp/shadowsocks
cp /koolshare/scripts/ss_install.sh $TARGET_FOLDER/install.sh
cp /koolshare/scripts/uninstall_shadowsocks.sh $TARGET_FOLDER/uninstall.sh
# 升级会删除旧脚本；重打包仍过滤退役项，防止手动恢复的文件重新分发。
copy_plugin_scripts(){
	for script in /koolshare/scripts/ss_*; do
		[ -f "$script" ] || continue
		case "${script##*/}" in
			ss_install.sh|ss_fix_conf.sh|ss_lb_config.sh|ss_udp_status.sh|ss_online_update.sh) continue ;;
		esac
		cp "$script" "$TARGET_FOLDER/scripts/" || return 1
	done
}
copy_plugin_scripts || exit 1
for binary in $TARGET_BIN; do
	cp "/koolshare/bin/$binary" "$TARGET_FOLDER/bin/" || exit 1
done
cp /koolshare/webs/Main_Ss_Content.asp $TARGET_FOLDER/webs/
cp /koolshare/webs/Main_SsLocal_Content.asp $TARGET_FOLDER/webs/
cp /koolshare/res/icon-shadowsocks.png $TARGET_FOLDER/res/
cp /koolshare/res/ss-menu.js $TARGET_FOLDER/res/
cp /koolshare/res/all.png $TARGET_FOLDER/res/
cp /koolshare/res/gfw.png $TARGET_FOLDER/res/
cp /koolshare/res/chn.png $TARGET_FOLDER/res/
cp /koolshare/res/game.png $TARGET_FOLDER/res/
cp /koolshare/res/shadowsocks.css $TARGET_FOLDER/res/
cp /koolshare/res/ss-tables.css $TARGET_FOLDER/res/
cp /koolshare/res/ss_proc_status.htm $TARGET_FOLDER/res/
cp -rf /koolshare/res/layer $TARGET_FOLDER/res/
cp -r /koolshare/ss $TARGET_FOLDER/
rm -rf $TARGET_FOLDER/ss/*.json

tar -czv -f /tmp/shadowsocks.tar.gz shadowsocks/
rm -rf $TARGET_FOLDER
echo "打包完毕！"
