#!/bin/bash
# ④b utc-admin unit TOKEN 轮换（197）：token 经 stdin 传入，零回显零落盘
# 用法：printf '%s' "$TK" | bash tk-apply-utc.sh
set -u
U=/etc/systemd/system/ryd-utc-admin.service
BK=/tmp/ryd-utc-admin.service.bak-token-20261214
D=/data/apps/ryd-utc-admin
TK=$(cat); TK=$(printf '%s' "$TK" | sed '1s/^\xef\xbb\xbf//' | tr -d '\r\n')
if ! printf '%s' "$TK" | grep -qE '^[0-9a-f]{64}$'; then echo "FATAL: stdin token shape invalid len=${#TK}"; exit 2; fi
NEWFP=$(printf '%s' "$TK" | sha256sum | cut -c1-16)
echo "new_token_fp16=$NEWFP"
# 前置闸门：unit 现态必须等于锚值（防漂移）
CUR=$(sudo sha256sum $U | cut -d' ' -f1)
if [ "$CUR" != "d0efa566aa12421f1f2f654fd5d6d3372de668055e38f330f6cdd6dab84dbc77" ]; then echo "FATAL: unit sha drift $CUR"; exit 10; fi
# 避窗 HH:00-HH:04
MM=$(date +%M); if [ "$MM" -lt 05 ]; then echo "FATAL: restart window forbidden (minute=$MM)"; exit 10; fi
# 备份（含旧明文，严禁出机）
sudo cp -p $U $BK || exit 30
echo "backup_sha256=$(sudo sha256sum $BK | cut -d' ' -f1)"
OLDFP=$(sudo sed -n 's/^Environment=OPENAPI_TOKEN=//p' $BK | sha256sum | cut -c1-16)
echo "old_token_fp16=$OLDFP"
# 替换（token 经 root-only 临时文件进 awk，不上命令行；用毕 shred）
TF=/tmp/.tk-val-$$
(umask 077; printf '%s' "$TK" > $TF)
sudo awk 'BEGIN{ getline tk < "'"$TF"'" } { if ($0 ~ /^Environment=OPENAPI_TOKEN=/) print "Environment=OPENAPI_TOKEN=" tk; else print }' $U > /tmp/.unit-tk.new || exit 40
sudo shred -u $TF 2>/dev/null || sudo rm -f $TF
sudo cp /tmp/.unit-tk.new $U && sudo rm -f /tmp/.unit-tk.new || exit 40
# 自检：新值真落进去（指纹比对，真值不上命令行）＋diff 恰 2 行
CNT=$(sudo grep -c '^Environment=OPENAPI_TOKEN=' $U)
LINEFP=$(sudo sed -n 's/^Environment=OPENAPI_TOKEN=//p' $U | sha256sum | cut -c1-16)
echo "new_line_count=$CNT new_line_fp16=$LINEFP"
if [ "$CNT" != "1" ] || [ "$LINEFP" != "$NEWFP" ]; then echo "FATAL: replacement not landed"; exit 40; fi
echo "diff_changed_lines=$(sudo diff $BK $U | grep -c '^[<>]')"
echo "unit_new_sha256=$(sudo sha256sum $U | cut -d' ' -f1)"
echo "unit_new_bytes=$(sudo stat -c %s $U)"
# 四禁动件 sha（须与 before 逐字一致）
for f in application-prod.yml .env custom.env service.sh; do
  echo "immutable_${f}_sha=$(sha256sum $D/$f | cut -d' ' -f1)"
done
# 重载＋重启
OLDPID=$(systemctl show ryd-utc-admin -p MainPID --value)
sudo systemctl daemon-reload || exit 40
sudo systemctl reset-failed ryd-utc-admin 2>/dev/null
sudo systemctl restart ryd-utc-admin || exit 40
echo "restart_issued_at=$(date '+%F %T')"
# 等待启动（基线 ~14s，上限 60s）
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
# 进程 environ 新值指纹（生效实证）
EVFP=$(sudo cat /proc/$NP/environ | tr '\0' '\n' | sed -n 's/^OPENAPI_TOKEN=//p' | sha256sum | cut -c1-16)
echo "environ_new_fp16=$EVFP"
if [ "$EVFP" != "$NEWFP" ]; then echo "FATAL: environ token mismatch"; exit 50; fi
# N4 正例（新 token）＋反例（旧 token 必拒）：header 经 root-only 配置文件，不上命令行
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
echo "APPLY_UTC_DONE"