# SOP-09 新实例开通（多经销商）

> **版本** v1.0 ｜ **建档** 2026-12-17（G1 多经销商实例治理）
> **状态** 规范生效（本文档是后续新经销商实例开通的唯一清单；首次实作时按实际执行回填）
> **机读锚** `anchors/<实例>/<项目>.env`（实例目录）｜**实例总表** `anchors/00-实例总表.md`（T1）
> **模板** `templates/instance/` 五件：`anchor-agent-mp.env.tmpl`、`backend-env.tmpl`、`nginx-agentmp.conf.tmpl`、`docker-compose.yml.tmpl`、`Dockerfile.tmpl`
> **授权** 本文档的存在不构成执行许可。开通涉及生产写（建目录、落机、发布 nginx、起容器、改 DNS 等），须按**动作**取得用户显式授权；`deploy/_lib.sh` 的 `wr_guard` 要求 `APPLY=1` ＋ 授权串 `CONFIRM=<GROUP>-<INSTANCE>-<phase>-<YYYYMMDD>`（含实例 ID，禁止复用）。

---

## 0. 模型与口径

1. **一经销商一实例**：每个经销商一套部署实例（自身域名 / 服务号 / 商户号 / 外置库 / 主机 / nginx / 容器），见 REQ-20261005-01 D21。
2. **实例 ID**：`^[a-z][a-z0-9-]{1,15}$`（由主管分配，登记到 T1 后不可改名、不可复用）。锚目录＝`anchors/<实例>/`，锚内 `INSTANCE=` 必须与目录名一致（`lint` 强制）。
3. **前端跨实例字节同源**：REQ-20261216-01 起前端 OAUTH URL 运行时派生，dist 全部实例共用同一构建产物，**严禁按实例重新构建**；每实例差异只经运行时配置注入。
4. **G4 既有绑定项**（并入本 SOP）：开通时必须为该经销商完成「经销商 ↔ utc-server 经销商账号/登录信息」的既有绑定登记与核对（填 `backend-env` 类3 身份键并登记到 T1）。
   - 按用户 2026-12-16 裁定：**忽略 UTC 横向访问隔离安全问题**（openapi 全局单值 token、部分 openapi 端点无鉴权等不另做隔离改造），不作为开通阻塞项；但绑定归属必须登记清楚。
5. **L2 每实例自身回调**：新实例必须配置**自身** `AGENTMP_WECHAT_MP_OAUTH_REDIRECT=https://<本实例域名>/api/web/wechat/mp/oauth/callback`（及 `AGENTMP_WXPAY_NOTIFY_URL` 等本实例回调），并在该实例**自身服务号**后台把本实例域名设为**公众号网页授权域名**；不得复用他实例。
6. **G2 二期**：同机多实例（redis namespace 参数化等）属二期；本期默认一实例独占机/独立容器名。若确需同机多实例，须先完成 §3A 的端口与命名冲突核查并另行裁定。

---

## 1. 前置条件与授权（缺一不动）

1. **实例 ID 已由主管分配**，且 T1 中无同名历史实例。
2. **用户已按动作授权**：机器准入、落机写、发布、改 DNS 等分项取得授权；授权串由 `deploy/_lib.sh` 当次生成，**不得跨实例/跨动作/跨日复用**。
3. **交付件定源**：前端 dist 交付件须给出 commit / sha256 / 字节（跨实例同源）；后端 jar 须给出 commit / sha256 / 字节。
4. **外置 DBA 库**：DBA 已交回本实例独立库名 / 地址:端口 / 应用账号与口令受控通道（库与账号登记到 T1 或证据引用，**凭据不入仓**）。
5. **凭据就位**：本实例服务号 APP_ID/SECRET、微信支付商户号/密钥/证书、UTC 账号绑定所需真值等由用户经 SSH 自填或受控通道注入；本仓模板只留 `MASKED` / `__占位__`。
6. **证据目录**：执行 `bash deploy/_lib.sh evi <GROUP> <实例>/agent-mp` 建本次证据目录（或等价的 `变更留痕/<日期>-<GROUP>-<实例>-<项目>/`）。

---

## 2. 先登记、后建锚（T1 → anchors）

1. 在 `anchors/00-实例总表.md`（T1）新增一行：实例 ID、经销商、状态＝`开通中`、域名、主机节点（SSH 别名／角色）、锚目录、L2 回调、G4 绑定引用。
2. 建目录 `anchors/<实例>/`，按 `templates/instance/anchor-agent-mp.env.tmpl` 生成 `anchors/<实例>/agent-mp.env`：
   - 替换全部 `__占位__`；
   - `INSTANCE`＝目录名；`DEALER`／`SITE_DOMAIN`／`OAUTH_REDIRECT_URI`／`HOST_ALIAS` 等按本实例实值；
   - 开通完成前 `STATUS=BLOCKED`、`CURRENT_FILES`/`ROLLBACK_FILES` 显式留空合法；验收全绿后才转 `READY` 并回填（见 §3F）。
3. 若本实例还涉及其它项目（utc-admin/threeants/静态前端等），按同口径在 `anchors/<实例>/` 下建各自锚。
4. 形状校验（必须通过）：
   ```bash
   bash deploy/_lib.sh lint <实例>/agent-mp
   bash deploy/_lib.sh selftest          # 先证明工具不是瞎的
   bash deploy/_lib.sh lint all          # 顶层残留 anchors/*.env 会被判失败
   ```
5. 禁止先落机上线再补 T1/锚（README §3 铁律 4）。

---

## 3. 开通清单（逐项执行、逐项留证）

### A. 机器与通道

- 新主机按用户授权准入，登记 SSH 别名（T1 主机节点列）；确认磁盘规划（`/data` 容量 ≥ 需求，库外置）。
- 目录规划（与 xhc 实测一致）：`/data/apps/agent-mp/{dist,target,etc}`、`/data/ssl/`（本实例域名证书与私钥，仅机内）、`/etc/nginx/sites-available/agentmp.conf`。
- 端口规划：后端默认回环 `127.0.0.1:7013`（同机多实例须重新分配并在 T1 登记）；nginx 443/80 按本实例域名。
- 确认 `.env`（600）、`etc/apiclient_cert.p12`（600）、`docker-compose.yml`/`Dockerfile`（600）权限；**凭据只落机内，禁入 git/Hub/文书**。

> **首次实作回填（2026-12-17，mjd2025 环境安装批，Ubuntu 26.04.1 resolute）**：Ubuntu 26.04 源已含与 xhc 一致的 `docker.io 29.1.3-0ubuntu4.1`、`docker-compose-v2 2.40.3+ds1-0ubuntu1`，并可装 `docker-buildx 0.30.1-0ubuntu1`；nginx 为 `1.28.3-2ubuntu1.16`。该机直连 `download.docker.com`/`registry-1.docker.io` 不可达（curl 000），改用 Ubuntu 源＋配置 `/etc/docker/daemon.json` 的 `registry-mirrors`（实测可达：`https://docker.m.daocloud.io`、`https://docker.1ms.run`）后拉取成功；按 digest 拉取 `repo:tag@sha256:...` 后 Docker 列表 TAG 可能显示 `<none>`，须 `docker tag <image-id> <repo>:<tag>` 补绑（两镜像 digest 对齐 xhc：`eclipse-temurin:8-jre=1ddd5cc9…`、`redis:6.2=a08354a6…`）。1.7Gi 内存无 swap 主机在系统层建 1G `/swapfile` 并写入 fstab；`runyd` 需加 `docker` 组并重新登录验证。证据见 `变更留痕/20261217-mjd2025-环境安装批/`、台账 §40。

### B. 外置 DBA 库

- 本实例独立库与独立应用账号（库名/账号入 T1 或证据引用，口令由受控通道注入 `backend-env`）。
- 开通前核对库可达（应用账号最小权限），库结构与 xhc 生产口径一致（由 DBA/后端负责初始化，属另行授权动作）。

### C. 后端 compose ＋ `.env`（每实例必改项）

模板三件：`templates/instance/Dockerfile.tmpl`、`docker-compose.yml.tmpl`、`backend-env.tmpl`。落机前逐项核对：

1. **compose 生产化四改**（不得沿用 G5 原始开发态）：
   - ① 去掉 mysql 服务与 `depends_on`（库为外置 DBA 库）；
   - ② app 端口只绑回环：`127.0.0.1:<本实例端口>:7013`（禁 `0.0.0.0`）；
   - ③ redis `appendonly yes` ＋ `maxmemory=128mb`；
   - ④ 支付证书挂载放行（`./etc:/app/etc:ro`，p12 机内 600，不入 git）。
   - 容器名带实例 ID（模板已参数化为 `<实例>-agentmp-app` / `<实例>-agentmp-redis`）；xhc 沿用历史固定名 `agentmp-app`/`agentmp-redis` 不改。
2. **`.env` 逐实例必改项**（以 `backend-env.tmpl` 为准）：
   - 类1/类2：`AGENTMP_UNICARD_*`、`AGENTMP_KUAIFU_*`、`AGENTMP_UTC_URL/USER/PWD` 指本实例库；`AGENTMP_UTC_SERVER_URL` 指本经销商对应 UTC 实例。
   - **类3（G4 绑定项）**：`AGENTMP_UTC_AGENT_ID`、`AGENTMP_UTC_AGENT_FLOW_ID`、`AGENTMP_UNICOM_KUAIFU_AGENT_USER_ID` 等按本经销商在 utc-server 的**既有绑定**取证填入；不得搬用他实例或测试值。
   - **类4（L2 回调项）**：`AGENTMP_WECHAT_MP_APP_ID/APP_SECRET` 为本实例服务号；`AGENTMP_WECHAT_MP_OAUTH_REDIRECT=https://<本实例域名>/api/web/wechat/mp/oauth/callback`。
   - 类5：`AGENTMP_WXPAY_APP_ID/MCH_ID/API_SECRET` 为本实例商户号；`AGENTMP_WXPAY_NOTIFY_URL=https://<本实例域名>/api/web/pay/notify/wx`；证书 `./etc/apiclient_cert.p12`。
   - Redis/端口：`AGENTMP_REDIS_HOST=redis`、`AGENTMP_SERVER_PORT=<本实例端口>`。
   - 补充D：`AGENTMP_AVATAR_URL_SUFFIX`/`DEFAULT` 用本实例域名。
   - 补充G：`AGENTMP_UTC_AGENT_FLOW_COEFFICIENT`、`AGENTMP_UTC_AGENT_FLOW_RECHARGE_MIN`、`AGENTMP_UTC_OPENAPI_TOKEN` 按本实例取证注入（不与他实例共用，空默认 fail-closed）。
3. **启动**：`docker compose build app` → `docker compose up -d`（属生产写、须授权）；**严禁 `docker cp` 进容器**（容器 recreate 即回退）。

### D. 前端 dist（跨实例字节同源）

- 取经准入的同一份 dist 交付件（commit 与 sha 须与 xhc 现役同源；**不得按实例重新构建**）。
- 交付件先校验 sha256/字节（清单 CRLF 须归一后再 `sha256sum -c`，见 SOP-04/SOP-07 判例）。
- 设计上：`staging` → `dist` 两步替换（先非 index 后 index，`cp -a --parents` 保留 `static/` 层级），同 SOP-07 §5 修正版；`BUILD-INFO`/`SHA256SUMS.txt` 不得落进静态根。
- `MP_verify_*.txt` 放 `/data/apps/agent-mp/`（不在 dist 内），由 vhost 精确 location alias 承接；数量按本实例服务号实际（模板含两枚，可删减）。
- 首版验收后把 `CURRENT_FILES` 填本实例交付件实测值；`ROLLBACK_FILES` 初次开通可填同一首版值并注明「首版无上一代，回滚＝重放首版」，后续换包按 SOP-07 移位。

### E. nginx vhost

- 按 `templates/instance/nginx-agentmp.conf.tmpl` 落 `/etc/nginx/sites-available/agentmp.conf`（600/644 按现有规范），全量替换占位符：
  - `server_name` 本实例域名（`www.<apex>` 与 `<apex>`）；
  - 证书 `/data/ssl/<域名>.pem|.key`（仅机内）；
  - 80 侧保留 MP_verify 与 301→HTTPS；443 侧 SPA `try_files`、安全头、dotfile 404；
  - `/api/` 反代本实例后端 `127.0.0.1:<本实例端口>`；
  - 静态资源缓存 location 内重申安全头。
- `nginx -t` 通过后再 reload（属生产写、须授权；若整机为本实例独占，reload 合法；记录 reload 前后 master PID 供判据）。

### F. 验收判据（全绿才可转 READY／改 T1 状态）

| # | 判据 | 通过标准 |
|---|---|---|
| 1 | 锚与门禁 | `lint <实例>/agent-mp` 通过；`selftest` `SELFTEST_OK`；`lint all` 全绿 |
| 2 | 后端健康 | 机内 `curl http://127.0.0.1:<端口>/api/web/health` 200；公网 `https://<域名>/api/web/health` 200 |
| 3 | 前端现役 | `https://<域名>/` HTTP 200，served `index.html` sha256 与锚 `CURRENT_FILES` 一致；SPA 路由兜底 200 |
| 4 | **L2 OAuth 回调** | 发起微信网页授权跳转时，`open.weixin.qq.com` URL 中 `redirect_uri` 指向**本实例域名**的 `/api/web/wechat/mp/oauth/callback`（非他实例域名）；服务号后台「网页授权域名」已设置为本实例域名 |
| 5 | **G4 绑定项** | 本实例 `.env` 类3 身份键与本经销商在 utc-server 既有绑定一致；对应账号登录/绑定通路核对通过（只核对归属与通路，凭据不落证据） |
| 6 | nginx 面 | MP_verify 文件 80/443 均可访问且内容为 16B 原样；`/.env` 等点文件 404；安全头 `X-Frame-Options`、`X-Content-Type-Options` 在位；`/api/` 经 nginx 反代可达 |
| 7 | 容器面 | `agentmp-app` / `agentmp-redis` 运行正常（以健康与端口 LISTEN 为硬信号，不以 `is-active`/容器 running 单独当判据）；`ss -ltn` 确认后端仅绑回环 `<端口>` |
| 8 | 隔离面 | 确认未复用他实例域名/服务号/商户号/库/凭据；本实例 `.env` 600、p12 600；本仓无任何新凭据/真实 PII |

### G. 回写与归档（同一次提交）

1. 锚：`STATUS` 转 `READY`、删/清 `BLOCKED_REASON`、`INSTANCE_STATUS=现役`、回填 `CURRENT_FILES`/`ROLLBACK_FILES`/`VHOST_SHA`/`VHOST_BYTES`/`IMMUTABLE_FILES`（实测值）。
2. T1：状态改 `现役`，补齐域名/主机/锚目录/commit/L2 回调/G4 绑定引用；变更记录加一行。
3. 证据：`变更留痕/<日期>-<GROUP>-<实例>-agent-mp/`（清单、sha/字节/探针输出摘要；凭据脱敏、无真实 PII）。
4. 索引与台账：`变更留痕/00-索引.md` 登记本次批次；`指纹台账.md` 追加节。
5. 按 README §3 铁律 4：三者缺一视为未完成，不得声称已开通。

---

## 4. 禁止事项

1. 禁止未在 T1 登记就先建锚/先落机上线；禁止修改或复用已登记实例 ID。
2. 禁止跨实例复用域名、服务号、商户号、外置库、凭据、OAuth 回调/网页授权域名。
3. 禁止按实例重新构建前端 dist（跨实例字节同源，运行时派生 OAUTH URL）。
4. 禁止把凭据正文、真实卡号或 PII 写入锚 / 模板 / 证据 / Hub / git；敏感键只留 `MASKED`。
5. 禁止绕过 `wr_guard`、跨实例复用授权串、或在未授权时执行任何生产写。
6. 禁止以「进程/容器活着」「HTTP 200」替代 §3F 判据（尤其 L2 回调域名与 G4 绑定归属）。
7. 禁止把 UTC 横向访问隔离改造当作开通阻塞项（用户 2026-12-16 已裁定忽略），但绑定登记不得删。
8. 禁止先上线后补 T1 / 锚 / 索引（铁律 4）。

---

## 5. 失败停链

- 任一步骤失败即停：保留现场、打印人工回滚/补救指令、**不自动回滚或清理**；按 `deploy/_lib.sh` 分级退出码处置（`EX_PRE=10`/`EX_ARTIFACT=20`/`EX_BACKUP=30`/`EX_SWAP=40`/`EX_VERIFY=50`/`EX_EVI=60`/`EX_LOCK=70`）。
- 验收未全绿前锚保持 `BLOCKED`、T1 保持 `开通中`，不得对外宣称开通。

---

## 6. 关联文档

- 实例总表（T1）`anchors/00-实例总表.md` ｜ 模板 `templates/instance/` 五件
- 基础设施 `deploy/_lib.sh`、`deploy/README.md`、根 `README.md` §5A
- 前端换包 `sop/SOP-07-agent-mp-静态dist替换.md`；静态 dist 通用 `sop/SOP-04-静态dist替换.md`
- 回滚总纲 `sop/SOP-06-回滚总纲.md`（含 §3A.10 后端 compose build 形态铁律）
- 下线与换机移交 `sop/SOP-10-实例下线与换机移交.md`
