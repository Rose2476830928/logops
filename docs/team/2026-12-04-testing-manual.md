# 团队部署与测试指南（2026-12-06 修订版）

> **读者**：全体组员。每人只读自己那一节，但第 1、2 章要都看一遍——部署跑不起来，后面测试全无意义。
> **用途**：在各自的机器（Linux 或 WSL）上把 `logops` 部署起来、按统一口径测试、按统一格式写报告。
> **效力**：测试步骤与记录格式以本文为准；字段口径与退出码以 `docs/PROJECT_SPEC.md` 为准；命名与提交规则按 `docs/team/submission-spec.md`。
> **基线**：分支 `test/baseline-1205`；代码基线 `a55e45d`（含 DEV-011 权限修复），之后的文档修订不影响测试读数。
> 全量 **87 项** = m1 7 + m2 48 + m3 8 + m4 11 + m5 13。
> 2026-12-06 复测：WSL（Linux 6.6 / Docker 29.1.3 / Compose 2.40.3）**87 通过 0 失败 0 跳过**；Windows Git Bash 86 通过 + 1 跳过（`env -i` 用例在最小 PATH 下 docker 不可见）。
> **本版取代** 2026-12-04 版测试手册，章节号已重排：报告结构在 §5、问题清单在 §6。

---

## 1 部署环境准备与依赖

### 1.1 系统要求

| 项 | 要求 | 检查命令 | 不满足的后果 |
|---|---|---|---|
| CPU / 内存 | 2 核 / 2 GB（最低 1 核 1 GB） | `nproc`；`free -m \| awk 'NR==2{print $2" MB"}'` | 1 GB 以下构建镜像时可能被 OOM kill |
| 磁盘空闲 | ≥10 GB 且仓库所在分区**已用 <80%** | `df -P . \| awk 'NR==2{print "已用 "$5"，可用 "$4}'` | 已用超 80% 会让磁盘巡检一上来就告警，正常路径测不了 |
| 操作系统 | Linux 或 WSL2（Ubuntu 20.04+） | `uname -s` 应为 `Linux` | Windows 原生 Git Bash 缺 `free`/`ss`，巡检有两项测不了 |
| 不要在 `/mnt/d` 上跑容器 | 仓库放在 ext4 家目录 | `pwd` 不以 `/mnt/` 开头 | 9p 挂载下容器写日志会 `Permission denied` |
| 空闲端口 | 8080 无监听 | `ss -ltn \| grep :8080` 无输出 | 容器起不来，`deploy.sh` 卡满 90s 才报错 |
| 账号权限 | 普通用户 + 在 `docker` 组 | `docker info >/dev/null && echo ok` | `permission denied` = 不在组，`sudo usermod -aG docker $USER` 后**重新登录** |

### 1.2 依赖清单

| 依赖 | 最低版本 | 检查命令 | 说明 |
|---|---|---|---|
| bash | 4.0（需要数组与 `[[ ]]`） | `bash --version \| head -1` | 脚本全部按 bash 写，不能用 `sh` 跑 |
| docker | 20.10 | `docker version --format '{{.Server.Version}}'` | 只看 Server 段；只有 Client 段说明引擎没起 |
| docker compose | v2（子命令形式） | `docker compose version --short` | 必须是 `docker compose`，不是 `docker-compose` |
| awk | 任意（gawk / mawk / busybox awk） | `awk --version \| head -1` 或 `awk -W version` | 指标计算全靠它，已验证三种实现结果一致 |
| gzip / od / stat / ss / df | 系统自带 | `command -v gzip od stat ss df` | `.gz` 读取、魔数判定、权限与端口判定用 |
| shellcheck | 0.7+（可选但提交前必跑） | `shellcheck --version` | 本机没有就 `sudo apt install shellcheck` |
| curl | 任意 | `curl --version \| head -1` | `deploy.sh` 第 5 步触发访问用 |

缺依赖时 `init.sh` 会 `exit 1` 并打印缺哪个，这是设计行为（课程 4.4 第 5 条：不许静默成功）。

**安装（Ubuntu/Debian，新机器照抄）**：

```bash
# Docker Engine + compose v2 插件（官方脚本；企业内网请改用发行版自带的 docker.io + docker-compose-v2）
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker "$USER"        # 必须重新登录（或 newgrp docker）才生效
# 其余依赖（od/stat/df 属 coreutils，ss 属 iproute2，free 属 procps）
sudo apt-get update && sudo apt-get install -y curl gzip mawk procps iproute2 shellcheck
# 安装后逐条确认
docker version --format '{{.Server.Version}}'; docker compose version --short; awk -W version 2>&1 | head -1
```

**离线机器**（拉不到 `nginx:1.27-alpine`）：在能联网的机器上导出，再拷过去导入。

```bash
docker pull nginx:1.27-alpine
docker save nginx:1.27-alpine | gzip > nginx-alpine.tgz     # 约 12MB
# 目标机
gunzip -c nginx-alpine.tgz | docker load
```

### 1.3 获取代码

**方式 A：从测试基线克隆（推荐，合并完成前都用这个）**

```bash
cd ~
rm -rf ~/logops-t
git clone -b test/baseline-1205 /mnt/d/桌面/大三上/linux/logops ~/logops-t
cd ~/logops-t
```

**方式 B：对方拿不到仓库目录时，用打包文件**

```bash
cd ~
rm -rf ~/logops-t
git clone -b test/baseline-1205 /mnt/d/桌面/大三上/linux/logops-baseline.bundle ~/logops-t
cd ~/logops-t
```

**第一行 `cd ~` 不能省**：如果你正站在 `~/logops-t` 里删它自己，shell 的当前目录会失效，
`git clone` 报 `sh: 0: getcwd() failed` 与 `Clone succeeded, but checkout failed`，目录里只剩 `.git`（2026-12-05 实测）。

**克隆后必须自检三条，别等跑到一半才发现**：

```bash
git rev-parse --abbrev-ref HEAD    # 必须输出 test/baseline-1205
ls | wc -l                         # 正常 13（含 data out docs tests conf 五个目录）
ls init.sh analyze.sh check.sh deploy.sh compose.yml   # 五个都必须列出来
```

任何一条不符就停下来重来，不要继续往下跑。

### 1.4 目录与权限前提

| 目录 | 用途 | 要求 |
|---|---|---|
| `data/logs/` | 容器写 `access.log`、`error.log`；巡检写 `alert.log` | 目录 777；已被容器写入的文件属主是 UID 101 |
| `out/` | `report.md`、`summary.csv`（容器只读挂载） | 可写即可 |
| `conf/` | `nginx.conf`、`crontab` 模板 | 只读使用 |

`init.sh` 会把 `data/logs` 设为 777、把该目录下属于自己的 `*.log` 设为 666；
`deploy.sh` 若发现日志文件属主不是 101 且无 other 写位，会就地改成 666 并打印 `[WARN]`。
`data/logs` 里出现 `-rw-r--r-- u147599` 的 `access.log` 是正常的，不需要你手工 `chmod`。

---

## 2 部署步骤与配置要点

### 2.1 四步部署（照抄可跑）

```bash
cd ~/logops-t

# 1 初始化：查依赖、建目录、生成 .env（幂等）
./init.sh

# 2 准备数据：全新 clone 的 data/logs 只有 .gitkeep，必须先有日志
awk 'BEGIN{
  srand(20261204);
  split("200 200 200 200 304 404 500", st, " ");
  split("/ /healthz /report/ /static/app.js /api/list", u, " ");
  for (i = 0; i < 100000; i++) {
    printf "10.0.%d.%d - - [04/Dec/2026:%02d:%02d:%02d +0800] \"GET %s HTTP/1.1\" %s %d \"-\" \"UA\"\n", int(i/250)%200, i%250, int(i/12)%24, i%60, (i*7)%60, u[int(rand()*5)+1], st[int(rand()*7)+1], int(rand()*5000)
  }
}' > data/logs/access.log
wc -l < data/logs/access.log        # 必须 100000

# 3 部署：前置校验 → build → up → 等 healthy → 触发访问 → 出报告
./deploy.sh

# 4 验证：全量 + 巡检
./tests/run-tests.sh all; echo "exit=$?"
./check.sh; echo "exit=$?"
```

**期望读数**（2026-12-05 实测，Linux/WSL）：

| 步骤 | 读数 |
|---|---|
| `init.sh` 第一次 | rc=0，生成 `.env`，`DB_PASSWORD` 16 位 |
| `init.sh` 第二次 | rc=0，打印「已存在，跳过」，`.env` 的 `md5sum` 前后一致 |
| `deploy.sh` | rc=0，首次约 14—27s，末两行是访问地址与报告地址 |
| 浏览器 `/` 与 `/report/` | 均返回 200 |
| `run-tests.sh all` | 87 项：Linux 87 通过；Windows 86 通过 + 1 跳过（`env -i`） |
| `check.sh` | rc=0，四项都有实测值 |

### 2.2 `.env` 配置项（全部来自 `.env.example`）

| 键 | 默认 | 作用 | 改了会怎样 |
|---|---|---|---|
| `WEB_PORT` | 8080 | 宿主端口 | 只改这里，脚本与 nginx.conf 都不动 |
| `WEB_INNER_PORT` | 8080 | 容器内端口 | 与 `conf/nginx.conf` 的 `listen` 必须一致 |
| `WEB_SERVICE` | web | compose 服务名 | 巡检用它找容器，不要改 |
| `IMAGE_TAG` | 1.0 | 镜像标签 | 用于 compose 的 `image:` |
| `DISK_THRESHOLD` | 80 | 磁盘告警阈值（%） | 严格大于才告警 |
| `MEM_THRESHOLD` | 90 | 内存告警阈值（%） | 同上 |
| `LOG_MAX_SIZE` | 10m | docker 日志单文件上限 | **不管** `access.log`，别指望它轮转 |
| `LOG_MAX_FILE` | 3 | docker 日志文件个数 | 同上 |
| `DB_PASSWORD` | 随机 16 位 | 仅对齐 M1 表述 | 无消费者，不要写进脚本或镜像 |

**硬约束**：任何密码与端口不得硬编码进脚本或镜像（课程 4.4 第 2 条，违反即不合格）。

### 2.3 四个配置要点（也是答辩最常问的）

1. **日志卷必须可写**。`./data/logs:/var/log/nginx` 若写成 `:ro`，nginx 启动时 `open()` 失败直接退出，
   而 `docker compose up -d` 仍然返回 0——错误要到 `deploy.sh` 等 healthy 时才暴露。
2. **healthcheck 只在镜像里定义一次**（`Dockerfile` 的 `HEALTHCHECK`，打 `/healthz`），`compose.yml` 不再重复。
   重复定义会让 `docker compose config` 出现两处探针，排查时容易看错。
3. **探活不能污染统计**。`/healthz` 在 `conf/nginx.conf` 里配了 `access_log off`，否则每分钟 6 次探活会把
   `total_requests` 抬高一截，报告数字失真。
4. **`logging max-size` 管不住 `access.log`**。它只约束 dockerd 写的 json 日志；`access.log` 是 bind mount
   到宿主目录的文件，要轮转得靠宿主的 logrotate 或 cron（选做项 2）。

### 2.4 部署失败对照表（现象 → 原因 → 动作）

| 现象 | 原因 | 动作 |
|---|---|---|
| `sh: 0: getcwd() failed` + `Clone succeeded, but checkout failed` | 在要删的目录里删了它自己 | `cd ~` 后重新 clone |
| `[ERROR] 前置: 日志文件 … 属主 1000、权限 644` | 旧版脚本的拦截；新版已自动改 666 | 升级到基线 `a55e45d` 之后重跑 |
| `no configuration file provided: not found` | 不在仓库根目录，或没有 `compose.yml` | `cd` 到含 `compose.yml` 的目录 |
| `invalid proto:` + `WEB_PORT variable is not set` | 还没跑 `init.sh`，没有 `.env` | 先 `./init.sh`，再 `docker compose …` |
| 容器 `restarting`，`deploy.sh` 等满 90s | 日志目录/文件不可写，nginx 起不来 | 看 `docker compose logs web` 的 `Permission denied` |
| `failed to bind host port 0.0.0.0:8080` | 8080 被别的容器/进程占用 | `docker ps --format '{{.Names}} {{.Ports}}'` 找到后停掉，或改 `.env` 的 `WEB_PORT` |
| `analyze.sh` 报 `[ERROR] 读取: 日志文件不存在` | 没做第 2 步（准备数据） | 生成 `data/logs/access.log` 或先跑 `deploy.sh` |
| `docker inspect requires at least 1 argument` | `docker compose ps -q web` 为空 = 容器没起 | 先解决容器起不来的问题 |

---

## 3 测试范围与用例组织

### 3.1 在范围内 / 不在范围内

**在范围内**（每人必须跑完自己那部分，见 §3.4）：

| 模块 | 文件 | 必测项 |
|---|---|---|
| M1 初始化 | `init.sh`、`.env.example` | 幂等、密码长度、退出码、不打印密码 |
| M2 分析 | `analyze.sh` | 六类指标、占比分母、覆盖时段、坏行、`.gz` 三种边界 |
| M3 镜像 | `Dockerfile`、`conf/nginx.conf` | 非 root、8080、探活不写日志、`/report/` |
| M4 编排 | `compose.yml` | 卷读写方向、端口、重启策略、healthcheck 不重复 |
| M5 巡检 | `check.sh`、`conf/crontab` | 四项跑完、告警退出 1、阈值只读 `.env`、cron 环境一致 |
| M5 部署 | `deploy.sh` | 六步、失败保留旧容器、不 healthy 才 down |
| 框架文档 | `tests/run-tests.sh`、`README.md` | 全量 87 项、空节必须红、README 三条命令 |

**不在范围内**（报告里写「未覆盖」，不许写「已验证」）：

| 不测项 | 原因 | 报告怎么写 |
|---|---|---|
| cron 真实 5 分钟周期 | 时间成本高，只验模板语法与 `env -i` | 「未覆盖：真实周期」 |
| 零镜像冷启动 | 环境不具备，只测了热缓存 | 「未覆盖：只用热缓存」 |
| URL 含未编码空格（D-07） | 契约已承认不处理 | 「已知边界，未测」 |
| 并发 / 压测 | 课程不要求 | 「未做」 |

### 3.2 用例编号与归属

- 用例编号**沿用** `docs/team/2026-12-04-acceptance-checklist.md` 第 3 节（1.1—5.11），**不要另编号**，否则对不上。
- 测试发现的问题编号用 `T-<role>-<n>`（如 `T-scripts-b-3`），n 从 1 递增、不复用。
- 口径争议（不是代码错）转 `D-xx`，记入 `PROJECT_SPEC.md` 决策表，按 OPEN 处理。

### 3.3 三类测试，缺一类不算测过

1. **正常路径**：按清单跑通，记录真实输出与退出码。
2. **异常路径（必红四条）**：只跑通不算测过，必须看到失败。

```bash
docker compose stop web && ./check.sh; echo $?              # 期望 1，alert.log 增行
./analyze.sh --log /nonexistent --out /tmp/x; echo $?       # 期望 1
./analyze.sh --top 0 --log tests/fixtures/tiny.log; echo $? # 期望 2
./tests/run-tests.sh m9; echo $?                            # 期望 2（未知节名）
```

3. **边界**：空日志、全坏行、跨天、`.gz`、`.GZ`、伪装成 `.gz` 的明文、目录当输入、`--top 0`。
   边界最容易暴露「退出码 0 但结果是假的」。

### 3.4 各人必跑清单

> 执行前先跑一遍基线（§4.1），不是 87 项就先修环境。

**yy — scripts-a（M1 + M5 部署）**

```bash
rm -rf /tmp/i && mkdir /tmp/i && cp init.sh .env.example /tmp/i/ && (cd /tmp/i && ./init.sh); echo $?
H1=$(sha256sum /tmp/i/.env); (cd /tmp/i && ./init.sh >/dev/null); H2=$(sha256sum /tmp/i/.env); [ "$H1" = "$H2" ]; echo $?
awk -F= '/^DB_PASSWORD=/{print length($2)}' /tmp/i/.env
./init.sh --help >/dev/null; echo $?; ./init.sh --bogus >/dev/null 2>&1; echo $?
time ./deploy.sh; echo $?
```

- 判定：二次初始化 `.env` 的 sha256 不变；密码 16 位；`--help` 0、未知参数 2；部署六步全过、末两行为两个地址。
- **必答**：① init 第二次为什么不动 `.env`，哪一行保证的；② deploy 每步失败后，容器/卷/日志各是什么状态。
- 重点：`deploy.sh` 第 5 步靠「行数比基线增长」确认请求真的落盘，只判「文件非空」会被上一轮日志骗过。

**lsy — scripts-b（M2）**

```bash
./analyze.sh --log tests/fixtures/tiny.log --top 2 --out /tmp/t2; echo $?
awk -F'|' '/^## 1 总览/,/^## 2/' /tmp/t2/report.md | awk -F'|' '$2 ~ /(2xx|3xx|4xx|5xx)/ {gsub(/[% ]/,"",$4); s+=$4} END {printf "%.2f\n", s}'
printf 'garbage line\n%s\n' "$(head -1 tests/fixtures/tiny.log)" > /tmp/b.log && ./analyze.sh --log /tmp/b.log --out /tmp/b; echo $?; grep unparsed /tmp/b/summary.csv
gzip -c tests/fixtures/tiny.log > /tmp/t.GZ && ./analyze.sh --log /tmp/t.GZ --out /tmp/gz; echo $?
cp tests/fixtures/tiny.log /tmp/fake.gz && ./analyze.sh --log /tmp/fake.gz --out /tmp/fk; echo $?
./analyze.sh >/dev/null 2>&1; echo $?; ./analyze.sh --log /tmp --out /tmp/x; echo $?
```

- 判定：四类占比合计 `100.00`；坏行只进 `unparsed_lines`；`.GZ` 与明文 `summary.csv` 完全一致；伪装 `.gz` rc=1 且错误可读；目录当输入 rc=1；缺参 rc=2。
- **必答**：① 四类占比为什么必须合计 100%，分母是什么；② 为什么「指标全 0 且 rc=0」比直接报错更危险。
- 重点：任何「退出码 0 但六项全 0」按失败记，不按通过记。

**zy — container-image（M3 + M4）**

```bash
docker build -q -t logops-web:test . && docker images logops-web:test --format '{{.Size}}'
docker compose exec -T web whoami
docker compose config >/dev/null; echo $?
docker compose config | grep -A4 'target: /var/log/nginx' | grep -c read_only
docker compose config | grep -c healthcheck
curl -s localhost:8080/healthz >/dev/null; sleep 1; grep -c healthz data/logs/access.log
curl -s -o /dev/null -w '%{http_code}\n' localhost:8080/report/
```

- 判定：镜像 <300MB（实测 73.7MB）；`whoami` = `nginx`；`compose config` rc=0；日志卷 `read_only` 计数 0、报告卷计数 1；`compose config` 里 `healthcheck` 计数 0（探针在镜像里）；`healthz` 不落访问日志。
- **必答**：① 日志卷为什么不能 `:ro`；② healthcheck 与 `restart` 各管什么、为什么 `unhealthy` 不会触发重启。
- 重点：日志卷写成 `:ro` 时 `up -d` 仍返回 0，错误延迟到第 4 步才暴露——把这个「错误延迟」现象记进报告。

**rxa — ops-monitor（M5 巡检 + crontab）**

```bash
./check.sh; echo $?
docker compose stop web && ./check.sh; echo $?; tail -n 2 data/logs/alert.log; docker compose start web
sed -i 's/^DISK_THRESHOLD=.*/DISK_THRESHOLD=0/' .env && ./check.sh; echo $?   # 测完改回 80
env -i /bin/bash -c "cd $PWD && ./check.sh"; echo $?
grep -cE '^[0-9*].*cd @REPO@ &&' conf/crontab; grep -c 'date +\%F' conf/crontab
df -P . | awk 'NR==2{print $6, $5}'; df -P / | awk 'NR==2{print $6, $5}'
```

- 判定：正常 rc=0 且四项都有实测值；停容器后 rc=1，`alert.log` 同时出现 `[容器]` 与 `[端口]`（四项跑完才退出）；改 `.env` 阈值立即生效；`env -i` 下 rc 与前台一致；crontab 两行都以 `cd @REPO@ &&` 开头、`%` 已转义。
- **必答**：① `alert.log` 一行长什么样（`ISO [类型] 实测 x 阈值 y`）；② cron 与交互环境的三处差异（PATH、cwd、无 tty）。
- 重点：磁盘判的是仓库所在分区而不是根分区，把两条 `df` 的挂载点与百分比都记下来。

**zww — test-docs（框架 + README）**

```bash
./tests/run-tests.sh all > /tmp/all.out 2>&1; echo $?; tail -2 /tmp/all.out
./tests/run-tests.sh m9 > /tmp/m9.out 2>&1; echo $?      # 期望 2
./tests/run-tests.sh m4 > /tmp/m4.out 2>&1; echo $?      # 期望 0
bash -n ./*.sh && shellcheck -x ./*.sh; echo $?
```

- 判定：87 项（Windows 86 + 1 skip）且 rc=0；未知节名 rc=2 并打印用法；`shellcheck` 0 告警。
- **必答**：① 87 项怎么来的（m1 7 + m2 48 + m3 8 + m4 11 + m5 13）；② 空节为什么必须判失败。
- 重点：新增断言必须在旧代码上先红一次再变绿，报告里贴两次读数。

**Rose — lead（集成与验收）**

- 按课程 7.2 的六步排练（见 §4.5），不是按模块顺序测。
- 每次合并后重跑 `./tests/run-tests.sh all`，计数只增不减。
- 不替成员写报告、不代跑他们那份清单，否则「谁验的」无法追溯。

---

## 4 测试执行与结果记录

### 4.1 执行前：先跑基线

```bash
./init.sh
./tests/run-tests.sh all; echo "exit=$?"
```

**期望 87 项**（Linux 87 通过 / Windows 86 通过 + 1 跳过）、rc=0。
不是这个数就先查环境（端口、权限、镜像缓存），**不要在这种状态下继续测自己的用例**，
否则会把环境问题记成代码缺陷。

### 4.2 每条用例前的重置

```bash
docker compose down                  # 不带 -v，卷与日志要留
rm -f out/report.md out/summary.csv
cp data/logs/access.log /tmp/access.bak 2>/dev/null || true
```

### 4.3 记录要求（硬性十条）

| # | 规则 | 反例 |
|---|---|---|
| 1 | 每条用例一行：编号 / 命令 / 期望 / 实际 / 退出码 / 判定 | 只写「通过」 |
| 2 | 命令必须可复制执行，路径写全 | 写「跑一下 deploy 就行」 |
| 3 | 贴真实输出原文，不改写、不省略关键行 | 把 `[ALERT]` 改写成「报警了」 |
| 4 | 退出码单独记录：`cmd > /tmp/o 2>&1; echo $?` | 管道接了 `tail` 再取 `$?`（拿到的是 `tail` 的） |
| 5 | 失败现场保留：`cp out/report.md /tmp/fail-T-xxx.md` | 复跑覆盖后凭记忆描述 |
| 6 | 截图与命令同屏，命名 `YYYY-MM-DD-<role>-<item>.png` | 只截结论不截命令 |
| 7 | 时间戳用 `date -Is`，记开始与结束 | 写「下午测的」 |
| 8 | 跳过项写 `SKIP` + 原因，**不能**写成通过 | 内存测不了却写「内存正常」 |
| 9 | 一份报告 ≤120 行，全小写 ASCII 文件名 | `报告终稿.md` |
| 10 | 数字必须带命令与输入文件 | 「大约 1.5 秒」 |

### 4.4 六种假绿（看到就按失败记）

1. `docker compose ps` 显示 `Up` 但 `(unhealthy)`；
2. `analyze.sh` 退出 0 但六项指标全 0（典型：日志是二进制或空文件）；
3. 报告里的数字是手填的，不是命令产物；
4. `exit 0` 但 `out/report.md` / `summary.csv` 不存在；
5. 空节或未知节名返回 0；
6. 只测了正常路径，告警分支从未执行过。

### 4.5 组长排练：按课程 7.2 的六步（不是按模块）

| 步 | 动作 | 命令 | 期望读数 |
|---|---|---|---|
| 1 | 打开仓库 | `git log --oneline -8`；`ls`；`sed -n '1,20p' README.md` | 提交信息是「模块 动词 对象」，README 三条命令可照抄 |
| 2 | 跑两次 init | `./init.sh; echo $?; md5sum .env; ./init.sh; echo $?; md5sum .env` | 两次 rc=0，两个 md5 相同 |
| 3 | 现场分析 | `./analyze.sh --log data/logs/access.log --out out` | rc=0；5 个 `##` 节；`wc -l out/summary.csv` = 12 |
| 4 | 一键部署 | `./deploy.sh` | rc=0，打印 `http://localhost:8080/`；`compose ps` 为 `Up (healthy)` |
| 5 | 制造故障 | `docker compose stop web && ./check.sh; echo $?` | rc=1，`alert.log` 新增 `[容器]` 行 |
| 6 | 讲数据落在哪 | `docker inspect -f '{{json .Mounts}}' $(docker compose ps -q web)` | 两个 bind：`data/logs`、`out` |

**两个现场易翻车的点**：

1. 课程原文第 5 步写 `docker stop web`，本项目容器名是 `<目录>-web-1`，直接敲会 `No such container`。
   用 `docker compose stop web`，被问就说「用 compose 操作服务名，不依赖运行时生成的容器名」。
2. 部署前确认 8080 没被占（`docker ps --format '{{.Names}} {{.Ports}}'`），否则第 4 步卡满 90s。

---

## 5 测试报告的标准结构与内容要求

### 5.1 命名与长度

- 路径：`docs/team/reports/2026-12-0X-test-<role>.md`（全小写 ASCII，`role` 用分工里的短名）。
- 长度 ≤120 行；一个 PR 只放这一份报告。
- 前五节与 `submission-spec.md` §3 的五个模块**同序同名**；问题清单固定作为**最后一节**。

### 5.2 骨架（复制即用）

````markdown
# 2026-12-0X 测试报告 —— <role>（<姓名缩写>）

> 一句话结论：<范围> 共 <N> 条，通过 <a>、失败 <b>、跳过 <c>；发现 <d> 个问题，最严重的是 <T-role-01>。

## 1 功能认知
**我负责的模块**：<模块 + 文件 + 清单编号>
**它在整条链里的位置**：<上游给什么输入 / 下游谁消费它的输出>
**实现思路（3—5 步，带行号）**：
1. <先做什么> —— `文件:行号`
2. <再做什么> —— `文件:行号`
**关键决策（≥1 条，必须写被你否掉的方案）**：
- 选了 <A>，没选 <B>；因为 <理由 + 证据>。
**我判断该改 / 不该改**：<一句判断 + 依据的文件:行号>
**我不碰什么**：<别人的文件与原因>

## 2 测试计划
| # | 步骤 | 可复制命令 | 期望 | 依赖 |
|---|---|---|---|---|
| 1 | | | | |

## 3 问题索引（详情见第 6 节）
| 编号 | 一句话 | 严重度 | 状态 |
|---|---|---|---|
| T-<role>-01 | <现象一句话> | P0/P1/P2 | OPEN |

## 4 验证证据
| 编号 | 用例 | 命令 | 期望 | 实际 | 退出码 | 判定 | 证据 |
|---|---|---|---|---|---|---|---|
| 2.1 | 六类指标齐全 | `grep -c '^## [1-5] ' out/report.md` | 5 | 5 | 0 | PASS | /tmp/o-21.txt |
| 2.2 | <用例> | <命令> | <期望> | <实际> | <码> | FAIL(T-<role>-01) | /tmp/fail-T-01.md |

## 5 四类标注
| 交付物 | 标注 | 证据 |
|---|---|---|
| <文件/功能> | ①已验证 ②已实现未充分验证 ③尚未实现 ④设计待裁决 | <命令或报告位置> |

## 6 问题清单（集中展示）
### T-<role>-01 <一句话标题>
- **现象**：<可观察到的错误行为，带数字>
- **复现**：<最小命令>
- **期望 vs 实际**：期望 `<值/退出码>`，实际 `<值/退出码>`
- **定位过程**：`<命令>` → `<关键输出>` → 定位到 `<文件:行号>`
- **根因（三层）**：
  - 直接原因：<哪一行代码/哪个判据错>
  - 触发条件：<什么输入或环境才暴露>
  - 系统性原因：<为什么测试没早发现、为什么评审没拦住>
- **如果重来**：<哪一步能拦住它>
- **影响范围**：<模块 / 是否污染报告数字 / 是否影响验收项>
- **建议修复**：<改什么、怎么验、要不要加断言>
- **状态**：OPEN / 已修（提交 `<hash>`）/ 转 D-xx
````

### 5.3 第 1 节「功能认知」是重点，按这四件写

这节不是自我介绍，是**证明你懂自己那部分**。课程 7.3 的提问全从这里出，缺一项就会被问住。

| 要素 | 必须写到什么程度 | 不合格的样子 |
|---|---|---|
| **模块职责** | 一句话说清「给什么输入、产出什么、谁消费」，并指出上下游接口 | 「我负责 analyze.sh」 |
| **实现思路** | 3—5 步，每步带 `文件:行号`，能照着复述执行顺序 | 「用 awk 统计日志」 |
| **关键决策** | ≥1 条「选了 A 没选 B」，附理由与验证证据 | 「按需求实现」 |
| **问题与解决** | ≥1 条自己踩过的坑，现象→定位→根因→修复→断言 | 「没遇到问题」 |

**参考写法（M2 示例，可照此改自己的）**：

- 模块职责：`analyze.sh` 读 nginx combined 日志，产出 `report.md`（给人看）与 `summary.csv`（给 Excel 看）；
  上游是 nginx 写的 `access.log`，下游是 `/report/` 静态托管与 `deploy.sh` 的第 6 步。
- 实现思路：① `usage()` 与 `case` 解析三个参数（`:27`、`:57-65`）；② `setup_reader` 判 gzip 魔数选读取器（`:84`）；
  ③ `calc_core` 一次扫描算出九个数（`:107`）；④ `calc_details` 出明细（`:161`）、`write_report`（`:237`）与 `write_csv`（`:312`）落盘。
- 关键决策：占比分母用「有效请求数」而不是「总行数」；没选「改 `total_requests` 语义」，因为那会破坏
  `summary.csv` 的 11 键契约。证据：坏行场景四类合计 100.00%，旧口径只有 50.00%。
- 问题与解决：`.GZ` 被当文本读导致六项全 0 但 rc=0；根因是只认小写后缀；改成先读两字节判 `1f8b`；
  新增 4 条断言，其中 3 条在旧代码上实测变红（第 4 条只看退出码，旧代码也返回 1，所以补了「报错可读」那条）。

### 5.4 四类标注（不许自造词）

| 标注 | 含义 | 对应契约状态 |
|---|---|---|
| ① 已验证 | 有命令、有输出、有退出码，可复现 | ACCEPTED |
| ② 已实现但未充分验证 | 代码在，但只测了部分路径/环境 | 部分覆盖 |
| ③ 尚未实现 | 明确没做 | — |
| ④ 设计待裁决 | 口径有争议，等决策 | OPEN |

### 5.5 问题清单：写不到三层根因的退回重写

- 编号 `T-<role>-<n>`，n 从 1 递增、不复用；修完保留编号，状态改「已修（hash）」。
- 三段式起步：现象 → 定位（用了什么命令看到根因）→ 修复。只有结论没有定位过程的不算记录。
- 根因必须分三层：直接原因（代码行）、触发条件（输入/环境）、系统性原因（测试缺口/评审缺口）。
  停在「手误」「环境问题」的退回重写。
- 严重度：**P0** = 交付物错/缺失或退出码撒谎（rc=0 结果是假的），当天修、阻塞合并；
  **P1** = 指定输入下结果错但能被发现，本轮修、合并前回归；**P2** = 体验/文档不一致，记 DEV 台账可延后。
- 关闭条件三者缺一不可：修复提交 hash + 新增断言名 + 修复后读数。

**一个可照抄的 5 Why**（M2 的 `.GZ` 问题）：

1. 为什么报告数字是 0？→ 读到的是压缩包的二进制内容。
2. 为什么按文本读？→ 判据只看小写后缀 `.gz`。
3. 为什么没早发现？→ 用例只造了 `.gz`，没造 `.GZ` 与轮转名 `access.log.1`。
4. 为什么断言没覆盖？→ 断言只看退出码，没比对 `summary.csv` 的数值。
5. 为什么只比对退出码？→ 模板缺「产物与期望值比对」这一列，已补。

---

## 6 提交、评审与合并

| 动作 | 命令 / 操作 | 约束 |
|---|---|---|
| 建分支 | `git switch -c test/<role>-1205 test/baseline-1205` | 全小写 ASCII、≤40 字符 |
| 提交 | `git commit -m "test <模块> <动作> <对象>"` | 一个提交只做一件事 |
| 推送 | `git push -u origin test/<role>-1205` | 不 `--force` |
| 开 PR | base = `test/baseline-1205`（或合并后的 `main`） | 一个 PR 只一类文件 |
| 评审 | 指定 1 名非作者 | 作者不批自己、不合自己 |
| 合并 | **等 lead 合并**，成员不点 Merge | 合并后删源分支 |

PR 描述四行：改了什么 / 为什么 / 怎么验（命令 + 读数）/ 风险与回滚。

---

## 7 自检清单（提交前逐条打勾）

- [ ] 我那份清单的每条都有「命令 + 输出 + 退出码」
- [ ] 必红四条我都看到过失败，且贴了读数
- [ ] 跳过项写的是 `SKIP` + 原因，没有冒充通过
- [ ] 报告 ≤120 行，六节齐全，第 1 节写了职责/思路/决策/问题四件
- [ ] 问题全部集中在第 6 节，每条都有三层根因
- [ ] 问题编号连续、不复用；已修的填了提交 hash
- [ ] `bash -n` 与 `shellcheck -x` 都是 0
- [ ] 在干净 clone 上复跑过一遍，读数与报告一致
- [ ] PR 只碰我自己负责的文件，没夹带别人的改动

---

## 附录 A 命令速查

```bash
# 环境
uname -s; docker version --format '{{.Server.Version}}'; docker compose version --short
ss -ltn | grep :8080; df -P . | awk 'NR==2{print $6,$5}'

# 部署
./init.sh; ./deploy.sh; curl -s -o /dev/null -w '%{http_code}\n' localhost:8080/

# 分析
./analyze.sh --log data/logs/access.log --out out
awk '$9 ~ /^2/' data/logs/access.log | wc -l        # 与报告「2xx 成功」逐位对比

# 巡检
./check.sh; echo $?; tail -n 3 data/logs/alert.log

# 测试
./tests/run-tests.sh all; echo $?
./tests/run-tests.sh m2
bash -n ./*.sh && shellcheck -x ./*.sh

# 容器
docker compose ps --format '{{.Name}} {{.Status}}'
docker inspect -f '{{json .Mounts}}' $(docker compose ps -q web)
docker compose logs --tail 20 web
```
