#!/bin/bash
# ==============================================================================
# WELLARCH Test Suite
# Unit and regression tests for WELLARCH v16.0.0
# ==============================================================================

# shellcheck disable=SC2016  # Expressions passed to assert_true/assert_false expand inside eval

set -uo pipefail

TEST_TMP_HOME="$(mktemp -d)"
trap 'rm -rf "$TEST_TMP_HOME"' EXIT
export XDG_CACHE_HOME="${TEST_TMP_HOME}/cache"
export XDG_CONFIG_HOME="${TEST_TMP_HOME}/config"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0
TESTS_SKIPPED=0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ -f "${SCRIPT_DIR}/lib/common.sh" ]]; then
    # shellcheck source=lib/common.sh
    source "${SCRIPT_DIR}/lib/common.sh"
    # shellcheck source=lib/menu.sh
    source "${SCRIPT_DIR}/lib/menu.sh"
else
    echo -e "${RED}ERROR: lib/common.sh not found${NC}"
    exit 1
fi

assert_equals() {
    local expected="$1"
    local actual="$2"
    local message="${3:-}"

    ((TESTS_RUN++)) || true

    if [[ "$expected" == "$actual" ]]; then
        ((TESTS_PASSED++)) || true
        echo -e "  ${GREEN}✓${NC} $message"
    else
        ((TESTS_FAILED++)) || true
        echo -e "  ${RED}✗${NC} $message"
        echo -e "    Expected: '$expected'"
        echo -e "    Actual:   '$actual'"
    fi
    return 0
}

assert_true() {
    local condition="$1"
    local message="${2:-}"

    ((TESTS_RUN++)) || true

    if eval "$condition" 2>/dev/null; then
        ((TESTS_PASSED++)) || true
        echo -e "  ${GREEN}✓${NC} $message"
    else
        ((TESTS_FAILED++)) || true
        echo -e "  ${RED}✗${NC} $message"
        echo -e "    Condition failed: $condition"
    fi
    return 0
}

assert_false() {
    local condition="$1"
    local message="${2:-}"

    ((TESTS_RUN++)) || true

    if ! eval "$condition" 2>/dev/null; then
        ((TESTS_PASSED++)) || true
        echo -e "  ${GREEN}✓${NC} $message"
    else
        ((TESTS_FAILED++)) || true
        echo -e "  ${RED}✗${NC} $message"
        echo -e "    Condition should have failed: $condition"
    fi
    return 0
}

run_test() {
    local test_name="$1"
    echo -e "\n${YELLOW}Testing: $test_name${NC}"
}

test_colors() {
    run_test "Color definitions"
    assert_true 'declare -p GREEN >/dev/null 2>&1' "GREEN is defined"
    assert_true 'declare -p RED >/dev/null 2>&1' "RED is defined"
    assert_true 'declare -p YELLOW >/dev/null 2>&1' "YELLOW is defined"
    assert_true 'declare -p NC >/dev/null 2>&1' "NC is defined"
}

test_version() {
    run_test "Version constant"
    assert_true '[[ -n "$WELLARCH_VERSION" ]]' "WELLARCH_VERSION is defined"
    assert_true '[[ "$WELLARCH_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]' "Version follows semver format"
    assert_equals "16.0.0" "$WELLARCH_VERSION" "Version is 16.0.0"
}

test_is_installed() {
    run_test "is_installed function"
    assert_true 'is_installed bash' "bash should be installed"
    assert_true 'is_installed ls' "ls should be installed"
    assert_false 'is_installed nonexistent_command_12345' "nonexistent command should not be installed"
}

test_log_level_and_set_e() {
    run_test "Log level functions and set -e safety"
    set_log_level "debug"
    assert_equals "3" "$LOG_LEVEL_NUM" "Debug level should be 3"
    set_log_level "info"
    assert_equals "2" "$LOG_LEVEL_NUM" "Info level should be 2"
    set_log_level "warn"
    assert_equals "1" "$LOG_LEVEL_NUM" "Warn level should be 1"
    set_log_level "error"
    assert_equals "0" "$LOG_LEVEL_NUM" "Error level should be 0"

    assert_true 'XDG_CACHE_HOME="$XDG_CACHE_HOME" bash -e -c "source \"${SCRIPT_DIR}/lib/common.sh\"; set_log_level error; log_debug test; log_info test; log_warn test"' \
        "Suppressed log functions return 0 under set -e"

    set_log_level "info"
}

test_ifs_safe_logging_and_join() {
    run_test "IFS-safe logging and join_by_space"
    local tmp_log="${TEST_TMP_HOME}/ifs.log"
    local out
    out=$(bash -c '
        IFS=$'\''\n\t'\''
        source "'"${SCRIPT_DIR}"'/lib/common.sh"
        LOGFILE="'"$tmp_log"'"
        DRY_RUN=true
        sudo_run pacman -S --needed pkg1 pkg2
        join_by_space "a" "b" "c"
    ')
    assert_equals "a b c" "$out" "join_by_space joins with spaces under IFS (newline/tab)"
    local line_count
    line_count=$(wc -l < "$tmp_log")
    assert_equals "1" "$line_count" "sudo_run logs command on a single line under IFS (newline/tab)"
    assert_true 'grep -q "sudo pacman -S --needed pkg1 pkg2" "$tmp_log"' "Logged command preserves space separation"
}

test_show_progress_set_e() {
    run_test "show_progress under set -e"
    assert_true 'XDG_CACHE_HOME="$XDG_CACHE_HOME" bash -e -c "source \"${SCRIPT_DIR}/lib/common.sh\"; reset_progress; set_total_steps 14; show_progress step1 >/dev/null; show_progress step2 >/dev/null"' \
        "show_progress succeeds from CURRENT_STEP=0 under set -e"
}

test_dns_providers_and_resolver() {
    run_test "DNS Providers configuration & resolve_dns_servers"
    assert_true '[[ -n "${DNS_PROVIDERS[cloudflare]}" ]]' "Cloudflare DNS is defined"
    assert_true '[[ -n "${DNS_PROVIDERS[google]}" ]]' "Google DNS is defined"
    assert_true '[[ -n "${DNS_PROVIDERS[quad9]}" ]]' "Quad9 DNS is defined"
    assert_true '[[ -n "${DNS_PROVIDERS[adguard]}" ]]' "AdGuard DNS is defined"
    assert_true '[[ "${DNS_PROVIDERS[cloudflare]}" == *","* ]]' "Cloudflare has multiple DNS servers"

    DNS_SERVERS=""
    resolve_dns_servers "quad9"
    assert_equals "${DNS_PROVIDERS[quad9]}" "$DNS_SERVERS" "resolve_dns_servers sets Quad9 DNS_SERVERS"

    resolve_dns_servers "none"
    assert_equals "" "$DNS_SERVERS" "resolve_dns_servers clears DNS_SERVERS for none"
}

test_official_repo_list() {
    run_test "Official repository list (no defunct community)"
    assert_false 'grep -Eq "for repo in .*community" "${SCRIPT_DIR}/lib/common.sh"' "lib/common.sh does not query defunct community repo"
}

test_temp_dir() {
    run_test "Temporary directory management"
    local tmpdir expected_base
    tmpdir=$(mktemp -d)
    expected_base="${TMPDIR:-/tmp}"
    expected_base="${expected_base%/}"
    TMP_DIRS+=("$tmpdir")

    assert_true '[[ -d "$tmpdir" ]]' "Temp directory was created"
    assert_true '[[ "$tmpdir" == "${expected_base}"/* ]]' "Temp directory is inside TMPDIR"

    cleanup_temp_dirs
    assert_false '[[ -d "$tmpdir" ]]' "Temp directory was cleaned up"
    rm -rf "$tmpdir" 2>/dev/null || true
}

test_backup_restore_and_cleanup() {
    run_test "Backup/restore behavior, symlink guard, and cleanup"
    local tmpdir
    tmpdir=$(mktemp -d)
    local src="$tmpdir/sample.conf"
    local bak="$tmpdir/sample.conf.bak"
    echo "original" > "$src"

    DRY_RUN=false
    BACKUP_FILES=()
    backup_file "$src" "$bak"
    assert_true '[[ -f "$bak" ]]' "backup_file creates backup when DRY_RUN=false"

    echo "modified" > "$src"
    restore_backups
    assert_equals "original" "$(cat "$src")" "restore_backups restores original file"
    assert_equals "0" "${#BACKUP_FILES[@]}" "restore_backups clears BACKUP_FILES after running"

    # Symlink must not be dereferenced/backed up
    local link_path="$tmpdir/resolv.link"
    local link_bak="$tmpdir/resolv.link.bak"
    ln -s "$src" "$link_path"
    BACKUP_FILES=()
    backup_file "$link_path" "$link_bak"
    assert_false '[[ -e "$link_bak" ]]' "backup_file skips symlinks"

    # restore_backups reports warning on failure instead of false success
    local ro_dir="$tmpdir/rodir"
    mkdir -p "$ro_dir"
    echo "old" > "$ro_dir/target"
    echo "bak" > "$tmpdir/ro.bak"
    chmod 444 "$ro_dir/target"
    chmod 555 "$ro_dir"
    BACKUP_FILES=("$ro_dir/target|$tmpdir/ro.bak")
    local restore_out
    restore_out=$(PATH="/usr/bin:/bin" restore_backups 2>&1)
    chmod 755 "$ro_dir"
    chmod 644 "$ro_dir/target"
    assert_true '[[ "$restore_out" == *"Falha ao restaurar"* ]]' "restore_backups warns when restore fails"

    assert_true 'grep -q "WELLARCH_SUCCEEDED" "${SCRIPT_DIR}/wellarch.sh"' "wellarch.sh guards restore_backups with WELLARCH_SUCCEEDED"
    rm -rf "$tmpdir"
}

test_config_paths() {
    run_test "Configuration paths"
    assert_true '[[ -n "$WELLARCH_CONFIG_DIR" ]]' "Config dir is defined"
    assert_true '[[ -n "$WELLARCH_CONFIG_FILE" ]]' "Config file path is defined"
    assert_true '[[ -n "$WELLARCH_CACHE_DIR" ]]' "Cache dir is defined"
    assert_true '[[ -n "$WELLARCH_LOG_FILE" ]]' "Log file path is defined"
}

test_safe_config_parser_and_save() {
    run_test "Safe config parser, injection immunity, and save_config round-trip"
    local tmpdir
    tmpdir=$(mktemp -d)
    local cfg="$tmpdir/test.cfg"
    local pwned="$tmpdir/pwned"

    # Command injection attempt must NEVER execute
    cat > "$cfg" << EOF
AUR_HELPER="\$(touch $pwned)"
SHELLY_PKG=\`touch $pwned\`
UNKNOWN_KEY="ignored"
EOF
    local load_rc=0
    (
        # shellcheck source=lib/common.sh
        source "${SCRIPT_DIR}/lib/common.sh"
        load_config_file "$cfg" >/dev/null 2>&1
    ) || load_rc=$?
    assert_equals "0" "$load_rc" "load_config_file parses quoted literals safely without executing"
    assert_false '[[ -e "$pwned" ]]' "Command substitution and backticks in config are NOT executed"

    # Malformed syntax is rejected
    echo "NOT A VALID LINE" > "$tmpdir/bad.cfg"
    assert_false 'bash -c "source \"${SCRIPT_DIR}/lib/common.sh\"; load_config_file \"$tmpdir/bad.cfg\" >/dev/null 2>&1"' \
        "Malformed config line is rejected"

    # Round-trip save_config + load_config_file + multi-line SELECTED_APPS
    cat > "$tmpdir/multi.cfg" << 'EOF'
AUR_HELPER="Yay"
PAMAC_PKG="pamac-aur"
SKIP_PAMAC="False"
DNS_PROVIDER="quad9"
MIRROR_COUNTRIES="Brazil,United States"
WELLARCH_ZSH_THEME="agnoster"
REMOVE_ORPHANS="true"
DOWNLOAD_TIMEOUT="450"
DOWNLOAD_RETRIES="4"
LOG_LEVEL="debug"
SELECTED_APPS=(
    "com.rtosta.zapzap"
    "dev.vencord.Vesktop" # inline comment
)
EOF
    local rt_out
    rt_out=$(bash -c '
        set -euo pipefail
        export XDG_CACHE_HOME="'"$XDG_CACHE_HOME"'"
        export XDG_CONFIG_HOME="'"$XDG_CONFIG_HOME"'"
        source "'"${SCRIPT_DIR}"'/lib/common.sh"
        SELECTED_APPS=()
        load_config_file "'"$tmpdir"'/multi.cfg"
        validate_config
        save_config "'"$tmpdir"'/saved.cfg" >/dev/null
        AUR_HELPER="" MIRROR_COUNTRIES="" WELLARCH_ZSH_THEME="" REMOVE_ORPHANS="" SELECTED_APPS=()
        load_config_file "'"$tmpdir"'/saved.cfg"
        validate_config
        printf "%s|%s|%s|%s|%s|%s|%s|%s\n" \
            "$AUR_HELPER" "$PAMAC_PKG" "$SKIP_PAMAC" "$DNS_PROVIDER" \
            "$MIRROR_COUNTRIES" "$WELLARCH_ZSH_THEME" "$REMOVE_ORPHANS" "${#SELECTED_APPS[@]}"
    ')
    assert_equals "yay|pamac-aur|false|quad9|Brazil,United States|agnoster|true|2" "$rt_out" \
        "load_config_file + validate_config + save_config round-trip preserves all fields"

    # Invalid values rejected by validate_config
    assert_false 'bash -c "source \"${SCRIPT_DIR}/lib/common.sh\"; AUR_HELPER=trizen; validate_config >/dev/null 2>&1"' \
        "validate_config rejects unsupported AUR_HELPER"
    assert_false 'bash -c "source \"${SCRIPT_DIR}/lib/common.sh\"; SKIP_DNS=yes; validate_config >/dev/null 2>&1"' \
        "validate_config rejects non-boolean SKIP_DNS"
    assert_false 'bash -c "source \"${SCRIPT_DIR}/lib/common.sh\"; DOWNLOAD_RETRIES=0; validate_config >/dev/null 2>&1"' \
        "validate_config rejects DOWNLOAD_RETRIES=0"

    rm -rf "$tmpdir"
}

test_sudo_run_retry_order() {
    run_test "sudo_run_retry places sudo before timeout"
    local tmpdir
    tmpdir=$(mktemp -d)
    mkdir -p "$tmpdir/bin"
    cat > "$tmpdir/bin/sudo" << EOF
#!/bin/bash
printf '%s\n' "\$*" > "$tmpdir/sudo_args"
exit 0
EOF
    cat > "$tmpdir/bin/timeout" << 'EOF'
#!/bin/bash
exit 0
EOF
    chmod +x "$tmpdir/bin/sudo" "$tmpdir/bin/timeout"

    bash -c '
        export PATH="'"$tmpdir"'/bin:$PATH"
        export XDG_CACHE_HOME="'"$XDG_CACHE_HOME"'"
        source "'"${SCRIPT_DIR}"'/lib/common.sh"
        DRY_RUN=false
        DOWNLOAD_TIMEOUT=42
        sudo_run_retry "order test" echo hello
    '
    local recorded
    recorded=$(cat "$tmpdir/sudo_args" 2>/dev/null || true)
    assert_equals "timeout 42 echo hello" "$recorded" "sudo_run_retry invokes sudo timeout <sec> <cmd>"
    rm -rf "$tmpdir"
}

test_external_urls() {
    run_test "External URLs & LinuxToys AUR configuration"
    assert_true '[[ -n "$CHAOTIC_KEY" ]]' "Chaotic AUR key is defined"
    assert_true '[[ -n "$CHAOTIC_KEYSERVER" ]]' "Chaotic keyserver is defined"
    assert_true '[[ " ${LINUXTOYS_AUR_PKGS[*]} " == *" linuxtoys-bin "* ]]' "LINUXTOYS_AUR_PKGS contains linuxtoys-bin"
    assert_true 'grep -q "linuxtoys-bin" "${SCRIPT_DIR}/lib/linuxtoys.sh"' "lib/linuxtoys.sh references linuxtoys-bin"
}

test_prompt_and_confirm() {
    run_test "prompt_yes_no and confirm input handling"
    ASSUME_YES=true
    local result
    result=$(prompt_yes_no "Test prompt" "n")
    assert_equals "y" "$result" "prompt_yes_no returns y when ASSUME_YES=true"
    ASSUME_YES=false

    local py_s py_y py_n py_eof
    py_s=$(prompt_yes_no "Confirma?" "n" <<< "s")
    py_y=$(prompt_yes_no "Confirma?" "n" <<< "y")
    py_n=$(prompt_yes_no "Confirma?" "n" <<< "n")
    py_eof=$(prompt_yes_no "Confirma?" "n" </dev/null)
    assert_equals "y" "$py_s" "prompt_yes_no accepts 's'"
    assert_equals "y" "$py_y" "prompt_yes_no accepts 'y'"
    assert_equals "n" "$py_n" "prompt_yes_no returns 'n' for 'n'"
    assert_equals "n" "$py_eof" "prompt_yes_no handles EOF safely"

    local ans_s ans_y ans_n
    ans_s=$(confirm "Confirma?" <<< "s")
    ans_y=$(confirm "Confirma?" <<< "y")
    ans_n=$(confirm "Confirma?" <<< "n")
    assert_equals "y" "$ans_s" "confirm accepts 's'"
    assert_equals "y" "$ans_y" "confirm accepts 'y'"
    assert_equals "n" "$ans_n" "confirm returns 'n' for 'n'"
}

test_menu_hardening() {
    run_test "menu_select & menu_multiselect hardening (octal, EOF, local i, duplicate default)"
    local sel_octal sel_eof ms_octal ms_eof ms_yes_count
    sel_octal=$(bash -euo pipefail -c "source \"${SCRIPT_DIR}/lib/common.sh\"; source \"${SCRIPT_DIR}/lib/menu.sh\"; menu_select 'Pick' A B C D E F G H I <<< '08'" 2>/dev/null)
    assert_equals "H" "$sel_octal" "menu_select handles leading-zero '08' without octal error"

    sel_eof=$(bash -euo pipefail -c "source \"${SCRIPT_DIR}/lib/common.sh\"; source \"${SCRIPT_DIR}/lib/menu.sh\"; menu_select 'Pick' DefaultA OptB </dev/null" 2>/dev/null)
    assert_equals "DefaultA" "$sel_eof" "menu_select returns default on EOF under set -e"

    ms_octal=$(bash -euo pipefail -c "source \"${SCRIPT_DIR}/lib/common.sh\"; source \"${SCRIPT_DIR}/lib/menu.sh\"; menu_multiselect 'Pick' A B C D E F G H I <<< '08 09'" 2>/dev/null | tr '\n' ',')
    assert_equals "H,I," "$ms_octal" "menu_multiselect handles '08 09' without octal error"

    ms_eof=$(bash -euo pipefail -c "source \"${SCRIPT_DIR}/lib/common.sh\"; source \"${SCRIPT_DIR}/lib/menu.sh\"; menu_multiselect 'Pick' A B </dev/null" 2>/dev/null)
    assert_equals "" "$ms_eof" "menu_multiselect returns empty on EOF under set -e"

    local warn_out
    warn_out=$(bash -c "source \"${SCRIPT_DIR}/lib/common.sh\"; source \"${SCRIPT_DIR}/lib/menu.sh\"; menu_multiselect 'Pick' A B <<< '1 99'" 2>&1 >/dev/null)
    assert_true '[[ "$warn_out" == *"inválidas"* && "$warn_out" == *"99"* ]]' "menu_multiselect warns on ignored invalid tokens"

    ms_yes_count=$(bash -c "source \"${SCRIPT_DIR}/lib/common.sh\"; source \"${SCRIPT_DIR}/lib/menu.sh\"; ASSUME_YES=true; menu_multiselect 'Pick' A B C | wc -l")
    assert_equals "3" "$ms_yes_count" "menu_multiselect returns all options when ASSUME_YES=true"

    local dup_out
    dup_out=$(bash -c "source \"${SCRIPT_DIR}/lib/common.sh\"; source \"${SCRIPT_DIR}/lib/menu.sh\"; menu_select 'Pick' 'Sim (padrão)' 'Não' <<< '1'" 2>&1 >/dev/null)
    assert_false '[[ "$dup_out" == *"(padrão) (padrão)"* ]]' "menu_select does not duplicate (padrão)"

    local caller_i
    caller_i=$(bash -c "source \"${SCRIPT_DIR}/lib/common.sh\"; source \"${SCRIPT_DIR}/lib/menu.sh\"; i=999; menu_select 'Pick' A B <<< '1' >/dev/null 2>&1; echo \$i")
    assert_equals "999" "$caller_i" "menu_select keeps loop variable i local"
}

test_bash_version_check() {
    run_test "Bash version check"
    assert_true 'check_bash_version 4 0' "Should pass for Bash 4.0+"
}

test_cli_flags() {
    run_test "CLI --version, --help, cache cleanliness, and flag validation"
    local fresh_cache="${TEST_TMP_HOME}/fresh-cache"
    local ver_out
    ver_out=$(XDG_CACHE_HOME="$fresh_cache" bash "${SCRIPT_DIR}/wellarch.sh" --version)
    assert_equals "WELLARCH v16.0.0" "$ver_out" "--version reports WELLARCH v16.0.0"
    assert_false '[[ -d "${fresh_cache}/wellarch" ]]' "--version does not create cache directory"

    assert_true 'XDG_CACHE_HOME="$fresh_cache" bash "${SCRIPT_DIR}/wellarch.sh" --help >/dev/null' "--help exits 0"
    assert_false '[[ -d "${fresh_cache}/wellarch" ]]' "--help does not create cache directory"
    assert_false 'bash "${SCRIPT_DIR}/wellarch.sh" --invalid-flag-xyz >/dev/null 2>&1' "Unknown flag exits non-zero"
    assert_false 'bash "${SCRIPT_DIR}/wellarch.sh" --download-retries 0 >/dev/null 2>&1' "--download-retries 0 is rejected"
}

test_cli_precedence_and_dry_run_flow() {
    run_test "CLI precedence over --config and 14-step dry-run without TTY"
    local tmpdir
    tmpdir=$(mktemp -d)
    mkdir -p "$tmpdir/bin"
    cat > "$tmpdir/os-release" << 'EOF'
NAME="Arch Linux"
ID=arch
EOF
    cat > "$tmpdir/cfg" << 'EOF'
SKIP_DNS="false"
DNS_PROVIDER="cloudflare"
EOF
    local cmd
    for cmd in pacman sudo curl; do
        printf '#!/bin/bash\nexit 0\n' > "$tmpdir/bin/$cmd"
        chmod +x "$tmpdir/bin/$cmd"
    done

    local out
    out=$(PATH="$tmpdir/bin:$PATH" \
        WELLARCH_OS_RELEASE="$tmpdir/os-release" \
        XDG_CACHE_HOME="$tmpdir/cache" \
        XDG_CONFIG_HOME="$tmpdir/config" \
        bash "${SCRIPT_DIR}/wellarch.sh" --dry-run --yes --non-interactive --skip-dns --config "$tmpdir/cfg" 2>&1)

    assert_true '[[ "$out" == *"14/14"* ]]' "Full dry-run reaches 14/14 steps"
    assert_true '[[ "$out" == *"Pulando configuração de DNS"* ]]' "CLI --skip-dns overrides SKIP_DNS=false in --config"
    assert_true '[[ "$out" == *"SIMULAÇÃO (DRY-RUN) CONCLUÍDA"* ]]' "Dry-run shows dry-run completion banner"
    assert_false '[[ "$out" == *$'\''\r'\''* ]]' "Non-TTY dry-run emits no CR spinner artifacts"

    rm -rf "$tmpdir"
}

test_menu_tty_fallback() {
    run_test "Menu fallback in PTY"
    if ! command -v script >/dev/null 2>&1; then
        ((TESTS_SKIPPED++)) || true
        echo -e "  ${YELLOW}↷${NC} script utility not available; tty test skipped"
        return 0
    fi

    local output
    output=$(script -q -c "bash -lc 'source \"${SCRIPT_DIR}/lib/common.sh\"; source \"${SCRIPT_DIR}/lib/menu.sh\"; menu_select \"Escolha\" \"Opção A\" \"Opção B\" <<< \"2\"'" /dev/null 2>&1 | tr -d '\r')

    if [[ "$output" == *"[1]"* && "$output" == *"[2]"* ]] && [[ "$output" == *"Opção A"* || "$output" == *"Opção B"* ]]; then
        ((TESTS_PASSED++)) || true
        echo -e "  ${GREEN}✓${NC} Menu shows numbered options when a tty is available"
    else
        ((TESTS_FAILED++)) || true
        echo -e "  ${RED}✗${NC} Menu did not show numbered options in tty mode"
        echo -e "    Output: $output"
    fi
    ((TESTS_RUN++)) || true
}

test_install_sh_non_tty_and_symlinks() {
    run_test "install.sh defaults, non-TTY --help, and bin symlinks"
    assert_false 'grep -Eq "args=\(\"--dry-run\"\)" "${SCRIPT_DIR}/install.sh"' "install.sh does not force dry-run by default"

    local tmpdir
    tmpdir=$(mktemp -d)
    mkdir -p "$tmpdir/install/lib" "$tmpdir/bin"
    cp "${SCRIPT_DIR}/wellarch.sh" "${SCRIPT_DIR}/wellarch-remove.sh" "$tmpdir/install/"
    cp "${SCRIPT_DIR}/lib"/*.sh "$tmpdir/install/lib/"
    chmod +x "$tmpdir/install/wellarch.sh" "$tmpdir/install/wellarch-remove.sh"

    local help_out
    help_out=$(WELLARCH_INSTALL_DIR="$tmpdir/install" WELLARCH_BIN_DIR="$tmpdir/bin" \
        XDG_CACHE_HOME="$tmpdir/cache" XDG_CONFIG_HOME="$tmpdir/config" \
        bash "${SCRIPT_DIR}/install.sh" --help </dev/null 2>&1)
    assert_true '[[ "$help_out" == *"OPÇÕES GERAIS"* ]]' "install.sh --help works without TTY"
    assert_true '[[ -L "$tmpdir/bin/wellarch" ]]' "install.sh creates wellarch symlink"
    assert_true '[[ -L "$tmpdir/bin/wellarch-remove.sh" ]]' "install.sh creates wellarch-remove.sh symlink"

    rm -rf "$tmpdir"
}

test_remover_cli_and_awk() {
    run_test "wellarch-remove.sh permissions, CLI flags, and Chaotic-AUR awk removal"
    assert_true '[[ -x "${SCRIPT_DIR}/wellarch-remove.sh" ]]' "wellarch-remove.sh is executable"
    assert_true 'bash "${SCRIPT_DIR}/wellarch-remove.sh" --help >/dev/null' "wellarch-remove.sh --help exits 0"
    assert_true 'bash "${SCRIPT_DIR}/wellarch-remove.sh" --version >/dev/null' "wellarch-remove.sh --version exits 0"
    assert_false 'bash "${SCRIPT_DIR}/wellarch-remove.sh" --unknown-opt >/dev/null 2>&1' "wellarch-remove.sh rejects unknown flags"

    local tmpdir
    tmpdir=$(mktemp -d)
    cat > "$tmpdir/pacman.conf" << 'EOF'
[core]
Include = /etc/pacman.d/mirrorlist

#[chaotic-aur]
#Include = /etc/pacman.d/chaotic-mirrorlist

[chaotic-aur]
Include = /etc/pacman.d/chaotic-mirrorlist
[custom-repo]
Server = https://example.com/$repo
EOF
    awk '
        /^[[:space:]]*\[chaotic-aur\][[:space:]]*$/ { skip=1; next }
        /^[[:space:]]*\[/ { skip=0 }
        !skip { print }
    ' "$tmpdir/pacman.conf" > "$tmpdir/pacman.conf.out"

    assert_false 'grep -Eq "^[[:space:]]*\[chaotic-aur\][[:space:]]*$" "$tmpdir/pacman.conf.out"' "awk removes active [chaotic-aur] section"
    assert_true 'grep -Fq "#[chaotic-aur]" "$tmpdir/pacman.conf.out"' "awk preserves commented #[chaotic-aur]"
    assert_true 'grep -Fq "[custom-repo]" "$tmpdir/pacman.conf.out"' "awk preserves adjacent [custom-repo] without blank line"
    assert_true 'grep -Fq "Server = https://example.com" "$tmpdir/pacman.conf.out"' "awk preserves adjacent repo entries"

    rm -rf "$tmpdir"
}

test_dns_regressions() {
    run_test "lib/dns.sh regressions (lsattr, NM comma syntax, case-insensitive none)"
    assert_false 'grep -q "sudo_run lsattr" "${SCRIPT_DIR}/lib/dns.sh"' "lib/dns.sh does not pipe stdout from sudo_run lsattr"
    assert_true 'grep -q "servers=%s" "${SCRIPT_DIR}/lib/dns.sh" && grep -q "csv_servers" "${SCRIPT_DIR}/lib/dns.sh"' \
        "lib/dns.sh uses comma-separated csv_servers for NetworkManager"

    local dns_out
    dns_out=$(bash -c '
        export XDG_CACHE_HOME="'"$XDG_CACHE_HOME"'"
        source "'"${SCRIPT_DIR}"'/lib/common.sh"
        source "'"${SCRIPT_DIR}"'/lib/dns.sh"
        add_skipped_step() { :; }
        DNS_PROVIDER="None"
        wellarch_setup_dns
    ')
    assert_true '[[ "$dns_out" == *"Mantendo configuração padrão"* ]]' "lib/dns.sh handles DNS_PROVIDER='None' case-insensitively"
}

test_system_setup_theme_and_orphans() {
    run_test "lib/system_setup.sh ZSH_THEME placement and orphan safety"
    local tmpdir
    tmpdir=$(mktemp -d)
    mkdir -p "$tmpdir/home/.oh-my-zsh" "$tmpdir/bin"
    cat > "$tmpdir/home/.zshrc" << 'EOF'
export ZSH="$HOME/.oh-my-zsh"
source $ZSH/oh-my-zsh.sh
EOF
    cat > "$tmpdir/bin/pacman" << 'EOF'
#!/bin/bash
if [[ "$1" == "-Qdtq" ]]; then
    printf 'orphan1\norphan2\n'
    exit 0
fi
exit 0
EOF
    chmod +x "$tmpdir/bin/pacman"

    HOME="$tmpdir/home" XDG_CACHE_HOME="$tmpdir/cache" XDG_CONFIG_HOME="$tmpdir/config" bash -c '
        source "'"${SCRIPT_DIR}"'/lib/common.sh"
        source "'"${SCRIPT_DIR}"'/lib/system_setup.sh"
        install_pkg_preferred() { return 0; }
        is_installed() { return 1; }
        WELLARCH_ZSH_THEME="duellj"
        CLI_ZSH_THEME_SET=true
        wellarch_configure_oh_my_zsh >/dev/null
    '
    local theme_line source_line
    theme_line=$(grep -n '^ZSH_THEME="duellj"$' "$tmpdir/home/.zshrc" | cut -d: -f1)
    source_line=$(grep -n 'oh-my-zsh\.sh' "$tmpdir/home/.zshrc" | cut -d: -f1)
    assert_true '[[ -n "$theme_line" && -n "$source_line" && "$theme_line" -lt "$source_line" ]]' \
        "ZSH_THEME is inserted BEFORE source oh-my-zsh.sh"

    # When ~/.oh-my-zsh is absent (install failed), ~/.zshrc must NOT be modified with ZSH_THEME
    mkdir -p "$tmpdir/home_no_omz"
    echo "# existing zshrc" > "$tmpdir/home_no_omz/.zshrc"
    HOME="$tmpdir/home_no_omz" XDG_CACHE_HOME="$tmpdir/cache" XDG_CONFIG_HOME="$tmpdir/config" bash -c '
        source "'"${SCRIPT_DIR}"'/lib/common.sh"
        source "'"${SCRIPT_DIR}"'/lib/system_setup.sh"
        install_pkg_preferred() { return 0; }
        is_installed() { return 1; }
        FAILED_ITEMS=()
        wellarch_configure_oh_my_zsh >/dev/null
    '
    assert_false 'grep -q "ZSH_THEME=" "$tmpdir/home_no_omz/.zshrc"' \
        "ZSH_THEME is NOT written when Oh My Zsh installation fails/is absent"

    # Under --yes without --remove-orphans, orphans must NOT be removed
    local cleanup_out
    cleanup_out=$(PATH="$tmpdir/bin:$PATH" XDG_CACHE_HOME="$tmpdir/cache" XDG_CONFIG_HOME="$tmpdir/config" bash -c '
        source "'"${SCRIPT_DIR}"'/lib/common.sh"
        source "'"${SCRIPT_DIR}"'/lib/system_setup.sh"
        is_installed() { [[ "$1" == "paccache" ]]; }
        sudo_run() { return 0; }
        pacman_run() { echo "PACMAN_REMOVED_ORPHANS"; return 0; }
        ASSUME_YES=true
        REMOVE_ORPHANS=false
        DRY_RUN=false
        wellarch_cleanup_system
    ')
    assert_false '[[ "$cleanup_out" == *"PACMAN_REMOVED_ORPHANS"* ]]' "--yes without --remove-orphans does not remove orphans"
    assert_true '[[ "$cleanup_out" == *"--remove-orphans"* ]]' "Cleanup hints --remove-orphans when skipped under --yes"

    rm -rf "$tmpdir"
}

test_script_syntax() {
    run_test "Script syntax validation (all .sh files)"
    local f
    for f in "${SCRIPT_DIR}/wellarch.sh" "${SCRIPT_DIR}/wellarch-remove.sh" "${SCRIPT_DIR}/install.sh" "${SCRIPT_DIR}"/lib/*.sh "${SCRIPT_DIR}"/tests/*.sh; do
        assert_true "bash -n \"$f\"" "$(basename "$f") has valid syntax"
    done
}

test_v16_defaults_and_fixes() {
    run_test "v16.0.0 defaults, package IDs, and regression checks"
    assert_true 'grep -q "dev.vencord.Vesktop" "${SCRIPT_DIR}/wellarch.sh"' "Vesktop uses dev.vencord.Vesktop"
    assert_true 'grep -q "SHELLY_PKG=\"shelly-bin\"" "${SCRIPT_DIR}/wellarch.sh"' "wellarch.sh initializes SHELLY_PKG"
    assert_true 'grep -q "SHELLY_PKG=" "${SCRIPT_DIR}/wellarch-remove.sh"' "wellarch-remove.sh initializes SHELLY_PKG"
    assert_true 'grep -q "SKIP_PAMAC=true" "${SCRIPT_DIR}/wellarch.sh"' "Pamac is optional (SKIP_PAMAC=true by default)"
    assert_true 'grep -q "\*\"pamac-aur\"\*)" "${SCRIPT_DIR}/wellarch.sh"' "pamac-aur menu case matches lowercase"
    assert_true 'grep -q "\-\-columns=application" "${SCRIPT_DIR}/lib/flatpak.sh"' "flatpak check uses --columns=application"
    assert_true 'grep -q "flatpak install --system --noninteractive -y" "${SCRIPT_DIR}/lib/flatpak.sh"' "flatpak install uses --system --noninteractive -y"
    assert_true 'declare -f is_amd_cpu >/dev/null 2>&1' "is_amd_cpu helper is defined"
}

test_cleanup_removed_modules() {
    run_test "Obsolete modules removed"
    assert_false '[[ -e "${SCRIPT_DIR}/lib/steps.sh" ]]' "Unused lib/steps.sh does not exist"
    assert_false '[[ -e "${SCRIPT_DIR}/lib/system.sh" ]]' "Redundant lib/system.sh does not exist"
}

test_removed_features() {
    run_test "Removed optional features"
    assert_false 'grep -Eq "ProtonPlus|protonplus|Papirus|papirus|Plymouth|plymouth|quiet splash|setup_plymouth|SKIP_PLYMOUTH" "${SCRIPT_DIR}/wellarch.sh"' \
        "Main installer does not install icons or modify boot animation"
}

test_vscode_package() {
    run_test "Visual Studio Code package"
    assert_true 'grep -q "install_pkg_preferred \"Visual Studio Code\" \"visual-studio-code-bin\"" "${SCRIPT_DIR}/lib/packages.sh"' \
        "Uses the official VS Code AUR package"
}

test_safe_mode_guard() {
    run_test "Safe mode removed"
    assert_false 'grep -Eq "SAFE_MODE|safe_mode_enabled|allow_destructive_action|--unsafe|--safe" "${SCRIPT_DIR}/wellarch.sh"' \
        "Main installer does not contain safe mode"
}

test_check_arch_linux_os_release() {
    run_test "check_arch_linux under set -euo pipefail (pure Arch, single quotes, exact token)"
    local tmpdir
    tmpdir=$(mktemp -d)
    cat > "$tmpdir/arch-os-release" << 'EOF'
NAME="Arch Linux"
PRETTY_NAME="Arch Linux"
ID='arch'
BUILD_ID=rolling
EOF
    cat > "$tmpdir/deriv-os-release" << 'EOF'
NAME="CachyOS Linux"
ID=cachyos
ID_LIKE='arch'
EOF
    cat > "$tmpdir/starch-os-release" << 'EOF'
NAME="Starch Linux"
ID=starch
ID_LIKE=starch
EOF
    cat > "$tmpdir/ubuntu-os-release" << 'EOF'
NAME="Ubuntu"
ID=ubuntu
ID_LIKE=debian
EOF

    assert_true 'WELLARCH_OS_RELEASE="$tmpdir/arch-os-release" bash -c "set -euo pipefail; set -o errtrace; trap \"exit 99\" ERR; source \"${SCRIPT_DIR}/lib/common.sh\"; check_arch_linux"' \
        "Pure Arch os-release (with single quotes, no ID_LIKE) succeeds under pipefail + errtrace"
    assert_true 'WELLARCH_OS_RELEASE="$tmpdir/deriv-os-release" ASSUME_YES=true bash -c "set -euo pipefail; set -o errtrace; trap \"exit 99\" ERR; source \"${SCRIPT_DIR}/lib/common.sh\"; check_arch_linux >/dev/null"' \
        "Arch derivative os-release succeeds with ASSUME_YES=true"
    assert_false 'WELLARCH_OS_RELEASE="$tmpdir/starch-os-release" bash -c "set -euo pipefail; source \"${SCRIPT_DIR}/lib/common.sh\"; check_arch_linux >/dev/null 2>&1"' \
        "Non-Arch ID_LIKE=starch is not falsely matched as arch"
    assert_false 'WELLARCH_OS_RELEASE="$tmpdir/ubuntu-os-release" bash -c "set -euo pipefail; source \"${SCRIPT_DIR}/lib/common.sh\"; check_arch_linux >/dev/null 2>&1"' \
        "Non-Arch os-release is rejected"

    rm -rf "$tmpdir"
}

main() {
    echo -e "${YELLOW}╔═══════════════════════════════════════════════════════════╗${NC}"
    echo -e "${YELLOW}║           WELLARCH Test Suite v${WELLARCH_VERSION}                     ║${NC}"
    echo -e "${YELLOW}╚═══════════════════════════════════════════════════════════╝${NC}"

    test_colors
    test_version
    test_is_installed
    test_log_level_and_set_e
    test_ifs_safe_logging_and_join
    test_show_progress_set_e
    test_dns_providers_and_resolver
    test_official_repo_list
    test_temp_dir
    test_backup_restore_and_cleanup
    test_config_paths
    test_safe_config_parser_and_save
    test_sudo_run_retry_order
    test_external_urls
    test_prompt_and_confirm
    test_menu_hardening
    test_bash_version_check
    test_cli_flags
    test_cli_precedence_and_dry_run_flow
    test_menu_tty_fallback
    test_install_sh_non_tty_and_symlinks
    test_remover_cli_and_awk
    test_dns_regressions
    test_system_setup_theme_and_orphans
    test_script_syntax
    test_v16_defaults_and_fixes
    test_cleanup_removed_modules
    test_removed_features
    test_vscode_package
    test_safe_mode_guard
    test_check_arch_linux_os_release

    echo ""
    echo -e "${YELLOW}═══════════════════════════════════════════════════════════${NC}"
    echo -e "Tests run:     $TESTS_RUN"
    echo -e "Tests passed:  ${GREEN}$TESTS_PASSED${NC}"
    echo -e "Tests skipped: ${YELLOW}$TESTS_SKIPPED${NC}"
    echo -e "Tests failed:  ${RED}$TESTS_FAILED${NC}"
    echo -e "${YELLOW}═══════════════════════════════════════════════════════════${NC}"

    if [[ $TESTS_FAILED -gt 0 ]]; then
        echo -e "\n${RED}Some tests failed!${NC}"
        exit 1
    else
        echo -e "\n${GREEN}All tests passed!${NC}"
        exit 0
    fi
}

main "$@"
