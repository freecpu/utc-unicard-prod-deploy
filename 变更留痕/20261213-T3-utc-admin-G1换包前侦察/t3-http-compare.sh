#!/bin/bash
# T3-A before(20261213) vs G9 after(20261202) 列级对照
set -u
R="/d/Freecpu/vscode/utc/utc-unicard-prod-deploy"
CUR="$R/变更留痕/20261213-T3-utc-admin-G1换包前侦察/utc-http-before.txt"
G9="$R/变更留痕/20261202-G9-utc-admin-CHG01换包/utc-http-after.txt"
echo "== raw diff（预期仅 label 元行＋H10/H12 原文 sha256 时间戳抖动） =="
diff "$G9" "$CUR"
echo "RAW_DIFF_RC=$?"
echo "== 判据列对照（去 label 元行；H10/H12 用 sha_norm 替代 sha256 列） =="
norm() { grep '^H' "$1" | awk -F'\t' '{ if ($1=="H10" || $1=="H12") $4=$5; print $1,$2,$3,$4,$6,$7,$8,$9 }' OFS='\t'; }
norm "$G9" > /tmp/g9.norm
norm "$CUR" > /tmp/cur.norm
diff /tmp/g9.norm /tmp/cur.norm
RC=$?
echo "NORM_DIFF_RC=$RC"
if [ $RC -eq 0 ]; then echo "VERDICT=SHA_NORM_ZERO_DIFF_12_OF_12"; else echo "VERDICT=DIFF_FOUND"; fi
echo "== 行数核 =="
echo "g9_rows=$(grep -c '^H' "$G9") cur_rows=$(grep -c '^H' "$CUR")"