# 跨会话完整开发演进记录 (`DEVELOPMENT_HISTORY`)

> 本文档按时间线汇总横跨多个开发会话的完整演进过程，覆盖初始打通、真机排错、功能扩展、官方设计重构、全源码深度审计与 `v1.1.0` 发布。

---

## 第一阶段：独立客户端原型与 HarmonyOS VPN 沙箱内核打通

### 目标
脱离 Flutter，构建基于 Stage 模型纯 ArkUI + `libflclash.so`（mihomo 核心）的原生鸿蒙独立版 FlClash 客户端（`com.flclash.harmony`）。

### 解决的关键技术阻碍
1. **`VpnExtensionAbility` 沙箱 `LocalSocketServer` 被拒（`errno: 13 EACCES`）**：
   - 鸿蒙 7（API 26）真机 `ClashVpnAbility` 无法绑定 `AF_UNIX` 域套接字。
   - 改造方案：在 [SocketStubService.ets](../proxy_core/src/main/ets/rpc/SocketStubService.ets) 改为监听 `127.0.0.1:0`（系统分配空闲回环端口）的 `TCPSocketServer`，将端口写入 `filesDir/vpn_ipc_port.txt` 供主进程 [SocketProxyService.ets](../proxy_core/src/main/ets/rpc/SocketProxyService.ets) 读取并连接。
2. **TUN `protect` 保护与直连 N-API**：
   - 通过 `libflclash.so` 导出的 `startTun(tunFd, callback)` 与 `setFdMap(id)` 完成内核出站 socket 保护与 fd 映射。
3. **VPN 路由防回环自排除 Bug 修复**：
   - 修正未开启分应用代理时 `blockedApplications` (`rejectList`) 错误包含本应用包名导致 App 内 IP 检测与订阅下载绕过 VPN 的问题。
4. **出口 IP 竞速与延迟处理**：
   - 将海外与国内 IP 检测源拆路竞速，并调整超时大于 Go 内核 `initSocketHook` 首次约 `5s` 的保护等待。
5. **系统异常与安全剪贴板适配**：
   - 统一提取 ArkTS `BusinessError` 的 `code`/`message`（避免 `String(err)` 打印 `[object Object]`）；导入面板集成安全控件 `PasteButton` 实现免权限一键粘贴。
6. **CMake 构建空格路径修复**：
   - 注释 `proxy_core/src/main/cpp/CMakeLists.txt` 中会因路径空格报错的 `include(${PACKAGE_FIND_FILE})`。

---

## 第二阶段：交互动效重构与系统生态能力扩展

### 核心能力落地
1. **官方 ArkUI 动效系统接入**：
   - 按 `compatibleSdkVersion: 5.0.5(17)` 兼容边界，全面引入 `curves.springMotion`、`geometryTransition`（一镜到底滑块过渡：`bottom_nav_pill`、`side_nav_pill`、`proxy_group_pill`、`dashboard_mode_pill`、`active_profile_badge`）、`ScaleSymbolEffect` 与 `Swiper` 左右滑切策略组。
   - 通过稳定静态 `ForEach` Key 与子组件 `@StorageProp` 原地更新，消除测速或选节点时的整批卡片销毁闪烁。
2. **订阅下载容错链路强化**：
   - 实现 `http` 模块多层回退下载（支持 URL 归一化、Basic Auth、强制 IPv4、HTTP/1.1 回退、多格式节点/通用链接转换 Clash YAML）。
3. **新增生态功能**：
   - **扫码导入**：[ProfilesView.ets](../entry/src/main/ets/views/ProfilesView.ets) 接入 ScanKit 扫码（`scanBarcode.startScanForResult`）。
   - **WebDAV 云同步与本地导入导出**：[BackupSyncService.ets](../entry/src/main/ets/service/BackupSyncService.ets) + [BackupSyncView.ets](../entry/src/main/ets/views/BackupSyncView.ets) 支持基于 `@kit.RemoteCommunicationKit` (`rcp`) 的连接测试、目录创建与配置整包备份恢复。
   - **桌面服务卡片与后台保活**：[EntryFormAbility.ets](../entry/src/main/ets/entryformability/EntryFormAbility.ets) + [WidgetCard.ets](../entry/src/main/ets/widget/pages/WidgetCard.ets) + [WidgetSyncService.ets](../entry/src/main/ets/service/WidgetSyncService.ets) + [BackgroundKeepAlive.ets](../entry/src/main/ets/service/BackgroundKeepAlive.ets)。
   - **全局与分配置规则覆写 + 深色防闪白**：新增 [GlobalRulesView.ets](../entry/src/main/ets/views/GlobalRulesView.ets)、[ProfileEditorView.ets](../entry/src/main/ets/views/ProfileEditorView.ets) 与系统栏沉浸随动。

---

## 第三阶段：流量曲线可视化、官方性能审计与 HarmonyOS Design 重构

1. **双线平滑实时速度曲线 ([TrafficCurveChart.ets](../entry/src/main/ets/components/TrafficCurveChart.ets))**：
   - 用自定义 `Canvas`（`RenderingContextSettings(true)` 抗锯齿、Fritsch-Carlson 保单调三次样条、`Path2D` 缓存、渐变填充、`8 KB/s` 最小自适应刻度网格、`onVisibleAreaChange` 不可见暂停绘制）替换旧柱状脉冲条，同时呈现下载（主题主色）与上传（成功色）近 30 秒实时速度曲线。
2. **对照华为官方性能指导排查并修复 6 项隐患**：
   - 补全 `fileUtils.ts` (`readFileUri`) 与 `SocketProxyService.ets` (`upLoadProvider`) 中遗漏的 `await fs.copy(...)`，补齐 `writeFile` `TRUNC` 与 `try/finally` 关闭及 `ArrayBuffer` 切片；
   - 修复 `EntryAbility` 前后台切换未联动导致的后台空轮询计时（改用 `vpnStartWallMs` 墙钟校准 + 前台恢复再轮询）；
   - 修复 `DashboardView` `VpnPulseDot` 无限动画重入与离屏不停动画问题，将高频 `@StorageProp` 拆出 `DashboardView` 根组件消除整页每秒全量重绘；
   - `ConnectionsView` / `LogsView` 引入 `ListDataSource` 懒加载、`cachedCount`、单次过滤缓存与单调递增稳定 Key (`LogRowEntry.seq`)；
   - 将 `start_icon.png` 从 `550x550` 缩至 `256x256`，消除 CodeLinter `@performance/start-window-icon-check` 建议。
3. **HarmonyOS Design UI 规范升级**：
   - 新建 [DesignComponents.ets](../entry/src/main/ets/components/DesignComponents.ets) 统一圆角阶梯 `DesignTokens`、标准 `56vp` `SubPageHeader`（含 `40×40vp` 圆形返回按钮）及 `EmptyStateCard`；
   - 全面替换 ASCII/Emoji 符号为系统 `SymbolGlyph`；将筛选/导入弹层改为原生可拖拽 `bindSheet` 半模态；所有按钮改用 `constraintSize({ minHeight })` 适配多字号与横竖屏。

---

## 第四阶段：交互打磨、去重收敛、全源码加固与 `v1.1.0` 发布

1. **解决代理页刷新无响应与底部空白问题**：
   - 修复内核未拉起或未重载配置时 `refreshProxyGroups(true)` 静默空返的问题，增加自动拉起/重载与明确 Toast 错误反馈；
   - 首页启动面板 `HeroStatusCard` 重构为三段式布局（状态胶囊+计时 / 全宽防截断订阅条 / 48vp 全宽主启停按钮）。
2. **引入精确到秒的最新订阅刷新时间**：
   - 在 `SettingsStore` 与 `FlClashController` 持久化 `lastSubscriptionRefreshTime` 并追踪 `activeProfileUpdatedAt`，[FormatUtils.ets](../entry/src/main/ets/utils/FormatUtils.ets) 新增 `formatDateTimeWithSeconds`（精确到秒）。
3. **极简去重清理 UI 冗余**：
   - 代理页合并顶栏/底栏双刷新入口：底部大号「刷新」统一负责更新 URL 订阅或重载节点，订阅更新时间融入「代理」副标题下方（字号放大至 `14fp`）；
   - 按「标签页（仅底部大按钮测速）」与「列表展开（仅各组右侧测速）」互斥保留唯一测速按钮；配置页删除顶部重复刷新横条与全刷按钮。
4. **全源码 P0 + P1 + P2 深度审校与修复**：
   - **P0**：修复冷启动点桌面卡片被 `consumePendingWidgetAction` 提前清空失效、`pushVpnOptions()` 硬编码 `ipv6: true`、`YamlUtil.executeScriptAndInject` 脚本无修改时跳过后置规则注入、`FlClashVpnService.startVpn` 异步等待期被 `stopVpn` 打断引发 TUN 泄漏、`FlClashController` 启停与 `bootstrap` 加并发互斥锁、`Request.queryCurrentIpInfo` 的 IPv6 `0ms` 竞态超时（改为 `1200ms`）；
   - **P1**：修复 `SocketProxyService` 连接阶段 `error` 事件抢先拒掉 Promise 导致 `freshPort` 自动重连失效的问题、清理 `upLoadProvider` 临时文件、补全 `Profile.ets` / `fileUtils.ts` / `ProfileRepo.ets` 的 `try/finally` 资源关闭与 `ArrayBuffer` 切片、补全 `BackupSyncService` URL 协议检查及 `20MB` 备份上限、补全各视图异步异常提示与定时器/日志流退出防泄漏（`LogsView` `120ms` 节流）；
   - **P2**：`EntryAbility.setupWindow` 设置原生窗口底色防止深色冷启动闪白、`Index.SubPageBuilder` 补充未知路由兜底页、统一 `AboutView` 等次级页 `Scroll` 与 `maxWidth` 横屏约束、`>=12fp` 字体标准及清理 `updateAllUrlProfiles` 死代码与 `napi_init.cpp` 日志格式化缺陷。
5. **版本正式标定 `v1.1.0` (`versionCode: 1000002`)**：
   - `AboutView` 与 `ToolsView` 接入 `bundleManager.getBundleInfoForSelfSync` 动态读取版本信息，输出版本化 Release 包 `FlClash-HarmonyOS-v1.1.0-unsigned.hap`。
