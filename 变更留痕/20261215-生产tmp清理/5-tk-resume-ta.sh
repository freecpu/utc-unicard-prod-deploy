#!/bin/bash
# ④a 续跑（机 5）：替换已落地；日志留档 r2 刷新→验证→重启→判据（systemd219 兼容）
set -u
U=/etc/systemd/system/ryd-unicard-official.service
L=/usr/local/ryd-unicard/var/official.log
AD=/data/log-archive/ryd-unicard
BK=$AD/ryd-unicard-official.service.bak-token-20261214
LG=$AD/official.log.pre-token-20261214-r2
TK=$(cat); TK=$(printf '%s' "$TK" | sed '1s/^\xef\xbb\xbf//' | tr -d '\r\n')
if ! printf '%s' "$TK" | grep -qE '^[0-9a-f]{64}$'; then echo "FATAL: stdin token shape invalid len=${#TK}"; exit 2; fi
NEWFP=$(printf '%s' "$TK" | sha256sum | cut -c1-16)
echo "expect_fp16=$NEWFP"
LINEFP=$(sudo sed -n 's/^Environment=OPENAPI_TOKEN=//p' $U | tr -d '\n' | sha256sum | cut -c1-16)
echo "landed_fp16=$LINEFP"
if [ "$LINEFP" != "$NEWFP" ]; then echo "FATAL: landed token != expected"; exit 10; fi
echo "diff_changed_lines=$(sudo diff $BK $U | grep -c '^[<>]')"
echo "backup_sha256=$(sudo sha256sum $BK | cut -d' ' -f1)"
echo "post_two_d_coef=$(sudo grep -c -- '-Dutc.agent-flow-coefficient=50' $U)"
echo "post_two_d_rmin=$(sudo grep -c -- '-Dutc.agent-flow-recharge-min=0' $U)"
echo "unit_sha256=$(sudo sha256sum $U | cut -d' ' -f1)"
echo "unit_bytes=$(sudo stat -c %s $U)"
echo "jar_sha256=$(sha256sum /usr/local/ryd-unicard/bin/unicard-official-1.0.0.jar | cut -d' ' -f1)"
echo "log_archive_r1_bytes=$(sudo stat -c %s $AD/official.log.pre-token-20261214)"
# 重启前刷新留档（r1 是 15:35 快照，补最新尾部；两份都保留）
echo "log_archive_r2_start=$(date '+%F %T')"
sudo cp -p $L $LG || exit 30
echo "log_archive_r2_end=$(date '+%F %T')"
echo "log_archived_r2_bytes=$(sudo stat -c %s $LG)"
OLDPID=$(systemctl show ryd-unicard-official -p MainPID | cut -d= -f2-)
sudo systemctl daemon-reload || exit 40
sudo systemctl reset-failed ryd-unicard-official 2>/dev/null
sudo systemctl restart ryd-unicard-official || exit 40
echo "restart_issued_at=$(date '+%F %T')"
for i in $(seq 1 60); do
  sleep 2
  if netstat -ltn 2>/dev/null | grep -q ':7003 '; then break; fi
done
NP=$(systemctl show ryd-unicard-official -p MainPID | cut -d= -f2-)
echo "MainPID_old=$OLDPID MainPID_new=$NP"
echo "ExecMainStartTimestamp=$(systemctl show ryd-unicard-official -p ExecMainStartTimestamp | cut -d= -f2-)"
echo "port7003_netstat=$(netstat -ltn 2>/dev/null | grep -c ':7003 ')"
echo "started_line=$(sudo grep -a 'Started OfficialApplication' $L | tail -n 1 | sed 's/.*Started/Started/')"
echo "log_new_bytes=$(sudo stat -c %s $L)"
EVFP=$(sudo cat /proc/$NP/environ | tr '\0' '\n' | sed -n 's/^OPENAPI_TOKEN=//p' | tr -d '\n' | sha256sum | cut -c1-16)
echo "environ_new_fp16=$EVFP"
if [ "$EVFP" != "$NEWFP" ]; then echo "FATAL: environ token mismatch"; exit 50; fi
CL=$(sudo cat /proc/$NP/cmdline | tr '\0' ' ')
echo "cmdline_coef_50=$(printf '%s' "$CL" | grep -c -- '-Dutc.agent-flow-coefficient=50')"
echo "cmdline_rmin_0=$(printf '%s' "$CL" | grep -c -- '-Dutc.agent-flow-recharge-min=0')"
unset TK
echo "RESUME_TA_DONE"