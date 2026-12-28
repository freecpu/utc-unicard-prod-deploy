#!/bin/bash
# 换包后验证探针（后端，纯只读）——2026-12-26 REQ-20261226-01
# 用法： bash run-after-probes-be.sh <HH:MM:SS>   （时刻＝重启完成/Started 时刻）
set -uo pipefail
T="${1:-}"
[ -n "$T" ] || { echo "用法: bash run-after-probes-be.sh HH:MM:SS"; exit 2; }
D=$(date +%F)
echo "=== after probes since $D $T $(date -Is) ==="
bash /tmp/probe-utc-runtime.sh after > /tmp/utc-runtime-after.txt 2>&1
echo "runtime rc=$?"
bash /tmp/probe-utc-http.sh after > /tmp/utc-http-after.txt 2>&1
echo "http rc=$?"
N=$(grep -c '^H' /tmp/utc-http-after.txt)
echo "http_probe_count=$N (expect 12)"
bash /tmp/analyze-error-delta.sh "$D" "$T" after-swap
echo "errdelta rc=$?"
bash /tmp/probe-utc-traffic.sh "$T" after-swap
echo "traffic rc=$?"
echo "---- xxl 执行器重注册证据（今日 info，regist 序列）----"
S="sudo -n"
INFO=$($S find /data/logs/ryd-utc-admin -maxdepth 2 -name '*info*.log' -type f -printf '%T@ %p\n' | sort -rn | head -1 | cut -d' ' -f2-)
$S awk -v D="$D" -v T="$T" 'substr($0,1,10)==D { f=(substr($0,12,8)>=T) } f && /xxl-job/ && /regist/' "$INFO" | cut -c1-200
echo "---- runtime after ----"
cat /tmp/utc-runtime-after.txt
echo "---- http after ----"
cat /tmp/utc-http-after.txt
echo "---- errdelta ----"
cat /tmp/utc-errdelta-after-swap.txt
echo "---- traffic after ----"
cat /tmp/utc-traffic-after-swap.txt