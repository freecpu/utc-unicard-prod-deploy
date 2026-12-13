#!/usr/bin/env bash
# REQ-20261207-01 G1 换包 — 步骤3：备份现役包（SOP-01 §3，不可跳过）
# 备份名 bak-<date>-pre-<新短哈希>；备份 sha 必须＝现役 d9e026a1（e15e256）
set -euo pipefail
cd /data/apps/ryd-utc-admin
BAK=ryd-utc-admin.jar.bak-20261214-pre-64bdc00
sudo -n cp -p ryd-utc-admin.jar "$BAK"
echo "BACKUP_NAME=$BAK"
echo -n "BACKUP_SHA256="; sudo -n sha256sum "$BAK" | cut -d' ' -f1
echo -n "BACKUP_BYTES="; sudo -n stat -c '%s' "$BAK"
echo "EXPECT_SHA=d9e026a1454fbce28f97b17e001b57b755bd59954e63004cda26e8f3e4bed24a"
echo "EXPECT_BYTES=108563255"
echo "=== BACKUP DONE ==="