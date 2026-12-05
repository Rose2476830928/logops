# 测试手册（2026-12-04）

> **用途**：G2 分模块测试的统一作业指导书。每人照自己那一节执行，照第 6 节写报告，照第 7 节记问题。
> **效力**：测试步骤与记录格式以本文件为准；字段口径、退出码以 `docs/PROJECT_SPEC.md` 为准；命名与 PR 规则仍按 `docs/team/submission-spec.md`。
> **基线读数**：下文所有「期望值」来自 `rc1-integration`（`247f852`）2026-12-04 12:20 的 WSL 实测，**不是推断值**。
> **合并修复批次后**（`fix/m2-gz-detect` 等 5 个分支合入）：m2 由 43 → 48，总数由 82 → 87；分节为 m1 7 / m2 48 / m3 8 / m4 11 / m5 13。

---

## 1 测试范围

### 1.1 在范围内（六人分工，全部要跑）

| 模块 | 文件 | 负责人 | 必测项 | 判定依据 |
|---|---|---|---|---|
| M1 初始化 | `init.sh`、`.env.example` | yy（scripts-a） | 5 条（1.1—1.5） | 幂等、密码长度、退出码、不打印密码 |
| M2 分析 | `analyze.sh` | lsy（scripts-b） | 9 条（2.1—2.9）+ 4 条缺陷回归 | 六类指标、占比分母、覆盖时段、坏行 |
| M3 镜像 | `Dockerfile`、`conf/nginx.conf` | zy（container-image） | 5 条（3.1—3.5） | 非 root、8080、探活不写日志、`/report/` |
| M4 编排 | `compose.yml` | zy（container-image） | 7 条（4.1—4.7） | 卷读写方向、重启策略、健康检查不重复 |
| M5 部署 | `deploy.sh` | yy（scripts-a） | 4 条（5.8—5.11） | 六步、失败保留旧容器、不 healthy 才 down |
| M5 巡检 | `check.sh`、`conf/crontab` | rxa（ops-monitor） | 7 条（5.1—5.7） | 四项跑完、告警退出 1、阈值只读 `.env` |
| 框架与文档 | `tests/run-tests.sh`、`README.md` | zww（test-docs） | 全量 82 项 + 门禁 3 条 | 空节必须红、未知节名 exit 2 |
| 集成与合并 | 全仓库 | Rose（lead） | 干净 clone 复跑 + 合并后回归 | 见第 8 节 |

条目编号沿用 `docs/team/2026-12-04-acceptance-checklist.md` 第 3 节，**不要另编号**，否则对不上。

### 1.2 不在范围内（本轮不测，报告里不许写"已验证"）

| 不测的项 | 原因 | 报告里怎么写 |
|---|---|---|
| cron 真实周期（等 5 分钟看是否执行） | 时间成本高，只验模板语法与 `env -i` | 「未覆盖：真实周期」 |
| Windows 原生跑 m1/m3 | Windows 上退出会卡 Git Bash 的 safe-delete 包装 | 「未覆盖：仅 WSL 读数」 |
| 零镜像冷启动（无任何缓存的新机器） | 环境不具备 | 「未覆盖：只用热缓存 14s」 |
| URL 含未编码空格（D-07） | 契约已承认不处理 | 「已知边界，未测」 |
| 并发/压测 | 课程不要求 | 「未做」 |

### 1.3 三类测试，每类都要有记录

1. **正常路径**：按清单跑通，记录真实输出。
2. **异常路径（必红四条）**：只跑通不算测过，见第 3 节第 6 步。
3. **边界**：空日志、全坏行、跨天、`.gz`、`.GZ`、伪装的 `.gz`、目录当输入、`--top 0`。边界用例最容易暴露"退出码 0 但结果是假的"。

---

## 2 环境与准备

**逐行执行，一行一条命令，不要把两行粘成一行。** 第一步 `cd ~` 不能省：如果当前目录就在
`~/logops-t` 里，`rm -rf` 会把它连自己一起删掉，之后 shell 的 `getcwd()` 失效，
`git clone` 会出现“`Clone succeeded, but checkout failed`”，目录里只剩 `.git`。

```bash
# 1 先离开要删的目录（这一行必须有）
cd ~

# 2 删旧副本（在 ~ 下执行才安全）
rm -rf ~/logops-t

# 3 克隆测试基线（合并完成前用 test/baseline-1205，合并后用 main）
git clone -b test/baseline-1205 /mnt/d/桌面/大三上/linux/logops ~/logops-t

# 4 进目录并自检：必须看到 4 个脚本，只有 .git 说明第 3 步没成功
cd ~/logops-t
ls init.sh analyze.sh check.sh deploy.sh compose.yml

# 5 初始化 + 部署 + 全量 + 巡检
./init.sh
./deploy.sh
./tests/run-tests.sh all; echo "exit=$?"
./check.sh; echo "exit=$?"
```

**克隆自检（克隆后立刻做，别等跑到一半）**：

```bash
git -C ~/logops-t rev-parse --abbrev-ref HEAD    # 必须是 test/baseline-1205
ls ~/logops-t | wc -l                            # 正常 13（含 data/out/docs/tests/conf 五个目录）；只有 .git 一个 = 工作区没检出
```

若 `/mnt/d/.../logops` 这台机器上没有这个分支（`git -C /mnt/d/桌面/大三上/linux/logops branch --list 'test/*'` 为空），
说明那份副本是旧同步，改用 bundle：

```bash
git clone -b test/baseline-1205 /mnt/d/桌面/大三上/linux/logops-baseline.bundle ~/logops-t
```

| 前提 | 检查命令 | 不满足的表现 |
|---|---|---|
| 8080 空闲 | `ss -ltn \| grep :8080` 无输出 | 容器卡 `created`，deploy 90s 超时后 down |
| 日志目录可写 | `ls -ld data/logs` 为 `drwxrwxrwx` | 容器 `restarting`，`error.log` Permission denied |
| 在 Linux 侧跑 | `uname -s` 输出 `Linux` | `check.sh` 内存项跳过、`ss` 不存在 |
| Docker 可用 | `docker info --format '{{.ServerVersion}}'` | 只有 Client 段 = 引擎没起，不是没装 |
| 有日志可分析 | `ls -l data/logs/access.log` | 文件不存在 → `analyze.sh` 报 `[ERROR] 读取` 并退出 1（不是脚本坏了） |

**每条用例前的重置**（避免上一轮产物污染下一轮）：

```bash
docker compose down            # 不带 -v，卷与日志要留
rm -f out/report.md out/summary.csv
cp data/logs/access.log /tmp/access.bak 2>/dev/null || true
```

---

## 3 通用执行步骤（九步，每人一样）

| # | 步骤 | 命令/动作 | 完成标志 |
|---|---|---|---|
| 1 | 读契约 | 看 `PROJECT_SPEC.md` 对应章节 + 自己那份 `guides/<role>.md` | 能说出本条用例的期望值从哪来 |
| 2 | 建分支 | `git switch -c test/<role>-1204 rc1-integration` | 分支基于 `rc1-integration` |
| 3 | 跑基线 | `./tests/run-tests.sh all; echo "exit=$?"` | 86 通过 / 0 失败 / 1 跳过（共 87），rc=0；不是就停下来查环境 |
| 4 | 按清单执行 | 逐条跑第 1.1 节自己的条目 | 每条都有「命令 + 输出 + 退出码」 |
| 5 | 记录 | 边跑边填第 6 节模板第 3 节表格 | 不靠回忆补写 |
| 6 | 必红验证 | 见下框 | 四条都看到失败 |
| 7 | 静态检查 | `bash -n ./*.sh && shellcheck -x ./*.sh; echo "exit=$?"` | rc=0，告警数 0 |
| 8 | 写报告 | 复制第 6 节模板 | 文件 ≤120 行，问题在末尾集中 |
| 9 | 提 PR | `git push -u origin test/<role>-1204` → 开 PR 到 `rc1-integration` | 等人评审，**不自行合并** |

必红四条（跑不出红 = 测试无效）：

```bash
docker compose stop web && ./check.sh; echo $?            # 期望 1，alert.log 增行
./analyze.sh --log /nonexistent --out /tmp/x; echo $?     # 期望 1
./analyze.sh --top 0 --log tests/fixtures/tiny.log; echo $? # 期望 2
./tests/run-tests.sh m9; echo $?                          # 期望 2（未知节名）
```

> 注意：`cmd | tail` 的 `$?` 是 `tail` 的退出码，会把失败吞掉（DEV-009）。取退出码必须 `cmd > /tmp/o 2>&1; echo $?`，再 `cat /tmp/o`。

---

## 3.5 组长自查动线：按课程 7.2 的六步排练（lead 专用）

课程现场演示固定六步、缺一步扣分，所以**你的测试顺序不是按模块，而是按演示顺序**。在干净副本上从 clone 开始走一遍，每步记下读数：

```bash
# 副本分支：合并完成前用 test/baseline-1205（= rc1-integration + 五个修复），合并后用 main。
# 不要用 main：2026-12-04 的 main（a1a00f6）缺 check.sh / deploy.sh / compose.yml / conf/crontab，
# 克隆它会在第 4—6 步连续报 "No such file" 与 "no configuration file provided"（成员实测如此）。
# 第一行 cd ~ 不能省：站在 ~/logops-demo 里删它自己，会导致 clone 的 checkout 阶段失败，
# 目录里只剩 .git（2026-12-05 成员实测：sh: 0: getcwd() failed + Clone succeeded, but checkout failed）。
cd ~
rm -rf ~/logops-demo
git clone -b test/baseline-1205 /mnt/d/桌面/大三上/linux/logops ~/logops-demo
cd ~/logops-demo
ls init.sh analyze.sh check.sh deploy.sh compose.yml      # 五个都在才算克隆成功

# 第 3 步之前必须让数据就位：全新 clone 的 data/logs 只有 .gitkeep
awk 'BEGIN{
  srand(20261204);
  split("200 200 200 200 304 404 500", st, " ");
  split("/ /healthz /report/ /static/app.js /api/list", u, " ");
  for (i = 0; i < 100000; i++) {
    printf "10.0.%d.%d - - [04/Dec/2026:%02d:%02d:%02d +0800] \"GET %s HTTP/1.1\" %s %d \"-\" \"UA\"\n", int(i/250)%200, i%250, int(i/12)%24, i%60, (i*7)%60, u[int(rand()*5)+1], st[int(rand()*7)+1], int(rand()*5000)
  }
}' > data/logs/access.log
wc -l < data/logs/access.log        # 100000
```

| 步 | 动作（照课程 7.2 顺序） | 命令 | 期望读数 | 现场要讲的一句 |
|---|---|---|---|---|
| 1 | 打开仓库 | `git log --oneline -8`；`ls`；`sed -n '1,20p' README.md` | 提交信息是"模块 动词 对象"，README 三条命令可照抄 | 先讲四个脚本怎么分工，不先讲代码 |
| 2 | 跑两次 init | `./init.sh; echo $?; ./init.sh; echo $?` | 两次都 rc=0；第二次出现「已存在，跳过」，`.env` 的 `DB_PASSWORD` 前后一致（`md5sum .env`） | 幂等靠 `init.sh:104` 的 `if [[ -f "$ENV_FILE" ]]`，不是靠 `|| true` |
| 3 | 现场分析 | `./analyze.sh --log data/logs/access.log --out out` | rc=0；`out/report.md` 有 5 个 `##` 节（总览/TOP/状态码/5xx/按小时）+ 头部表，六类指标都指得到；`wc -l out/summary.csv` = 12 | 报一个数并当场复算 2xx：`awk '$9 ~ /^2/' data/logs/access.log \| wc -l`，与「2xx 成功」一致 |
| 4 | 一键部署 | `./deploy.sh` | 六步全过，打印 `http://localhost:8080/`；`docker compose ps` 为 `Up (healthy)` | 讲"等 healthy 是靠轮询 `docker inspect`，不是 `sleep 30`" |
| 5 | 制造故障 | `docker compose stop web && ./check.sh; echo $?` | **rc=1**；`tail -3 data/logs/alert.log` 有 `[容器] 实测 exited 阈值 running` | 讲"四项全跑完才退出，一次报全"；随后 `docker compose start web` 恢复 |
| 6 | 讲数据落在哪 | `docker inspect -f '{{json .Mounts}}' $(docker compose ps -q web)` | 两个 bind：`data/logs`→`/var/log/nginx`、`out`→`.../report` | 讲"日志卷必须 rw，报告卷才 ro；重启不丢是因为落在宿主目录" |

**两个现场易翻车的点**：

1. 课程原文第 5 步写 `docker stop web`，本项目容器名是 `<目录名>-web-1`，直接敲会 `No such container`。**用 `docker compose stop web`**，被问就说"用 compose 操作服务名，不依赖运行时生成的容器名"。
2. 部署前先确认 8080 没被别的容器占（`docker ps --format '{{.Names}} {{.Ports}}' | grep 8080`），否则第 4 步会卡到 90s 超时才失败。

```bash
# 排练完的收尾（不留现场垃圾）
docker compose down            # 不带 -v
rm -rf ~/logops-demo
```

---

## 4 各成员测试清单

### 4.1 yy — scripts-a（M1 + M5 部署）

- **范围**：1.1—1.5、5.8—5.11；`init.sh`、`deploy.sh`。
- **必跑**：

```bash
rm -rf /tmp/i && mkdir /tmp/i && cp init.sh .env.example /tmp/i/ && (cd /tmp/i && ./init.sh); echo $?
H1=$(sha256sum /tmp/i/.env); (cd /tmp/i && ./init.sh >/dev/null); H2=$(sha256sum /tmp/i/.env); [ "$H1" = "$H2" ]; echo $?
awk -F= '/^DB_PASSWORD=/{print length($2)}' /tmp/i/.env
./init.sh --help >/dev/null; echo $?; ./init.sh --bogus >/dev/null 2>&1; echo $?
time ./deploy.sh; echo $?
```

- **完成判定**：二次初始化 `.env` 的 sha256 不变；密码 16 位；`--help` 0、未知参数 2；部署六步全过且末两行是访问地址与报告地址。
- **必答**：① init 第二次为什么不动 `.env`；② deploy 每一步失败后，容器/卷/日志分别是什么状态。
- **重点看**：`deploy.sh` 第 5 步怎么确认"这次请求真的写进日志了"——只判"文件非空"会被上一轮日志骗过（历史日志未轮转时必然假绿）。

### 4.2 lsy — scripts-b（M2）

- **范围**：2.1—2.9 + D-01/D-02/D-03/D-04 回归 + `.gz/.GZ/伪装 .gz` 三个边界。
- **必跑**：

```bash
./analyze.sh --log tests/fixtures/tiny.log --top 2 --out /tmp/t2; echo $?
awk -F'|' '/^## 1 总览/,/^## 2/' /tmp/t2/report.md | awk -F'|' '$2 ~ /(2xx|3xx|4xx|5xx)/ {gsub(/[% ]/,"",$4); s+=$4} END {printf "%.2f\n", s}'
printf 'garbage line\n%s\n' "$(head -1 tests/fixtures/tiny.log)" > /tmp/b.log && ./analyze.sh --log /tmp/b.log --out /tmp/b; echo $?; grep unparsed /tmp/b/summary.csv
gzip -c tests/fixtures/tiny.log > /tmp/t.GZ && ./analyze.sh --log /tmp/t.GZ --out /tmp/gz; echo $?
cp tests/fixtures/tiny.log /tmp/fake.gz && ./analyze.sh --log /tmp/fake.gz --out /tmp/fk; echo $?
./analyze.sh >/dev/null 2>&1; echo $?; ./analyze.sh --log /tmp --out /tmp/x; echo $?
```

- **完成判定**：四类占比合计 `100.00`；坏行只进 `unparsed_lines`；`.GZ` 与明文 `summary.csv` 完全一致；伪装 `.gz` 必须 rc=1 且错误信息可读；目录当输入 rc=1；缺参数 rc=2。
- **必答**：① 四类占比为什么必须合计 100%，分母是什么；② 为什么"指标全 0 且 rc=0"比直接报错更危险。
- **重点看**：任何"退出码 0 但六项全 0"的输出都按失败记，不按通过记。

### 4.3 zy — container-image（M3 + M4）

- **范围**：3.1—3.5、4.1—4.7。
- **必跑**：

```bash
docker build -q -t logops-web:test . && docker images logops-web:test --format '{{.Size}}'
docker compose exec -T web whoami
docker compose config >/dev/null; echo $?
docker compose config | grep -A4 'target: /var/log/nginx' | grep -c read_only
docker compose config | grep -c healthcheck
curl -s localhost:8080/healthz >/dev/null; sleep 1; grep -c healthz data/logs/access.log
curl -s -o /dev/null -w '%{http_code}\n' localhost:8080/report/
```

- **完成判定**：镜像 <300MB 且注释里的体积与 `docker images` 实测一致（不一致按缺陷记）；容器内 `whoami` = `nginx`；`compose config` rc=0 且无 warning；日志卷 `read_only` 计数 0、报告卷 1；`compose config` 里 `healthcheck` 计数 0（探针由镜像提供）；`healthz` 不落访问日志。
- **必答**：① 日志卷为什么不能 `:ro`；② healthcheck 与 restart 各管什么。
- **重点看**：`compose.yml` 的日志卷若照抄 `:ro`，容器起不来但 `up -d` 仍然返回 0，`deploy.sh` 要到第 4 步才超时——记下这个"错误延迟暴露"的现象。

### 4.4 rxa — ops-monitor（M5 巡检 + crontab）

- **范围**：5.1—5.7。
- **必跑**：

```bash
./check.sh; echo $?
docker compose stop web && ./check.sh; echo $?; tail -n 2 data/logs/alert.log; docker compose start web
sed -i 's/^DISK_THRESHOLD=.*/DISK_THRESHOLD=0/' .env && ./check.sh; echo $?   # 测完改回 80
env -i /bin/bash -c "cd $PWD && ./check.sh"; echo $?
grep -cE '^[0-9*].*cd @REPO@ &&' conf/crontab; grep -c 'date +\\%F' conf/crontab
df -P . | awk 'NR==2{print $6, $5}'; df -P / | awk 'NR==2{print $6, $5}'
```

- **完成判定**：正常 rc=0 且四项都有实测值；停容器后 rc=1 且 `alert.log` 同时出现 `[容器]` 与 `[端口]`（四项跑完才退出）；阈值改 `.env` 立即生效；`env -i` 下 rc 与前台一致；crontab 两行都以 `cd @REPO@ &&` 开头、`%` 已转义。
- **必答**：① `alert.log` 一行长什么样；② cron 与交互环境的三处差异。
- **重点看**：磁盘判的是"仓库所在分区"还是"根分区"——两者不同盘时，磁盘告警会漏报（把这两条 `df` 的挂载点和百分比都记进报告）。

### 4.5 zww — test-docs（框架 + README）

- **范围**：全量 82 项、门禁 3 条、README 三条命令。
- **必跑**：

```bash
./tests/run-tests.sh all > /tmp/all.out 2>&1; echo $?; tail -2 /tmp/all.out
./tests/run-tests.sh m9 > /tmp/m9.out 2>&1; echo $?      # 期望 2
./tests/run-tests.sh m4 > /tmp/m4.out 2>&1; echo $?      # 已实现的节，期望 0
bash -n ./*.sh && shellcheck -x ./*.sh; echo $?
```

- **完成判定**：82/0/0 且 rc=0；未知节名 rc=2 并打印用法；任一句住"空节通过"的路径都不再存在；`shellcheck` 0 告警。
- **必答**：① 82 项怎么来的（m1 7 + m2 43 + m3 8 + m4 11 + m5 13；合入 12-04 修复批次后为 87 = m2 48）；② 空节为什么必须判失败。
- **重点看**：新增断言必须在旧代码上先红一次再变绿，报告里贴两次读数。

### 4.6 Rose — lead（集成与验收）

- **范围**：干净 clone 复跑、合并顺序、合并后回归、验收 14 项。
- **必跑**：`git clone -b rc1-integration …` 后跑第 2 节 5 条命令；每次合并后重跑 `./tests/run-tests.sh all` 并对比合并前的计数。
- **完成判定**：合并后计数只增不减；验收 14 项每项有读数来源；`docs/team/reports/` 六份报告齐全且格式一致。
- **不做**：不替成员写报告，不代替成员跑他们那份清单（否则"谁验的"无法追溯）。

---

## 5 记录要求（硬性）

| # | 规则 | 反例 |
|---|---|---|
| 1 | 每条用例一行：编号 / 命令 / 期望 / 实际 / 退出码 / 判定 | 只写"通过" |
| 2 | 命令必须可复制执行，路径写全 | 写"跑一下 deploy 就行" |
| 3 | 贴真实输出原文，不改写、不省略关键行 | 把 `[ALERT]` 改写成"报警了" |
| 4 | 退出码单独记录：`cmd > /tmp/o 2>&1; echo $?` | `cmd \| tail` 后取 `$?`（拿到的是 `tail` 的） |
| 5 | 失败现场保留：`cp out/report.md /tmp/fail-T-xxx.md` | 复跑覆盖后凭记忆描述 |
| 6 | 截图必须与命令同屏，命名 `YYYY-MM-DD-<role>-<item>.png` | 只截结论不截命令 |
| 7 | 时间戳用 `date -Is`，记开始与结束 | 写"下午测的" |
| 8 | 跳过项写 `SKIP` 并写原因，**不能**写成通过 | 内存测不了却写"内存正常" |
| 9 | 报告一个 PR 只放一份，≤120 行，全小写 ASCII 文件名 | `报告终稿.md` |
| 10 | 数字必须带命令与输入文件 | "大约 1.5 秒" |

**六种假绿**（看到就按失败记）：`Up` 但 `unhealthy`；`analyze` 指标全 0；报告数字是手填的；`exit 0` 但产物不存在；空节/未知节返回 0；只测了正常路径、告警分支从未执行过。

---

## 6 测试报告统一模板（复制即用）

文件名：`docs/team/reports/2026-12-04-test-<role>.md`；前五节与 `submission-spec.md` §3 的五个模块**同序同名**，第 6 节「问题清单」是本次新增的集中展示区，固定放最末。

````markdown
# 2026-12-04 测试报告 —— <role>（<姓名缩写>）

> 一句话结论：<范围> 共 <N> 条，通过 <a>、失败 <b>、跳过 <c>；发现 <d> 个问题，最严重的是 <T-role-01>。

## 1 功能认知
- 本阶段我负责：<模块、文件、清单编号>
- 我不碰什么：<别人的文件>
- 我判断该改/不该改：<一句判断 + 依据的文件:行号>

## 2 实现计划/测试计划
| # | 步骤 | 可复制命令 | 期望 | 依赖 |
|---|---|---|---|---|
| 1 | | | | |

## 3 问题/待协商（只放索引，详情见第 6 节）
| 编号 | 一句话 | 严重度 | 状态 |
|---|---|---|---|
| T-<role>-01 | <现象一句话> | P0/P1/P2 | OPEN |

## 4 验证证据
| 编号 | 用例 | 命令 | 期望 | 实际 | 退出码 | 判定 | 证据 |
|---|---|---|---|---|---|---|---|
| 2.1 | 六类指标齐全 | `grep -c '^## [1-5] ' out/report.md` | 5 | 5 | 0 | PASS | /tmp/o-21.txt |
| 2.2 | ... | ... | ... | ... | ... | FAIL(T-<role>-01) | /tmp/fail-T-01.md |

> 本表只放读数；失败行在「判定」列填问题编号，展开写在末尾第 6 节。

## 5 四类标注
| 交付物 | 标注 | 证据 |
|---|---|---|
| <文件/功能> | ①已验证 ②已实现未充分验证 ③尚未实现 ④设计待裁决 | <命令或报告位置> |

## 6 问题清单（本次发现，集中展示）
### T-<role>-01 <一句话标题>
- **现象**：<可观察到的错误行为，带数字>
- **复现**：
  ```bash
  <最小命令>
  ```
- **期望 vs 实际**：期望 `<值/退出码>`，实际 `<值/退出码>`
- **定位过程**：`<命令>` → `<关键输出>` → 定位到 `<文件:行号>`
- **根因分析**：
  - 直接原因：<哪一行代码/哪个判据错>
  - 触发条件：<什么输入/环境才暴露>
  - 系统性原因：<为什么测试没早发现、为什么评审没拦住>
  - 如果重来：<哪一步能拦住它>
- **影响范围**：<模块 / 是否会污染报告数字 / 是否影响验收项>
- **建议修复**：<改什么、怎么验、要不要加断言>
- **状态**：OPEN / 已修（提交 `<hash>`）/ 转 D-xx 待裁决

### T-<role>-02 <一句话标题>
（同上结构；没有第二个问题就删掉本节标题下多余内容，不许留空壳）
````

标注取值只有四个（①—④），与 `PROJECT_SPEC.md` 的 ACCEPTED / PROPOSED / OPEN 三态对应，不许自造词。

---

## 7 问题记录与原因分析规范

1. **编号**：`T-<role>-<n>`，n 从 1 递增、不复用；修完保留编号，状态改「已修（提交 hash）」。
2. **三段式起步**：现象 → 定位（用了什么命令看到根因）→ 修复。只有结论没有定位过程的问题不算记录。
3. **根因必须分三层**：直接原因（代码行）、触发条件（什么输入/环境）、系统性原因（测试缺口/评审缺口）。停在"手误""环境问题"的，退回重写。
4. **5 Why 至少问三层**，例：
   - 为什么报告数字是 0？→ 读到的是压缩包二进制。
   - 为什么按文本读？→ 只按 `.gz` 小写后缀判断。
   - 为什么没早发现？→ 用例只造了 `.gz`，没造 `.GZ`；断言只看退出码。
   - 为什么断言只看退出码？→ 模板缺"产物与期望值比对"这一列。
5. **严重度**：

| 级别 | 定义 | 处理 |
|---|---|---|
| P0 | 交付物错/缺失，或退出码撒谎（rc=0 结果是假的） | 当天修，阻塞合并 |
| P1 | 指定输入下结果错，但能被发现 | 本轮修，合并前回归 |
| P2 | 体验/可维护性/文档不一致 | 记 DEV 台账，可延后 |

6. **回填**：修完必须在同一条问题下补「修复提交 hash + 新增断言名 + 修复后读数」，三者缺一不算关闭。
7. **升级**：属于口径/契约争议（不是代码错）的，转 `D-xx` 记入 `PROJECT_SPEC.md` 决策表，按 OPEN 处理，不许在报告里当既成事实。

---

## 8 提交、评审与合并

| 动作 | 命令/操作 | 约束 |
|---|---|---|
| 建分支 | `git switch -c test/<role>-1204 rc1-integration` | 全小写 ASCII、≤40 字符 |
| 提交 | `git commit -m "test <模块> <动作> <对象>"` | 一个提交只做一件事 |
| 推送 | `git push -u origin test/<role>-1204` | 不 `--force` |
| 开 PR | base = `rc1-integration`，compare = 自己的分支 | 一个 PR 只一类文件 |
| 评审 | 指定 1 名非作者（分支保护要求） | 作者不批自己、不合自己 |
| 合并 | **等 lead 合并**，成员不点 Merge | 合并后删源分支 |

PR 描述四行：改了什么 / 为什么 / 怎么验（命令+读数）/ 风险与回滚。

---

## 9 自检清单（提 PR 前逐条打勾）

- [ ] 我那份清单的每一条都有「命令 + 输出 + 退出码」
- [ ] 必红四条我都看到过失败，且贴了读数
- [ ] 跳过项写的是 SKIP + 原因，没有冒充通过
- [ ] 报告 ≤120 行，六节齐全，问题全部集中在第 6 节并写了三层根因
- [ ] 问题编号连续、不复用；已修的填了提交 hash
- [ ] `bash -n` 与 `shellcheck -x` 都是 0
- [ ] 在干净 clone 上复跑过一遍，读数与报告一致
- [ ] PR 只碰我自己负责的文件，没夹带别人的改动
