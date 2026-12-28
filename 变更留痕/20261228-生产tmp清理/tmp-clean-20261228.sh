#!/usr/bin/env bash
# 20261228 生产 /tmp 清理·第二步：核验后删除（用户授权「同意，操作时请慎重，确保回退路径没问题」）
# 原则：①回退备份 sha 守卫前置，不匹配整体中止零删除；②逐件 sha256 与本地权威副本逐位一致才删；
#       ③回退材料一律不触；④不匹配/缺失保留并报告；⑤删后复核现役 jar/dist 与服务健康。
set -uo pipefail
OUT="/tmp/utc-tmpclean-20261228.txt"
exec > >(tee "$OUT") 2>&1
echo "== tmp clean 20261228 (verify-then-delete) =="
date '+%F %T %Z'

# --- 0) 回退路径守卫（与锚逐位一致才放行） ---
JB=$(sha256sum /data/apps/ryd-utc-admin/ryd-utc-admin.jar.bak-20261226-pre-f6c9389 | awk '{print $1}')
FB1=$(sha256sum /data/html/ryd-utc-admin/dist.pre-G2-20261226/index.html | awk '{print $1}')
FB2=$(sha256sum /data/html/ryd-utc-admin/dist.old-G2-20261226/index.html | awk '{print $1}')
if [ "$JB" = "d78ff168b7d2b40e813c608fc814326d96fb54c88a169f1e8dd93dd36f7246f7" ] \
  && [ "$FB1" = "ee3eec792c503d3f8fcdf0f7fae01d560aaf085a306807fa95304e593d089185" ] \
  && [ "$FB2" = "ee3eec792c503d3f8fcdf0f7fae01d560aaf085a306807fa95304e593d089185" ]; then
  echo "ROLLBACK-GUARD-OK (jar bak d78ff168 + fe bak×2 ee3eec79, all match anchors; backups NOT in /tmp, untouched)"
else
  echo "ROLLBACK-GUARD-FAIL abort, zero deletion"; exit 1
fi

check_rm() { # $1=path $2=expected_sha
  if [ -f "$1" ]; then
    A=$(sha256sum "$1" | awk '{print $1}')
    if [ "$A" = "$2" ]; then rm -v "$1"; else echo "KEEP-MISMATCH $1"; fi
  else
    echo "ABSENT $1"
  fi
}

# --- 1) dist 上传目录：SUMS 逐件校验 65/65 OK 才删 ---
if [ -d /tmp/dist-00329ee-upload ]; then
  RES=$(cd /tmp/dist-00329ee-upload && sha256sum -c /tmp/dist-00329ee-SHA256SUMS.txt 2>&1)
  OKN=$(printf '%s\n' "$RES" | grep -c ': OK$')
  FAILN=$(printf '%s\n' "$RES" | grep -c 'FAILED')
  echo "dist-upload verify: OK=$OKN FAILED=$FAILN"
  if [ "$OKN" = "65" ] && [ "$FAILN" = "0" ]; then
    rm -rf /tmp/dist-00329ee-upload && echo "DELETED dir /tmp/dist-00329ee-upload (65 files, SUMS 65/65 OK)"
  else
    echo "KEEP dir /tmp/dist-00329ee-upload (verify not 65/65)"
  fi
else
  echo "ABSENT dir /tmp/dist-00329ee-upload"
fi

# --- 2) 三个前端判据 bin：与锚 sha 逐位一致才删 ---
check_rm /tmp/fe-new-css.bin 293e09e129cfcdad9dcb6f1dd13e88871a0e0ff548b92abfba17efcfdd9734b2
check_rm /tmp/fe-new-js.bin 016b65c9134bfe074e1a6e80de86711b7c19ce22d1ca3fd8299f84bbd45a3a16
check_rm /tmp/fe-old-js.bin 40c1fece06ee3fb56a8446c95d2f32e82a54ac867ed5e8010eb355d5db3794e8

# --- 3) 41 件过程件：sha 与本地权威副本逐位一致才删（本地重算==远端盘点双重同源） ---
while read -r SHA P; do
  [ -z "$SHA" ] && continue
  check_rm "$P" "$SHA"
done <<'EOF'
efbaa579ee6abb96844a9fc520a0536429345dc8cff8aa5640c7efb8ee5eedbe /tmp/probe-utc-http.sh
6a1c101d37c01fab1568abf7db2c24022f88c3366b9601fde6eb9a50f7ae3968 /tmp/probe-utc-runtime.sh
e60b9b2f5de6d7680b404c9c2064ec52ca41f500ade2c715394c7aed066b1353 /tmp/probe-utc-traffic.sh
f485bf8867bfd0e339b003ccdf6ddcfca809dbd196869abd13b27ac7570c9c50 /tmp/recon-utc-precheck.sh
7b1122327a2aa04110d64c16608487c6a47c01fe85c597104f961ed6299ba843 /tmp/run-before-probes.sh
5f5c58815cfcea29352818df14cd4de5d081392dc5f78f7e5366c5574bfd717e /tmp/utc-http-before.txt
812b9f99c9020afbaa4b4ed0defe51d2926c5a9710befedcff24d9069718c838 /tmp/utc-recon-20261226.txt
fa2346afce7b902af31e0e5f24310df8342b8fae38ea1acc4babb077c1bf235f /tmp/utc-runtime-before.txt
27aa5d1e514d65a5e9772b5d46c81bfb3e9cf5f26b11ed48806cc882a6514568 /tmp/utc-traffic-pre-swap.txt
93a0ece1e4ae213418504dd55562ec7841bec892d6b0d9cd3b9d6095ef893ab2 /tmp/analyze-error-delta.sh
33bc27b6d543600dca448918f460c4df80abade3b0764fa520fa3e037c999db4 /tmp/compare-utc-http.sh
446d1673da6c991180c01a7c9464f5d694a634b62b4500059152b33ef931b020 /tmp/apply-swap-be.sh
272eab77c507bd07fee48ead1b678a4d7dbc36d685ec5b3ae2d2879f185f0c5a /tmp/apply-swap-fe.sh
36ba617aa0ec5b102b584f1fce4d23bda10602a9ec3bc6e5e395cf2298847f6a /tmp/run-after-probes-be.sh
1a041b6e5e3e2b9108f13824f98a45132bf6e84965f60081cab78b90f23f9f34 /tmp/run-before2-probes.sh
83ce3f5c192033cd53502387c8a8684b80933d01f08bc746c656dec7917443e2 /tmp/run-convergence-be.sh
f6d56276cf4b8f59acc91945c8e7a02acbe26c12bb1695d31b224bcbabb52b2b /tmp/run-swap-be.sh
f9568ba95bbd4e1e314de8252bc013bf110d44d640cb711301a473a8917eab8b /tmp/run-swap-fe.sh
77ad792e256604e3393168002782216e0d619730525b3d5221c97c44467cdc53 /tmp/verify-upload-be.sh
376d42c71d9a8d80351dff948d9d591e49d7c706dc7c43062d6f3696012f0e5c /tmp/verify-upload-fe.sh
eec662d8f0c2e3fbb90a3b88df54ef0625a91e304fbb333d1bcf19be2235f9bd /tmp/fe-staging-check.txt
eec662d8f0c2e3fbb90a3b88df54ef0625a91e304fbb333d1bcf19be2235f9bd /tmp/fe-upload-check.txt
676e1cc967dbe381089732182f8b77c009c3fc0b6d80b572b77c5daee988fca5 /tmp/utc-errdelta-after-swap.txt
57418ae75e5d3aeaf46cc6aaf62ad7f4a2ab7c38e293709b79cedf74cb7ca46c /tmp/utc-errdelta-steady10.txt
ae7ba952acb27b516bcf7c3454476002d824b7946ca35d79d03d348345a78c12 /tmp/utc-http-after.txt
82a60c5144802d3953080a6a9020fdf26ef6b6c1b10676872e689755537e5b31 /tmp/utc-http-before2.txt
2807e981ec4ab1a21716fb413f4881d9ea04dfcc8fe193d7f772aedc61d0b697 /tmp/utc-runtime-after.txt
dbe0821364a4c5e972e60e9b660d828a28caa9e6cf6a44b336ef30d0c811fc5c /tmp/utc-runtime-before2.txt
8b2196d4b6656bd9c7dc70a3796a598d7f792d80b351081979a661b6d26c68f2 /tmp/utc-swap-be-20261226.txt
57d522b85491982119fe4299b1656230601439dd6355eb56c3d9bbc3dbd89e1b /tmp/utc-swap-fe-20261226.txt
04589727ef128ea2fb0b8733d0d208cacfb8c1dc26d626209ec1a614fa18b596 /tmp/utc-traffic-after-swap-long.txt
003f8febdb61d571a24ebcb01bf042b683a9c7712004d8ac2023ef7e02d9b409 /tmp/utc-traffic-after-swap.txt
93eba4fa5cc9594776f1226e627c3dfeb37f0b5bbb536e5c825ffe9665d4a905 /tmp/utc-traffic-pre-swap-ctrl.txt
e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855 /tmp/xxl-registry-lines.txt
c1f3e4d392ca00b0c83dbe9ab0807d9970a04b00e0f771e21a9d918685305a23 /tmp/dist-00329ee-SHA256SUMS.txt
3052360e68125cb28108608e7db7bcc90392e4954cc507439e39724286f306b0 /tmp/observe-natural-triggers.sh
7ea747e83988cf5b66a2974d9502ecca1be83c035e399fad02a604676ad785fd /tmp/utc-natural-obs-obs-20261228.txt
cc7ef31f67053e8b55dce758f24f33d72c400180308d11713be6e81aa55b2b45 /tmp/observe-guard2-natural-flow.sh
1dba97a99334bcf4025c889bc9a6597fb7e09a9ded770958768ce27a418644c0 /tmp/utc-guard2-obs-guard2-20261228.txt
bbc9db1658a04e7d564e65f55a7dd5eaee91fe857ca15625d54d0d11cebc0fbf /tmp/tmp-inventory-20261228.sh
4d107d72beaa58f11febe7b44cc1580c9294040e3696c2524cc19fa8c9cba925 /tmp/utc-tmpinv-20261228.txt
EOF

# --- 4) 删后复核（现役件与回退件均须原样） ---
echo "== post-clean: /tmp runyd regular files remaining =="
find /tmp -maxdepth 1 -user runyd -type f | sort
echo "== post-clean: live jar (expect e81c25d1…) =="
sha256sum /data/apps/ryd-utc-admin/ryd-utc-admin.jar
echo "== post-clean: live dist index (expect e0675d75…) + file count (expect 186) =="
sha256sum /data/html/ryd-utc-admin/dist/index.html
find /data/html/ryd-utc-admin/dist -type f | wc -l
echo "== post-clean: rollback backups still in place =="
ls -la /data/apps/ryd-utc-admin/ryd-utc-admin.jar.bak-20261226-pre-f6c9389
ls -ld /data/html/ryd-utc-admin/dist.pre-G2-20261226 /data/html/ryd-utc-admin/dist.old-G2-20261226
echo "== post-clean: service =="
systemctl show ryd-utc-admin -p MainPID -p NRestarts -p ActiveState -p ExecMainStartTimestamp
echo "== done; output=$OUT =="