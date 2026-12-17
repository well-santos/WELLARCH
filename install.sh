#!/bin/bash
# ==============================================================================
# WELLARCH Installer v16.1.0
# Downloads and executes WELLARCH from GitHub
# Usage: curl -sSL https://raw.githubusercontent.com/well-santos/WELLARCH/main/install.sh | bash
# ==============================================================================

set -euo pipefail

readonly VERSION="16.1.0"

# Colors for stdout (banner) and stderr (logs)
if [[ -t 1 ]]; then
    BANNER_AZUL='\033[0;36m'
    BANNER_NC='\033[0m'
else
    BANNER_AZUL=''
    BANNER_NC=''
fi

if [[ -t 2 ]]; then
    VERDE='\033[0;32m'
    VERMELHO='\033[0;31m'
    AMARELO='\033[1;33m'
    AZUL='\033[0;36m'
    NC='\033[0m'
else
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
BIN_DIR="${WELLARCH_BIN_DIR:-$HOME/.local/bin}"

show_banner() {
    echo -e "${BANNER_AZUL}"
    cat <<EOF
╔═══════════════════════════════════════════════════════════════╗
║                                                               ║
║            WELLARCH Installer v${VERSION}                         ║
║   Automação e Otimização para Arch Linux                      ║
║                                                               ║
╚═══════════════════════════════════════════════════════════════╝
EOF
    echo -e "${BANNER_NC}"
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

install_bin_links() {
    local output_dir="$1"
    mkdir -p "$BIN_DIR"
    if [[ -f "$output_dir/wellarch.sh" ]]; then
        ln -sfn "$output_dir/wellarch.sh" "$BIN_DIR/wellarch"
    fi
    if [[ -f "$output_dir/wellarch-remove.sh" ]]; then
        ln -sfn "$output_dir/wellarch-remove.sh" "$BIN_DIR/wellarch-remove.sh"
    fi
    if [[ ":${PATH}:" != *":${BIN_DIR}:"* ]]; then
        log_warn "${BIN_DIR} não está no seu PATH. Adicione ao shell: export PATH=\"\$HOME/.local/bin:\$PATH\""
    fi
}

download_with_curl() {
    local output_dir="$1"
    check_curl

    local staging_dir
    staging_dir=$(mktemp -d)
    mkdir -p "$staging_dir/lib"

    log_info "📥 Baixando WELLARCH de ${GITHUB_REPO} (${GITHUB_REF})..."

    if ! curl -fsSL --connect-timeout 10 --max-time 30 --retry 2 \
        -o "$staging_dir/wellarch.sh" \
        "${GITHUB_RAW_URL}/wellarch.sh"; then
        rm -rf -- "$staging_dir"
        log_error "Falha ao baixar wellarch.sh"
        return 1
    fi

    if ! curl -fsSL --connect-timeout 10 --max-time 30 --retry 2 \
        -o "$staging_dir/wellarch-remove.sh" \
        "${GITHUB_RAW_URL}/wellarch-remove.sh"; then
        log_warn "Não foi possível baixar wellarch-remove.sh (continuando sem o removedor)."
        rm -f -- "$staging_dir/wellarch-remove.sh"
    fi

    local libs=(
        "common.sh"
        "menu.sh"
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
        if ! curl -fsSL --connect-timeout 10 --max-time 30 --retry 2 \
            -o "$staging_dir/lib/$lib" \
            "${GITHUB_RAW_URL}/lib/$lib"; then
            rm -rf -- "$staging_dir"
            log_error "Não foi possível baixar lib/$lib"
            return 1
        fi
    done

    mkdir -p "$output_dir/lib"
    cp "$staging_dir/wellarch.sh" "$output_dir/wellarch.sh"
    chmod +x "$output_dir/wellarch.sh"
    if [[ -f "$staging_dir/wellarch-remove.sh" ]]; then
        cp "$staging_dir/wellarch-remove.sh" "$output_dir/wellarch-remove.sh"
        chmod +x "$output_dir/wellarch-remove.sh"
    fi
    cp "$staging_dir/lib"/*.sh "$output_dir/lib/"
    chmod 644 "$output_dir/lib"/*.sh 2>/dev/null || true
    rm -rf -- "$staging_dir"

    install_bin_links "$output_dir"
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
        chmod 644 "$output_dir/lib"/*.sh 2>/dev/null || true
        install_bin_links "$output_dir"
        return 0
    fi

    return 1
}

main() {
    local args=("$@")
    local assume_yes=false
    local non_interactive=false
    local info_only=false
    local arg

    for arg in ${args[@]+"${args[@]}"}; do
        case "$arg" in
            --yes | -y)        assume_yes=true ;;
            --non-interactive) non_interactive=true ;;
            --help | -h | --version) info_only=true ;;
        esac
    done

    if [[ "$info_only" != true && "$EUID" -eq 0 ]]; then
        log_error "Não execute como root. Execute como usuário comum (o script solicitará sudo quando necessário)."
        exit 1
    fi

    if [[ "$info_only" != true ]]; then
        show_banner
    fi

    local has_tty=false
    if [[ -t 0 ]] || ( : < /dev/tty ) 2>/dev/null; then
        has_tty=true
    fi

    if [[ "$has_tty" != true && "$assume_yes" != true && "$non_interactive" != true && "$info_only" != true ]]; then
        log_error "Ambiente sem TTY. Abra um terminal interativo ou use --yes --non-interactive."
        exit 1
    fi

    local skip_download=false
    if [[ -f "$INSTALL_DIR/wellarch.sh" && -d "$INSTALL_DIR/lib" ]]; then
        if [[ "$info_only" == true ]]; then
            skip_download=true
        elif [[ "$assume_yes" == true || "$non_interactive" == true ]]; then
            log_info "WELLARCH já existe em: $INSTALL_DIR — atualizando automaticamente..."
        else
            log_info "WELLARCH já existe em: $INSTALL_DIR"
            local reply=""
            if [[ ! -t 0 ]] && ( : < /dev/tty ) 2>/dev/null; then
                read -r -p "Atualizar? (s/n) [s]: " reply < /dev/tty || reply=""
            else
                read -r -p "Atualizar? (s/n) [s]: " reply || reply=""
            fi
            reply="${reply:-s}"
            if [[ ! "${reply,,}" =~ ^(s|sim|y|yes)$ ]]; then
                log_info "Usando instalação existente..."
                skip_download=true
            fi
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
    else
        install_bin_links "$INSTALL_DIR"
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
    for required_lib in common.sh menu.sh aur.sh mirrors.sh flatpak.sh packages.sh dns.sh system_setup.sh linuxtoys.sh; do
        if [[ ! -s "$INSTALL_DIR/lib/$required_lib" ]]; then
            log_error "Biblioteca obrigatória ausente ou vazia: lib/$required_lib"
            exit 1
        fi
    done

    if [[ "$info_only" != true ]]; then
        log_success "Estrutura validada"
        echo ""
        if [[ ${#args[@]} -eq 0 ]]; then
            log_info "💡 Dica: use 'wellarch --help' para ver opções"
            log_info "🚀 Executando WELLARCH v${VERSION} em modo interativo..."
        else
            log_info "🚀 Executando WELLARCH v${VERSION}..."
        fi
        echo ""
    fi

    export WELLARCH_LIB_DIR="$INSTALL_DIR/lib"

    local exit_code=0
    if [[ ! -t 0 && "$assume_yes" != true && "$non_interactive" != true && "$info_only" != true ]] && ( : < /dev/tty ) 2>/dev/null; then
        bash "$INSTALL_DIR/wellarch.sh" ${args[@]+"${args[@]}"} < /dev/tty || exit_code=$?
    else
        bash "$INSTALL_DIR/wellarch.sh" ${args[@]+"${args[@]}"} || exit_code=$?
    fi

    if [[ "$info_only" != true ]]; then
        echo ""
        if [[ $exit_code -eq 0 ]]; then
            log_success "WELLARCH finalizado com sucesso!"
            log_info "📍 Instalação em: $INSTALL_DIR"
            if [[ ":${PATH}:" == *":${BIN_DIR}:"* ]]; then
                log_info "💡 Próximas execuções: wellarch --help"
            else
                log_info "💡 Próximas execuções: $BIN_DIR/wellarch --help"
            fi
        else
            log_error "WELLARCH terminou com erros (código: $exit_code)"
        fi
    fi

    exit "$exit_code"
}

main "$@"
