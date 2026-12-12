#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Shared shell library for AP8220 ImmortalWrt build scripts.

if [[ -n "${_AP8220_COMMON_SH_LOADED:-}" ]]; then
    return 0
fi
_AP8220_COMMON_SH_LOADED=1

# -----------------------------------------------------------------------------
# Logging helpers
# -----------------------------------------------------------------------------
_log_ts() {
    date '+%Y-%m-%d %H:%M:%S'
}

log_info() {
    printf '[%s] [INFO] %s\n' "$(_log_ts)" "$*"
}

log_warn() {
    printf '[%s] [WARN] %s\n' "$(_log_ts)" "$*" >&2
}

log_error() {
    printf '[%s] [ERROR] %s\n' "$(_log_ts)" "$*" >&2
}

die() {
    log_error "$*"
    exit 1
}

# -----------------------------------------------------------------------------
# String & shell helpers
# -----------------------------------------------------------------------------
trim_ws() {
    local s="${1-}"
    s="${s%$'\r'}"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
}

# Safely single-quote an arbitrary string for POSIX /bin/sh.
shell_quote() {
    local s="${1-}"
    local sq="'"
    local esc="'\\''"
    printf "'%s'" "${s//$sq/$esc}"
}

# -----------------------------------------------------------------------------
# Path & common CLI argument parsing
# -----------------------------------------------------------------------------
_COMMON_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_DEFAULT_REPO_ROOT="$(cd "${_COMMON_LIB_DIR}/../.." && pwd)"

REPO_ROOT="${REPO_ROOT:-$_DEFAULT_REPO_ROOT}"
WRT_DIR="${WRT_DIR:-}"
REMAINING_ARGS=()

# Parses --repo-root <dir> and --wrt-dir <dir>; leaves any other args in REMAINING_ARGS.
parse_common_args() {
    REMAINING_ARGS=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --repo-root)
                [[ $# -ge 2 ]] || die "--repo-root requires a directory argument"
                REPO_ROOT="$2"
                shift 2
                ;;
            --repo-root=*)
                REPO_ROOT="${1#*=}"
                shift
                ;;
            --wrt-dir)
                [[ $# -ge 2 ]] || die "--wrt-dir requires a directory argument"
                WRT_DIR="$2"
                shift 2
                ;;
            --wrt-dir=*)
                WRT_DIR="${1#*=}"
                shift
                ;;
            *)
                REMAINING_ARGS+=("$1")
                shift
                ;;
        esac
    done

    REPO_ROOT="$(cd "$REPO_ROOT" && pwd)"
    if [[ -z "$WRT_DIR" ]]; then
        WRT_DIR="${REPO_ROOT}/wrt"
    fi
    export REPO_ROOT WRT_DIR
}

# -----------------------------------------------------------------------------
# HTTP & GitHub API helpers
# -----------------------------------------------------------------------------
curl_fetch() {
    curl -fsSL --connect-timeout 15 --retry 3 --retry-delay 2 "$@"
}

gh_api() {
    local url="$1"
    shift || true
    local -a headers=(
        -H "Accept: application/vnd.github+json"
        -H "X-GitHub-Api-Version: 2022-11-28"
    )
    if [[ -n "${GITHUB_TOKEN:-}" ]]; then
        headers+=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
    fi
    curl_fetch "${headers[@]}" "$@" "$url"
}

# -----------------------------------------------------------------------------
# Settings loader (settings.env + OVERRIDE_<KEY> env overrides)
# -----------------------------------------------------------------------------
_SETTINGS_KEYS=(
    WRT_REPO
    WRT_BRANCH
    TARGET_PROFILE
    HOSTNAME
    LAN_IP
    ROOT_PASSWORD
    WIFI_COUNTRY
    WIFI_CELL_DENSITY
    WIFI_MU_BEAMFORMER
    WIFI_2G_SSID
    WIFI_2G_PASSWORD
    WIFI_2G_CHANNEL
    WIFI_2G_HTMODE
    WIFI_2G_TXPOWER
    WIFI_5G_SSID
    WIFI_5G_PASSWORD
    WIFI_5G_CHANNEL
    WIFI_5G_HTMODE
    WIFI_5G_TXPOWER
    WIFI_ROAMING
    WIFI_MOBILITY_DOMAIN
    WIFI_NASID
    LUCI_THEME
    AURORA_NAV_LAYOUT
    KEEP_RELEASES
)

load_settings() {
    local settings_file="${REPO_ROOT}/settings.env"
    [[ -f "$settings_file" ]] || die "Settings file not found: ${settings_file}"

    # shellcheck disable=SC1090
    source "$settings_file"

    local key override_var override_val
    for key in "${_SETTINGS_KEYS[@]}"; do
        override_var="OVERRIDE_${key}"
        override_val="${!override_var:-}"
        if [[ -n "$override_val" ]]; then
            printf -v "$key" '%s' "$override_val"
        fi
        export "${key}=${!key:-}"
    done

    # Safe fallback defaults if omitted from settings.env
    : "${TARGET_PROFILE:=ap8220}"
    : "${HOSTNAME:=HomeCloud}"
    : "${LAN_IP:=192.168.2.1}"
    : "${WIFI_COUNTRY:=US}"
    : "${WIFI_CELL_DENSITY:=0}"
    : "${WIFI_MU_BEAMFORMER:=true}"
    : "${WIFI_2G_CHANNEL:=1}"
    : "${WIFI_2G_HTMODE:=HE20}"
    : "${WIFI_2G_TXPOWER:=max}"
    : "${WIFI_5G_CHANNEL:=149}"
    : "${WIFI_5G_HTMODE:=HE80}"
    : "${WIFI_5G_TXPOWER:=max}"
    : "${WIFI_ROAMING:=true}"
    : "${WIFI_MOBILITY_DOMAIN:=3607}"
    : "${WIFI_NASID:=ap8220}"
    : "${LUCI_THEME:=aurora}"
    : "${AURORA_NAV_LAYOUT:=dropdown}"
    : "${KEEP_RELEASES:=3}"

    export TARGET_PROFILE HOSTNAME LAN_IP WIFI_COUNTRY \
        WIFI_CELL_DENSITY WIFI_MU_BEAMFORMER \
        WIFI_2G_CHANNEL WIFI_2G_HTMODE WIFI_2G_TXPOWER \
        WIFI_5G_CHANNEL WIFI_5G_HTMODE WIFI_5G_TXPOWER \
        WIFI_ROAMING WIFI_MOBILITY_DOMAIN WIFI_NASID \
        LUCI_THEME AURORA_NAV_LAYOUT KEEP_RELEASES
}

# -----------------------------------------------------------------------------
# Plugin manifest parser (plugins.txt + EXTRA_PLUGINS)
# -----------------------------------------------------------------------------
ENABLED_PLUGINS=()
DISABLED_PLUGINS=()
RAW_CONFIG_LINES=()
_PLUGINS_PARSED=0

_array_remove_value() {
    local arr_name="$1"
    local target="$2"
    local -a current=()
    local -a updated=()
    eval "if [[ \"\${#${arr_name}[@]}\" -gt 0 ]]; then current=(\"\${${arr_name}[@]}\"); fi"
    local item
    if [[ "${#current[@]}" -gt 0 ]]; then
        for item in "${current[@]}"; do
            if [[ -n "$item" && "$item" != "$target" ]]; then
                updated+=("$item")
            fi
        done
    fi
    eval "${arr_name}=()"
    if [[ "${#updated[@]}" -gt 0 ]]; then
        for item in "${updated[@]}"; do
            eval "${arr_name}+=(\"\$item\")"
        done
    fi
}

_array_contains() {
    local arr_name="$1"
    local target="$2"
    local -a current=()
    eval "if [[ \"\${#${arr_name}[@]}\" -gt 0 ]]; then current=(\"\${${arr_name}[@]}\"); fi"
    local item
    if [[ "${#current[@]}" -gt 0 ]]; then
        for item in "${current[@]}"; do
            if [[ "$item" == "$target" ]]; then
                return 0
            fi
        done
    fi
    return 1
}

_register_plugin_token() {
    local raw="$1"
    local token
    token="$(trim_ws "$raw")"
    [[ -n "$token" ]] || return 0

    if [[ "$token" == CONFIG_* ]]; then
        if ! _array_contains RAW_CONFIG_LINES "$token"; then
            RAW_CONFIG_LINES+=("$token")
        fi
        return 0
    fi

    if [[ "$token" == -* ]]; then
        local pkg="${token#-}"
        pkg="$(trim_ws "$pkg")"
        [[ -n "$pkg" ]] || return 0
        _array_remove_value ENABLED_PLUGINS "$pkg"
        if ! _array_contains DISABLED_PLUGINS "$pkg"; then
            DISABLED_PLUGINS+=("$pkg")
        fi
        return 0
    fi

    _array_remove_value DISABLED_PLUGINS "$token"
    if ! _array_contains ENABLED_PLUGINS "$token"; then
        ENABLED_PLUGINS+=("$token")
    fi
}

parse_plugins() {
    local plugins_file="${REPO_ROOT}/plugins.txt"
    [[ -f "$plugins_file" ]] || die "Plugins file not found: ${plugins_file}"

    ENABLED_PLUGINS=()
    DISABLED_PLUGINS=()
    RAW_CONFIG_LINES=()

    local line clean
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        # Preserve explicit Kconfig unset lines if user wrote them verbatim
        if [[ "$line" =~ ^[[:space:]]*#[[:space:]]*CONFIG_[A-Za-z0-9_]+[[:space:]]+is[[:space:]]+not[[:space:]]+set[[:space:]]*$ ]]; then
            clean="$(trim_ws "$line")"
            if ! _array_contains RAW_CONFIG_LINES "$clean"; then
                RAW_CONFIG_LINES+=("$clean")
            fi
            continue
        fi
        # Strip comments and whitespace
        clean="${line%%#*}"
        clean="$(trim_ws "$clean")"
        [[ -n "$clean" ]] || continue
        _register_plugin_token "$clean"
    done < "$plugins_file"

    # Parse optional EXTRA_PLUGINS (newline, comma, or whitespace separated)
    if [[ -n "${EXTRA_PLUGINS:-}" ]]; then
        local normalized tok
        normalized="${EXTRA_PLUGINS//,/ }"
        normalized="${normalized//$'\r'/ }"
        normalized="${normalized//$'\n'/ }"
        for tok in $normalized; do
            _register_plugin_token "$tok"
        done
    fi

    _PLUGINS_PARSED=1
}

_ensure_plugins_parsed() {
    if [[ "$_PLUGINS_PARSED" -ne 1 ]]; then
        parse_plugins
    fi
}

list_enabled_plugins() {
    _ensure_plugins_parsed
    local pkg
    if [[ "${#ENABLED_PLUGINS[@]}" -gt 0 ]]; then
        for pkg in "${ENABLED_PLUGINS[@]}"; do
            printf '%s\n' "$pkg"
        done
    fi
}

list_disabled_plugins() {
    _ensure_plugins_parsed
    local pkg
    if [[ "${#DISABLED_PLUGINS[@]}" -gt 0 ]]; then
        for pkg in "${DISABLED_PLUGINS[@]}"; do
            printf '%s\n' "$pkg"
        done
    fi
}

list_raw_config_lines() {
    _ensure_plugins_parsed
    local line
    if [[ "${#RAW_CONFIG_LINES[@]}" -gt 0 ]]; then
        for line in "${RAW_CONFIG_LINES[@]}"; do
            printf '%s\n' "$line"
        done
    fi
}

is_plugin_enabled() {
    local name="$1"
    _ensure_plugins_parsed
    _array_contains ENABLED_PLUGINS "$name"
}

is_plugin_disabled() {
    local name="$1"
    _ensure_plugins_parsed
    _array_contains DISABLED_PLUGINS "$name"
}
