#!/bin/bash
# ============================================================================
# Dry-run guard tests
# ============================================================================

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT

export XDG_CACHE_HOME="$TEST_DIR/cache"
export XDG_CONFIG_HOME="$TEST_DIR/config"
export WELLARCH_MANIFEST_FILE="$TEST_DIR/installed-manifest"

# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

if [[ "$WELLARCH_MANIFEST_FILE" != "$TEST_DIR/installed-manifest" ]]; then
    echo "Dry-run test setup failed: WELLARCH_MANIFEST_FILE override was ignored ($WELLARCH_MANIFEST_FILE)."
    exit 1
fi

DRY_RUN=true

sudo_run touch "$TEST_DIR/sudo-file"
sudo_run_retry "test command" touch "$TEST_DIR/retry-file"
pacman_run -S --needed fake-pkg --noconfirm

echo "original" > "$TEST_DIR/source-file"
backup_file "$TEST_DIR/source-file" "$TEST_DIR/source-file.bak"
record_installed_item pacman fake-pkg

if [[ -e "$TEST_DIR/sudo-file" || -e "$TEST_DIR/retry-file" ]]; then
    echo "Dry-run guard failed: a mutating command was executed."
    exit 1
fi

if [[ -e "$TEST_DIR/source-file.bak" ]]; then
    echo "Dry-run guard failed: backup_file created a backup during dry-run."
    exit 1
fi

if [[ -e "$TEST_DIR/installed-manifest" ]]; then
    echo "Dry-run guard failed: record_installed_item wrote to manifest during dry-run."
    exit 1
fi

# Verify non-dry-run DOES write to overridden manifest (guards against false positives)
DRY_RUN=false
record_installed_item pacman fake-pkg
if ! grep -Fqx "pacman|fake-pkg" "$TEST_DIR/installed-manifest" 2>/dev/null; then
    echo "Dry-run guard test failed: record_installed_item did not write to manifest when DRY_RUN=false."
    exit 1
fi

echo "Dry-run guards passed."
