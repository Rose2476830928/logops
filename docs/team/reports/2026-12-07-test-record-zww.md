# 整体验收测试记录 · test-docs（zww）

2026-12-13 在阿里云 ECS 补测。按 12 月 7 日的现场手册，在 `rc1-integration` 指定提交 `247f852` 验证。首次全量回归为 81 通过、1 失败、0 跳过（rc=1）。补齐最小执行环境的 Compose 后，正式复跑为 **82 通过、0 失败、0 跳过（rc=0）**。汇总统计由组长回填。

## 0 环境快照

Ubuntu 22.04.5 LTS、Linux 5.15、Docker Engine 29.1.3、Compose 2.40.3、ShellCheck 0.8.0。测试时段为 12 月 13 日 18:49:22 至 20:43:01（UTC+8）。使用独立 Git 工作目录和测试容器，既有项目与计划任务保留。记录口径为 `PASS`、`FAIL`、`NOT RUN`。完整原始命令、输出和退出码在测试机 `logops-zww-2026-12-13-evidence-complete.tgz` 中，下表文件名对应压缩包内 `evidence/`。

## 模块 1–10 实测

| 模块 | 主要复跑命令或动作 | 实测与退出码 | 判定 | 原始证据 |
| --- | --- | --- | --- | --- |
| 1 环境准备 | 克隆并在独立 Git 工作目录检出；`git rev-parse --short HEAD` | `247f852`，rc=0；四个交付脚本可执行。保留旧目录及已有容器。 | PASS | `clone.out`、`1-version.out`、`1-files.out` |
| 2 初始化 | `./init.sh` 连跑两次，`sha256sum -c`，`stat`，最小 PATH 测缺 Docker | 两次 rc=0，`.env` 校验通过，权限 600，日志目录 777，密码长度 16。帮助 rc=0，未知参数=2，缺 Docker=1。 | PASS | `2-first.out`、`2-repeat.out`、`2-hash.out`、`2-no-docker.out` |
| 3 参数 | `./analyze.sh --help`、缺 `--log`、`--top 0`、指定缺失文件 | 依次 rc=0/2/2/1。 | PASS | `3-help.out`、`3-no-log.out`、`3-top0.out`、`3-no-file.out` |
| 3 样本复算 | `./analyze.sh --log data/logs/access-sample.log --top 10 --out out/demo`；独立用 `awk`、`sort`、`wc` 核对 | 分析 rc=0。合成样本 100000 行、78186 个独立 IP、TOP1 `/index.html` 25188 次，峰值 19 时 4310 次，无法解析 0 行，复算与 CSV 一致。 | PASS | `3-input.out`、`3-manual.out`、`3-products.out` |
| 3 报表和边界 | 检查 Markdown、CSV、空日志、坏行及 `.gz` | Markdown 5 节，CSV 12 行，占比合计 100.00%。空日志分析 rc=0；坏行输入总计 2、无法解析 1；压缩与明文 CSV 的 diff rc=0。 | PASS | `3-products.out`、`3-pct.out`、`3-edges.out` |
| 4 镜像 | `docker build`、`docker exec` 查看用户，检查 `healthz` | 首次缺基础镜像，构建 rc=1。离线导入后构建 rc=0，73.7MB，运行用户 `nginx`、UID 101、状态 `healthy`、首页 200。三次探活后日志仍为 1 行，首页请求后为 2 行。 | PASS | `image-load.out`、`4-size.out`、`4-id.out`、`4-probe-log-verified.out` |
| 5 编排 | `docker compose config --quiet` 与 `docker compose config --services` | rc=0，服务 `web`，默认网络。日志挂载可写、报告只读。`unless-stopped`，容器日志上限 `10m` × 3，Compose 未重复定义健康检查。 | PASS | `5-quiet.out`、`5-services.out`、`5-config.out`、`8-mounts.out` |
| 6 部署 | `time ./deploy.sh`，`docker compose ps`，HTTP 检查 | 部署 rc=0，实测 8.261 秒。首页与报告页分别返回 200，访问日志和两份报告产物均生成。 | PASS | `6-deploy.out`、`6-ps.out`、`6-home.out`、`6-report.out`、`6-products.out` |
| 7 巡检 | `./check.sh`，测试容器停止、恢复，临时调低磁盘阈值 | 正常/停服/恢复 rc=0/1/0；新增容器和端口告警；阈值触发 rc=1，配置已恢复。正式复跑交互和 `env -i` 均 rc=0。 | PASS | `7-normal.out`、`7-alert.out`、`7-restored.out`、`7-threshold.out`、`7-minimal-verified.out` |
| 8 持久化 | `docker inspect`、重启、`docker compose down`，前后核对 SHA-256 | 两处均为 bind mount。重启及移除测试容器后，日志、Markdown 和 CSV 校验均 OK，rc=0。 | PASS | `8-mounts.out`、`8-hash.out`、`8-after.out` |
| 9 cron | 渲染 `conf/crontab`，在隔离 spool 安装、查询和撤销 | 两条任务，日期 `%` 已转义，安装/查询/删除均 rc=0，清空后查询 rc=1。已部署时最小环境巡检 rc=0。 | PASS | `9-template.out`、`9-isolated.out`、`7-minimal-verified.out` |
| 9 定时触发 | 等待真实调度周期 | 未等待手册标为可选的周期触发。 | NOT RUN | — |
| 10 全量回归 | `./tests/run-tests.sh all`，按节标题汇总 | 正式复跑 82/0/0，rc=0，约 34 秒。M1/M2/M3/M4/M5 分别通过 7/43/8/11/13 项。 | PASS | `new-verified.out`、`new-last.results` |
| 10 静态检查 | 逐个 `bash -n`，对交付脚本和测试脚本运行 `shellcheck -x` | 本机 ShellCheck 0.8.0 未报提示，语法检查与两组静态检查均 rc=0。 | PASS | `new-syntax.out`、`new-shellcheck-main.out`、`new-shellcheck-tests.out` |
| 10 补测未知节 | `bash tests/run-tests.sh m9` | 期望 rc=2；实际 0 通过、0 失败、0 跳过，rc=0。单独记录，未计入上面的 82 项。 | FAIL | `new-unknown.out`、`new-unknown.rc` |

全量正式复跑的原始输出摘录（`new-last.results`）

```text
new-verified rc=0
=== M1 init.sh === 7/0/0
=== M2 analyze.sh === 43/0/0
=== M3 Dockerfile === 8/0/0
=== M4 compose.yml === 11/0/0
=== M5 check.sh === 13/0/0
结果: 82 通过, 0 失败, 0 跳过
full_elapsed_approx=34s
```

## 课程 14 项验收

| # | 检查项 | 判定与证据 |
| --- | --- | --- |
| 1 | 仓库可克隆 | PASS，检出 `247f852`。 |
| 2 | 初始化幂等 | PASS，第二次运行后 `.env` 的 SHA-256 校验通过。 |
| 3 | 依赖缺失提示 | PASS，缺 Docker 时明确报错并退出 1。 |
| 4 | 分析参数 | PASS，帮助、缺参、非法 TOP 和缺文件退出码正确。 |
| 5 | 指标准确 | PASS，本轮合成样本与独立复算一致，课堂抽查待进行。 |
| 6 | 报表完整 | PASS，Markdown 5 节，CSV 12 行。Excel 打开待人工核对。 |
| 7 | 镜像可用 | PASS，镜像 73.7MB，首页 HTTP 200。 |
| 8 | 非 root | PASS，`nginx`，UID 101。 |
| 9 | 健康检查 | PASS，服务 `healthy`。 |
| 10 | 数据持久化 | PASS，两处 bind，重启和 down 前后哈希一致。 |
| 11 | 巡检告警 | PASS，停服务退出 1 并追加告警，恢复后退出 0。 |
| 12 | 一键部署 | PASS，实测 8.261 秒。 |
| 13 | 设计取舍讲解 | NOT RUN，课堂讲解待进行。 |
| 14 | 组员应答 | NOT RUN，课堂问答待进行。 |

## 异常记录与现场摘录

| 编号 | 问题 | 处理与证据 |
| --- | --- | --- |
| H-01 | 基础镜像拉取失败 | 校验组长提供的离线包并导入后复测。保留首次错误 `new-build-attempt.out` 和导入结果 `image-load.out`。 |
| H-02 | 未知测试节 `m9` 零用例却退出 0 | 已复现，记录在 `new-unknown.out` / `.rc`，代码暂未改动。 |
| H-03 | 合成样本分布与手册的数据不同 | 沿用手册的合成方式，以本次输入独立复算，结果与本次 CSV 一致。 |
| H-04 | 首次 `env -i` 找不到 Compose | 首轮失败原文保留。只在隔离测试环境提供默认可发现的 Compose，再正式复跑。 |
| H-05 | 把合成样本复制为运行日志后，容器 UID 101 无法写入 | 部署明确拒绝该权限。保留样本副本，部署产生自己的运行日志，复跑通过。 |
| H-06 | 全量执行时尚无 `alert.log`，出现一条读取报错 | 记录原始输出，断言继续执行，正式回归 rc=0。 |
| H-07 | 单独启动镜像时访问日志指向 `/dev/stdout` | 改用部署后的挂载日志判断探活是否增加访问记录，复测通过。 |

PPT 可从 H-01 选取镜像获取失败与离线导入的对照，从模块 7 选取停服告警及服务恢复。讲解可现场展示两版测试数量来源、探活与普通请求如何分别影响日志，以及为什么退出码与用例计数要一起核对。
