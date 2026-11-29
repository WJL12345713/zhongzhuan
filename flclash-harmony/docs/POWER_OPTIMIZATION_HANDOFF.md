# 功耗与发热优化交接记录（2026-11-28）

本文档记录 `flclash-harmony` 在 GitHub Actions 自动化构建接入以及面向 HarmonyOS NEXT 的功耗/发热专项优化内容，供后续开发者或 Agent 接力排查与迭代。

---

## 1. 基线与构建状态

- **仓库与分支**：`WJL12345713/zhongzhuan`（`main`）
- **当前代码版本号**：`versionName: "1.1.2"`、`versionCode: 1000004`（`flclash-harmony/AppScope/app.json5`）
- **上一云端基线构建**：
  - GitHub Actions 工作流：[`.github/workflows/build-hap.yml`](../../.github/workflows/build-hap.yml)
  - 基线构建：[Run #46147430505](https://github.com/WJL12345713/zhongzhuan/actions/runs/46147430505)（对应代码提交 `0df9165`）
  - 本地最新未签名产物：`flclash-harmony/dist/FlClash-HarmonyOS-v1.1.2-unsigned.hap`（由 `ohos-cli` `hvigorw` Release 编译生成）

---

## 2. 华为官方参考规范

本次优化对照了华为 HarmonyOS 开发者官方最佳实践：
- [应用功耗体验](https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-power-consumption-experience/)
- [省电和深色模式下低功耗设计](https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-low-power-design-in-dark-mode)
- [后台任务合理使用](https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-use-of-background-tasks)
- [静态场景低功耗规则](https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-static-scenarios)
- [CPU高负载分析](https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-high-cpu-load-analysis)
- [网络资源合理使用](https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-reasonable-network-use)

---

## 3. 本次全部代码与配置变更

### 3.1 云端自动编译流水线（commit `85dc3de`）
- 新增 `.github/workflows/build-hap.yml`：
  - 在 `ubuntu-latest` 上自动安装 `libgl1-mesa-dev`、JDK 17 与 HarmonyOS Command Line Tools `6.0.1.251`（API 21）。
  - 自动执行 `ohpm install --all` 与 `hvigorw assembleHap -p product=default -p buildMode=release --no-daemon` 并上传未签名 `.hap` Artifact。

### 3.2 后台生命周期、UI 渲染、IPC 与 Go GC 优化（commits `28215fb`、`8847e12`）
1. **解除主 UI 进程冗余后台保活**（`entry/src/main/ets/service/FlClashController.ets`）
   - 移除 `startVpn()` 中的 `BackgroundKeepAlive.start()` 调用。VPN 隧道由独立系统进程 `ClashVpnAbility`（`VpnExtensionAbility`）承载，主 UI 进程 `EntryAbility` 退后台后由系统按规范挂起。
2. **消除静态页面无限循环动画**（`entry/src/main/ets/views/DashboardView.ets`）
   - `VpnPulseDot` 取消连接成功后的 `iterations: -1` 无限呼吸动画，改为仅在 `vpnBusy`（连接/断开过渡态）执行有限次（`iterations: 3`）动画，并监听 `appForeground` 在退后台时立即停止动画。
3. **前台 Tab 感知与系统省电模式降频**（`FlClashController.ets`、`entry/src/main/ets/pages/Index.ets`、`entry/src/main/ets/views/ConnectionsView.ets`）
   - 在 `FlClashController` 中增加 `appForeground`（`AppStorage`）与 `setDashboardActive(active)` 状态联动；在 `Index.ets` 切换 Tab 或打开/关闭子页面时同步状态，仅在“前台 + 首页 Tab”运行测速定时器。
   - 首页测速轮询间隔从 `1000ms` 调整为 `2000ms`；通过 `@kit.BasicServicesKit` 的 `power.getPowerMode()` 检测 `MODE_POWER_SAVE` / `MODE_EXTREME_POWER_SAVE`，省电模式下自动降频至 `3500ms`。
   - 连接数统计改为每 3 个 tick（约 6 秒）更新一次；移除定时循环中的 `syncWidget(false)` 高频刷盘调用（仅在状态变化及切后台时同步小组件）。
   - `ConnectionsView.ets` 监听 `appForeground`，退后台暂停轮询，轮询间隔从 `1500ms` 放宽至 `3000ms`。
   - `Index.ets` 切换至“代理” Tab 的自动刷新冷却时间从 `2500ms` 提高到 `15000ms`。
4. **减少本地 IPC 短连接握手**（`proxy_core/src/main/ets/rpc/SocketProxyService.ets`）
   - 为 `isSocketReady()` 增加 3 秒存活缓存（`lastSocketAliveMs`），并在每次成功收到 RPC 响应后刷新时间戳，避免业务调用前额外新建并关闭一次 `127.0.0.1` TCP 探测连接。
5. **Go 运行时 GC 与默认内核参数**（`proxy_core/src/main/cpp/napi_init.cpp`、`entry/src/main/ets/service/SettingsStore.ets`、`proxy_core/src/main/ets/models/ClashConfig.ts`）
   - `napi_init.cpp` 将 `GOGC` 从 `75` 调至 `150`（保留 `GOMEMLIMIT=128MiB` 软上限），降低大流量下 Go GC 频次。
   - 默认 `log-level` 从 `LogLevel.Info` 改为 `LogLevel.Warning`。
   - 默认 `dns['fallback-lazy-query']` 改为 `true`，`proxy-server-nameserver` 从 4 路精简为 2 路（`https://doh.pub/dns-query`、`8.8.8.8`）。

### 3.3 Fake-IP TTL 与鸿蒙系统域名过滤优化（commit `0df9165`）
- **真机 `hdc` 排查发现**：
  - `com.flclash.harmony` 主进程优化后 4 分钟仅消耗 `0.13s` CPU；
  - `com.huawei.hmos.health.core` 等系统服务在 `hilog` 中出现向 Fake-IP `198.18.*.*:443` 建连并反复 40 秒超时的日志（`weakNetTcpTimeout`），且默认 `"fake-ip-ttl"` 仅为 `1` 秒。
- **修复内容**：
  - `ClashConfig.ts`：将默认 `"fake-ip-ttl"` 从 `1` 改为 `300`（5 分钟）；将华为/鸿蒙系统常用域名（`+.hicloud.com`、`+.huawei.com`、`+.dbankcdn.com`、`+.harmonyos.com`、`*.local`、NTP/STUN 域名）加入默认 `fake-ip-filter`。
  - `SettingsStore.ets`：在 `parseClashConfig()` 中自动将旧缓存里 `<= 1` 的 `fake-ip-ttl` 迁移升级为 `300`。

### 3.4 `:vpn` 内核调度、TUN 协议栈、Fake-IP 迁移与长连接优化（`v1.1.1`）
- **真机 `hdc` 与 `libflclash.so` 深度排查结论**（针对已安装 `0df9165` 基线包）：
  1. `/proc/<vpn_pid>/stat` 显示 `:vpn` 进程创建了 `38` 个线程，累计用户态 CPU (`138.12s`) 为内核态 (`12.23s`) 的 **11.3 倍**，静默待机偶发 `12.5%~30.4%` 尖峰；
  2. `hidumper --net` 实测仍存在 `35` 条 `198.18.0.*:443` Fake-IP 连接（其中 `198.18.0.96:443` `TIME_WAIT` 达 `20` 条、`CLOSE_WAIT` `9` 条），原因在于旧版持久化 `clashConfigJson` 未合并新增华为/鸿蒙系统域名 `fake-ip-filter`，且默认 `overrideDns=false` 时订阅 YAML 自带的 `dns:` 段会绕过 `ClashConfig.ts` 的默认过滤表；
  3. `libflclash.so` 反汇编确认 `main.initSocketHook` 在每次调用 `protect(fd)` 时以 `20ms` 步长轮询 `FdMap`（最长 `500ms`），同时 `hilog` 可见每次 `protect(fd)` 均触发 `netmanager` 打印权限回退日志（3 分钟内 `70+` 次）并唤醒 `netsysnative` / `hiview` / `hilogd`；
  4. 默认 `Tun.stack = Mixed` 会让所有 UDP/QUIC（443）走 Go 用户态 gVisor 协议栈，且 `ClashConfig` 构造函数默认附带 `SnifferDefault.enable = true`（对 HTTP/TLS/QUIC 执行流嗅探，包含 QUIC Initial 解密）。
- **修复与优化内容**：
  1. **Go 运行时调度限核与 GC 放宽**（`proxy_core/src/main/cpp/napi_init.cpp`）：新增 `setenv("GOMAXPROCS", "4", 0)` 避免在 14 核设备上拉起过多大核线程争抢调度；`GOGC` 调至 `200`（保留 `GOMEMLIMIT=128MiB` 上限）。
  2. **切换默认 TUN 协议栈并关闭冗余 Sniffer**（`ClashConfig.ts`、`SettingsStore.ets`、`ConfigSettingsView.ets`）：
     - 默认 `Tun.stack` 从 `Mixed` 改为 `System`（走 `sing-tun` 轻量系统栈，规避 UDP/QUIC 走 gVisor 用户态开销）；
     - `SnifferDefault.enable` 默认改为 `false`，仅当用户开启「覆写域名嗅探 (Sniffer)」时启用；
     - `defaultKeepAliveInterval` 从 `30s` 放宽至 `120s`，减少空闲长连接保活探测唤醒射频频次；
     - 在 `SettingsStore` 中加入一次性 `powerProfileVersion = 1` 迁移，使已有测试机无需清数据即可自动切换上述低功耗默认项，同时保留后续在设置页手动覆盖的自由。
  3. **Fake-IP 全路径补全与策略组 `lazy: true` 注入**（`YamlUtils.ts`、`Profile.ets`、`FlClashController.ets`、`SettingsStore.ets`）：
     - 在 `SettingsStore.parseClashConfig()` 与 `YamlUtils.applyPowerDefaultsToDoc()` 双链路自动补全华为/鸿蒙系统域名（`+.hicloud.com`、`+.huawei.com`、`+.dbankcdn.com`、`+.harmonyos.com`、`+.hispace.hicloud.com`、`+.push.hicloud.com`、`+.vmall.com` 等）到 `fake-ip-filter`；
     - 为未显式设置 `lazy` 的 `url-test` / `fallback` / `load-balance` 策略组及 providers 自动注入 `lazy: true`，并在 `loadActiveProfile()` 时幂等检查补齐。
  4. **IPC 长连接复用与外围轮询收敛**（`SocketProxyService.ets`、`FlClashController.ets`、`FlClashVpnService.ets`、`Request.ts`、`LogsView.ets`）：
     - `SocketProxyService` 对高频常规 RPC 复用单条串行持久化 `127.0.0.1` TCP 连接，消除每 2 秒指标轮询的握手与 `TIME_WAIT` 开销；`checkIpInfo` 失败重试上限从 4 轮减为 2 轮；
     - `Request.queryCurrentIpInfo` 竞速胜出或超时后立即 `destroy()` 其余在途请求，避免冗余 TLS/HTTP 流量；
     - `FlClashController.tickMetrics` 将连接数全量拉取频次从每 3 tick 放宽至每 5 tick（10 秒/省电 17.5 秒）；
     - `FlClashVpnService.startClash` 在 `protectWithRetry` 返回后检查 `isStopped` 再调用 `setFdMap`；
     - `LogsView` 监听 `appForeground`，退后台自动 `stopLogs()` 暂停日志流推送。

### 3.5 `v1.1.1` 真机 `hdc` 实测对比验证（设备 `5MT0226707008737`，`22:07:31` 装机）
- **版本确认**：`bm dump -n com.flclash.harmony` 确认运行 `versionName: "1.1.1"`（`versionCode: 1000003`）。
- **稳态功耗与 CPU 表现**：
  - 8 秒静默采样 `/proc/41650/stat`：`:vpn` 进程 `utime` 仅增加 `50ms`（单核约 `0.625%`），`VmRSS` 从峰值 `247.8 MB` 回落至 `151.1 MB`，线程数 `34`（`v1.1.0` 静默基线为 `38`）；
  - 刷推实测窗口（`com.twitter.android` 占 `7.17%`、`26` 条并发代理连接）`hidumper --cpuusage` 显示 `:vpn` 平均总占用 **`1.14%`**（用户态 `0.76%` + 内核态 `0.39%`），主 UI 进程 **`0.0%`**；
  - 电池温度维持 **`27.0°C`**、`soc_thermal` **`30.0°C`**、`shell_back` **`30.0°C`**。
- **连接与 IPC 收敛效果**：
  - `198.18.*` Fake-IP 残留连接从 `v1.1.0` 的 `35` 条（含 `TIME_WAIT` 20 条、`CLOSE_WAIT` 9 条）降至 **`1` 条**；
  - `127.0.0.1` 回环 IPC 稳定为 `2` 条 `ESTABLISHED`（长连接复用生效，`0` 条 `TIME_WAIT`）。

### 3.6 后台掉线恢复、策略组 `lazy` 回退与事件级诊断轨迹（`v1.1.2`）
- **真机排查与机制定位**：
  1. 连机抓包确认 `:vpn` 进程（`PID 30989`）曾在运行中途相比主进程（`PID 16786`）晚约 10 分钟单独重建，且曾出现 `127.0.0.1` IPC 在线但无 `vpn-tun` 与 `7890` 监听的状态；
  2. `FlClashController.handleConnectionRefused()` 此前仅重启 `:vpn` 扩展并 `loadActiveProfile(false)`，未重建 `vpn-tun` 隧道也未同步纠正 UI `vpnRunning`，导致后台掉隧道后出现“假在线回大陆”。
- **修复与增强内容**：
  1. **真实隧道状态查询与对齐恢复**（`IClashManager.ts`、`FlClashVpnService.ets`、`SocketProxyService.ets`、`FlClashController.ets`）：
     - 在 `:vpn` 侧实现 `ClashRpcType.queryTunnelState`、`GetVpnRunTime`，并在 `MetricsSnapshot` 中附带 `tunnelRunning`；
     - 在 `doBootstrap()`、回前台 `setAppForeground(true)`、`tickMetrics()` 与 `handleConnectionRefused()` 统一走 `reconcileVpnState()`，发现 `vpnRunning` 与底层隧道状态失步时自动重建隧道并刷新代理状态，防止静默直连。
  2. **恢复轻量化 `BackgroundKeepAlive` 后台任务与收敛 `lazy` 注入**（`FlClashController.ets`、`YamlUtils.ts`）：
     - 在 `startVpn()` 与恢复成功后重新启用 `BackgroundKeepAlive.start()`（主 UI 进程退后台已停止一切定时器与轮询，仅保持 `dataTransfer` 后台标识防系统强杀关联扩展）；
     - 取消 `YamlUtils.applyPowerDefaultsToDoc()` 对 `url-test` / `fallback` / `load-balance` 策略组强制注入 `lazy: true`（仅保留给 `proxy-providers` / `rule-providers`）。
  3. **事件级零轮询诊断轨迹**（`DiagLog.ts`、`ClashVpnAbility.ets`、`FlClashVpnService.ets`、`FlClashController.ets`、`LogsView.ets`）：
     - 新增 `DiagLog`（仅关键状态变化时追加写入沙箱 `vpn_diag.log`，上限 64KB 自动截断），并在 `LogsView` 顶栏新增“轨迹”弹窗支持查看、复制、清空。

---

## 4. 后续接力注意事项

1. **版本递增规范**：用户明确要求**后续每次改动代码重新打包前，必须同步递增 `flclash-harmony/AppScope/app.json5` 中的 `versionName` 与 `versionCode`**，避免测试包版本混淆。
2. **若需继续深挖 `:vpn` 进程功耗**：
   - 使用 DevEco Studio **Profiler → Energy / CPU** 模板（非 root `hdc shell` 无法直接读取 `/proc/<pid>/task/*`）采集 `com.flclash.harmony:vpn` 的热点调用栈；
   - 重点关注 `FlClashVpnService.ets` 中高频回调 `protectWithRetry` / `setFdMap` 的跨 NAPI 线程切换开销，以及 `ClashConfig.ts` 中 `tun.stack`（`Mixed` vs `System`）和 `sniffer` 在不同场景下的真实 CPU 对比。
3. **安全提醒**：如临时使用的 GitHub PAT 已完成使命，请在 GitHub 账号设置中及时撤销。
