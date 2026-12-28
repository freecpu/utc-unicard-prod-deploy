#!/bin/bash
# 换包执行包装器：窗口等待＋输出落 /tmp 留证＋回显（避免 ssh 内联重定向）
set -uo pipefail
# 窗口等待：分钟 05–54 才执行（避 HH:00–HH:04 MQ 峰值＋裕量；最多等 12 分钟）
for i in $(seq 1 72); do
  MIN=$(date +%M)
  if [ "$MIN" -ge 5 ] && [ "$MIN" -le 54 ]; then break; fi
  echo "waiting_window: $(date +%H:%M:%S) MIN=$MIN"
  sleep 10
done
bash /tmp/apply-swap-be.sh > /tmp/utc-swap-be-20261226.txt 2>&1
RC=$?
cat /tmp/utc-swap-be-20261226.txt
echo "swap_be_rc=$RC"
exit $RC