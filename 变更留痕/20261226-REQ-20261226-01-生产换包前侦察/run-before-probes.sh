#!/bin/bash
# run-before-probes.sh - SOP-01 §1 baseline probes (read-only), 2026-12-26
# http before MUST be 12/12, otherwise STOP (no swap on broken baseline).
set -uo pipefail
bash /tmp/probe-utc-runtime.sh before
bash /tmp/probe-utc-http.sh before
bash /tmp/probe-utc-traffic.sh 15:40:00 pre-swap
echo "ALL-BEFORE-PROBES-DONE"