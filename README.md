# wansense — 多 WAN 智能选路

运营商归属驱动的多宽带自动选路，面向 OpenWrt / iStoreOS（双 WAN：移动 + 华数）。

## 原理

国内三大运营商之间是结算/转接关系，跨运营商访问要绕交换点，延迟高、丢包多；同运营商内网直达。
所以本工具**不按"测速"选路，按"目标 IP 归属运营商 → 走对应 WAN"**选路，再辅以质量矩阵微调。

```
每日 02:00 抓取运营商段 → 建归属库(ipset) → 探测 WAN×运营商质量 → 决策 → 策略路由注入
```

## 数据源

- 主源：ipcn.chacuo.net（按运营商分类，每日更新，电信/联通/移动/教育/华数/广电/云厂商等）
- 校验：APNIC delegated + BGP 宣告前缀

8 个归属组：`mobile` `wasu` `telecom` `unicom` `edu` `guangdian` `cloud` `othercn`

## 安装

```sh
scp wansense-0.1.0.run root@10.10.10.1:/tmp/
ssh root@10.10.10.1 'sh /tmp/wansense.run'
```

自解压安装器，幂等，保留已有 UCI 配置。

## 使用

LuCI → 网络 → **多 WAN 智能选路**（只读总览 + 手动触发）。

- 依赖：`ipset` `ip-route` `lua-cjson` `ip-full`（安装器自动装）
- 日志：`/usr/share/wansense/wansense.log`

## 配置（/etc/config/wansense）

- `global.enabled` 总开关
- `global.update_hour` 每日抓取时刻（默认 2）
- `global.interval` 探测周期（默认 3600s，cron 每小时粒度）
- `wan.*` 每条 WAN：`iface` `name` `gateway` `table` `mark`
- `target.*` 每类探测目标：`cat` `host`（host 留空 = 不探测，该类走默认路由或 pin）

## 目录

```
scripts/        fetch_prefixes / build_db / probe / decide.lua / apply_routes / 编排
files/          UCI 配置 + init.d + LuCI 插件
build_run.sh    打包 wansense.run
.github/        CI 自动构建 + Release
```
