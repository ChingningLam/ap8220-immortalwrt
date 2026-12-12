#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Syncs only actively enabled third-party packages defined in packages.tsv.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

SKIP_FEEDS_INSTALL=0

usage() {
    cat <<'EOF'
Usage: sync-packages.sh [--repo-root DIR] [--wrt-dir DIR] [--skip-feeds-install]
EOF
}

parse_common_args "$@"
if [[ "${#REMAINING_ARGS[@]}" -gt 0 ]]; then
    for arg in "${REMAINING_ARGS[@]}"; do
        case "$arg" in
            --skip-feeds-install)
                SKIP_FEEDS_INSTALL=1
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                die "Unknown argument: ${arg}"
                ;;
        esac
    done
fi

load_settings
parse_plugins

PACKAGES_TSV="${REPO_ROOT}/packages.tsv"
[[ -f "$PACKAGES_TSV" ]] || die "Package catalog not found: ${PACKAGES_TSV}"
[[ -d "$WRT_DIR" ]] || die "WRT directory not found: ${WRT_DIR}"

CUSTOM_DIR="${WRT_DIR}/package/custom"
mkdir -p "$CUSTOM_DIR"

TMP_ROOT="$(mktemp -d)"
cleanup() {
    rm -rf -- "$TMP_ROOT"
}
trap cleanup EXIT

remove_feed_replace_paths() {
    local replace_paths="$1"
    [[ -n "$replace_paths" && "$replace_paths" != "-" ]] || return 0

    local feeds_dir="${WRT_DIR}/feeds"
    [[ -d "$feeds_dir" ]] || return 0

    local feeds_real
    feeds_real="$(cd "$feeds_dir" && pwd)"

    local -a rel_paths=()
    IFS=',' read -r -a rel_paths <<< "$replace_paths"

    local raw_rel rel target target_parent target_real
    for raw_rel in "${rel_paths[@]}"; do
        rel="$(trim_ws "$raw_rel")"
        [[ -n "$rel" && "$rel" != "-" ]] || continue

        # Strict path validation: reject absolute paths, parent traversal, and globs
        if [[ "$rel" == /* || "$rel" == *..* || "$rel" == *'*'* || "$rel" == *'?'* || "$rel" == *'['* ]]; then
            die "Unsafe replace_path '${rel}' in packages.tsv"
        fi

        target="${feeds_real}/${rel}"
        if [[ -e "$target" || -L "$target" ]]; then
            target_parent="$(cd "$(dirname "$target")" && pwd)"
            target_real="${target_parent}/$(basename "$target")"
            if [[ "$target_real" != "${feeds_real}/"* ]]; then
                die "Refusing to delete path outside feeds/: ${target_real}"
            fi
            log_info "Removing conflicting feed package: feeds/${rel}"
            rm -rf -- "$target_real"
        fi
    done
}

resolve_repo_url() {
    local repo="$1"
    if [[ "$repo" == http://* || "$repo" == https://* || "$repo" == git@* ]]; then
        printf '%s' "$repo"
    else
        printf 'https://github.com/%s.git' "$repo"
    fi
}

sync_package_row() {
    local pkg_name="$1"
    local repo="$2"
    local branch="$3"
    local mode="$4"
    local subdir="$5"
    local replace_paths="$6"

    log_info "Syncing custom package '${pkg_name}' (${repo}@${branch}, mode=${mode})"

    remove_feed_replace_paths "$replace_paths"

    local clone_url tmp_clone
    clone_url="$(resolve_repo_url "$repo")"
    tmp_clone="$(mktemp -d "${TMP_ROOT}/${pkg_name}.XXXXXX")"

    git clone --depth=1 --single-branch --branch "$branch" "$clone_url" "$tmp_clone"

    case "$mode" in
        clone)
            local dest="${CUSTOM_DIR}/${pkg_name}"
            rm -rf -- "$dest"
            mv -- "$tmp_clone" "$dest"
            log_info "Installed '${pkg_name}' -> package/custom/${pkg_name}"
            ;;
        subdir)
            [[ -n "$subdir" && "$subdir" != "-" ]] || die "mode=subdir requires non-empty subdir for '${pkg_name}'"
            local -a subdirs=()
            read -r -a subdirs <<< "$subdir"
            local sd src dest_name dest
            for sd in "${subdirs[@]}"; do
                if [[ "$sd" == /* || "$sd" == *..* ]]; then
                    die "Unsafe subdir '${sd}' for package '${pkg_name}'"
                fi
                src="${tmp_clone}/${sd}"
                [[ -d "$src" ]] || die "Expected subdir '${sd}' not found in ${repo}@${branch}"
                dest_name="$(basename "$sd")"
                dest="${CUSTOM_DIR}/${dest_name}"
                rm -rf -- "$dest"
                mv -- "$src" "$dest"
                log_info "Extracted '${sd}' -> package/custom/${dest_name}"
            done
            rm -rf -- "$tmp_clone"
            ;;
        *)
            die "Unsupported mode '${mode}' for package '${pkg_name}' in packages.tsv"
            ;;
    esac
}

synced_count=0
line_no=0
while IFS=$'\t' read -r pkg_name repo branch mode subdir replace_paths || [[ -n "${pkg_name:-}" ]]; do
    line_no=$((line_no + 1))
    pkg_name="$(trim_ws "${pkg_name:-}")"
    repo="$(trim_ws "${repo:-}")"
    branch="$(trim_ws "${branch:-}")"
    mode="$(trim_ws "${mode:-}")"
    subdir="$(trim_ws "${subdir:-}")"
    replace_paths="$(trim_ws "${replace_paths:-}")"

    # Skip empty lines, comments, and header row
    [[ -n "$pkg_name" && "$pkg_name" != \#* ]] || continue
    if [[ "$pkg_name" == "pkg_name" && "$repo" == "repo" ]]; then
        continue
    fi

    [[ -n "$repo" && -n "$branch" && -n "$mode" ]] || die "Malformed row ${line_no} in packages.tsv for '${pkg_name}'"

    if is_plugin_enabled "$pkg_name"; then
        sync_package_row "$pkg_name" "$repo" "$branch" "$mode" "$subdir" "$replace_paths"
        synced_count=$((synced_count + 1))
    fi
done < "$PACKAGES_TSV"

log_info "Synced ${synced_count} enabled custom package(s)."

# Strip luci-app-attendedsysupgrade from LuCI collections before feeds install & defconfig
if is_plugin_disabled "luci-app-attendedsysupgrade"; then
    collections_dir="${WRT_DIR}/feeds/luci/collections"
    if [[ -d "$collections_dir" ]]; then
        stripped=0
        while IFS= read -r -d '' mf; do
            if grep -q 'luci-app-attendedsysupgrade' "$mf"; then
                awk '{ gsub(/[ \t]*\+?luci-app-attendedsysupgrade/, ""); print }' "$mf" > "${mf}.tmp"
                mv -- "${mf}.tmp" "$mf"
                log_info "Removed luci-app-attendedsysupgrade token from ${mf#"${WRT_DIR}"/}"
                stripped=$((stripped + 1))
            fi
        done < <(find "$collections_dir" -type f -name 'Makefile' -print0)
        if [[ "$stripped" -eq 0 ]]; then
            log_info "No luci-app-attendedsysupgrade entries found in feeds/luci/collections."
        fi
    fi
fi

# Clean up any dangling symlinks left in package/feeds/ after removing replaced feed dirs
if [[ -d "${WRT_DIR}/package/feeds" ]]; then
    log_info "Cleaning broken symlinks in package/feeds/..."
    find "${WRT_DIR}/package/feeds" -type l ! -exec test -e {} \; -delete
fi

if [[ "$SKIP_FEEDS_INSTALL" -eq 0 ]]; then
    [[ -x "${WRT_DIR}/scripts/feeds" ]] || die "Feeds script not found or not executable: ${WRT_DIR}/scripts/feeds"
    log_info "Re-running ./scripts/feeds install -a..."
    (
        cd "$WRT_DIR"
        ./scripts/feeds install -a
    )
else
    log_info "Skipping ./scripts/feeds install -a (--skip-feeds-install)."
fi

log_info "Package synchronization complete."
