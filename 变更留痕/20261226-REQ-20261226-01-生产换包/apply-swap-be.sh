#!/bin/bash
# ============================================================================
# apply-swap-be.sh — utc-admin 生产换包核心写操作（SOP-01）
# 2026-12-26 REQ-20261226-01（裁-AA 已授权；三案同窗口同包）
# 新包 f6c9389 / e81c25d1…5343 / 108581900B
# 现役 d78ff168…f7246f7 / 108579003B（64bdc00）
# 备份名 ryd-utc-admin.jar.bak-20261226-pre-f6c9389
# 每一步失败即停（set -e 语义用显式 die），绝不带伤推进。
# ============================================================================
set -uo pipefail
die() { echo "ABORT: $*"; exit 1; }

CUR_SHA=d78ff168b7d2b40e813c608fc814326d96fb54c88a169f1e8dd93dd36f7246f7
NEW_SHA=e81c25d15619e8672f0fd824cfc37fc09a368b47de2061e2ed87031d57d15343
NEW_BYTES=108581900
APP=/data/apps/ryd-utc-admin
BAK=ryd-utc-admin.jar.bak-20261226-pre-f6c9389
UP=/tmp/ryd-utc-admin.jar.upload
S="sudo -n"

echo "=== apply-swap-be $(date -Is) ==="

# ---- 窗口守卫：HH:00–HH:04 禁重启；另留裕量，分钟 05–54 才允许 ----
MIN=$(date +%M)
if [ "$MIN" -lt 5 ] || [ "$MIN" -gt 54 ]; then
  die "重启窗口守卫：当前分钟 $MIN，须 05–54（避 HH:00–HH:04 MQ 峰值＋裕量）"
fi
echo "window_guard: MIN=$MIN OK"

cd "$APP" || die "cd $APP 失败"

# ---- 现役无漂移复核 ----
SHA=$(sha256sum ryd-utc-admin.jar | cut -d' ' -f1)
[ "$SHA" = "$CUR_SHA" ] || die "现役 sha 漂移: $SHA != $CUR_SHA"
echo "precheck_current_sha: MATCH ($SHA)"

# ---- 上传件复核 ----
USHA=$(sha256sum "$UP" | cut -d' ' -f1)
UBY=$(stat -c %s "$UP")
[ "$USHA" = "$NEW_SHA" ] || die "上传件 sha 不符: $USHA"
[ "$UBY" = "$NEW_BYTES" ] || die "上传件字节不符: $UBY"
echo "precheck_upload: MATCH ($USHA / $UBY)"

# ---- 禁动件 pre 指纹 ----
echo "---- immutable pre ----"
sha256sum application-prod.yml .env custom.env service.sh
$S sha256sum /etc/systemd/system/ryd-utc-admin.service

# ---- 备份（不可跳过）----
[ -e "$BAK" ] && die "备份名已存在: $BAK"
$S cp -p ryd-utc-admin.jar "$BAK" || die "备份 cp 失败"
BSHA=$(sha256sum "$BAK" | cut -d' ' -f1)
[ "$BSHA" = "$CUR_SHA" ] || die "备份 sha 不等于现役: $BSHA"
echo "backup: $BAK sha=$BSHA MATCH"
ls -l "$BAK"

# ---- 落盘 .new（跨盘 mv＝复制，先核对再原子切换）----
$S mv -f "$UP" ryd-utc-admin.jar.new || die "mv upload->.new 失败"
NSHA=$(sha256sum ryd-utc-admin.jar.new | cut -d' ' -f1)
[ "$NSHA" = "$NEW_SHA" ] || die ".new sha 不符: $NSHA（现役未动，可停手）"
$S chown runyd:runyd ryd-utc-admin.jar.new
$S chmod 644 ryd-utc-admin.jar.new
echo "staged_new_sha: MATCH ($NSHA)"
DROP_TS=$(date -Is)
echo "drop_ts=$DROP_TS"

# ---- 同盘原子切换 ----
$S mv -f ryd-utc-admin.jar.new ryd-utc-admin.jar || die "mv .new->现役 失败"
LSHA=$(sha256sum ryd-utc-admin.jar | cut -d' ' -f1)
[ "$LSHA" = "$NEW_SHA" ] || die "切换后现役 sha 不符: $LSHA"
echo "live_sha_after_mv: MATCH ($LSHA)"
ls -l ryd-utc-admin.jar

# ---- 重启 ----
$S systemctl restart ryd-utc-admin
echo "restart_rc=$?"
sleep 20

# ---- 运行态取证 ----
echo "---- systemd ----"
systemctl show ryd-utc-admin -p MainPID -p ExecMainStartTimestamp -p NRestarts -p ActiveState -p SubState
echo "---- port 8001 ----"
$S ss -ltnp | grep 8001
echo "---- live jar ----"
sha256sum ryd-utc-admin.jar
stat -c '%s %U:%G %a %y' ryd-utc-admin.jar
echo "---- immutable post ----"
sha256sum application-prod.yml .env custom.env service.sh
$S sha256sum /etc/systemd/system/ryd-utc-admin.service
echo "---- started / profiles（今日 info 日志）----"
INFO=$($S find /data/logs/ryd-utc-admin -maxdepth 2 -name '*info*.log' -type f -printf '%T@ %p\n' | sort -rn | head -1 | cut -d' ' -f2-)
echo "info_log=$INFO"
$S grep -c 'Started UtcAdminApp' "$INFO"
$S grep 'Started UtcAdminApp' "$INFO" | tail -2
$S grep 'profiles are active' "$INFO" | tail -1
echo "=== apply-swap-be done $(date -Is) ==="