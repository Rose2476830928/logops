# 11-30 接口冻结报告 —— scripts-a（yy，2026-11-30）
## 1 功能认知
- **我负责**：`init.sh`（已有基线，只修不重构）、`deploy.sh`（从零写）。
- **我不碰**：`check.sh`、`conf/crontab`、`tools/genlogs.sh`（数据与巡检）；`compose.yml`、`Dockerfile`、`conf/nginx.conf`（容器与镜像）；`analyze.sh`（脚本 B）；`tests/run-tests.sh`、`README.md`、`docs/report.md`（测试与文档）。
- **关键行为**（引用当前 main 基线行号，审核人按 clone 复核）：
  - `init.sh:104-108` —— `ensure_env()` 用「文件存在即整体跳过」保证幂等，不是靠覆盖后写回。第二次执行 `.env` 不会被改动，所以哈希不变。
  - `init.sh:88-100` —— `check_env_keys()` 对模板缺字段只打印 `[WARN]`、不写入 `.env`。这是「不覆盖用户配置」的代价：缺字段不会被自动补齐，需人工修正。
  - `init.sh:81` —— `chmod 777 data/logs` 供容器内非 root 进程写 `access.log`；失败只警告不退出，因为挂载是否可写要到 `compose up` 才真正暴露，此处退出会掩盖真实原因。
  - `deploy.sh:252-259` / `:240` —— `on_exit()` 由 `trap EXIT` 兜底，失败时执行 `docker compose down`（**不带 `-v`**）。回滚的是「运行中的容器」：容器停掉，named volume 与 bind mount 保留，`data/logs` 数据不丢；只有切回旧 `IMAGE_TAG` 才构成真正的版本回退。
- **我的判断**：`deploy.sh` 不该自己定义健康检查：镜像已有 HEALTHCHECK（interval=10s / start-period=5s / retries=3），脚本只轮询 `{{.State.Health.Status}}`，再写一套探针会出现两个判定标准；90 秒超时保留。`chmod 777 data/logs` 该改但本轮不改：777 有安全代价，但写权限要到容器挂载后才真正生效，现在退出会掩盖真实原因；等 D-06 与 zy 的挂载口径一起定。
- **一个容易出假绿的坑**：全新 clone 时 `access.log` 是 0 字节（`/healthz` 配了 `access_log off`，healthcheck 不产生访问日志），若直接调 `analyze.sh` 会得到全 0 报告。`deploy.sh` 先 curl 首页 `/` 产生真实日志，再由 `wait_access_log()`（`deploy.sh:212`）等到文件有内容才分析，避免用空日志出报告。
- **行号口径**：本报告引用 main 基线行号；本地 `validate_env()` 改动后行号为 `init.sh:193`/`:90-103`/`:83`，尚未提交。
## 2 实现计划
| # | 步骤 | 判定命令 | 期望 | 依赖 |
|---|---|---|---|---|
| 1 | 前置校验：`.env` 存在、daemon 可连、`WEB_PORT` 未被占用，三条各造一次失败 | `mv .env /tmp/env.bak && ./deploy.sh; echo rc=$?`、`sudo systemctl stop docker && docker info >/dev/null; echo rc=$?`、`python3 -m http.server 8080 & ./deploy.sh; echo rc=$?` | 三种失败路径均 `rc=1` 且打印 `[ERROR] <步骤>: <原因>`；恢复 `.env` 与 daemon 后 `./init.sh` 为 `rc=0` | 无 |
| 2 | `docker compose config` → `build` → `up -d` → 轮询 healthy ≤90s | `docker compose config >/dev/null; echo rc=$?`、`docker inspect -f '{{.State.Health.Status}}' $(docker compose ps -q web)`、`time ./deploy.sh` | config `rc=0` 无 warning；状态 `healthy`；`deploy.sh` 打印首页地址，耗时 ≤600s（用 `time` 实测，不写估算） | M4 `compose.yml`、D-08 服务名与端口、D-05 挂载方式 |
| 3 | `analyze.sh` 出报告并打印 `http://localhost:${WEB_PORT}/` | `test -s out/report.md && test -s out/summary.csv && echo report-ok`、`awk 'END{print NR}' data/logs/access.log` | 两个产物非空；日志行数 >0；失败时保留服务、退出 1 | M2 `analyze.sh` |
| 4 | 失败矩阵四条：端口占用、daemon 未起、healthy 超时、analyze 失败 | `./deploy.sh; echo rc=$?`（每条分别制造故障后跑），`docker compose ps` | 四条 `rc` 与残留容器状态逐条记入第 4 节证据；超时附 `docker logs --tail 100` | D-12 回滚定义 |
**失败退路**：M4 `compose.yml` 未合入时 `deploy.sh` 在 `docker compose config` 阶段明确报「缺少 compose.yml」并退出，不猜测服务名；此期间用 mock docker 沙箱验证流程（正常部署 / 幂等重跑 / 端口非法 / 端口占用 / healthy 超时 / 失败回滚），第 4 节标注为「已实现未充分验证」，不写成通过。
## 3 待协商统一事项
| 编号 | 议题 | 我的建议 | 不定的后果 | 谁表态 |
|---|---|---|---|---|
| D-12（SPEC 状态 **PROPOSED**） | 回滚定义 | 停机 + 保留卷 + 报错（`docker compose down`，禁 `-v`）；现有实现已按此写，但**不是已定事实** | `deploy.sh` 失败语义与验收口径不统一，答辩说不清「回滚了什么」 | 脚本 A（我）+ 容器与镜像 zy |
| NEW-scripts-a-1 | 演示数据来源：打一次 `/` 还是复制样例日志 | 建议现场用 `deploy.sh` 打一次 `/` 产生真实访问日志，不复制样例日志。报告里的六类指标必须能从 `data/logs/access.log` 复算出来，用样例日志会让数字和现场脚本脱节。演示前确认 `/healthz` 的 `access_log off` 仍生效，避免探活污染统计。 | 报告里的六类指标来源不一致，现场演示与文档数字对不上 | 组长 Rose + 测试与文档 zww |
| NEW-scripts-a-2 | SPEC §7 把 `--no-build` / `--timeout` 标为 PROPOSED，`02-scripts-a.md` §6 写死「本轮不做」；请确认是否维持 | 建议维持本轮不做。`--no-build` / `--timeout` 在 `PROJECT_SPEC.md` §7 仍是 PROPOSED，`02-scripts-a.md` §6 已写死本轮不做；本轮先把默认路径和失败回滚跑通，加参数要同步改决策表、`AGENTS.md` 命令表、README 和测试，收益不抵口径扩散成本。确实要加就另开 Issue，排到 12-05 功能冻结前。 | 若放开，要同步 SPEC 决策表、AGENTS.md 命令表、README 与本轮测试 | 组长 Rose 裁决 |
| NEW-scripts-a-3 | cron 是否由 `deploy.sh` 自动安装 | 只打印命令，不自动装 | 越界到「数据与巡检」的 `conf/crontab`，且 cron 需绝对路径与 `%` 转义 | 数据与巡检 rxa + 脚本 A |
| D-06（联动） | `data/logs` 权限方式：777 还是 chown 101 | zy 已确认 compose 挂整个 `/var/log/nginx`、rw；本轮不改 `init.sh:81` 的 777，`chown 101` 属跨模块，后续统一处理 | 同机任意用户可写日志目录；提前改成 chown 101 可能与挂载方式冲突 | 容器与镜像 zy（已确认）+ 脚本 A |
## 4 验证证据

```bash
# 静态检查
bash -n init.sh deploy.sh && shellcheck -x init.sh deploy.sh

# M1 基线（需 daemon）
./tests/run-tests.sh m1; echo "exit=$?"

# 幂等：第二次不得改写 .env
sha256sum .env > /tmp/before
./init.sh
sha256sum .env > /tmp/after
diff /tmp/before /tmp/after && echo "幂等-OK"
./init.sh
```
```text
### 静态检查
$ bash -n init.sh deploy.sh && shellcheck -x init.sh deploy.sh
exit=0

### M1 基线
$ ./tests/run-tests.sh m1; echo "exit=$?"

=== M1 init.sh ===
  [PASS] 首次执行退出码
  [PASS] .env 已生成
  [PASS] 密码长度
  [PASS] 二次执行退出码
  [PASS] 二次执行不改 .env
  [PASS] --help 退出码
  [PASS] 未知参数退出码

----------------------------------------
结果: 7 通过, 0 失败, 0 跳过
exit=0

### 幂等
$ sha256sum .env > /tmp/before
$ ./init.sh
[22:07:20] 开始初始化: /home/enovo/logops
[22:07:21] 目录已存在，跳过: data/logs
[22:07:21] 目录已存在，跳过: out
[22:07:21] 目录已存在，跳过: conf
[22:07:21] 日志目录权限: 777（供容器内非 root 进程写入）
[22:07:21] .env 已存在，跳过（不覆盖已有配置）
[22:07:21] .env 字段校验通过（11 项）
[22:07:21] 环境报告: data/logs/init-report.txt
[22:07:21] 初始化完成（init.sh）
$ sha256sum .env > /tmp/after
$ diff /tmp/before /tmp/after && echo "幂等-OK"
幂等-OK
$ ./init.sh
[22:07:21] 开始初始化: /home/enovo/logops
[22:07:22] 目录已存在，跳过: data/logs
[22:07:22] 目录已存在，跳过: out
[22:07:22] 目录已存在，跳过: conf
[22:07:22] 日志目录权限: 777（供容器内非 root 进程写入）
[22:07:22] .env 已存在，跳过（不覆盖已有配置）
[22:07:22] .env 字段校验通过（11 项）
[22:07:23] 环境报告: data/logs/init-report.txt
[22:07:23] 初始化完成（init.sh）
```
```bash
# 部署全流程
./deploy.sh; echo "exit=$?"
docker compose ps
docker inspect --format '{{.State.Health.Status}}' "$(docker compose ps -q web)"
```
```text
未验证：M4 `compose.yml` 尚未合入 main，`deploy.sh` 会在 `docker compose config` 阶段明确报缺少 compose.yml 并退出；不贴估算值。
```
```bash
# 反向路径 1：端口被占用
python3 -m http.server 8080 &
./deploy.sh; echo "exit=$?"
docker compose ps

# 反向路径 2：缺少 .env
mv .env /tmp/env.bak && ./deploy.sh; echo "exit=$?"
mv /tmp/env.bak .env
```
```text
未验证：M4 `compose.yml` 尚未合入 main，两条反向路径（端口占用、缺少 `.env`）均无法触发部署流程；期望两条 `exit=1`，实际输出待合入后补。
```
## 5 四类标注
| 结论 | 类别 |
|---|---|
| `init.sh` 幂等、m1 7 项 PASS、本次静态检查零告警（证据见第 4 节） | ①已验证通过 |
| `init.sh` 字段校验 + `deploy.sh` 六步与回滚：已实现，真机仅验证校验输出；缺 M4 `compose.yml`，全量未跑 | ②已实现未充分验证 |
| `./deploy.sh` 从零到 curl 通 ≤10 分钟、失败矩阵四条退出码与残留状态 | ③尚未实现 |
| D-12 回滚定义、D-06 权限方式、演示数据来源、`--no-build`/`--timeout`、cron 安装 | ④设计待裁决 |
