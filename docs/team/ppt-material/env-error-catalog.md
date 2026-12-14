# 环境与网络类问题台账 · 2026-12-14（ECS 现场）

> **用途**：答辩「测试与纠错」章节的证据册。每条给「现象原文 → 命令 → 归因（哪一层）→ 影响面 → 处置 → 复验边界」。
> **与已有两册的关系**：**不重复**。命令行层看 `cli-error-catalog.md`（C-01 重定向、C-02 变量丢失）；部署层看 `deploy-error-catalog.md`（F-01…F-08）。本册只收 2026-12-14 阿里云 ECS 上新增的**环境/网络/操作**类，以及本轮的两条代码缺陷。
> **编号**：`E-` = 环境/网络/操作（非代码缺陷）；`B-` = 代码缺陷（Bug）。避开项目既有的决策编号 `D-00…D-16`。

## 1 汇总

| 编号 | 一句话 | 层 | 影响模块 | 当前状态 |
|---|---|---|---|---|
| E-01 | 机器完全没装 docker | 环境 | 全部容器相关 | 已解决（装包） |
| E-02 | `registry-1.docker.io` 被 DNS 污染，解析到 4 个不同假 IP | **网络** | M3 / M5 / M7（连锁） | 未解决（需加速器/换 DNS/带 tar） |
| E-03 | `buildx isn't installed`（compose 回退 legacy builder） | 环境 | 无（仅 WARN） | 可忽略（详见 F-07） |
| E-04 | 缺 `shellcheck`（rc=127） | 环境 | M9 静态检查 | 已解决（装包） |
| E-05 | `Unable to read current working directory` | 操作 | 所有 git 命令 | 已解决（`cd ~` 重来） |
| E-06 | 多行命令粘成一行，`cd` 吃了两个参数 | 操作 | 单条命令 | 已解决（逐行粘） |
| E-07 | 首次 `init.sh` 就打印「目录已存在，跳过」 | 认知 | M1 判定 | 非缺陷（`.gitkeep` 撑着） |
| B-01 | `run-tests.sh m9` → `0 通过` 且 rc=0（假绿） | 代码 | 测试可信度 | **未修**（修复在 test 分支） |
| B-02 | 恢复备份后日志属主 1000 / 644，容器写不进 | 代码 | M5/M7/备份恢复 | 已修（`--restore` 内 `chmod`） |

**结论一句话**：9 条里 **7 条不是代码缺陷**（5 条环境、2 条操作/认知），2 条是代码缺陷且只影响「测试可信度」与「备份恢复」，**主功能路径 0 缺陷**。

## 2 主线：一条根因，三个模块，八条报错

```
无 docker（E-01）
  └─ 装 docker 后：compose 插件不在默认路径（历史问题，--prepare 已补软链）
       └─ 拉基础镜像 → registry-1.docker.io DNS 污染（E-02）
            ├─ M3  docker build      → failed to resolve reference … i/o timeout
            ├─ M5  deploy.sh 第2步    → failed to solve: DeadlineExceeded … i/o timeout
            └─ M7  inspect/ps/hash   → invalid container name / No such file ×2 / sha256sum 空校验
```

**上片时只讲这一张图**：排查的第一课是分清「根因」与「连锁」——8 条报错里只有 1 条是新的（E-02），其余 7 条都是它生出来的。

## 3 逐条明细

### E-01　机器没有 docker

- **现象原文**：`Command 'docker' not found, but can be installed with: apt install docker.io … Ask your administrator to install one of them.`
- **命令**：`docker version --format '{{.Server.Version}}'`
- **归因**：环境层。不是仓库、不是脚本；`init.sh` 的依赖检查会 `[ERROR] 依赖: 缺少命令: docker` 并 rc=1（**这是设计行为**）。
- **影响**：M3–M8、M10 全部无法开始。
- **处置**：`sudo apt install -y docker.io docker-compose-v2 shellcheck` + `sudo usermod -aG docker $USER` + 重登/`newgrp docker`。
- **复验边界**：装完后 `docker version` 有 Server 版本号；`docker ps` 不需 sudo。

### E-02　`registry-1.docker.io` 的 DNS 被污染

- **现象原文**（四次构建，四个不同地址）：
  ```
  dial tcp 31.13.68.169:443: i/o timeout        ← Facebook 网段
  dial tcp 108.160.170.44:443: i/o timeout      ← Dropbox 网段
  dial tcp 118.184.26.113:443: i/o timeout
  dial tcp 69.30.25.21:443: i/o timeout
  failed to solve: DeadlineExceeded: nginx:1.27-alpine: failed to resolve source metadata
  ```
- **命令**：`docker build -q -t logops-web:check .`；诊断 `getent hosts registry-1.docker.io`
- **归因**：**网络层**。同一域名每次解析到不同地址、且都不属于 Docker Hub（本文档写作时本机 WSL 解析到 `2a03:2880:f112:83:face:b00c:0:25de`，同样是假地址；本机能 pull 只因镜像早有缓存）。
- **影响**：M3 构建、M5 部署、M7 持久化三块全部阻塞；因此 **M9 全量回归也跑不了**（m3/m4 用例要镜像）。
- **处置**（三选一，脚本已经支持第 1 条）：
  ```bash
  REGISTRY_MIRROR=https://<你的ID>.mirror.aliyuncs.com ./init.sh --prepare   # 自动写 daemon.json 并重启 docker
  sudo sh -c 'echo nameserver 223.5.5.5 > /etc/resolv.conf'                  # 换 DNS 后重试
  docker save nginx:1.27-alpine | gzip > nginx.tgz && docker load -i nginx.tgz  # 带镜像
  ```
  若本地已有任意 `nginx:*`：`docker tag nginx:<tag> nginx:1.27-alpine` 即命中本地，构建不联网。
- **复验边界**：`docker images | grep nginx` 有 `1.27-alpine`；`docker build` 不再出现 `resolve reference`。
- **易错判断**：换用 `python:3-alpine` **无效**——同一个 registry、同一条 DNS；且换 base 会破坏 `/report/` alias、`/healthz`、access_log 格式、uid101 非 root、busybox wget 探针。

### E-03　`buildx isn't installed`

- **现象原文**：`WARN[0000] Docker Compose is configured to build using Bake, but buildx isn't installed` + `DEPRECATED: The legacy builder is deprecated`
- **归因**：环境层，**仅提示**。compose 自动回退 legacy builder，构建照常（本次构建确实进了 `Step 1/9`）。
- **处置**：可忽略；要消掉安装 `docker-buildx-plugin`。
- **已有记录**：`deploy-error-catalog.md` 的 **F-07**，本条只做交叉引用，不重复分析。

### E-04　缺 shellcheck

- **现象原文**：`shellcheck: command not found`，`echo $?` 得 **127**
- **归因**：环境层。四个交付脚本本身没有告警，是**检查工具没装**。
- **处置**：`sudo apt install shellcheck`；复验 `shellcheck --version` 有版本号、`shellcheck -x init.sh analyze.sh check.sh deploy.sh` 无输出 rc=0。

### E-05　`Unable to read current working directory`

- **现象原文**：`fatal: Unable to read current working directory: No such file or directory`（同一 `for` 循环里连报三次）
- **命令**：`git fetch origin feat/ops-hooks:refs/heads/feat/ops-hooks`
- **归因**：**操作层**。shell 的当前目录被删了（在仓库里执行过 `rm -rf ~/logops`），bash 仍记着旧路径；任何要 `getcwd()` 的命令都会这样报，与 git、网络、凭据无关。
- **处置**：`cd ~` → `ls -d ~/logops*` → 不存在则重新 `git clone -b feat/ops-hooks …`。**别在仓库里删仓库**。
- **复验边界**：`pwd` 能打印；`git status` 不报错。

### E-06　多行命令粘成一行

- **现象原文**：`cd ~/logops docker build -q -t logops-web:check .` → `cd` 收到两个参数
- **归因**：操作层。终端把两行合成一行；后半截仍执行，于是输出看起来「cd 之后再 build」，其实参数已错。
- **处置**：逐行粘；或写成 `cd ~/logops && docker build …`。

### E-07　首次 `init.sh` 就打印「目录已存在，跳过」

- **现象原文**：`目录已存在，跳过: data/logs / out / conf`
- **归因**：**不是缺陷**。仓库跟踪 `data/logs/.gitkeep`、`out/.gitkeep`，`conf/` 因 `nginx.conf`/`crontab`/`dashboard.html` 被跟踪，裸 clone 后三个目录本就在 → `make_dirs` 走幂等分支。
- **要演示「会建目录」**：`mv out out.bak && ./init.sh | grep 创建目录 && mv out.bak out`（实测会打印 `创建目录: out`）。
- **判定口径**：`init.sh` 的验收点看的是「幂等 + `.env` 不被覆盖 + 退出码」，不是「首次必须建目录」。

### B-01　`m9` 假绿（未知节返回 0）

- **现象原文**：`bash tests/run-tests.sh m9` → `结果: 0 通过, 0 失败, 0 跳过`，`rc=0`
- **归因**：代码缺陷。`rc1-integration`(247f852) 的 `run-tests.sh` 没有节名校验，未知节什么都不跑却退 0 —— 典型「假绿」。
- **影响**：只影响测试可信度，不影响功能；但老师若现场敲错节名，会看到“0 通过还退 0”。
- **现状**：修复（6 行 `case` 校验）只在 `test/baseline-1205`，**未回 `rc1` / `feat/ops-hooks`**。
- **处置**：演示时跳过该命令；被问到照实说「已定位、修复在测试分支、按规约不擅自改交付脚本」。

### B-02　恢复备份后容器写不进日志

- **现象原文**：`[ERROR] 前置: 日志文件 data/logs/access.log 属主 1000、权限 644，容器内 nginx(101) 无法写入`
- **归因**：代码缺陷（恢复流程缺权限归一）。`tar` 解包后属主是「执行恢复的人」，容器内 uid101 写不进。
- **处置**：`--restore` 内已补 `chmod 666 data/logs/*.log` + `chmod 777 data/logs`。
- **值得表扬的一点**：`deploy.sh` 的前置校验**当场拦住**，没有等容器起来才出现「首页 200 但日志为空」的隐性故障。

## 4 上片直出（四页文案，可直接贴 PPT）

| 页 | 标题 | 内容（一行一 bullet） | 证据 |
|---|---|---|---|
| 1 | 一条根因，八条报错 | 无 docker → 装好 → DNS 污染 → 构建失败 → 连锁报错；8 条里只有 1 条是新的 | 第 2 节故障链图 |
| 2 | 怎么判定是 DNS，不是脚本 | 同一域名四次解析到 4 个不同 IP，且都不是 Docker Hub；换 python 镜像也没用（同 registry 同 DNS） | 四行 `dial tcp …` 原文 |
| 3 | 脚本在失败时做了什么 | 构建失败**保留旧容器**、不 `down`；`--prepare` 不卡住，打印诊断与三条修复路径 | `[ERROR] 构建: … 已保留原有容器` |
| 4 | 我们也能自己发现假绿 | `m9` 未知节 0 通过还 rc=0；一条断言从「恰好两条」改成「每条都用 `@REPO@` 占位」 | `结果: 0 通过, 0 失败, 0 跳过` |

## 5 未纳入本册

| 已有编号 | 内容 | 去哪看 |
|---|---|---|
| F-01…F-08 | 部署期报错（端口误判、健康为空、日志权限自愈、buildx 噪音） | `deploy-error-catalog.md` |
| C-01 | `<f>` 被当输入重定向，rc=1 不是脚本报的 | `cli-error-catalog.md` |
| C-02 | `$REPO` 为空导致 `/data/logs/...` | 同上 |
| G-01 | 端口归属误判（跨项目占用） | `docs/team/2026-12-07-acceptance-run.md` §5 |
