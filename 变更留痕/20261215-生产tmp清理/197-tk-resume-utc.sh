#!/bin/bash
# ④b 续跑（197）：替换已落地（无换行口径 fp16=2f5b3b8b8a0a3c97），本脚本只做 验证→重启→判据
set -u
U=/etc/systemd/system/ryd-utc-admin.service
BK=/tmp/ryd-utc-admin.service.bak-token-20261214
D=/data/apps/ryd-utc-admin
TK=$(cat); TK=$(printf '%s' "$TK" | sed '1s/^\xef\xbb\xbf//' | tr -d '\r\n')
if ! printf '%s' "$TK" | grep -qE '^[0-9a-f]{64}$'; then echo "FATAL: stdin token shape invalid len=${#TK}"; exit 2; fi
NEWFP=$(printf '%s' "$TK" | sha256sum | cut -c1-16)
echo "expect_fp16=$NEWFP"
# 验证已落地值与期望一致＋diff 恰 2 行＋备份在位
LINEFP=$(sudo sed -n 's/^Environment=OPENAPI_TOKEN=//p' $U | tr -d '\n' | sha256sum | cut -c1-16)
echo "landed_fp16=$LINEFP"
if [ "$LINEFP" != "$NEWFP" ]; then echo "FATAL: landed token != expected"; exit 10; fi
echo "diff_changed_lines=$(sudo diff $BK $U | grep -c '^[<>]')"
echo "backup_sha256=$(sudo sha256sum $BK | cut -d' ' -f1)"
echo "unit_sha256=$(sudo sha256sum $U | cut -d' ' -f1)"
echo "unit_bytes=$(sudo stat -c %s $U)"
for f in application-prod.yml .env custom.env service.sh; do
  echo "immutable_${f}_sha=$(sha256sum $D/$f | cut -d' ' -f1)"
done
MM=$(date +%M); if [ "$MM" -lt 05 ]; then echo "FATAL: restart window forbidden (minute=$MM)"; exit 10; fi
OLDPID=$(systemctl show ryd-utc-admin -p MainPID --value)
sudo systemctl daemon-reload || exit 40
sudo systemctl reset-failed ryd-utc-admin 2>/dev/null
sudo systemctl restart ryd-utc-admin || exit 40
echo "restart_issued_at=$(date '+%F %T')"
for i in $(seq 1 30); do
  sleep 2
  NP=$(systemctl show ryd-utc-admin -p MainPID --value)
  if [ "$NP" != "$OLDPID" ] && [ "$NP" != "0" ]; then
    if ss -ltn | grep -q ':8001 '; then break; fi
  fi
done
NP=$(systemctl show ryd-utc-admin -p MainPID --value)
echo "MainPID_old=$OLDPID MainPID_new=$NP"
echo "ExecMainStartTimestamp=$(systemctl show ryd-utc-admin -p ExecMainStartTimestamp --value)"
echo "NRestarts=$(systemctl show ryd-utc-admin -p NRestarts --value)"
echo "port8001_listen=$(ss -ltn | grep -c ':8001 ')"
echo "started_line=$(sudo grep -a 'Started UtcAdminApp' /data/logs/ryd-utc-admin/stdout.log 2>/dev/null | tail -n 1 | sed 's/.*Started/Started/')"
EVFP=$(sudo cat /proc/$NP/environ | tr '\0' '\n' | sed -n 's/^OPENAPI_TOKEN=//p' | tr -d '\n' | sha256sum | cut -c1-16)
echo "environ_new_fp16=$EVFP"
if [ "$EVFP" != "$NEWFP" ]; then echo "FATAL: environ token mismatch"; exit 50; fi
# N4 正反例（header 经 root-only 配置文件，不上命令行）
CF=/tmp/.tk-curl-$$
(umask 077; sudo sed -n 's/^Environment=OPENAPI_TOKEN=/header = "X-Openapi-Token: /p' $U | sed 's/$/"/' > $CF)
POS=$(curl -s -m 10 -K $CF -X POST http://127.0.0.1:8001/manage/openapi/agent/list -H 'Content-Type: application/json' -d '{"page":0,"size":1}')
echo "n4_pos_code=$(printf '%s' "$POS" | sed -n 's/.*"code":\(-\?[0-9]*\).*/\1/p')"
echo "n4_pos_has_data=$(printf '%s' "$POS" | grep -c '"data"')"
(umask 077; sudo sed -n 's/^Environment=OPENAPI_TOKEN=/header = "X-Openapi-Token: /p' $BK | sed 's/$/"/' > $CF)
NEG=$(curl -s -m 10 -K $CF -X POST http://127.0.0.1:8001/manage/openapi/agent/list -H 'Content-Type: application/json' -d '{"page":0,"size":1}')
echo "n4_neg_old_token_rejected=$(printf '%s' "$NEG" | grep -c '准入校验失败')"
sudo shred -u $CF 2>/dev/null || sudo rm -f $CF
unset TK
echo "RESUME_UTC_DONE"