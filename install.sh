#!/bin/sh
# smartwan install.sh - 在路由器上执行的安装器（防御版：任一步骤失败都继续并打印原因）
# 用法: install.sh <payload_dir>
# 说明: 不用 set -e，每步显式检查；失败只告警不中断，最后汇总。

PAYLOAD="${1:-}"
if [ -z "$PAYLOAD" ] || [ ! -d "$PAYLOAD" ]; then
	echo "usage: install.sh <payload_dir>" >&2
	exit 1
fi

SHARE=/usr/share/smartwan
FAILS=0
step() { echo "[$1/7] $2"; }
ok()   { echo "  OK: $1"; }
bad()  { echo "  FAIL: $1" >&2; FAILS=$((FAILS+1)); }

echo "=== smartwan 安装开始 $(date) ==="

step 1 "准备目录"
if mkdir -p "$SHARE/prefixes" "$SHARE/db" "$SHARE/scripts"; then ok "$SHARE"; else bad "创建目录失败"; fi

step 2 "安装脚本"
if cp "$PAYLOAD/scripts/"*.sh "$SHARE/scripts/" 2>/dev/null; then ok "脚本拷贝"; else bad "脚本拷贝失败"; fi
if [ -f "$PAYLOAD/scripts/decide.lua" ]; then
	cp "$PAYLOAD/scripts/decide.lua" "$SHARE/decide.lua" && ok "decide.lua" || bad "decide.lua 拷贝失败"
fi
chmod +x "$SHARE/scripts/"*.sh 2>/dev/null && ok "chmod" || bad "chmod 失败"

step 3 "安装 init.d"
if cp "$PAYLOAD/etc/init.d/smartwan" /etc/init.d/smartwan; then
	chmod +x /etc/init.d/smartwan && ok "/etc/init.d/smartwan"
else
	bad "init.d 拷贝失败"
fi

step 4 "写入 UCI 默认配置（保留已有）"
if [ ! -f /etc/config/smartwan ]; then
	if cp "$PAYLOAD/etc/config/smartwan" /etc/config/smartwan; then ok "已写入默认配置"; else bad "UCI 配置写入失败"; fi
else
	ok "检测到已有 /etc/config/smartwan，跳过（保留用户配置）"
fi

step 5 "安装 LuCI 插件"
if mkdir -p /usr/lib/lua/luci/controller /www/luci-static/resources/view/smartwan; then
	if cp "$PAYLOAD/usr/lib/lua/luci/controller/smartwan.lua" /usr/lib/lua/luci/controller/ \
		&& cp "$PAYLOAD/www/luci-static/resources/view/smartwan/status.js" /www/luci-static/resources/view/smartwan/status.js; then
		ok "LuCI controller + view 已安装"
	else
		bad "LuCI 文件拷贝失败"
	fi
else
	bad "LuCI 目录创建失败"
fi

step 6 "安装依赖"
opkg update 2>/dev/null | tail -1
for pkg in ipset ip-route lua-cjson ip-full; do
	if opkg status "$pkg" >/dev/null 2>&1; then
		ok "$pkg 已安装"
	else
		if opkg install "$pkg" >/dev/null 2>&1; then
			ok "已安装 $pkg"
		else
			# 再试一次, 打印真实错误
			if opkg install "$pkg" 2>&1 | tail -3; then
				ok "已安装 $pkg(重试)"
			else
				bad "$pkg 安装失败(不影响核心, 可能缺 ipset/ip route)"
			fi
		fi
	fi
done

step 7 "启动服务"
if /etc/init.d/smartwan restart; then
	ok "服务已启动"
else
	bad "服务启动失败, 查看: /usr/share/smartwan/smartwan.log"
fi

# 刷新 LuCI 菜单缓存（装完看不到界面的头号原因）
echo "[+] 刷新 LuCI 缓存"
rm -f /tmp/luci-indexcache* 2>/dev/null
[ -f /etc/init.d/uhttpd ] && /etc/init.d/uhttpd restart 2>/dev/null

echo "========================================"
if [ "$FAILS" = "0" ]; then
	echo "smartwan 安装完成"
else
	echo "smartwan 安装完成(有 $FAILS 个警告, 见上方 FAIL 项)"
fi
echo "  数据目录: $SHARE"
echo "  日志:     $SHARE/smartwan.log"
echo "  LuCI:     网络 -> 服务 -> 多 WAN 智能选路"
echo "  首次全链后台运行中, 稍后: cat $SHARE/smartwan.log"
echo "  手动触发: $SHARE/scripts/run_once.sh $SHARE"
echo "========================================"
rm -rf "$PAYLOAD" 2>/dev/null
exit 0