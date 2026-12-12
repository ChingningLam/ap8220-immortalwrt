#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Hook: Patches Aurora default.template so LuCI "Reset Defaults" preserves AURORA_NAV_LAYOUT.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib/common.sh
source "${SCRIPT_DIR}/../lib/common.sh"

parse_common_args "$@"
load_settings
parse_plugins

if ! is_plugin_enabled "luci-theme-aurora" && ! is_plugin_enabled "luci-app-aurora-config"; then
    log_info "Aurora theme/config is not enabled; skipping template patch."
    exit 0
fi

[[ -d "$WRT_DIR" ]] || die "WRT directory not found: ${WRT_DIR}"

case "$AURORA_NAV_LAYOUT" in
    dropdown|mega-menu|sidebar) ;;
    *) die "Invalid AURORA_NAV_LAYOUT '${AURORA_NAV_LAYOUT}' (expected: dropdown | mega-menu | sidebar)" ;;
esac

search_roots=()
for candidate in \
    "${WRT_DIR}/package/custom/luci-app-aurora-config" \
    "${WRT_DIR}/package/custom/luci-theme-aurora" \
    "${WRT_DIR}/feeds/luci/applications/luci-app-aurora-config" \
    "${WRT_DIR}/feeds/luci/themes/luci-theme-aurora"
do
    if [[ -d "$candidate" ]]; then
        search_roots+=("$candidate")
    fi
done

if [[ "${#search_roots[@]}" -eq 0 ]]; then
    log_warn "No Aurora package directories found under ${WRT_DIR}; skipping default.template patch."
    exit 0
fi

patched_count=0
while IFS= read -r -d '' tpl; do
    if grep -Eq "option[[:space:]]+nav_type[[:space:]]+'[^']*'" "$tpl"; then
        awk -v sq="'" -v layout="$AURORA_NAV_LAYOUT" '
            {
                if ($0 ~ ("option[ \t]+nav_type[ \t]+" sq "[^" sq "]*" sq)) {
                    sub("nav_type[ \t]+" sq "[^" sq "]*" sq, "nav_type " sq layout sq)
                }
                print
            }
        ' "$tpl" > "${tpl}.tmp"
        mv -- "${tpl}.tmp" "$tpl"
        log_info "Updated nav_type -> '${AURORA_NAV_LAYOUT}' in ${tpl#"${WRT_DIR}"/}"
        patched_count=$((patched_count + 1))
    else
        log_warn "Found ${tpl#"${WRT_DIR}"/} but no 'option nav_type' line matched (upstream format may have changed)."
    fi
done < <(find "${search_roots[@]}" -type f -name 'default.template' -print0)

if [[ "$patched_count" -eq 0 ]]; then
    log_warn "No Aurora default.template file was patched; 99-custom-defaults will still enforce nav_type='${AURORA_NAV_LAYOUT}' on first boot."
fi
