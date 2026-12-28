#!/bin/bash
# 前端上传件核对（只读）——2026-12-26 REQ-20261225-01/02 dist-00329ee
set -uo pipefail
echo "=== verify-upload-fe $(date -Is) ==="
cd /tmp/dist-00329ee-upload || { echo "ABORT: 上传目录不存在"; exit 1; }
N=$(find . -type f | wc -l)
B=$(find . -type f -printf '%s\n' | awk '{s+=$1} END{print s}')
echo "upload_files=$N (expect 65)"
echo "upload_bytes=$B (expect 2128060)"
sha256sum -c /tmp/dist-00329ee-SHA256SUMS.txt > /tmp/fe-upload-check.txt 2>&1
RC=$?
OK=$(grep -c ': OK$' /tmp/fe-upload-check.txt)
BAD=$(grep -vc ': OK$' /tmp/fe-upload-check.txt)
echo "sha256sum_c_rc=$RC OK=$OK NOT_OK=$BAD"
if [ "$N" -eq 65 ] && [ "$B" -eq 2128060 ] && [ "$RC" -eq 0 ] && [ "$OK" -eq 65 ]; then
  echo "FE_UPLOAD: MATCH"
else
  echo "FE_UPLOAD: MISMATCH — 禁止切换"
  cat /tmp/fe-upload-check.txt
  exit 1
fi