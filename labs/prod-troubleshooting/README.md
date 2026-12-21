# Lab：线上排查 12 场景

对应文档：[docs/prod-troubleshooting](../../docs/prod-troubleshooting/)。

一个 Spring Boot `order-app` 注入故障，一个可调延迟的 `inventory-mock` 模拟下游。Tomcat 最大线程 10，Hikari 最大连接 2，业务池 2 + 队列 4。管理端口与业务端口分离，饱和时仍可看 metrics。

## 依赖

- JDK 21、Maven 3.8+、curl、python3
- 默认端口：应用 `18080`，库存 `18081`，管理 `18082`；集群实例 B 为 `18090` / `18092`
- 本验证环境无 Docker，脚本只走本地 jar

和 `main` 上的 `labs/drill-01-thread-pool/` 相互独立。S03b 复用其「慢下游占满 Tomcat 线程」思路，本模块自带 `inventory-mock`。

## 最短路径

```bash
cd labs/prod-troubleshooting
./scripts/start.sh
./scripts/verify-all.sh
./scripts/cleanup.sh
```

`verify-all.sh` 会反复启停进程，把证据写到 `evidence/verified/`，最后打印 `PASS/FAIL`。

分场景命令见 [场景手册](../../docs/prod-troubleshooting/scenarios.md)。

## 主要接口

| 路径 | 场景 |
|------|------|
| `GET /api/ok` | 健康基线 |
| `GET /api/fault/cpu?ms=800` | S01 |
| `GET /api/fault/leak?mb=8` | S02 |
| `GET /api/pool/biz?workMs=1500` | S03 |
| `GET /api/order/detail` | S03b / S05 / S12 |
| `GET /api/order/detail?fastFail=true` | S12 止血 |
| `GET /api/db/hold?ms=2500` | S04 |
| `GET /api/db/slow?ms=800` | S06 |
| `GET /api/db/by-order-no` / `/api/db/scan` | S06 对照 |
| `GET /api/fault/deadlock?dir=ab\|ba` | S07 |
| `GET /api/fault/lock?holdMs=200` | S08 |
| `GET /api/fault/gc?mb=8&times=12` | S09 |
| `GET /api/scope/fast` `/api/scope/slow` | S10 |
| `GET /api/instance` | 实例与泄漏计数 |

库存延迟：`GET http://127.0.0.1:18081/admin/delay?ms=2500`。

## 已验证

见 `evidence/verified/verify-report.txt` 与 `verify-summary.txt`。heap dump 体积大，验证后不入库，只保留 `s02b-heapdump-size.txt`。
