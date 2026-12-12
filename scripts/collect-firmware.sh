#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Collects ONLY Aliyun AP8220 factory/sysupgrade firmware images and writes Chinese release notes.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

OUT_DIR=""
NOTES_FILE=""

usage() {
    cat <<'EOF'
Usage: collect-firmware.sh [--repo-root DIR] [--wrt-dir DIR] --out-dir DIR [--notes-file FILE]
EOF
}

parse_common_args "$@"
if [[ "${#REMAINING_ARGS[@]}" -gt 0 ]]; then
    idx=0
    while [[ "$idx" -lt "${#REMAINING_ARGS[@]}" ]]; do
        arg="${REMAINING_ARGS[$idx]}"
        case "$arg" in
            --out-dir)
                idx=$((idx + 1))
                [[ "$idx" -lt "${#REMAINING_ARGS[@]}" ]] || die "--out-dir requires a directory argument"
                OUT_DIR="${REMAINING_ARGS[$idx]}"
                ;;
            --out-dir=*)
                OUT_DIR="${arg#*=}"
                ;;
            --notes-file)
                idx=$((idx + 1))
                [[ "$idx" -lt "${#REMAINING_ARGS[@]}" ]] || die "--notes-file requires a file path"
                NOTES_FILE="${REMAINING_ARGS[$idx]}"
                ;;
            --notes-file=*)
                NOTES_FILE="${arg#*=}"
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                die "Unknown argument: ${arg}"
                ;;
        esac
        idx=$((idx + 1))
    done
fi

[[ -n "$OUT_DIR" ]] || die "--out-dir is required"

load_settings
parse_plugins

TARGETS_DIR="${WRT_DIR}/bin/targets"
[[ -d "$TARGETS_DIR" ]] || die "Targets output directory not found: ${TARGETS_DIR}"

mkdir -p "$OUT_DIR"
rm -f -- "${OUT_DIR}"/*

build_date="$(TZ='Asia/Shanghai' date '+%Y%m%d')"
build_time="$(TZ='Asia/Shanghai' date '+%Y-%m-%d %H:%M:%S CST')"

collected_files=()
factory_file=""
sysupgrade_file=""

while IFS= read -r -d '' file; do
    base="$(basename "$file")"
    base_lc="$(printf '%s' "$base" | tr '[:upper:]' '[:lower:]')"

    # Must match aliyun_ap8220
    [[ "$base_lc" == *aliyun_ap8220* ]] || continue

    # Strictly exclude non-firmware build artifacts
    case "$base_lc" in
        *.manifest|*.config|*.itb|*kernel*|*rootfs*|*sha256sums*|*.buildinfo|*.json|*.ipk|*.apk)
            continue
            ;;
    esac

    kind=""
    ext=""
    case "$base_lc" in
        *factory*.ubi)
            kind="factory"
            ext="ubi"
            ;;
        *factory*.bin)
            kind="factory"
            ext="bin"
            ;;
        *sysupgrade*.bin)
            kind="sysupgrade"
            ext="bin"
            ;;
        *sysupgrade*.ubi)
            kind="sysupgrade"
            ext="ubi"
            ;;
        *)
            continue
            ;;
    esac

    if [[ "$kind" == "factory" ]]; then
        [[ -z "$factory_file" ]] || continue
        dest_name="ImmortalWrt-AP8220-NSS-${build_date}-${kind}.${ext}"
        cp -f -- "$file" "${OUT_DIR}/${dest_name}"
        factory_file="$dest_name"
    else
        [[ -z "$sysupgrade_file" ]] || continue
        dest_name="ImmortalWrt-AP8220-NSS-${build_date}-${kind}.${ext}"
        cp -f -- "$file" "${OUT_DIR}/${dest_name}"
        sysupgrade_file="$dest_name"
    fi

    log_info "Collected firmware: ${base} -> ${dest_name}"
done < <(find "$TARGETS_DIR" -type f -print0)

# Deterministic order: factory before sysupgrade
[[ -n "$factory_file" ]] && collected_files+=("$factory_file")
[[ -n "$sysupgrade_file" ]] && collected_files+=("$sysupgrade_file")

if [[ "${#collected_files[@]}" -eq 0 ]]; then
    die "No Aliyun AP8220 factory/sysupgrade firmware files found under ${TARGETS_DIR}"
fi

log_info "Collected ${#collected_files[@]} firmware file(s) into ${OUT_DIR}."

if [[ -n "$NOTES_FILE" ]]; then
    notes_dir="$(dirname "$NOTES_FILE")"
    mkdir -p "$notes_dir"

    # Extract kernel version safely from first matching manifest
    kernel_ver="unknown"
    first_manifest="$(find "$TARGETS_DIR" -type f -name '*.manifest' | sort | head -n 1 || true)"
    if [[ -n "$first_manifest" && -f "$first_manifest" ]]; then
        extracted_kver="$(awk '/^kernel - /{print $3; exit}' "$first_manifest" | sed 's/[-~].*//' || true)"
        if [[ -n "$extracted_kver" ]]; then
            kernel_ver="$extracted_kver"
        fi
    fi

    # Extract upstream & repo git SHAs safely
    upstream_sha="${WRT_HASH:-unknown}"
    if [[ "$upstream_sha" == "unknown" && -d "${WRT_DIR}/.git" ]]; then
        upstream_sha="$(git -C "$WRT_DIR" rev-parse --short HEAD 2>/dev/null || printf 'unknown')"
    fi

    repo_sha="${GITHUB_SHA:-unknown}"
    if [[ "$repo_sha" == "unknown" && -d "${REPO_ROOT}/.git" ]]; then
        repo_sha="$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || printf 'unknown')"
    fi
    repo_short_sha="${repo_sha:0:7}"

    root_pw_note="默认留空（无密码）"
    if [[ -n "${ROOT_PASSWORD:-}" ]]; then
        root_pw_note="\`${ROOT_PASSWORD}\`"
    fi

    wifi_2g_pw_note="默认开放，无密码"
    if [[ -n "${WIFI_2G_PASSWORD:-}" ]]; then
        wifi_2g_pw_note="密码：\`${WIFI_2G_PASSWORD}\`"
    fi

    wifi_5g_pw_note="默认开放，无密码"
    if [[ -n "${WIFI_5G_PASSWORD:-}" ]]; then
        wifi_5g_pw_note="密码：\`${WIFI_5G_PASSWORD}\`"
    fi

    # Collect enabled LuCI/core plugin names for notes
    plugin_list=""
    while IFS= read -r pkg; do
        [[ -n "$pkg" ]] || continue
        if [[ -z "$plugin_list" ]]; then
            plugin_list="\`${pkg}\`"
        else
            plugin_list="${plugin_list}, \`${pkg}\`"
        fi
    done < <(list_enabled_plugins)

    {
        cat <<EOF
## Aliyun AP8220 ImmortalWrt SNAPSHOT (Qualcomm NSS)

### 刷机说明
- **\`*-factory.ubi\`**：用于 **U-Boot** 首次刷入或救砖。
- **\`*-sysupgrade.bin\`**：用于 **LuCI Web 界面升级** 或从过渡固件升级。

### 固件信息
- **目标设备**：Aliyun AP8220 (\`qualcommax/ipq807x\`, IPQ8071 2G RAM + 512MB Flash, Qualcomm NSS)
- **源码仓库**：\`${WRT_REPO}\` (\`${WRT_BRANCH}\` @ \`${upstream_sha}\`)
- **内核版本**：\`${kernel_ver}\`
- **构建时间**：\`${build_time}\`
- **配置版本**：\`${repo_short_sha}\`

### 默认配置
- **管理地址**：\`http://${LAN_IP}\`（主机名：\`${HOSTNAME}\`）
- **登录密码**：${root_pw_note}
- **默认主题**：\`${LUCI_THEME}\`（导航布局：\`${AURORA_NAV_LAYOUT}\`）
- **2.4G Wi-Fi**：\`${WIFI_2G_SSID:-未设置}\`（${wifi_2g_pw_note}）
- **5G Wi-Fi**：\`${WIFI_5G_SSID:-未设置}\`（${wifi_5g_pw_note}）

### 内置插件
${plugin_list:-无}

### 发布文件
EOF
        for f in "${collected_files[@]}"; do
            printf -- '- `%s`\n' "$f"
        done
    } > "$NOTES_FILE"

    log_info "Release notes written to ${NOTES_FILE}."
fi
