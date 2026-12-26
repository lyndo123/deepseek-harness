#!/usr/bin/env bash
# 桌面版打包入口：local 本地未签名 / test 预发布 / production 正式发布
# 用法: tools/build_desktop.sh <local|test|production|release> [...] [arm64|x64] [选项...]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_DIR="$ROOT/tools/desktop-config"

usage() {
  cat <<'EOF'
用法: tools/build_desktop.sh <local|test|production|release> [arm64|x64] [选项...]

模式:
  local        本地编译/打包（未签名，不需要发布配置、证书或 Apple 公证）
  test         预发布签名打包（使用桌面预设 test，默认 --skip-notarization）
  production   正式发布签名打包（使用桌面预设 production，默认 --skip-notarization）
  release      同 test/production，需要紧跟部署名，例如 release test 或 release production

架构:
  arm64        Apple Silicon（默认，按当前机器自动判断）
  x64          Intel / Rosetta

额外选项（透传给 apps/desktop/scripts/package-target.ts）:
  --dir                仅生成解包应用（.app）
  --check              只校验配置和工具链，不实际构建
  --build-version <v>  指定构建版本
  --notarize           test/production 模式启用 Apple 公证（默认跳过公证）
  --skip-notarization  显式跳过公证（test/production 默认行为）

配置文件:
  模板：tools/desktop-config/presets/<test|production>.env.example
        tools/desktop-config/secrets/macos-signing.env.example
  本地：tools/desktop-config/presets/<test|production>.env
        tools/desktop-config/secrets/macos-signing.env
  首次运行会自动从模板生成缺失的本地文件，请按注释修改等号右侧的值。

示例:
  tools/build_desktop.sh local
  tools/build_desktop.sh local arm64 --dir
  tools/build_desktop.sh local arm64 --check
  tools/build_desktop.sh test arm64 --check
  tools/build_desktop.sh test arm64
  tools/build_desktop.sh production arm64 --check
  tools/build_desktop.sh production arm64
EOF
}

ensure_local_config() {
  local deployment="$1"
  local preset="$CONFIG_DIR/presets/${deployment}.env"
  local preset_example="$CONFIG_DIR/presets/${deployment}.env.example"
  local secrets="$CONFIG_DIR/secrets/macos-signing.env"
  local secrets_example="$CONFIG_DIR/secrets/macos-signing.env.example"
  if [[ ! -f "$preset" ]]; then
    cp "$preset_example" "$preset"
    chmod 600 "$preset"
    echo "已从模板生成: $preset（请修改等号右侧的值）"
  fi
  if [[ ! -f "$secrets" ]]; then
    cp "$secrets_example" "$secrets"
    chmod 600 "$secrets"
    echo "已从模板生成: $secrets（请修改等号右侧的值）"
  fi
}

print_release_hints() {
  local deployment="$1"
  local arch="$2"
  echo >&2
  echo "=========================================================================" >&2
  echo "${deployment} 模式打包失败：请检查以下配置" >&2
  echo "=========================================================================" >&2
  echo "1. 发布配置只从文件读取，shell 中的 DSH_DESKTOP_* 环境变量不会生效：" >&2
  echo "   预设配置: $CONFIG_DIR/presets/${deployment}.env" >&2
  echo "   签名配置: $CONFIG_DIR/secrets/macos-signing.env" >&2
  echo "   模板文件: $CONFIG_DIR/presets/${deployment}.env.example" >&2
  echo "             $CONFIG_DIR/secrets/macos-signing.env.example" >&2
  echo >&2
  echo "2. 需要修改的字段：" >&2
  if [[ "$deployment" == "test" ]]; then
    cat >&2 <<'EOF'
   - DSH_DESKTOP_APP_ID
   - DSH_DESKTOP_AUTO_UPDATE_ENV=test
   - DSH_DESKTOP_MANDATORY_UPDATE_TEST_ORIGIN：真实 HTTPS origin，无路径/参数/凭据
   - DSH_DESKTOP_MANDATORY_UPDATE_CONFIG：test 必须包含非空 allowedAuthOrigins
   - DOWNLOAD_TEST_ORIGIN：HTTPS origin
   - DOWNLOAD_TEST_RELEASE_ID：32 位小写十六进制
EOF
  else
    cat >&2 <<'EOF'
   - DSH_DESKTOP_APP_ID
   - DSH_DESKTOP_AUTO_UPDATE_ENV=production
   - DSH_DESKTOP_MANDATORY_UPDATE_PROD_ORIGIN：真实 HTTPS origin，无路径/参数/凭据
   - production 不能配置 allowedAuthOrigins；DSH_DESKTOP_MANDATORY_UPDATE_CONFIG 可省略
EOF
  fi
  cat >&2 <<'EOF'
   公共签名配置（secrets/macos-signing.env）：
   - DSH_DESKTOP_MACOS_SIGNING_IDENTITY：不带 "Developer ID Application:" 前缀
   - DSH_DESKTOP_MACOS_TEAM_ID：10 位大写字母或数字
   - CSC_LINK：可读的本地 .p12 文件路径
   - CSC_KEY_PASSWORD：p12 导出密码（未加密可显式留空）
   - 默认使用 --skip-notarization，不需要 Apple 公证凭据；
     若要正式公证，填写一套 APPLE_* 凭据并加 --notarize
EOF
  echo >&2
  echo "3. 先单独校验配置与工具链（不构建）：" >&2
  echo "   tools/build_desktop.sh ${deployment} ${arch} --check" >&2
  echo >&2
  echo "4. 查看失败日志：" >&2
  echo "   apps/desktop/.desktop-build/packaging-runs/<最新目录>/" >&2
  echo "   重点看 events.jsonl、stderr.log、stdout.log" >&2
  echo >&2
  echo "5. 如果只需要本地编译或本地安装包：" >&2
  echo "   tools/build_desktop.sh local ${arch}" >&2
  echo "详细说明见 apps/desktop/packaging/README.zh.md 与 apps/desktop/README.zh.md。" >&2
  echo "=========================================================================" >&2
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

MODE="${1:-local}"
if [[ "$MODE" != "local" && "$MODE" != "test" && "$MODE" != "production" && "$MODE" != "release" ]]; then
  echo "错误: 模式必须是 local、test、production 或 release，收到: $MODE" >&2
  usage >&2
  exit 2
fi
shift || true

DEPLOYMENT=""
if [[ "$MODE" == "release" ]]; then
  if [[ $# -eq 0 || ( "$1" != "test" && "$1" != "production" ) ]]; then
    echo "错误: release 模式后面必须跟 test 或 production" >&2
    usage >&2
    exit 2
  fi
  DEPLOYMENT="$1"
  shift
elif [[ "$MODE" == "test" || "$MODE" == "production" ]]; then
  DEPLOYMENT="$MODE"
fi

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "错误: 桌面版打包仅支持在 macOS 宿主上运行。" >&2
  exit 1
fi

ARCH=""
if [[ $# -gt 0 && ( "$1" == "arm64" || "$1" == "x64" ) ]]; then
  ARCH="$1"
  shift
fi
if [[ -z "$ARCH" ]]; then
  case "$(uname -m)" in
    arm64|aarch64) ARCH="arm64" ;;
    x86_64|amd64) ARCH="x64" ;;
    *)
      echo "错误: 无法识别当前 CPU 架构: $(uname -m)，请显式指定 arm64 或 x64。" >&2
      exit 1
      ;;
  esac
fi

EXTRA=()
SKIP_NOTARIZATION=1
for arg in "$@"; do
  case "$arg" in
    --notarize)
      SKIP_NOTARIZATION=0
      ;;
    --skip-notarization)
      SKIP_NOTARIZATION=1
      ;;
    *)
      EXTRA+=("$arg")
      ;;
  esac
done

cd "$ROOT"

if [[ "$MODE" == "local" ]]; then
  SCRIPT="package:desktop:mac:${ARCH}:unsigned"
  echo "==> 本地未签名打包: $SCRIPT ${EXTRA[*]:-}"
  exec pnpm run "$SCRIPT" ${EXTRA[@]+"${EXTRA[@]}"}
fi

ensure_local_config "$DEPLOYMENT"
if [[ "$SKIP_NOTARIZATION" -eq 1 ]]; then
  EXTRA+=(--skip-notarization)
  echo "提示: 当前跳过 Apple 公证（--skip-notarization），产物仅用于内部调试，不能用于分发或更新发布；加 --notarize 可启用公证。"
fi

SCRIPT="package:desktop:mac:${ARCH}"
echo "==> ${DEPLOYMENT} 签名打包: $SCRIPT ${EXTRA[*]:-}"
echo "==> 预设目录: $CONFIG_DIR (DSH_PACKAGING_PRESET=$DEPLOYMENT)"
set +e
DSH_PACKAGING_CONFIG_DIR="$CONFIG_DIR" DSH_PACKAGING_PRESET="$DEPLOYMENT" \
  pnpm run "$SCRIPT" ${EXTRA[@]+"${EXTRA[@]}"}
STATUS=$?
set -e
if [[ $STATUS -ne 0 ]]; then
  print_release_hints "$DEPLOYMENT" "$ARCH"
  exit "$STATUS"
fi
