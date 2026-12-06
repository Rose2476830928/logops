# 2026-12-06 测试报告 —— container-image（zy）

> 一句话结论：M3 镜像 + M4 编排共 14 条用例（Z1—Z14），通过 14、失败 0、跳过 0；发现 1 个问题（测试断言口径，非代码缺陷）。运行环境为阿里云 ECS（Ubuntu 22.04、Docker 29.x、Compose v2），基线 `test/baseline-1205` 代码 `a55e45d`（HEAD `8505a9d` 为文档提交），全量 87 项通过。

## 1 功能认知
**我负责的模块**：M3 镜像（`Dockerfile`、`conf/nginx.conf`）+ M4 编排（`compose.yml`），对应手册 B.3 的 Z1—Z14。
**它在整条链里的位置**：上游是源码与 `.env`（`WEB_PORT`/`WEB_INNER_PORT`/`IMAGE_TAG`/`LOG_MAX_SIZE`/`LOG_MAX_FILE`），以及宿主两个 bind 目录 `data/logs/`、`out/`；产出是非 root、可探活的 nginx 镜像与单服务编排。下游：`deploy.sh` 等 healthy、`analyze.sh` 读落盘 `access.log`、`check.sh` 巡检、`/report/` 静态托管。

**实现思路（5 步，带行号）**：
1. 基础镜像 `nginx:1.27-alpine` —— `Dockerfile:12`；alpine 自带 busybox wget，探活不用额外装包（`:3-7,38-41`）。
2. 生成首页、建缓存目录并切非 root —— `Dockerfile:20-34`；`USER nginx`（`:34`）、`EXPOSE 8080`（`:36`）。
3. nginx 配置适配非 root —— `conf/nginx.conf:8,19-23,36`：pid 与 temp_path 放 `/tmp`，`listen 8080`。
4. 探活与统计隔离 —— `conf/nginx.conf:48-52` 的 `location = /healthz` 配 `access_log off`；`Dockerfile:40-41` 定义唯一 `HEALTHCHECK`。
5. 编排挂载与策略 —— `compose.yml:10-12`：日志卷 `./data/logs:/var/log/nginx`（rw）、报告卷 `./out:/usr/share/nginx/html/report:ro`、`restart: unless-stopped`；不写 `version:`、不重复 healthcheck。

**关键决策（写被否掉的方案）**：
- 选 alpine，**没选** `nginx:latest`（Debian）：后者无 curl/wget，HEALTHCHECK 要装包；实测 73.7MB（`Dockerfile:3-7,12`，Z1 读数）。
- 选「挂整个 `/var/log/nginx` 且不 `:ro`」，**没选**「挂 `access.log` 单文件或 `:ro`」：官方镜像中 `access.log → /dev/stdout` 是符号链接，挂单文件会被挡住（`Dockerfile:29-30`、`compose.yml:10`；Z8=0、Z12=rw）。
- 选「HEALTHCHECK 只在镜像定义一次」，**没选**「compose 里再加」：避免 config 出现两处探针（`Dockerfile:40-41`；Z10=0）。

**我判断该改 / 不该改**：不该改 `conf/nginx.conf:48-52` 或 `compose.yml:10`——Z5 的 19982 是样例数据自带，不是探活污染；该改的是手册 Z5 的绝对值断言口径，属口径争议，转 D-xx 由组长裁决。

**我不碰什么**：不改 `init.sh`/`analyze.sh`/`check.sh`/`deploy.sh`（M1/M2/M5 属 yy、rxa），不改 `tests/run-tests.sh`（zww 负责），不替组长合并。

**踩过的坑**：Z5 期望 0 实测 19982；定位到样例 URL 池自带 `/healthz`（`awk split("/ /healthz ...", u, " ")`）；用增量法 before==after 判定探活不写日志，避免误判为缺陷。

**必答四题口径**：① 日志卷 `:ro` 时 nginx `open()` 失败退出，但 `up -d` 只保证容器创建、不保证进程健康，仍返回 0，错误延迟到 `deploy.sh` 等 healthy 才暴露；挂载覆盖的是 `access.log → /dev/stdout` 符号链接。② healthcheck 只打标签、不改容器状态；`restart` 只在进程退出时拉起，进程活着但 unhealthy 不会退出，故不触发重启。③ `max-size` 只约束 dockerd 的 json 日志，`access.log` 是 bind mount 文件，要轮转靠宿主 logrotate/cron。④ compose 重复定义会让 config 出现两处探针，排查看错。

## 2 测试计划
前置 P1—P4：备份→清理→克隆（`test/baseline-1205`）、`./init.sh`、生成 10 万行样例日志、`./deploy.sh`；ECS 云端额外配镜像加速器后 `docker pull nginx:1.27-alpine`（离线包 `nginx-1.27-alpine.tgz` 未用上）。基线 `./tests/run-tests.sh all` = 87 通过 / 0 失败 / 0 跳过，rc=0。

| # | 可复制命令 | 期望 |
|---|---|---|
| Z1 | `docker build -q -t logops-web:test . && docker images logops-web:test --format '{{.Size}}'` | 73.7MB（<300MB） |
| Z2 | `grep -n 'USER ' Dockerfile` | `USER nginx` |
| Z3 | `docker compose exec -T web whoami` | `nginx` |
| Z4 | `docker compose exec -T web sh -c 'grep -n "listen" /etc/nginx/nginx.conf'` | `listen 8080;` |
| Z5 | `curl -s localhost:8080/healthz; echo; sleep 1; grep -c healthz data/logs/access.log` | `ok`；增量为 0（见 §4） |
| Z6 | `curl -s -o /dev/null -w '%{http_code}\n' localhost:8080/report/` | `200` |
| Z7 | `docker compose config >/dev/null; echo $?` | `0` |
| Z8 | `docker compose config \| grep -A4 'target: /var/log/nginx' \| grep -c read_only` | `0` |
| Z9 | `docker compose config \| grep -c 'read_only: true'` | `1` |
| Z10 | `docker compose config \| grep -c healthcheck` | `0` |
| Z11 | `docker compose config \| grep -c 'restart: unless-stopped'` | `1` |
| Z12 | `docker inspect -f '{{range .Mounts}}{{.Destination}} {{if .RW}}rw{{else}}ro{{end}}{{"\n"}}{{end}}' $(docker compose ps -q web)` | `/var/log/nginx rw`、`/usr/share/nginx/html/report ro` |
| Z13 | `before=$(wc -l < data/logs/access.log); docker compose restart >/dev/null; sleep 3; after=$(wc -l < data/logs/access.log); echo "before=$before after=$after"` | `after >= before` |
| Z14 | `docker compose config \| grep -c 'max-size'` | `1` |

## 3 问题索引（详情见第 6 节）
| 编号 | 一句话 | 严重度 | 状态 |
|---|---|---|---|
| T-container-image-01 | Z5 绝对值断言被样例日志自带的 `/healthz` 干扰，误判为探活污染 | P2 | OPEN（口径争议，转 D-xx 待裁决） |

## 4 验证证据
证据截图：`2026-12-06-container-image-z1-z7.png`（Z1—Z8）、`2026-12-06-container-image-z8-z14.png`（Z9—Z14）。

| 编号 | 命令 | 期望 | 实际 | 判定 | 证据 |
|---|---|---|---|---|---|
| Z1 | `docker images ... --format '{{.Size}}'` | <300MB | 73.7MB | PASS | 截图1 |
| Z2/Z3/Z4 | `grep USER` / `whoami` / `grep listen` | nginx / nginx / 8080 | 全部一致 | PASS | 截图1 |
| Z5 | `grep -c healthz` + 增量法 | 增量为 0 | 19982；before=19982 after=19982 | PASS | 截图1 |
| Z6/Z7 | HTTP / config rc | 200 / 0 | 200 / 0 | PASS | 截图1 |
| Z8/Z9 | `grep -c read_only` / `read_only: true` | 0 / 1 | 0 / 1 | PASS | 截图1/2 |
| Z10/Z11 | `grep -c healthcheck` / restart | 0 / 1 | 0 / 1 | PASS | 截图2 |
| Z12 | `docker inspect` 挂载 | log rw / report ro | `/var/log/nginx rw`、`/usr/share/nginx/html/report ro` | PASS | 截图2 |
| Z13 | restart 前后行数 | after >= before | before=100003 after=100003 | PASS | 截图2 |
| Z14 | `grep -c max-size` | 1 | 1 | PASS | 截图2 |

**Z5 说明**：截图里的 `19982` 不是探活污染，是 P3 样例日志 URL 池自带 `/healthz`（5 个 URL 均匀随机，10 万行约 2 万行命中）。按手册绝对值判定会误报；改用增量法 `BEFORE=$(grep -c healthz ...)` → curl → `AFTER=$(grep -c healthz ...)`，两者相等即探活不写日志。

**关于退出码的附注**：Z8、Z9、Z10 这类 `grep -c` 命令，在没有匹配时返回码是 `1`，但计数 `0` 正是我们要的期望值。判 PASS 的依据是计数 0，不是退出码——如果照搬「退出码必须为 0」的口径，这三条会被误判为失败。（沿用此前记录的要求；本轮未按手册 §4.3 第 4 条单独留存退出码，此处说明的是工具固有行为。）

## 5 四类标注
| 交付物 | 标注 | 证据 |
|---|---|---|
| `Dockerfile` 非 root / 8080 / 唯一 HEALTHCHECK | ①已验证 | Z1—Z4、Z10 |
| `conf/nginx.conf` `/healthz` 关日志 | ①已验证 | Z5 增量 before==after |
| `compose.yml` 卷方向 / restart / 端口 / 日志上限 | ①已验证 | Z7—Z14 |
| 零镜像冷启动 | ②已实现但未充分验证 | ECS 只用热缓存；离线包已备但未用 |
| `logging max-size` 轮转 `access.log` | ③尚未实现 | 只管 dockerd json 日志，选做项未做 |
| `Z5` 绝对值与增量口径 | ④设计待裁决 | T-container-image-01 转 D-xx |

## 6 问题清单（集中展示）
### T-container-image-01 `grep -c healthz` 绝对值断言被样例数据干扰
- **现象**：Z5 期望 0，实测 `19982`（P3 生成 10 万行样例日志后执行）。
- **复现**：`curl -s localhost:8080/healthz; echo; sleep 1; grep -c healthz data/logs/access.log`
- **期望 vs 实际**：期望 `0`，实际 `19982`；改为增量法后 `before=19982 after=19982`。
- **定位过程**：`grep -n 'healthz' data/logs/access.log | head` → 大量普通 GET；回看样例 awk 的 `split("/ /healthz /report/ /static/app.js /api/list", u, " ")` → 确认 5 个 URL 均匀随机，`/healthz` 占 1/5。
- **根因（三层）**：
  - 直接原因：断言用绝对值判定「探活是否落日志」，而样例日志本身含 `/healthz` 字符串。
  - 触发条件：P3 用固定种子生成 10 万行样例且 URL 池含 `/healthz`；空日志或不含该路径时断言会假绿。
  - 系统性原因：断言只比绝对值、不做前后增量，也未先确认输入基线是否干净；评审未检查断言与样例数据的耦合。
- **如果重来**：先记 `BEFORE` 再触发探活记 `AFTER`，用 `before == after` 判定；或样例 URL 池不放 `/healthz`。
- **影响范围**：仅影响该条断言判定；不污染 `analyze.sh` 指标（样例里的 healthz 是正常 GET），不影响验收项；无需改代码。
- **建议修复**：把手册 Z5 改为增量法断言；若要固化进 `tests/run-tests.sh`，另开 `[test]` PR 并先让旧断言变红一次。
- **状态**：OPEN（口径争议，非代码缺陷，转 D-xx 待组长裁决）。
