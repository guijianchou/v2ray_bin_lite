#!/bin/sh

# This fork has no online package channel. Upstream tarballs would undo local
# fixes (including verified AnyTLS) and restore retired subscription features.
# Keep the old entry point as a refusal for firmware/bookmarked callers.
echo '当前版本使用本地维护的离线安装包，不支持从上游整包在线覆盖。'
echo '请在软件中心使用本项目的新版本离线包升级；规则和核心更新仍可正常使用。'
exit 1
