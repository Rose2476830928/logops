# 彩排工作计划与展演形式 —— container-image（zy，2026-12-03）

## 1 功能认知

- **本阶段我负责**（规约 §8，rc1 之前）：M3/M4 测试计划、准备有 daemon 的 Docker 环境；rc1 之后接管 compose/镜像问题修复 + m3/m4 断言。归属证据 = 1 份测试报告 + 1 个测试/修复代码 PR（≥2 条断言）+ 在别人 PR 里留 1 条评审。
- **我不碰什么**：`init.sh`/`deploy.sh`（yy）、`analyze.sh`（lsy）、`check.sh`/`conf/crontab`（rxa）、`tests/run-tests.sh` 框架与 README（zww）、`docs/team/guides/`（只读）。`compose.yml` 本轮由 Rose 出基线，我不写、不抢。
- **必答题对应的代码事实**（文件:行号，均在 main `1bf7205` 核实存在）：
  - `conf/nginx.conf:8,19-23,36` —— 非 root 三处配套：pid 放 `/tmp`、五类 temp_path 放 `/tmp`、`listen 8080`。任一漏改，`USER nginx` 启动即失败。
  - `Dockerfile:28-29` —— 官方镜像 `access.log` 是指向 `/dev/stdout` 的符号链接，不挂载就只进 `docker logs`；所以 compose 必须挂**整个** `/var/log/nginx` 且不能 `:ro`（这就是"为什么不能只读、挂载覆盖了什么"的答案）。
  - `conf/nginx.conf:49` + `Dockerfile:39-40` —— `/healthz` 关了 access_log，探活不污染统计；healthcheck 只产出 healthy/unhealthy 标记，**不会**触发重启（与 `restart` 是两件事，后者由 Docker 守护进程管）。
  - `conf/nginx.conf:56` —— 报告卷挂到 `/usr/share/nginx/html/report/`，只读即可（与日志卷相反）。
- **我的判断（该改/不该改）**：compose.yml 不该写 `version:`（Compose V2 已废弃、出 warning），不该重复定义 healthcheck（镜像已有，会出现两套判定），端口/服务名必须从 `.env` 读。这三条本轮**不改代码**，只作为 M4 测试的判定标准写进断言。

## 2 实现计划/测试计划

### 2.1 测试计划（5 步，每步一条可复制命令 + 期望 + 依赖）

| # | 步骤 | 可复制命令 | 期望结果 | 依赖 |
|---|---|---|---|---|
| 1 | 同步工作区 | `git switch main && git pull --ff-only` | Fast-forward；全量断言 51/51（m1 7 + m2 36 + m3 8），不是 47 | 无 |
| 2 | 环境自检 | `docker info --format '{{.ServerVersion}}'` | 有版本号、无 permission denied；daemon 可用 | 无 |
| 3 | M3 基线复跑 | `./tests/run-tests.sh` | m3 节 8/8、总 exit 0 | 步骤 1、2 |
| 4 | M4 补断言 | `bash -n tests/run-tests.sh && ./tests/run-tests.sh` | m4 节新增 ≥2 条：无 `version:`、日志卷无 `:ro`；在旧代码上必须红 | 步骤 1；zww 框架 |
| 5 | 三级重启验证 | `docker compose restart` → `down` + `up -d` → `sudo systemctl restart docker` | 每级后容器 healthy、`wc -l data/logs/access.log` 不减 | Rose 的 compose 基线 |

- 失败退路：断言红先查 `docker logs --tail 50 web`；日志为空先查挂载是否覆盖了符号链接；daemon 不可用先 `sudo service docker start`。
- 反向路径（规约 §5.3，每模块 ≥1 条）：故意给日志卷加 `:ro`，断言必须失败。

### 2.2 展演形式（为讲稿铺垫）

- **用什么指令**（现场敲，边敲边念"看哪一行"）：`docker compose config` → `docker compose up -d` → `docker compose ps` → `docker inspect -f '{{.State.Health.Status}}' web` → `curl -s "http://localhost:${WEB_PORT}/"` → `wc -l data/logs/access.log` → `docker logs --tail 20 web`。
- **以什么形式展示**：Ubuntu 终端现场实操为主；另录一段 60 秒兜底视频，网络异常时播放。报告里不放截图（规约 §3 模块 4 明确"不截图、不手打"）。
- **需要讲解哪些内容**：① 日志卷为什么不能 `:ro`、挂载覆盖了什么；② healthcheck 与 restart 各管什么；③ 三级重启各验证什么、哪一级最容易假通过；④ 非 root 三处配套；⑤ 镜像体积实测值。
- **讲稿长度**：约 3—4 分钟，对应大纲四段（职责 / 三必答题 / 现场演示 / 证据与风险）。

## 3 问题/待协商

| 编号 | 现象 | 复现命令 | 期望 vs 实际 | 建议 | 归属 |
|---|---|---|---|---|---|
| T-container-image-1 | m4 节 0/0/0 却 exit 0（假绿），空节被判通过 | `./tests/run-tests.sh m4; echo "exit=$?"` | 期望空节非 0；实际（规约 §9.1 读数）exit 0 | 补 ≥2 条断言并让空节判失败；证据写进后续测试报告 | zy 提测试 PR，zww 审框架 |
| D-06 | 日志目录权限：保留 777 还是 chown 101 | 只读 `conf/nginx.conf` 与 `init.sh` 的权限设置 | 期望确定口径；实际仍未 ACCEPTED | 本轮保留 777；改 chown 101 要动 yy 的 `init.sh`（跨模块） | yy + 组长 |
| NEW-container-image-1 | 是否保留 `build.target` 接口 | 查看 `Dockerfile` 当前阶段结构 | 期望决定是否留扩展点；实际未裁决 | 本轮不做多阶段构建（D-13 收益为 0），留注释接口 | 组长 |

> 开发问题按 `DEV-NNN` 记账到 `docs/team/dev-issues.md`；该文件当前不存在，待 zww/Rose 建立后同步 T-container-image-1 编号。

## 4 验证证据

以下均为本次真实命令输出（在 WSL 仓库 main 分支采集），未手打、未截图：

```bash
$ grep -nE 'pid /tmp|temp_path|listen 8080|access_log off|alias /usr/share/nginx/html/report' conf/nginx.conf
3:#   1. listen 8080（非 root 不能绑 1024 以下端口）
5:#   3. 各类 temp_path 放 /tmp（/var/cache/nginx 非 root 不可写）
8:pid /tmp/nginx.pid;
19:    client_body_temp_path /tmp/client_body;
20:    proxy_temp_path       /tmp/proxy;
21:    fastcgi_temp_path     /tmp/fastcgi;
22:    uwsgi_temp_path       /tmp/uwsgi;
23:    scgi_temp_path        /tmp/scgi;
36:        listen 8080;
46:        # 健康检查专用路径：必须 access_log off，否则每 10 秒一次的探活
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
1bf7205
exit=0
```

- 环境实测（11-29 实跑，本报告未复跑）：Ubuntu 26.04 / ext4、Docker 29.1.3、Compose 2.40.3、47 项测试全过、init.sh 第二次"已存在，跳过"；标②，不写"测试通过"。
- M4 相关命令（config、up、healthy、日志落盘、三级重启）**尚未执行**，标③。

## 5 四类标注

| 结论 | 类别 |
|---|---|
| 非 root 三处配套、/healthz 关日志、HEALTHCHECK 语义、报告卷只读 | ①已验证（读代码 + 行号，见第 4 节原始输出） |
| 环境：47 项测试全过、init.sh 幂等、Docker/Compose 版本 | ②已实现未充分验证（11-29 实测，本报告未复跑） |
| compose.yml config 零 warning、healthy、日志落盘、三级重启、m4 断言 | ③未实现（compose.yml 不存在，基线由 Rose 产出） |
| D-06、NEW-container-image-1；T-container-image-1 的 rc1 后复现 | ④待裁决 / 待验证 |
