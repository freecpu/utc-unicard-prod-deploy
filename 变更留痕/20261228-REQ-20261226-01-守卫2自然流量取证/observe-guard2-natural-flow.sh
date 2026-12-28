#!/usr/bin/env bash
# REQ-20261226-01 守卫② FLEXIBLE 自然流量只读取证（2026-12-28，用户授权「只读查当天17点后充值/划拨」）
# 通道：pymysql --target /tmp（可逆，用毕删除）；凭据运行时从外置 yml 解析、全程不打印；仅 SELECT。
set -uo pipefail
LABEL="${1:-guard2-20261228}"
OUT="/tmp/utc-guard2-obs-${LABEL}.txt"
LIB="/tmp/pylibs-guard2"
YML="/data/apps/ryd-utc-admin/application-prod.yml"
LOG_ROOT="/data/logs/ryd-utc-admin/ryd-utc-admin"
SUDO="sudo -n"; $SUDO true 2>/dev/null || SUDO=""

exec > >(tee "$OUT") 2>&1
echo "== guard2 natural-flow observation ${LABEL} =="
date '+%F %T %Z'

# --- 1) 可逆连库通道（仅 /tmp，不污染系统包） ---
if [ ! -d "$LIB/pymysql" ]; then
  python3 -m pip install --target "$LIB" pymysql -q --disable-pip-version-check || { echo "PIP-INSTALL-FAIL"; exit 1; }
fi
echo "pymysql lib: $LIB (temporary, removed after run)"

# --- 2) 只读 SELECT（脱敏：id 仅尾4位，不取 iccids/名称/凭据） ---
PYTHONPATH="$LIB" python3 - <<'PY'
import re, pymysql
txt = open('/data/apps/ryd-utc-admin/application-prod.yml', encoding='utf-8').read()
url = re.search(r'url:\s*jdbc:mysql://([^:/]+):(\d+)/([^?\s]+)', txt)
user = re.search(r'username:\s*(\S+)', txt)
pwd = re.search(r'password:\s*(\S+)', txt)
assert url and user and pwd, 'yml parse fail'
host, port, db = url.group(1), int(url.group(2)), url.group(3)
conn = pymysql.connect(host=host, port=port, user=user.group(1), password=pwd.group(1),
                       database=db, charset='utf8mb4', cursorclass=pymysql.cursors.DictCursor,
                       connect_timeout=10, read_timeout=60)
cur = conn.cursor()
def q(tag, sql, args=None):
    cur.execute(sql, args or ())
    rows = cur.fetchall()
    print(f'--- {tag} ---')
    for r in rows:
        print(r)
    print(f'({len(rows)} rows)')
SINCE = '2026-12-26 17:05:00'
q('Q1 recharge total since swap', "SELECT COUNT(*) AS n FROM t_user_recharge WHERE created_date>=%s", (SINCE,))
q('Q2 recharge by cycle_type/status', "SELECT cycle_type,status,COUNT(*) AS n FROM t_user_recharge WHERE created_date>=%s GROUP BY cycle_type,status ORDER BY cycle_type,status", (SINCE,))
q('Q3 FLEXIBLE start-day=26 since swap (guard2 scenario)', "SELECT COUNT(*) AS n FROM t_user_recharge WHERE created_date>=%s AND cycle_type='FLEXIBLE' AND DAY(start_time)=26", (SINCE,))
q('Q4 FLEXIBLE detail (masked id tail4)', "SELECT RIGHT(id,4) AS id_tail, start_time, package_start_time, type, status, months, created_date FROM t_user_recharge WHERE created_date>=%s AND cycle_type='FLEXIBLE' ORDER BY created_date LIMIT 30", (SINCE,))
q('Q5 FLEXIBLE day=26 detail (masked)', "SELECT RIGHT(id,4) AS id_tail, start_time, package_start_time, type, status, months, created_date FROM t_user_recharge WHERE created_date>=%s AND cycle_type='FLEXIBLE' AND DAY(start_time)=26 ORDER BY created_date LIMIT 30", (SINCE,))
q('Q6 allocate total since swap', "SELECT COUNT(*) AS n FROM t_allocate_record WHERE created_date>=%s", (SINCE,))
q('Q7 allocate by status/type', "SELECT allocate_status,account_type,COUNT(*) AS n FROM t_allocate_record WHERE created_date>=%s GROUP BY allocate_status,account_type", (SINCE,))
q('Q8 allocate detail (masked id tail4)', "SELECT RIGHT(id,4) AS id_tail, account_type, allocate_status, total_flow, created_date FROM t_allocate_record WHERE created_date>=%s ORDER BY created_date LIMIT 30", (SINCE,))
conn.close()
print('DB-READONLY-DONE (zero writes)')
PY
DB_RC=$?
echo "db rc=$DB_RC"

# --- 3) 守卫②拒绝文案日志计数（12-26 仅 17:05 后；12-27/28 全天） ---
reader(){ case "$1" in *.gz) $SUDO zcat "$1" 2>/dev/null;; *) $SUDO cat "$1" 2>/dev/null;; esac }
MSG='充值开始时间不能早于当前周期起点'
for D in 2026-12-26 2026-12-27 2026-12-28; do
  for K in info error; do
    F=$($SUDO find "$LOG_ROOT" -maxdepth 1 -type f -name "*${K}*${D}*" 2>/dev/null | sort | head -1)
    [ -z "$F" ] && { echo "guard-msg $D $K: no-log"; continue; }
    if [ "$D" = "2026-12-26" ]; then
      N=$(reader "$F" | grep -E '^2026-12-26 (1[7-9]|2[0-3]):' | grep -c "$MSG")
      echo "guard-msg $D $K (since 17:00): $N"
    else
      N=$(reader "$F" | grep -c "$MSG")
      echo "guard-msg $D $K (full day): $N"
    fi
  done
done

# --- 4) 通道恢复（删除临时库） ---
rm -rf "$LIB"
[ -d "$LIB" ] && echo "LIB-CLEAN-FAIL" || echo "LIB-CLEANED"
echo "== done; output=$OUT =="