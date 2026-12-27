#!/bin/sh
# 周期探测+应用: 刷新质量矩阵并热更新策略路由
set -eu
DIR="${1:-/usr/share/smartwan}"
S="$DIR/scripts"
echo "=== $(date '+%F %T') probe_apply ==="
sh "$S/probe.sh" "$DIR" || echo "WARN: probe failed"
sh "$S/apply_routes.sh" "$DIR" || echo "WARN: apply failed"
echo "=== probe_apply done ==="
