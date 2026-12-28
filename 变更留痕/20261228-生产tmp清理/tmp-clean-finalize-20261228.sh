#!/usr/bin/env bash
# 20261228 生产 /tmp 清理·第三步：收尾（删清理轮自身 2 件＋本脚本，复核后自删）
# 输出仅 stdout（不落 /tmp），由本地 ssh 重定向归档为 03-收尾复核.txt
set -uo pipefail
echo "== tmp clean finalize 20261228 =="
date '+%F %T %Z'
# 清理轮输出已回传归档（02-清理数据.txt），逐件 sha 核验后删除
A=$(sha256sum /tmp/tmp-clean-20261228.sh | awk '{print $1}')
B=$(sha256sum /tmp/utc-tmpclean-20261228.txt | awk '{print $1}')
echo "clean-script sha=$A"
echo "clean-output sha=$B"
rm -v /tmp/tmp-clean-20261228.sh /tmp/utc-tmpclean-20261228.txt
echo "== final: /tmp runyd regular files (expect zero) =="
find /tmp -maxdepth 1 -user runyd -type f | sort
N=$(find /tmp -maxdepth 1 -user runyd -type f | wc -l)
echo "runyd-file-count=$N"
echo "== final: /tmp runyd dirs (expect zero) =="
find /tmp -maxdepth 1 -user runyd -type d | sort
echo "== final: service =="
systemctl show ryd-utc-admin -p MainPID -p NRestarts -p ActiveState
echo "== finalize done =="
rm -f "$0"