# 彩排工作计划与展演形式 —— container-image（zy，2026-12-03）

## 1 功能认知

- **本阶段我负责**（规约 §8，rc1 前）：M3/M4 测试计划 + 准备有 daemon 的 Docker 环境；rc1 后接管 compose/镜像修复 + m3/m4 断言。归属证据 = 1 测试报告 + 1 测试/修复 PR（≥2 断言）+ 别人 PR 1 条评审。
- **我不碰什么**：`init.sh`/`deploy.sh`（yy）、`analyze.sh`（lsy）、`check.sh`/`conf/crontab`（rxa）、`tests/run-tests.sh` 框架（zww）、`docs/team/guides/`（只读）；`compose.yml` 由 Rose 出基线，我不写不抢。
- **代码事实**（main `a1a00f6` 实跑 `文件:行号`）：
  - `conf/nginx.conf:8,19-23,36` —— 非 root 三处配套：pid 与五类 temp_path 全在 `/tmp`，`listen 8080`；漏一处 `USER nginx` 启动失败。
  - `Dockerfile:28` —— 官方镜像 `access.log` 是指向 `/dev/stdout` 的符号链接；compose 必须挂**整个** `/var/log/nginx` 且不加 `:ro`，否则日志只进 `docker logs`（原始输出见第 4 节）。
  - `conf/nginx.conf:49` + `Dockerfile:39-40` —— `/healthz` 关 access_log，探活不污染统计；healthcheck 只产 healthy/unhealthy 标记，**不触发重启**。
  - `conf/nginx.conf:56` —— 报告卷 `/usr/share/nginx/html/report/`，只读即可（与日志卷相反）。
- **我的判断（该改/不该改）**：`compose.yml` 不该写 `version:`（V2 废弃、出 warning）、不该重复 healthcheck（镜像已有）、端口/服务名必须从 `.env` 读；本轮**不改代码**，只把它们写成 M4 断言。

## 2 实现计划/测试计划

### 2.1 测试计划（5 步，命令 + 期望 + 依赖）

| # | 步骤 | 可复制命令 | 期望结果 | 依赖 |
|---|---|---|---|---|
| 1 | 同步工作区 | `git switch main && git pull --ff-only` | Fast-forward；全量 51/51（m1 7 + m2 36 + m3 8，规约 §9.1 读数），47 是旧版已过时 | 无 |
| 2 | daemon 自检 | `docker info --format '{{.ServerVersion}}'` | 有版本号、无 permission denied | 无 |
| 3 | M3 基线复跑 | `./tests/run-tests.sh` | m3 节 8/8、exit 0 | 1、2 |
| 4 | M4 补断言 | `bash -n tests/run-tests.sh && ./tests/run-tests.sh m4` | ≥2 条（无 `version:`、日志卷无 `:ro`）；旧代码上必须红 | 1；zww 框架 |
| 5 | 三级重启 | `docker compose restart` → `down`+`up -d` → `sudo systemctl restart docker` | 每级后 healthy、`wc -l data/logs/access.log` 不减 | Rose 的 compose 基线 |

- 反向路径：故意给日志卷加 `:ro`，断言必须失败（规约 §5.3）。
- 失败退路：`docker logs --tail 50 web` 查断言；日志空查挂载是否覆盖符号链接；daemon 挂先 `sudo service docker start`。

### 2.2 展演形式（为讲稿铺垫）

**A. 现场指令清单（按序敲，每条念"看哪一行"）**

| 序 | 现场命令 | 敲完看什么 | 讲哪句 |
|---|---|---|---|
| 1 | `docker compose config` | 无 version warning；端口 `${WEB_PORT}:8080`；日志卷无 `:ro` | 编排从 .env 读，不写 version、不重复 healthcheck |
| 2 | `docker compose up -d` | Creating web ... Done | 一条命令起服务，入口只有 compose.yml |
| 3 | `docker compose ps` | `web` = `Up (healthy)` | healthy 是标记，不是重启 |
| 4 | `docker inspect -f '{{.State.Health.Status}}' web` | `healthy` | 探活打 /healthz，不污染 access.log |
| 5 | `curl -s -o /dev/null -w '%{http_code}' "http://localhost:${WEB_PORT}/"` | `200` | 这一下才产生真实访问日志 |
| 6 | `wc -l data/logs/access.log` | 比第 5 步前 +1 | 挂整个 /var/log/nginx、rw，覆盖符号链接 |
| 7 | `docker logs --tail 20 web` | 无 `GET /healthz` | healthz 关日志，计数干净 |
| 8 | `docker images logops-web --format '{{.Size}}'` | 实测值 | 体积来自实测，不抄 73.7MB 旧记录 |

**B. 展示形式分工**
- 现场实操：上表 8 条，终端边敲边讲；网络异常放 60 秒兜底录屏。
- **PPT 截图**（组长 12-03 要求）：后续开发/部署/测试的问题截图，每张按"现象→定位→根因→修复→证据"五行排：
  1. config 出 version warning（改前）→ 改后无 warning；
  2. up 后 `wc -l`=0 假失败 → 补 curl 后 +1；
  3. ps 显示 Up (unhealthy) → `docker logs` 定位；
  4. `./tests/run-tests.sh m4` 0/0/0 且 exit 0 假绿 → 补断言后红；
  5. `docker exec web whoami` = nginx（非 root 验证）。
- 报告里不放截图（规约 §3 模块 4：不截图、不手打）。

**C. 讲解内容与讲稿核心句**（不写逐字稿，只给必须说清的结论）
- 必答题①日志卷为何不能 `:ro`、覆盖什么 → "官方镜像 access.log 指向 /dev/stdout；挂整个目录 rw 才覆盖它并落到宿主机，加 :ro 写入失败。"
- 必答题②healthcheck 与 restart → "healthcheck 只产 healthy/unhealthy，不触发重启；restart 由守护进程按策略拉起，两者独立。"
- 必答题③三级重启哪级最易假通过 → "`compose restart` 只重启进程、不重解析配置，最容易假通过；`down`+`up` 重读 compose，`systemctl restart docker` 才验守护进程级自恢复。"
- 补充：非 root 三处配套、镜像体积实测值。
- 时间：职责 30s / 三必答题 90s / 现场演示 90s / 证据风险 30s ≈ 4 分钟。

## 3 问题/待协商

| 编号 | 现象 | 复现命令 | 期望 vs 实际 | 建议 | 归属 |
|---|---|---|---|---|---|
| T-container-image-1 | m4 节 0/0/0 却 exit 0（假绿） | `./tests/run-tests.sh m4; echo "exit=$?"` | 期望空节非 0；实际 exit 0（规约 §9.1） | 补 ≥2 断言并让空节判失败 | zy 提测试 PR，zww 审框架 |
| D-06 | 日志目录权限：777 还是 chown 101 | 只读 `conf/nginx.conf` 与 `init.sh` 权限设置 | 期望定口径；实际未 ACCEPTED | 本轮保留 777；改 101 要动 yy 的 `init.sh`（跨模块） | yy + 组长 |
| D-13 | 多阶段构建 / 是否留 `build.target` 扩展点 | 查看 `Dockerfile` 当前阶段结构 | 期望裁决；实际 PROPOSED（PROJECT_SPEC.md:490） | 不做多阶段（收益 0），留注释接口 | 组长 |

> 开发问题按 `DEV-NNN` 记入 `docs/team/dev-issues.md`；该文件当前不存在，待 zww/Rose 建立后同步 T-container-image-1。

## 4 验证证据

以下为本次真实命令输出（WSL 仓库，未手打、未截图）：

```bash
$ grep -nE 'pid /tmp|temp_path|listen 8080|access_log off|alias /usr/share/nginx/html/report' conf/nginx.conf
8:pid /tmp/nginx.pid;
19:    client_body_temp_path /tmp/client_body;
20:    proxy_temp_path       /tmp/proxy;
21:    fastcgi_temp_path     /tmp/fastcgi;
22:    uwsgi_temp_path       /tmp/uwsgi;
23:    scgi_temp_path        /tmp/scgi;
36:        listen 8080;
49:            access_log off;
56:            alias /usr/share/nginx/html/report/;
exit=0
$ grep -nE 'USER nginx|EXPOSE 8080|HEALTHCHECK|access.log 是指向' Dockerfile
28:# 注意：官方 nginx 镜像里 /var/log/nginx/access.log 是指向 /dev/stdout 的符号链接，
33:USER nginx
35:EXPOSE 8080
39:HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 \
exit=0
$ ls compose.yml
ls: cannot access 'compose.yml': No such file or directory
exit=2
$ git -c safe.directory=* -C ~/logops rev-parse --short HEAD
a1a00f6
exit=0
```

- 环境实测（11-29）：Ubuntu 26.04 / ext4、Docker 29.1.3、Compose 2.40.3、47 项全过（旧版）、init.sh 第二次"已存在，跳过"；本节点未复跑，标②。
- 规约 §9.1：12-02 origin/main 复跑 51/51（m1 7 + m2 36 + m3 8），本报告未亲自复跑，标②。
- M4 命令（config/up/healthy/日志落盘/三级重启）及 m4 断言：**尚未执行**，标③。

## 5 四类标注

| 结论 | 类别 |
|---|---|
| 非 root 三处配套、/healthz 关日志、HEALTHCHECK 语义、报告卷只读 | ①已验证（第 4 节原始输出） |
| 环境：47 项（11-29）/ 51 项（规约 12-02）、init.sh 幂等、Docker 版本 | ②未充分验证（本报告未复跑） |
| compose config 零 warning、healthy、日志落盘、三级重启、m4 断言 | ③未实现（compose.yml 不存在，Rose 基线未出） |
| D-06、D-13（PROPOSED，PROJECT_SPEC.md:490）；T-container-image-1 的 rc1 后复现 | ④待裁决 / 待验证 |
