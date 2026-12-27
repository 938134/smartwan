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
#   scp smartwan.run root@10.10.10.1:/tmp/
#   ssh root@10.10.10.1 'sh /tmp/smartwan.run'
[ "$(id -u)" = 0 ] || { echo "ERROR: 需要 root 权限" >&2; exit 1; }
TMPDIR=$(mktemp -d /tmp/smartwan-install.XXXXXX)
sed -n '/^__PAYLOAD_START__$/,/^__PAYLOAD_END__$/p' "$0" \
	| sed '1d;$d' | base64 -d > "$TMPDIR/payload.tgz"
tar -xzf "$TMPDIR/payload.tgz" -C "$TMPDIR"
sh "$TMPDIR/install.sh" "$TMPDIR"
HDR
	echo "__PAYLOAD_START__"
	base64 < "$PAYLOAD/payload.tgz"
	echo "__PAYLOAD_END__"
} > "$OUT"

chmod +x "$OUT"
rm -rf "$PAYLOAD"
echo "OK: $OUT ($(wc -c < "$OUT") bytes)"
