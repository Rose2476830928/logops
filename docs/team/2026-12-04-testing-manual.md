# 团队部署与测试指南（2026-12-06 修订版）

> **读者**：全体组员。**每人先读第 1、2 章（部署不通，后面全白做），再直接跳到附录 B 里自己那一份**——附录 B 按人拆成 6 份独立指南，可以单独发给本人。
> **运行环境**：**阿里云 ECS（Linux 服务器）**，不是 WSL。Ubuntu 20.04/22.04、Alibaba Cloud Linux 3、CentOS Stream 8 都按本文执行；本机 WSL 只作参照。
> **用途**：在你自己的服务器上把 `logops` 部署起来、按统一口径测试、按统一格式写报告。
> **效力**：测试步骤与记录格式以本文为准；字段口径与退出码以 `docs/PROJECT_SPEC.md` 为准；命名与提交规则按 `docs/team/submission-spec.md`。
> **基线**：分支 `test/baseline-1205`；代码基线 `a55e45d`（含 DEV-011 权限修复），之后的文档修订不影响测试读数。
> 全量 **87 项** = m1 7 + m2 48 + m3 8 + m4 11 + m5 13。
> 2026-12-06 复测：Linux（WSL, Docker 29.1.3 / Compose 2.40.3）**87 通过 0 失败 0 跳过**；Windows Git Bash 86 通过 + 1 跳过（`env -i` 用例在最小 PATH 下 docker 不可见）。
> **本版取代** 2026-12-04 版测试手册；相对 12-05 版的改动只有三处：① 运行环境从 WSL 改为云服务器（§1.1、§1.2）；② 取代码改为「备份→清理→克隆」统一流程（§1.3）；③ 各人清单升级为独立指南（附录 B）。

---

## 1 部署环境准备与依赖

### 1.1 系统要求（阿里云 ECS）

> 云服务器和 WSL 的实质差别只有三处：**公网端口要过安全组**、**镜像可能拉不下来**、**默认可能是 root**。记住这三点，其余步骤完全一样。

| 项 | 要求 | 检查命令 | 不满足的后果 |
|---|---|---|---|
| CPU / 内存 | 2 核 / 2 GB（1 核 1 GB 勉强能跑） | `nproc`；`free -m \| awk 'NR==2{print $2" MB"}'` | 内存过小构建镜像会被 OOM kill，`docker build` 退出码 137 |
| 系统盘 | 空闲 ≥10 GB，且工作分区**已用 <80%** | `df -P . \| awk 'NR==2{print "已用 "$5"，可用 "$4}'` | 已用超 80% 时磁盘巡检必然告警，正常路径跑不出 rc=0 |
| 操作系统 | 64 位 Linux | `uname -sr; uname -m` | `aarch64` 机器要换镜像标签，`x86_64` 才是本文的默认路径 |
| 工作目录 | 家目录（ext4 或 xfs），**不要用 `/mnt`、NAS、OSS 挂载点** | `pwd`；`df -P . \| awk 'NR==2{print $6}'` | 网络文件系统上容器写日志会 `Permission denied`，症状是容器反复 `restarting` |
| 本机 8080 | 无监听 | `ss -ltn \| grep :8080` 无输出 | 容器起不来，`deploy.sh` 卡满 90 s 后 rc=1 |
| docker 权限 | `docker info` 能出 Server 段 | `docker version --format '{{.Server.Version}}'` | 报 `permission denied` = 不在 `docker` 组；只有 Client 段 = 引擎没启动 |
| 公网 8080（仅演示需要） | 安全组入方向放行 | 见下表 | **不影响测试**（脚本访问 `localhost`），只影响你用浏览器看页面 |

**云端三处差异，开机后先逐条确认**

| # | 差异 | 确认与处理 |
|---|---|---|
| 1 | **安全组**：默认只放 22/80/443，8080 通常没放 | 控制台 → 实例 → 安全组 → 配置规则 → 入方向 → 手动添加：协议 `TCP`、端口 `8080/8080`、授权对象填你的办公 IP（图省事可 `0.0.0.0/0`）。**测试全程不需要这一步**，只有演示时要用公网 IP 打开页面才需要 |
| 2 | **系统防火墙**：部分镜像默认开 `firewalld` 或 `ufw` | `sudo systemctl is-active firewalld` / `sudo ufw status`；开着就 `sudo firewall-cmd --add-port=8080/tcp --permanent && sudo firewall-cmd --reload`，或 `sudo ufw allow 8080/tcp` |
| 3 | **默认用户常是 root** | `whoami`。是 root 就不必加 `sudo`、也不必进 `docker` 组；但更推荐建普通用户再 `sudo`，否则「容器里是不是 root」这个考点你自己都会看糊涂 |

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

**安装（按发行版选一段。国内 ECS 直连 `get.docker.com` 与 Docker Hub 经常超时，所以统一走阿里云镜像站）**

> 下面三段命令**未在阿里云实例上实跑**（我手上只有本地机器），所以不写“已验证”；**以本节末尾的四条检查命令为准**，哪条不过就把报错发给 lead，别硬往下走。

**A. Ubuntu 20.04 / 22.04**

```bash
sudo apt-get update && sudo apt-get install -y ca-certificates curl gnupg
sudo install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://mirrors.aliyun.com/docker-ce/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://mirrors.aliyun.com/docker-ce/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
sudo apt-get update && sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
sudo apt-get install -y curl gzip mawk procps iproute2 shellcheck
sudo systemctl enable --now docker
sudo usermod -aG docker "$USER"      # 装完必须重新登录（或 newgrp docker）才生效
```

**B. Alibaba Cloud Linux 3 / CentOS Stream 8 / RHEL 8+**

```bash
sudo dnf install -y dnf-plugins-core
sudo dnf config-manager --add-repo https://mirrors.aliyun.com/docker-ce/linux/centos/docker-ce.repo
sudo dnf install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
sudo dnf install -y curl gzip procps-ng iproute
sudo dnf install -y shellcheck || echo "shellcheck 装不上可跳过（只影响提交前的静态检查）"
sudo systemctl enable --now docker
sudo usermod -aG docker "$USER" && newgrp docker
```

**C. 装完四条检查，缺一条就停**

```bash
bash --version | head -1                       # 4.0 以上
docker version --format '{{.Server.Version}}'  # 有版本号；报 Cannot connect = 引擎没起
docker compose version --short                 # v2.x；注意是 docker compose，没有横杠
awk --version 2>/dev/null | head -1 || awk -W version 2>&1 | head -1
```

**镜像拉不到怎么办（国内 ECS 最常见的一次性阻塞）**

`docker build` 第一步要拉 `nginx:1.27-alpine`。Docker Hub 在国内经常超时，按顺序试：

1. **配阿里云镜像加速器**（推荐，一次配好长期有效）。控制台 → 容器镜像服务 ACR → 镜像工具 → 镜像加速器，复制形如 `https://xxxx.mirror.aliyuncs.com` 的地址：

```bash
sudo mkdir -p /etc/docker
sudo tee /etc/docker/daemon.json >/dev/null <<'EOF'
{ "registry-mirrors": ["https://<你的加速器地址>.mirror.aliyuncs.com"] }
EOF
sudo systemctl daemon-reload && sudo systemctl restart docker
docker pull nginx:1.27-alpine          # 能拉下来再继续
```

2. **用离线镜像包**：`nginx-1.27-alpine.tgz`（21 MB，lead 已导出并 `gzip -t` 校验），拷到服务器后：

```bash
gunzip -c nginx-1.27-alpine.tgz | docker load
docker images nginx:1.27-alpine --format '{{.Repository}}:{{.Tag}} {{.Size}}'   # 期望 73—75MB
```

3. 前两条都不行才考虑换基础镜像——**要动 `Dockerfile`，属设计变更，先问 lead，不要自己改**。

### 1.3 统一取代码流程（备份 → 清理 → 克隆 → 自检）

**所有人走同一条流程**。不要在自己旧的 `logops` 目录里 `git pull`：那里面可能留着本地改过的文件、旧的 `.env`、上一轮容器写的 `access.log`——混进去就说不清“到底测的是哪一版”。

```bash
# 0 先站到家目录，别站在要删的目录里
cd ~

# 1 备份旧项目（有就备，没有就跳过；备份留在 ~ 下，别放回项目目录）
[ -d ~/logops ] && tar czf ~/backup-logops-$(date +%m%d-%H%M).tgz logops
ls -lh ~/backup-logops-*.tgz 2>/dev/null

# 2 先停容器再删目录：容器占着 8080 和旧目录的 bind mount，不先停会留下孤儿容器
[ -f ~/logops/compose.yml ] && (cd ~/logops && docker compose down --remove-orphans) 2>/dev/null
docker ps -a --filter name=logops --format '{{.Names}}' | xargs -r docker rm -f

# 3 删旧目录
rm -rf ~/logops

# 4 从仓库克隆测试基线（公开仓库，HTTPS 匿名可克隆，不需要配密钥；2026-12-06 实测通过）
git clone -b test/baseline-1205 https://github.com/Rose2476830928/logops.git ~/logops

# 5 自检三条
cd ~/logops
git log --oneline -1                            # 能看到提交信息，不是空仓库
ls | wc -l                                      # 13
ls init.sh analyze.sh check.sh deploy.sh compose.yml   # 五个文件名都要出现
```

**克隆方式三选一**（效果一样，按你的网络选）：HTTPS 匿名（默认，公开仓库无需密钥）→ SSH（已配公钥时更稳）→ 离线 bundle（完全不能出公网）。

**为什么用 `test/baseline-1205` 而不是 `main`**：截至 2026-12-06，`main`（`a624920`）仍缺 `check.sh`、`deploy.sh`、`compose.yml`、`conf/crontab`。克隆 `main` 会在第 3—5 步连续报 `No such file` 与 `no configuration file provided`（12-05 已有成员这样踩过）。合并完成后 lead 会统一通知改回 `main`。

**`cd ~` 那一行不是多余的**：如果你正站在 `~/logops` 里删它自己，shell 的当前目录会失效，`git clone` 会报 `sh: 0: getcwd() failed` 与 `Clone succeeded, but checkout failed`，目录里只剩 `.git`（2026-12-05 实测，成员踩过）。

**结合你的实际情况调整**

| 你的情况 | 怎么调整 | 不要做什么 |
|---|---|---|
| 服务器上已有旧项目、想保留 | 第 1 步的 `tar` 必做；备份放 `~/` 下 | 不要在原目录 `git pull` 后直接测，混了本地改动的结果不算数 |
| 8080 被别的服务占着 | 改 `.env` 的 `WEB_PORT`（如 `18080`），后续命令里的 `8080` 全部跟着换 | **不要改 `conf/nginx.conf` 的 `listen 8080`**——那是容器内端口，属冻结契约 |
| 已克隆过、想省流量 | 可以 `git fetch origin && git reset --hard origin/test/baseline-1205`，但**必须先确认 `git status` 干净** | 不要在脏工作区 `reset --hard`，本地改动会直接消失 |
| 服务器不能出公网 | 用 lead 给的 `logops-baseline.bundle` 离线克隆 + `nginx-1.27-alpine.tgz` 离线导入（§1.2 第 2 种解法） | 不要跳过镜像直接 build，一定失败 |
| 目录名不想叫 `logops` | `~/logops-<role>` 也行，后续命令替换目录名即可 | 不要放到 `/mnt`、NAS、OSS 挂载点下 |
| HTTPS 克隆被代理阻断（`CONNECT tunnel failed` / `server closed abruptly`） | 先重试一次；不行改用 SSH：`git clone -b test/baseline-1205 git@github.com:Rose2476830928/logops.git ~/logops`（需先在 GitHub 配公钥）；再不行用 lead 的 bundle | 不要在克隆失败的工作区里接着跑命令，`./init.sh` 会报找不到文件 |

### 1.4 目录与权限前提

| 目录 | 用途 | 要求 |
|---|---|---|
| `data/logs/` | 容器写 `access.log`、`error.log`；巡检写 `alert.log` | 目录 777；已被容器写入的文件属主是 UID 101 |
| `out/` | `report.md`、`summary.csv`（容器只读挂载） | 可写即可 |
| `conf/` | `nginx.conf`、`crontab` 模板 | 只读使用 |

`init.sh` 会把 `data/logs` 设为 777、把该目录下属于你自己的 `*.log` 设为 666；
`deploy.sh` 若发现日志文件属主不是 101 且无 other 写位，会就地改成 666 并打印 `[WARN]`。
所以 `data/logs` 里出现 `-rw-r--r-- <你的登录名>` 的 `access.log` 是正常的，**不需要你手工 `chmod`**。

---

## 2 部署步骤与配置要点

### 2.1 四步部署（照抄可跑）

```bash
cd ~/logops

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

**期望读数**（2026-12-06 实测，Linux）：

| 步骤 | 读数 |
|---|---|
| `init.sh` 第一次 | rc=0，生成 `.env`，`DB_PASSWORD` 16 位 |
| `init.sh` 第二次 | rc=0，打印「已存在，跳过」，`.env` 的 `md5sum` 前后一致 |
| `deploy.sh` | rc=0，首次约 14—27 s，末两行是访问地址与报告地址 |
| 浏览器 `/` 与 `/report/` | 均返回 200（用公网 IP 访问需先放行安全组 8080） |
| `run-tests.sh all` | 87 项：Linux 87 通过 0 失败；Windows 86 通过 + 1 跳过（`env -i`） |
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
| 浏览器打不开 `http://<公网IP>:8080/`，但 `curl localhost:8080` 是 200 | 安全组或系统防火墙没放行 | 加安全组入方向 8080/TCP；`firewall-cmd`/`ufw` 放行。**服务本身没问题** |
| `docker build` 卡在 `FROM nginx:1.27-alpine` 或报超时 | 拉不到 Docker Hub | §1.2 三种解法：加速器 → 离线包 `nginx-1.27-alpine.tgz` → 换镜像（需报备） |
| `docker build` 退出码 137 | 内存不足被 OOM kill | 加 2 GB swap 或升配；`free -m` 看实际余量 |
| 容器反复 `restarting`，`logs` 里 `Permission denied`，系统是 CentOS/RHEL | SELinux 拦截 bind mount 写入 | `getenforce` 确认是 `Enforcing`；临时 `sudo setenforce 0` 后重试，报告里注明"仅为测试临时关闭，不是交付配置" |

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

本项目有两套编号，**不要混用**：

| 编号体系 | 形态 | 定义在哪 | 用途 |
|---|---|---|---|
| **验收项编号** | `1.1`—`5.11` | `docs/team/2026-12-04-acceptance-checklist.md` 第 3 节 | 对外说"我们满足了课程哪一条" |
| **执行用例编号** | `Y1—Y9` / `L1—L13` / `Z1—Z14` / `R1—R12` / `W1—W9` / `G1—G6` | 本文**附录 B** | 报告第 3 节"我跑了哪几条、哪条红" |

规则：

- 字母是角色首字母（Y=yy、L=lsy、Z=zy、R=rxa、W=zww、G=lead），数字按执行顺序排，**每人从 1 开始、连续、不复用**。
- 报告第 3 节引用执行用例编号（如 `L7`），必要时在括号里补验收项编号（如 `L7（验收 5）`）。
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

### 3.4 各人任务分派

> **每人的独立测试指南在附录 B**，按角色拆成 B.1—B.6，一份只讲一个人的事，可以单独发给本人。本节只定"谁测什么、交什么"。

| 角色 | 姓名缩写 | 负责模块 | 独立指南 | 必跑 | 报告文件 |
|---|---|---|---|---|---|
| scripts-a | yy | M1 `init.sh` + M5 `deploy.sh` | 附录 **B.1** | `m1` + 手工部署 | `2026-12-06-test-scripts-a.md` |
| scripts-b | lsy | M2 `analyze.sh` | 附录 **B.2** | `m2` | `2026-12-06-test-scripts-b.md` |
| container-image | zy | M3 `Dockerfile`+`nginx.conf`、M4 `compose.yml` | 附录 **B.3** | `m3` + `m4` | `2026-12-06-test-container-image.md` |
| ops-monitor | rxa | M5 `check.sh` + `conf/crontab` | 附录 **B.4** | `m5` | `2026-12-06-test-ops-monitor.md` |
| test-docs | zww | `tests/run-tests.sh` + `README.md` | 附录 **B.5** | `all` + 框架门禁 | `2026-12-06-test-test-docs.md` |
| lead | Rose | 集成、合并、验收 | 附录 **B.6** | `all` + 课程 7.2 六步 | 汇总进验收记录 |

**两条纪律**：

1. **只测自己模块，但基线必须先过**。任何人的第一件事都是 `./tests/run-tests.sh all` 出 87 项全绿；不绿就是环境问题，先修环境，不要带着红去测自己的模块（会把别人的红记成自己的问题）。
2. **模块之间不能互相改**。发现别处的问题，记 `T-<role>-<n>` 写进报告第 6 节，由 lead 转给对应负责人，**不要顺手改别人的文件**。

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

---

## 附录 B 各成员独立测试指南

> 六份指南彼此独立：**只看自己那一份**，再加上本文第 1、2 章（环境与部署）。每份都按「你负责什么 → 开工前 → 按顺序执行 → 证据 → 必答 → 常见失败 → 报告怎么写」组织，与模块无关的准备命令每份都重写了一遍，不必跳章。
> 所有命令默认在 `~/logops` 下执行，路径都是相对路径，服务器上可直接粘。

### B.0 领取自己那一份

| 你是谁 | 看哪份 | 实测节 |
|---|---|---|
| yy（scripts-a） | **B.1** | `m1` |
| lsy（scripts-b） | **B.2** | `m2` |
| zy（container-image） | **B.3** | `m3`、`m4` |
| rxa（ops-monitor） | **B.4** | `m5` |
| zww（test-docs） | **B.5** | `all` |
| Rose（lead） | **B.6** | `all` + 六步 |

**想把属于你的那份单独摘出来**（发给本人或贴到自己的笔记里）：

```bash
# 以 lsy（B.2）为例，换成你的编号即可：B.1 yy / B.3 zy / B.4 rxa / B.5 zww / B.6 Rose
sed -n '/^### B\.2 /,/^### B\.3 /p' docs/team/2026-12-04-testing-manual.md > ~/我的测试指南.md
```

**每份指南的"开工前"都一样的四步**，下文各节只写一次、其余节引用编号 P1—P4：

```bash
# P1 取代码（按 §1.3 的完整流程；这里只写最小版）
cd ~ && rm -rf ~/logops
git clone -b test/baseline-1205 https://github.com/Rose2476830928/logops.git ~/logops
#    HTTPS 报 CONNECT tunnel / server closed 就换 SSH：
#    git clone -b test/baseline-1205 git@github.com:Rose2476830928/logops.git ~/logops
cd ~/logops && ls | wc -l          # 13 才算检出成功

# P2 初始化（生成 .env 与目录）
./init.sh; echo "init rc=$?"

# P3 准备数据（全新 clone 的 data/logs 只有 .gitkeep）
awk 'BEGIN{
  srand(20261204);
  split("200 200 200 200 304 404 500", st, " ");
  split("/ /healthz /report/ /static/app.js /api/list", u, " ");
  for (i = 0; i < 100000; i++) {
    printf "10.0.%d.%d - - [04/Dec/2026:%02d:%02d:%02d +0800] \"GET %s HTTP/Y1\" %s %d \"-\" \"UA\"\n", int(i/250)%200, i%250, int(i/12)%24, i%60, (i*7)%60, u[int(rand()*5)+1], st[int(rand()*7)+1], int(rand()*5000)
  }
}' > data/logs/access.log
wc -l < data/logs/access.log        # 100000

# P4 起服务并跑基线（不是 87 项全绿就先修环境，别往下测）
./deploy.sh; echo "deploy rc=$?"
./tests/run-tests.sh all; echo "all rc=$?"
```

`P4` 的期望：`deploy rc=0`（14—27 s），`all` 输出 `结果: 87 通过, 0 失败, 0 跳过`（Linux）且 `all rc=0`。

---

### B.1 yy — scripts-a（M1 `init.sh` + M5 `deploy.sh`）

**你负责什么**

| 项 | 内容 |
|---|---|
| 文件 | `init.sh`（幂等初始化）、`deploy.sh`（六步一键部署） |
| 输入 → 输出 | `.env.example` → `.env` + `data/logs`/`out`/`conf`；源码 → 可访问的 `http://<你的IP>:8080/` |
| 谁消费你的产出 | M2 读 `data/logs/access.log`；M3 依赖 `init.sh` 设好的目录权限；M5 巡检依赖 `deploy.sh` 起的容器 |
| 课程对应 | 验收第 2 项（幂等）、第 3 项（依赖检查）、第 12 项（一键部署 ≤10 分钟） |

**开工前**：执行 B.0 的 P1—P4。

**按顺序执行**

| # | 命令 | 期望 | 说明 |
|---|---|---|---|
| Y1 | `./init.sh --help >/dev/null; echo $?` | `0` | 有用法说明 |
| Y2 | `./init.sh --bogus >/dev/null 2>&1; echo $?` | `2` | 参数错必须是 2，不是 1 |
| Y3 | `md5sum .env \| awk '{print $1}' > /tmp/h1; ./init.sh; md5sum .env \| awk '{print $1}' > /tmp/h2; diff /tmp/h1 /tmp/h2 && echo SAME` | 打印 `SAME` | 幂等：第二次不动 `.env` |
| Y4 | `awk -F= '/^DB_PASSWORD=/{print length($2)}' .env` | `16` | 随机密码 16 位 |
| Y5 | `grep -c 'DB_PASSWORD=' data/logs/init-report.txt` | `0` | `init.sh` 自己也不把密码写进报告文件 |
| Y6 | `time ./deploy.sh; echo $?` | `0`，14—27 s | 六步全过，末两行是访问地址与报告地址 |
| Y7 | `curl -s -o /dev/null -w '%{http_code}\n' localhost:8080/` | `200` | 部署真的成了 |
| Y8 | `mv .env /tmp/env.bak; ./deploy.sh 2>&1 \| tail -2; echo "rc=$?"; mv /tmp/env.bak .env` | `rc=1`，提示缺 `.env` | **必红**：没有配置不许"猜一个默认值"就往下跑 |
| Y9 | `docker compose stop web >/dev/null; ./deploy.sh >/dev/null 2>&1; echo $?; docker compose ps --format '{{.Status}}'` | `0`，`Up (healthy)` | 停掉后重跑能自愈 |

**必须留下的证据**：Y3 的两个 md5、Y6 的 `real` 时间、Y8 的报错原文与 `rc=1`、Y9 的 `healthy`。

**必答（写进报告第 1 节「功能认知」）**

1. `init.sh` 第二次为什么不动 `.env`？**指到具体行**（关键判断是"文件已存在则跳过写入"，自己 `grep -n` 找出来，不要背我的话）。
2. `deploy.sh` 的六步各是什么？第 3 步失败（build 失败）与第 4 步失败（不 healthy）处置为什么不同？
3. `deploy.sh` 第 5 步为什么要"比基线增长"而不是"文件非空"？（提示：上一轮日志还在）

**常见失败**

| 现象 | 原因 | 动作 |
|---|---|---|
| `[ERROR] 前置: 日志文件 … 权限 644` | 跑的是旧版脚本 | 确认 `git log --oneline -1` 是基线提交 |
| `deploy` 卡满 90 s 后 rc=1 | 8080 被占，或日志目录不可写 | `ss -ltn \| grep :8080`；`docker compose logs --tail 20 web` |
| Y3 打印的不一样 | 你手工改过 `.env` | 删掉 `.env` 重跑 `./init.sh` 再测幂等 |

**报告怎么写**：`docs/team/reports/2026-12-06-test-scripts-a.md`，按 §5.2 骨架；第 4 节贴 Y6/Y8 的原始输出（含 `real` 与 `rc`）。

---

### B.2 lsy — scripts-b（M2 `analyze.sh`）

**你负责什么**

| 项 | 内容 |
|---|---|
| 文件 | `analyze.sh`（参数解析、六类指标、`report.md` + `summary.csv`） |
| 输入 → 输出 | 任意 combined 格式日志（明文或 `.gz`）→ `out/report.md` + `out/summary.csv` |
| 谁消费你的产出 | nginx 以 `/report/` 只读托管；M5 部署第 6 步调你出报告 |
| 课程对应 | 验收第 4 项（参数）、第 5 项（指标正确）、第 6 项（报表完整） |

**开工前**：执行 B.0 的 P1—P4（你只需要 P1、P2；P3 的 10 万行日志正好当你的大样本）。

**按顺序执行**

| # | 命令 | 期望 | 说明 |
|---|---|---|---|
| L1 | `./analyze.sh --help >/dev/null; echo $?` | `0` | |
| L2 | `./analyze.sh >/dev/null 2>&1; echo $?` | `2` | 缺 `--log` |
| L3 | `./analyze.sh --top 0 --log tests/fixtures/tiny.log; echo $?` | `2` | `--top` 至少 1 |
| L4 | `./analyze.sh --log /nonexistent --out /tmp/x; echo $?` | `1` | 文件不存在属"读取失败"，1 不是 2 |
| L5 | `rm -rf /tmp/t2 && ./analyze.sh --log tests/fixtures/tiny.log --top 2 --out /tmp/t2; echo $?` | `0` | |
| L6 | `grep -c '^## [1-5] ' /tmp/t2/report.md` | `5` | 总览/TOP/状态码/5xx/按小时 |
| L7 | 四类占比求和（命令见下） | `100.00` | **本模块最核心的口径** |
| L8 | `wc -l < /tmp/t2/summary.csv` | `12` | 1 表头 + 11 指标 |
| L9 | 坏行场景（命令见下） | `total_requests=2`、`unparsed_lines=1`、四类合计 `100.00` | 坏行不能污染统计 |
| L10 | `gzip -c tests/fixtures/tiny.log > /tmp/t.GZ && ./analyze.sh --log /tmp/t.GZ --out /tmp/gz; echo $?` | `0`，`summary.csv` 与明文完全一致 | 大写后缀也要认 |
| L11 | `cp tests/fixtures/tiny.log /tmp/fake.gz && ./analyze.sh --log /tmp/fake.gz --out /tmp/fk; echo $?` | `1`，报错里能看出"不是 gzip" | 伪装后缀不许静默出全 0 报告 |
| L12 | `./analyze.sh --log /tmp --out /tmp/x; echo $?` | `1` | 目录当输入要拒 |
| L13 | `: > /tmp/empty.log && ./analyze.sh --log /tmp/empty.log --out /tmp/e; echo $?; awk -F, '$1=="peak_hour"' /tmp/e/summary.csv` | `0`，峰值小时为 `-` 或 `0` | 空日志不许崩 |

L7 的命令：

```bash
awk -F'|' '/^## 1 总览/,/^## 2/' /tmp/t2/report.md \
  | awk -F'|' '$2 ~ /(2xx|3xx|4xx|5xx)/ {gsub(/[% ]/,"",$4); s+=$4} END {printf "%.2f\n", s}'
```

L9 的命令：

```bash
printf 'garbage line\n%s\n' "$(head -1 tests/fixtures/tiny.log)" > /tmp/bad.log
rm -rf /tmp/b && ./analyze.sh --log /tmp/bad.log --out /tmp/b; echo "rc=$?"
grep -E 'total_requests|unparsed_lines' /tmp/b/summary.csv
grep -E '总请求数|有效请求数|无法解析行|覆盖时段' /tmp/b/report.md
```

**必须留下的证据**：L7 的 `100.00`、L9 的 4 行头部表、L10 与明文 `summary.csv` 的 `diff` 结果（应为空）、L11 的完整报错。

**必答**

1. 四类占比为什么必须合计 `100.00`？分母是什么？为什么不是"总行数"？
2. `total_requests` 与"有效请求数"差在哪？为什么 CSV 的 11 个键不能动？
3. 为什么"六项全 0 但 rc=0"比直接报错更危险？（举你自己测到的例子）

**常见失败**

| 现象 | 原因 | 动作 |
|---|---|---|
| L7 得到 `50.00` | 跑的是旧版 `analyze.sh`（分母还是总行数） | 确认基线提交；旧版上这条本来就该红 |
| L10 得到全 0 | 同上，旧版只认小写 `.gz` | 同上 |
| L9 的 `unparsed_lines` 是 0 | 坏行造得不对（少于 9 个字段才算坏行） | 用上面的 `printf` 原样造 |

**报告怎么写**：`docs/team/reports/2026-12-06-test-scripts-b.md`；第 4 节贴 L7 与 L9 的原始输出，第 6 节记你踩到的坑（例如坏行造错导致假绿）。

---

### B.3 zy — container-image（M3 `Dockerfile`+`nginx.conf`，M4 `compose.yml`）

**你负责什么**

| 项 | 内容 |
|---|---|
| 文件 | `Dockerfile`（镜像）、`conf/nginx.conf`（容器内服务）、`compose.yml`（编排） |
| 输入 → 输出 | 源码 + 基础镜像 → `logops-web:1.0`（73.7 MB）→ 一个 healthy、挂两个卷的容器 |
| 谁消费你的产出 | M5 `deploy.sh` 依赖"服务名 web + 端口 8080 + healthy"；验收第 7—10 项全靠你 |
| 课程对应 | 第 7 项（镜像）、第 8 项（非 root）、第 9 项（healthy）、第 10 项（持久化） |

**开工前**：执行 P1—P4。**云端多做一步**：确认能拉到基础镜像

```bash
docker images nginx:1.27-alpine --format '{{.Size}}' || gunzip -c ~/nginx-1.27-alpine.tgz | docker load
```

**按顺序执行**

| # | 命令 | 期望 | 说明 |
|---|---|---|---|
| Z1 | `docker build -q -t logops-web:test . && docker images logops-web:test --format '{{.Size}}'` | rc=0，`73.7MB` | <300 MB 即达标 |
| Z2 | `grep -n 'USER ' Dockerfile` | 有 `USER nginx` | 非 root 是写在镜像里的 |
| Z3 | `docker compose exec -T web whoami` | `nginx` | 运行时确认，不是看注释 |
| Z4 | `docker compose exec -T web sh -c 'grep -n "listen" /etc/nginx/nginx.conf'` | `listen 8080;` | 容器内端口 |
| Z5 | `curl -s localhost:8080/healthz; echo; sleep 1; grep -c healthz data/logs/access.log` | `ok`，`0` | 探活不污染统计 |
| Z6 | `curl -s -o /dev/null -w '%{http_code}\n' localhost:8080/report/` | `200` | 报告可浏览 |
| Z7 | `docker compose config >/dev/null; echo $?` | `0` | 编排语法 |
| Z8 | `docker compose config \| grep -A4 'target: /var/log/nginx' \| grep -c read_only` | `0` | 日志卷**必须可写** |
| Z9 | `docker compose config \| grep -c 'read_only: true'` | `1` | 只有报告卷只读 |
| Z10 | `docker compose config \| grep -c healthcheck` | `0` | 探针只在镜像里定义一次 |
| Z11 | `docker compose config \| grep -c 'restart: unless-stopped'` | `1` | 重启策略 |
| Z12 | `docker inspect -f '{{range .Mounts}}{{.Destination}} {{if .RW}}rw{{else}}ro{{end}}{{"\n"}}{{end}}' $(docker compose ps -q web)` | 两行：`/var/log/nginx rw`、`/usr/share/nginx/html/report ro` | 挂载真生效 |
| Z13 | `before=$(wc -l < data/logs/access.log); docker compose restart >/dev/null; sleep 3; after=$(wc -l < data/logs/access.log); echo "before=$before after=$after"` | `after >= before` 且文件仍存在 | 持久化 |
| Z14 | `docker compose config \| grep -c 'max-size'` | `1` | 日志上限已配（但只约束 docker logs，不管 access.log） |

**必答**

1. 日志卷为什么不能写 `:ro`？**会有什么现象，为什么 `up -d` 还返回 0**？
2. `healthcheck` 与 `restart: unless-stopped` 各管什么？为什么 `unhealthy` **不会**触发重启？
3. `logging max-size` 为什么管不住 `data/logs/access.log`？
4. 为什么 `compose.yml` 里不重复写 `healthcheck`？

**常见失败**

| 现象 | 原因 | 动作 |
|---|---|---|
| Z1 卡住或报 `pull access denied`/超时 | 拉不到基础镜像 | §1.2 三种解法，优先配加速器或 `docker load` 离线包 |
| Z1 退出码 137 | 内存不足 | 加 swap 或换 2 GB 以上实例 |
| Z12 两行都是 `ro` | 卷写反了 | 这是真缺陷，记 `T-container-image-n` |
| Z5 的 `grep -c` 不是 0 | `access_log off` 丢了 | 记缺陷；这会让统计虚高 |

**报告怎么写**：`docs/team/reports/2026-12-06-test-container-image.md`；第 4 节贴 Z1 的体积、Z12 的两行挂载、Z5 的 `0`。

---

### B.4 rxa — ops-monitor（M5 `check.sh` + `conf/crontab`）

**你负责什么**

| 项 | 内容 |
|---|---|
| 文件 | `check.sh`（磁盘/内存/容器/端口四项巡检）、`conf/crontab`（定时模板） |
| 输入 → 输出 | `.env` 阈值 + 运行时状态 → 四项判定 + `data/logs/alert.log` + 退出码 0/1 |
| 谁消费你的产出 | cron 定时调用；课程现场演示第 5 步就是"停容器 → 巡检必须 exit 1" |
| 课程对应 | 验收第 11 项（巡检告警） |

**开工前**：执行 P1—P4（服务必须是 healthy，否则正常路径测不了）。

**按顺序执行**

| # | 命令 | 期望 | 说明 |
|---|---|---|---|
| R1 | `./check.sh --help >/dev/null; echo $?` | `0` | |
| R2 | `./check.sh --bogus >/dev/null 2>&1; echo $?` | `2` | |
| R3 | `./check.sh; echo "rc=$?"` | 四项都有实测值，`rc=0` | 磁盘/内存/容器/端口 |
| R4 | `cp .env /tmp/env.bak` 后 `sed -i 's/^DISK_THRESHOLD=.*/DISK_THRESHOLD=0/' .env; ./check.sh; echo $?` | `1`，且有 `[ALERT] [磁盘]` | 阈值只从 `.env` 读 |
| R5 | `cp /tmp/env.bak .env; ./check.sh; echo $?` | `0` | 改回来立刻恢复 |
| R6 | `docker compose stop web; ./check.sh; echo $?` | `1` | 容器项告警 |
| R7 | `tail -n 3 data/logs/alert.log` | `ISO [容器] 实测 <状态> 阈值 running` 与 `[端口] …` | 四项跑完才退出，不是遇到第一个错就 return |
| R8 | `docker compose start web; sleep 5; ./check.sh; echo $?` | `0` | 恢复后不再告警 |
| R9 | `env -i /bin/bash -c "cd $PWD && ./check.sh"; echo $?` | 与 R3 的 rc **一致** | cron 的最小环境 |
| R10 | `grep -cE '^[0-9*].*cd @REPO@ &&' conf/crontab` | `2` | 两条任务都用占位符，不硬编码路径 |
| R11 | `grep -c 'date +\\%F' conf/crontab` | `≥1` | crontab 里 `%` 必须转义成 `\%` |
| R12 | `df -P . \| awk 'NR==2{print $6,$5}'; df -P / \| awk 'NR==2{print $6,$5}'` | 两行挂载点可能不同 | 证明磁盘判的是**仓库所在分区** |

**必答**

1. `alert.log` 一行是什么结构？为什么带"实测值"和"阈值"两个数？
2. cron 与交互环境的三处差异是什么（PATH、cwd、无 tty）？你是怎么证明的（R9）？
3. 为什么四项要"全跑完再退出"？如果遇到第一个告警就 `return 1`，会漏什么？
4. 阈值为什么只从 `.env` 读，不写在脚本里？

**常见失败**

| 现象 | 原因 | 动作 |
|---|---|---|
| R3 就 `rc=1` | 服务器磁盘已用 >80%，或内存 >90% | 这是**真实告警**，不是 bug；先 `df -P .` 看数字，报告里如实写"环境本身超阈值" |
| R9 与 R3 不一致 | 脚本依赖了交互环境的 PATH | 记缺陷；检查 `check.sh` 开头是否自设 PATH |
| R7 只有 `[容器]` 没有 `[端口]` | 提前 return 了 | 记缺陷（T-ops-monitor-n） |
| 改 `.env` 后不生效 | `.env` 被 `init.sh` 覆盖过，或写错键名 | `grep THRESHOLD .env` |

**报告怎么写**：`docs/team/reports/2026-12-06-test-ops-monitor.md`；第 4 节贴 R3 四行、R7 的告警行、R9 两个 rc、R12 两行 `df`。

---

### B.5 zww — test-docs（`tests/run-tests.sh` + `README.md`）

**你负责什么**

| 项 | 内容 |
|---|---|
| 文件 | `tests/run-tests.sh`（测试框架与 87 项断言）、`README.md`（三条命令与边界说明） |
| 输入 → 输出 | 整个仓库 → 通过/失败/跳过计数 + 退出码；README → 新人能照抄跑通 |
| 谁消费你的产出 | 全员的第一道门禁；lead 合并后复跑的就是你这一套 |
| 课程对应 | 验收第 1 项（README 三条命令清晰）、第 13/14 项（讲解与应答的支撑） |

**开工前**：执行 P1—P4。

**按顺序执行**

| # | 命令 | 期望 | 说明 |
|---|---|---|---|
| W1 | `./tests/run-tests.sh all > /tmp/all.out 2>&1; echo "rc=$?"; tail -2 /tmp/all.out` | `87 通过, 0 失败, 0 跳过`，`rc=0` | 你的核心交付 |
| W2 | 分节统计（命令见下） | m1 7 / m2 48 / m3 8 / m4 11 / m5 13 | 总要对得上 |
| W3 | `./tests/run-tests.sh m9 >/dev/null 2>&1; echo $?` | `2` | 未知节名必须报错，不能静默 0 |
| W4 | `./tests/run-tests.sh m4 >/dev/null 2>&1; echo $?` | `0` | 单节可独立跑 |
| W5 | `bash -n ./*.sh tests/run-tests.sh; echo $?` | `0` | 语法 |
| W6 | `shellcheck -x ./*.sh tests/run-tests.sh; echo $?` | `0` | 0 告警；没有 `shellcheck` 就记"未覆盖" |
| W7 | 按 README 的三条命令原样跑一遍 | 每条都能过 | 不许"凭印象认为能跑" |
| W8 | README 样例生成命令实测 | 100000 行，`analyze` rc=0 | 大文件不入库，靠命令复现 |
| W9 | 故意造一条错断言（临时改 `1` 为 `2`）→ 跑 → 改回 | 该条变红、总数少 1 通过 | 证明断言不是永远绿 |

W2 的命令：

```bash
awk '/^=== /{if(s)printf "%-22s %d/%d/%d\n", s, p, f, k; s=$0;p=0;f=0;k=0;next} /\[PASS\]/{p++} /\[FAIL\]/{f++} /\[SKIP\]/{k++} END{printf "%-22s %d/%d/%d\n", s,p,f,k}' /tmp/all.out
```

**必答**

1. 87 项是怎么算出来的？为什么 m2 有 48 项而不是 40 项？
2. "空节"或"未知节名"为什么必须判失败？不判会怎样？
3. 新增一条断言时，怎么证明它真的在测东西（W9 的方法）？
4. README 的三条命令和课程 7.2 的演示六步差在哪？为什么 README 要多写一段"先生成日志"？

**常见失败**

| 现象 | 原因 | 动作 |
|---|---|---|
| W1 出现若干 FAIL | 上一轮容器没清、8080 被占 | `docker compose down --remove-orphans`；`docker rm -f $(docker ps -aq --filter name=logops)` |
| W1 只有 86 通过 + 1 跳过 | 你在 Windows 上跑 | Windows 属预期；报告里写清楚平台 |
| W3 返回 `0` | 跑的是未合入门禁修复的旧脚本 | 确认基线；这是真缺陷 |
| W6 一堆告警 | 环境 `shellcheck` 版本过高/过低 | 记版本号，不要为了清零乱改断言写法 |

**报告怎么写**：`docs/team/reports/2026-12-06-test-test-docs.md`；第 4 节贴 W1 的 `tail -2` 与 W2 的分节表。

---

### B.6 Rose — lead（集成、合并、验收）

**你负责什么**

| 项 | 内容 |
|---|---|
| 责任 | 合并顺序、合并后复验、课程 7.2 六步排练、报告汇总 |
| 不做什么 | 不替成员写报告、不代跑他们的清单（否则"谁验的"无法追溯） |
| 课程对应 | 第 12 项（部署时长）、第 13/14 项（讲解与应答） |

**流程**

| # | 动作 | 判定 |
|---|---|---|
| G1 | 按 §6 的顺序合并六个修复分支 | 每条都有非作者批准，且合完 `all` 计数只增不减 |
| G2 | `main` 上干净克隆后复跑 | `git clone -b main … && ./init.sh && ./tests/run-tests.sh all` → 87/0/0，rc=0 |
| G3 | 打 `rc2-freeze` 标签 | 新 main 上打，不要追旧 `rc1` |
| G4 | 按 §4.5 六步排练一次 | 每步有读数、每步能讲一句"为什么这样设计" |
| G5 | 收 6 份报告，检查 §5 五节齐全 | 缺一节退回；问题编号不连续的退回 |
| G6 | 汇总"未覆盖清单" | 至少含：cron 真实周期、零镜像冷启动、URL 含空格、并发 |

**合并顺序（与 §6 一致）**

```text
第 0 步  main ← #15 → #21（12-03 的 8 条 PR，先让 main 拿到脚本）
第 1 步  main ← ① fix/m2-gz-detect → ② fix/m5-deploy-log-baseline
              → ③ fix/m5-check-disk-target → ④ fix/m4-image-size
              → ⑤ test/dev-002-empty-section → ⑥ docs/test-manual-1204
第 2 步  main 上复跑 87 项 → 打 rc2-freeze → 通知全员改 clone main
```

**合并后的必查三项**（每次合并都要做，不是只做一次）

```bash
git log --oneline -3                              # 合并提交在
git diff --name-only HEAD^1 HEAD                  # 只含预期文件
./tests/run-tests.sh all; echo "rc=$?"            # 计数只增不减
```

