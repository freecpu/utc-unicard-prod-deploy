#!/bin/bash
# ============================================================================
# recon-utc-precheck.sh - read-only pre-swap reconnaissance
# Batch: REQ-20261226-01 (+ REQ-20261225-01/-02 same window), 2026-12-26
# Authority: sop/SOP-01 §1 (baseline), anchors/xhc/utc-admin.env, admin-web.env
# Safety: ALL READ-ONLY. No config change, no restart, no DB write.
#         Only output file written: /tmp/utc-recon-<tag>.txt
# Usage: bash recon-utc-precheck.sh <tag>
# ============================================================================
set -uo pipefail
TAG="${1:-20261226}"
OUT="/tmp/utc-recon-${TAG}.txt"
APP=/data/apps/ryd-utc-admin
WEB=/data/html/ryd-utc-admin
VHOST=/usr/local/openresty/nginx/conf/servers/ryd-utc.conf
SUDO="sudo -n"
$SUDO true 2>/dev/null || SUDO=""

: > "$OUT"
{
  echo "# recon tag=${TAG} at $(date '+%F %T %z')"
  echo "## host"
  hostname
  uptime
  echo "## jar (expect d78ff168... 108579003)"
  $SUDO sha256sum "$APP/ryd-utc-admin.jar"
  $SUDO stat -c '%s %U:%G %a %y' "$APP/ryd-utc-admin.jar"
  echo "## immutable4 (expect fdd79fc0/49d0eb8f/76bd9f6f/2ffe750f)"
  for f in application-prod.yml .env custom.env service.sh; do
    $SUDO sha256sum "$APP/$f"
    $SUDO stat -c '%s %U:%G %a' "$APP/$f"
  done
  echo "## unit (expect 33f0c5d7... 657)"
  $SUDO sha256sum /etc/systemd/system/ryd-utc-admin.service
  $SUDO stat -c '%s' /etc/systemd/system/ryd-utc-admin.service
  echo "## service state"
  systemctl show ryd-utc-admin -p MainPID -p ExecMainStartTimestamp -p NRestarts -p ActiveState -p SubState
  echo "## port8001"
  $SUDO ss -ltnp 'sport = :8001'
  echo "## appdir jar inventory (names only)"
  $SUDO ls -la "$APP" | grep -i '\.jar' || true
  echo "## web current (expect ee3eec79/40c1fece/293e09e1)"
  $SUDO sha256sum "$WEB/dist/index.html" "$WEB/dist/assets/index.0e0cb01e.js" "$WEB/dist/assets/index.293e09e1.css"
  $SUDO stat -c '%s %U:%G %a' "$WEB/dist/index.html"
  echo "## web live file count (expect 146)"
  $SUDO find "$WEB/dist" -type f | wc -l
  echo "## web backup dirs"
  $SUDO ls -ld "$WEB"/dist.pre-* "$WEB"/dist.old-* 2>/dev/null || true
  echo "## vhost (expect db1a0c12... 1507)"
  $SUDO sha256sum "$VHOST"
  $SUDO stat -c '%s' "$VHOST"
  echo "## nginx master (expect pid 93674 since 2023-02-18)"
  ps -eo pid,lstart,cmd | grep 'nginx: master' | grep -v grep || true
  echo "## disk"
  df -h /data /tmp
  echo "## tmp existing utc/ryd files"
  ls -la /tmp | grep -Ei 'utc|ryd' || true
  echo "# recon done"
} >> "$OUT" 2>&1
cat "$OUT"