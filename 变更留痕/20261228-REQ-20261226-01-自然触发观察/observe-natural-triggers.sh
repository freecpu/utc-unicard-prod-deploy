#!/bin/bash
# ============================================================================
# observe-natural-triggers.sh — 12-26 换包后两笔自然触发只读取证（裁-AH）
#
# 取证对象（REQ-20261226-01 STATE §10.5 挂账）：
#   ① 2026-12-26 18:00 xxl 整点自然触发（换包后首个整点，证调度中心侧在线派发）
#   ② 2026-12-27 00:30 CycleUpdatedHandler 每日周期（-02 P4 首观察点）
#   ③ 2026-12-28 00:30 同任务第二观察点（顺带）
#
# 安全边界：严格只读、零 DB 连接。输出仅计数/分钟戳/jobId/handler 名/
#   周期任务计数行（与 20261216-L7 复查先例同口径），不带 ICCID/手机号正文。
# 用法： bash observe-natural-triggers.sh [label]
# 输出： /tmp/utc-natural-obs-<label>.txt
# ============================================================================
set -uo pipefail

LABEL="${1:-adhoc}"
LOG_ROOT="${UTC_LOG_DIR:-/data/logs/ryd-utc-admin}"
OUT="${OUT_DIR:-/tmp}/utc-natural-obs-${LABEL}.txt"

SUDO="sudo -n"
$SUDO true 2>/dev/null || SUDO=""

emit() { printf '%s=%s\n' "$1" "$2" >> "$OUT"; }
: > "$OUT"

emit probe_label "$LABEL"
emit probe_ts "$(date -Is)"
emit host "$(hostname)"

# ---- 进程面（只读 systemctl show）----
emit main_pid "$(systemctl show ryd-utc-admin -p MainPID --value 2>/dev/null)"
emit nrestarts "$(systemctl show ryd-utc-admin -p NRestarts --value 2>/dev/null)"
emit active_state "$(systemctl is-active ryd-utc-admin 2>/dev/null)"
emit exec_start "$(systemctl show ryd-utc-admin -p ExecMainStartTimestamp --value 2>/dev/null)"

find_day_log() { # $1=日期 $2=info|error（历史日日志已 gzip 轮转，一并命中）
  $SUDO find "$LOG_ROOT" -maxdepth 2 -type f -name "*${2}*${1}*" 2>/dev/null | sort | head -1
}

reader() { # 按扩展名选 zcat/cat，只读
  case "$1" in
    *.gz) $SUDO zcat "$1" 2>/dev/null ;;
    *)    $SUDO cat "$1" 2>/dev/null ;;
  esac
}

TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT

# ---- ① 12-26 18:00~18:04 xxl 整点自然触发 ----
L26="$(find_day_log 2026-12-26 info)"
emit info_log_1226 "${L26:-NOT_FOUND}"
if [ -n "$L26" ]; then
  reader "$L26" | grep -E '^2026-12-26 18:0[0-4]' > "$TMP"
  emit w1800_slice_lines "$(wc -l < "$TMP" | tr -d ' ')"
  emit w1800_xxl_lines "$(grep -c -e 'xxl-job' -e 'JobThread' "$TMP")"
  emit w1800_xxl_minutes "$(grep -e 'xxl-job' -e 'JobThread' "$TMP" | grep -oE '^2026-12-26 [0-9]{2}:[0-9]{2}' | sort | uniq -c | tr '\n' ';')"
  emit w1800_error_lines "$(grep -c '\[ERROR\]' "$TMP")"
  printf '%s\n---- 12-26 18:00~18:04 regist JobThread 原文（jobId/handler，无 PII）----\n' >> "$OUT"
  grep 'regist JobThread success' "$TMP" >> "$OUT"
  printf '%s\n---- 12-26 18:00~18:04 xxl 行按 logger 计数 ----\n' >> "$OUT"
  grep -e 'xxl-job' -e 'JobThread' "$TMP" | awk '{s=$0;p=index(s,"] ");while(p>0){s=substr(s,p+2);p=index(s,"] ");}q=index(s," - ");if(q>1)print substr(s,1,q-1);else print "UNPARSED";}' | sort | uniq -c | sort -rn | head -10 >> "$OUT"
else
  emit w1800_verdict "INFO_LOG_NOT_FOUND"
fi

# ---- ②③ 00:30 周期任务（12-27 首观察点 / 12-28 第二观察点）----
for D in 2026-12-27 2026-12-28; do
  LD="$(find_day_log "$D" info)"
  emit "info_log_${D}" "${LD:-NOT_FOUND}"
  if [ -n "$LD" ]; then
    reader "$LD" | grep -E "^${D} 00:3[0-2]" > "$TMP"
    emit "w0030_${D}_slice_lines" "$(wc -l < "$TMP" | tr -d ' ')"
    emit "w0030_${D}_cycle_lines" "$(grep -c 'CycleUpdatedHandler' "$TMP")"
    emit "w0030_${D}_error_lines" "$(grep -c '\[ERROR\]' "$TMP")"
    printf '\n%s\n---- %s 00:30~00:32 CycleUpdatedHandler 原文（计数行，无 PII）----\n' "$D" >> "$OUT"
    grep 'CycleUpdatedHandler' "$TMP" >> "$OUT"
    printf '%s\n---- %s 00:30~00:32 xxl regist 行 ----\n' "$D" >> "$OUT"
    grep 'regist JobThread success' "$TMP" >> "$OUT"
  else
    emit "w0030_${D}_verdict" "INFO_LOG_NOT_FOUND"
  fi
  # 同窗口 error 日志计数（独立 error 文件）
  LE="$(find_day_log "$D" error)"
  if [ -n "$LE" ]; then
    emit "errlog_${D}_0030_count" "$(reader "$LE" | grep -cE "^${D} 00:3[0-2]")"
  fi
done

# ---- 12-26 18:00 窗口 error 日志计数 ----
LE26="$(find_day_log 2026-12-26 error)"
if [ -n "$LE26" ]; then
  emit errlog_1226_1800_count "$(reader "$LE26" | grep -cE '^2026-12-26 18:0[0-4]')"
fi

# ---- ERROR 归因（只取 logger 类名与异常类名，不取 message 正文）----
err_logger_breakdown() { # $1=日志路径 $2=日期 $3=时刻正则 $4=标签
  if [ -n "$1" ]; then
    printf '\n---- %s ERROR 按 logger 计数 ----\n' "$4" >> "$OUT"
    reader "$1" | grep -E "^${2} ${3}" | grep '\[ERROR\]' | awk '{s=$0;p=index(s,"] ");while(p>0){s=substr(s,p+2);p=index(s,"] ");}q=index(s," - ");if(q>1)print substr(s,1,q-1);else print "UNPARSED";}' | sort | uniq -c | sort -rn >> "$OUT"
    printf '%s\n---- %s ERROR 首行异常类名（前 8）----\n' "$4" >> "$OUT"
    reader "$1" | grep -E "^${2} ${3}" | grep '\[ERROR\]' | grep -oE '[a-zA-Z_][a-zA-Z0-9_.]*(Exception|Error)' | sort | uniq -c | sort -rn | head -8 >> "$OUT"
  fi
}
err_logger_breakdown "$LE26" "2026-12-26" "18:0[0-4]" "12-26 18:00~18:04"
LE27="$(find_day_log 2026-12-27 error)"
err_logger_breakdown "$LE27" "2026-12-27" "00:3[0-2]" "12-27 00:30~00:32"

echo "---- 自然触发观察（${LABEL}）----"
cat "$OUT"
echo "---- 已写入 ${OUT} ----"