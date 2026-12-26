# DeepSeek Harness 桌面版打包说明

本目录提供桌面版（macOS）打包脚本与配置模板：

- `tools/build_desktop.sh`：统一打包入口
- `tools/desktop-config/`：test / production / 签名配置模板与本地配置

## 1. 打包模式

| 模式 | 用途 | 是否需要发布配置 | 产物 |
| --- | --- | --- | --- |
| `local` | 本地编译、安装包验证 | 不需要 | 未签名 DMG / `.app` |
| `test` | 预发布签名打包 | 需要 test 预设与签名配置 | 签名产物（默认跳过公证） |
| `production` | 正式发布签名打包 | 需要 production 预设与签名配置 | 签名产物（默认跳过公证） |

命令格式：

```sh
tools/build_desktop.sh <local|test|production|release> [arm64|x64] [选项...]
```

说明：

- 架构可省略，默认按当前机器自动判断（Apple Silicon 为 `arm64`，Intel 为 `x64`）。
- `release` 是兼容写法，需要紧跟部署名：
  - `tools/build_desktop.sh release test arm64`
  - `tools/build_desktop.sh release production arm64`
- 可用选项：
  - `--check`：只校验配置和工具链，不实际构建
  - `--dir`：只生成解包应用 `.app`
  - `--build-version <v>`：指定构建版本
  - `--notarize`：`test` / `production` 模式启用 Apple 公证（默认跳过）
  - `--skip-notarization`：显式跳过公证（`test` / `production` 默认行为）

## 2. 本地未签名打包

本地模式不需要 `.env.macos`、证书、Apple 账号或更新服务配置：

```sh
# 只校验环境
tools/build_desktop.sh local arm64 --check

# 生成未签名 DMG
tools/build_desktop.sh local arm64

# 只生成解包 app
tools/build_desktop.sh local arm64 --dir
```

未签名产物输出目录：

```text
apps/desktop/.desktop-build/targets/mac-arm64/unsigned-artifacts/
```

## 3. 发布配置位置

实际生效的配置位于：

```text
tools/desktop-config/
├── presets/
│   ├── test.env              # test 环境实际配置（Git 忽略）
│   ├── test.env.example      # test 模板（纳入版本）
│   ├── production.env        # production 环境实际配置（Git 忽略）
│   └── production.env.example
└── secrets/
    ├── macos-signing.env              # 签名实际配置（Git 忽略，权限 600）
    └── macos-signing.env.example      # 签名模板
```

首次运行 `test` / `production` 时，脚本会自动从 `.example` 复制生成缺失的本地文件。之后只需修改本地文件中对应键的值即可。

重要规则：

- 发布配置只从上述文件读取，**shell 中的 `DSH_DESKTOP_*` 环境变量不会生效**。
- 相对证书路径以 `secrets/macos-signing.env` 所在目录为基准解析。
- 密码包含 `#` 或空格时，需要用引号包住。

## 4. test 预发布配置

文件：`tools/desktop-config/presets/test.env`

需要修改的字段：

```ini
DSH_DESKTOP_APP_ID=com.deepseek.dsh
DSH_DESKTOP_AUTO_UPDATE_ENV=test

# 真实 HTTPS origin，不能带路径、查询参数、fragment 或账号密码
DSH_DESKTOP_MANDATORY_UPDATE_TEST_ORIGIN=https://policy-test.example.com

# test 必须包含非空 allowedAuthOrigins
DSH_DESKTOP_MANDATORY_UPDATE_CONFIG='{"allowedAuthOrigins":["https://login.example.com"]}'

# 测试下载/更新源站，纯 HTTPS origin
DOWNLOAD_TEST_ORIGIN=https://download-test.example.com

# 必须是 32 位小写十六进制
DOWNLOAD_TEST_RELEASE_ID=0123456789abcdef0123456789abcdef
```

可选配置：

```ini
DSH_DESKTOP_MACOS_PACK_CONCURRENCY=4
DSH_DESKTOP_MACOS_ZIP_COMPRESSION_LEVEL=3
DSH_DESKTOP_MACOS_DOWNLOAD_PROXY=
DSH_DESKTOP_MACOS_NOTARIZATION_PROXY=
# DSH_DESKTOP_NPM_REGISTRY=https://registry.npmmirror.com
```

## 5. production 正式发布配置

文件：`tools/desktop-config/presets/production.env`

需要修改的字段：

```ini
DSH_DESKTOP_APP_ID=com.deepseek.dsh
DSH_DESKTOP_AUTO_UPDATE_ENV=production

# 生产强制更新策略源站，纯 HTTPS origin
DSH_DESKTOP_MANDATORY_UPDATE_PROD_ORIGIN=https://policy.example.com
```

注意事项：

- production 下载源固定为 `https://download.deepseek.com`，不需要配置 `DOWNLOAD_PROD_ORIGIN` 或 release ID。
- production **不能**配置 `allowedAuthOrigins`。
- `DSH_DESKTOP_MANDATORY_UPDATE_CONFIG` 可省略；省略时允许页面默认等于策略源站。
- 如需配置允许页面，只使用 `allowedPageOrigins`：

```ini
DSH_DESKTOP_MANDATORY_UPDATE_CONFIG='{"allowedPageOrigins":["https://www.example.com"]}'
```

## 6. macOS 签名配置

文件：`tools/desktop-config/secrets/macos-signing.env`

需要修改的字段：

```ini
# 不带 "Developer ID Application:" 前缀
DSH_DESKTOP_MACOS_SIGNING_IDENTITY=Example Company (TEAMID1234)

# 10 位大写字母或数字
DSH_DESKTOP_MACOS_TEAM_ID=TEAMID1234

# 本地可读的 .p12 路径（包含 Developer ID Application 证书及私钥）
CSC_LINK=/absolute/path/to/developer-id.p12

# p12 导出密码；未加密可显式留空
CSC_KEY_PASSWORD=
```

默认跳过公证，因此不需要 Apple 公证凭据。跳过公证的产物仅用于内部调试，不能用于分发或更新发布。

需要正式公证时，在脚本中加 `--notarize`，并从以下三套方案中选择一套取消注释、填写完整：

```ini
# 方案一：App Store Connect API Key
APPLE_API_KEY=/absolute/path/to/AuthKey_XXXXXXXXXX.p8
APPLE_API_KEY_ID=XXXXXXXXXX
APPLE_API_ISSUER=00000000-0000-0000-0000-000000000000

# 方案二：Apple ID + App 专用密码
APPLE_ID=developer@example.com
APPLE_APP_SPECIFIC_PASSWORD=xxxx-xxxx-xxxx-xxxx
APPLE_TEAM_ID=TEAMID1234

# 方案三：钥匙串 notarytool profile
APPLE_KEYCHAIN_PROFILE=notary-profile
APPLE_KEYCHAIN=/absolute/path/to/login.keychain-db
```

## 7. 执行与排查

预检查：

```sh
tools/build_desktop.sh local arm64 --check
tools/build_desktop.sh test arm64 --check
tools/build_desktop.sh production arm64 --check
```

正式构建：

```sh
tools/build_desktop.sh test arm64
tools/build_desktop.sh production arm64
```

失败时脚本会输出检查提示。打包日志位于：

```text
apps/desktop/.desktop-build/packaging-runs/<最新运行目录>/
```

重点查看：

- `events.jsonl`：各阶段耗时与错误
- `stderr.log` / `stdout.log`：子进程输出
- `result.json`：最终结果（存在该文件才表示完成状态已确认）

常见错误：

- `DSH_DESKTOP_MANDATORY_UPDATE_TEST_ORIGIN requires an HTTPS origin`
  - 实际原因是 `.env` / preset 中该字段为空或未填写；shell 设置不会生效。
- `CSC_LINK must identify a readable local file`
  - 把 `CSC_LINK` 改成真实存在的 `.p12` 绝对路径或相对 `secrets/` 的路径。
- `DOWNLOAD_TEST_RELEASE_ID must contain 32 lowercase hexadecimal characters`
  - 确保是 32 位小写十六进制字符串。
- 证书身份错误或签名失败
  - 检查 `DSH_DESKTOP_MACOS_SIGNING_IDENTITY` 是否带上了多余前缀，以及 `DSH_DESKTOP_MACOS_TEAM_ID` 是否与证书一致。

更多官方说明：

- `apps/desktop/packaging/README.zh.md`
- `apps/desktop/README.zh.md`
