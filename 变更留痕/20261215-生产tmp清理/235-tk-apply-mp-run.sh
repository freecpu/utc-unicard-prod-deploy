#!/bin/bash
# ④c agent-mp .env TOKEN 轮换（机 235，compose-build 形态，禁 docker cp）
# token 经 stdin 传入，零回显零落盘；键名实测＝AGENTMP_UTC_OPENAPI_TOKEN（T3 草稿旧写 UTC_OPENAPI_TOKEN 已勘误）
set -u
R=/data/apps/agent-mp
E=$R/.env
BK=$R/.env.bak-token-20261214
TK=$(cat); TK=$(printf '%s' "$TK" | sed '1s/^\xef\xbb\xbf//' | tr -d '\r\n')
if ! printf '%s' "$TK" | grep -qE '^[0-9a-f]{64}$'; then echo "FATAL: stdin token shape invalid len=${#TK}"; exit 2; fi
NEWFP=$(printf '%s' "$TK" | sha256sum | cut -c1-16)
echo "new_token_fp16=$NEWFP"
# 前置闸门：.env 现态＝侦察值；键数/权限/键行唯一
CUR=$(sha256sum $E | cut -d' ' -f1)
if [ "$CUR" != "26d24ea6c5b629abdcae37fbac192878e43754e276d6855ccceda449047ed480" ]; then echo "FATAL: env sha drift $CUR"; exit 10; fi
echo "pre_key_total=$(grep -c '=' $E)"
echo "pre_token_lines=$(grep -c '^AGENTMP_UTC_OPENAPI_TOKEN=' $E)"
echo "pre_perm_owner=$(stat -c '%a %U' $E)"
# 基线：redis 容器/nginx/vhost（事后须零漂移）
REDIS_STARTED=$(docker inspect agentmp-redis --format '{{.State.StartedAt}}')
echo "redis_started_before=$REDIS_STARTED"
NGINX_BEFORE=$(systemctl show nginx -p MainPID --value 2>/dev/null)
echo "nginx_master_before=$NGINX_BEFORE"
echo "vhost_sha_before=$(sudo sha256sum /etc/nginx/sites-available/agentmp.conf | cut -d' ' -f1)"
# 备份（含旧明文，严禁出机；600 口径）
cp -p $E $BK || exit 30
echo "backup_sha256=$(sha256sum $BK | cut -d' ' -f1)"
echo "old_token_fp16=$(sed -n 's/^AGENTMP_UTC_OPENAPI_TOKEN=//p' $BK | sha256sum | cut -c1-16)"
# 替换（token 经 600 临时文件进 awk，不上命令行）
TF=$R/.tk-val-$$
(umask 077; printf '%s' "$TK" > $TF)
awk 'BEGIN{ getline tk < "'"$TF"'" } { if ($0 ~ /^AGENTMP_UTC_OPENAPI_TOKEN=/) print "AGENTMP_UTC_OPENAPI_TOKEN=" tk; else print }' $E > $E.tmp || exit 40
shred -u $TF 2>/dev/null || rm -f $TF
chmod 600 $E.tmp && mv -f $E.tmp $E || exit 40
CNT=$(grep -c '^AGENTMP_UTC_OPENAPI_TOKEN=' $E)
LINEFP=$(sed -n 's/^AGENTMP_UTC_OPENAPI_TOKEN=//p' $E | sha256sum | cut -c1-16)
echo "new_line_count=$CNT new_line_fp16=$LINEFP"
if [ "$CNT" != "1" ] || [ "$LINEFP" != "$NEWFP" ]; then echo "FATAL: replacement not landed"; exit 40; fi
echo "post_key_total=$(grep -c '=' $E)"
echo "post_perm_owner=$(stat -c '%a %U' $E)"
echo "env_new_sha256=$(sha256sum $E | cut -d' ' -f1)"
echo "diff_changed_lines=$(diff $BK $E | grep -c '^[<>]')"
# recreate app（compose 形态；redis 不动）
cd $R || exit 40
docker compose up -d app || exit 40
echo "recreate_issued_at=$(date '+%F %T')"
# 等 healthy（启动基线 ~40s＋start_period 60s，上限 240s）
for i in $(seq 1 80); do
  sleep 3
  H=$(docker inspect agentmp-app --format '{{.State.Health.Status}}' 2>/dev/null)
  if [ "$H" = "healthy" ]; then break; fi
done
echo "app_health=$(docker inspect agentmp-app --format '{{.State.Health.Status}}')"
echo "app_restart_count=$(docker inspect agentmp-app --format '{{.RestartCount}}')"
echo "app_started_line=$(docker logs agentmp-app 2>&1 | grep -a 'Started AgentMpApplication' | tail -n 1 | sed 's/.*Started/Started/')"
# 生效实证：容器 env 新值指纹
EVFP=$(docker exec agentmp-app printenv AGENTMP_UTC_OPENAPI_TOKEN | tr -d '\n' | sha256sum | cut -c1-16)
echo "container_new_fp16=$EVFP"
if [ "$EVFP" != "$NEWFP" ]; then echo "FATAL: container token mismatch"; exit 50; fi
# 零漂移复核
echo "redis_started_after=$(docker inspect agentmp-redis --format '{{.State.StartedAt}}')"
echo "nginx_master_after=$(systemctl show nginx -p MainPID --value 2>/dev/null)"
echo "vhost_sha_after=$(sudo sha256sum /etc/nginx/sites-available/agentmp.conf | cut -d' ' -f1)"
echo "port7013=$(ss -ltn | grep ':7013 ' | awk '{print $4}')"
# 跨机 N4 正反例（用 .env 的 UTC_SERVER_URL＋token，经 curl -K 配置文件不上命令行）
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
echo "APPLY_MP_DONE"