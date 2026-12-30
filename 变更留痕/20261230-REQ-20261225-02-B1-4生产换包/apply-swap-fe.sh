#!/bin/bash
# ============================================================================
# b14p-swap.sh — admin-web 静态 dist 生产替换（SOP-04 §A，零 nginx 动作）
# 2026-12-30 REQ-20261225-02 B1-4（用户「同意生产上线」已授权）
# 新 dist-c34d51b：index 8c781bb8… / js index.2949a742 45fb3dd0… / css 94df3758…（css 与现役同锚）
# 现役锚：index 831931c3… / js index.314b3540 9856fca2… / css 94df3758…
# 备份 dist.pre-G2-20261230；旧目录 dist.old-G2-20261230（带日期，禁无日期旧名）
# v2：首跑 comm 计数异常 abort（live 零触碰）；SAME 改逐文件存在性判断；PRE 校验复用；NEW 删除重建
# ============================================================================
set -uo pipefail
die() { echo "ABORT: $*"; exit 1; }

IDX_OLD=831931c3a6d4f0f00f52836e3dbf9381a8f00f9d324246928b926315b776cf0e
JS_OLD=9856fca2ce8cc1974b85273d36ddc60f43ecb86fd03c30a95fc9dea068be98fb
CSS_SHA=94df37582ce528b154baab60c97d8fb0c496955ed84abc081dd570e1c3804da2
IDX_NEW=8c781bb8876e405590cafefb78daad056e5c86e45ddefdc93c6a718c2a884452
JS_NEW=45fb3dd039bf77c9fdb362d98277760baca53b04c31c890a7011139344cd1288
VHOST_SHA=db1a0c12470d79d3845fb4a584cbad50dccf9c082cc4e10a48f28e90522c3133
VHOST=/usr/local/openresty/nginx/conf/servers/ryd-utc.conf
ROOT=/data/html/ryd-utc-admin
PRE=dist.pre-G2-20261230
OLD=dist.old-G2-20261230
NEW=dist.new-b14
TAR=/tmp/dist-c34d51b-prod.tar.gz
TAR_SHA=9d23f30dc2ce7c76bda66e93a4f516a441c25897a0ae367320e3bb094579c54a
UP=/tmp/dist-c34d51b-upload
S="sudo -n"

echo "=== b14p-swap $(date -Is) ==="

# ---- 交付件守卫 ----
A=$(sha256sum "$TAR" | cut -d' ' -f1)
[ "$A" = "$TAR_SHA" ] || die "上传 tar sha 不符: $A"
BS=$(tar -tzf "$TAR" | grep -c '[\]')
[ "$BS" -eq 0 ] || die "tar 含反斜杠条目: $BS"
rm -rf "$UP"
mkdir -p "$UP"
tar -xzf "$TAR" -C "$UP" || die "解包失败"
grep -q '^PROFILE=prod$' "$UP/BUILD-INFO" || die "BUILD-INFO PROFILE 非 prod"
grep -q '^COMMIT=c34d51b8536bb754128dff79c7b978af925db53c$' "$UP/BUILD-INFO" || die "BUILD-INFO COMMIT 不符"
( cd "$UP/dist-c34d51b" && sha256sum -c "$UP/SHA256SUMS.txt" > /tmp/b14p-upload-check.txt 2>&1 )
OK=$(grep -c ': OK$' /tmp/b14p-upload-check.txt)
[ "$OK" -eq 67 ] || { cat /tmp/b14p-upload-check.txt; die "上传件校验 OK=$OK != 67"; }
echo "upload: tar_sha MATCH; backslash=0; PROFILE=prod; COMMIT MATCH; 67/67 OK"

cd "$ROOT" || die "cd $ROOT 失败"

# ---- 前置锚逐字核对 ----
A=$(sha256sum dist/index.html | cut -d' ' -f1)
[ "$A" = "$IDX_OLD" ] || die "现役 index 漂移: $A"
A=$(sha256sum dist/assets/index.314b3540.js | cut -d' ' -f1)
[ "$A" = "$JS_OLD" ] || die "现役 js 漂移: $A"
A=$(sha256sum dist/assets/index.94df3758.css | cut -d' ' -f1)
[ "$A" = "$CSS_SHA" ] || die "现役 css 漂移: $A"
A=$($S sha256sum "$VHOST" | cut -d' ' -f1)
[ "$A" = "$VHOST_SHA" ] || die "vhost 漂移: $A"
NPID=$(ps -o pid= -p 93674 | tr -d ' ')
[ "$NPID" = "93674" ] || die "nginx master pid 变化: $NPID"
CNT=$(find dist -type f | wc -l)
echo "precheck: index/js/css/vhost MATCH; nginx_master=93674; live_files=$CNT (expect 229)"
[ "$CNT" -eq 229 ] || die "现役文件数漂移: $CNT"

# ---- 备份（回滚唯一来源；首跑已建则校验后复用）----
if [ -e "$PRE" ]; then
  A=$(sha256sum "$PRE/index.html" | cut -d' ' -f1)
  [ "$A" = "$IDX_OLD" ] || die "已存在备份 index sha 不符: $A"
  PCNT=$(find "$PRE" -type f | wc -l)
  [ "$PCNT" -eq 229 ] || die "已存在备份文件数不符: $PCNT != 229"
  echo "backup: $PRE 已存在校验通过（index MATCH files=229），复用"
else
  $S cp -a dist "$PRE" || die "备份 cp -a 失败"
  A=$(sha256sum "$PRE/index.html" | cut -d' ' -f1)
  [ "$A" = "$IDX_OLD" ] || die "备份 index sha 不等于现役: $A"
  echo "backup: $PRE index_sha MATCH"
fi

# ---- staging（同分区 /data；首跑残留删除重建）----
if [ -e "$NEW" ]; then
  echo "staging: $NEW 已存在（首跑残留），删除重建"
  $S rm -rf "$NEW" || die "删除残留 staging 失败"
fi
[ -e "$OLD" ] && die "$OLD 已存在"
$S cp -a "$UP/dist-c34d51b" "$NEW" || die "staging cp 失败"
$S chown -R nlxq:nlxq "$NEW"
$S find "$NEW" -type d -exec chmod 755 {} +
$S find "$NEW" -type f -exec chmod 644 {} +
( cd "$NEW" && sha256sum -c "$UP/SHA256SUMS.txt" > /tmp/b14p-staging-check.txt 2>&1 )
RC=$?
OK=$(grep -c ': OK$' /tmp/b14p-staging-check.txt)
[ "$RC" -eq 0 ] && [ "$OK" -eq 67 ] || { cat /tmp/b14p-staging-check.txt; die "staging 校验失败 rc=$RC OK=$OK"; }
A=$(sha256sum "$NEW/index.html" | cut -d' ' -f1)
[ "$A" = "$IDX_NEW" ] || die "staging index sha 不符: $A"
echo "staging: 67/67 OK; index_sha MATCH"

# ---- 旧 assets 并留（强制，缓存期旧页不 404）----
$S cp -an dist/assets/. "$NEW/assets/" || die "旧 assets 并留失败"
A=$(sha256sum "$NEW/index.html" | cut -d' ' -f1)
[ "$A" = "$IDX_NEW" ] || die "并留后 index 被覆盖: $A"
# 同名数＝纯净新包 67 文件中与现役同名的个数（逐文件存在性判断，不依赖 comm 排序）
SAME=$(cd "$UP/dist-c34d51b" && find . -type f | while IFS= read -r f; do [ -f "$ROOT/dist/$f" ] && printf '%s\n' "$f"; done | wc -l)
[ "$SAME" -le 67 ] || die "同名计数异常: $SAME > 67"
NCNT=$(find "$NEW" -type f | wc -l)
EXPECT=$((229 + 67 - SAME))
echo "merged: same_name=$SAME files=$NCNT expect=$EXPECT"
[ "$NCNT" -eq "$EXPECT" ] || die "merged 文件数不符: $NCNT != $EXPECT"

# ---- 双 mv（同分区原子）----
$S mv dist "$OLD" || die "mv dist->$OLD 失败"
$S mv "$NEW" dist || die "mv $NEW->dist 失败（立即回滚：sudo mv $OLD dist）"
ls -ld dist "$OLD" "$PRE"

# ---- 五判据 ----
echo "---- judge 1: served index sha ----"
A=$(curl -s http://127.0.0.1:8000/ -H 'Host: utc.nlxq.net' | sha256sum | cut -d' ' -f1)
echo "served_index_sha=$A"
[ "$A" = "$IDX_NEW" ] || die "判据1 FAIL: served index != 新锚"
echo "---- judge 2: new js/css 200 + sha ----"
C=$(curl -s -o /tmp/b14p-new-js.bin -w '%{http_code}' http://127.0.0.1:8000/assets/index.2949a742.js -H 'Host: utc.nlxq.net')
A=$(sha256sum /tmp/b14p-new-js.bin | cut -d' ' -f1)
echo "new_js http=$C sha=$A"
[ "$C" = "200" ] && [ "$A" = "$JS_NEW" ] || die "判据2 FAIL: new js"
C=$(curl -s -o /tmp/b14p-new-css.bin -w '%{http_code}' http://127.0.0.1:8000/assets/index.94df3758.css -H 'Host: utc.nlxq.net')
A=$(sha256sum /tmp/b14p-new-css.bin | cut -d' ' -f1)
echo "new_css http=$C sha=$A"
[ "$C" = "200" ] && [ "$A" = "$CSS_SHA" ] || die "判据2 FAIL: new css"
echo "---- judge 3: old js 200 + sha（缓存期不 404）----"
C=$(curl -s -o /tmp/b14p-old-js.bin -w '%{http_code}' http://127.0.0.1:8000/assets/index.314b3540.js -H 'Host: utc.nlxq.net')
A=$(sha256sum /tmp/b14p-old-js.bin | cut -d' ' -f1)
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
echo "---- ownership ----"
ls -ld dist
stat -c '%U:%G %a' dist/index.html

# ---- 清理 /tmp 过程件（备份目录保留）----
rm -rf "$UP"
rm -f "$TAR" /tmp/b14p-new-js.bin /tmp/b14p-new-css.bin /tmp/b14p-old-js.bin /tmp/b14p-upload-check.txt /tmp/b14p-staging-check.txt /tmp/b14p-base.sh /tmp/b14p-swap.sh
echo "=== b14p-swap done $(date -Is) ==="
echo ===DONE===