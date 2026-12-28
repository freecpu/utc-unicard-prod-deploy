#!/bin/bash
# 换包后收敛复检（纯只读）——2026-12-26 REQ-20261226-01
# 判据：MainPID 不再变/NRestarts=0；探针结束后真实 error 零新增；
#       长窗流量与换前同长度对照窗同量级；执行器 registry 存活。
set -uo pipefail
S="sudo -n"
echo "=== convergence $(date -Is) ==="
systemctl show ryd-utc-admin -p MainPID -p NRestarts -p ExecMainStartTimestamp -p ActiveState -p SubState
echo "---- ports 8001/8083 ----"
$S ss -ltnp | grep -e ':8001 ' -e ':8083 '
INFO=$($S find /data/logs/ryd-utc-admin -maxdepth 2 -name '*info*.log' -type f -printf '%T@ %p\n' | sort -rn | head -1 | cut -d' ' -f2-)
echo "---- xxl registry 序列（since 17:05:21，末 10 行＋计数）----"
$S awk -v D=2026-12-26 -v T=17:05:21 'substr($0,1,10)==D { f=(substr($0,12,8)>=T) } f && /xxl-job/ && /registry/' "$INFO" | cut -c1-200 > /tmp/xxl-registry-lines.txt
tail -10 /tmp/xxl-registry-lines.txt
wc -l < /tmp/xxl-registry-lines.txt
echo "---- error 稳态切片（since 17:06:30，探针已于 17:05:52 结束）----"
bash /tmp/analyze-error-delta.sh 2026-12-26 17:06:30 steady10
cat /tmp/utc-errdelta-steady10.txt
echo "---- 长窗流量（17:05:21~now）----"
bash /tmp/probe-utc-traffic.sh 17:05:21 after-swap-long
cat /tmp/utc-traffic-after-swap-long.txt
echo "---- 换前对照窗（16:10:00~16:21:00，同长度稳态）----"
bash /tmp/probe-utc-traffic.sh 16:10:00 pre-swap-ctrl 16:21:00
cat /tmp/utc-traffic-pre-swap-ctrl.txt
echo "=== convergence done $(date -Is) ==="