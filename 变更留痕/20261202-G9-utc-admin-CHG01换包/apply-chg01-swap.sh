#!/bin/bash
# ============================================================================
# apply-chg01-swap.sh — REQ-20261124-02 CHG-01 生产换包（G9）
# 依据：sop/SOP-01-utc-admin-生产换包.md §3 备份 / §4 落盘+重启
# 执行时刻：2026-12-02 21:1x CST（已避开 HH:00-HH:04 峰值窗，实测 21:00-21:04 单分钟 1334~1514 行）
#
# 设计要点：
#   - 每步失败即 exit，退出码 20-27 区分失败点
#   - 备份 sha256 必须等于现役值，否则不换包（SOP §3）
#   - /tmp 与 /data 不同文件系统，第一步 mv 实为 copy+delete；
#     第二步同盘 mv 才是原子重命名（SOP §4 的两步设计正是为此）
#   - mv 保留源文件属主，故替换后新 jar 仍为 runyd:runyd，不会变 root:root
# ============================================================================
set -u

APP=/data/apps/ryd-utc-admin
JAR=$APP/ryd-utc-admin.jar
NEW=/tmp/ryd-utc-admin.jar.upload
BAK=$APP/ryd-utc-admin.jar.bak-20261202-pre-e15e256

EXPECTED_NEW=d9e026a1454fbce28f97b17e001b57b755bd59954e63004cda26e8f3e4bed24a
EXPECTED_OLD=f3ddcdb77beabb36ae3b1dc8c98366a235a65465e67843cd54337ee5950a9060

echo "==S0_PRECHECK=="
date -Is
if [ -e "$BAK" ]; then echo "ABORT: backup target already exists [$BAK]"; exit 20; fi
OLD_NOW=$(sudo sha256sum "$JAR" | cut -d' ' -f1)
echo "current_sha=$OLD_NOW"
[ "$OLD_NOW" = "$EXPECTED_OLD" ] || { echo "ABORT: current jar drifted, not swapping"; exit 21; }

echo "==S1_UPLOAD_VERIFY=="
U=$(sha256sum "$NEW" | cut -d' ' -f1)
echo "upload_sha=$U"
[ "$U" = "$EXPECTED_NEW" ] || { echo "ABORT: upload sha mismatch"; exit 22; }

echo "==S2_BACKUP=="
sudo cp -p "$JAR" "$BAK" || { echo "ABORT: backup copy failed"; exit 23; }
B=$(sudo sha256sum "$BAK" | cut -d' ' -f1)
echo "backup_sha=$B"
[ "$B" = "$EXPECTED_OLD" ] || { echo "ABORT: backup sha != current"; exit 24; }

echo "==S3_SWAP=="
sudo mv -f "$NEW" "$JAR.new" || { echo "ABORT: stage to .new failed"; exit 25; }
sudo mv -f "$JAR.new" "$JAR" || { echo "ABORT: atomic swap failed"; exit 26; }
C=$(sudo sha256sum "$JAR" | cut -d' ' -f1)
echo "installed_sha=$C"
[ "$C" = "$EXPECTED_NEW" ] || { echo "ABORT: installed sha mismatch - ROLLBACK REQUIRED"; exit 27; }

echo "==S4_RESTART=="
sudo systemctl restart ryd-utc-admin
echo "restart_rc=$?"

echo "==S5_WAIT18S=="
sleep 18

echo "==S6_STATE=="
sudo systemctl show ryd-utc-admin -p MainPID -p ExecMainStartTimestamp -p ActiveState -p SubState | cut -d= -f2-

echo "==S7_PORT=="
sudo ss -ltn | grep ':8001 '

echo "==S8_FILES=="
ls -l "$JAR" "$BAK"

echo "==DONE=="
