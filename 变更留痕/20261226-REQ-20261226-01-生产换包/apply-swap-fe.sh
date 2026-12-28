#!/bin/bash
# ============================================================================
# apply-swap-fe.sh — admin-web 静态 dist 生产替换（SOP-04 §A，零 nginx 动作）
# 2026-12-26 REQ-20261225-01/02（裁-AA 已授权；硬前置＝后端换包七判据＋12/12 PASS）
# 新 dist-00329ee：index e0675d75…55c2 / js index.7796dc23 016b65c9…a3a16 / css 293e09e1…34b2
# 现役锚：index ee3eec79…9185 / js index.0e0cb01e 40c1fece…94e8 / css 293e09e1…34b2
# 备份 dist.pre-G2-20261226；旧目录 dist.old-G2-20261226（带日期，禁无日期旧名）
# ============================================================================
set -uo pipefail
die() { echo "ABORT: $*"; exit 1; }

IDX_OLD=ee3eec792c503d3f8fcdf0f7fae01d560aaf085a306807fa95304e593d089185
JS_OLD=40c1fece06ee3fb56a8446c95d2f32e82a54ac867ed5e8010eb355d5db3794e8
CSS_SHA=293e09e129cfcdad9dcb6f1dd13e88871a0e0ff548b92abfba17efcfdd9734b2
IDX_NEW=e0675d75d7b411dfc7d22ada5340c78da8dbf1f2d4b30333fd9e453fe0ef55c2
JS_NEW=016b65c9134bfe074e1a6e80de86711b7c19ce22d1ca3fd8299f84bbd45a3a16
VHOST_SHA=db1a0c12470d79d3845fb4a584cbad50dccf9c082cc4e10a48f28e90522c3133
VHOST=/usr/local/openresty/nginx/conf/servers/ryd-utc.conf
ROOT=/data/html/ryd-utc-admin
PRE=dist.pre-G2-20261226
OLD=dist.old-G2-20261226
UP=/tmp/dist-00329ee-upload
SUMS=/tmp/dist-00329ee-SHA256SUMS.txt
S="sudo -n"

echo "=== apply-swap-fe $(date -Is) ==="
cd "$ROOT" || die "cd $ROOT 失败"

# ---- 前置锚逐字核对 ----
A=$(sha256sum dist/index.html | cut -d' ' -f1)
[ "$A" = "$IDX_OLD" ] || die "现役 index 漂移: $A"
A=$(sha256sum dist/assets/index.0e0cb01e.js | cut -d' ' -f1)
[ "$A" = "$JS_OLD" ] || die "现役 js 漂移: $A"
A=$(sha256sum dist/assets/index.293e09e1.css | cut -d' ' -f1)
[ "$A" = "$CSS_SHA" ] || die "现役 css 漂移: $A"
A=$($S sha256sum "$VHOST" | cut -d' ' -f1)
[ "$A" = "$VHOST_SHA" ] || die "vhost 漂移: $A"
NPID=$(ps -o pid= -p 93674 | tr -d ' ')
[ "$NPID" = "93674" ] || die "nginx master pid 变化: $NPID"
CNT=$(find dist -type f | wc -l)
echo "precheck: index/js/css/vhost MATCH; nginx_master=93674; live_files=$CNT (expect 146)"
[ "$CNT" -eq 146 ] || die "现役文件数漂移: $CNT"

# ---- 备份（回滚唯一来源）----
[ -e "$PRE" ] && die "备份名已存在: $PRE"
$S cp -a dist "$PRE" || die "备份 cp -a 失败"
A=$(sha256sum "$PRE/index.html" | cut -d' ' -f1)
[ "$A" = "$IDX_OLD" ] || die "备份 index sha 不等于现役: $A"
echo "backup: $PRE index_sha MATCH"

# ---- staging（同分区 /data；/tmp 上传件 cp -a 过来）----
[ -e dist.new ] && die "dist.new 已存在"
[ -e "$OLD" ] && die "$OLD 已存在"
$S cp -a "$UP" dist.new || die "staging cp 失败"
$S chown -R nlxq:nlxq dist.new
$S find dist.new -type d -exec chmod 755 {} +
$S find dist.new -type f -exec chmod 644 {} +
( cd dist.new && sha256sum -c "$SUMS" > /tmp/fe-staging-check.txt 2>&1 )
RC=$?
OK=$(grep -c ': OK$' /tmp/fe-staging-check.txt)
[ "$RC" -eq 0 ] && [ "$OK" -eq 65 ] || { cat /tmp/fe-staging-check.txt; die "staging 校验失败 rc=$RC OK=$OK"; }
A=$(sha256sum dist.new/index.html | cut -d' ' -f1)
[ "$A" = "$IDX_NEW" ] || die "staging index sha 不符: $A"
echo "staging: 65/65 OK; index_sha MATCH ($A)"

# ---- 旧 assets 并留（强制，缓存期旧页不 404）----
$S cp -an dist/assets/. dist.new/assets/ || die "旧 assets 并留失败"
A=$(sha256sum dist.new/index.html | cut -d' ' -f1)
[ "$A" = "$IDX_NEW" ] || die "并留后 index 被覆盖: $A"
NCNT=$(find dist.new -type f | wc -l)
echo "merged: dist.new files=$NCNT (expect 146+65-同名)"

# ---- 双 mv（同分区原子）----
$S mv dist "$OLD" || die "mv dist->$OLD 失败"
$S mv dist.new dist || die "mv dist.new->dist 失败（立即回滚：sudo mv $OLD dist）"
ls -ld dist "$OLD" "$PRE"

# ---- 五判据 ----
echo "---- judge 1: served index sha ----"
A=$(curl -s http://127.0.0.1:8000/ -H 'Host: utc.nlxq.net' | sha256sum | cut -d' ' -f1)
echo "served_index_sha=$A"
[ "$A" = "$IDX_NEW" ] || die "判据1 FAIL: served index != 新锚"
echo "---- judge 2: new js/css 200 + sha ----"
C=$(curl -s -o /tmp/fe-new-js.bin -w '%{http_code}' http://127.0.0.1:8000/assets/index.7796dc23.js -H 'Host: utc.nlxq.net')
A=$(sha256sum /tmp/fe-new-js.bin | cut -d' ' -f1)
echo "new_js http=$C sha=$A"
[ "$C" = "200" ] && [ "$A" = "$JS_NEW" ] || die "判据2 FAIL: new js"
C=$(curl -s -o /tmp/fe-new-css.bin -w '%{http_code}' http://127.0.0.1:8000/assets/index.293e09e1.css -H 'Host: utc.nlxq.net')
A=$(sha256sum /tmp/fe-new-css.bin | cut -d' ' -f1)
echo "new_css http=$C sha=$A"
[ "$C" = "200" ] && [ "$A" = "$CSS_SHA" ] || die "判据2 FAIL: new css"
echo "---- judge 3: old js 200 + sha（缓存期不 404）----"
C=$(curl -s -o /tmp/fe-old-js.bin -w '%{http_code}' http://127.0.0.1:8000/assets/index.0e0cb01e.js -H 'Host: utc.nlxq.net')
A=$(sha256sum /tmp/fe-old-js.bin | cut -d' ' -f1)
echo "old_js http=$C sha=$A"
[ "$C" = "200" ] && [ "$A" = "$JS_OLD" ] || die "判据3 FAIL: old js"
echo "---- judge 4: vhost sha 不变 ----"
A=$($S sha256sum "$VHOST" | cut -d' ' -f1)
echo "vhost_sha=$A"
[ "$A" = "$VHOST_SHA" ] || die "判据4 FAIL: vhost 被改"
echo "---- judge 5: nginx 零动作 ----"
NPID=$(ps -o pid= -p 93674 | tr -d ' ')
echo "nginx_master_pid=$NPID"
[ "$NPID" = "93674" ] || die "判据5 FAIL: nginx master 变化"
ps -o lstart= -p 93674
echo "---- live file count ----"
find dist -type f | wc -l
echo "=== apply-swap-fe done $(date -Is) ==="