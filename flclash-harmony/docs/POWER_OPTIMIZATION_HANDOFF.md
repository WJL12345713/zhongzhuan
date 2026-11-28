# 功耗与发热优化交接记录（2026-11-28）

本文档记录 `flclash-harmony` 在 GitHub Actions 自动化构建接入以及面向 HarmonyOS NEXT 的功耗/发热专项优化内容，供后续开发者或 Agent 接力排查与迭代。

---

## 1. 基线与构建状态

- **仓库与分支**：`WJL12345713/zhongzhuan`（`main`）
- **当前代码版本号**：`versionName: "1.1.0"`、`versionCode: 1000002`（`flclash-harmony/AppScope/app.json5`，本次尚未递增版本号）
- **最新已验证构建**：
  - GitHub Actions 工作流：[`.github/workflows/build-hap.yml`](../../.github/workflows/build-hap.yml)
  - 最近成功构建：[Run #46147430505](https://github.com/WJL12345713/zhongzhuan/actions/runs/46147430505)（对应代码提交 `0df9165`）
  - 产物名称：`FlClash-HarmonyOS-unsigned-hap`（解压为 `entry-default-unsigned.hap`，约 `102.12 MB`，未签名）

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

---

## 4. 后续接力注意事项

1. **版本递增规范**：用户明确要求**后续每次改动代码重新打包前，必须同步递增 `flclash-harmony/AppScope/app.json5` 中的 `versionName` 与 `versionCode`**，避免测试包版本混淆。
2. **若需继续深挖 `:vpn` 进程功耗**：
   - 使用 DevEco Studio **Profiler → Energy / CPU** 模板（非 root `hdc shell` 无法直接读取 `/proc/<pid>/task/*`）采集 `com.flclash.harmony:vpn` 的热点调用栈；
   - 重点关注 `FlClashVpnService.ets` 中高频回调 `protectWithRetry` / `setFdMap` 的跨 NAPI 线程切换开销，以及 `ClashConfig.ts` 中 `tun.stack`（`Mixed` vs `System`）和 `sniffer` 在不同场景下的真实 CPU 对比。
3. **安全提醒**：如临时使用的 GitHub PAT 已完成使命，请在 GitHub 账号设置中及时撤销。
