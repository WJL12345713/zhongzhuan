# FlClash HarmonyOS (`com.flclash.harmony`)

> **当前版本**：`v1.1.0` (`versionCode: 1000002`)
> **架构**：HarmonyOS Stage 模型纯 ArkUI + `libflclash.so`（MetaCubeX / mihomo 内核）
> **SDK 要求**：`targetSdkVersion: 6.0.1(21)` · `compatibleSdkVersion: 5.0.5(17)` · `arm64-v8a`

这是一个独立适配 HarmonyOS 5 / 6 / 7（含 HarmonyOS 7 API 26 真机验证）的 FlClash 代理客户端工程，包含完整多端界面、VPN 扩展沙箱通信、订阅解析与覆写、流量速度曲线、桌面卡片、WebDAV 云同步与二维码导入等功能。

---

## 目录结构

```text
flclash-harmony/
├── AppScope/
│   └── app.json5                        # bundleName 与版本号 (v1.1.0 / 1000002)
├── build-profile.json5                  # 工程 SDK 与 ABI 配置 (arm64-v8a)
├── oh-package.json5                     # 工程级依赖 (yaml ^2.8.0)
├── entry/                               # 主应用模块 (UI + Controller + Ability + Widget)
│   └── src/main/
│       ├── module.json5                 # 权限、deep-link、ClashVpnAbility、EntryFormAbility
│       ├── resources/resfile/           # GeoIP.dat / GeoSite.dat / geoip.metadb / ASN.mmdb
│       └── ets/
│           ├── entryability/            # EntryAbility & ClashVpnAbility (VpnExtensionAbility)
│           ├── entryformability/        # EntryFormAbility (桌面卡片生命周期)
│           ├── widget/pages/            # WidgetCard.ets (桌面服务卡片)
│           ├── pages/Index.ets          # 根导航、BottomNavBar / SideRail 与子页路由
│           ├── components/              # DesignComponents.ets & TrafficCurveChart.ets
│           ├── service/                 # FlClashController / SettingsStore / ThemeService / BackupSyncService / WidgetSyncService / BackgroundKeepAlive
│           ├── utils/                   # FormatUtils.ets
│           └── views/                   # 仪表盘 / 代理 / 配置 / 工具及全部 10 个子页面
├── proxy_core/                          # 内核封装 HAR 模块 (NAPI + RPC + 订阅管理)
│   ├── libs/arm64-v8a/libflclash.so     # 预编译 mihomo 核心库 (99.87 MiB)
│   ├── oh-package.json5                 # @devzeng/quickjs ^0.1.0 等依赖
│   └── src/main/
│       ├── cpp/                         # CMakeLists.txt & N-API 桥接模板
│       └── ets/                         # Profile / ProfileRepo / Request / YamlUtils / ScriptExecutor / RPC 服务
└── docs/                                # 跨电脑继续开发全套说明文档
    ├── ENVIRONMENT_AND_SETUP.md         # 环境搭建、SDK、签名与真机调试全指南
    ├── DEVELOPMENT_HISTORY.md           # 跨会话完整开发演进记录
    └── ARCHITECTURE_AND_GOTCHAS.md      # 架构图谱与 HarmonyOS 7 实机避坑手册
```

---

## 跨电脑快速接力步骤

1. 阅读 [docs/ENVIRONMENT_AND_SETUP.md](docs/ENVIRONMENT_AND_SETUP.md) 安装 / 配置 **HarmonyOS Command Line Tools (6.0.1.251+)** 或 **DevEco Studio** 与 **JDK 17**。
2. 还原依赖并编译未签名 Release HAP：
   ```powershell
   ohpm install --all
   hvigorw.bat assembleHap -p product=default -p buildMode=release --no-daemon
   ```
3. 使用 DevEco Studio 或华为签名工具对 `entry/build/default/outputs/default/entry-default-unsigned.hap` 重签后，通过 `hdc install` 安装到真机。
4. 了解所有设计细节与历史踩坑，请直接阅读 [docs/DEVELOPMENT_HISTORY.md](docs/DEVELOPMENT_HISTORY.md) 与 [docs/ARCHITECTURE_AND_GOTCHAS.md](docs/ARCHITECTURE_AND_GOTCHAS.md)。

> 注意：因 GitHub 单文件推送上限为 `100 MiB`，已编译完成的 `FlClash-HarmonyOS-v1.1.0-unsigned.hap`（约 `102.1 MiB`）与完整源码文档打包压缩包会上传到对应仓库的 **GitHub Releases (`v1.1.0`)**。
