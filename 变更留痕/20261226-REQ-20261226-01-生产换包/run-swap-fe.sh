#!/bin/bash
# 前端换包包装器：输出落 /tmp 留证＋回显
set -uo pipefail
bash /tmp/apply-swap-fe.sh > /tmp/utc-swap-fe-20261226.txt 2>&1
RC=$?
cat /tmp/utc-swap-fe-20261226.txt
echo "swap_fe_rc=$RC"
exit $RC