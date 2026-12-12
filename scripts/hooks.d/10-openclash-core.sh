#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Hook: Pre-bundles the latest MetaCubeX/mihomo (Clash Meta) arm64 core for OpenClash.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib/common.sh
source "${SCRIPT_DIR}/../lib/common.sh"

parse_common_args "$@"
load_settings
parse_plugins

if ! is_plugin_enabled "luci-app-openclash"; then
    log_info "luci-app-openclash is not enabled; skipping Mihomo core download."
    exit 0
fi

[[ -d "$WRT_DIR" ]] || die "WRT directory not found: ${WRT_DIR}"

MIHOMO_ARCH="${MIHOMO_ARCH:-arm64}"
FALLBACK_TAG="v1.19.2"

log_info "Fetching latest MetaCubeX/mihomo release tag (arch=${MIHOMO_ARCH})..."
tag=""
if api_resp="$(gh_api "https://api.github.com/repos/MetaCubeX/mihomo/releases/latest" 2>/dev/null)"; then
    tag="$(printf '%s' "$api_resp" | jq -r '.tag_name // empty' 2>/dev/null || true)"
fi

if [[ -z "$tag" || "$tag" == "null" ]]; then
    log_warn "Failed to query latest Mihomo release from GitHub API; falling back to ${FALLBACK_TAG}."
    tag="$FALLBACK_TAG"
else
    log_info "Latest Mihomo release tag: ${tag}"
fi

download_url="https://github.com/MetaCubeX/mihomo/releases/download/${tag}/mihomo-linux-${MIHOMO_ARCH}-${tag}.gz"
tmp_gz="$(mktemp)"
cleanup() {
    rm -f -- "$tmp_gz"
}
trap cleanup EXIT

log_info "Downloading Mihomo core: ${download_url}"
curl_fetch -m 300 -o "$tmp_gz" "$download_url" || die "Failed to download Mihomo core from ${download_url}"

log_info "Verifying gzip archive integrity..."
gzip -t "$tmp_gz" || die "Downloaded Mihomo archive is corrupted (gzip -t failed)"

core_dir="${WRT_DIR}/files/etc/openclash/core"
core_dest="${core_dir}/clash_meta"
mkdir -p "$core_dir"

gzip -dc "$tmp_gz" > "$core_dest"
chmod 0755 "$core_dest"

[[ -s "$core_dest" ]] || die "Extracted Mihomo core is empty: ${core_dest}"

core_size="$(du -h "$core_dest" | awk '{print $1}')"
log_info "Installed OpenClash Mihomo core (${tag}, ${core_size}) -> files/etc/openclash/core/clash_meta"
