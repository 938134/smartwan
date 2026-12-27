#!/bin/sh
# smartwan fetch_prefixes.sh
# 抓取中国运营商/云厂商 IPv4 段（主源: ipcn.chacuo.net，每日更新）
# 用法: fetch_prefixes.sh [输出目录]
# 可选: ONLY="i_CMNET i_WASU" 只拉指定类别（测试用）
set -eu

OUT="${1:-/usr/share/smartwan/prefixes}"
TMP="${OUT}/.tmp"
BASE="http://ipcn.chacuo.net"

mkdir -p "$OUT" "$TMP"

# --- 下载器选择 ---
if command -v wget >/dev/null 2>&1; then
  dl() { wget -q --no-check-certificate -U "Mozilla/5.0" -T 25 -O "$1" "$2"; }
elif command -v curl >/dev/null 2>&1; then
  dl() { curl -s --compressed --max-time 25 -A "Mozilla/5.0" -e "$BASE/" -o "$1" "$2"; }
else
  echo "ERR: no wget/curl found"; exit 1
fi

# --- 类别清单: 代号|本地名 ---
CATS='
i_CHINANET|telecom
i_UNICOM|unicom
i_CMNET|mobile
i_CERNET|edu
i_WASU|wasu
i_BCN|guangdian
i_CRTC|tietong
i_GWBN|gwbn
i_Topway|topway
i_GeHua|gehua
i_GZPRBNET|zhujiang
i_DONGFANG_CABLE|dongfang
i_XINGUOXIN_NET|xinguoxin
i_BROADBAND_TONG|broadband_tong
i_ZHONGDIAN_HUATONG|zhongdian_huatong
i_FOUNDERBN|founderbn
i_HTXX|htxx
i_CTN|ctn
i_HUATONG_BROADBAND|huatong_bb
i_NETWORK_263|net263
i_HS|hs
i_CNCGROUP|cncgroup
i_LiaoHe|liaohe
i_EASTERNFIBERNET|easternfiber
i_CHINAGBN|chinagbn
i_CITIC_NETWORK|citic
i_eTrunk|etrunk
i_CSTN|cstn
i_ALIBABA_CLOUD|aliyun
i_TENCENT_CLOUD|tencent
i_HUAWEI_CLOUD|huawei
i_NETEASE_CLOUD|netease
i_UCLOUD|ucloud
i_JD_CLOUD|jd
i_TIANYI_CLOUD|tianyi
i_BAIDU|baidu
i_KINGSOFT_CLOUD|kingsoft
i_QINGCLOUD|qingcloud
'

only="${ONLY:-}"
TOTAL=0
FAILED=0
for line in $CATS; do
  code="${line%%|*}"
  name="${line##*|}"
  if [ -n "$only" ]; then
    case " $only " in
      *" $code "*) ;;
      *) continue ;;
    esac
  fi
  raw="$TMP/$name.raw"
  out="$OUT/$name.txt"
  if dl "$raw" "$BASE/down/t_cidr=$code"; then
    grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/[0-9]{1,2}$' "$raw" > "$out" || true
    n=$(wc -l < "$out")
    TOTAL=$((TOTAL + n + 0))
    echo "OK  $name  $n"
  else
    FAILED=$((FAILED + 1))
    echo "FAIL $name"
  fi
done
echo "TOTAL_PREFIXES=$TOTAL FAILED=$FAILED"
