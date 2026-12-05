# logops

一键交付的日志分析服务：bash 脚本 + nginx 容器，覆盖 **初始化 → 分析 → 部署 → 巡检**。
（《Unix与Linux系统》课程设计；技术契约见 `docs/PROJECT_SPEC.md`。）

## 三条命令

> **前置**：第 2 条要读 `data/logs/access.log`，而它是运行产物、不入库。全新 clone 后请先做二选一：
> ① 按下一节《样例日志》生成 10 万行样例；② 先跑 `./deploy.sh`，它会 `curl` 首页并让容器写出一条真实访问记录。
> 日志不存在时 `analyze.sh` 会明确报 `[ERROR] 读取: 日志文件不存在或不可读` 并退出 1，不会伪造一份空报告。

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

## 样例日志（不入库，现场生成）

`data/logs/` 里的真实日志不入库。需要 10 万行样例做性能与正确性核对时，用下面这段生成
（种子固定，结果可复现；实测 100000 行、`无法解析行 0`、`analyze.sh` 1.1—1.5s）：

```bash
awk 'BEGIN{
  srand(20261204);
  split("200 200 200 200 304 404 500", st, " ");
  split("/ /healthz /report/ /static/app.js /api/list", u, " ");
  for (i=0;i<100000;i++){
    printf "10.0.%d.%d - - [04/Dec/2026:%02d:%02d:%02d +0800] \"GET %s HTTP/1.1\" %s %d \"-\" \"UA\"\n",
      int(i/250)%200, i%250, int(i/12)%24, i%60, (i*7)%60,
      u[int(rand()*5)+1], st[int(rand()*7)+1], int(rand()*5000);
  }
}' > data/logs/access-sample.log

wc -l < data/logs/access-sample.log          # 100000
./analyze.sh --log data/logs/access-sample.log --out out
```

> 生成的日志是**合成数据**，报告里不得写成"真实站点日志"。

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
- `data/logs` 需对容器内 UID 101 可写；`init.sh` 会 `chmod 777` 目录，并把该目录下属于自己的
  `*.log` 一并设为 `666`。若日志是在 `init.sh` 之后才生成（例如样例生成命令），`deploy.sh`
  会在前置校验里就地改成 `666` 并打印 `[WARN]`，不会让部署断在第一步（DEV-011）。
- Windows 的 Git Bash 没有 `free`/`ss`：`check.sh` 的内存项会明确跳过（打印 `[WARN]`），
  不会假装正常；完整四项请在 Linux（或 WSL）上跑。

## 分工

> 姓名与学号由组长按课程要求补齐后再提交（课程 5.2 要求附表：姓名 / 学号 / 角色 / 负责模块）。

| 姓名 | 学号 | 角色 | 负责模块 |
|---|---|---|---|
|  |  | 组长 / 架构 | 整体拆分、评审与合并、集成回归 |
|  |  | 脚本开发 A | `init.sh`、`deploy.sh`（参数解析与错误处理） |
|  |  | 脚本开发 B | `analyze.sh`（指标算法与报表格式） |
|  |  | 容器与镜像 | `Dockerfile`、`compose.yml`、卷与网络、健康检查 |
|  |  | 数据与巡检 | 样例日志、`check.sh`、`conf/crontab`、告警规则 |
|  |  | 测试与文档 | `tests/run-tests.sh`、本 README、报告与演示材料 |

