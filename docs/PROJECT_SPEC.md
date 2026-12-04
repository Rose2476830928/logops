# PROJECT_SPEC —— logops 技术契约

> **这份文件是"冻结接口"的唯一出处。** 任何代码、文档、报告里的字段名、参数、端口、阈值、退出码，以本文件为准；本文件没写的，说明还没冻结。
> 生效范围：M1—M5 全部模块与所有下游产物（报告、README、看板、验收记录）。
> 维护人：组长；变更须走 PR，并在第 16 章决策表留一行。

---

## 0 地位、图例与冲突处理

### 0.1 本文在文档体系里的位置

```text
docs/requirements.md   课程要求原文（最高外部验收依据，任何文档不得推翻）
        ↓ 不得违反
docs/PROJECT_SPEC.md   团队确认的技术契约（本文件）：字段、接口、指标口径、阈值
        ↓ 不得违反
AGENTS.md              代码风格与开发约束（怎么写）
        ↓
协作方案 v2.1          人员分工、会议、Git 流程（谁在什么时候写）
implementation-guide   实现说明（代码在哪一行、为什么这么写）
docs/risks.md          风险台账（会怎么坏）
```

**冲突处理顺序**：课程要求 → 本文件 → `AGENTS.md` → 协作方案 → 其他。低层文档与本文件冲突时，改低层文档；本文件与课程要求冲突时，改本文件并记录在决策表。**`AGENTS.md` 不能推翻课程要求**（v2.0 曾写"冲突时以 AGENTS.md 为准"，已废止）。

### 0.2 状态图例

| 状态 | 含义 | 谁能改 |
|---|---|---|
| **ACCEPTED** | 已冻结。由已提交代码实现、或由团队明确确认 | 只能走 PR + 决策表新增一行，不得就地改 |
| **PROPOSED** | 本轮建议方案，**尚未经团队确认**，不得当作已定事实引用 | 任何人可提修改意见；确认后由组长改为 ACCEPTED |
| **OPEN** | 存在冲突或缺口，必须团队裁决 | 只能由团队在规约会/协调会上裁决 |

**纪律：`PROPOSED` 不得写进报告、README、答辩稿当作既成事实。** 违反这一条比写错技术细节更严重——它会让评委以为团队已经做完了没做的事。

---

## 1 项目范围与非目标

### 1.1 范围（ACCEPTED，来自课程 4.1/4.2）

交付一个 `logops` 仓库，提供五个可执行脚本与一组容器配置，实现"初始化 → 分析 → 部署 → 巡检"闭环。

| 编号 | 内容 | 必须 |
|---|---|---|
| S1 | `init.sh`：依赖检查、建目录、生成 `.env`、幂等 | 是（M1） |
| S2 | `analyze.sh`：六类指标 → `report.md` + `summary.csv` | 是（M2） |
| S3 | `Dockerfile`：非 root、healthcheck、< 300MB | 是（M3） |
| S4 | `compose.yml`：卷、端口、healthcheck、日志限制 | 是（M4） |
| S5 | `check.sh` + `deploy.sh` + crontab：巡检、一键部署 | 是（M5） |
| S6 | 每天自动出报告（cron 调 `analyze.sh`） | ❓OPEN（见决策 D-14） |
| S7 | 8 节设计报告 + README 三条命令 + 分工表 | 是 |

### 1.2 非目标（ACCEPTED，明确不做）

| 不做 | 理由 |
|---|---|
| db 服务（MySQL/Postgres） | 课程 M4 写"可选"，本项目无持久业务数据；保留 `.env` 的 `DB_*` 字段只为对齐 M1 表述 |
| 静态看板页面 | 选做项，`nginx /report/` 的 `autoindex` 已能给最低限度展示，性价比低 |
| 独立日志清理脚本 | 选做项 2，用宿主 logrotate 或 cron 单行解决 |
| 实时分析 / 流式处理 | 课程未要求；日粒度报告足够 |
| 多用户、鉴权、HTTPS | 课程未要求；`server_tokens off` 已是安全下限 |
| 多阶段构建 | 本项目无构建期产物，评估后收益为 0（见 implementation-guide 6.3） |

---

## 2 模块边界（ACCEPTED）

| 模块 | 唯一负责文件 | 不得越界 |
|---|---|---|
| M1 | `init.sh`、`.env.example` | 不 build/不 run 容器；不改 `conf/` |
| M2 | `analyze.sh` | 不读 `.env`；不依赖 docker；不改 `out/` 以外路径 |
| M3 | `Dockerfile`、`.dockerignore`、`conf/nginx.conf` | 不写 `compose.yml`；不改脚本 |
| M4 | `compose.yml` | 不改 `Dockerfile` 与 `conf/nginx.conf`（要改先提 Issue 给 M3 负责人） |
| M5 | `check.sh`、`deploy.sh`、`conf/crontab` | 不改 M1—M4 的文件；阈值只读 `.env` |
| 测试 | `tests/**` | 只加用例，不改被测脚本 |

**同一文件任何时刻只有一个负责人**（协作方案 v2.1 3.2）。跨文件改动必须走 PR 并指定交叉审核人。

---

## 3 环境变量（ACCEPTED，源 `.env.example`）

| 键 | 默认值 | 消费者 | 说明 |
|---|---|---|---|
| `WEB_PORT` | `8080` | compose 端口映射、`check.sh`、`deploy.sh` | 宿主端口；80 常被占用 |
| `WEB_INNER_PORT` | `8080` | 与 `conf/nginx.conf` 的 `listen` 对应 | **改名会同时破坏三处**，不建议动 |
| `WEB_SERVICE` | `web` | compose `services:` 名、`check.sh` | compose 建成后必须与此一致 |
| `IMAGE_TAG` | `1.0` | `Dockerfile`/compose 的 `image` | 回滚靠它（保留上一个 tag） |
| `DISK_THRESHOLD` | `80` | `check.sh` | 整数百分比，**严格大于**才告警 |
| `MEM_THRESHOLD` | `90` | `check.sh` | 同上 |
| `LOG_MAX_SIZE` | `10m` | compose `logging.options.max-size` | 只管 json 日志，**不管 access.log**（见 9.4） |
| `LOG_MAX_FILE` | `3` | compose `logging.options.max-file` | 同上 |
| `DB_USER` | `logops` | 无（保留字段） | 当前无 db 服务 |
| `DB_NAME` | `logops` | 无（保留字段） | 当前无 db 服务 |
| `DB_PASSWORD` | 空（由 `init.sh` 生成 16 位随机） | 无（保留字段） | **禁止手填、禁止入库**；`chmod 600` |

规则：

- 新增键必须同时改 `.env.example`、本表、消费者脚本；否则算破坏契约。
- `.env` 由 `init.sh` 从模板生成，**已存在则整体跳过**；模板新增字段时只警告缺字段，不自动写入（`init.sh:88-100`）。
- 脚本内不得出现明文端口/密码（课程 4.4②）。

---

## 4 日志字段格式（ACCEPTED）

`conf/nginx.conf:26-28`：

```nginx
log_format main '$remote_addr - $remote_user [$time_local] "$request" '
                '$status $body_bytes_sent "$http_referer" "$http_user_agent"';
access_log /var/log/nginx/access.log main;
```

按空白切分后的字段位置（`analyze.sh` 的全部 awk 都建立在这张表上）：

| 字段 | 内容示例 | 用途 |
|---|---|---|
| `$1` | `10.0.1.172` | 独立 IP 去重 |
| `$2` | `-` | 不使用 |
| `$3` | `-`（`$remote_user`） | 不使用 |
| `$4` | `[24/Nov/2026:10:00:00` | `split($4,t,":")` → `t[2]` 是小时 |
| `$5` | `+0800]` | 不使用 |
| `$6` | `"GET` | 不使用 |
| `$7` | `/article/4` | TOP N、5xx 明细 |
| `$8` | `HTTP/1.1"` | 不使用 |
| `$9` | `200` | 状态码分布、5xx 判定 |
| `$10` | `1128` | 不使用 |
| `$11`,`$12` | `"-"` `"Mozilla/5.0"` | 不使用 |

三条隐含前提（写进报告，答辩可能问）：

1. **字段位置固定**依赖"请求行不含空格"。若 URL 含未编码空格（`"GET /a b HTTP/1.1"`），`$7` 会变成 `/a`、`$9` 会变成 `b`，整条被误判为坏行。nginx 默认会对 URL 做百分号编码，故实际风险低，但**不能声称绝对安全**。→ OPEN（决策 D-07）
2. **时区固定 `+0800`**：`$4` 的小时是日志本地时区的小时，不做 UTC 换算。
3. **只支持 combined 兼容格式**：log_format 一旦改动（增删字段、改顺序），`analyze.sh` 必须同步，否则指标全错**且不报错**。

---

## 5 六类指标定义

> 全部指标只统计"可解析行"（见 5.0），除非另行注明。这里逐条写清歧义点，**歧义项一律 PROPOSED / OPEN，不得当既成事实**。

### 5.0 行的分类（ACCEPTED）

| 分类 | 判定 | 处理 |
|---|---|---|
| 空行 | `NF == 0` | 跳过，不计入任何数（`analyze.sh:93`） |
| 无法解析行 | `NF < 8` 或 `$9` 不匹配 `^[0-9][0-9][0-9]$` | 计入 `unparsed_lines`，**不进入**其他统计（`analyze.sh:96`） |
| 可解析行（有效请求） | 其余 | 进入全部六类指标 |

### 5.1 指标① 总请求数

| 项 | 内容 |
|---|---|
| 现状（**ACCEPTED**，代码事实） | `total_requests` = **非空行数**（含无法解析行）。证据：1 条有效 + 1 条 `garbage line here` → `total_requests=2`、`unparsed_lines=1` |
| 数值可复算性 | 等于 `grep -c . file` 的结果，与 `wc -l` 在有尾空行时略有差异 |
| 已知问题 | 词义是"请求数"，值是"行数"；百分比分母也用它，导致 2xx+3xx+4xx+5xx 之和 < 100%（实测 50.00%） |
| 裁决项 | **ACCEPTED（D-01，2026-12-04）：方案 A**，实现见 PR #15 |

| 方案 | 做法 | 优点 | 代价 |
|---|---|---|---|
| A（推荐，最小改动） | `total_requests` 语义**不变**（= 非空行数），在 `report.md` 内新增一行"有效请求数 = total − unparsed"，**百分比分母改用有效请求数** | 不改 CSV 键名、不破坏 47 项基线；百分比自洽 | `report.md` 需改一处（M2 PR） |
| B | 新增第 12 行 `valid_requests`（追加，不删旧键） | CSV 自带有效数，验收可直接核 | 破坏"11 行"契约，需同步 README/报告/测试 |

> D-01 已裁决为方案 A：`total_requests` 语义**不变**（= 非空行数），只有 `report.md` 里百分比的分母改为有效请求数；CSV 键名与 11 行结构不得改。

### 5.2 指标② 独立 IP（ACCEPTED）

- 定义：可解析行中 `$1` 的去重个数（`ips[$1]=1`，`END` 里数键）。
- 只统计可解析行：坏行不贡献 IP。
- 不区分 IPv4/IPv6、不做私网过滤。

### 5.3 指标③ TOP N URL（ACCEPTED）

- 定义：可解析行中 `$7` 按请求数降序，取前 N 条。
- `N` 默认 10，由 `--top N` 指定，必须为正整数（`analyze.sh:72-73`）。
- 排序：`LC_ALL=C sort -k1,1nr -k2,2`——**同分按 URL 字节序升序**，保证 gawk/mawk 结果一致。
- `report.md` 输出完整 N 行；`summary.csv` 只落 TOP1（`top_url`、`top_url_count`）。

### 5.4 指标④ 状态码分布（ACCEPTED 语义 / 缺陷 D-02）

- `report.md`：逐码计数（`200`、`301`、`404`、`500`…），按码值升序。
- `summary.csv` 与 `## 1 总览`：按首位归 4 类（`2xx/3xx/4xx/5xx`）。
- **D-02（ACCEPTED，已修，PR #4）**：`report.md` 第 3 节曾三列错位——表头是"状态码／次数／占比"，实际输出依次是"次数／状态码／状态码÷总数"（实测首行：3、200、2500.00%）。根因在 `analyze.sh` 的 `status.tsv` 列序 `code<TAB>count` 与 read 的 `read -r cnt u` 不一致。
- 修复记录：改为 `read -r u cnt`，并加"表头 + 首行三列语义"两条断言（m2 节）。

### 5.5 指标⑤ 5xx 明细（ACCEPTED）

- 定义：`$9` 匹配 `^5[0-9][0-9]$` 的行，按 `$7` 聚合计数。
- 输出**全量**（不受 `--top` 限制），按次数降序、URL 升序。
- `summary.csv` 不含明细，只有 `status_5xx` 汇总。

### 5.6 指标⑥ 按小时请求趋势（ACCEPTED 现状 / OPEN 口径）

| 项 | 内容 |
|---|---|
| 现状（ACCEPTED） | 取 `$4` 冒号切分后的 `t[2]`，**只保留小时，不保留日期** → 多天日志的同小时被合并 |
| 实测证据 | 24 日 10:00 与 25 日 10:30 各一条 → 小时表只有一行 `10:00 \| 2` |
| 缺陷 D-03（ACCEPTED，已修，PR #15） | 跨日期合并曾使"访问高峰时段"在多天日志下失去意义；现于报告头部输出"覆盖时段"，小时表仍合并 |
| 缺陷 D-04（ACCEPTED，已修，PR #5） | `calc_core` 的 `hour[]` 只累加可解析行，`calc_details` 的小时曾用 `NF >= 4` 独立规则**不过滤坏行** → 同一份报告里小时表与"峰值时段"结论矛盾（实测：表 `11:00=3` / 结论"10 点 2 次"）。现已复用同一坏行判定 |
| 裁决项 | **ACCEPTED（D-03，2026-12-04）**：保持"跨日期合并 + 报告注明覆盖时段"（最小改动），不改 CSV/报告结构 |

### 5.7 派生指标：峰值小时（PROPOSED）

- 派生自指标⑥，取计数最大的小时及其次数 → `peak_hour`、`peak_hour_count`。
- **同分时取哪个小时，现状未定义**（`analyze.sh:109-112` 的 `if (hour[h] > pc)` 在哈希遍历中"先遇到者胜"，gawk 与 mawk 遍历顺序不同）。
- 建议（PROPOSED）：同分时取**小时数值最小**者，与 `hour.tsv` 的 `sort -k1,1` 顺序一致，结果确定且可复算。
- 空日志时：`peak_hour = "-"`、`peak_hour_count = 0`（ACCEPTED，已有断言覆盖）。

---

## 6 `summary.csv` 字段与统计口径

### 6.1 文件形态（ACCEPTED，冻结）

- 路径：`out/summary.csv`（可由 `--out` 改目录，**文件名不可改**）。
- 编码：UTF-8 无 BOM；换行 LF；逗号分隔；含 1 行表头 `metric,value`。
- 行数：**1 行表头 + 11 行数据**。
- `top_url` 的值含双引号包裹（URL 可能含逗号）：
  ```csv
  top_url,"/article/37"
  ```

### 6.2 十一个键（ACCEPTED）

| # | 键 | 类型 | 来源 | 与六类指标的对应 |
|---|---|---|---|---|
| 1 | `total_requests` | 整数 | 非空行数 | ① 总请求数（见 D-01 语义争议） |
| 2 | `unique_ips` | 整数 | 可解析行 `$1` 去重 | ② 独立 IP |
| 3 | `top_url` | 字符串（带引号） | TOP1 的 `$7`，无数据时为 `-` | ③ TOP N（仅 TOP1） |
| 4 | `top_url_count` | 整数 | TOP1 的次数 | ③ |
| 5 | `status_2xx` | 整数 | 可解析行状态码首位 2 | ④ 状态码分布（归类） |
| 6 | `status_3xx` | 整数 | 同上 3 | ④ |
| 7 | `status_4xx` | 整数 | 同上 4 | ④ |
| 8 | `status_5xx` | 整数 | 同上 5 | ④ |
| 9 | `peak_hour` | 整数或 `-` | ⑤⑥ 派生 | ⑥ 按小时（仅峰值） |
| 10 | `peak_hour_count` | 整数 | ⑥ 派生 | ⑥ |
| 11 | `unparsed_lines` | 整数 | 不可解析行数 | 数据质量 |

**关键结论：CSV 不承载六类指标的全部信息。** 指标③只有 TOP1、指标④没有逐码、指标⑤完全没有、指标⑥只有峰值。所以"CSV 里没有 5xx 明细"不是 bug，是接口设计；`report.md` 才是六类指标的完整载体。

### 6.3 九项零误差核对（ACCEPTED 的验证方法）

`docs/risks.md` 的"M2 零误差验证明细"核 9 项：`total_requests`、`unique_ips`、`status_2xx/3xx/4xx/5xx`（4 项）、`top_url`、`top_url_count`、`peak_hour`。

**未纳入的 2 项**：`peak_hour_count`（已含在"峰值小时 10（4267 次）"里一并核）、`unparsed_lines`（样本无坏行，恒为 0，单独核没意义）。

→ 11 行 CSV 与 9 项核对的差额，是两个原因（合并核对 / 无区分度），**不是漏了三项**。

### 6.4 不得擅自变更（ACCEPTED）

- 不改键名、不删键、不改行序（新增键只能追加到末尾，且属 D-01 方案 B，需裁决）。
- 不改分隔符、不改表头、不加 BOM。
- 下游（README、报告、看板、验收记录）全部按这 11 个键引用。

---

## 7 Shell 参数与退出码（ACCEPTED）

| 脚本 | 参数 | 默认 | 必填 | `--help` | 参数错 | 环境/依赖错 | 成功 |
|---|---|---|---|---|---|---|---|
| `init.sh` | 无 | — | — | 0 | 2 | 1 | 0 |
| `analyze.sh` | `--log <file>`<br>`--top <N>`<br>`--out <dir>` | `top=10`<br>`out=./out` | `--log` | 0 | 2 | 1 | 0 |
| `check.sh`（⬜） | 无（PROPOSED：可选 `--quiet`） | — | — | 0 | 2 | 1 | 0 正常 / 1 有告警 |
| `deploy.sh`（⬜） | 无（PROPOSED：`--no-build`、`--timeout <s>`） | — | — | 0 | 2 | 1 | 0 |
| `tests/run-tests.sh` | `[m1\|m2\|m3...]` | `all` | — | — | — | — | 0 全过 / 1 有失败 |

约定（ACCEPTED）：

- 参数缺失、未知参数、值非法 → 打印 `usage` 到 **stderr**，`exit 2`。
- 依赖缺失、文件不可读、daemon 不可连 → `[ERROR] <步骤>: <原因>` 到 stderr，`exit 1`。
- 成功路径**不打印密码**；`init.sh` 只打印长度（`init.sh:115`）。
- `check.sh` 的 1 是"有告警"，不是"脚本坏了"——两个含义不同，cron 里要靠 `alert.log` 区分。

---

## 8 Compose 服务名与内部端口（PROPOSED，未实现）

| 项 | 建议值 | 依据 | 状态 |
|---|---|---|---|
| 文件名 | `compose.yml`（非 `docker-compose.yml`） | 课程 4.1 目录结构 | PROPOSED |
| 顶层字段 | 不写 `version:` | Compose V2 起废弃，写了告警 | PROPOSED |
| 服务名 | `web` | 必须等于 `.env` 的 `WEB_SERVICE`（ACCEPTED 值） | PROPOSED |
| 镜像 | `build: .` + `image: logops-web:${IMAGE_TAG}` | 保留 tag 才能回滚 | PROPOSED |
| 宿主端口 | `"${WEB_PORT}:${WEB_INNER_PORT}"` | 只暴露一个端口 | PROPOSED |
| 容器内端口 | `8080` | 必须等于 `conf/nginx.conf:36` 的 `listen` | ACCEPTED（M3 已定） |
| 网络 | 默认 bridge（不自定义） | 单服务无需自定义网络 | PROPOSED |
| db 服务 | 不建 | 见 1.2 非目标 | PROPOSED |

**验收命令**：`docker compose config >/dev/null` 无 warning；`docker compose ps` 显示 `(healthy)`。

---

## 9 卷挂载、路径与读写权限（PROPOSED）

### 9.1 两个挂载点

| 宿主路径 | 容器路径 | 读写 | 用途 |
|---|---|---|---|
| `./data/logs` | `/var/log/nginx` | **rw（必须）** | access/error 日志落盘 |
| `./out` | `/usr/share/nginx/html/report` | ro 可接受 | 浏览器看报告 |

### 9.2 日志挂载的四种方案（OPEN，D-05）

| 方案 | 写法 | 前提 | 代价 |
|---|---|---|---|
| A 挂整个目录（**建议**） | `./data/logs:/var/log/nginx` | 目录对容器 UID 可写 | 需处理 9.3 权限 |
| B 只挂单文件 | `./data/logs/access.log:/var/log/nginx/access.log` | **宿主文件必须预先存在**，否则 docker 建同名目录 → `Is a directory` | 不覆盖 error.log |
| C 改日志路径 | 改 `conf/nginx.conf` 的 `access_log` 到子目录 + 只挂子目录 | 需改 M3 文件 | 跨模块改动 |
| D 不落文件 | 保留 `/dev/stdout` 符号链接，用 logging driver 收集 | 需额外导出 | `analyze.sh` 不能直接读 |

**为什么必须有这一步**：官方镜像里 `/var/log/nginx/access.log` 是指向 `/dev/stdout` 的符号链接（`Dockerfile:28-29` 注释记录）；不挂载则 `data/logs/` 永远为空。挂载是**用宿主目录替换整个目录**，符号链接因此不再可见——不是"符号链接被删掉"。

**` :ro` 绝对不行**：只读挂载下 nginx `open()` 失败，容器启动即退出（风险 R11）。课程附录 A.3 的骨架里就写着 `:ro`，照抄必挂。

### 9.3 目录权限（OPEN，D-06）

写日志只要求"容器内 UID 对目录有写权限"，四条路：

| 做法 | 命令 | 评价 |
|---|---|---|
| 777（`init.sh:81` 现状） | `chmod 777 data/logs` | 能跑；**任何本机用户可写 → 可伪造访问记录** |
| chown 给容器 UID | `chown -R 101:101 data/logs` | 干净；换基础镜像要重来 |
| compose 指定宿主 UID | `user: "1000:1000"` | 可控；需同步 pid/temp_path 写权限 |
| 不落文件 | 方案 D | 绕开权限，改数据流 |

**ACCEPTED 事实**：`init.sh` 目前执行 `chmod 777`（第 81 行），失败只警告不退出。
**PROPOSED**：验收前评估是否改为 `chown 101:101`；若改，`init.sh` 需一行改动 + 一条测试。

### 9.4 日志与轮转的两套边界（ACCEPTED 的区分）

| 对象 | 写入者 | 大小由谁控制 | 本项目做法 |
|---|---|---|---|
| `/var/lib/docker/containers/*/*-json.log` | dockerd（容器 stdout/stderr） | `logging.options.max-size`/`max-file` | compose `logging:` 段 |
| `data/logs/access.log` | 容器内 nginx | **无人控制** | 宿主 logrotate 或 cron（选做 2，⬜） |

`LOG_MAX_SIZE` **不能**替代 access.log 的轮转。报告里把两者混为一谈会被直接问倒。

---

## 10 健康检查（M3 ACCEPTED / compose PROPOSED）

| 项 | 值 | 状态 |
|---|---|---|
| 探针命令 | `wget -q -O /dev/null http://127.0.0.1:8080/healthz \|\| exit 1` | ACCEPTED（`Dockerfile:39-40`） |
| `interval` | `10s` | ACCEPTED |
| `timeout` | `3s` | ACCEPTED |
| `start-period` | `5s` | ACCEPTED |
| `retries` | `3` | ACCEPTED |
| 探活路径 | `location = /healthz`，`access_log off`，返回 `200 "ok\n"` | ACCEPTED（`conf/nginx.conf:48-52`） |
| compose 里是否重复定义 healthcheck | 不重复（镜像已有 `HEALTHCHECK`，compose 无需再写） | PROPOSED |

三个概念必须分开（详见 implementation-guide 8.1）：healthcheck 只产出 healthy/unhealthy **标记**，不改变进程状态，**不会触发重启**；`restart:` 只在主进程退出时生效。

---

## 11 容器重启策略（PROPOSED）

| 项 | 建议 | 理由 |
|---|---|---|
| `restart` | `unless-stopped` | 开机/daemon 重启后自动拉起；手工 `stop` 后不会被强行复活（演示"停容器触发告警"时不添乱） |
| 是否配 `deploy.restart_policy` | 不配 | 那是 Swarm 语义，单机 compose 不生效 |
| unhealthy 是否自动重启 | 不自动 | compose 本身无此能力；需要外部机制，明确不做 |

---

## 12 `check.sh` 阈值与判定（D-10 ACCEPTED）

| 判定项 | 命令 | 告警条件 | 阈值来源 |
|---|---|---|---|
| 磁盘 | `df -P / \| awk 'NR==2{gsub(/%/,"",$5);print $5}'` | `> DISK_THRESHOLD`（默认 80） | `.env` |
| 内存 | `free \| awk '/Mem:/{printf "%d", $3/$2*100}'` | `> MEM_THRESHOLD`（默认 90） | `.env` |
| 容器 | `docker compose ps --status running \| grep -q "${WEB_SERVICE}"` | 不在 running | `.env` |
| 端口 | `ss -ltn \| grep -q ":${WEB_PORT} "` | 未监听 | `.env` |

| 项 | 规定 |
|---|---|
| 退出码 | 全部正常 0；**任一**告警 1 |
| 告警日志 | `data/logs/alert.log`，追加，格式 `ISO时间 类型 实测值 阈值` |
| 是否首错即退 | **否**：所有判定跑完再 exit，一次报全 |
| 是否读 `.env` | 是；缺失时用默认值并警告，不报错退出 |
| 自检要求 | 必须验证"告警分支真的执行过"：`docker stop` 后 exit 1 |

---

## 13 cron 调度（PROPOSED，D-14 待裁决）

| 任务 | 计划 | 产出 | 是否必做 |
|---|---|---|---|
| 定时巡检 | `*/5 * * * *` 调 `check.sh` | `alert.log` | 课程 M5 要求 → **必做** |
| 每天出报告 | `5 1 * * *` 调 `analyze.sh --out out/$(date +\%F)` | 每日 `report.md`/`summary.csv` | 项目目标①"每天自动出报告" → ❓待确认 |

写法约束（ACCEPTED）：

- 全部绝对路径；`cd <仓库根> &&` 开头；
- `%` 必须转义为 `\%`（crontab 里 `%` 是换行分隔符）；
- stdout/stderr 重定向到 `data/logs/cron-*.log`；
- 模板放 `conf/crontab`，安装方式写进 README（`crontab conf/crontab`），**不自动安装**（修改用户 crontab 属越权动作）。

---

## 14 `deploy.sh` 部署与回滚（PROPOSED）

### 14.1 五步流程

```text
1 前置校验：.env 存在 / docker daemon 可连 / WEB_PORT 未被占用
2 docker compose build（打 tag = IMAGE_TAG）
3 docker compose up -d
4 轮询 healthy：docker inspect --format '{{.State.Health.Status}}'，超时默认 90s
5 ./analyze.sh --log data/logs/access.log --out out  → 打印 http://localhost:${WEB_PORT}/
```

### 14.2 回滚定义（**不是删除卷**）

| 失败点 | 动作 | 禁止 |
|---|---|---|
| 前置校验失败 | 报错 exit 1，**不动任何容器** | — |
| build 失败 | 保留在跑的旧容器；报错 exit 1 | `down -v`、`system prune -a` |
| up 后不 healthy | `docker compose down --remove-orphans`（保留卷与 bind mount）；把 `docker logs --tail 100` 落到 `data/logs/deploy-fail.log`；exit 1 | `down -v` |
| analyze 失败 | **保留服务**（服务是好的），报"报告未生成"，exit 1 | 删容器 |
| 需退回上一版本 | 用上一个 `IMAGE_TAG` 重新 `up -d`；无旧 tag 则如实报"无法回滚，已停机" | 假装回滚成功 |

**依据**：`down -v` 删 named volume 且不可逆，却删不掉 bind mount 里的日志（见 implementation-guide 9.5）——既不能清干净，又会删库，所以绝不能作为回滚手段。

---

## 15 测试与验收标准

### 15.1 现有测试结构（ACCEPTED）

| 节 | 断言数 | 依赖 | 本轮状态 |
|---|---|---|---|
| M1 | 7 | docker daemon | 🟡 SKIP |
| M2 | 32 | 无 | ✅ 32/32 |
| M3 | 8 | docker build/run | 🟡 SKIP |
| 合计 | **47** | — | 可复现 32 |

**47 是 M1—M3 基线的断言数，不是项目的最终测试总数。** M4/M5 完成后各加一节，预期总数 ❓待定（建议 M4 ≥8、M5 ≥10）。

### 15.2 新增用例的硬要求（PROPOSED）

1. 每个模块交付必须带用例，**且覆盖"反向路径"**（缺参、依赖缺失、故障注入），只测 happy path 不算。
2. 修 bug 必须同时加一条能复现该 bug 的断言（否则 D-02/D-04 这类缺陷仍无覆盖）。
3. 断言必须能用一句话说清"期望 vs 实际"，`assert_eq "描述" "期望" "实际"` 三参数。
4. 不许把"报告内容对不对"只靠人眼看——`report.md` 的表头与列序要有断言。

### 15.3 验收清单 14 项（课程 8.1）与当前状态

| # | 验收项 | 判定标准 | 状态 | 缺口/证据 |
|---|---|---|---|---|
| 1 | 仓库可 clone | 无缺失文件，README 三条命令清晰 | ✅ | README 已从 TODO 改为三条命令（PR #20） |
| 2 | `init.sh` 幂等 | 连跑两次，第二次不报错不改 `.env` | ✅ | m1 7/7：二次执行 sha 不变 |
| 3 | 依赖检查 | 缺 docker 时明确提示 + exit 1 | ✅ | `init.sh` 依赖段 |
| 4 | `analyze.sh` 参数 | 缺参 exit 2、`--help` 可用 | ✅ | m2 5 条参数断言 |
| 5 | 指标正确 | 抽查 3 个与手工一致 | ✅ | 10 万行四类 89946/2911/5054/2089，合计 100.00% |
| 6 | 报表完整 | `report.md` 含 6 类、CSV 可被 Excel 打开 | ✅ | D-02 列序已修；CSV 1 表头 + 11 键 |
| 7 | 镜像可用 | `docker images` 可见、服务可访问 | ✅ | 73.7MB；`/` 200 |
| 8 | 非 root | `docker exec … whoami` 非 root | ✅ | 容器内 `whoami` = `nginx` |
| 9 | 健康检查 | `compose ps` 显示 healthy | ✅ | `Up (healthy)`；`/healthz` 200 |
| 10 | 数据持久化 | 重启后日志与报告仍在 | ✅ | m4「restart 后日志仍在」 |
| 11 | 巡检告警 | 停容器后 `check.sh` exit 1 + `alert.log` | ✅ | rc=1，alert.log 10→12 行 |
| 12 | 一键部署 | 从零到可访问 ≤ 10 分钟 | ✅ | 干净 clone 首次 14s / 复跑 8.7s |
| 13 | 讲解清楚 | 能说清三个取舍 | 🟡 | 材料齐（implementation-guide 11.3），需人练 |
| 14 | 组员应答 | 能回答自己模块的问题 | ⬜ | 依赖分工落地，12-04 测试后补 |

> 上表 ✅ 的读数取自 2026-12-04 12:20 的 WSL 实测（Ubuntu 26.04 / Docker 29.1.3 / Compose 2.40.3，仓库为 `rc1-integration` 的干净 clone）。逐条命令与期望输出见 `docs/team/2026-12-04-acceptance-checklist.md`。

---

## 16 决策表

> 状态含义见 0.2。`讨论人员` 与 `确认日期` 只有真实发生过的会议/PR 才能填；**没开过会就写"—"**，不得编造。

| 编号 | 议题 | 当前方案 | 状态 | 讨论人员 | 确认日期 | 理由 |
|---|---|---|---|---|---|---|
| D-00 | 文档冲突以谁为准 | 课程要求 → 本文件 → AGENTS.md → 协作方案 | **PROPOSED** | — | — | v2.0 写"以 AGENTS.md 为准"，会盖过课程要求，必须改；待规约会确认 |
| D-01 | `total_requests` 语义 | 方案 A：语义不变（非空行数），报告内新增"有效请求数"，百分比分母改用它 | **ACCEPTED** | Rose（lead 决策） | 2026-12-04 | 现状语义与词义不符；方案 A 不改 CSV 键名、不破坏既有断言；方案 B 追加 `valid_requests` 会破坏 11 行契约。实现：PR #15（`VALID=TOTAL-BAD`），坏行场景四类合计 100.00%，m2 43 项 |
| D-02 | 状态码分布表列错位 | 修 `analyze.sh` 的读取为 `read -r u cnt`，并加表头/首行断言 | **ACCEPTED** | lsy（修复）/ Rose（合并） | 2026-12-01 | 已验证缺陷：输出 `\| 3 \| 200 \| 2500.00% \|`。已由 PR #4 修复并加两条断言，m2 从 32 增至 34 |
| D-03 | 按小时是否按日期拆分 | 保持跨日期合并，但在报告注明"覆盖时段" | **ACCEPTED** | Rose（lead 决策） | 2026-12-04 | 拆分需改报告结构与 CSV 契约；注明成本最低。实现：PR #15（`calc_core` 按 `$4` 取真 min/max），跨天日志输出 `23/Nov 09:15 ~ 24/Nov 21:00` 且小时表仍合并 |
| D-04 | 峰值小时与小时表口径不一致 | 让 `calc_details` 的小时统计也只算可解析行（与 `calc_core` 对齐）；峰值同分时取小时数值最小者 | **ACCEPTED** | lsy（修复）/ Rose（合并） | 2026-12-01 | 已验证：表 `11:00=3` 而结论"10 点 2 次"，同一报告自相矛盾；同分规则不写死则 gawk/mawk 结果可能不同。已由 PR #5 修复并加断言 |
| D-05 | 日志挂载方案 | 方案 A：挂整个 `/var/log/nginx` 目录，rw | **PROPOSED** | — | — | B/C/D 各有前提与代价，A 一条挂载同时服务 analyze 与 logrotate |
| D-06 | 日志目录权限 | 保留 `chmod 777`，报告"不足与改进"里写明取舍；验收前评估改 `chown 101:101` | **PROPOSED** | — | — | 777 把权限问题换成安全问题，但改动最小、最不易在验收机翻车 |
| D-07 | URL 含空格导致字段错位 | 承认限制，不处理 | **OPEN** | — | — | nginx 默认百分号编码，实际风险低；处理需改 awk 解析逻辑（超出本轮范围） |
| D-08 | 服务名与容器内端口 | `web` / 8080 | **PROPOSED** | — | — | `WEB_SERVICE=web` 已在 `.env` 冻结，`listen 8080` 已在 M3 冻结，compose 只能对齐 |
| D-09 | 重启策略 | `unless-stopped` | **PROPOSED** | — | — | 兼顾"自动恢复"与"演示时可手工停机" |
| D-10 | check.sh 阈值 | 磁盘 80 / 内存 90，严格大于才告警 | **ACCEPTED** | Rose（lead 决策） | 2026-12-04 | 课程 4.2 给定数值，此处只冻结比较符与退出码。实现：PR #16（阈值只读 `.env`，缺失用默认值并警告；`>` 才告警），四项实测值均打印 |
| D-11 | cron 是否挂"每天出报告" | 挂（`5 1 * * *`） | **OPEN** | — | — | 课程 M5 只点名巡检；项目目标①要求"每天自动出报告"，两者不同任务 |
| D-12 | deploy.sh 回滚定义 | 停机 + 保留卷 + 报错；有旧 tag 才真回退 | **PROPOSED** | — | — | `down -v` 删库且删不掉 bind mount，不能作为回滚手段 |
| D-13 | 多阶段构建 | 不做，报告写"评估后收益为 0" | **PROPOSED** | — | — | 无构建期产物；<100MB 目标已由基础镜像达成（73.7MB，🟡旧记录） |
| D-14 | 12-07 是否为最终答辩日 | 按 12-07 排期，标注待确认 | **OPEN** | — | — | 课程 docx 与 requirements.md 均无具体日期，无法核实 |
| D-15 | 47 项是否为最终测试总数 | 否，M4/M5 各加一节 | **PROPOSED** | — | — | 47 = M1(7)+M2(32)+M3(8)，M4/M5 尚未实现 |
| D-16 | 选做项只做哪一个 | 一个都不做，改为在报告写"评估结论" | **PROPOSED** | — | — | v2.0 原定"只做多阶段构建"，经评估收益为 0；改做等于为做而做 |

---

## 17 变更规则

1. **ACCEPTED 条目**只能通过 PR 修改，且必须在第 16 章追加一行（新编号），不得就地改字。
2. **PROPOSED 转 ACCEPTED** 需要：规约会或技术协调会上有明确结论 + 至少 2 人知情 + 填 `讨论人员` 与 `确认日期`。
3. 任何模块实现与本文件不符时，**先报冲突，不擅自改实现或改契约**（协作方案 v2.1 第 4 章）。
4. 本文件与 `AGENTS.md`、协作方案、implementation-guide 出现矛盾时，以本文件为准，并当场改低层文档。
5. 本文件不写"计划中的证据"。没跑过的命令、没量过的体积、没开过的会，一律不写。
