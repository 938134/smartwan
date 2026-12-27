#!/bin/sh
# 打包 smartwan.run 自解压安装器
# 用法: sh build_run.sh [输出文件]
set -e
cd "$(dirname "$0")"
OUT="${1:-smartwan.run}"
PAYLOAD=$(mktemp -d)

echo "[1/3] 收集 payload"
mkdir -p "$PAYLOAD/scripts" "$PAYLOAD/etc/init.d" "$PAYLOAD/etc/config" \
	"$PAYLOAD/usr/lib/lua/luci/controller" \
	"$PAYLOAD/www/luci-static/resources/view/smartwan"

cp scripts/*.sh scripts/decide.lua "$PAYLOAD/scripts/"
cp install.sh "$PAYLOAD/install.sh"
cp files/etc/init.d/smartwan "$PAYLOAD/etc/init.d/"
cp files/etc/config/smartwan "$PAYLOAD/etc/config/"
cp files/usr/lib/lua/luci/controller/smartwan.lua "$PAYLOAD/usr/lib/lua/luci/controller/"
cp files/www/luci-static/resources/view/smartwan/status.js \
	"$PAYLOAD/www/luci-static/resources/view/smartwan/status.js"

echo "[2/3] 打包 payload"
( cd "$PAYLOAD" && tar -czf payload.tgz scripts etc usr www install.sh )

echo "[3/3] 生成 $OUT"
{
	cat <<'HDR'
#!/bin/sh
# smartwan.run - 多 WAN 智能选路 自解压安装器
# 用法:
#   scp smartwan-0.1.0.run root@10.10.10.1:/tmp/
#   ssh root@10.10.10.1 'sh /tmp/smartwan-0.1.0.run'
#
# 重要: 本文件后半段(__PAYLOAD_START__~__PAYLOAD_END__)是 base64 载荷,
#       不是可执行代码。下方逻辑必须在执行载荷前 exit, 否则 sh 会把
#       载荷当命令逐行执行, 报出一堆 "<base64>: not found"。
[ "$(id -u)" = 0 ] || { echo "ERROR: 需要 root 权限" >&2; exit 1; }

echo "=== smartwan 自解压安装器 $(date) ==="
SELF="$0"
TMPDIR=$(mktemp -d /tmp/smartwan-install.XXXXXX 2>/dev/null || mktemp -d)
[ -d "$TMPDIR" ] || { echo "ERROR: 无法创建临时目录" >&2; exit 1; }

# --- 抽取 base64 载荷(优先 base64 -d, 兜底 openssl) ---
X=0
if command -v base64 >/dev/null 2>&1; then
	sed -n '/^__PAYLOAD_START__$/,/^__PAYLOAD_END__$/p' "$SELF" \
		| sed '1d;$d' | base64 -d > "$TMPDIR/payload.tgz" 2>/dev/null && X=1
fi
if [ "$X" = 0 ] && command -v openssl >/dev/null 2>&1; then
	sed -n '/^__PAYLOAD_START__$/,/^__PAYLOAD_END__$/p' "$SELF" \
		| sed '1d;$d' | openssl base64 -d > "$TMPDIR/payload.tgz" 2>/dev/null && X=1
fi
if [ "$X" = 0 ] || [ ! -s "$TMPDIR/payload.tgz" ]; then
	echo "ERROR: 载荷抽取失败(base64/openssl 不可用?)" >&2
	rm -rf "$TMPDIR"; exit 1
fi

# --- 校验 gzip 魔数(1f 8b) ---
MAGIC=$(head -c 2 "$TMPDIR/payload.tgz" | od -An -tx1 | tr -d ' \n')
[ "$MAGIC" = "1f8b" ] || { echo "ERROR: 载荷不是有效 gzip(魔数=$MAGIC)" >&2; rm -rf "$TMPDIR"; exit 1; }
echo "payload: $(wc -c < "$TMPDIR/payload.tgz") bytes gzip OK"

# --- 解压并执行安装 ---
tar -xzf "$TMPDIR/payload.tgz" -C "$TMPDIR" || { echo "ERROR: 载荷解压失败" >&2; rm -rf "$TMPDIR"; exit 1; }
[ -f "$TMPDIR/install.sh" ] || { echo "ERROR: install.sh 缺失" >&2; rm -rf "$TMPDIR"; exit 1; }
sh "$TMPDIR/install.sh" "$TMPDIR"
RC=$?
rm -rf "$TMPDIR"
echo "=== smartwan 自解压结束, 退出码=$RC ==="
exit $RC
HDR
	echo "__PAYLOAD_START__"
	base64 < "$PAYLOAD/payload.tgz"
	echo "__PAYLOAD_END__"
} > "$OUT"

chmod +x "$OUT"
rm -rf "$PAYLOAD"
echo "OK: $OUT ($(wc -c < "$OUT") bytes)"
