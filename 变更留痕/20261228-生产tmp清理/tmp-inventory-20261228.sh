#!/usr/bin/env bash
# 20261228 生产 /tmp 清理·第一步：只读盘点（零删除零写入，仅 /tmp 输出件）
# 目的：①/tmp 全量清单（识别本批过程件）②回退备份在位且 sha 与锚一致 ③现役 jar/dist 未受影响
set -uo pipefail
OUT="/tmp/utc-tmpinv-20261228.txt"
exec > >(tee "$OUT") 2>&1
SUDO="sudo -n"; $SUDO true 2>/dev/null || SUDO=""
echo "== tmp inventory 20261228 (read-only) =="
date '+%F %T %Z'

echo "== A. /tmp top-level listing =="
ls -la --time-style=long-iso /tmp

echo "== B. /tmp regular files sha256 (sh/txt/log/json only, maxdepth 1) =="
find /tmp -maxdepth 1 -type f \( -name '*.sh' -o -name '*.txt' -o -name '*.log' -o -name '*.json' \) -print0 | sort -z | xargs -0 -r sha256sum

echo "== C. dist upload staging dirs =="
find /tmp -maxdepth 2 -type d -name '*00329ee*' -print
find /tmp -maxdepth 2 -type d -name '*dist*upload*' -print
for D in $(find /tmp -maxdepth 1 -type d -name '*00329ee*'); do
  echo "-- $D file count:"; find "$D" -type f | wc -l
  echo "-- $D SHA256SUMS head:"; find "$D" -maxdepth 1 -iname '*sums*' -exec head -3 {} \;
done
find /tmp -maxdepth 1 -type f -iname '*sums*' -print

echo "== D. rollback backups in place (sha vs anchor) =="
echo "-- jar backup (expect d78ff168b7d2b40e813c608fc814326d96fb54c88a169f1e8dd93dd36f7246f7 / 108579003):"
$SUDO sha256sum /data/apps/ryd-utc-admin/ryd-utc-admin.jar.bak-20261226-pre-f6c9389
$SUDO stat -c '%s %y %U:%G %a' /data/apps/ryd-utc-admin/ryd-utc-admin.jar.bak-20261226-pre-f6c9389
echo "-- live jar (expect e81c25d15619e8672f0fd824cfc37fc09a368b47de2061e2ed87031d57d15343 / 108581900):"
$SUDO sha256sum /data/apps/ryd-utc-admin/ryd-utc-admin.jar
echo "-- fe backups index.html (expect ee3eec79… / 685):"
for B in dist.pre-G2-20261226 dist.old-G2-20261226; do
  $SUDO sha256sum "/data/html/ryd-utc-admin/$B/index.html"
  echo "-- $B file count:"; $SUDO find "/data/html/ryd-utc-admin/$B" -type f | wc -l
done
echo "-- live dist index.html (expect e0675d75d7b411dfc7d22ada5340c78da8dbf1f2d4b30333fd9e453fe0ef55c2 / 685):"
$SUDO sha256sum /data/html/ryd-utc-admin/dist/index.html
echo "-- live dist file count (expect 186):"; $SUDO find /data/html/ryd-utc-admin/dist -type f | wc -l

echo "== E. service health (read-only) =="
systemctl show ryd-utc-admin -p MainPID -p NRestarts -p ActiveState -p ExecMainStartTimestamp
echo "== done; output=$OUT =="