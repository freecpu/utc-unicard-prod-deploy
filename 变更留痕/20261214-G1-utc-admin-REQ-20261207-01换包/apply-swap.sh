#!/usr/bin/env bash
# REQ-20261207-01 G1 换包 — 步骤4a：落盘（SOP-01 §4，原子 mv，不含重启）
# 跨盘 mv /tmp/upload -> .new；同盘原子 mv .new -> 现役名；属主/权限参照备份（＝原现役）
set -euo pipefail
cd /data/apps/ryd-utc-admin
BAK=ryd-utc-admin.jar.bak-20261214-pre-64bdc00
echo "=== PRE-SWAP JAR OWNER/MODE ==="
stat -c '%U:%G %a %s' ryd-utc-admin.jar
echo "=== UPLOAD OWNER/MODE ==="
stat -c '%U:%G %a %s' /tmp/ryd-utc-admin.jar.upload
sudo -n mv -f /tmp/ryd-utc-admin.jar.upload ryd-utc-admin.jar.new
sudo -n mv -f ryd-utc-admin.jar.new ryd-utc-admin.jar
sudo -n chown --reference="$BAK" ryd-utc-admin.jar
sudo -n chmod --reference="$BAK" ryd-utc-admin.jar
echo "=== POST-SWAP JAR (expect d78ff168 / 108579003) ==="
echo -n "JAR_SHA256="; sudo -n sha256sum ryd-utc-admin.jar | cut -d' ' -f1
echo -n "JAR_BYTES="; stat -c '%s' ryd-utc-admin.jar
stat -c 'OWNER_MODE=%U:%G %a' ryd-utc-admin.jar
echo "EXPECT_SHA=d78ff168b7d2b40e813c608fc814326d96fb54c88a169f1e8dd93dd36f7246f7"
echo "=== SWAP-IN-PLACE DONE (NOT restarted yet) ==="