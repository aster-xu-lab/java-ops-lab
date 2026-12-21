# Docker Compose 补充验证

日期：2026-12-21（Asia/Shanghai）

在本机 Docker 29.1.3 上执行 `docker compose up -d --build`。两个服务均为 `Up`：

- `inventory-mock` 映射 `8081`
- `order-query` 映射 `8080` / `8082`

`GET http://127.0.0.1:8081/health` 返回 `{"status":"UP","delayMs":2500}`。  
`GET http://127.0.0.1:8080/api/order/detail` 约 2.0 秒后 HTTP 504，正文为库存调用 `Connect timed out`。这与该 Lab 默认 `DELAY_MS=2500`、订单侧超时更短的设定一致。

未在 Compose 场景下重做完整 jstack 演练。本地 jar 模式仍以原 README 为准。
