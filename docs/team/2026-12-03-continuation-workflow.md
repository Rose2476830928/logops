# 续跑工作流：从 N1 到 rc1（2026-12-03 22:00 起）

> **用法**：新窗口第一句粘贴 §0 的提示词；本文件是唯一执行清单，不要再另开计划文档。
> **仓库根**：`D:/桌面/大三上/linux/logops`。PowerShell 5.1 不支持 `&&` 与反斜杠续行，统一用 Git Bash。

---

## 0 新窗口提示词（复制整段）

```text
你是 logops 项目的开发 agent。仓库根：D:/桌面/大三上/linux/logops（用 Git Bash cd 到这里）。

当前状态：分支 feat/n1-compose，工作区干净；N1（compose.yml + m4 测试节）已完成并推送；main=a1a00f6；docs 与 fix 分支待审；10 项裁决仍 0/10。
目标：在 12-04 12:00 前完成 M5（check.sh + conf/crontab + deploy.sh）、M2 收尾（D-01/D-03）、补齐 m1—m5 测试与 README，打出 rc1。

必读（按顺序）：AGENTS.md、docs/team/submission-spec.md、docs/team/dev-issues.md、docs/team/2026-12-03-continuation-workflow.md。

硬约束：不改 summary.csv 11 键与容器 8080；不 down -v；不 force push；作者不批不合；每个节点必须新增 1 条 DEV-NNN；没跑过的数字不写。

工作方式：
1. 按 workflow §3 的 P0—P8 推进，每次只做当前阶段。
2. 每满 30 分钟或每个阶段结束（先到者为准）做一次检查点：git status、HEAD、docker compose ps、curl 8080、bash -n/shellcheck、当前测试节输出。
3. 把检查点追加到 docs/team/2026-12-03-run-log.md，格式见 workflow §4；没有命令输出的检查点不算。
4. 落后或失败时按 workflow §5 的矩阵调整，不要默默延长时间。
5. 每个节点完成即提交并推送；停下等审核，不自行合并。

第一步：读 workflow §1/§8；跑 git status、docker compose ps、curl localhost:8080/；确认服务 healthy 后开始 P0，22:30 前完成第一个检查点。

每次回复先给三行：当前阶段 / 上一个检查点结论 / 下一步动作，再给命令。
```

---

## 1 状态快照（2026-12-03 21:55）

| 项 | 实际 |
|---|---|
| `origin/main` | `a1a00f6`，51 项测试全过（7/36/8） |
| 当前分支 | `feat/n1-compose`，干净，已推送；叠在 `docs/team-reset-1203` 上 |
| N1 | `compose.yml` + m4 测试节，**m4 11/11**；config rc=0、healthy、`/` 200、`/healthz` 200、access.log 有内容、restart 后仍在 |
| 服务 | 容器 `logops-web-1` 正在运行（m4 测试会 down，跑完记得 `up -d`） |
| 待审分支 | `docs/team-reset-1203`（3 个 docs 提交）、`fix/m4-gate`（门禁修复） |
| 决策 | 10 项 0 ACCEPTED；N1 用 D-05/08/09 建议值，合并前要落表 |
| Docker | Windows 29.4.0 / Compose 5.1.1；WSL Ubuntu 29.1.3 / Compose 2.40.3；`/mnt/d` 是 9p |
| 缺文件 | `check.sh`、`conf/crontab`、`deploy.sh`、`README` 三条命令、M2 D-01/D-03 |
| 误建分支 | `docs/team-reset-1202` 已删除（与 N1 同提交，无内容丢失） |

---

## 2 "脚本开发完整"的完成定义

**代码**：`compose.yml`、`check.sh`、`conf/crontab`、`deploy.sh` 四个文件存在且能跑；`analyze.sh` 的 D-01、D-03 修完；`README.md` 三条命令可照抄。

**测试**：`tests/run-tests.sh` 有 m1—m5 五节；`all` 的通过/失败/跳过数与退出码记录在案；m4 11 项、m5 至少 6 项、m2 ≥38 项（D-01/D-03 各加断言）。

**门禁 G1（rc1）**：

```bash
docker compose config >/dev/null            # rc=0 无 warning
docker compose up -d                        # rc=0
docker inspect -f '{{.State.Health.Status}}' $(docker compose ps -q web)   # healthy
wc -l data/logs/access.log                  # >0
./tests/run-tests.sh all                    # m1—m5 全过，记录三个数
./analyze.sh --log data/logs/access-sample.log --out /tmp/x   # 四类占比 100.00%
docker stop web && ./check.sh; echo $?      # 1，且 alert.log 新增
./deploy.sh                                  # 六步跑通，打印地址
```

**G2（12-04 18:00）**：6 份测试报告、14 项矩阵 ≥12 绿、P0 清零或有 owner+期限。
**G3（12-05 12:00）**：无 P0/P1、文档齐、`rc2-freeze` tag。

---

## 3 阶段计划（相对时间，从 22:00 起算）

| 阶段 | 时间盒 | 交付 | 出口判据 |
|---|---|---|---|
| P0 复位 | 0:00—0:15 | 确认分支/服务；建 run-log | `git status` 干净；`ps` healthy；run-log 第一行 |
| P1 N2 巡检 | 0:15—1:30 | `check.sh` 四项判定 | 服务正常 exit 0；四项都真的执行（打印实测值） |
| P2 N2 告警 | 1:30—2:15 | `alert.log` + 停容器告警 | `docker stop web` 后 exit 1，日志新增一行 |
| P3 N2 cron+测试 | 2:15—3:00 | `conf/crontab`、m5 测试节、DEV | `env -i` 可跑；m5 ≥6 项全过 |
| P4 N3 部署 | 3:00—4:45 | `deploy.sh` 六步 | 干净 clone 跑通，打印 URL |
| P5 N3 失败矩阵 | 4:45—5:30 | 四条失败路径、计时 | 四条 exit 1；`time` ≤10 分钟 |
| P6 N4 M2 | 5:30—7:00 | D-01 分母、D-03 覆盖时段 | 坏行场景占比 100.00%；两日期都出现；m2 ≥38 |
| P7 回归+rc1 | 7:00—7:45 | 全量 `all`、tag | G1 全绿；`rc1` 打好 |
| P8 文档+交接 | 7:45—8:15 | README 三条命令、run-log 收尾 | 照抄能跑；run-log 有最终结论 |

> 22:00 起算，P8 约在 06:15 结束；到 12-04 12:00 还有 5 小时缓冲。任何阶段超时，按 §5 处理，不顺延整体死线。

---

## 4 30 分钟检查点协议

**触发**：每满 30 分钟，或一个阶段结束，先到者为准。不许连续两个任务块不检查。

**固定命令**（在仓库根）：

```bash
date '+%F %T'
git status --short && git log -1 --oneline
docker compose ps --format '{{.Name}} {{.Service}} {{.Status}}'
curl -s -o /dev/null -w 'root=%{http_code}\n' http://localhost:8080/ || true
bash -n ./*.sh && shellcheck -x ./*.sh
./tests/run-tests.sh <当前节>; echo "rc=$?"
```

**写入** `docs/team/2026-12-03-run-log.md`，每条固定七行：

```markdown
## 23:00 检查点 3（P1）
- 分支/HEAD：feat/n1-compose / 4e1e91d
- 本轮计划：check.sh 四项判定写完
- 实际：磁盘/内存/端口已写，容器判定未接
- 证据：`./check.sh; echo $?` → 0；`docker compose ps` → healthy
- 偏差：容器判定缺 `--services`，+10 分钟
- 调整：下一块只补容器判定，不写 cron
- 下一步（≤30 分钟）：容器判定 + 停容器告警
```

**规则**：证据必须是命令 + 原始输出；没有证据写"未验证"；偏差必须写"加时/砍范围/换方案"三者之一。

---

## 5 动态调整矩阵

| 触发 | 判定 | 动作 |
|---|---|---|
| 落后 ≤15 分钟 | 正常 | 继续，下一检查点补回 |
| 落后 15—30 分钟 | 轻 | 砍文档措辞、报告美化；保住 G1 命令 |
| 落后 30—60 分钟 | 中 | 砍 m5 的真实 5 分钟 cron 等待，改 1 分钟临时 cron；砍 D-03 的两天样例，改单测断言 |
| 落后 >60 分钟 | 重 | 收缩到最小演示：M4 + check + deploy 正常路径 + D-01；D-03 与真实 cron 记入"未完成"，不假装 |
| 同一门禁连续失败 2 次 | 卡 | 停止加功能，20 分钟内只修门禁；仍失败则回退到上一个绿点并记录 DEV |
| Docker 不可用 | 环境 | Windows ↔ WSL 切换；WSL 用 ext4 副本，不在 `/mnt/d` 上跑挂载；记录 DEV |
| 决策未定 | 契约 | 按建议值写，PR 标"待 D-xx"，不合并；会上补 ACCEPTED 再合 |
| 测试改动冲突 | 协作 | 先合一个节，另一个 rebase；一节一个 PR |
| 服务起不来 | 运行 | `docker compose logs --tail 100 web`；先查端口 8080 与日志目录权限 |

**红线**：不为了赶时间删测试、不把 skip 写成 pass、不改 11 键 CSV、不 `down -v`。

---

## 6 节点任务卡

### 6.1 N2 `check.sh` + `conf/crontab`

1. `check.sh`：读 `.env`（缺失用默认值并警告）；四项判定全部跑完再退出；`ALERT=1`（不要 `((ALERT++))`，`set -e` 下返回 1 会中断）。
2. 磁盘 `df -P /`；内存 `free`；容器 `docker compose ps --status running --services | grep -qx "$WEB_SERVICE"`；端口优先 `ss -ltn`，没有 `ss` 用 `netstat -ano`/`docker port` 兜底。
3. `alert.log`：`data/logs/alert.log`，一行 `ISO [类型] 实测 x 阈值 y`。
4. `conf/crontab`：`@REPO@` 占位；`*/5 * * * * cd @REPO@ && ./check.sh >> data/logs/cron-check.log 2>&1`；日报行 `%` 转义。
5. m5 测试节：服务正常 exit 0；停容器 exit 1 + alert.log 新增；`env -i /bin/bash -c 'cd ... && ./check.sh'` 退出码一致。
6. 坑：容器名是 `logops-web-1`，service 名才是 `web`（DEV-005）；`ss` 在 Git Bash 不存在，用 WSL 跑。

### 6.2 N3 `deploy.sh`

1. 六步：前置（`.env`/daemon/端口）→ `build` → `up -d` → 轮询 `Health.Status` ≤90s → `curl /` + 等 `access.log` >0 → `analyze` → 打印 URL。
2. 失败：build 失败保留旧容器；不 healthy → `down --remove-orphans`（不带 `-v`）+ `deploy-fail.log`；analyze 失败保留服务。
3. 计时：干净 clone 上 `time ./deploy.sh`；冷启动与热启动分开记。
4. 坑：`up -d` 返回不代表 healthy；容器创建前 `docker inspect` 为空；`grep -q` 无匹配返回 1，别被 `set -e` 带走；端口检查用 `netstat` 兼容 Windows。

### 6.3 N4 M2 收尾

1. D-01：`VALID=$((TOTAL-BAD))`；报告头部加"有效请求数"；`pct` 分母改 `VALID`（`analyze.sh:215-218/225/237`）；CSV `total_requests` 不变。
2. D-03：`calc_core` 记首末 `$4`（`analyze.sh:90-117`）；报告头部加"覆盖时段"；小时表仍合并。
3. 测试：坏行场景四类占比 100.00%；两天日志报告出现两个日期且小时表仍合并；m2 从 36 加到 ≥38。

---

## 7 交付物清单

- 代码：`check.sh`、`conf/crontab`、`deploy.sh`、`compose.yml`、`analyze.sh`（改）、`README.md`。
- 测试：m1 7、m2 ≥38、m3 8、m4 11、m5 ≥6；`all` 记录三个数与退出码。
- 文档：`2026-12-03-run-log.md`（检查点）、每个节点 1 条 `DEV-NNN`、N1—N4 节点报告各 1 份（可 12-04 补）。
- 版本：`rc1` tag（12-04 12:00 前）。
- 提交：代码/测试/文档分开；推送后等非作者批准。

---

## 8 新窗口第一小时

1. `cd "D:/桌面/大三上/linux/logops"`；`git status -sb`；确认分支 `feat/n1-compose`。
2. `docker compose up -d`；`curl -s localhost:8080/` 应 200；`docker compose ps` 应 healthy。
3. 读 `AGENTS.md` → `submission-spec.md` → `dev-issues.md` → 本文件。
4. 建 `docs/team/2026-12-03-run-log.md`，写第一条检查点（P0）。
5. 22:30 前完成第二个检查点；之后每 30 分钟一次。
6. 先做 P1，不碰 N3；一个阶段一个提交。

---

## 9 常见故障（含 PowerShell）

| 现象 | 原因 | 处理 |
|---|---|---|
| `标记"&&"不是有效语句分隔符` | Windows PowerShell 5.1 不支持 `&&` | 用 Git Bash；或 `git switch main; git pull --ff-only`；或 `if ($?) { ... }` |
| `fatal: \: '\' is outside repository` | PowerShell 不认反斜杠续行 | 命令写一行；或用反引号 `` ` `` 续行 |
| `git stash pop` 无条目 | 上一次已 pop，改动已在分支上 | 不用再 pop；`git log` 确认提交在 |
| `nothing to commit` 但以为丢了 | 改动已提交在 `feat/n1-compose` | `git log --oneline -5` 核对；误建分支已删 |
| 8080 被占 | 其他容器/进程 | `netstat -ano` 查 8080 的 PID；`docker ps` 看占用 |
| m4 测试后服务停了 | 测试结尾 `compose down` | `docker compose up -d` |
| WSL 挂载权限错 | `/mnt/d` 是 9p | 用 Windows Docker，或把仓库复制到 WSL ext4 家目录 |
| `check.sh` 在 Git Bash 报缺 `ss`/`free` | Windows 没有这些命令 | 在 WSL Ubuntu 跑；Windows 只做 `bash -n`/`shellcheck` |

---

## 10 停止条件

- 打到 `rc1` tag，且 G1 全绿 → 进入 12-04 测试；
- 或到 12-04 12:00 → 停止加功能，按当时状态打 `rc1-partial` 并在 run-log 写清缺项；
- 或同一门禁连续失败 2 次且回退也失败 → 停，写清阻塞与最小可演示范围。

**不许**：把未跑过的写成通过、把 skip 写成 pass、把 `rc1-partial` 当 `rc1` 对外承诺。
