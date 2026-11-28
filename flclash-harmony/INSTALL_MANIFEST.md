# FlClash HarmonyOS 便携式工具链与构建清单

## 1. 交付产物（请保留）
- 工程源码：`d:\antigravity work\flclash-harmony\`
- 未签名 Release 安装包：`d:\antigravity work\flclash-harmony\dist\FlClash-HarmonyOS-v1.1.0-unsigned.hap`
  - 包名：`com.flclash.harmony`
  - 版本：`v1.1.0`（`versionCode: 1000002`）
  - 体积：`107,074,637` 字节
  - SHA256：`8EF2D79ADEBEC93C13ECA5F824130151F6106B47256CA21B0611078A8D335434`
  - 目标 SDK：`6.0.1(21)` / 最低兼容：`5.0.5(17)`（兼容 HarmonyOS 7）

## 2. 临时安装的便携工具与目录（构建用，可随时一键删除）
- `d:\antigravity work\tools\ohos-cli\command-line-tools\`
  - 来源：`commandline-tools-windows-x64-6.0.1.251.zip`（含 `ohpm 6.0.1`、`hvigor 6.21.1`、`Node v18.20.1`、OpenHarmony & HMS SDK API 21）
  - 压缩包 `cli.zip` 已在解压后删除
- `d:\antigravity work\tools\ohos-cli\jdk17\jdk-17.0.21.1+2\`
  - 来源：Eclipse Temurin 便携版 JDK 17.0.21.1+2（压缩包已在解压后删除）
- `d:\antigravity work\tools\ohos-cli\.cache\hvigor\`
  - 通过 `HVIGOR_USER_HOME` 重定向至工作区内的 Hvigor / pnpm 缓存
- `d:\antigravity work\scratch\flclash-ohos-eval\`
  - 参考开源仓库浅克隆（`FlClash`、`ClashBox`、`ClashMate`）

## 3. 用户目录缓存（由 `ohpm` 自动生成）
- `%USERPROFILE%\.ohpm\`（存在）
- `%USERPROFILE%\.hvigor\` 与 `%LOCALAPPDATA%\hvigor\`：已核查，均未生成

## 4. 系统环境影响
- 零全局安装程序、零注册表改动、零系统 `PATH` 永久修改（所有环境变量仅在构建命令会话内临时注入）。
- 测试完成后运行 `powershell -ExecutionPolicy Bypass -File "d:\antigravity work\flclash-harmony\cleanup_tools.ps1"` 即可清理第 2、3 项全部临时工具与缓存。
