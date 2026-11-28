# 架构设计、核心链路与实机避坑手册 (`ARCHITECTURE_AND_GOTCHAS`)

---

## 一、核心运行时架构

```text
+-------------------------------------------------------------------+
|  Main UI Process (EntryAbility)                                   |
|  - ArkUI Views (Dashboard / Proxies / Profiles / Tools + 10 Sub)  |
|  - FlClashController (状态编排 / AppStorage / 指标轮询 / 订阅管理)   |
|  - SocketProxyService (127.0.0.1:<port> TCP RPC + 日志回调流)       |
+-------------------------------------------------------------------+
                       |  Loopback TCP (filesDir/vpn_ipc_port.txt)
                       v
+-------------------------------------------------------------------+
|  VPN Extension Process (ClashVpnAbility)                          |
|  - SocketStubService (TCPSocketServer)                            |
|  - FlClashVpnService -> CommonVpnService (VpnConnection / TUN fd) |
|  - libflclash.so (MetaCubeX mihomo 内核 + N-API socket protect)   |
+-------------------------------------------------------------------+
```

### 为什么不使用 Unix Domain Socket (`LocalSocketServer`)
- 在 HarmonyOS 7（API 26）真机沙箱中，`VpnExtensionAbility` 绑定本地 Unix Socket 会触发 `errno: 13 (EACCES)`。
- 当前已稳定采用 **回环 `TCPSocketServer` (`127.0.0.1:0`)** 方案：服务端启动后将动态分配端口写入应用沙箱 `filesDir/vpn_ipc_port.txt`；客户端每次 `sendMessageRequest` 若遭遇旧端口断开，会在 `connect` 阶段跳过提前 reject 并自动通过 `readIpcPort(true)` 重新读取端口发起一次重连。

---

## 二、模块关键约定

### 1. 规则与配置合并流（切勿破坏顺序）
1. 全局自定义规则与当前配置 `customRules` 在 `FlClashController.effectiveCustomRules()` 合并去重。
2. 订阅更新或编辑保存时，经 [Profile.ets](../proxy_core/src/main/ets/Profile.ets) 调用 `taskpool` 后台线程执行 [YamlUtil.executeScriptAndInject](../proxy_core/src/main/ets/utils/YamlUtil.ets) 与 `YamlUtils.injectDnsFields` / `applyYamlOverride`，并通过 core 的 `vailConfig` 校验后才原子写盘。
3. **关键注意**：即使配置了 JS 脚本且本次脚本未改动配置 JSON，也**必须**继续执行后置 `injectDnsFields`，不能提前 `return` 跳过（已在历史修复中固化）。

### 2. SDK `5.0.5(17)` 兼容边界
- `build-profile.json5` 设置了 `"compatibleSdkVersion": "5.0.5(17)"`，即使本地使用 API 21 SDK 编译，也禁止使用未在 API 17 提供的声明式属性：
  - `Tabs.customContentTransition` (`@since 18`) → 禁用，使用 `animationDuration(300)` + `AnimationMode.ACTION_FIRST`
  - `SheetOptions.enableFloatingDragBar` / `modalTransition` (`@since 20`) → 禁用，仅使用 `detents` / `dragBar` / `showClose` / `title` / `backgroundColor` / `onDisappear`
  - `Alignment` 底部居中枚举名为 **`Alignment.Bottom`**（不存在 `Alignment.BottomCenter`）

### 3. VPN 启动与 IPv6 一致性
- **本应用自排除禁忌**：未启用「分应用代理」时，`rejectList` 绝对不能把 `com.flclash.harmony` 自身加进去，否则 App 内的出口 IP 检测、Geo 更新与代理订阅更新将直接绕过代理隧道。
- **TUN IPv6 同步**：`FlClashController.pushVpnOptions()` 需从 `clashConfig.ipv6 ?? false` 读取状态，避免 UI 关闭 IPv6 后 TUN 层依然分配 IPv6 地址。
- **启停异步竞态防护**：`FlClashVpnService.startVpn()` 在 `500ms` 旧连接销毁等待与 `await getTunFd()` 之后必须再次检查 `this.isStopped`，若中途已被停用则立刻回收而不启动核心。

### 4. ArkTS 与文件系统高频陷阱
- **`fs.open` / `fs.write` 规范**：
  - 写入 `util.TextEncoder().encodeInto(str)` 产物时，**必须按 `bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength)` 切片**，否则可能写入整个底层缓冲区的垃圾尾字节导致 YAML 损坏；
  - 所有 `fs.open` 与数据库 `ResultSet` 必须在 `try { ... } finally { await fs.close(...) / rs.close(); }` 中释放；
  - `fs.copy` 返回 `Promise<void>`，必须 `await` 后再读取目标文件。
- **异常对象格式**：ArkTS 中很多系统/通信异常属于 `BusinessError` 而非 JS `Error` 实例，统一经过 `formatErrorMessage` / `formatErr` 提取 `.code` 与 `.message`。
- **安全剪贴板与扫码**：`pasteboard.getSystemPasteboard().getData()` 配合系统安全组件 `PasteButton` 可免 `READ_PASTEBOARD` 权限弹窗；真机 ScanKit 如被取消会抛出 `scanCore.ScanErrorCode.SCAN_SERVICE_CANCELED`，需静默忽略不报红错。

### 5. ArkUI 列表与动画规范
- `ForEach` Key 不得拼接易变属性（如延迟值、展开/更新态、数组下标），否则会触发组件销毁与转场闪烁；
- 高频每秒变化状态（如 `vpnDurationSec`、`speedUp/Down`、`connectionCount`）必须封装在独立小 `@Component` 内订阅，避免整页 `build()` 重跑；
- 所有无限循环脉冲动效与 `setTimeout` 定时器必须在 `onVisibleAreaChange` 不可见、组件 `aboutToReuse` 及 `aboutToDisappear` 时彻底清理。
