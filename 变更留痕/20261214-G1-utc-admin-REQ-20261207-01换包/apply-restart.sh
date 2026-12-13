#!/usr/bin/env bash
# REQ-20261207-01 G1 换包 — 步骤4b：重启生效（SOP-01 §4）＋启动标记/端口核验
set -uo pipefail
INFO=/data/logs/ryd-utc-admin/ryd-utc-admin/ryd-utc-admin_info.2026-12-14_0.log
echo "=== RESTART TS ==="; date '+%Y-%m-%d %H:%M:%S'
sudo -n systemctl restart ryd-utc-admin
echo "RESTART_RC=$?"
sleep 18
echo "=== UNIT STATE ==="
echo -n "ActiveState="; systemctl show ryd-utc-admin.service -p ActiveState --value 2>/dev/null
echo -n "MainPID="; systemctl show ryd-utc-admin.service -p MainPID --value 2>/dev/null
echo -n "ExecMainStartTimestamp="; systemctl show ryd-utc-admin.service -p ExecMainStartTimestamp --value 2>/dev/null
echo -n "NRestarts="; systemctl show ryd-utc-admin.service -p NRestarts --value 2>/dev/null
echo "=== STARTED MARKER (today info tail) ==="
sudo -n grep 'Started UtcAdminApp in' "$INFO" 2>/dev/null | tail -2
echo "=== PROFILE LINE ==="
sudo -n grep -o 'profiles are active: [a-z]*' "$INFO" 2>/dev/null | tail -1
echo "=== PORT 8001 LISTEN ==="
sudo -n ss -ltnp 2>/dev/null | grep ':8001 '
echo "=== RESTART DONE ==="