#!/bin/bash
cd /d/Freecpu/vscode/utc/utc-server/var-tmp || exit 1
iconv -f UTF-16 -t UTF-8 r35-http.txt | tr -d '\r' > r35-http8.txt
awk '!/^#/{$4="";print}' r35-http8.txt > n35.txt
awk '!/^#/{$4="";print}' '/d/Freecpu/vscode/utc/utc-unicard-prod-deploy/变更留痕/20261214-G1-utc-admin-REQ-20261207-01换包/utc-http-after.txt' | tr -d '\r' > nafter.txt
if diff n35.txt nafter.txt; then
  echo HTTP_REGRESSION_IDENTICAL_EXCEPT_SHA256
else
  echo HTTP_REGRESSION_DIFF_FOUND
fi