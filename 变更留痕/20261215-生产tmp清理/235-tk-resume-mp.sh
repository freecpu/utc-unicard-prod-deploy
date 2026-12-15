#!/bin/bash
# ④c 续跑（机 235）：.env 替换已落地；验证→compose recreate→判据→跨机 N4 正反例
set -u
R=/data/apps/agent-mp
E=$R/.env
BK=$R/.env.bak-token-20261214
TK=$(cat); TK=$(printf '%s' "$TK" | sed '1s/^\xef\xbb\xbf//' | tr -d '\r\n')
if ! printf '%s' "$TK" | grep -qE '^[0-9a-f]{64}$'; then echo "FATAL: stdin token shape invalid len=${#TK}"; exit 2; fi
NEWFP=$(printf '%s' "$TK" | sha256sum | cut -c1-16)
echo "expect_fp16=$NEWFP"
LINEFP=$(sed -n 's/^AGENTMP_UTC_OPENAPI_TOKEN=//p' $E | tr -d '\n' | sha256sum | cut -c1-16)
echo "landed_fp16=$LINEFP"
if [ "$LINEFP" != "$NEWFP" ]; then echo "FATAL: landed token != expected"; exit 10; fi
echo "diff_changed_lines=$(diff $BK $E | grep -c '^[<>]')"
echo "backup_sha256=$(sha256sum $BK | cut -d' ' -f1)"
echo "env_sha256=$(sha256sum $E | cut -d' ' -f1)"
echo "key_total=$(grep -c '=' $E)"
echo "perm_owner=$(stat -c '%a %U' $E)"
REDIS_STARTED=$(docker inspect agentmp-redis --format '{{.State.StartedAt}}')
echo "redis_started_before=$REDIS_STARTED"
echo "nginx_master_before=$(systemctl show nginx -p MainPID --value 2>/dev/null)"
echo "vhost_sha_before=$(sudo sha256sum /etc/nginx/sites-available/agentmp.conf | cut -d' ' -f1)"
cd $R || exit 40
docker compose up -d app || exit 40
echo "recreate_issued_at=$(date '+%F %T')"
for i in $(seq 1 80); do
  sleep 3
  H=$(docker inspect agentmp-app --format '{{.State.Health.Status}}' 2>/dev/null)
  if [ "$H" = "healthy" ]; then break; fi
done
echo "app_health=$(docker inspect agentmp-app --format '{{.State.Health.Status}}')"
echo "app_restart_count=$(docker inspect agentmp-app --format '{{.RestartCount}}')"
echo "app_started_line=$(docker logs agentmp-app 2>&1 | grep -a 'Started AgentMpApplication' | tail -n 1 | sed 's/.*Started/Started/')"
EVFP=$(docker exec agentmp-app printenv AGENTMP_UTC_OPENAPI_TOKEN | tr -d '\n' | sha256sum | cut -c1-16)
echo "container_new_fp16=$EVFP"
if [ "$EVFP" != "$NEWFP" ]; then echo "FATAL: container token mismatch"; exit 50; fi
echo "redis_started_after=$(docker inspect agentmp-redis --format '{{.State.StartedAt}}')"
echo "nginx_master_after=$(systemctl show nginx -p MainPID --value 2>/dev/null)"
echo "vhost_sha_after=$(sudo sha256sum /etc/nginx/sites-available/agentmp.conf | cut -d' ' -f1)"
echo "port7013=$(ss -ltn | grep ':7013 ' | awk '{print $4}')"
# 跨机 N4 正反例（.env 的 UTC_SERVER_URL＋token，curl -K 配置文件不上命令行）
URL=$(sed -n 's/^AGENTMP_UTC_SERVER_URL=//p' $E); URL=${URL%/}
case "$URL" in */manage) EP="$URL/openapi/agent/list" ;; *) EP="$URL/manage/openapi/agent/list" ;; esac
CF=$R/.tk-curl-$$
(umask 077; sed -n 's/^AGENTMP_UTC_OPENAPI_TOKEN=/header = "X-Openapi-Token: /p' $E | sed 's/$/"/' > $CF)
POS=$(curl -s -m 15 -K $CF -X POST "$EP" -H 'Content-Type: application/json' -d '{"page":0,"size":1}')
echo "n4_cross_code=$(printf '%s' "$POS" | sed -n 's/.*"code":\(-\?[0-9]*\).*/\1/p')"
echo "n4_cross_has_data=$(printf '%s' "$POS" | grep -c '"data"')"
(umask 077; sed -n 's/^AGENTMP_UTC_OPENAPI_TOKEN=/header = "X-Openapi-Token: /p' $BK | sed 's/$/"/' > $CF)
NEG=$(curl -s -m 15 -K $CF -X POST "$EP" -H 'Content-Type: application/json' -d '{"page":0,"size":1}')
echo "n4_cross_old_rejected=$(printf '%s' "$NEG" | grep -c '准入校验失败')"
shred -u $CF 2>/dev/null || rm -f $CF
unset TK
echo "RESUME_MP_DONE"