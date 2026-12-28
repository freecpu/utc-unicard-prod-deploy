#!/bin/bash
# 上传件双端核对（后端 jar，只读）——2026-12-26 REQ-20261226-01
set -uo pipefail
EXP_SHA=e81c25d15619e8672f0fd824cfc37fc09a368b47de2061e2ed87031d57d15343
EXP_BYTES=108581900
F=/tmp/ryd-utc-admin.jar.upload
echo "=== verify-upload-be $(date -Is) ==="
SHA=$(sha256sum "$F" | cut -d' ' -f1)
BYTES=$(stat -c %s "$F")
echo "upload_sha256=$SHA"
echo "upload_bytes=$BYTES"
echo "expect_sha256=$EXP_SHA"
echo "expect_bytes=$EXP_BYTES"
if [ "$SHA" = "$EXP_SHA" ] && [ "$BYTES" = "$EXP_BYTES" ]; then
  echo "UPLOAD: MATCH"
else
  echo "UPLOAD: MISMATCH — 禁止落盘，须重传"
  exit 1
fi