#!/bin/bash
# REQ-20261207-01 T3-A 只读侦察（G1 换包前）
# 生产机只读命令：date/ls/stat/sha256sum/systemctl show/curl GET/grep/tail/find
# 唯一写入＝本脚本自身输出文件 /tmp/t3-recon-20261213.txt（SOP-01 §1 只读基线通道同款 /tmp 落点）
# systemd 219：show 用 -p KEY | cut -d= -f2-（禁 --value）
set -u
OUT=/tmp/t3-recon-20261213.txt
SUDO="sudo -n"
$SUDO true 2>/dev/null || SUDO=""
exec > "$OUT" 2>&1
echo "T3_RECON_START $(date '+%F %T %Z')"
echo "== 1. 现役 jar 指纹（锚 CURRENT d9e026a1…:108563255） =="
$SUDO sha256sum /data/apps/ryd-utc-admin/ryd-utc-admin.jar
$SUDO stat -c 'bytes=%s mtime=%y owner=%U:%G' /data/apps/ryd-utc-admin/ryd-utc-admin.jar
echo "== 2. 回滚备份在位性（锚 ROLLBACK f3ddcdb7…:108562566） =="
$SUDO ls -l /data/apps/ryd-utc-admin/ | grep -i bak
$SUDO sha256sum /data/apps/ryd-utc-admin/ryd-utc-admin.jar.bak-20261202-pre-e15e256
$SUDO stat -c 'bytes=%s' /data/apps/ryd-utc-admin/ryd-utc-admin.jar.bak-20261202-pre-e15e256
echo "== 3. 服务面（MainPID 基线 3924627） =="
systemctl show ryd-utc-admin -p MainPID -p NRestarts -p ExecMainStartTimestamp -p ActiveState -p SubState | cut -d= -f2- | paste -sd'|' -
echo "labels=MainPID|NRestarts|ExecMainStartTimestamp|ActiveState|SubState"
$SUDO ss -ltn | grep ':8001 ' || echo "PORT_8001_NOT_LISTEN"
echo "== 4. 四禁动件＋unit sha256 复采 =="
cd /data/apps/ryd-utc-admin || exit 9
for f in application-prod.yml .env custom.env service.sh; do
  $SUDO sha256sum "$f"; $SUDO stat -c 'bytes=%s' "$f"
done
$SUDO sha256sum /etc/systemd/system/ryd-utc-admin.service
$SUDO stat -c 'bytes=%s' /etc/systemd/system/ryd-utc-admin.service
echo "== 5. 重启窗口（HH:00-HH:04 禁） =="
date '+now=%F %T %Z minute=%M'
echo "== 6. xxl-job 执行器注册状态（只读日志尾部） =="
INFO_LOG=$($SUDO find /data/logs/ryd-utc-admin -maxdepth 2 -name '*info*.log' -type f -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2-)
echo "info_log=$INFO_LOG"
if [ -n "$INFO_LOG" ]; then
  echo "-- tail 5000 内 regist 相关行（末 12 行，截 200 字符） --"
  $SUDO tail -5000 "$INFO_LOG" | grep -iE 'regist' | tail -12 | cut -c1-200
  echo "-- tail 5000 内 executor/JobThread 命中计数 --"
  $SUDO tail -5000 "$INFO_LOG" | grep -cE 'xxl-job|JobThread' || true
  echo "-- info 日志末行时刻 --"
  $SUDO tail -1 "$INFO_LOG" | cut -c1-24
fi
echo "== 7. 健康 curl GET（机内回环） =="
curl -s -m 10 -o /dev/null -w 'health_http=%{http_code}\n' http://127.0.0.1:8001/manage/
echo "T3_RECON_END $(date '+%F %T %Z')"