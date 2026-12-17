#!/bin/bash
# ============================================================================
# deploy/_lib.sh — 部署脚本公共基础设施（★ 不含任何项目业务步骤）
#
# 这里只提供四类能力：
#   1) 锚文件读取与形状校验（anchors/<实例>/<项目>.env；2026-12-17 G1 起按实例目录）
#   2) 只读 ssh 通道 ro_ssh（内置写动作黑名单 + 强制 -n）
#   3) 写动作闸门 wr_guard（APPLY=1 + 按实例+动作授权串 <GROUP>-<INSTANCE>-<phase>-<YYYYMMDD>）
#   4) 证据目录 evi_new（变更留痕/<日期>-<GROUP>-<实例>-<项目>/）
#
# 设计取舍：
#   ★ anchors/<实例>/<项目>.env 一律「逐行解析」，绝不 source。
#     原因：值里存在 <date>、含空格的 GAP= 行、-Dkey=value 这类内容，
#     source 会被 shell 当成重定向符／命令分隔，轻则变量被截断，重则执行意外命令。
#   ★ 实例隔离：一个经销商实例 = 一个锚目录 anchors/<实例>/；锚内 INSTANCE 必须与目录名一致。
#     授权串必须含实例 ID，防止拿甲实例的授权串写到乙实例。
#   ★ ssh 一律 -n：脚本经管道传入时（tr -d '\r' < x.sh | bash），
#     首次 ssh 会吞掉后续脚本行，表现为「备份后静默中断、后续步骤未执行」。
#   ★ 只读与写动作分两个函数：ro_ssh 带黑名单，写动作必须过 wr_guard。
#     这样即使脚本写错，也不可能在没有授权串时写到生产。
#
# 用法：
#   bash deploy/_lib.sh lint [<实例>/<项目>|all]  # 锚形状校验（只读）
#   bash deploy/_lib.sh show <实例>/<项目>        # 打印锚（脱敏：本仓锚无凭据）
#   bash deploy/_lib.sh evi <GROUP> <实例>/<项目> # 建本次证据目录
#   source deploy/_lib.sh                         # 在项目脚本里复用函数
#   anchor_load <实例> <项目>                     # 加载锚（导出 INSTANCE 与白名单键）
# ============================================================================
set -uo pipefail

LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$LIB_DIR/.." && pwd)"
ANCHOR_DIR="$ROOT/anchors"
TODAY="$(date +%Y%m%d)"

log()  { printf '%s\n' "$*"; }
ok()   { printf '[OK] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*"; }
err()  { printf '[FAIL] %s\n' "$*"; }
die()  { printf '[FATAL] %s\n' "$*" >&2; exit 2; }

# ---------------------------------------------------------------------------
# 0) 失败语义：分级退出码 + 失败即停 + 留证 + 不自动回滚
# ---------------------------------------------------------------------------
# 每个退出码对应一个「停产点」。失败只停机、保留现场、打印人工回滚指令，
# 绝不在失败分支里自动执行回滚/清理（那会把可诊断现场毁掉）。
EX_OK=0         # 正常
EX_USAGE=2      # 参数/用法错误
EX_PRE=10       # 前置校验失败（锚漂移、禁动件不符、GAP 未清、前置未满足）
EX_ARTIFACT=20  # 交付件准入失败（sha/字节/形态/来源不符）
EX_BACKUP=30    # 备份失败（未备份成功绝不允许替换）
EX_SWAP=40      # 替换失败（含未捕获错误）
EX_VERIFY=50    # 判据验证失败（替换已发生，须人工判定是否回滚）
EX_EVI=60       # 证据落盘失败
EX_LOCK=70      # 并发锁冲突

EVI_DIR="${EVI_DIR:-}"

# fail <exit_code> <message...> —— 唯一允许的失败出口
fail() {
  local c="$1"; shift
  err "EXIT=$c $*"
  _evi_log "EXIT=$c $*"
  exit "$c"
}

_evi_log() {
  [ -n "$EVI_DIR" ] && [ -d "$EVI_DIR" ] || return 0
  printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$EVI_DIR/errors.log" 2>/dev/null || true
}

# strict：--apply 之前的写阶段再调用。
# 作用：把「忘了判返回码」的意外失败也变成留证退出，而不是带着错误继续往下走。
# 注意：只在需要「一处失败即全停」的写阶段开启；只读清单阶段用 step 显式分级更可控。
strict() {
  set -eE -o pipefail
  trap '_on_err $LINENO $?' ERR
}

_on_err() {
  local ln="$1" rc="$2" cmd="${BASH_COMMAND:-?}"
  err "未捕获错误 line=$ln rc=$rc cmd=$cmd"
  _evi_log "UNCAUGHT line=$ln rc=$rc cmd=$cmd"
  exit "$EX_SWAP"
}

# step <exit_code> <desc> -- <cmd...> —— 顺序步骤的显式分级
# 失败时按给定码退出；成功打印一行。用于备份/替换/验证等关键步骤。
step() {
  local c="$1" d="$2"; shift 2
  [ "${1:-}" = "--" ] && shift
  log "--> $d"
  if "$@"; then ok "$d"; else fail "$c" "$d"; fi
}

# ---------------------------------------------------------------------------
# 1) 锚读取
# ---------------------------------------------------------------------------
# 单值：取该 KEY 的最后一次出现（同名 KEY 后续覆盖前者）
anchor_val() {
  awk -F'=' -v k="$2" '$1==k { sub(/^[^=]*=/,""); v=$0 } END { if (v!="") print v }' "$1" \
    | sed -e 's/^"//' -e 's/"$//'
}

# 多值：同名 KEY 全部输出（GAP= 可能多行）
anchor_all() {
  awk -F'=' -v k="$2" '$1==k { sub(/^[^=]*=/,""); gsub(/^"|"$/,""); print }' "$1"
}

# 键是否存在（区分「写漏了键」与「显式声明为空值」——后者合法）
anchor_present() {
  awk -F'=' -v k="$2" '$1==k { found=1 } END { print found+0 }' "$1"
}

# 把白名单键导出为 shell 变量（供项目脚本使用）
# 2026-12-17 G1：锚改为按实例目录 anchors/<实例>/<项目>.env，须传 <实例> <项目>，
# 并导出 INSTANCE（wr_guard 授权串以它为命名空间）。
INSTANCE_RE='^[a-z][a-z0-9-]{1,15}$'
instance_ok() { printf '%s' "${1:-}" | grep -Eq "$INSTANCE_RE"; }

anchor_load() {
  local inst="${1:-}" proj="${2:-}" f k v line
  [ -n "$inst" ] && [ -n "$proj" ] || die "anchor_load 需要 <实例> <项目>（如：anchor_load xhc agent-mp）"
  instance_ok "$inst" || die "anchor_load 实例 ID 非法：$inst（须匹配 $INSTANCE_RE）"
  f="$ANCHOR_DIR/$inst/$proj.env"
  [ -f "$f" ] || die "锚文件不存在：$f"
  INSTANCE="$inst"
  export INSTANCE
  while IFS= read -r line; do
    case "$line" in ''|\#*) continue ;; esac
    k="${line%%=*}"
    v="${line#*=}"
    v="${v#\"}"; v="${v%\"}"
    # 2026-11-23 新增键：G2 只读实测补齐项 + 候选锚 + 构建口径
    # 2026-12-17 G1 新增键：实例目录（INSTANCE/DEALER/INSTANCE_STATUS/SITE_DOMAIN/OAUTH_REDIRECT_URI）
    case "$k" in
      INSTANCE|DEALER|INSTANCE_STATUS|SITE_DOMAIN|OAUTH_REDIRECT_URI|\
      PROJECT|GROUP|SOP|MODE|HOST_ALIAS|HOST_ROLE|STATUS|DEPLOY_ROOT|PRIMARY_FILE|\
UNIT|UNIT_FILE|UNIT_SHA|UNIT_BYTES|PORT|RESTART|BACKUP_DIR|BACKUP_NAMING|\
PROBE|LOG_FILE|VHOST_FILE|VHOST_SHA|CURRENT_FILES|ROLLBACK_FILES|IMMUTABLE_FILES|\
HARD_PREREQ|RESTART_WINDOW_FORBID|PRE_RESTART_STEP|POST_STEP|\
SITE|SERVER|VHOST|VHOST_PATH|VHOST_BYTES|LISTEN|OWNER|DEPLOY_ROOT_MODE|\
NGINX_RELOAD|NGINX_MASTER_PID_BASELINE|NGINX_MASTER_STARTED|\
LIVE_FILE_CNT_BASELINE|DELIVERY_FILE_CNT|HEALTH_URL|PROBE_EXPECT|\
JUDGE_REQUIRED|JUDGE_FORBIDDEN|KEEP_OLD_ASSETS|BACKUP_ROOT_FS_FORBIDDEN|\
CANDIDATE_COMMIT|CANDIDATE_PARENT|CANDIDATE_BUILD_ENV|CANDIDATE_FILES|\
CANDIDATE_DIFF|REPRO_PROOF|CANDIDATE_DELIVERY_VERIFIED|CANDIDATE_TESTENV_VERIFIED)
        export "$k=$v" ;;
    esac
  done < "$f"
  [ "$(anchor_present "$f" INSTANCE)" = "1" ] || die "锚缺少 INSTANCE 键：$f"
  [ "${INSTANCE:-}" = "$inst" ] || die "锚内 INSTANCE（${INSTANCE:-空}）与目录实例 $inst 不一致：$f"
}

# ---------------------------------------------------------------------------
# 2) 锚形状校验
# ---------------------------------------------------------------------------
SHA_RE='^[0-9a-f]{64}$'
REQUIRED_KEYS='INSTANCE PROJECT GROUP SOP MODE HOST_ALIAS STATUS DEPLOY_ROOT PRIMARY_FILE CURRENT_FILES ROLLBACK_FILES IMMUTABLE_FILES RESTART PROBE JUDGE_REQUIRED'

# 三元组字段：空格分隔的 name=sha:bytes；bytes 可为 ? （=未采，计 GAP）
check_triples() {
  local file="$1" key="$2" raw seg name sha bytes bad=0
  raw="$(anchor_val "$file" "$key")"
  [ -n "$raw" ] || return 0
  for seg in $raw; do
    case "$seg" in *=*:*) ;; *) err "  $key 段形状错（缺 = 或 :）：$seg"; bad=$((bad+1)); continue ;; esac
    name="${seg%%=*}"
    sha="${seg#*=}"; sha="${sha%%:*}"
    bytes="${seg##*:}"
    if [ "$sha" != "?" ] && ! printf '%s' "$sha" | grep -Eq "$SHA_RE"; then
      err "  $key/$name sha 非 64 位小写 hex：$sha"; bad=$((bad+1))
    fi
    case "$bytes" in
      ''|*[!0-9?]*) err "  $key/$name bytes 非数字且非 ?：$bytes"; bad=$((bad+1)) ;;
    esac
    case "$name" in */*|*.*) ;; *) warn "  $key/$name 文件名形态可疑（无扩展名/无路径）" ;; esac
  done
  return $bad
}

lint_one() {
  local ref="${1:-}" inst="" proj="" f k v status gap=0 bad=0 n n_unset
  case "$ref" in
    */*) inst="${ref%%/*}"; proj="${ref#*/}" ;;
    *) die "lint 目标须为 <实例>/<项目>（如 xhc/agent-mp）或 all" ;;
  esac
  [ -n "$inst" ] && [ -n "$proj" ] || die "lint 目标须为 <实例>/<项目>（如 xhc/agent-mp）"
  instance_ok "$inst" || { err "$ref：实例 ID 非法（须匹配 $INSTANCE_RE）"; return 1; }
  f="$ANCHOR_DIR/$inst/$proj.env"
  [ -f "$f" ] || { err "$ref：锚文件不存在 $f"; return 1; }
  status="$(anchor_val "$f" STATUS)"

  log "== lint: $ref =="
  # 实例目录约束：锚内 INSTANCE 必须存在且与目录名一致
  if [ "$(anchor_present "$f" INSTANCE)" = "0" ]; then
    err "  INSTANCE 键缺失（不得无实例归档）"; bad=$((bad+1))
  elif [ "$(anchor_val "$f" INSTANCE)" != "$inst" ]; then
    err "  INSTANCE=$(anchor_val "$f" INSTANCE) 与目录实例 $inst 不一致"; bad=$((bad+1))
  fi
  # 必填＝键必须出现在文件里；值允许为空（显式声明无该项，如静态 dist 无禁动文件）
  for k in $REQUIRED_KEYS; do
    if [ "$(anchor_present "$f" "$k")" = "0" ]; then
      err "  $k 键缺失（整行没写）"; bad=$((bad+1)); continue
    fi
    v="$(anchor_val "$f" "$k")"
    [ -n "$v" ] && continue
    case "$k" in
      CURRENT_FILES|ROLLBACK_FILES)
        if [ "$status" = "BLOCKED" ]; then warn "  $k 为空（STATUS=BLOCKED，允许）"
        else err "  $k 键存在但值为空（READY 项目必须有锚）"; bad=$((bad+1)); fi ;;
      *)
        warn "  $k 显式为空（允许：由单项字段或 VHOST_SHA 等替代）" ;;
    esac
  done

  check_triples "$f" CURRENT_FILES   || bad=$((bad+$?))
  check_triples "$f" ROLLBACK_FILES  || bad=$((bad+$?))
  check_triples "$f" IMMUTABLE_FILES || bad=$((bad+$?))

  for k in UNIT_SHA VHOST_SHA; do
    v="$(anchor_val "$f" "$k")"
    [ -n "$v" ] || continue
    if [ "$v" = "?" ]; then gap=$((gap+1)); continue; fi
    printf '%s' "$v" | grep -Eq "$SHA_RE" || { err "  $k 非 64 位小写 hex：$v"; bad=$((bad+1)); }
  done

  # 未采项一律 ? → 计 GAP；apply 阶段必须清零
  n_unset="$(grep -c '=?$' "$f" 2>/dev/null)"; [ -n "$n_unset" ] || n_unset=0
  gap=$((gap + n_unset))
  n="$(grep -c '^GAP=' "$f" 2>/dev/null)"; [ -n "$n" ] || n=0

  if [ "$status" = "BLOCKED" ]; then
    warn "  STATUS=BLOCKED：$(anchor_val "$f" BLOCKED_REASON)"
  fi
  log "  GAP 条目=$n  未采字段=? 项=$gap  硬错=$bad"
  if [ "$bad" -eq 0 ]; then ok "  $ref 形状通过（GAP $n 条待补采：不阻断 dry-run，阻断 apply）"; else err "  $ref 形状不过：$bad 处"; fi
  return $bad
}

lint_all() {
  local f inst proj total=0 pass=0 fail=0 legacy x
  # 顶层残留的旧式 anchors/<project>.env 一律判失败（强制实例目录）
  legacy="$(find "$ANCHOR_DIR" -maxdepth 1 -type f -name '*.env' 2>/dev/null)"
  if [ -n "$legacy" ]; then
    err "anchors/ 顶层存在未归入实例目录的 .env（G1 起须为 anchors/<实例>/<项目>.env）："
    while IFS= read -r x; do [ -n "$x" ] && err "  $x"; done <<EOF
$legacy
EOF
    fail=$((fail+1))
  fi
  for f in "$ANCHOR_DIR"/*/*.env; do
    [ -f "$f" ] || continue
    inst="$(basename "$(dirname "$f")")"
    proj="$(basename "$f" .env)"
    total=$((total+1))
    if lint_one "$inst/$proj"; then pass=$((pass+1)); else fail=$((fail+1)); fi
  done
  if [ "$total" -eq 0 ]; then err "anchors/<实例>/ 下无 .env"; fail=$((fail+1)); fi
  log "=============================================="
  log "LINT_RESULT total=$total pass=$pass fail=$fail"
  [ "$fail" -eq 0 ] || return 1
}

# ---------------------------------------------------------------------------
# 3) 只读 ssh 通道（写动作黑名单）
# ---------------------------------------------------------------------------
RO_DENY='(^|[^a-z-])(mv|rm|cp|chmod|chown|truncate|dd|tee|mkdir|touch|ln|install|useradd|usermod)([^a-z-]|$)'
RO_DENY_SVC='systemctl[[:space:]]+(restart|start|stop|reload|enable|disable|mask|daemon-reload)|service[[:space:]]+[^[:space:]]+[[:space:]]+(start|stop|restart)|nginx[[:space:]]+-s|docker[[:space:]]+(run|rm|start|stop|restart|compose|exec)|sed[[:space:]]+-i'

assert_ro() {
  local cmd="${1:-}" s
  printf '%s' "$cmd" | grep -Eq "$RO_DENY" && die "只读通道拒绝：命令含文件写动作 → $cmd"
  printf '%s' "$cmd" | grep -Eq "$RO_DENY_SVC" && die "只读通道拒绝：命令含服务/容器写动作 → $cmd"
  s="${cmd//2>\/dev\/null/}"; s="${s//>\/dev\/null/}"; s="${s//2>\&1/}"
  printf '%s' "$s" | grep -q '>' && die "只读通道拒绝：命令含输出重定向 → $cmd"
  printf '%s' "$s" | grep -q '>>' && die "只读通道拒绝：命令含追加重定向 → $cmd"
  return 0
}

# 只读远程执行：固定 -n（禁 stdin 吞脚本）、BatchMode（禁交互卡死）
ro_ssh() {
  local host="${1:-}" cmd="${2:-}"
  [ -n "$host" ] && [ -n "$cmd" ] || die "ro_ssh 需要 host 与 cmd"
  assert_ro "$cmd"
  ssh -n -o BatchMode=yes -o ConnectTimeout=8 "$host" "$cmd"
}

# ---------------------------------------------------------------------------
# 4) 写动作闸门 + 证据目录
# ---------------------------------------------------------------------------
# 写阶段必须同时满足：APPLY=1 且 CONFIRM=<GROUP>-<INSTANCE>-<phase>-<YYYYMMDD>
# 2026-12-17 G1：授权串加入实例 ID（须先 anchor_load 导出 INSTANCE），
# 防止拿甲实例的授权串写到乙实例；授权串与当次实例/动作/日期绑定，不可跨次复用。
WR_REQUIRED_ENV='APPLY CONFIRM'

wr_guard() {
  local phase="${1:-}" want
  [ -n "${GROUP:-}" ] || die "wr_guard 前必须先 anchor_load <实例> <项目>"
  [ -n "${INSTANCE:-}" ] || die "wr_guard 前必须先 anchor_load <实例> <项目>（缺 INSTANCE）"
  [ "${APPLY:-0}" = "1" ] || die "默认只读：未设 APPLY=1，不执行任何写动作（先跑 dry-run）"
  want="${GROUP}-${INSTANCE}-${phase}-${TODAY}"
  [ "${CONFIRM:-}" = "$want" ] || die "写动作需授权串 CONFIRM=$want（按实例+动作授权，不可复用）"
  ok "写授权通过：$want"
}

evi_new() {
  local group="${1:-}" project="${2:-}" dir
  [ -n "$group" ] && [ -n "$project" ] || die "evi_new 需要 GROUP 与 <实例>/<项目>"
  project="${project//\//-}"
  dir="$ROOT/变更留痕/${TODAY}-${group}-${project}"
  [ -e "$dir" ] && dir="${dir}-b"
  mkdir -p "$dir" || die "证据目录创建失败：$dir"
  printf '%s\n' "$dir"
}

# ---------------------------------------------------------------------------
# 5) 自检：证明 lint 与只读黑名单确实能检出真阳性（否则「全绿」是假阴性）
# ---------------------------------------------------------------------------
_A64='0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef'

_mk_anchor() { # $1=目标文件 $2=模式：ok|bad_sha|bad_bytes|ready_empty|bad_inst $3=目录实例（默认 tt）
  local f="$1" mode="$2" inst="${3:-tt}" sha="$_A64" cur='index.html='"$_A64"':1'
  local inst_val="$inst"
  case "$mode" in
    bad_sha)     sha='0123456789abcdef0123456789abcdef01234567' ;;
    bad_bytes)   cur='index.html='"$_A64"':xyz' ;;
    ready_empty) cur='' ;;
    bad_inst)    inst_val='other' ;;
  esac
  cat > "$f" <<EOF
INSTANCE=$inst_val
PROJECT=t
GROUP=GX
SOP=sop/x.md
MODE=static-dist
HOST_ALIAS=host
STATUS=READY
DEPLOY_ROOT=/x
PRIMARY_FILE=index.html
CURRENT_FILES="$cur"
ROLLBACK_FILES="index.html=$_A64:1"
IMMUTABLE_FILES=""
RESTART=no
PROBE=p
JUDGE_REQUIRED=j
UNIT_SHA=$sha
EOF
}

selftest() {
  local d rc=0 old_anchor okdir
  d="$(mktemp -d)" || die "mktemp 失败"
  old_anchor="$ANCHOR_DIR"
  mkdir -p "$d/tt"
  _mk_anchor "$d/tt/ok.env" ok
  _mk_anchor "$d/tt/bad_sha.env" bad_sha
  _mk_anchor "$d/tt/bad_bytes.env" bad_bytes
  _mk_anchor "$d/tt/ready_empty.env" ready_empty
  _mk_anchor "$d/tt/bad_inst.env" bad_inst
  ANCHOR_DIR="$d"

  log "== selftest：锚校验正控/负控（实例目录） =="
  # 负控：合法锚必须通过（证明工具不是无脑报错）
  if lint_one tt/ok >/dev/null 2>&1; then ok "负控 PASS：合法锚 tt/ok 被判通过"; else err "负控 FAIL：合法锚被误判"; rc=1; fi
  # 正控 1~4：形状错误与实例不一致必须各自被判不通过
  local n
  for n in bad_sha bad_bytes ready_empty bad_inst; do
    if lint_one "tt/$n" >/dev/null 2>&1; then err "正控 FAIL：tt/$n 未被检出（工具瞎了）"; rc=1
    else ok "正控 PASS：tt/$n 被判不通过"; fi
  done
  # 正控 5：旧式单参数 lint 目标必须被拒（不得绕过实例目录）
  if ( lint_one ok ) >/dev/null 2>&1; then err "正控 FAIL：旧式无实例目标 ok 未被拒"; rc=1; else ok "正控 PASS：旧式无实例目标被拒"; fi
  # 正控 6：目录实例 ID 非法须被拒
  if ( lint_one "BAD/ok" ) >/dev/null 2>&1; then err "正控 FAIL：非法实例 ID 未被拒"; rc=1; else ok "正控 PASS：非法实例 ID 被拒"; fi
  # 负控 + 正控 7：纯实例目录树 lint_all 通过；顶层残留旧式 .env 须被拒
  okdir="$(mktemp -d)"
  mkdir -p "$okdir/tt"
  _mk_anchor "$okdir/tt/ok.env" ok
  if ( ANCHOR_DIR="$okdir"; lint_all ) >/dev/null 2>&1; then ok "负控 PASS：纯实例目录树 lint_all 通过"; else err "负控 FAIL：合法实例目录树 lint_all 失败"; rc=1; fi
  _mk_anchor "$okdir/legacy.env" ok
  if ( ANCHOR_DIR="$okdir"; lint_all ) >/dev/null 2>&1; then err "正控 FAIL：顶层残留 legacy.env 未被 lint_all 检出"; rc=1; else ok "正控 PASS：顶层残留 legacy.env 被拒"; fi
  rm -rf "$okdir"

  log "== selftest：anchor_load 实例隔离 =="
  if ( anchor_load tt ok ) >/dev/null 2>&1; then ok "负控 PASS：anchor_load tt ok 通过"; else err "负控 FAIL：anchor_load tt ok 失败"; rc=1; fi
  if ( anchor_load tt ) >/dev/null 2>&1; then err "正控 FAIL：anchor_load 缺项目未拒"; rc=1; else ok "正控 PASS：anchor_load 缺项目被拒"; fi
  if ( anchor_load tt bad_inst ) >/dev/null 2>&1; then err "正控 FAIL：INSTANCE 与目录不一致未被拒"; rc=1; else ok "正控 PASS：INSTANCE 目录不一致被拒"; fi
  if ( anchor_load BAD ok ) >/dev/null 2>&1; then err "正控 FAIL：非法实例 ID 未被拒"; rc=1; else ok "正控 PASS：非法实例 ID 被拒"; fi

  log "== selftest：wr_guard 实例授权串 =="
  if ( GROUP=GX INSTANCE=tt APPLY=1 CONFIRM="GX-tt-swap-$TODAY" wr_guard swap ) >/dev/null 2>&1; then
    ok "负控 PASS：含实例 ID 授权串通过"
  else err "负控 FAIL：含实例 ID 授权串被误拒"; rc=1; fi
  if ( GROUP=GX INSTANCE=tt APPLY=1 CONFIRM="GX-swap-$TODAY" wr_guard swap ) >/dev/null 2>&1; then
    err "正控 FAIL：旧式无实例授权串未被拒"; rc=1
  else ok "正控 PASS：旧式无实例授权串被拒"; fi
  if ( GROUP=GX INSTANCE=tt APPLY=1 CONFIRM="GX-other-swap-$TODAY" wr_guard swap ) >/dev/null 2>&1; then
    err "正控 FAIL：跨实例授权串未被拒"; rc=1
  else ok "正控 PASS：跨实例授权串被拒"; fi
  if ( GROUP=GX INSTANCE= APPLY=1 CONFIRM="GX--swap-$TODAY" wr_guard swap ) >/dev/null 2>&1; then
    err "正控 FAIL：缺 INSTANCE 未被拒"; rc=1
  else ok "正控 PASS：缺 INSTANCE 被拒"; fi
  if ( GROUP=GX INSTANCE=tt CONFIRM="GX-tt-swap-$TODAY" wr_guard swap ) >/dev/null 2>&1; then
    err "正控 FAIL：未 APPLY=1 未被拒"; rc=1
  else ok "正控 PASS：未 APPLY=1 被拒"; fi

  log "== selftest：只读通道黑名单正控/负控 =="
  # 正控 4~5：写动作必须被拦
  if ( assert_ro 'mv /a /b' ) >/dev/null 2>&1; then err "正控 FAIL：mv 未被拦"; rc=1; else ok "正控 PASS：mv 被拒"; fi
  if ( assert_ro 'sudo systemctl restart ryd-utc-admin' ) >/dev/null 2>&1; then err "正控 FAIL：systemctl restart 未被拦"; rc=1; else ok "正控 PASS：systemctl restart 被拒"; fi
  # 负控 6：常见只读命令必须放行
  if ( assert_ro 'sha256sum /data/x.jar; df -h /data; systemctl show -p MainPID x | cut -d= -f2-' ) >/dev/null 2>&1; then
    ok "负控 PASS：只读命令被放行"
  else err "负控 FAIL：只读命令被误拦"; rc=1; fi

  log "== selftest：失败语义（分级退出码 / step / 留证） =="
  # 正控 7：fail 必须带出指定退出码（而不是笼统 1）
  local got
  ( fail "$EX_ARTIFACT" "selftest 故意失败" ) >/dev/null 2>&1
  got=$?
  if [ "$got" = "$EX_ARTIFACT" ]; then ok "正控 PASS：fail 退出码=$EX_ARTIFACT"; else err "正控 FAIL：exit=$got 期望 $EX_ARTIFACT"; rc=1; fi
  # 正控 8：step 失败必须按指定码退出
  local e1=0
  ( step "$EX_BACKUP" "selftest 备份步骤" -- false ) >/dev/null 2>&1 || e1=$?
  if [ "$e1" = "$EX_BACKUP" ]; then ok "正控 PASS：step 失败退出码=$EX_BACKUP"; else err "正控 FAIL：exit=$e1 期望 $EX_BACKUP"; rc=1; fi
  # 正控 9：step 成功必须返回 0（防 step 本身把成功判成失败）
  if ( step "$EX_SWAP" "selftest 成功步骤" -- true ) >/dev/null 2>&1; then
    ok "正控 PASS：step 成功返回 0"
  else err "正控 FAIL：step 把成功判成失败"; rc=1; fi
  # 正控 10：strict 下未捕获错误必须留证并退出 EX_SWAP
  # ★ 注意不要写成 `( ... ) || e2=$?`——子 shell 处于 || 左侧时，
  #   bash 会抑制其内部的 set -e 与 ERR trap，trap 根本不触发（本 selftest 曾因此假失败）。
  local d2 e2=0
  d2="$(mktemp -d)"
  ( EVI_DIR="$d2"; strict; false ) >/dev/null 2>&1
  e2=$?
  if [ "$e2" = "$EX_SWAP" ] && [ -s "$d2/errors.log" ]; then
    ok "正控 PASS：strict 未捕获错误 exit=$EX_SWAP 且已留证"
  else err "正控 FAIL：strict exit=$e2 或未留证"; rc=1; fi
  rm -rf "$d2"

  ANCHOR_DIR="$old_anchor"
  rm -rf "$d"
  if [ "$rc" -eq 0 ]; then log "SELFTEST_OK"; else log "SELFTEST_FAIL"; fi
  return "$rc"
}

# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------
main() {
  local sub="${1:-}" ref inst proj
  case "$sub" in
    lint)  shift; if [ "${1:-all}" = "all" ]; then lint_all; else lint_one "${1:-}"; fi ;;
    selftest) selftest ;;
    show)  shift; ref="${1:-}"
           case "$ref" in */*) inst="${ref%%/*}"; proj="${ref#*/}" ;; *) die "show 需要 <实例>/<项目>（如 xhc/agent-mp）" ;; esac
           anchor_load "$inst" "$proj"
           anchor_val "$ANCHOR_DIR/$inst/$proj.env" CURRENT_FILES
           anchor_val "$ANCHOR_DIR/$inst/$proj.env" ROLLBACK_FILES ;;
    evi)   shift; evi_new "${1:-}" "${2:-}" ;;
    "")    sed -n '2,30p' "$0" ;;
    *)     die "未知子命令：$sub（可用 lint|selftest|show|evi）" ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
