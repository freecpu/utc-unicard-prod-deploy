#!/bin/bash
# 换包前即时基线复核（before2，纯只读）——2026-12-26 REQ-20261226-01
# 16:40 已取 before；本件在换包动手前重取，保证基线时效。
set -uo pipefail
echo "=== before2 probes $(date -Is) ==="
bash /tmp/probe-utc-runtime.sh before2 > /tmp/utc-runtime-before2.txt 2>&1
echo "runtime rc=$?"
bash /tmp/probe-utc-http.sh before2 > /tmp/utc-http-before2.txt 2>&1
echo "http rc=$?"
N=$(grep -c '^H' /tmp/utc-http-before2.txt)
echo "http_probe_count=$N (expect 12)"
cat /tmp/utc-runtime-before2.txt
echo "----"
cat /tmp/utc-http-before2.txt
if [ "$N" -ne 12 ]; then
  echo "GATE: FAIL — 残缺基线不得换包"
  exit 6
fi
echo "GATE: PASS — 12/12"