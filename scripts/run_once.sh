#!/bin/sh
# smartwan run_once.sh - 完整一轮: 抓取 -> 建库 -> 探测 -> 应用
# 用法: run_once.sh [数据目录]
set -eu
DIR="${1:-/usr/share/smartwan}"
S="$DIR/scripts"
mkdir -p "$DIR/prefixes" "$DIR/db"
{
  echo "=== $(date '+%F %T') full run ==="
  echo "[1/4] fetch_prefixes"
  sh "$S/fetch_prefixes.sh" "$DIR/prefixes" || echo "WARN: fetch failed, keep old data"
  echo "[2/4] build_db"
  sh "$S/build_db.sh" "$DIR/prefixes" "$DIR/db" || echo "WARN: build failed"
  echo "[3/4] probe"
  sh "$S/probe.sh" "$DIR" || echo "WARN: probe failed"
  echo "[4/4] apply_routes"
  sh "$S/apply_routes.sh" "$DIR" || echo "WARN: apply failed"
  echo "=== done $(date '+%F %T') ==="
} >> "$DIR/smartwan.log" 2>&1
echo "run_once finished"
