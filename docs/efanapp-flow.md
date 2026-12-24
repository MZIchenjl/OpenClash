# Efan 登录、配置拉取与 OpenClash 转换

OpenClash 使用 `https://api.efanapp.com` 登录和拉取配置。2026-12-23 在新域名复验，`POST /v1/login` 和 `GET /v1/app?flag=wassvpn` 均返回 HTTP 200，现有转换器可处理返回的 x365 节点。

## 证据基线

- efanapp 1.1.37 macOS DMG 的 SHA-256 为 `a73fa8a80b906f86f67a54cbebcb8a813c26cacd1ce56bdf6a692cdc70ef7d28`。安装包中可见新域名和 `/v1/app/login` 路径。下文记录的是 OpenClash 实测成功的请求路径。
- 接口字段的原始基线来自 efanapp 1.0.40 macOS arm64 和当时的真实响应。DMG 的 SHA-256 为 `a14e2224bafcd152836efd8e4cbe0b4695d30a4e929d9056abeb1a811dd33c9e`，`core.dylib` 的 SHA-256 为 `c15a0e31b1b1baa549976e0ff538bd5f46da26ff6e0db57c18f15a537a953939`。
- 请求和响应结构见 [OpenAPI](efanapp-openapi.yaml)，运行结果见 [端到端验收](efan-x365-e2e.md)。

## 处理流程

```text
账号 + 密码
    │ POST /v1/login, JSON {email,password}
    ▼
data.my_services[]
    │ 每个 service 使用自己的 access_token
    │ GET /v1/app?flag=wassvpn
    ▼
{proxy, servers, user}
    │ proxy: Base64 → RSA 分块解密 → zlib → YAML
    │ servers: show 过滤、sort_order/id 排序
    ▼
x365 节点 → Mihomo YAML
    │ 使用当前 /etc/openclash/core/clash_meta -t 校验
    ├─ efan-${user}-${service-id}.yaml
    └─ efan-${user}-all.yaml
```

### 1. 登录

```http
POST /v1/login HTTP/1.1
Host: api.efanapp.com
Content-Type: application/json

{"email":"user@example.com","password":"<password>"}
```

成功响应使用以下已确认字段：

- `data.token`：账号级 token；当前配置拉取不用它。
- `data.user`：账号对象。
- `data.my_services[]`：服务列表。
- `data.my_services[].id`：稳定的服务 ID，用于文件名。
- `data.my_services[].service_name`：显示名称。
- `data.my_services[].access_token`：该服务配置拉取所用 token。

LuCI 通过匿名管道把登录请求传给 Ruby，Ruby 通过标准输入把请求体交给 curl。密码只用于这次 HTTPS 登录。路由器为后续刷新保存邮箱、服务信息和对应的服务 token。

### 2. 拉取所有服务

一个账号可以有多个 service。实现遍历完整的 `data.my_services[]`，逐个请求：

```http
GET /v1/app?flag=wassvpn HTTP/1.1
Host: api.efanapp.com
Authorization: <当前 service 的 access_token 原值>
Accept: application/json
```

`Authorization` 不是 Bearer scheme，不能自行添加 `Bearer `。每个 service 独立拉取、转换和写文件；一个服务失败不阻止其他服务更新。

成功响应根对象直接包含：

- `proxy`：Base64 字符串，不是 JSON 对象。
- `servers[]`：节点显示和排序元数据。
- `user`：该服务的用户参数对象。

LuCI 使用同一响应中的 `user.created_at` 和 `user.expired_at` 显示服务创建时间和到期时间。两者均为 Unix 秒，按浏览器本地时区显示。续费后的本期起点在此响应中没有独立字段。旧缓存可从 `next_due_date` 读取到期时间。

流量按服务分别计算，单位为字节。总量取 `transfer_enable`，已用取 `u + d`，剩余取 `max(transfer_enable - u - d, 0)`。缺少计数时相应数据展示为“—”。每次成功拉取后缓存这些数值和获取时间，拉取失败时继续显示上次的数据。

### 3. 解密 `proxy`

对应 `protocolabs-comm/comm.DecryptConfigData` 的已确认算法：

1. 严格 Base64 解码。
2. 密文长度必须是 256 的正整数倍。
3. 每 256 字节使用内嵌 RSA-2048 私钥和 PKCS#1 v1.5 padding 解密。
4. 按原顺序拼接每块明文。
5. zlib inflate。
6. 将结果作为 UTF-8 YAML 解析。

真实响应解出的是 YAML 根对象，已观察字段包括 `proxies`、`port`、`direct_domain`、`proxy_domain`、`domain_resolver`、`local_dns`、`dns` 和 `fallback_mode`。其中 `proxies` 是“显示名称 → 一个或多个 `x365://` URI”的映射。

### 4. 转换

转换器使用 `servers[].name` 对齐解密后的 `proxies`：

- `show == 0` 的节点不输出。
- 先按 `sort_order`，再按 `id` 和名称稳定排序。
- 一个名称包含多个 URI 时，用 `#2` 等后缀保证节点名唯一。
- URI 只接受已确认参数 `path`、`host`、`sni`、`pbk`、`sid`；缺失、重复或出现未知参数均拒绝。
- 输出节点 `type: x365`，协议细节见 `docs/x365-protocol.md`。
- 临时 YAML 必须先通过当前 x365 版 Mihomo 的 `-t` 校验，才允许原子替换最后有效配置。
- 单服务和汇总配置的首条规则均为 `DOMAIN,api.efanapp.com,DIRECT`。路由器自身代理开启时，API 请求沿用 OpenClash 的 DNS 和 Fake-IP 处理流程。
- 单服务和汇总配置均启用 `unified-delay`。自动测速组每 300 秒访问一次 `http://www.gstatic.com/generate_204`，Mihomo 在第二次请求成功时以该次耗时计算延迟。

## 最终配置长什么样

单服务文件是标准 Mihomo YAML，OpenClash 加载后可以像其他节点类型一样选择策略组和代理：

```yaml
unified-delay: true
proxies:
  - name: 香港01
    type: x365
    server: edge.example.com
    port: 443
    uuid: 00000000-0000-0000-0000-000000000000
    host: authority.example.com
    path: /hk1
    sni: reality.example.com
    transport: h2
    client-fingerprint: chrome
    reality-opts:
      public-key: AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
      short-id: 0123456789abcdef
    udp: true

proxy-groups:
  - name: Efan - 主服务
    type: select
    proxies: [Efan - 主服务 Auto, 香港01]
  - name: Efan - 主服务 Auto
    type: url-test
    url: http://www.gstatic.com/generate_204
    interval: 300
    proxies: [香港01]

rules:
  - DOMAIN,api.efanapp.com,DIRECT
  - MATCH,Efan - 主服务
```

汇总文件 `efan-${user}-all.yaml` 的首层组是 `Efan Services`。它引用每个服务的选择组；每个服务组又包含自动测速入口和该服务全部可见节点。因此同一个活动配置中可以先选服务，再手选节点。

OpenClash 加载汇总文件后会生成实际运行文件，并补充自己的入口和管理字段。典型结构如下；代理认证值和控制器 secret 由 OpenClash 自身管理，不属于 Efan 缓存：

```yaml
port: 7890
socks-port: 7891
redir-port: 7892
mixed-port: 7893
tproxy-port: 7895
unified-delay: true
external-controller: 0.0.0.0:9090
dns:
  listen: 0.0.0.0:7874

proxies:                 # 每个节点仍是 type: x365
proxy-groups:
  - name: Efan Services  # 先选 service
    type: select
  - name: Efan - <service-id>
    type: select         # 再选 Auto 或具体节点
  - name: Efan - <service-id> Auto
    type: url-test
    url: http://www.gstatic.com/generate_204
    interval: 300
rules:
  - DOMAIN,api.efanapp.com,DIRECT
  - MATCH,Efan Services
```

## LuCI 页面状态

页面从路由器上的 `/etc/openclash/efan-*.json` 恢复最近更新的账号，更换浏览器或重启后仍然可用。读取状态失败时可点击“重试”。

- 按回车或点击“登录”会拉取全部服务。提交后清空密码，操作期间锁定按钮。
- 登录后显示服务、节点数、拉取状态和配置文件。可点击“更新全部服务”，或进入“配置管理”选择单服务或汇总配置。
- 拉取失败时逐项显示原因，保留已有配置。服务令牌失效时恢复登录表单。
- 点击“退出账号”并确认后删除路由器上的账号缓存，保留已有配置。

## 缓存和失效规则

- 账号缓存：`/etc/openclash/efan-${user}.json`，权限 `0600`。
- 单服务配置：`/etc/openclash/config/efan-${user}-${service-id}.yaml`，权限 `0600`。
- 汇总配置：`/etc/openclash/config/efan-${user}-all.yaml`，权限 `0600`。
- 写入使用同目录临时文件、`fsync` 和原子 rename。
- 登出删除账号缓存，保留全部 YAML。
- 任一服务明确返回 HTTP 401/403 时删除账号缓存，保留最后有效 YAML。
- 网络失败、TLS 错误、超时和 5xx 不删除账号缓存，也不覆盖最后有效 YAML。

### 自动更新

在“Efan 账号”页打开“自动更新 Efan 订阅”，选择更新周期和执行时间，然后点击“应用配置”。设置保存到 UCI 的 `efan_auto_update`、`efan_update_week_time` 与 `efan_update_day_time`。OpenClash 通过 crontab 刷新全部已缓存账号的所有服务。

页面显示上次自动更新的时间和结果。若最近一次更新失败或部分失败，还会显示上次成功时间。对应的 UCI 字段为 `efan_last_update_attempt`、`efan_last_update_status` 和 `efan_last_update_time`。

登录、手动刷新、退出和定时刷新共用写锁。自动任务通过 OpenClash 的 `job_start`、`job_lock` 和 `job_done` 协调执行，仅在活动的 `efan-*.yaml` 内容变化时请求重启。任务日志记录执行结果和数量。
