# logops 现场测试手册（2026-12-14 精简版）

> **顺序**：取代码 → 装 docker（若缺）→ `./init.sh --prepare` → 按模块跑。每模块一块指令 + 一张期望表，只填「实测 / 判定」两列。  
> **代码在 GitHub 的 `feat/ops-hooks` 分支（`032e671`）**；`rc1-integration` 仍是旧版 `d6667de`，没有 `--prepare`。  
> **判定只有三种**：`PASS` / `FAIL` / `NOT RUN`；没贴原始输出的一律 `NOT RUN`。

---

## 0 开工三步

### 0.1 取代码（二选一，都从 GitHub）

**A. 全新机器：直接 clone 分支**

```bash
cd ~

# 链路会抖（GnuTLS -110），最多重试 3 次；HTTP/1.1 比 HTTP/2 抗中断
for i in 1 2 3; do
  git -c http.version=HTTP/1.1 clone -b feat/ops-hooks https://github.com/Rose2476830928/logops.git ~/logops && break
  echo "第 ${i} 次失败，3s 后重试"
  sleep 3
done

cd ~/logops && git log --oneline -3
```

**B. 已有旧仓库（`rc1-integration`）：取新分支，不重 clone**

```bash
cd ~/logops

# 先确认当前目录还在（在仓库里执行过 rm -rf 的话，这一步会报错，见 0.5 末行）
pwd

# 把远端新分支取下来
for i in 1 2 3; do
  git -c http.version=HTTP/1.1 fetch origin feat/ops-hooks:refs/heads/feat/ops-hooks && break
  echo "第 ${i} 次失败，3s 后重试"
  sleep 3
done

# 切过去；.env 与 data/logs 是 gitignored，会原样保留
git checkout feat/ops-hooks
git log --oneline -3
```

两条路都必须看到这三个 commit（从新到旧）：

```
032e671 test(m5): crontab 断言改为「每条任务都用 @REPO@ 占位」
557ecd8 feat(ops): 预留四个加分项接口（体积度量/日志轮转/备份恢复/静态看板）
250ceee feat(init): 新增 --prepare 环境铺设（依赖/运行时/镜像/端口）
```

### 0.2 装 docker（只有机器上没有 docker 时才做）

```bash
# 先确认到底有没有；有版本号就跳过本节
docker version --format '{{.Server.Version}}'

# 没有 docker：装三个包（docker 引擎 + compose 插件 + shellcheck）
usermod -aG sudo G06
sudo apt-get update
sudo apt-get install -y docker.io docker-compose-v2 shellcheck

# 把自己加进 docker 组（否则每条 docker 命令都要 sudo）
sudo usermod -aG docker "$USER"

# 重新登录生效，或者本次临时用 newgrp
newgrp docker

# 复验：两个版本号都要出来
docker version --format '{{.Server.Version}}'
docker compose version --short
```

### 0.3 铺环境（一条命令）

```bash
cd ~/logops

# 体检 + 缺啥装啥 + 清本项目残留容器 + 查基础镜像 + 查端口，随后照常初始化
./init.sh --prepare
echo "rc=$?"

# 铺完看证据：每步一行 [OK]/[WARN]/[FAIL]
cat data/logs/prepare-report.txt
```

- 没外网时：`./init.sh --prepare --offline`（只体检、不装，缺什么给可复制命令）。
- 要「彻底从零」（上一组的 `.env`、日志、报告都不要）：`./init.sh --prepare --purge`（先归档到 `.prepare-backup/<时间戳>/`，可回溯）。
- 基础镜像缺失时：`docker pull nginx:1.27-alpine`（构建前 `--prepare` 也会尝试拉一次）。

### 0.4 三条自检（贴完再往下）

```bash
cd ~/logops
git rev-parse --short HEAD                    # 032e671
docker version --format '{{.Server.Version}}' # 有版本号
docker compose version --short                # 2.40.x
```

| #   | 检查点       | 期望                                                     | 实测 | 判定 |
| --- | --------- | ------------------------------------------------------ | -- | -- |
| 0.1 | 代码版本      | `HEAD` = `032e671`，`./init.sh --help` 里能看到 `--prepare` |    |    |
| 0.2 | docker 引擎 | 有 Server 版本号                                           |    |    |
| 0.3 | compose   | `v2.x`                                                 |    |    |
| 0.4 | 铺环境       | `--prepare` rc=0，`prepare-report.txt` 无 `[FAIL]`       |    |    |

### 0.5 这几种报错对照表（别当脚本坏）

| 现象                                                | 原因                                                    | 处置                                                                                                           |
| ------------------------------------------------- | ----------------------------------------------------- | ------------------------------------------------------------------------------------------------------------ |
| `Command 'docker' not found`                      | 机器没装 docker                                           | 做 §0.2                                                                                                       |
| `[ERROR] 参数: 未知参数 --prepare`                      | 代码是旧的（`d6667de` 及以前）                                  | 做 §0.1-B                                                                                                     |
| `docker compose 不可用` 但 `docker-compose` 存在        | 插件不在默认路径                                              | `--prepare` 会补软链；或 `sudo ln -sf $(command -v docker-compose) /usr/libexec/docker/cli-plugins/docker-compose` |
| `permission denied ... docker.sock`               | 不在 docker 组                                           | `sudo usermod -aG docker $USER` 后重新登录                                                                        |
| `GnuTLS recv error (-110)`                        | 链路抖动                                                  | 重试；`-c http.version=HTTP/1.1`                                                                                |
| `fatal: couldn't find remote ref feat/ops-hooks`  | 分支没推到远端（旧机器缓存）                                        | `git fetch origin` 再试；或确认远端有该分支                                                                              |
| `fatal: Unable to read current working directory` | **当前目录已被删掉**（例如在仓库里执行过 `rm -rf ~/logops`），bash 还记着旧路径 | 先 `cd ~`，再 `ls -d ~/logops*` 看还剩什么；没有就重新 clone                                                               |

---

## 模块 1　M1 `init.sh`：目录、`.env`、幂等

### 指令

```bash
cd ~/logops
./init.sh; echo "rc=$?"
sha256sum .env > /tmp/env.sha
./init.sh; echo "rc=$?"
sha256sum -c /tmp/env.sha
stat -c '%a %n' .env; ls -ld data/logs
./init.sh --help >/dev/null; echo "help=$?"
./init.sh --bogus >/dev/null 2>&1; echo "bogus=$?"
```

### 结果输出：  
[11:32:53] 开始初始化: /home/XUE/logops

[11:32:53] 目录已存在，跳过: data/logs

[11:32:53] 目录已存在，跳过: out

[11:32:53] 目录已存在，跳过: conf

[11:32:53] 日志目录权限: 777（供容器内非 root 进程写入）

[11:32:53] .env 已生成（DB_PASSWORD 为 16 位随机值，不打印内容）

[11:32:53] 环境报告: data/logs/init-report.txt

[11:32:53] 初始化完成（init.sh）

rc=0

[11:32:53] 开始初始化: /home/XUE/logops

[11:32:53] 目录已存在，跳过: data/logs

[11:32:53] 目录已存在，跳过: out

[11:32:53] 目录已存在，跳过: conf

[11:32:53] 日志目录权限: 777（供容器内非 root 进程写入）

[11:32:53] .env 已存在，跳过（不覆盖已有配置）

[11:32:53] 环境报告: data/logs/init-report.txt

[11:32:53] 初始化完成（init.sh）

rc=0

.env: OK

600 .env

drwxrwxrwx 2 XUE docker 4096 Dec 14 11:32 data/logs

help=0

bogus=2

XUE@iZbp1a0g2rtf6pxb8i4yxoZ:~/logops$  
期望

| #   | 检查点  | 期望                                    | 实测 | 判定 |
| --- | ---- | ------------------------------------- | -- | -- |
| 1.1 | 首次执行 | 裸 clone：`目录已存在，跳过`×3 + `.env 已生成`（目录由 `.gitkeep` 撑起）；二次 `已存在，跳过`；两次都 rc=0 |    |    |
| 1.2 | 二次幂等 | `.env 已存在，跳过`，rc=0                    |    |    |
| 1.3 | 哈希不变 | `.env: OK`                            |    |    |
| 1.4 | 权限   | `.env`=600，`data/logs`=777            |    |    |
| 1.5 | 参数码  | help=0，bogus=2                        |    |    |

**讲点**：幂等靠三处判断（目录存在跳过、`.env` 存在只校验不写、权限每次归一）。仓库自带 `data/logs/.gitkeep`、`out/.gitkeep`，所以**裸 clone 也打印「跳过」**——这是正常分支。要在现场证明「会建目录」，把目录挪走再跑一次：

```bash
cd ~/logops
mv out out.bak && ./init.sh 2>&1 | grep -E "创建目录|目录已存在"
mv out.bak out            # 还原
```

预期出现 `创建目录: out`，其余两行仍是「已存在，跳过」。

---

## 模块 2　M2 `analyze.sh`：六指标与复算

### 指令

```bash
cd ~/logops

# 输入：有真样例就拷，没有就造（裸机走 else，文件名就叫 sim-sample，别混）
if [ -f ./access-sample.log ]; then
  cp ./access-sample.log data/logs/access-sample.log
  L=data/logs/access-sample.log
else
  L=data/logs/sim-sample.log
  awk 'BEGIN{srand(20261207); split("/|/index.html|/article/1|/api/v1/users",U,"|"); split("200|200|200|301|404|500",S,"|");
       for(i=1;i<=100000;i++) printf "%s - - [07/Dec/2026:%02d:%02d:%02d +0800] \"GET %s HTTP/1.1\" %s 123 \"-\" \"UA\"\n",
         "10."int(rand()*3)"."int(rand()*255)"."int(rand()*255), int(rand()*24),int(rand()*60),int(rand()*60),
         U[1+int(rand()*4)], S[1+int(rand()*6)];}' > "$L"
fi
wc -l < "$L"; head -2 "$L"

# 参数四连
./analyze.sh --help >/dev/null; echo "help=$?"
./analyze.sh >/dev/null 2>&1; echo "缺参=$?"
./analyze.sh --log "$L" --top 0 >/dev/null 2>&1; echo "top0=$?"
./analyze.sh --log /nonexistent >/dev/null 2>&1; echo "无文件=$?"

# 正式分析 + 复算（误差必须 0）
./analyze.sh --log "$L" --top 10 --out out/demo
cat out/demo/summary.csv
grep -c '^## ' out/demo/report.md
wc -l < "$L"
awk '{print $1}' "$L" | sort -u | wc -l
awk '{print $7}' "$L" | sort | uniq -c | sort -rn | head -3
awk '{print $9}' "$L" | sort | uniq -c | sort -k2,2n
awk '$9 ~ /^5/' "$L" | wc -l
awk '{split($4,t,":"); print t[2]}' "$L" | sort | uniq -c | sort -rn | head -3
awk 'NF<9 || $9 !~ /^[0-9][0-9][0-9]$/' "$L" | wc -l
```

### 期望

| #   | 检查点  | 期望                       | 实测 | 判定 |
| --- | ---- | ------------------------ | -- | -- |
| 2.1 | 输入就位 | `wc -l` = 100000         |    |    |
| 2.2 | 参数码  | 0 / 2 / 2 / 1            |    |    |
| 2.3 | 产物结构 | csv 12 行；report 5 个 `##` |    |    |
| 2.4 | 六指标  | 脚本值 = 手工值（逐项）            |    |    |

**两套期望值**（判据只看「脚本=手工」，不看具体数字）：

| 指标          | 真样例 `access-sample.log` | 合成 `sim-sample.log`（每次不同） |
| ----------- | ----------------------- | ------------------------- |
| 总请求 / 独立 IP | 100000 / 500            | 100000 / 约 7.8 万          |
| TOP1        | `/article/37` 2235      | `/index.html` 约 2.5 万     |
| 5xx         | 2089                    | 约 1.6 万                   |

---

## 模块 3　M3 `Dockerfile`：镜像、非 root、健康检查

### 指令

```bash
cd ~/logops
grep -nE '^(FROM|COPY|RUN|USER|EXPOSE|HEALTHCHECK)' Dockerfile
docker build -q -t logops-web:check . && docker images logops-web:check --format '{{.Size}}'
docker run -d --name m3 -p 127.0.0.1::8080 logops-web:check
TP=$(docker port m3 8080 | head -1 | awk -F: '{print $NF}'); echo "TP=$TP"
docker exec m3 whoami; docker exec m3 id
sleep 10; docker inspect -f '{{.State.Health.Status}}' m3
curl -s -o /dev/null -w 'root=%{http_code}\n' "http://127.0.0.1:$TP/"; curl -s "http://127.0.0.1:$TP/healthz"; echo
docker rm -f m3
```

### 期望

| #   | 检查点    | 期望                | 实测 | 判定 |
| --- | ------ | ----------------- | -- | -- |
| 3.1 | 指令齐全   | 命中 7 行（无 WORKDIR） |    |    |
| 3.2 | 体积     | 73.7MB（<300MB）    |    |    |
| 3.3 | 非 root | `nginx` / uid=101 |    |    |
| 3.4 | 健康     | 10s 后 `healthy`   |    |    |
| 3.5 | 端点     | 200 / `ok`        |    |    |

---

## 模块 4　M4 `compose.yml`：编排

### 指令

```bash
cd ~/logops
docker compose config --quiet; echo "config=$?"
docker compose config --services
docker compose config | sed -n '/ports:/,/restart:/p'
docker compose config | grep -c 'read_only: true'
docker compose config | grep -c healthcheck
```

### 期望

| #   | 检查点  | 期望                      | 实测 | 判定 |
| --- | ---- | ----------------------- | -- | -- |
| 4.1 | 可解析  | `config=0`              |    |    |
| 4.2 | 服务名  | 只有 `web`                |    |    |
| 4.3 | 只读卷  | `read_only: true` = 1   |    |    |
| 4.4 | 探针位置 | `healthcheck` = 0（在镜像层） |    |    |

---

## 模块 5　M5 `deploy.sh`：一键部署

### 指令

```bash
cd ~/logops
PORT=$(awk -F= '/^WEB_PORT=/{print $2}' .env); PORT=${PORT:-8080}; echo "PORT=$PORT"
ss -ltn 2>/dev/null | grep ":$PORT" || echo "端口 $PORT 空闲"
time ./deploy.sh
docker compose ps
curl -s -o /dev/null -w 'root=%{http_code}\n' "http://localhost:$PORT/"
curl -s -o /dev/null -w 'report=%{http_code}\n' "http://localhost:$PORT/report/"
grep -c healthz data/logs/access.log || true
```

### 期望

| #   | 检查点   | 期望                          | 实测 | 判定 |
| --- | ----- | --------------------------- | -- | -- |
| 5.1 | 部署成功  | rc=0，六步全过                   |    |    |
| 5.2 | 耗时    | ≤10 分钟（本机 7–8s；首次含拉镜像约 13s） |    |    |
| 5.3 | 健康    | `Up (healthy)`              |    |    |
| 5.4 | 端点    | root=200 / report=200       |    |    |
| 5.5 | 探活不污染 | `grep -c healthz` = 0       |    |    |

**第 5 步的 curl 不是装饰**：`verify_access` 先验 200，再等 `access.log` 行数 >0（上限 15s），否则 `die`。

---

## 模块 6　M5 `check.sh`：正常 → 故障 → 恢复

### 指令

```bash
cd ~/logops
./check.sh; echo "rc=$?"
docker compose stop web
./check.sh; echo "rc=$?"
tail -n 2 data/logs/alert.log
docker compose start web; sleep 6
./check.sh; echo "rc=$?"
cp .env /tmp/env.bak; sed -i 's/^DISK_THRESHOLD=.*/DISK_THRESHOLD=0/' .env
./check.sh; echo "阈值=$?"; cp /tmp/env.bak .env
```

### 期望

| #   | 检查点        | 期望                             | 实测 | 判定 |
| --- | ---------- | ------------------------------ | -- | -- |
| 6.1 | 正常         | 4 项 OK，rc=0                    |    |    |
| 6.2 | 停机         | rc=1                           |    |    |
| 6.3 | 告警落盘       | alert.log 新增 2 行（容器 + 端口）      |    |    |
| 6.4 | 恢复         | rc=0                           |    |    |
| 6.5 | 阈值读 `.env` | `DISK_THRESHOLD=0` → 磁盘告警 rc=1 |    |    |

---

## 模块 7　数据持久化

### 指令

```bash
cd ~/logops
sha256sum data/logs/access.log out/report.md out/summary.csv > /tmp/before.sha
docker inspect "$(docker compose ps -q web)" --format '{{json .Mounts}}'
docker volume ls --format '{{.Name}}' | grep logops || echo "无 logops 卷"
docker compose restart web
sha256sum -c /tmp/before.sha
docker compose down
ls -l data/logs out
docker compose up -d
```

### 期望

| #   | 检查点            | 期望                             | 实测 | 判定 |
| --- | -------------- | ------------------------------ | -- | -- |
| 7.1 | 挂载两条           | logs RW=true / report RW=false |    |    |
| 7.2 | 无 named volume | `无 logops 卷`                   |    |    |
| 7.3 | 重启不丢           | 三行 `OK`                        |    |    |
| 7.4 | `down` 后仍在     | 三个文件都在                         |    |    |

---

## 模块 8　cron：模板、安装、最小环境

### 指令

```bash
cd ~/logops
cat conf/crontab
systemctl is-active cron 2>/dev/null || service cron status 2>/dev/null || pgrep -a cron
sed "s|@REPO@|$(pwd)|g" conf/crontab > /tmp/logops.cron
grep -vE '^#|^$' /tmp/logops.cron
crontab -l > "$HOME/crontab.backup" 2>/dev/null || true
crontab /tmp/logops.cron && crontab -l
env -i /bin/bash -c "cd \"$(pwd)\" && ./check.sh"; echo "最小环境=$?"
[[ -s "$HOME/crontab.backup" ]] && crontab "$HOME/crontab.backup" || crontab -r
```

### 期望

| #   | 检查点  | 期望                                    | 实测 | 判定 |
| --- | ---- | ------------------------------------- | -- | -- |
| 8.1 | 任务条数 | **3 条**（巡检 / 日报 / 轮转），全部含 `cd @REPO@` |    |    |
| 8.2 | 安装   | `crontab -l` 可见三行                     |    |    |
| 8.3 | 最小环境 | `最小环境=0`（与前台一致）                       |    |    |
| 8.4 | 已还原  | `crontab -l` 为空                       |    |    |
| 8.5 | 周期真跑 | 等 5 分钟看 `cron-check.log`（没等就 NOT RUN） |    |    |

---

## 模块 9　全量回归与静态检查

### 指令

```bash
cd ~/logops
time ./tests/run-tests.sh all; echo "rc=$?"
bash -n ./*.sh && echo "语法 OK"
shellcheck -x init.sh analyze.sh check.sh deploy.sh; echo "shellcheck=$?"
```

### 期望

| #   | 检查点  | 期望                       | 实测 | 判定 |
| --- | ---- | ------------------------ | -- | -- |
| 9.1 | 全量   | 82 通过 / 0 失败 / 0 跳过，rc=0 |    |    |
| 9.2 | 耗时   | 34–39s 量级                |    |    |
| 9.3 | 语法   | `语法 OK`                  |    |    |
| 9.4 | 静态检查 | rc=0（四个交付脚本 0 告警）        |    |    |


## 附录 A　一页速查

| 目的    | 命令                                                                              | 期望                 |
| ----- | ------------------------------------------------------------------------------- | ------------------ |
| 取代码   | `git clone -b feat/ops-hooks https://github.com/Rose2476830928/logops.git`      | `HEAD` = `032e671` |
| 升级旧仓库 | `git fetch origin feat/ops-hooks:feat/ops-hooks && git checkout feat/ops-hooks` | 同上                 |
| 装依赖   | `sudo apt install -y docker.io docker-compose-v2 shellcheck`                    | 版本号可打印             |
| 铺环境   | `./init.sh --prepare`                                                           | rc=0，报告无 `[FAIL]`  |
| 初始化   | `./init.sh` ×2                                                                  | 第二次「已存在，跳过」        |
| 分析    | `./analyze.sh --log "$L" --top 10 --out out/demo`                               | 12 行 csv + 5 节报告   |
| 部署    | `./deploy.sh`                                                                   | 7–8s，healthy，200   |
| 巡检    | `./check.sh` / 停容器后                                                             | rc=0 / rc=1 + 两行告警 |
| 持久化   | `inspect Mounts` → `down` → `ls`                                                | 两条 bind，文件仍在       |
| 回归    | `./tests/run-tests.sh all`                                                      | 82/0/0             |
| 备份    | `./deploy.sh --backup` / `--restore <f>`                                        | 1.1MB + `校验通过`     |
| 看板    | `curl .../report/dashboard.html`                                                | 200                |

## 附录 B　坑与口径

| 现象                                         | 原因 / 口径                                                |
| ------------------------------------------ | ------------------------------------------------------ |
| `Command 'docker' not found`               | 机器没装；`sudo apt install -y docker.io docker-compose-v2` |
| `未知参数 --prepare`                           | 代码是旧的；换 `feat/ops-hooks`（0.1-B）                        |
| `couldn't find remote ref feat/ops-hooks`  | 本地缓存旧；`git fetch origin` 后重试                           |
| `Unable to read current working directory` | 当前目录被删（在仓库里跑过 `rm -rf ~/logops`）；`cd ~` 后重来            |
| 首次 `init.sh` 就打印「目录已存在，跳过」           | 正常：仓库带 `data/logs/.gitkeep`、`out/.gitkeep`；要演示建目录见模块 1 讲点 |
| `docker compose 不可用`                       | 插件不在默认路径；`--prepare` 补软链，或手动 `ln -sf`                  |
| `GnuTLS recv error (-110)`                 | 链路抖动，重试 + `-c http.version=HTTP/1.1`                   |
| 合成日志数字与手册不同                                | `rand()` 依 awk 实现；只看「脚本=手工」                            |
| `out/report.md` 只有几十行                      | 被 `deploy.sh` 覆盖；分析一律 `--out out/demo`                 |
| 恢复后 `deploy` 报「属主 1000、权限 644」             | `--restore` 已自动 `chmod 666`；手工解包需自己补                   |
| 看板红框「读取 summary.csv 失败」                    | 必须经 `/report/` 访问；`file://` 不能 fetch                   |
| `run-tests.sh m9` 打印 `0 通过` rc=0           | 假绿：`rc1` 缺节名校验，`feat/ops-hooks` 未修                     |
| 「按小时」是 UTC                                 | 容器内 nginx 用 UTC，讲时说明                                   |
| 课程「五个可执行脚本」                                | 实有 5 个：4 交付 + `tests/run-tests.sh`                     |
| 课程 M4 说「挂载 conf」                           | 实际 `COPY` 进镜像，配置跟版本走                                   |
