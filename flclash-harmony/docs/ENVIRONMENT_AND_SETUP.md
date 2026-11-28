# 环境搭建与编译部署指南 (`ENVIRONMENT_AND_SETUP`)

> 目标：在任意一台新 Windows / macOS 开发机上，从零还原本工程的编译、Lint、签名与真机调试环境。

---

## 一、基础工具链版本要求

| 组件 | 经过验证的版本 | 说明 |
| :--- | :--- | :--- |
| **JDK** | `17.0.21.1+2`（Eclipse Temurin / OpenJDK 17） | `hvigor` 与 `ohpm` 强依赖 JDK 17 |
| **Command Line Tools** | `commandline-tools-windows-x64-6.0.1.251.zip`（或对应版本 DevEco Studio） | 内含 `hvigor 6.21.1`、`ohpm 6.0.1`、`Node v18.20.1`、OpenHarmony & HMS SDK API 21 |
| **Target SDK** | `6.0.1(21)` | 配置于 `build-profile.json5` |
| **Compatible SDK** | `5.0.5(17)` | 必须严守 API 17 兼容边界，勿直接调用仅 `@since 18+/20+` 的 UI API |
| **目标 ABI** | `arm64-v8a` | 对应 `proxy_core/libs/arm64-v8a/libflclash.so` |
| **调试工具** | `hdc`（工具链内置于 `sdk/default/openharmony/toolchains/hdc.exe`） | 真机日志排查与包状态检查 |

---

## 二、环境变量配置（Windows PowerShell 示例）

若使用独立便携命令行工具链（无需修改系统永久环境变量或注册表），在每次构建会话内按实际解压路径注入以下变量即可（若使用 DevEco Studio 打开工程，IDE 会自动管理 SDK / Node / JDK）：

```powershell
$TOOLS_ROOT = "D:\path\to\ohos-cli"   # 替换为你的工具链实际路径
$env:JAVA_HOME = "$TOOLS_ROOT\jdk17\jdk-17.0.21.1+2"
$env:HVIGOR_USER_HOME = "$TOOLS_ROOT\.cache\hvigor"
$env:OHPM_HOME = "$TOOLS_ROOT\command-line-tools\tool\node_modules\@ohos\ohpm"
$env:PATH = "$env:JAVA_HOME\bin;$TOOLS_ROOT\command-line-tools\bin;$TOOLS_ROOT\command-line-tools\tool\node;$env:PATH"
```

---

## 三、第三方依赖与内嵌大文件检查

1. **三方 ohpm 包**：
   - 根目录 `oh-package.json5`：`yaml ^2.8.0`、`@ohos/hypium 1.0.19`、`@ohos/hamock 1.0.0`
   - `proxy_core/oh-package.json5`：`@devzeng/quickjs ^0.1.0`（用于配置脚本沙箱执行）
   - 在工程根目录执行：
     ```powershell
     ohpm install --all
     ```
2. **原生核与 Geo 数据库**（已包含在工程内，无需额外下载）：
   - `proxy_core/libs/arm64-v8a/libflclash.so`（`104,724,480` 字节）
   - `entry/src/main/resources/resfile/`：
     - `ASN.mmdb`（`10,221,974` B）
     - `GeoIP.dat`（`19,704,191` B）
     - `GeoSite.dat`（`4,486,846` B）
     - `geoip.metadb`（`9,305,996` B）

---

## 四、关键构建补丁说明（切勿误删）

### 1. CMake 空格路径规避补丁
位于 `proxy_core/src/main/cpp/CMakeLists.txt`（第 7–10 行）：
```cmake
# Skip hvigor PACKAGE_FIND_FILE include (summary.cmake breaks on workspace spaces; proxy_core links only NDK libs)
# if(DEFINED PACKAGE_FIND_FILE)
#     include(${PACKAGE_FIND_FILE})
# endif()
```
- **原因**：当工程目录或缓存路径中存在空格时，Hvigor 自动生成的 `summary.cmake` 内路径未加引号，会导致 CMake 配置失败。`proxy_core` 原生桥只链接 `libace_napi.z.so` 和 `hilog_ndk.z`，注释该 `include` 后可兼容任意含空格工作区路径。

### 2. `--no-daemon` 构建习惯
命令行执行 `hvigorw` 建议始终带 `--no-daemon` 参数，避免后台常驻 Java/Node 进程占用内存或锁住 `.cxx` / `build/` 目录。

---

## 五、常用编译、检查与真机调试命令

```powershell
# 1. CodeLinter 静态规范与性能检查
codelinter.bat entry/src/main/ets/pages entry/src/main/ets/components entry/src/main/ets/views entry/src/main/ets/service entry/src/main/ets/utils entry/src/main/ets/entryability

# 2. 编译 Release 未签名 HAP
hvigorw.bat assembleHap -p product=default -p buildMode=release --no-daemon

# 默认产物输出位置：
# entry/build/default/outputs/default/entry-default-unsigned.hap
```

### 签名与安装说明
- 上述命令输出的是 **未签名 HAP**（`build-profile.json5` 未写死私人签名证书）。
- 在新电脑上可选择以下任一方式完成签名并安装：
  1. 用 **DevEco Studio** 打开本工程，在 `File → Project Structure → Signing Configs` 登录华为开发者账号一键自动签名后直接 Run 到真机；
  2. 使用配套桌面签名工具（如 HoKit）或华为 `hapsigntool` 对 `entry-default-unsigned.hap` 签名后，执行：
     ```powershell
     hdc install <signed-hap-path>
     ```

### 真机诊断常用命令
```powershell
# 查看已连接设备
hdc list targets

# 过滤应用与 VPN 内核实时日志
hdc shell "hilog -x | grep -iE 'FlClash|ClashVpn|SocketProxy|proxy_core' | tail -n 80"

# 查看已安装应用包版本与更新时间
hdc shell "bm dump -n com.flclash.harmony | grep -E 'versionCode|versionName|updateTime'"
```

---

## 六、CodeLinter 已知说明（有意为之的架构取舍）

当前版本执行 `codelinter.bat` 会输出 `Errors: 0; Suggestions: 0`，以及 11 条 `@performance/avoid-overusing-custom-component-check` 级别 `warn`（涉及 `TrafficCurveChart`、`VpnPulseDot`、`VpnDurationText`、`HeroConnSubText`、`QuickConnCountText`、`DesignComponents`、`ProfileCardItem`、`GroupTabPill` 等独立 `@Component`）。
- **切勿为了消 Warn 而将上述高频状态组件合并回 `@Builder`**：将这些每秒刷新的 `@StorageProp` 拆入独立 `@Component` 子树，可以防止每秒流量/计时跳变触发整个 `DashboardView.build()` 或 `ProxiesView.build()` 整页重绘。
