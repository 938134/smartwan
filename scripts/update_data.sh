#!/bin/sh
# 每日数据更新: 抓取运营商段 + 重建归属库
set -eu
DIR="${1:-/usr/share/smartwan}"
S="$DIR/scripts"
mkdir -p "$DIR/prefixes" "$DIR/db"
echo "=== $(date '+%F %T') update_data ==="
sh "$S/fetch_prefixes.sh" "$DIR/prefixes" || echo "WARN: fetch failed, keep old data"
sh "$S/build_db.sh" "$DIR/prefixes" "$DIR/db" || echo "WARN: build failed"
echo "=== update_data done ==="
