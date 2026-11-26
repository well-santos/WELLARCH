#!/bin/bash
# ============================================================================
# Dry-run guard tests
# ============================================================================

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT

export WELLARCH_MANIFEST_FILE="$TEST_DIR/installed-manifest"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

DRY_RUN=true

sudo_run touch "$TEST_DIR/sudo-file"
sudo_run_retry "test command" touch "$TEST_DIR/retry-file"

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

echo "Dry-run guards passed."
