# logops

一键交付的日志分析服务：bash 脚本 + nginx 容器，覆盖 **初始化 → 分析 → 部署 → 巡检**。
（《Unix与Linux系统》课程设计；技术契约见 `docs/PROJECT_SPEC.md`。）

## 三条命令

```bash
# 1 初始化：检查依赖、建目录、从 .env.example 生成 .env（幂等，可重复执行）
./init.sh

# 2 分析：从 nginx combined 日志出 report.md 与 summary.csv
./analyze.sh --log data/logs/access.log --out out

# 3 部署：前置校验 → 构建 → 启动 → 等 healthy → 触发访问 → 出报告 → 打印地址
./deploy.sh
```

部署成功后：

- 服务首页 <http://localhost:8080/>
- 报告目录 <http://localhost:8080/report/>

> 端口来自 `.env` 的 `WEB_PORT`（默认 8080）。改端口只改 `.env`，不要改脚本。

## 巡检

```bash
./check.sh; echo $?          # 0 全部正常 / 1 有告警 / 2 参数错
tail -n 5 data/logs/alert.log
```

四项判定：磁盘（`DISK_THRESHOLD`，默认 80%）、内存（`MEM_THRESHOLD`，默认 90%）、
容器（`WEB_SERVICE` 是否 running）、端口（`WEB_PORT` 是否监听）。
判定全部跑完才退出，一次报全；告警追加写入 `data/logs/alert.log`。

定时巡检（**不自动安装**，改用户 crontab 属越权动作）：

```bash
sed "s|@REPO@|$(pwd)|g" conf/crontab > /tmp/logops.cron && crontab /tmp/logops.cron
crontab -l
```

## 测试

```bash
./tests/run-tests.sh all      # m1—m5 全量，输出 通过/失败/跳过 三个数与退出码
./tests/run-tests.sh m2       # 只跑某一节：m1 init / m2 analyze / m3 镜像 / m4 编排 / m5 巡检
bash -n ./*.sh && shellcheck -x ./*.sh
```

## 目录

```text
init.sh  analyze.sh  check.sh  deploy.sh   # 四个脚本，名字固定
compose.yml            # 单服务 web；日志卷 rw，报告卷 ro
conf/nginx.conf        # 容器内 nginx（listen 8080，/healthz 关日志）
conf/crontab           # 巡检与日报模板，@REPO@ 占位
tests/run-tests.sh     # 唯一测试入口，按 m1—m5 分节
data/logs/             # 运行产物：access.log / alert.log / cron-*.log（不入库）
out/                   # 分析产物：report.md / summary.csv（不入库）
```

## 已知边界

- 容器内端口固定 8080，非 root（`nginx`）运行；宿主端口由 `.env` 的 `WEB_PORT` 决定。
- `summary.csv` 固定 1 表头 + 11 行 `metric,value`，键名不得改。
- `data/logs` 需对容器内 UID 101 可写；`init.sh` 会 `chmod 777`。已存在的 `access.log`/`error.log`
  若属主不是 101 且没有 other 写位，`deploy.sh` 前置校验会拦下并给出修复命令。
- Windows 的 Git Bash 没有 `free`/`ss`：`check.sh` 的内存项会明确跳过（打印 `[WARN]`），
  不会假装正常；完整四项请在 Linux（或 WSL）上跑。
