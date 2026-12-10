# grpc驱动协议库

驱动与 IoT 平台之间的 gRPC 协议定义（纯 proto + 生成的 Go 代码）。

## 服务概览

| proto | 服务 | 职责 |
|-------|------|------|
| driver | DriverInstanceService | 驱动注册 / 心跳 / 注销 |
| device | RpcDevice | 设备注册、连接管理、状态查询；批量注册、批量心跳 |
| group | RpcGroup | 设备分组查询（树形，按名称过滤） |
| data | DataService | 物模型数据 + 串口透传的上报 / 下发 / 订阅推送 |
| alarm | AlarmService | 告警上报（单条 / 批量） |
| product | RpcProduct | 物模型（属性 / 服务 / 事件）加载 |
| health | Health | gRPC 标准健康检查 |

## 安装编译工具

* 安装 buf（统一生成入口）

> https://buf.build/docs/installation

* 或安装裸 protoc 路线（可选）：protoc + protoc-gen-go + protoc-gen-go-grpc

~~~
go install google.golang.org/protobuf/cmd/protoc-gen-go@latest
go install google.golang.org/grpc/cmd/protoc-gen-go-grpc@latest
~~~

## 生成代码

~~~sh
buf generate      # 推荐
# 或
make gen-all      # 委托 buf，需本机有 make
~~~

## 质量门禁

~~~sh
buf lint          # 风格检查（历史风格规则已在 buf.yaml 中豁免）
make breaking     # 对比 v1.5.1 检查破坏性变更；发新 tag 后请更新 Makefile 中的基线
~~~

协议只做**加法式演进**（新增枚举值 / 字段 / RPC），破坏性变更由 `buf breaking` 拦截。

## 串口透传约定

透传复用 `Command` 通道，`payload` 承载原始字节流，`points` 不填：

* **上行**（驱动→平台）：`OperationType_RAW_SERIAL_REPORT`，走 `DataService.Report` / `Send`；批量走 `BatchReport(ReportSet)`
* **下行**（平台→驱动）：`OperationType_RAW_SERIAL_SEND`，平台经 `Subscribe` 流推送
* **应答**：`needAck=true` 时驱动回 `RAW_SERIAL_SEND_RESPONSE`，**traceId 原样回显**用于关联请求
* **寻址**：`gatewayId` 定位网关，`deviceId` 定位子设备；`deviceId=0` 表示网关自身帧（不区分子设备）
* **背压**：串口速率远低于 gRPC，平台对 `needAck` 下发应等应答后再推下一帧，避免命令在驱动侧堆积
* **时间**：`Command.time` 为采集时间；驱动断网缓冲后补报时必须携带原始时间，不填则平台按接收时间打戳
* 串口号 / 波特率等物理端口参数属于驱动内部配置，协议不感知

## 批量操作约定

| 操作 | RPC | 说明 |
|------|-----|------|
| 设备批量注册 | `RpcDevice.BatchSave` | 请求带 `driverId` + `repeated Device` |
| 设备批量心跳 | `RpcDevice.BatchKeepAlive` | 请求带 `repeated int64 deviceIds`，高频操作 |
| 数据批量上报 | `DataService.BatchReport` | 含透传帧（`ReportSet.commands[].payload`） |
| 告警批量上报 | `AlarmService.BatchReportAlarm` | |

* 返回**逐设备结果**（`BatchResultItem`）：部分失败不影响其他设备，调用方可针对性重试
* `success=false` 仅当整批全部失败；单条失败看 `results[].success`
* 建议每批 ≤ **500** 条（gRPC 默认单消息 4MB 上限），超过请分批
* 设备离线单独调用 `Offline` 下线即可，平台侧有缓存兜底
