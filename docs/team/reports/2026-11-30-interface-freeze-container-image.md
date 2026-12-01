# 11-30 接口冻结报告 —— container-image（zy，2026-11-30）

## 1 功能认知

- 我负责：`compose.yml`（本轮新增，全组关键路径）；基线维护 `Dockerfile`、`conf/nginx.conf`、`.dockerignore`。
- 边界：不碰 `init.sh`/`deploy.sh`（yy）、`analyze.sh`（lsy）、`check.sh`/`conf/crontab`（rxa）、`tests/run-tests.sh` 框架（zww）；`docs/team/guides/` 只读。
- 关键行为（读代码 + 行号核实）：
  - `conf/nginx.conf:8,19-23,36` —— 非 root 三处配套：pid 放 `/tmp`、五类 temp_path 放 `/tmp`、listen 8080。任一处漏改，以 nginx 用户启动即失败。
  - `conf/nginx.conf:49` + `Dockerfile:39-40` —— `/healthz` 关了 access_log，探活不污染统计；healthcheck 只产出 healthy/unhealthy 标记，不会触发重启（SPEC 第 10 章），与 `restart` 是两件事。
  - `Dockerfile:28-29` —— 官方镜像的 access.log 是指向 /dev/stdout 的符号链接，不挂载就只进 docker logs；所以 compose 必须挂**整个** `/var/log/nginx` 目录，且不能 `:ro`。
  - `Dockerfile:35` —— EXPOSE 8080 只是声明，真正映射靠 compose 的 `${WEB_PORT}:8080`。
- 我的判断：`compose.yml` 不该写 `version:`（Compose V2 已废弃、会出 warning），也不该重复定义 healthcheck（镜像已有，会出现两套判定标准）。`Dockerfile` 探针已 ACCEPTED，本轮不改。

## 2 实现计划

| # | 步骤 | 判定命令 | 期望 | 依赖 |
|---|---|---|---|---|
| 1 | 写 compose.yml 骨架 | `docker compose config >/dev/null && echo config-OK` | 退出 0、stderr 无 version warning | D-08 |
| 2 | 起服务 | `docker compose up -d` → `docker inspect -f '{{.State.Health.Status}}' "$(docker compose ps -q web)"` → `curl -s "http://localhost:${WEB_PORT}/" >/dev/null` | 输出 healthy；curl 之后 `wc -l data/logs/access.log` ≥ 1 | 步骤1 |
| 3 | 三级重启 | `docker compose restart` → `down`+`up -d` → `sudo systemctl restart docker` | 三次后容器自动回来、日志行数不减 | 步骤2 |
| 4 | 复测体积 | `docker images logops-web:${IMAGE_TAG} --format '{{.Size}}'` | 实测 < 300MB，替换 73.7MB 旧记录 | 步骤1 |

失败退路：config 有 warning 先删 `version:`；unhealthy 先看 `docker logs --tail 50 web`；日志为空先查挂载是否覆盖了符号链接。

## 3 待协商统一事项

| 编号 | 议题 | 我的建议 | 不定的后果 | 谁表态 |
|---|---|---|---|---|
| D-05 | 日志挂载方式 | 挂整个 `/var/log/nginx`，rw，bind mount | 日志落不到宿主，分析无数据 | 会上全员 |
| D-06 | 日志目录权限 | 保留 chmod 777，报告写明取舍 | 改 chown 101 要动 yy 的 `init.sh`（跨模块） | yy + 组长 |
| D-08 | 服务名/端口 | web / 8080（已冻结） | deploy.sh、check.sh 对不上 | 无需再议 |
| D-09 | 重启策略 | unless-stopped | down 后不自启 | 组长 |
| NEW-container-image-1 | 是否保留 build.target 接口 | 本轮不做多阶段构建（D-13 收益为 0），留注释接口即可 | 后期加阶段要改 compose | 组长 |

## 4 验证证据

只读代码核实（本次实跑；非 M4 运行验证，compose.yml 尚未创建）：

```bash
grep -nE 'pid /tmp|temp_path|listen 8080|access_log off' conf/nginx.conf
grep -nE 'HEALTHCHECK|USER nginx|符号链接|EXPOSE 8080' Dockerfile
grep -c '^version:' compose.yml
```

```text
3:# 1. listen 8080（非 root 不能绑 1024 以下端口）
5:# 3. 各类 temp_path 放 /tmp（/var/cache/nginx 非 root 不可写）
8:pid /tmp/nginx.pid;
19: client_body_temp_path /tmp/client_body;
20: proxy_temp_path /tmp/proxy;
21: fastcgi_temp_path /tmp/fastcgi;
22: uwsgi_temp_path /tmp/uwsgi;
23: scgi_temp_path /tmp/scgi;
36: listen 8080;
46: # 健康检查专用路径：必须 access_log off，否则每 10 秒一次的探活
49: access_log off;
28:# 注意：官方 nginx 镜像里 /var/log/nginx/access.log 是指向 /dev/stdout 的符号链接，
33:USER nginx
35:EXPOSE 8080
39:HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 \
compose.yml 尚未创建
```

## 5 四类标注

| 结论 | 类别 |
|---|---|
| 非 root 三处配套、/healthz 关日志、HEALTHCHECK 语义 | ①已验证通过（读代码 + 行号） |
| D-08 服务名 web / 端口 8080 | ①已验证通过（已冻结） |
| 环境：47 项测试全过、init.sh 幂等、Docker 可用 | ②已实现未充分验证（11-29 实测，本报告第 4 节未附命令输出；若要标①须补 `./tests/run-tests.sh; echo "exit=$?"` 的真实输出） |
| 镜像体积 < 300MB | ②已实现未充分验证（73.7MB 为 11-26 旧记录，本轮未复测） |
| compose.yml config 零 warning、healthy、日志落盘、三级重启 | ③尚未实现（文件未创建） |
| D-05 / D-06 / D-09 / NEW-container-image-1 | ④设计待裁决 |
