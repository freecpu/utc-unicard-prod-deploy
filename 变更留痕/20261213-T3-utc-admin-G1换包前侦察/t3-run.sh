#!/bin/bash
# T3-A 单会话串联：recon → http before 探针（SOP-01 §1 只读基线通道）
bash /tmp/t3-recon.sh
echo "RECON_RC=$?"
bash /tmp/probe-utc-http.sh before > /tmp/t3-http-console.txt 2>&1
echo "PROBE_RC=$?"
echo "===== RECON OUTPUT ====="
cat /tmp/t3-recon-20261213.txt
echo "===== HTTP PROBE CONSOLE ====="
cat /tmp/t3-http-console.txt
echo "T3_RUN_DONE"