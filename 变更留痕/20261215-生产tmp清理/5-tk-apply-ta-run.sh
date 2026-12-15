#!/bin/bash
# ④a threeants unit TOKEN 轮换（机 5，CentOS7/systemd219，无 ss/--value）
# token 经 stdin 传入，零回显零落盘；重启前 official.log 必须先留档（截断式重定向铁律）
set -u
U=/etc/systemd/system/ryd-unicard-official.service
L=/usr/local/ryd-unicard/var/official.log
AD=/data/log-archive/ryd-unicard
BK=$AD/ryd-unicard-official.service.bak-token-20261214
LG=$AD/official.log.pre-token-20261214
TK=$(cat); TK=$(printf '%s' "$TK" | sed '1s/^\xef\xbb\xbf//' | tr -d '\r\n')
if ! printf '%s' "$TK" | grep -qE '^[0-9a-f]{64}$'; then echo "FATAL: stdin token shape invalid len=${#TK}"; exit 2; fi
NEWFP=$(printf '%s' "$TK" | sha256sum | cut -c1-16)
echo "new_token_fp16=$NEWFP"
# 前置闸门：unit 现态＝锚值；两个 -D 在位；磁盘余量
CUR=$(sudo sha256sum $U | cut -d' ' -f1)
if [ "$CUR" != "4a928353dcb3aa78dd209d8ee11786f1e525a6ab6b0a10503e030eefb20767cc" ]; then echo "FATAL: unit sha drift $CUR"; exit 10; fi
echo "pre_two_d_coef=$(sudo grep -c -- '-Dutc.agent-flow-coefficient=50' $U)"
echo "pre_two_d_rmin=$(sudo grep -c -- '-Dutc.agent-flow-recharge-min=0' $U)"
FREE=$(df -m /data | awk 'NR==2{print $4}')
echo "data_free_mb=$FREE"
if [ "$FREE" -lt 4096 ]; then echo "FATAL: /data free < 4GB"; exit 10; fi
# ★ official.log 留档（1.6GB，cp -p；先于一切重启动作）
echo "log_archive_start=$(date '+%F %T')"
sudo cp -p $L $LG || exit 30
echo "log_archive_end=$(date '+%F %T')"
echo "log_archived_bytes=$(sudo stat -c %s $LG)"
echo "log_live_bytes=$(sudo stat -c %s $L)"
# unit 备份（落 /data，禁落根分区；含旧明文严禁出机）
sudo cp -p $U $BK || exit 30
echo "backup_sha256=$(sudo sha256sum $BK | cut -d' ' -f1)"
echo "old_token_fp16=$(sudo sed -n 's/^Environment=OPENAPI_TOKEN=//p' $BK | sha256sum | cut -c1-16)"
# 替换（token 经 root-only 临时文件进 awk，不上命令行）
TF=/tmp/.tk-val-$$
(umask 077; printf '%s' "$TK" > $TF)
sudo awk 'BEGIN{ getline tk < "'"$TF"'" } { if ($0 ~ /^Environment=OPENAPI_TOKEN=/) print "Environment=OPENAPI_TOKEN=" tk; else print }' $U > /tmp/.unit-tk.new || exit 40
sudo shred -u $TF 2>/dev/null || sudo rm -f $TF
sudo cp /tmp/.unit-tk.new $U && sudo rm -f /tmp/.unit-tk.new || exit 40
CNT=$(sudo grep -c '^Environment=OPENAPI_TOKEN=' $U)
LINEFP=$(sudo sed -n 's/^Environment=OPENAPI_TOKEN=//p' $U | sha256sum | cut -c1-16)
echo "new_line_count=$CNT new_line_fp16=$LINEFP"
if [ "$CNT" != "1" ] || [ "$LINEFP" != "$NEWFP" ]; then echo "FATAL: replacement not landed"; exit 40; fi
echo "diff_changed_lines=$(sudo diff $BK $U | grep -c '^[<>]')"
echo "post_two_d_coef=$(sudo grep -c -- '-Dutc.agent-flow-coefficient=50' $U)"
echo "post_two_d_rmin=$(sudo grep -c -- '-Dutc.agent-flow-recharge-min=0' $U)"
echo "unit_new_sha256=$(sudo sha256sum $U | cut -d' ' -f1)"
echo "unit_new_bytes=$(sudo stat -c %s $U)"
echo "jar_sha256=$(sha256sum /usr/local/ryd-unicard/bin/unicard-official-1.0.0.jar | cut -d' ' -f1)"
# 重载＋重启（只动本单元，同机 5 服务严禁误伤）
OLDPID=$(systemctl show ryd-unicard-official -p MainPID | cut -d= -f2-)
sudo systemctl daemon-reload || exit 40
sudo systemctl reset-failed ryd-unicard-official 2>/dev/null
sudo systemctl restart ryd-unicard-official || exit 40
echo "restart_issued_at=$(date '+%F %T')"
# 等端口（基线 ~30s，上限 120s；netstat/proc 双判据，无 ss）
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
# 生效实证：进程 environ 新值指纹＋cmdline 两个 -D 真值
EVFP=$(sudo cat /proc/$NP/environ | tr '\0' '\n' | sed -n 's/^OPENAPI_TOKEN=//p' | sha256sum | cut -c1-16)
echo "environ_new_fp16=$EVFP"
if [ "$EVFP" != "$NEWFP" ]; then echo "FATAL: environ token mismatch"; exit 50; fi
CL=$(sudo cat /proc/$NP/cmdline | tr '\0' ' ')
echo "cmdline_coef_50=$(printf '%s' "$CL" | grep -c -- '-Dutc.agent-flow-coefficient=50')"
echo "cmdline_rmin_0=$(printf '%s' "$CL" | grep -c -- '-Dutc.agent-flow-recharge-min=0')"
unset TK
echo "APPLY_TA_DONE"