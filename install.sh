#!/bin/sh
# wansense install.sh - 在路由器上执行的安装器
# 用法: install.sh <payload_dir>
set -e

PAYLOAD="${1:-}"
if [ -z "$PAYLOAD" ] || [ ! -d "$PAYLOAD" ]; then
	echo "usage: install.sh <payload_dir>" >&2
	exit 1
fi

SHARE=/usr/share/wansense
echo "[1/7] 准备目录"
mkdir -p "$SHARE/prefixes" "$SHARE/db" "$SHARE/scripts"

echo "[2/7] 安装脚本"
cp "$PAYLOAD/scripts/"*.sh "$SHARE/scripts/" 2>/dev/null || true
[ -f "$PAYLOAD/scripts/decide.lua" ] && cp "$PAYLOAD/scripts/decide.lua" "$SHARE/decide.lua"
chmod +x "$SHARE/scripts/"*.sh

echo "[3/7] 安装 init.d"
cp "$PAYLOAD/etc/init.d/wansense" /etc/init.d/wansense
chmod +x /etc/init.d/wansense

echo "[4/7] 写入 UCI 默认配置（保留已有）"
if [ ! -f /etc/config/wansense ]; then
	cp "$PAYLOAD/etc/config/wansense" /etc/config/wansense
	echo "  已写入默认配置"
else
	echo "  检测到已有 /etc/config/wansense，跳过（保留用户配置）"
fi

echo "[5/7] 安装 LuCI 插件"
mkdir -p /usr/lib/lua/luci/controller /www/luci-static/resources/view/wansense
cp "$PAYLOAD/usr/lib/lua/luci/controller/wansense.lua" /usr/lib/lua/luci/controller/
cp "$PAYLOAD/www/luci-static/resources/view/wansense/status.js" \
	/www/luci-static/resources/view/wansense/status.js

echo "[6/7] 安装依赖"
opkg update >/dev/null 2>&1 || true
for pkg in ipset ip-route lua-cjson ip-full; do
	if opkg status "$pkg" >/dev/null 2>&1; then
		echo "  $pkg 已安装"
	else
		if opkg install "$pkg" >/dev/null 2>&1; then
			echo "  已安装 $pkg"
		else
			echo "  WARN: $pkg 安装失败（可能影响功能）"
		fi
	fi
done
[ -d /www/luci-static/resources/view ] || true

echo "[7/7] 启动服务"
/etc/init.d/wansense restart
echo "========================================"
echo "wansense 安装完成"
echo "  数据目录: $SHARE"
echo "  日志:     $SHARE/wansense.log"
echo "  LuCI:     网络 -> 多 WAN 智能选路"
echo "  首次全链后台运行中，稍后查看日志"
echo "========================================"
rm -rf "$PAYLOAD"
