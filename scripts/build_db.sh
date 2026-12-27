#!/bin/sh
# smartwan build_db.sh
# 把抓取的分类段按 8 个归属组做去重，生成路由集合文件 + 元数据
# 输入: <SRC>/<类名>.txt  (每行一个 CIDR)
# 输出: <OUT>/<组名>.list + <OUT>/ipset_<组名>.restore + meta.json
# 归属组与优先级（高者优先占用重叠段）:
#   mobile, wasu  -> pin（强绑定对应 WAN）
#   telecom, unicom, edu, guangdian, cloud, othercn -> probe（按探测矩阵选 WAN）
set -eu

SRC="${1:-/usr/share/smartwan/prefixes}"
OUT="${2:-/usr/share/smartwan/db}"
mkdir -p "$OUT"

now_ts=$(date +%s)
now_str=$(date '+%Y-%m-%d %H:%M:%S')

# --- 组 -> 源文件列表（按优先级从高到低）---
# 优先级顺序 = 数组顺序（注意: GROUPS 是 shell 保留变量，不能用）
CLASSES='mobile wasu telecom unicom edu guangdian cloud othercn'

# mobile 组源文件
src_mobile="mobile"
src_wasu="wasu"
src_telecom="telecom"
src_unicom="unicom"
src_edu="edu"
src_guangdian="guangdian tietong gwbn topway gehua zhujiang dongfang ctn chinagbn cncgroup"
src_cloud="aliyun tencent huawei netease ucloud jd tianyi baidu kingsoft qingcloud"
src_othercn="xinguoxin broadband_tong zhongdian_huatong founderbn htxx huatong_bb net263 hs liaohe easternfiber citic etrunk cstn"

# 收集某组的所有源文件内容
collect() {
  srcs="$1"
  : > "$OUT/.raw"
  for s in $srcs; do
    if [ -f "$SRC/$s.txt" ]; then
      cat "$SRC/$s.txt" >> "$OUT/.raw"
    fi
  done
  sort -u "$OUT/.raw"
}

# used 集合（已占用的段，供高优先级扣减）
: > "$OUT/.used"
sort -u "$OUT/.used" > "$OUT/.used.sorted"

# 策略: pin 组与 probe 组
declare_policy() {
  case "$1" in
    mobile|wasu) echo pin ;;
    *) echo probe ;;
  esac
}

TOTAL=0
JSON_SETS=""
FIRST_SET=1
for g in $CLASSES; do
  eval "srcs=\$src_$g"
  collect "$srcs" > "$OUT/$g.sorted"
  # 减去高优先级已占用段
  comm -23 "$OUT/$g.sorted" "$OUT/.used.sorted" > "$OUT/$g.list"
  # 并入 used
  cat "$OUT/$g.list" >> "$OUT/.used"
  sort -u "$OUT/.used" > "$OUT/.used.sorted"
  rm -f "$OUT/$g.sorted"

  n=$(wc -l < "$OUT/$g.list"); n=$((n + 0))
  TOTAL=$((TOTAL + n))
  pol=$(declare_policy "$g")

  # ipset restore
  {
    echo "create smartwan_$g hash:net family inet"
    while IFS= read -r p; do
      [ -n "$p" ] && echo "add smartwan_$g $p"
    done < "$OUT/$g.list"
  } > "$OUT/ipset_$g.restore"

  if [ "$FIRST_SET" -eq 1 ]; then
    JSON_SETS="$JSON_SETS
    \"$g\": {\"prefixes\": $n, \"policy\": \"$pol\"}"
    FIRST_SET=0
  else
    JSON_SETS="$JSON_SETS,
    \"$g\": {\"prefixes\": $n, \"policy\": \"$pol\"}"
  fi
  echo "$g=$n"
done
rm -f "$OUT/.raw" "$OUT/.used" "$OUT/.used.sorted"

# --- 元数据 ---
cat > "$OUT/meta.json" <<EOF
{
  "built": $now_ts,
  "built_str": "$now_str",
  "source": "ipcn.chacuo.net",
  "sets": {$JSON_SETS
  },
  "total_prefixes": $TOTAL
}
EOF

echo "TOTAL=$TOTAL"
