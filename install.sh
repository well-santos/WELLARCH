#!/bin/bash
# ==============================================================================
# WELLARCH Installer v16.0.0
# Downloads and executes WELLARCH from GitHub
# Usage: curl -sSL https://raw.githubusercontent.com/well-santos/WELLARCH/main/install.sh | bash
# ==============================================================================

set -euo pipefail

# Colors
VERDE='\033[0;32m'
VERMELHO='\033[0;31m'
AMARELO='\033[1;33m'
AZUL='\033[0;36m'
NC='\033[0m'

if [ ! -t 1 ]; then
    VERDE=''
    VERMELHO=''
    AMARELO=''
    AZUL=''
    NC=''
fi

log_info() { echo -e "${AZUL}ℹ️  $*${NC}" >&2; }
log_error() { echo -e "${VERMELHO}❌ $*${NC}" >&2; }
log_success() { echo -e "${VERDE}✅ $*${NC}" >&2; }
log_warn() { echo -e "${AMARELO}⚠️  $*${NC}" >&2; }

# Configuration
GITHUB_REPO="well-santos/WELLARCH"
GITHUB_REF="${WELLARCH_REF:-${WELLARCH_COMMIT:-main}}"
GITHUB_RAW_URL="https://raw.githubusercontent.com/${GITHUB_REPO}/${GITHUB_REF}"
INSTALL_DIR="${WELLARCH_INSTALL_DIR:-$HOME/.local/wellarch}"
BIN_DIR="$HOME/.local/bin"

cleanup() {
    [[ -d "${TEMP_DIR:-}" ]] && rm -rf "$TEMP_DIR"
}
TEMP_DIR=$(mktemp -d)
trap cleanup EXIT INT TERM

show_banner() {
    echo -e "${AZUL}"
    cat << "EOF"
╔═══════════════════════════════════════════════════════════════╗
║                                                               ║
║            WELLARCH Installer v16.0.0                         ║
║   Automação e Otimização para Arch Linux                     ║
║                                                               ║
╚═══════════════════════════════════════════════════════════════╝
EOF
    echo -e "${NC}"
}

check_curl() {
    if ! command -v curl &>/dev/null; then
        log_error "curl não está instalado. Instale com: sudo pacman -S curl"
        exit 1
    fi
}

check_git() {
    if ! command -v git &>/dev/null; then
        log_warn "git não encontrado. Usando fallback de download..."
        return 1
    fi
    return 0
}

install_remover_copy() {
    local output_dir="$1"
    if [[ -f "$output_dir/wellarch-remove.sh" ]]; then
        mkdir -p "$BIN_DIR"
        cp "$output_dir/wellarch-remove.sh" "$BIN_DIR/wellarch-remove.sh"
        chmod +x "$BIN_DIR/wellarch-remove.sh"
    fi
}

download_with_curl() {
    local output_dir="$1"
    mkdir -p "$output_dir/lib"

    log_info "📥 Baixando WELLARCH de ${GITHUB_REPO} (${GITHUB_REF})..."

    if ! curl -fsSL --max-time 30 \
        -o "$output_dir/wellarch.sh" \
        "${GITHUB_RAW_URL}/wellarch.sh"; then
        log_error "Falha ao baixar wellarch.sh"
        return 1
    fi
    chmod +x "$output_dir/wellarch.sh"

    if curl -fsSL --max-time 30 \
        -o "$output_dir/wellarch-remove.sh" \
        "${GITHUB_RAW_URL}/wellarch-remove.sh"; then
        chmod +x "$output_dir/wellarch-remove.sh"
        install_remover_copy "$output_dir"
    fi

    local libs=(
        "common.sh"
        "menu.sh"
        "system.sh"
        "steps.sh"
        "aur.sh"
        "mirrors.sh"
        "flatpak.sh"
        "packages.sh"
        "dns.sh"
        "system_setup.sh"
        "linuxtoys.sh"
    )

    log_info "📦 Baixando bibliotecas..."
    local lib
    for lib in "${libs[@]}"; do
        if ! curl -fsSL --max-time 20 \
            -o "$output_dir/lib/$lib" \
            "${GITHUB_RAW_URL}/lib/$lib"; then
            log_error "Não foi possível baixar lib/$lib"
            return 1
        fi
    done
    chmod +x "$output_dir/lib"/*.sh 2>/dev/null || true

    log_success "Arquivos baixados para: $output_dir"
    return 0
}

download_with_git() {
    local output_dir="$1"

    log_info "📥 Baixando WELLARCH via git (${GITHUB_REF})..."

    mkdir -p "$output_dir"

    if [[ ! -d "$output_dir/.git" ]]; then
        git init -q "$output_dir" || return 1
    fi

    if git -C "$output_dir" remote get-url origin >/dev/null 2>&1; then
        git -C "$output_dir" remote set-url origin "https://github.com/${GITHUB_REPO}.git" || return 1
    else
        git -C "$output_dir" remote add origin "https://github.com/${GITHUB_REPO}.git" || return 1
    fi

    if git -C "$output_dir" fetch -q --depth 1 origin "$GITHUB_REF" && \
        git -C "$output_dir" checkout -q -f --detach FETCH_HEAD; then
        log_success "Repositório sincronizado com sucesso"
        chmod +x "$output_dir/wellarch.sh" "$output_dir/wellarch-remove.sh" 2>/dev/null || true
        chmod +x "$output_dir/lib"/*.sh 2>/dev/null || true
        install_remover_copy "$output_dir"
        return 0
    fi

    return 1
}

main() {
    show_banner
    check_curl

    local has_tty=false
    if [ -t 0 ] || ( : < /dev/tty ) 2>/dev/null; then
        has_tty=true
    fi

    if [[ "$has_tty" != true ]]; then
        log_error "Ambiente sem TTY. Abra um terminal interativo."
        exit 1
    fi

    local skip_download=false
    if [[ -f "$INSTALL_DIR/wellarch.sh" && -d "$INSTALL_DIR/lib" ]]; then
        log_info "WELLARCH já existe em: $INSTALL_DIR"
        local reply=""
        if [ ! -t 0 ] && ( : < /dev/tty ) 2>/dev/null; then
            read -r -p "Atualizar? (s/n) [s]: " reply < /dev/tty
        else
            read -r -p "Atualizar? (s/n) [s]: " reply
        fi
        reply="${reply:-s}"
        if [[ ! "$reply" =~ ^[SsYy]$ ]]; then
            log_info "Usando instalação existente..."
            skip_download=true
        fi
    fi

    if [[ "$skip_download" != true ]]; then
        if check_git; then
            if ! download_with_git "$INSTALL_DIR"; then
                log_warn "Falha ao baixar via git, tentando curl..."
                download_with_curl "$INSTALL_DIR" || exit 1
            fi
        else
            download_with_curl "$INSTALL_DIR" || exit 1
        fi
    fi

    if [[ ! -f "$INSTALL_DIR/wellarch.sh" ]]; then
        log_error "wellarch.sh não encontrado em $INSTALL_DIR"
        exit 1
    fi

    if [[ ! -d "$INSTALL_DIR/lib" || ! -f "$INSTALL_DIR/lib/common.sh" ]]; then
        log_error "pasta lib/ ou lib/common.sh não encontrada em $INSTALL_DIR"
        exit 1
    fi

    local required_lib
    for required_lib in common.sh menu.sh system.sh steps.sh aur.sh mirrors.sh flatpak.sh packages.sh dns.sh system_setup.sh linuxtoys.sh; do
        if [[ ! -s "$INSTALL_DIR/lib/$required_lib" ]]; then
            log_error "Biblioteca obrigatória ausente ou vazia: lib/$required_lib"
            exit 1
        fi
    done

    log_success "Estrutura validada"
    echo ""

    local args=("$@")
    if [[ ${#args[@]} -eq 0 ]]; then
        log_info "💡 Dica: use 'wellarch --help' para ver opções"
        log_info "🚀 Executando WELLARCH v16.0.0 em modo interativo..."
    else
        log_info "🚀 Executando WELLARCH v16.0.0..."
    fi
    echo ""

    export WELLARCH_LIB_DIR="$INSTALL_DIR/lib"
    cd "$INSTALL_DIR"

    local exit_code=0
    if [ ! -t 0 ] && ( : < /dev/tty ) 2>/dev/null; then
        bash wellarch.sh "${args[@]}" < /dev/tty || exit_code=$?
    else
        bash wellarch.sh "${args[@]}" || exit_code=$?
    fi

    echo ""
    if [[ $exit_code -eq 0 ]]; then
        log_success "WELLARCH finalizado com sucesso!"
        log_info "📍 Instalação em: $INSTALL_DIR"
        log_info "💡 Próximas execuções: WELLARCH_LIB_DIR=$INSTALL_DIR/lib bash $INSTALL_DIR/wellarch.sh"
    else
        log_error "WELLARCH terminou com erros (código: $exit_code)"
    fi

    exit "$exit_code"
}

main "$@"
