#!/bin/sh
# wansense apply_routes.sh
# 决策 + 策略路由注入
# 1) 读 matrix.json，用 lua 做决策 -> decision.txt  (cat<TAB>best_wan)
# 2) pin 类(mobile/wasu) 绑同名 WAN；probe 类取质量矩阵最高分 WAN
# 3) 应用: ipset(目标段) + iptables mangle 打 mark + ip rule fwmark 查独立路由表
# 用法: apply_routes.sh [数据目录]
# 环境: DRY_RUN=1 仅打印不执行
set -eu

DIR="${1:-/usr/share/wansense}"
DB="$DIR/db"
MATRIX="$DIR/matrix.json"
CFG="wansense"
DRY="${DRY_RUN:-0}"

run() {
  if [ "$DRY" = "1" ]; then
    echo "[DRY] $*"
  else
    "$@"
  fi
}

# ---------- 读 WAN 列表: iface|name|gw|table|mark ----------
# 从 uci wansense.@wan[i] 读；无则用默认 wan/mobile, wan2/wasu
WANS=""
i=0
while :; do
  iface=$(uci -q get "$CFG.@wan[$i].iface" 2>/dev/null || true)
  [ -z "$iface" ] && break
  name=$(uci -q get "$CFG.@wan[$i].name" 2>/dev/null || echo "wan$((i+1))")
  gw=$(uci -q get "$CFG.@wan[$i].gateway" 2>/dev/null || true)
  table=$(uci -q get "$CFG.@wan[$i].table" 2>/dev/null || echo "$((100+i))")
  mark=$(uci -q get "$CFG.@wan[$i].mark" 2>/dev/null || printf '0x%x' $((16 << i)))
  WANS="$WANS $iface|$name|$gw|$table|$mark"
  i=$((i+1))
done
if [ -z "$WANS" ]; then
  WANS="wan|mobile||100|0x10 wan2|wasu||101|0x20"
fi

# gw 自动探测（若未配置）: 从对应 table 或 main 表找 default 网关
resolve_gw() {
  iface="$1"; gw="$2"
  [ -n "$gw" ] && { echo "$gw"; return; }
  g=$(ip route show default 2>/dev/null | awk -v d="dev $iface" '$0 ~ d {print $3; exit}')
  [ -z "$g" ] && g=$(ip route show default 2>/dev/null | awk 'NR==1{print $3; exit}')
  echo "${g:-}"
}

# 决策回退（无 lua 时）: pin 类绑同名，其余绑第一个 WAN
fallback_decision() {
  : > "$DIR/decision.txt"
  printf 'mobile\tmobile\nwasu\twasu\n' >> "$DIR/decision.txt"
  first_wan=$(printf '%s' "$WANS" | awk -F'|' '{print $2; exit}')
  for c in telecom unicom edu guangdian cloud othercn; do
    printf '%s\t%s\n' "$c" "$first_wan" >> "$DIR/decision.txt"
  done
}

# ---------- 决策: decide.lua 读 matrix ----------
# pin 类固定；probe 类取最高分 WAN
DECIDE="$DIR/decide.lua"
if [ -f "$DECIDE" ] && command -v lua >/dev/null 2>&1; then
  if ! lua "$DECIDE" "$MATRIX" > "$DIR/decision.txt" 2>/dev/null; then
    echo "WARN: decide.lua failed, fallback"
    fallback_decision
  fi
else
  echo "WARN: no decide.lua/lua, fallback"
  fallback_decision
fi

echo "=== decision ==="
cat "$DIR/decision.txt"

# ---------- 应用 ----------
# 1. 建 ipset (目标段集合) —— 每类一个
for cat in mobile wasu telecom unicom edu guangdian cloud othercn; do
  if [ -f "$DB/ipset_$cat.restore" ]; then
    if [ "$DRY" = "1" ]; then
      echo "[DRY] ipset -exist restore < ipset_$cat.restore"
    else
      ipset -exist restore < "$DB/ipset_$cat.restore" 2>/dev/null || echo "WARN: ipset $cat"
    fi
  fi
done

# 2. 每 WAN 独立路由表 + 默认路由
for w in $WANS; do
  IFS='|' read iface name gw table mark <<EOF
$w
EOF
  [ -n "$iface" ] || continue
  gw=$(resolve_gw "$iface" "$gw")
  if [ -n "$gw" ]; then
    run ip route replace default via "$gw" dev "$iface" table "$table"
  fi
done

# 3. mangle 打 mark 链
run iptables -t mangle -N WANSENSE 2>/dev/null || run iptables -t mangle -F WANSENSE
# 清空旧规则（避免重复追加）
if [ "$DRY" != "1" ]; then
  iptables -t mangle -F WANSENSE 2>/dev/null || true
fi

# decision: cat -> best_wan ; 映射 wan -> mark
while IFS=$(printf '\t') read cat best; do
  [ -n "$cat" ] || continue
  # 找 best 对应 mark
  mark=""
  for w in $WANS; do
    IFS='|' read iface name gw table m <<EOF
$w
EOF
    if [ "$name" = "$best" ]; then mark="$m"; break; fi
  done
  [ -n "$mark" ] || continue
  run iptables -t mangle -C WANSENSE -m set --match-set "wansense_$cat" dst -j MARK --set-mark "$mark" 2>/dev/null ||
    run iptables -t mangle -A WANSENSE -m set --match-set "wansense_$cat" dst -j MARK --set-mark "$mark"
done < "$DIR/decision.txt"

# 4. ip rule fwmark -> 对应路由表
for w in $WANS; do
  IFS='|' read iface name gw table mark <<EOF
$w
EOF
  [ -n "$mark" ] || continue
  run ip rule del fwmark "$mark/0xf0" 2>/dev/null || true
  run ip rule add fwmark "$mark/0xf0" table "$table" priority 3000
done

# 5. 挂链到 OUTPUT + PREROUTING
run iptables -t mangle -C OUTPUT -j WANSENSE 2>/dev/null ||
  run iptables -t mangle -A OUTPUT -j WANSENSE
run iptables -t mangle -C PREROUTING -j WANSENSE 2>/dev/null ||
  run iptables -t mangle -A PREROUTING -j WANSENSE

echo "apply done"
