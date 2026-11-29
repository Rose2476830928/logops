# 容器与镜像 任务指南

> 角色：`container-image`　当前负责人：zy　GitHub：`zhangyannacl`（Write）
> 对应协作方案 v2.1 §3.1 第 4 行。唯一主文件：`compose.yml`（新增）；基线维护 `Dockerfile`、`.dockerignore`、`conf/nginx.conf`。
> 一句话：**`compose.yml` 是全组关键路径，晚一天集成晚一天；其余两个文件是已完成的基线，只维护不改写。**

---

## 1 我负责什么

| 文件 | 状态 | 你的责任 |
|---|---|---|
| `compose.yml` | **不存在**，本轮开发 | 全权负责人，关键路径 |
| `Dockerfile`（42 行） | 已实现（M3） | 基线维护。`HEALTHCHECK`（39-40 行）的语义归你，改前先报 |
| `conf/nginx.conf`（61 行） | 已实现（M3） | 基线维护。`listen 8080`（36 行）已冻结 |
| `.dockerignore` | 已实现 | 加排除项可直接改，删排除项要报 |
| `tests/run-tests.sh` 的 m4 节 | **不存在**，本轮新增 | 用例走 PR，由 `test-docs` 评审；不改框架 |
| `docs/module-notes/m3.md`、`m4.md` | 待写 | 第一次 PR 前必交（≤300 字，指行号） |

**不碰**：`init.sh`/`deploy.sh`（yy）、`analyze.sh`（lsy）、`check.sh`/`conf/crontab`（rxa）。

---

## 2 本节点要做什么

### 11-30 接口冻结会上必须当场定下（你在场，别等）

| 决策 | 你要的答案 | 定不下来怎么办 |
|---|---|---|
| D-05 日志挂载 | 挂整个 `/var/log/nginx` 目录，rw | 按 v2.1 §4.3 的默认方案直接开工：**挂整个目录 + 默认 bridge + 单端口**，不再等 |
| D-06 日志权限 | 保留 `chmod 777` 还是改 `chown 101:101` | 默认保留 777，报告写取舍；`chown` 需改 `init.sh`（yy 的文件），属跨模块 |
| D-08 服务名/端口 | `web` / 8080 | 已冻结，无争议 |

### 12-01——`compose.yml` 能 `config` 通过且能 `up`

当天门禁允许 `unhealthy`，但 `config` 必须零 warning。最小骨架：

```yaml
services:
  web:
    build: .
    image: logops-web:${IMAGE_TAG}
    ports:
      - "${WEB_PORT}:${WEB_INNER_PORT}"
    volumes:
      - ./data/logs:/var/log/nginx
      - ./out:/usr/share/nginx/html/report:ro
    restart: unless-stopped
    logging:
      options:
        max-size: "${LOG_MAX_SIZE}"
        max-file: "${LOG_MAX_FILE}"
```

四条来自 SPEC 的硬约束，违反必挂：

1. **不写 `version:`** —— Compose V2 已废弃，写了就出 warning（SPEC §8）。
2. **日志卷不能加 `:ro`** —— 只读挂载下 nginx `open()` 失败，容器启动即退出（风险 R11）。课程附录 A.3 的骨架里就写着 `:ro`，照抄必挂。
3. **只暴露一个端口** —— 不额外映射 80 或 443。
4. **不重复定义 `healthcheck`** —— 镜像里已有（`Dockerfile:39-40`），compose 再写一套会出现两套判定标准。

### 12-02～12-03——healthy + 日志落盘 + 重启存活

三件事都要有输出证据：

| 验收项 | 命令 | 期望 |
|---|---|---|
| 9 健康检查 | `docker compose ps` | 状态列含 `(healthy)` |
| 10 数据持久化 | 写几行日志后 `docker compose restart` | `wc -l data/logs/access.log` 行数不减 |
| 挂载生效 | `ls -l data/logs/access.log` | 文件存在、属主是容器 UID（`chown 101` 还是 root 用 `ls -ln` 看数字） |

**验证挂载真的生效**，而不是"容器里有日志"：

```bash
docker compose up -d && sleep 3
curl -s "http://localhost:${WEB_PORT}/healthz"        # 期望 ok（注意这条请求不打 access_log）
curl -s "http://localhost:${WEB_PORT}/" >/dev/null
wc -l data/logs/access.log                             # 期望 ≥1，且宿主能看到
```

`/healthz` 的 `access_log off` 是刻意的：探活请求污染访问统计，`analyze.sh` 会把它们算进总请求数。

### 复测镜像体积（M3 遗留的未核实项）

`73.7MB` 是 2026-11-26 的记录，本轮无 daemon 未复测（v2.1 §2.2）。你有 daemon，**必须重测并把命令与输出写进报告**：

```bash
docker images logops-web:${IMAGE_TAG} --format '{{.Repository}}:{{.Tag}} {{.Size}}'
```

判定是 `< 300MB`（课程 M3），不是"比上次小"。

---

## 3 交付物

| 交付物 | 形态 | 必备内容 |
|---|---|---|
| `compose.yml` | 文件 | 无 `version:`；服务名 `web`；单端口；日志卷 rw |
| m4 测试节 | PR 改 `tests/run-tests.sh`（`want m4` 分支） | ≥8 项：config 通过、up 后 healthy、access.log 有内容、restart 后仍在、`whoami` 非 root、镜像体积 < 300MB、日志卷非只读、无 `version:` 字段。**须含反向路径**（例如 `:ro` 挂载应导致启动失败——这是 R11 的活证据） |
| 挂载验证记录 | 节点报告内贴文本 | `ls -ln data/logs/`、`wc -l` 两次（restart 前后） |
| 镜像体积实测 | 节点报告内贴文本 | `docker images` 那一行原样 |
| `docs/module-notes/m3.md`、`m4.md` | 文件 | ≤300 字，≥2 处行号，≥1 条判断 |

---

## 4 验证命令

```bash
set -a; . ./.env; set +a        # 让 ${WEB_PORT} / ${IMAGE_TAG} 可用

# 配置合法性（零 warning）
docker compose config >/dev/null && echo "config-OK"

# 起服务
docker compose up -d
docker compose ps
docker inspect --format '{{.State.Health.Status}}' "$(docker compose ps -q web)"   # healthy

# 日志真的落到宿主
curl -s "http://localhost:${WEB_PORT}/" >/dev/null
wc -l data/logs/access.log

# 重启后日志仍在（持久化）
before=$(wc -l < data/logs/access.log)
docker compose restart
after=$(wc -l < data/logs/access.log)
echo "before=$before after=$after"

# 非 root
docker exec "$(docker compose ps -q web)" whoami        # 期望非 root

# 镜像体积
docker images logops-web:${IMAGE_TAG} --format '{{.Size}}'

# M4 用例
./tests/run-tests.sh m4; echo "exit=$?"
```

---

## 5 完成判定

| 项 | 判定（数字或状态） |
|---|---|
| config | `docker compose config >/dev/null` 退出 0，且 stderr 无 `version` 相关 warning |
| 健康 | `docker inspect` 返回 `healthy`；`compose ps` 显示 `(healthy)` |
| 日志 | `data/logs/access.log` 存在且 `wc -l` ≥ 1（由真实请求产生，不是手工 `echo`） |
| 持久化 | restart 前后行数不减 |
| 非 root | `whoami` 输出不是 `root` |
| 体积 | 实测值 < 300MB，报告写明数字与命令 |
| 契约 | `grep -c '^version:' compose.yml` 为 0；`grep -c ':ro' compose.yml` 为 1（只有 out 那一行） |
| 测试 | m4 节 ≥8 项全过 |

---

## 6 本轮不做

| 不做 | 理由 |
|---|---|
| 多阶段构建 | 本项目无构建期产物，收益为 0（D-13）。报告写评估结论即可 |
| 自定义网络 | 单服务，默认 bridge 足够（SPEC §8） |
| 建 db 服务 | 明确非目标（SPEC §1.2） |
| 用 `logging.max-size` 声称解决了 access.log 轮转 | 两者管的是不同文件（SPEC §9.4）：`max-size` 只管 dockerd 写的 json 日志，管不到 bind mount 里的 `access.log` |
| `docker compose down -v` | 删 named volume 且不可逆（红线）。演示前清理用 `down` 不带 `-v` |
| 改 `Dockerfile` 的探针命令 | 已 ACCEPTED；要改先提 Issue 并在 PR 里说明连带影响 |

---

## 7 审核关系

| 谁 | 审什么 |
|---|---|
| 你审 | `scripts-a`（yy）的 `deploy.sh` —— 重点：它轮询 healthy 的方式与你的服务名/容器名是否对得上 |
| 审你 | `scripts-a`（yy）（compose 与 deploy 的交互）、`ops-monitor`（rxa）（服务名与端口） |
| 接口告知义务 | `compose.yml` 合入当天，在群里说一句"服务名 web、宿主端口 8080、容器名由 compose 生成"，rxa 的 `check.sh` 依赖这句 |

---

## 8 答辩必须能回答

1. **bind mount 和 named volume 有什么区别？为什么 `down -v` 删不掉 `access.log`？** 这是 D-12 的技术依据，必须能讲清"删卷 ≠ 删目录"。
2. **`HEALTHCHECK` 检查失败会不会让容器重启？** 不会。healthcheck 只产出 healthy/unhealthy 标记，不改变进程状态；`restart:` 只在主进程退出时生效。
3. **为什么容器内端口是 8080 不是 80？** 非 root 进程绑 <1024 并非不可能（`setcap`、`sysctl net.ipv4.ip_unprivileged_port_start`、compose `cap_add`），选 8080 是可移植性取舍。
4. **`logging.options.max-size` 控制的是哪个文件？** `/var/lib/docker/containers/*/*-json.log`，不是 `data/logs/access.log`。

---

## 9 每日三行示例

```text
【12-01】zy（容器与镜像）
昨天：compose.yml 已合，docker compose config 零 warning；up 后 ps 显示 (healthy)
今天：补 m4 测试节（config/healthy/日志落盘/restart 存活/非 root/体积 6 项 + :ro 反向用例）
阻塞：data/logs 属主是 101 还是 root 需 ls -ln 确认；D-06 未裁决，暂按 777 走
```
