#!/bin/bash
# N4 正例 code 提取口径复核（只输出 code/msg 片段与字节数，禁输出 data 正文）
set -u
CF=/tmp/.tk-curl2-$$
if [ -f /data/apps/agent-mp/.env ]; then
  E=/data/apps/agent-mp/.env
  URL=$(sed -n 's/^AGENTMP_UTC_SERVER_URL=//p' $E); URL=${URL%/}
  case "$URL" in */manage) EP="$URL/openapi/agent/list" ;; *) EP="$URL/manage/openapi/agent/list" ;; esac
  (umask 077; sed -n 's/^AGENTMP_UTC_OPENAPI_TOKEN=/header = "X-Openapi-Token: /p' $E | sed 's/$/"/' > $CF)
else
  U=/etc/systemd/system/ryd-utc-admin.service
  EP=http://127.0.0.1:8001/manage/openapi/agent/list
  (umask 077; sudo sed -n 's/^Environment=OPENAPI_TOKEN=/header = "X-Openapi-Token: /p' $U | sed 's/$/"/' > $CF)
fi
POS=$(curl -s -m 15 -K $CF -X POST "$EP" -H 'Content-Type: application/json' -d '{"page":0,"size":1}')
echo "endpoint_host=$(printf '%s' "$EP" | sed 's#https\{0,1\}://##; s#/.*##')"
echo "resp_bytes=$(printf '%s' "$POS" | wc -c)"
echo "code_snippet=$(printf '%s' "$POS" | grep -o '"code"[^,}]*' | head -n 1)"
echo "msg_snippet=$(printf '%s' "$POS" | grep -o '"msg"[^,}]*' | head -n 1)"
echo "has_data=$(printf '%s' "$POS" | grep -c '"data"')"
shred -u $CF 2>/dev/null || rm -f $CF
echo "N4CODE_PROBE_DONE"