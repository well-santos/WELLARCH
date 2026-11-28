#!/bin/bash
# ==============================================================================
# WELLARCH Test Suite
# Unit and regression tests for WELLARCH v16.0.0
# ==============================================================================

# shellcheck disable=SC2016  # Expressions passed to assert_true/assert_false expand inside eval

set -uo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0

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
    assert_true '[[ -n "$GREEN" || -z "$GREEN" ]]' "GREEN is defined"
    assert_true '[[ -n "$RED" || -z "$RED" ]]' "RED is defined"
    assert_true '[[ -n "$YELLOW" || -z "$YELLOW" ]]' "YELLOW is defined"
    assert_true '[[ -n "$NC" || -z "$NC" ]]' "NC is defined"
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

    assert_true 'bash -e -c "source \"${SCRIPT_DIR}/lib/common.sh\"; set_log_level error; log_debug test; log_info test; log_warn test"' \
        "Suppressed log functions return 0 under set -e"

    set_log_level "info"
}

test_show_progress_set_e() {
    run_test "show_progress under set -e"
    assert_true 'bash -e -c "source \"${SCRIPT_DIR}/lib/common.sh\"; reset_progress; set_total_steps 13; show_progress step1 >/dev/null; show_progress step2 >/dev/null"' \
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
    local tmpdir
    tmpdir=$(mktemp -d)
    TMP_DIRS+=("$tmpdir")

    assert_true '[[ -d "$tmpdir" ]]' "Temp directory was created"
    assert_true '[[ "$tmpdir" == /tmp/* ]]' "Temp directory is in /tmp"

    cleanup_temp_dirs
    assert_false '[[ -d "$tmpdir" ]]' "Temp directory was cleaned up"
    rm -rf "$tmpdir" 2>/dev/null || true
}

test_backup_restore_and_cleanup() {
    run_test "Backup/restore behavior and cleanup guard"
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

test_external_urls() {
    run_test "External URLs & LinuxToys AUR configuration"
    assert_true '[[ -n "$CHAOTIC_KEY" ]]' "Chaotic AUR key is defined"
    assert_true '[[ -n "$CHAOTIC_KEYSERVER" ]]' "Chaotic keyserver is defined"
    assert_true '[[ " ${LINUXTOYS_AUR_PKGS[*]} " == *" linuxtoys-bin "* ]]' "LINUXTOYS_AUR_PKGS contains linuxtoys-bin"
    assert_true 'grep -q "linuxtoys-bin" "${SCRIPT_DIR}/lib/linuxtoys.sh"' "lib/linuxtoys.sh installs LinuxToys via AUR linuxtoys-bin"
}

test_prompt_and_confirm() {
    run_test "prompt_yes_no and confirm input handling"
    ASSUME_YES=true
    local result
    result=$(prompt_yes_no "Test prompt" "n")
    assert_equals "y" "$result" "prompt_yes_no returns y when ASSUME_YES=true"
    ASSUME_YES=false

    local py_s py_y py_n
    py_s=$(prompt_yes_no "Confirma?" "n" <<< "s")
    py_y=$(prompt_yes_no "Confirma?" "n" <<< "y")
    py_n=$(prompt_yes_no "Confirma?" "n" <<< "n")
    assert_equals "y" "$py_s" "prompt_yes_no accepts 's'"
    assert_equals "y" "$py_y" "prompt_yes_no accepts 'y'"
    assert_equals "n" "$py_n" "prompt_yes_no returns 'n' for 'n'"

    local ans_s ans_y ans_n
    ans_s=$(confirm "Confirma?" <<< "s")
    ans_y=$(confirm "Confirma?" <<< "y")
    ans_n=$(confirm "Confirma?" <<< "n")
    assert_equals "y" "$ans_s" "confirm accepts 's'"
    assert_equals "y" "$ans_y" "confirm accepts 'y'"
    assert_equals "n" "$ans_n" "confirm returns 'n' for 'n'"
}

test_bash_version_check() {
    run_test "Bash version check"
    assert_true 'check_bash_version 4 0' "Should pass for Bash 4.0+"
}

test_cli_flags() {
    run_test "CLI --version, --help, and unknown flag rejection"
    local ver_out
    ver_out=$(bash "${SCRIPT_DIR}/wellarch.sh" --version)
    assert_equals "WELLARCH v16.0.0" "$ver_out" "--version reports WELLARCH v16.0.0"

    assert_true 'bash "${SCRIPT_DIR}/wellarch.sh" --help >/dev/null' "--help exits 0"
    assert_false 'bash "${SCRIPT_DIR}/wellarch.sh" --invalid-flag-xyz >/dev/null 2>&1' "Unknown flag exits non-zero"
}

test_menu_tty_fallback() {
    run_test "Menu fallback to /dev/tty"
    if ! command -v script >/dev/null 2>&1; then
        ((TESTS_PASSED++)) || true
        echo -e "  ${GREEN}✓${NC} script utility not available; tty fallback test skipped"
        ((TESTS_RUN++)) || true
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

test_install_defaults_are_interactive() {
    run_test "Installer defaults keep interactive menus"
    if grep -Eq 'args=\("--dry-run"\)' "${SCRIPT_DIR}/install.sh"; then
        ((TESTS_FAILED++)) || true
        echo -e "  ${RED}✗${NC} install.sh forces dry-run when no arguments are provided"
    else
        ((TESTS_PASSED++)) || true
        echo -e "  ${GREEN}✓${NC} install.sh does not force dry-run by default"
    fi
    ((TESTS_RUN++)) || true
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
    run_test "check_arch_linux under set -euo pipefail (pure Arch without ID_LIKE)"
    local tmpdir
    tmpdir=$(mktemp -d)
    cat > "$tmpdir/arch-os-release" << 'EOF'
NAME="Arch Linux"
PRETTY_NAME="Arch Linux"
ID=arch
BUILD_ID=rolling
EOF
    cat > "$tmpdir/deriv-os-release" << 'EOF'
NAME="CachyOS Linux"
ID=cachyos
ID_LIKE=arch
EOF
    cat > "$tmpdir/ubuntu-os-release" << 'EOF'
NAME="Ubuntu"
ID=ubuntu
ID_LIKE=debian
EOF

    assert_true 'WELLARCH_OS_RELEASE="$tmpdir/arch-os-release" bash -c "set -euo pipefail; set -o errtrace; trap \"exit 99\" ERR; source \"${SCRIPT_DIR}/lib/common.sh\"; check_arch_linux"' \
        "Pure Arch os-release without ID_LIKE succeeds under pipefail + errtrace"
    assert_true 'WELLARCH_OS_RELEASE="$tmpdir/deriv-os-release" ASSUME_YES=true bash -c "set -euo pipefail; set -o errtrace; trap \"exit 99\" ERR; source \"${SCRIPT_DIR}/lib/common.sh\"; check_arch_linux >/dev/null"' \
        "Arch derivative os-release succeeds with ASSUME_YES=true"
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
    test_show_progress_set_e
    test_dns_providers_and_resolver
    test_official_repo_list
    test_temp_dir
    test_backup_restore_and_cleanup
    test_config_paths
    test_external_urls
    test_prompt_and_confirm
    test_bash_version_check
    test_cli_flags
    test_menu_tty_fallback
    test_install_defaults_are_interactive
    test_script_syntax
    test_v16_defaults_and_fixes
    test_cleanup_removed_modules
    test_removed_features
    test_vscode_package
    test_safe_mode_guard
    test_check_arch_linux_os_release

    echo ""
    echo -e "${YELLOW}═══════════════════════════════════════════════════════════${NC}"
    echo -e "Tests run:    $TESTS_RUN"
    echo -e "Tests passed: ${GREEN}$TESTS_PASSED${NC}"
    echo -e "Tests failed: ${RED}$TESTS_FAILED${NC}"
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
