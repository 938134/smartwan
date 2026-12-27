#!/bin/sh
# wansense probe.sh
# 探测每条 WAN 到每类运营商目标的质量，生成质量矩阵 matrix.json
# 语义: 从 WAN_X 出口访问类别 Y 的互通质量（不是"到 Y 段是否可达"）
# 用法: probe.sh [数据目录]
# 环境: DRY_RUN=1 用 mock 数据（本机验证 JSON 组装用）
set -eu

DIR="${1:-/usr/share/wansense}"
OUT="$DIR/matrix.json"
CFG="wansense"

# ---------- 探测工具 ----------
if [ "${DRY_RUN:-0}" = "1" ]; then
  # mock: 按目标 IP 末位给假 RTT，用于本机验证组装逻辑
  ping_iface() { echo "mock $1 -> $2"; }
else
  ping_iface() {
    # 强制从指定接口发包，3 包，单包超时 2s
    ping -I "$1" -c 3 -W 2 "$2" 2>/dev/null || true
  }
fi

# ---------- 解析 ping 输出 ----------
# 返回: loss avg_rtt jitter   (格式 "loss|avg|jitter")
parse_ping() {
  out="$1"
  loss=$(printf '%s\n' "$out" | grep -oE '[0-9]+% packet loss' | grep -oE '^[0-9]+' | head -1)
  loss=${loss:-100}
  # rtt 行: min/avg/max/mdev = 或 min/avg/max =
  rtt=$(printf '%s\n' "$out" | grep -oE '= [0-9.]+/[0-9.]+/[0-9.]+(/[0-9.]+)? ms' | head -1 | sed -E 's/^= //; s/ ms$//')
  avg=$(printf '%s\n' "$rtt" | cut -d/ -f2)
  mx=$(printf '%s\n' "$rtt" | cut -d/ -f3)
  mn=$(printf '%s\n' "$rtt" | cut -d/ -f1)
  avg=${avg:-0}; mx=${mx:-0}; mn=${mn:-0}
  # 抖动 = max - min（busybox 无浮点，用整数毫秒近似）
  jit=$(( mx > mn ? mx - mn : 0 ))
  avg_i=$(( ${avg%.*} 2>/dev/null || echo 0 ))
  printf '%s|%s|%s' "$loss" "$avg_i" "$jit"
}

# ---------- 打分 ----------
# loss>50 不可用 => 0；否则 100 - rtt*0.6 - loss*2 - jit*0.5
score() {
  loss="$1"; avg="$2"; jit="$3"
  if [ "$loss" -gt 50 ]; then echo 0; return; fi
  s=$((100 - (avg * 6) / 10 - loss * 2 - jit / 2))
  [ "$s" -lt 0 ] && s=0
  [ "$s" -gt 100 ] && s=100
  echo "$s"
}

# ---------- 读配置 ----------
# 环境覆盖优先（便于测试/调试）：WAN_OVERRIDE="wan:mobile wan2:wasu"  TARGETS_OVERRIDE="mobile=1.2.3.4 wasu="
if [ -n "${WAN_OVERRIDE:-}" ]; then
  wan_ifaces=""; wan_names=""
  for w in $WAN_OVERRIDE; do
    wan_ifaces="$wan_ifaces ${w%%:*}"
    wan_names="$wan_names ${w##*:}"
  done
else
  wan_ifaces=""; wan_names=""
  i=0
  while :; do
    iface=$(uci -q get "$CFG.@wan[$i].iface" 2>/dev/null || true)
    [ -z "$iface" ] && break
    name=$(uci -q get "$CFG.@wan[$i].name" 2>/dev/null || echo "wan$((i+1))")
    wan_ifaces="$wan_ifaces $iface"
    wan_names="$wan_names $name"
    i=$((i+1))
  done
  if [ -z "$wan_ifaces" ]; then
    wan_ifaces="wan wan2"; wan_names="mobile wasu"
  fi
fi

# --- 目标列表: TARGETS_OVERRIDE 优先，否则 uci ---
if [ -n "${TARGETS_OVERRIDE:-}" ]; then
  targets="$TARGETS_OVERRIDE"
else
  targets=""
  j=0
  while :; do
    catn=$(uci -q get "$CFG.@target[$j].cat" 2>/dev/null || true)
    [ -z "$catn" ] && break
    host=$(uci -q get "$CFG.@target[$j].host" 2>/dev/null || true)
    [ -n "$host" ] && targets="$targets $catn=$host"
    j=$((j+1))
  done
fi

# ---------- 组装 JSON ----------
printf '{"ts":%s,"matrix":{' "$(date +%s)" > "$OUT.tmp"
n_wan=0
for w in $wan_ifaces; do
  # 找对应 name
  wn="wan$((n_wan+1))"
  c=0
  for nm in $wan_names; do
    if [ "$c" -eq "$n_wan" ]; then wn="$nm"; break; fi
    c=$((c+1))
  done
  n_wan=$((n_wan+1))
  [ "$n_wan" -gt 1 ] && printf ',' >> "$OUT.tmp"
  printf '"%s":{' "$wn" >> "$OUT.tmp"
  t_first=1
  for t in $targets; do
    catn="${t%%=*}"; host="${t##*=}"
    # 若该类别目标留空(host 为空) => 不探测（apply 阶段按 pin 规则直接绑）
    if [ -z "$host" ]; then
      continue
    fi
    if [ "${DRY_RUN:-0}" = "1" ]; then
      # mock 输出: 按 host 末位生成假延迟
      last=$(printf '%s' "$host" | awk -F. '{print $4}')
      loss=0; avg=$((last % 60 + 5)); jit=$((last % 10))
      res="$loss|$avg|$jit"
    else
      res=$(parse_ping "$(ping_iface "$w" "$host")")
    fi
    loss=$(printf '%s' "$res" | cut -d'|' -f1)
    avg=$(printf '%s' "$res" | cut -d'|' -f2)
    jit=$(printf '%s' "$res" | cut -d'|' -f3)
    sc=$(score "$loss" "$avg" "$jit")
    [ "$t_first" -eq 1 ] || printf ',' >> "$OUT.tmp"
    t_first=0
    printf '"%s":{"rtt":%s,"loss":%s,"jitter":%s,"score":%s}' "$catn" "$avg" "$loss" "$jit" "$sc" >> "$OUT.tmp"
  done
  printf '}' >> "$OUT.tmp"
done
printf '}}\n' >> "$OUT.tmp"
mv "$OUT.tmp" "$OUT"
echo "probe done -> $OUT"
cat "$OUT"
