# logops 现场测试手册（2026-12-14 演示版）

> **每个模块只敲 2–5 行**：先照抄「演示指令」，跑完把终端内容贴进「真实输出」，再在判定表里打勾。
> **代码在 `feat/ops-hooks`（`032e671`）**；`rc1-integration` 是旧版，没有 `--prepare`。
> 判定只填 `PASS` / `FAIL` / `NOT RUN`；判定表只留关键 3–4 项，其余见附录 C。

---

## 0 开工（三条命令，装完再往下）

### 0.1 取代码

```bash
cd ~

# 全新机器：直接 clone 分支（带 3 次重试，链路会抖）
for i in 1 2 3; do git -c http.version=HTTP/1.1 clone -b feat/ops-hooks https://github.com/Rose2476830928/logops.git ~/logops && break; sleep 3; done

# 已有旧仓库：只取分支（.env 与日志保留）
# cd ~/logops && git fetch origin feat/ops-hooks:feat/ops-hooks && git checkout feat/ops-hooks

cd ~/logops && git log --oneline -3
```

### 0.2 装 docker（没有 docker 的机器才做）

```bash
docker version --format '{{.Server.Version}}' || {
  sudo apt-get update && sudo apt-get install -y docker.io docker-compose-v2 shellcheck
  sudo usermod -aG docker "$USER"; echo "重新登录或 newgrp docker 后继续"
}
docker compose version --short
```

### 0.3 铺环境

```bash
cd ~/logops && ./init.sh --prepare; echo "rc=$?"
cat data/logs/prepare-report.txt
```

**真实输出（贴 0.1–0.3 的全部输出）**

```text
（粘贴）
```

| # | 检查点 | 期望 | 判定 |
|---|---|---|---|
| 0.1 | 代码版本 | `032e671`，`init.sh --help` 含 `--prepare` |  |
| 0.2 | docker / compose | 有版本号 / `v2.x` |  |
| 0.3 | 铺环境 | rc=0，报告无 `[FAIL]` |  |

---

## 模块 1　M1 `init.sh`：幂等

**演示指令**

```bash
cd ~/logops
./init.sh; sha256sum .env > /tmp/env.sha; ./init.sh
sha256sum -c /tmp/env.sha; echo "rc=$?"
```

**真实输出**

```text
（粘贴）
```

| # | 检查点 | 期望 | 判定 |
|---|---|---|---|
| 1.1 | 两次都成功 | 首次 `.env 已生成`（目录由 `.gitkeep` 撑着，打印「跳过」正常）；二次 `已存在，跳过` |  |
| 1.2 | 哈希不变 | `.env: OK`，rc=0 |  |
| 1.3 | 参数码 | `./init.sh --help`→0；`./init.sh --bogus`→2 |  |

**要现场证明“会建目录”**（可选，30 秒）：`mv out out.bak && ./init.sh | grep 创建目录 && mv out.bak out`

---

## 模块 2　M2 `analyze.sh`：六指标

**演示指令**

```bash
cd ~/logops
# 没有真样例就造一份（10 万行）；有真样例则改成 cp 到 data/logs/access-sample.log
L=data/logs/sim-sample.log; awk 'BEGIN{srand(20261207); split("/|/index.html|/article/1|/api/v1/users",U,"|"); split("200|200|200|301|404|500",S,"|"); for(i=1;i<=100000;i++) printf "%s - - [07/Dec/2026:%02d:%02d:%02d +0800] \"GET %s HTTP/1.1\" %s 123 \"-\" \"UA\"\n", "10."int(rand()*3)"."int(rand()*255)"."int(rand()*255), int(rand()*24),int(rand()*60),int(rand()*60), U[1+int(rand()*4)], S[1+int(rand()*6)];}' > "$L"
./analyze.sh --log "$L" --top 10 --out out/demo
cat out/demo/summary.csv
wc -l < "$L"; awk '{print $1}' "$L" | sort -u | wc -l; awk '{print $9}' "$L" | sort | uniq -c
```

**真实输出**

```text
（粘贴）
```

| # | 检查点 | 期望 | 判定 |
|---|---|---|---|
| 2.1 | 输入就位 | `wc -l` = 100000 |  |
| 2.2 | 产物 | csv 12 行；report 5 个 `##` |  |
| 2.3 | 指标可复算 | csv 的 total/IP/四类 = 手工 awk 值（误差 0） |  |
| 2.4 | 参数码 | help=0 / 缺参=2 / `--top 0`=2 / 文件不存在=1 |  |

**口径**：合成样本数字每次不同（`rand()`），只看「脚本=手工」；真样例固定 100000 / 500 / 2089。

---

## 模块 3　M3 `Dockerfile`：镜像与非 root

**演示指令**

```bash
cd ~/logops
docker build -q -t logops-web:check . && docker images logops-web:check --format '{{.Size}}'
docker run -d --name m3 -p 127.0.0.1::8080 logops-web:check; sleep 10
docker exec m3 whoami; docker inspect -f '{{.State.Health.Status}}' m3
TP=$(docker port m3 8080 | awk -F: 'END{print $NF}'); curl -s "http://127.0.0.1:$TP/healthz"; echo; docker rm -f m3
```

**真实输出**

```text
（粘贴）
```

| # | 检查点 | 期望 | 判定 |
|---|---|---|---|
| 3.1 | 体积 | 73.7MB（<300MB） |  |
| 3.2 | 非 root | `nginx` |  |
| 3.3 | 健康与端点 | `healthy`，`/healthz` 返回 `ok` |  |

---

## 模块 4　M4 `compose.yml`：编排

**演示指令**

```bash
cd ~/logops
docker compose config --quiet && echo "config=OK"
docker compose config --services
docker compose config | grep -c 'read_only: true'; docker compose config | grep -c healthcheck
```

**真实输出**

```text
（粘贴）
```

| # | 检查点 | 期望 | 判定 |
|---|---|---|---|
| 4.1 | 可解析 | `config=OK` |  |
| 4.2 | 服务名 | `web` |  |
| 4.3 | 卷与探针 | `read_only`=1，`healthcheck`=0（在镜像层） |  |

---

## 模块 5　M5 `deploy.sh`：一键部署

**演示指令**

```bash
cd ~/logops
./deploy.sh; echo "rc=$?"
docker compose ps
curl -s -o /dev/null -w 'root=%{http_code} ' "http://localhost:8080/"; curl -s -o /dev/null -w 'report=%{http_code}\n' "http://localhost:8080/report/"
```

**真实输出**

```text
（粘贴）
```

| # | 检查点 | 期望 | 判定 |
|---|---|---|---|
| 5.1 | 六步通过 | rc=0，末两行给访问/报告地址 |  |
| 5.2 | 健康 | `Up (healthy)` |  |
| 5.3 | 端点 | root=200 / report=200 |  |
| 5.4 | 耗时 | ≤10 分钟（本机 7–8s） |  |

---

## 模块 6　M5 `check.sh`：故障与告警

**演示指令**

```bash
cd ~/logops
./check.sh; echo "rc=$?"
docker compose stop web; ./check.sh; echo "rc=$?"; tail -n 2 data/logs/alert.log
docker compose start web; sleep 6; ./check.sh; echo "rc=$?"
```

**真实输出**

```text
（粘贴）
```

| # | 检查点 | 期望 | 判定 |
|---|---|---|---|
| 6.1 | 正常 | 4 项 OK，rc=0 |  |
| 6.2 | 停机 | rc=1，alert.log 两行（容器 + 端口） |  |
| 6.3 | 恢复 | rc=0 |  |

---

## 模块 7　数据持久化

**演示指令**

```bash
cd ~/logops
docker inspect "$(docker compose ps -q web)" --format '{{range .Mounts}}{{.Destination}} rw={{.RW}}{{"\n"}}{{end}}'
sha256sum data/logs/access.log out/report.md > /tmp/b.sha
docker compose restart web; sha256sum -c /tmp/b.sha
docker compose down; ls out/report.md data/logs/access.log; docker compose up -d
```

**真实输出**

```text
（粘贴）
```

| # | 检查点 | 期望 | 判定 |
|---|---|---|---|
| 7.1 | 两条 bind | `/var/log/nginx rw=true`、`…/report rw=false` |  |
| 7.2 | 重启不丢 | 两行 `OK` |  |
| 7.3 | `down` 后仍在 | 两个文件都在（未用 `-v`） |  |

---

## 模块 8　cron：三条任务与最小环境

**演示指令**

```bash
cd ~/logops
grep -cE '^[0-9*]' conf/crontab; grep -vE '^#|^$' conf/crontab | tail -3
crontab -l > /tmp/cb 2>/dev/null; sed "s|@REPO@|$(pwd)|g" conf/crontab > /tmp/c && crontab /tmp/c && crontab -l | grep -c logops
env -i /bin/bash -c "cd \"$(pwd)\" && ./check.sh" >/dev/null 2>&1; echo "最小环境=$?"
[[ -s /tmp/cb ]] && crontab /tmp/cb || crontab -r; echo "已还原"
```

**真实输出**

```text
（粘贴）
```

| # | 检查点 | 期望 | 判定 |
|---|---|---|---|
| 8.1 | 三条任务 | 计数 3，全部含 `cd @REPO@` |  |
| 8.2 | 安装与最小环境 | `crontab -l` 三行；`最小环境=0` |  |
| 8.3 | 已还原 | `已还原` |  |
| 8.4 | 周期真跑 | 等 5 分钟看 `cron-check.log`（没等 → NOT RUN） |  |

---

## 模块 9　全量回归

**演示指令**

```bash
cd ~/logops
./tests/run-tests.sh all | tail -3
bash -n ./*.sh && shellcheck -x init.sh analyze.sh check.sh deploy.sh && echo "静态检查 OK"
```

**真实输出**

```text
（粘贴）
```

| # | 检查点 | 期望 | 判定 |
|---|---|---|---|
| 9.1 | 全量 | 82 通过 / 0 失败 / 0 跳过 |  |
| 9.2 | 语法与静态 | `静态检查 OK` |  |

---

## 模块 10　加分项（选做，四条各一行）

**演示指令**

```bash
cd ~/logops
docker images logops-web:1.0 --format '{{.Size}}'
./deploy.sh --backup | tail -2
curl -s -o /dev/null -w 'dashboard=%{http_code}\n' "http://localhost:8080/report/dashboard.html"
grep -c 'mtime +7' conf/crontab
```

**真实输出**

```text
（粘贴）
```

| # | 检查点 | 期望 | 判定 |
|---|---|---|---|
| 10.1 | 体积 | 73.7MB |  |
| 10.2 | 备份 | 打出 `backup/logops-data-<ts>.tar.gz` |  |
| 10.3 | 看板 | `dashboard=200` |  |
| 10.4 | 轮转 | 计数 1（cron 里有 `-mtime +7`） |  |

---

## 附录 A　一页速查

| 目的 | 命令 | 期望 |
|---|---|---|
| 取代码 | `git clone -b feat/ops-hooks https://github.com/Rose2476830928/logops.git` | `032e671` |
| 装依赖 | `sudo apt install -y docker.io docker-compose-v2 shellcheck` | 版本号 |
| 铺环境 | `./init.sh --prepare` | rc=0 |
| 初始化 | `./init.sh` ×2 | 第二次「跳过」 |
| 分析 | `./analyze.sh --log "$L" --top 10 --out out/demo` | 12 行 csv |
| 部署 | `./deploy.sh` | 7–8s，200 |
| 巡检 | `./check.sh` / 停容器后 | 0 / 1 |
| 持久化 | `inspect Mounts` → `down` → `ls` | 文件仍在 |
| 回归 | `./tests/run-tests.sh all` | 82/0/0 |
| 备份 | `./deploy.sh --backup` | 1.1MB + sha256 |
| 看板 | `curl .../report/dashboard.html` | 200 |

## 附录 B　坑与口径

| 现象 | 原因 / 口径 |
|---|---|
| `Command 'docker' not found` | 没装；`sudo apt install -y docker.io docker-compose-v2` |
| `未知参数 --prepare` | 代码旧；切 `feat/ops-hooks` |
| `couldn't find remote ref feat/ops-hooks` | 本地缓存旧；`git fetch origin` 重试 |
| `Unable to read current working directory` | 当前目录被删；`cd ~` 后重来 |
| 首次 init 就「目录已存在，跳过」 | 正常：`.gitkeep` 撑着；要演示建目录见模块 1 |
| `docker compose 不可用` | 插件不在默认路径；`--prepare` 补软链 |
| `GnuTLS recv error (-110)` | 链路抖动；重试 + `-c http.version=HTTP/1.1` |
| 合成样本数字与手册不同 | `rand()` 依 awk；只看「脚本=手工」 |
| `out/report.md` 只有几十行 | 被 `deploy.sh` 覆盖；分析用 `--out out/demo` |
| 恢复后 `deploy` 报「属主 1000、权限 644」 | `--restore` 已自动 `chmod 666` |
| 看板红框「读取 summary.csv 失败」 | 必须经 `/report/` 访问，`file://` 不能 fetch |
| `run-tests.sh m9` 打印 `0 通过` rc=0 | 假绿：`rc1` 缺节名校验，`feat/ops-hooks` 未修 |
| 课程「五个可执行脚本」 | 实有 5 个：4 交付 + `tests/run-tests.sh` |
| 课程 M4 说「挂载 conf」 | 实际 `COPY` 进镜像 |

## 附录 C　补证命令（不现场敲，报告取证用）

| 目的 | 命令 |
|---|---|
| 完整复算七项 | `wc -l < "$L"`；`awk '{print $1}' "$L"\|sort -u\|wc -l`；`awk '{print $7}' "$L"\|sort\|uniq -c\|sort -rn\|head -3`；`awk '{print $9}' "$L"\|sort\|uniq -c\|sort -k2,2n`；`awk '$9 ~ /^5/' "$L"\|wc -l`；`awk '{split($4,t,":");print t[2]}' "$L"\|sort\|uniq -c\|sort -rn\|head -3`；`awk 'NF<9 \|\| $9 !~ /^[0-9][0-9][0-9]$/' "$L"\|wc -l` |
| 边界三连 | `: > /tmp/empty.log; ./analyze.sh --log /tmp/empty.log --out /tmp/e; grep peak_hour, /tmp/e/summary.csv`；坏行 `printf 'garbage\n' > /tmp/bad.log; head -1 "$L" >> /tmp/bad.log; ./analyze.sh --log /tmp/bad.log --out /tmp/b`；`.gz` `gzip -c tests/fixtures/tiny.log > /tmp/t.gz; ./analyze.sh --log /tmp/t.gz --out /tmp/gz` |
| 无 named volume | `docker volume ls --format '{{.Name}}' \| grep logops \|\| echo 无 logops 卷` |
| 探活不写日志 | `grep -c healthz data/logs/access.log`（应 0） |
| 恢复演练 | `F=$(ls -t backup/*.tar.gz \| head -1); ./deploy.sh --restore "$F"; ./deploy.sh` |
| 轮转演练 | `mkdir -p out/2026-12-01; touch -d '8 days ago' out/2026-12-01; find out -maxdepth 1 -type d -mtime +7 -exec rm -rf {} +` |
| 镜像层来源 | `docker history --format '{{.Size}}\t{{.CreatedBy}}' logops-web:1.0 \| head -3` |
| 单节回归 | `./tests/run-tests.sh m5` |
