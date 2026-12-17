#!/bin/bash
# ==============================================================================
# WELLARCH - Automação e Otimização para Arch Linux
# Version: 16.1.0
# ==============================================================================

set -euo pipefail
set -o errtrace
IFS=$'\n\t'

SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" ]]; then
    SCRIPT_PATH="${BASH_SOURCE[0]}"
    if command -v readlink >/dev/null 2>&1; then
        SCRIPT_PATH="$(readlink -f "$SCRIPT_PATH" 2>/dev/null || printf '%s' "$SCRIPT_PATH")"
    fi
    SCRIPT_DIR="$(cd -- "$(dirname -- "$SCRIPT_PATH")" && pwd)"
fi

# Find lib directory (support multiple installation locations)
LIB_DIR="${WELLARCH_LIB_DIR:-}"
if [[ -z "$LIB_DIR" ]]; then
    LIB_CANDIDATES=()
    if [[ -n "$SCRIPT_DIR" ]]; then
        LIB_CANDIDATES+=("${SCRIPT_DIR}/lib" "$(dirname "$SCRIPT_DIR")/lib")
    fi
    LIB_CANDIDATES+=(
        "$HOME/.local/lib/wellarch"
        "$HOME/.local/wellarch/lib"
        "/usr/local/lib/wellarch"
        "/usr/lib/wellarch"
    )
    for candidate in "${LIB_CANDIDATES[@]}"; do
        if [[ -d "$candidate" && -f "$candidate/common.sh" ]]; then
            LIB_DIR="$candidate"
            break
        fi
    done
fi

if [[ -z "$LIB_DIR" || ! -f "${LIB_DIR}/common.sh" ]]; then
    echo "❌ Erro: biblioteca principal lib/common.sh não encontrada." >&2
    echo "SCRIPT_DIR: ${SCRIPT_DIR:-indefinido}" >&2
    echo "Dica: execute a partir do diretório do repositório ou defina WELLARCH_LIB_DIR=/caminho/lib" >&2
    exit 127
fi

# shellcheck source=lib/common.sh
source "${LIB_DIR}/common.sh"

for lib_file in \
    "${LIB_DIR}/menu.sh" \
    "${LIB_DIR}/mirrors.sh" \
    "${LIB_DIR}/aur.sh" \
    "${LIB_DIR}/flatpak.sh" \
    "${LIB_DIR}/packages.sh" \
    "${LIB_DIR}/linuxtoys.sh" \
    "${LIB_DIR}/dns.sh" \
    "${LIB_DIR}/system_setup.sh"; do
    if [[ ! -f "$lib_file" ]]; then
        echo "❌ Erro: biblioteca obrigatória não encontrada: $lib_file" >&2
        exit 127
    fi
    # shellcheck source=/dev/null
    source "$lib_file"
done

check_bash_version 4 0

VERSION="${WELLARCH_VERSION}"
LOGFILE="${WELLARCH_LOG_FILE}"

# Configurações gerais
VERBOSE=false
LOG_LEVEL="info"
# shellcheck disable=SC2034  # Usada em lib/flatpak.sh
DOWNLOAD_TIMEOUT_EXPLICIT=false
if [[ -n "${DOWNLOAD_TIMEOUT:-}" ]]; then
    # shellcheck disable=SC2034  # Usada em lib/flatpak.sh
    DOWNLOAD_TIMEOUT_EXPLICIT=true
fi
DOWNLOAD_TIMEOUT="${DOWNLOAD_TIMEOUT:-300}"
DOWNLOAD_RETRIES="${DOWNLOAD_RETRIES:-3}"
DOWNLOAD_BACKOFF="${DOWNLOAD_BACKOFF:-3}"
NON_INTERACTIVE=false
SKIP_RESOLV_CONF=false
POST_CHECK=false
REMOVE_ORPHANS=false
SYSTEM_UPDATED=false
WELLARCH_SUCCEEDED=false
WELLARCH_ENV_PRECHECKED=false
CLI_LOG_LEVEL_SET=false
CONFIG_LOG_LEVEL_SET=false
# shellcheck disable=SC2034  # Usadas em lib/system_setup.sh
CLI_ZSH_THEME_SET=false
# shellcheck disable=SC2034  # Usadas em lib/system_setup.sh
CONFIG_ZSH_THEME_SET=false

SKIPPED_STEPS=()

add_skipped_step() {
    local step="$1"
    SKIPPED_STEPS+=("$step")
}

install_pkg_preferred() {
    local display_name="$1"
    shift
    local candidates=("$@")
    local pkg repo
    local helper="${AUR_HELPER:-paru}"

    if [[ ${#candidates[@]} -eq 0 ]]; then
        return 0
    fi

    for pkg in "${candidates[@]}"; do
        if is_pkg_installed "$pkg"; then
            echo "✅ $display_name ($pkg) já está instalado. Pulando."
            return 0
        fi
    done

    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo -e "${AMARELO}(dry-run) instalaria $display_name (${candidates[0]})${NC}"
        return 0
    fi

    for pkg in "${candidates[@]}"; do
        repo=$(get_official_repo "$pkg" || true)
        if [[ -n "$repo" ]]; then
            if pacman_run -S --needed "${repo}/$pkg" --noconfirm; then
                echo -e "${VERDE}✅ $display_name instalado (${pkg})!${NC}"
                INSTALLED_PACKAGES+=("$display_name")
                record_installed_item pacman "$pkg"
                return 0
            fi
        fi
    done

    for pkg in "${candidates[@]}"; do
        if is_chaotic_pkg "$pkg"; then
            if pacman_run -S --needed "chaotic-aur/$pkg" --noconfirm; then
                echo -e "${VERDE}✅ $display_name instalado (${pkg}) via Chaotic AUR!${NC}"
                INSTALLED_PACKAGES+=("$display_name")
                record_installed_item pacman "$pkg"
                return 0
            fi
        fi
    done

    if is_installed "$helper"; then
        ensure_base_devel
        local -a helper_flags=(-S --needed --noconfirm)
        case "${helper##*/}" in
            paru) helper_flags+=(--skipreview) ;;
            yay)  helper_flags+=(--answerdiff None --answerclean None) ;;
        esac
        for pkg in "${candidates[@]}"; do
            if try_cmd "$helper" "${helper_flags[@]}" "$pkg"; then
                echo -e "${VERDE}✅ $display_name instalado (${pkg}) via AUR!${NC}"
                INSTALLED_PACKAGES+=("$display_name")
                record_installed_item pacman "$pkg"
                return 0
            fi
        done
    fi

    echo -e "${VERMELHO}❌ Falha ao instalar $display_name (veja o log em ${LOGFILE:-$WELLARCH_LOG_FILE}).${NC}"
    FAILED_ITEMS+=("$display_name")
    return 1
}

# shellcheck disable=SC2317,SC2329
on_err() {
    local src="${1:-?}"
    local func="${2:-main}"
    local line="${3:-${BASH_LINENO[0]:-?}}"
    local exit_code="${4:-$?}"
    echo -e "${VERMELHO}❌ Erro em ${src}:${line} (${func}, exit ${exit_code}).${NC}" >&2
}

# shellcheck disable=SC2317,SC2329
cleanup() {
    local exit_code=$?
    stop_active_child
    stop_sudo_keepalive
    cleanup_temp_dirs

    # Restaura backups apenas em caso de falha/interrupção; nunca em saída bem-sucedida
    if [[ "${WELLARCH_SUCCEEDED:-false}" != true && "$exit_code" -ne 0 ]]; then
        restore_backups
    fi
}

trap 'on_err "${BASH_SOURCE[0]:-?}" "${FUNCNAME[0]:-main}" ${LINENO} $?' ERR
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# shellcheck disable=SC2317,SC2329
ensure_base_devel() {
    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo "(dry-run) verificaria dependências de compilação"
        return 0
    fi

    if ! is_pkg_installed base-devel; then
        echo "🔧 Instalando base-devel (dependências de compilação)..."
        pacman_run -S --needed base-devel --noconfirm
        log_to_file "base-devel instalado"
    else
        log_to_file "base-devel já presente"
    fi
    if ! is_installed git; then
        pacman_run -S --needed git --noconfirm
    fi
}

# Arrays de rastreamento
INSTALLED_PACKAGES=()
INSTALLED_FLATPAKS=()
FAILED_ITEMS=()

# Padrões de configuração
AUR_HELPER="paru"
SHELLY_PKG="shelly-bin"
PAMAC_PKG="pamac-all"
DNS_PROVIDER="cloudflare"
DNS_SERVERS=""
MIRROR_COUNTRIES="Brazil"
WELLARCH_ZSH_THEME="duellj"
SELECTED_APPS=()

# Argumentos e flags de skip
DRY_RUN=false
ASSUME_YES=false
FORCE_RESOLV_LOCK=false
SKIP_UPDATE=false
SKIP_MIRRORS=false
SKIP_CHAOTIC=false
SKIP_FLATPAK=false
SKIP_SHELLY=false
SKIP_PAMAC=true
SKIP_EXTRAS=false
SKIP_LINUXTOYS=false
SKIP_DNS=false
SKIP_SHELL=false
SKIP_CLEANUP=false
SKIP_GPU=false
RESTART_SYSTEM=false
SAVE_CONFIG=false
CONFIG_FILE=""
CONFIG_LOADED=false

CLI_SKIP_SHELLY=false
CLI_SKIP_PAMAC=false

show_help() {
    cat <<EOF
${AZUL}WELLARCH v${VERSION} - Automação para Arch Linux${NC}

${AMARELO}USO:${NC}
  $0 [OPÇÕES]

${AMARELO}OPÇÕES GERAIS:${NC}
  --dry-run                Simula execução sem fazer alterações
  --verbose                Ativa mensagens de debug e saída detalhada
  --log-level NIVEL        Define nível de log (debug|info|warn|error)
  --download-timeout SEG   Timeout de downloads em segundos (0 desativa; Flatpak usa padrão 900s se omitido)
  --download-retries N     Número de tentativas para downloads (>= 1)
  --non-interactive        Evita prompts (use com --yes)
  --version                Exibe versão do script
  --yes, -y                Assume respostas automáticas (órfãos exigem --remove-orphans)
  --remove-orphans         Remove pacotes órfãos na etapa de limpeza sem perguntar
  --mirror-countries LISTA Países para o reflector (ex.: "Brazil,United States")
  --zsh-theme TEMA         Define o tema do Oh My Zsh (padrão: duellj)
  --force-resolv-lock      Trava /etc/resolv.conf com chattr +i (sem systemd-resolved)
  --skip-resolv-conf       Não sobrescreve /etc/resolv.conf
  --post-check             Executa verificação pós-instalação
  --config ARQUIVO         Carrega configuração de arquivo (flags da CLI têm prioridade)
  --save-config            Salva configurações atuais para arquivo
  --uninstall [OPÇÕES]     Executa script de desinstalação (repassa opções extras)
  --help, -h               Exibe este menu de ajuda

${AMARELO}OPÇÕES DE SKIP (pular etapas):${NC}
  --skip-mirrors           Pula otimização de mirrors (reflector)
  --skip-update            Pula atualização do sistema (pacman -Syu)
  --skip-gpu               Pula detecção de GPU e microcode (Intel/AMD)
  --skip-chaotic           Pula configuração do Chaotic AUR
  --skip-flatpak           Pula instalação de Flatpak e apps
  --skip-shelly            Pula instalação do Shelly (padrão ativo)
  --skip-pamac             Pula instalação do Pamac (opcional)
  --skip-extras            Pula apps e temas essenciais
  --skip-linuxtoys         Pula instalação do LinuxToys (AUR)
  --skip-dns               Pula configuração de DNS
  --skip-shell             Pula configuração do Zsh / Oh My Zsh
  --skip-cleanup           Pula limpeza do sistema

${AMARELO}EXEMPLOS:${NC}
  $0
  $0 --yes
  $0 --config ~/.config/wellarch/config --yes
  $0 --skip-dns --skip-flatpak
  $0 --dry-run --yes

${AMARELO}DESINSTALAÇÃO:${NC}
  $0 --uninstall
  ./wellarch-remove.sh
EOF
}

# Passagem 1: opções imediatas (--help, --version, --uninstall) e coleta de --config
RAW_ARGS=("$@")
CONFIG_FILES=()
UNINSTALL_MODE=false
UNINSTALL_ARGS=()

idx=0
while ((idx < ${#RAW_ARGS[@]})); do
    arg="${RAW_ARGS[$idx]}"
    case "$arg" in
        --help | -h)
            if [[ "$UNINSTALL_MODE" == true ]]; then
                UNINSTALL_ARGS+=("$arg")
                idx=$((idx + 1))
            else
                show_help
                exit 0
            fi
            ;;
        --version)
            if [[ "$UNINSTALL_MODE" == true ]]; then
                UNINSTALL_ARGS+=("$arg")
                idx=$((idx + 1))
            else
                echo -e "WELLARCH v${VERSION}"
                exit 0
            fi
            ;;
        --uninstall)
            UNINSTALL_MODE=true
            idx=$((idx + 1))
            ;;
        --config)
            if [[ "$UNINSTALL_MODE" == true ]]; then
                UNINSTALL_ARGS+=("$arg")
                idx=$((idx + 1))
                continue
            fi
            next_idx=$((idx + 1))
            if ((next_idx >= ${#RAW_ARGS[@]})) || [[ -z "${RAW_ARGS[$next_idx]}" ]]; then
                echo -e "${VERMELHO}❌ --config requer um caminho para arquivo.${NC}" >&2
                exit 1
            fi
            cfg_path="${RAW_ARGS[$next_idx]}"
            if [[ ! -f "$cfg_path" ]]; then
                echo -e "${VERMELHO}❌ Arquivo de configuração não encontrado: $cfg_path${NC}" >&2
                exit 1
            fi
            CONFIG_FILES+=("$cfg_path")
            CONFIG_FILE="$cfg_path"
            idx=$((idx + 2))
            ;;
        --log-level | --download-timeout | --download-retries | --mirror-countries | --mirror-country | --zsh-theme)
            if [[ "$UNINSTALL_MODE" == true ]]; then
                UNINSTALL_ARGS+=("$arg")
                idx=$((idx + 1))
            else
                idx=$((idx + 2))
            fi
            ;;
        *)
            if [[ "$UNINSTALL_MODE" == true ]]; then
                UNINSTALL_ARGS+=("$arg")
            fi
            idx=$((idx + 1))
            ;;
    esac
done

if [[ "$UNINSTALL_MODE" == true ]]; then
    remover_script=""
    for candidate in \
        "${SCRIPT_DIR:+${SCRIPT_DIR}/wellarch-remove.sh}" \
        "$HOME/.local/bin/wellarch-remove.sh" \
        "/usr/local/bin/wellarch-remove.sh"; do
        if [[ -n "$candidate" && -f "$candidate" ]]; then
            remover_script="$candidate"
            break
        fi
    done
    if [[ -n "$remover_script" ]]; then
        exec bash "$remover_script" ${UNINSTALL_ARGS[@]+"${UNINSTALL_ARGS[@]}"}
    else
        echo -e "${VERMELHO}❌ Script de desinstalação não encontrado.${NC}" >&2
        echo "Baixe de: https://github.com/well-santos/WELLARCH" >&2
        exit 1
    fi
fi

# Carrega configurações de ambiente e de arquivos --config antes das flags CLI
if [[ -n "${WELLARCH_CONFIG:-}" ]]; then
    if [[ ! -f "$WELLARCH_CONFIG" ]]; then
        echo -e "${VERMELHO}❌ Arquivo WELLARCH_CONFIG não encontrado: $WELLARCH_CONFIG${NC}" >&2
        exit 1
    fi
    load_config_file "$WELLARCH_CONFIG" || exit 1
    CONFIG_LOADED=true
    if [[ -z "$CONFIG_FILE" ]]; then
        CONFIG_FILE="$WELLARCH_CONFIG"
    fi
fi

for cfg_path in "${CONFIG_FILES[@]}"; do
    load_config_file "$cfg_path" || exit 1
    CONFIG_LOADED=true
    echo -e "${AZUL}📄 Configuração carregada de $cfg_path${NC}"
done

# Passagem 2: aplica flags CLI (sempre sobrescrevem o arquivo de configuração)
while [[ $# -gt 0 ]]; do
    case "${1-}" in
    --config)
        shift 2
        ;;
    --save-config)
        SAVE_CONFIG=true
        shift
        ;;
    --dry-run)
        DRY_RUN=true
        shift
        ;;
    --yes | -y)
        ASSUME_YES=true
        shift
        ;;
    --verbose)
        VERBOSE=true
        shift
        ;;
    --log-level)
        if [[ -z "${2-}" ]]; then
            echo -e "${VERMELHO}❌ --log-level requer um valor (debug|info|warn|error).${NC}" >&2
            exit 1
        fi
        LOG_LEVEL="$2"
        set_log_level "$LOG_LEVEL" || exit 1
        CLI_LOG_LEVEL_SET=true
        shift 2
        ;;
    --download-timeout)
        if [[ -z "${2-}" || ! "${2-}" =~ ^[0-9]+$ ]]; then
            echo -e "${VERMELHO}❌ --download-timeout requer um número (segundos >= 0).${NC}" >&2
            exit 1
        fi
        DOWNLOAD_TIMEOUT="$2"
        # shellcheck disable=SC2034  # Usada em lib/flatpak.sh
        DOWNLOAD_TIMEOUT_EXPLICIT=true
        shift 2
        ;;
    --download-retries)
        if [[ -z "${2-}" || ! "${2-}" =~ ^[0-9]+$ || $((10#${2})) -lt 1 ]]; then
            echo -e "${VERMELHO}❌ --download-retries requer um número inteiro >= 1.${NC}" >&2
            exit 1
        fi
        DOWNLOAD_RETRIES="$2"
        shift 2
        ;;
    --mirror-countries | --mirror-country)
        if [[ -z "${2-}" ]]; then
            echo -e "${VERMELHO}❌ --mirror-countries requer uma lista de países (ex.: \"Brazil,United States\").${NC}" >&2
            exit 1
        fi
        MIRROR_COUNTRIES="$2"
        shift 2
        ;;
    --zsh-theme)
        if [[ -z "${2-}" ]]; then
            echo -e "${VERMELHO}❌ --zsh-theme requer o nome do tema do Oh My Zsh.${NC}" >&2
            exit 1
        fi
        WELLARCH_ZSH_THEME="$2"
        # shellcheck disable=SC2034  # Usada em lib/system_setup.sh
        CLI_ZSH_THEME_SET=true
        shift 2
        ;;
    --remove-orphans)
        REMOVE_ORPHANS=true
        shift
        ;;
    --non-interactive)
        NON_INTERACTIVE=true
        shift
        ;;
    --force-resolv-lock)
        FORCE_RESOLV_LOCK=true
        shift
        ;;
    --skip-resolv-conf)
        SKIP_RESOLV_CONF=true
        shift
        ;;
    --skip-update)
        SKIP_UPDATE=true
        shift
        ;;
    --skip-mirrors)
        SKIP_MIRRORS=true
        shift
        ;;
    --skip-chaotic)
        SKIP_CHAOTIC=true
        shift
        ;;
    --skip-flatpak)
        SKIP_FLATPAK=true
        shift
        ;;
    --skip-shelly)
        SKIP_SHELLY=true
        CLI_SKIP_SHELLY=true
        shift
        ;;
    --skip-pamac)
        SKIP_PAMAC=true
        CLI_SKIP_PAMAC=true
        shift
        ;;
    --skip-extras)
        SKIP_EXTRAS=true
        shift
        ;;
    --skip-linuxtoys)
        SKIP_LINUXTOYS=true
        shift
        ;;
    --skip-dns)
        SKIP_DNS=true
        shift
        ;;
    --skip-shell)
        SKIP_SHELL=true
        shift
        ;;
    --skip-cleanup)
        SKIP_CLEANUP=true
        shift
        ;;
    --skip-gpu)
        SKIP_GPU=true
        shift
        ;;
    --post-check)
        POST_CHECK=true
        shift
        ;;
    *)
        echo -e "${VERMELHO}❌ Opção desconhecida: ${1}${NC}" >&2
        echo "Use '$0 --help' para ver as opções disponíveis." >&2
        exit 1
        ;;
    esac
done

if [[ "$VERBOSE" == true && "$CLI_LOG_LEVEL_SET" != true && "$CONFIG_LOG_LEVEL_SET" != true ]]; then
    LOG_LEVEL="debug"
fi

validate_config || exit 1

if [[ "$NON_INTERACTIVE" == true && "$ASSUME_YES" != true ]]; then
    log_error "❌ --non-interactive requer --yes para evitar prompts."
    exit 1
fi

if [[ -z "${DNS_SERVERS:-}" ]]; then
    resolve_dns_servers "$DNS_PROVIDER" || true
fi

# Validações iniciais de ambiente antes dos menus interativos
check_not_root
check_arch_linux
WELLARCH_ENV_PRECHECKED=true

# ==============================================================================
# PREPARAÇÃO VISUAL
# ==============================================================================
if [[ -t 1 ]]; then
    clear
fi
echo -e "${AZUL}"
cat <<EOF
╔═══════════════════════════════════════════════════════════════════════════╗
║                                                                           ║
║   ██╗    ██╗███████╗██╗     ██╗      █████╗ ██████╗  ██████╗██╗  ██╗      ║
║   ██║    ██║██╔════╝██║     ██║     ██╔══██╗██╔══██╗██╔════╝██║  ██║      ║
║   ██║ █╗ ██║█████╗  ██║     ██║     ███████║██████╔╝██║     ███████║      ║
║   ██║███╗██║██╔══╝  ██║     ██║     ██╔══██║██╔══██╗██║     ██╔══██║      ║
║   ╚███╔███╔╝███████╗███████╗███████╗██║  ██║██║  ██║╚██████╗██║  ██║      ║
║    ╚══╝╚══╝ ╚══════╝╚══════╝╚══════╝╚═╝  ╚═╝╚═╝  ╚═╝ ╚═════╝╚═╝  ╚═╝      ║
║                                                                           ║
║              Automação, Pós-Instalação e Otimização                       ║
║                       para Arch Linux v${VERSION}                             ║
║                                                                           ║
╚═══════════════════════════════════════════════════════════════════════════╝
EOF
echo -e "${NC}"
echo ""
echo -e "${ROXO}👤 Desenvolvido para: ${AMARELO}Wesley${NC}"
echo -e "${ROXO}📦 Gerenciador de instalação e otimização do sistema${NC}"
echo -e "═══════════════════════════════════════════════════════════"
echo -e "📝 ${VERDE}RESUMO DAS ETAPAS (14):${NC}"
echo -e "   01. Otimização de Mirrors (Reflector)"
echo -e "   02. Atualização do Sistema (pacman -Syu)"
echo -e "   03. Detecção de GPU e Microcode (Intel/AMD)"
echo -e "   04. Chaotic AUR"
echo -e "   05. AUR Helper (Paru / Yay)"
echo -e "   06. Flatpak & Flathub"
echo -e "   07. Aplicativos Flatpak"
echo -e "   08. Gerenciador Shelly (padrão)"
echo -e "   09. Gerenciador Pamac (opcional)"
echo -e "   10. Temas, Aplicativos e Ferramentas"
echo -e "   11. LinuxToys (AUR)"
echo -e "   12. Configuração de DNS (systemd-resolved / NetworkManager)"
echo -e "   13. Configuração do Shell (Zsh + Oh My Zsh)"
echo -e "   14. Limpeza do Sistema"
echo -e "-------------------------------------------------------------"
echo ""

confirm_start=$(prompt_yes_no "Deseja executar esse script?" "n")
if [[ "$confirm_start" != "y" ]]; then
    echo -e "${VERMELHO}❌ Operação cancelada.${NC}"
    exit 0
fi

# ==============================================================================
# MENU DE CONFIGURAÇÕES
# ==============================================================================
if ! declare -f menu_select &>/dev/null || ! declare -f menu_multiselect &>/dev/null; then
    echo -e "${VERMELHO}❌ Erro: Bibliotecas de menu não foram carregadas.${NC}"
    exit 127
fi

AVAILABLE_APPS=(
    "com.rtosta.zapzap:ZapZap (WhatsApp)"
    "org.telegram.desktop:Telegram"
    "dev.vencord.Vesktop:Vesktop"
    "com.github.wwmm.easyeffects:Easy Effects"
    "io.github.flattool.Ignition:Ignition"
    "com.brave.Browser:Brave Browser"
    "io.github.Foldex.AdwSteamGtk:AdwSteamGtk"
    "com.mattjakeman.ExtensionManager:GNOME Extension Manager"
)

if [[ "$CONFIG_LOADED" == true && "$ASSUME_YES" == true ]]; then
    echo -e "${AZUL}📄 Aplicando configurações carregadas (modo automático).${NC}"
else
    echo ""
    echo -e "${AZUL}⚙️  CONFIGURAÇÕES PRÉ-INSTALAÇÃO${NC}"
    echo "-------------------------------------------------------------"

    # 1. AUR Helper
    echo ""
    echo -e "${AMARELO}1. Qual AUR Helper você deseja?${NC}"
    if [[ "${AUR_HELPER,,}" == "yay" ]]; then
        aur_choice=$(menu_select "Selecione o AUR Helper" "Yay (alternativa)" "Paru (mais rápido)")
    else
        aur_choice=$(menu_select "Selecione o AUR Helper" "Paru (mais rápido)" "Yay (alternativa)")
    fi
    case "${aur_choice,,}" in
    *"yay"*)
        AUR_HELPER="yay"
        echo -e "${VERDE}✓ Escolhido: Yay${NC}"
        ;;
    *)
        AUR_HELPER="paru"
        echo -e "${VERDE}✓ Escolhido: Paru${NC}"
        ;;
    esac

    # 2. Shelly (padrão)
    if [[ "$CLI_SKIP_SHELLY" != true ]]; then
        echo ""
        echo -e "${AMARELO}2. Instalar o Shelly (gerenciador de pacotes padrão)?${NC}"
        if [[ "$SKIP_SHELLY" == true ]]; then
            shelly_choice=$(menu_select "Instalar o Shelly ($SHELLY_PKG)" "Não" "Sim")
        else
            shelly_choice=$(menu_select "Instalar o Shelly ($SHELLY_PKG)" "Sim" "Não")
        fi
        case "${shelly_choice,,}" in
        *"não"* | *"nao"*)
            SKIP_SHELLY=true
            echo -e "${AMARELO}⏭️  Shelly não será instalado${NC}"
            ;;
        *)
            SKIP_SHELLY=false
            echo -e "${VERDE}✓ Shelly será instalado ($SHELLY_PKG)${NC}"
            ;;
        esac
    fi

    # 3. Pamac (opcional)
    if [[ "$CLI_SKIP_PAMAC" != true ]]; then
        echo ""
        echo -e "${AMARELO}3. Deseja instalar o Pamac (opcional)?${NC}"
        pamac_opt_none="Não instalar (recomendado)"
        pamac_opt_all="Pamac-all (GUI + CLI + AUR + Flatpak + Snap)"
        pamac_opt_aur="Pamac-aur (GUI + CLI + AUR, sem Flatpak/Snap)"
        if [[ "$SKIP_PAMAC" != true && "${PAMAC_PKG,,}" == "pamac-aur" ]]; then
            pamac_choice=$(menu_select "Selecione opção do Pamac" "$pamac_opt_aur" "$pamac_opt_all" "$pamac_opt_none")
        elif [[ "$SKIP_PAMAC" != true ]]; then
            pamac_choice=$(menu_select "Selecione opção do Pamac" "$pamac_opt_all" "$pamac_opt_aur" "$pamac_opt_none")
        else
            pamac_choice=$(menu_select "Selecione opção do Pamac" "$pamac_opt_none" "$pamac_opt_all" "$pamac_opt_aur")
        fi
        case "${pamac_choice,,}" in
        *"pamac-aur"*)
            SKIP_PAMAC=false
            PAMAC_PKG="pamac-aur"
            echo -e "${VERDE}✓ Escolhido: Pamac-aur${NC}"
            ;;
        *"pamac-all"*)
            SKIP_PAMAC=false
            PAMAC_PKG="pamac-all"
            echo -e "${VERDE}✓ Escolhido: Pamac-all${NC}"
            ;;
        *)
            SKIP_PAMAC=true
            echo -e "${AMARELO}⏭️  Pamac não será instalado${NC}"
            ;;
        esac
    fi

    # 4. Provedor de DNS
    if [[ "$SKIP_DNS" != true ]]; then
        echo ""
        echo -e "${AMARELO}4. Qual provedor de DNS você deseja?${NC}"
        dns_opt_cf="Cloudflare (1.1.1.1) - Privacidade"
        dns_opt_q9="Quad9 (9.9.9.9) - Segurança"
        dns_opt_gg="Google (8.8.8.8) - Velocidade"
        dns_opt_ag="AdGuard (94.140.14.14) - Bloqueia anúncios"
        dns_opt_no="Manter padrão do sistema (sem alterações)"
        case "${DNS_PROVIDER,,}" in
        quad9)   dns_choice=$(menu_select "Selecione o provedor de DNS" "$dns_opt_q9" "$dns_opt_cf" "$dns_opt_gg" "$dns_opt_ag" "$dns_opt_no") ;;
        google)  dns_choice=$(menu_select "Selecione o provedor de DNS" "$dns_opt_gg" "$dns_opt_cf" "$dns_opt_q9" "$dns_opt_ag" "$dns_opt_no") ;;
        adguard) dns_choice=$(menu_select "Selecione o provedor de DNS" "$dns_opt_ag" "$dns_opt_cf" "$dns_opt_q9" "$dns_opt_gg" "$dns_opt_no") ;;
        none)    dns_choice=$(menu_select "Selecione o provedor de DNS" "$dns_opt_no" "$dns_opt_cf" "$dns_opt_q9" "$dns_opt_gg" "$dns_opt_ag") ;;
        *)       dns_choice=$(menu_select "Selecione o provedor de DNS" "$dns_opt_cf" "$dns_opt_q9" "$dns_opt_gg" "$dns_opt_ag" "$dns_opt_no") ;;
        esac
        case "${dns_choice,,}" in
        *"quad9"*)   DNS_PROVIDER="quad9" ;;
        *"google"*)  DNS_PROVIDER="google" ;;
        *"adguard"*) DNS_PROVIDER="adguard" ;;
        *"manter"*)  DNS_PROVIDER="none" ;;
        *)           DNS_PROVIDER="cloudflare" ;;
        esac
        resolve_dns_servers "$DNS_PROVIDER" || true
        echo -e "${VERDE}✓ DNS selecionado: ${DNS_PROVIDER}${NC}"
    fi

    # 5. Aplicativos Flatpak
    if [[ "$SKIP_FLATPAK" != true ]]; then
        echo ""
        echo -e "${AMARELO}5. Selecione os aplicativos Flatpak a instalar:${NC}"
        keep_preselected_apps=false
        if [[ "$CONFIG_LOADED" == true && ${#SELECTED_APPS[@]} -gt 0 ]]; then
            echo -e "${AZUL}Apps Flatpak pré-selecionados na configuração: $(join_by_space "${SELECTED_APPS[@]}")${NC}"
            keep_ans=$(prompt_yes_no "Manter os ${#SELECTED_APPS[@]} aplicativo(s) Flatpak da configuração?" "y")
            if [[ "$keep_ans" == "y" ]]; then
                keep_preselected_apps=true
            fi
        fi

        if [[ "$keep_preselected_apps" != true ]]; then
            APPS_NAMES=()
            APPS_IDS=()
            for app_info in "${AVAILABLE_APPS[@]}"; do
                APPS_IDS+=("${app_info%%:*}")
                APPS_NAMES+=("${app_info##*:}")
            done

            mapfile -t selected_names_arr < <(menu_multiselect "Escolha os Flatpaks" "${APPS_NAMES[@]}")

            SELECTED_APPS=()
            for selected_name in "${selected_names_arr[@]}"; do
                [[ -z "$selected_name" ]] && continue
                for i in "${!APPS_NAMES[@]}"; do
                    if [[ "${APPS_NAMES[$i]}" == "$selected_name" ]]; then
                        SELECTED_APPS+=("${APPS_IDS[$i]}")
                        break
                    fi
                done
            done
        fi

        if [[ ${#SELECTED_APPS[@]} -eq 0 ]]; then
            echo -e "${AMARELO}⚠️  Nenhum app Flatpak selecionado.${NC}"
        else
            echo -e "${VERDE}✓ ${#SELECTED_APPS[@]} aplicativo(s) selecionado(s)${NC}"
        fi
    fi
fi

echo ""
echo -e "${AZUL}Configurações confirmadas!${NC}"
echo "-------------------------------------------------------------"

# ==============================================================================
# RESUMO DAS CONFIGURAÇÕES ANTES DE EXECUTAR
# ==============================================================================
PRE_SKIP_LIST=()
[[ "$SKIP_MIRRORS" == true ]] && PRE_SKIP_LIST+=("mirrors")
[[ "$SKIP_UPDATE" == true ]] && PRE_SKIP_LIST+=("update")
[[ "$SKIP_GPU" == true ]] && PRE_SKIP_LIST+=("gpu/microcode")
[[ "$SKIP_CHAOTIC" == true ]] && PRE_SKIP_LIST+=("chaotic-aur")
[[ "$SKIP_FLATPAK" == true ]] && PRE_SKIP_LIST+=("flatpak")
[[ "$SKIP_SHELLY" == true ]] && PRE_SKIP_LIST+=("shelly")
[[ "$SKIP_PAMAC" == true ]] && PRE_SKIP_LIST+=("pamac")
[[ "$SKIP_EXTRAS" == true ]] && PRE_SKIP_LIST+=("extras")
[[ "$SKIP_LINUXTOYS" == true ]] && PRE_SKIP_LIST+=("linuxtoys")
[[ "$SKIP_DNS" == true ]] && PRE_SKIP_LIST+=("dns")
[[ "$SKIP_SHELL" == true ]] && PRE_SKIP_LIST+=("shell")
[[ "$SKIP_CLEANUP" == true ]] && PRE_SKIP_LIST+=("cleanup")

if [[ "$REMOVE_ORPHANS" == true ]]; then
    ORPHANS_MODE="remover automaticamente"
elif [[ "$ASSUME_YES" == true ]]; then
    ORPHANS_MODE="manter (use --remove-orphans)"
else
    ORPHANS_MODE="perguntar"
fi

echo ""
echo -e "${ROXO}═══════════════════════════════════════════════════════════${NC}"
echo -e "  ${AMARELO}📝 RESUMO DAS CONFIGURAÇÕES${NC}"
echo -e "${ROXO}───────────────────────────────────────────────────────────${NC}"
echo -e "  AUR Helper:     ${VERDE}${AUR_HELPER}${NC}"
echo -e "  Mirrors:        ${VERDE}$([[ "$SKIP_MIRRORS" == true ]] && echo "pulado" || echo "$MIRROR_COUNTRIES")${NC}"
echo -e "  Shelly:         ${VERDE}$([[ "$SKIP_SHELLY" == true ]] && echo "pulado" || echo "$SHELLY_PKG")${NC}"
echo -e "  Pamac:          ${VERDE}$([[ "$SKIP_PAMAC" == true ]] && echo "pulado" || echo "$PAMAC_PKG")${NC}"
echo -e "  LinuxToys:      ${VERDE}$([[ "$SKIP_LINUXTOYS" == true ]] && echo "pulado" || echo "AUR (${LINUXTOYS_AUR_PKGS[0]})")${NC}"
echo -e "  DNS:            ${VERDE}$([[ "$SKIP_DNS" == true ]] && echo "pulado" || echo "$DNS_PROVIDER")${NC}"
echo -e "  Flatpaks:       ${VERDE}$([[ "$SKIP_FLATPAK" == true ]] && echo "pulado" || echo "${#SELECTED_APPS[@]} selecionado(s)")${NC}"
echo -e "  Tema Zsh:       ${VERDE}$([[ "$SKIP_SHELL" == true ]] && echo "pulado" || echo "${WELLARCH_ZSH_THEME:-padrão}")${NC}"
echo -e "  Órfãos:         ${VERDE}$([[ "$SKIP_CLEANUP" == true ]] && echo "pulado" || echo "$ORPHANS_MODE")${NC}"
echo -e "  Dry-run:        ${VERDE}${DRY_RUN}${NC}"
if [[ ${#PRE_SKIP_LIST[@]} -gt 0 ]]; then
    echo -e "  Pulando:        ${AMARELO}$(join_by_space "${PRE_SKIP_LIST[@]}")${NC}"
fi
echo -e "${ROXO}═══════════════════════════════════════════════════════════${NC}"
echo ""

if [[ "$ASSUME_YES" != true ]]; then
    final_confirm=$(prompt_yes_no "Confirmar e iniciar instalação?" "n")
    if [[ "$final_confirm" != "y" ]]; then
        echo -e "${VERMELHO}❌ Operação cancelada.${NC}"
        exit 0
    fi
fi

if [[ "$SAVE_CONFIG" == true ]]; then
    save_config "${CONFIG_FILE:-$WELLARCH_CONFIG_FILE}"
    echo ""
fi

START_TIME=$(date +%s)
log_to_file "=== WELLARCH v${VERSION} iniciado ==="
log_to_file "Configurações: AUR=${AUR_HELPER} MIRRORS=${MIRROR_COUNTRIES} SHELLY=${SHELLY_PKG}(skip=${SKIP_SHELLY}) PAMAC=${PAMAC_PKG}(skip=${SKIP_PAMAC}) DNS=${DNS_PROVIDER} FLATPAKS=${#SELECTED_APPS[@]} ZSH_THEME=${WELLARCH_ZSH_THEME} REMOVE_ORPHANS=${REMOVE_ORPHANS}"

# ==============================================================================
# INÍCIO DA EXECUÇÃO
# ==============================================================================
echo ""
echo -e "${AMARELO}🚀 Iniciando WELLARCH v${VERSION}...${NC}"

ensure_cpu_microcode() {
    local ucode_pkg="" ucode_label=""
    if is_intel_cpu; then
        ucode_pkg="intel-ucode"
        ucode_label="Intel microcode"
    elif is_amd_cpu; then
        ucode_pkg="amd-ucode"
        ucode_label="AMD microcode"
    else
        return 0
    fi

    if ! is_pkg_installed "$ucode_pkg" >/dev/null 2>&1; then
        echo -e "${AMARELO}ℹ️  CPU compatível detectada. Recomendado instalar '${ucode_pkg}'.${NC}"
        local should_install=false
        if [[ "$ASSUME_YES" == true || "$DRY_RUN" == true ]]; then
            should_install=true
        else
            local ans_micro
            ans_micro=$(prompt_yes_no "Instalar ${ucode_pkg} agora?" "y")
            if [[ "$ans_micro" == "y" ]]; then
                should_install=true
            else
                echo "Pulando instalação de ${ucode_pkg}."
            fi
        fi

        if [[ "$should_install" == true ]]; then
            if install_pkg_preferred "$ucode_label" "$ucode_pkg"; then
                if [[ "${DRY_RUN:-false}" != true ]]; then
                    if [[ ! -r /etc/mkinitcpio.conf ]] || ! grep -Eq '^HOOKS=.*microcode' /etc/mkinitcpio.conf 2>/dev/null; then
                        echo -e "${AMARELO}ℹ️  Lembre-se de atualizar o bootloader (ex.: grub-mkconfig) ou habilitar o hook 'microcode' no /etc/mkinitcpio.conf.${NC}"
                    fi
                fi
            fi
        fi
    else
        echo "✅ ${ucode_label} (${ucode_pkg}) já está instalado."
    fi
}

wellarch_detect_hardware() {
    show_progress "GPU e Microcode (Intel/AMD)"

    if [[ "$SKIP_GPU" == true ]]; then
        echo -e "${AMARELO}⏭️  Pulando detecção de GPU / microcode (--skip-gpu)${NC}"
        add_skipped_step "Detecção de GPU / Microcode"
        return 0
    fi

    GPU_VENDOR=$(detect_gpu || true)
    echo -e "${AZUL}🔍 GPU detectada: ${VERDE}${GPU_VENDOR}${NC}"
    ensure_cpu_microcode || true
}

validate_environment

if [[ "${DRY_RUN:-false}" != true ]]; then
    start_sudo_keepalive
fi

update_system() {
    show_progress "Atualização do Sistema"

    if [[ "$SKIP_UPDATE" == true ]]; then
        echo -e "${AMARELO}⏭️  Pulando atualização do sistema (--skip-update)${NC}"
        add_skipped_step "Atualização do Sistema"
        return 0
    fi

    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo -e "${AMARELO}(dry-run) pulando pacman -Syu${NC}"
        return 0
    fi

    if [[ "${SYSTEM_UPDATED:-false}" == true ]]; then
        echo "🔄 Sincronizando com os mirrors otimizados (pacman -Syu)..."
    else
        echo "🔄 Atualizando sistema com pacman -Syu..."
    fi

    if pacman_run -Syu --noconfirm; then
        echo -e "${VERDE}✅ Sistema atualizado!${NC}"
        SYSTEM_UPDATED=true
        INSTALLED_PACKAGES+=("System Update")
    else
        echo -e "${AMARELO}⚠️  Aviso durante atualização do sistema.${NC}"
        FAILED_ITEMS+=("System Update")
    fi
}

set_total_steps 14
reset_progress

# 1. Mirrors -> 2. System Update -> 3. GPU & Microcode -> 4. Chaotic-AUR -> 5. AUR Helper
wellarch_setup_reflector
update_system
wellarch_detect_hardware
wellarch_setup_chaotic_aur
wellarch_install_aur_helper

# 6. Flatpak & 7. Apps Flatpak
wellarch_setup_flatpak
wellarch_install_flatpak_apps

# 8. Shelly (padrão) & 9. Pamac (opcional)
wellarch_install_shelly
wellarch_install_pamac

# 10. Apps/Temas Essenciais & 11. LinuxToys (AUR)
wellarch_install_extras
wellarch_install_linuxtoys

# 12. DNS & 13. Shell (Zsh) & 14. Limpeza
wellarch_setup_dns
wellarch_configure_oh_my_zsh
wellarch_cleanup_system

WELLARCH_SUCCEEDED=true

# ==============================================================================
# VERIFICAÇÃO PÓS-INSTALAÇÃO (OPCIONAL)
# ==============================================================================
post_install_check() {
    echo -e "${AZUL}🔎 Verificação pós-instalação...${NC}"
    local failed=()
    local cmd
    for cmd in pacman sudo; do
        if ! is_installed "$cmd"; then
            failed+=("$cmd")
        fi
    done
    if ! is_installed "$AUR_HELPER"; then
        failed+=("AUR Helper (${AUR_HELPER})")
    fi
    if [[ "$SKIP_CHAOTIC" != true ]] && ! grep -Eq '^[[:space:]]*\[chaotic-aur\][[:space:]]*$' /etc/pacman.conf 2>/dev/null; then
        failed+=("Chaotic-AUR")
    fi
    if [[ "$SKIP_FLATPAK" != true ]]; then
        if ! is_installed flatpak; then
            failed+=("Flatpak")
        else
            if ! flatpak remote-list --system --columns=name 2>/dev/null | grep -Fxq "flathub"; then
                failed+=("Flathub")
            fi
            local app
            for app in "${SELECTED_APPS[@]}"; do
                if ! flatpak list --app --columns=application 2>/dev/null | grep -Fxq "$app"; then
                    failed+=("Flatpak:${app}")
                fi
            done
        fi
    fi
    if [[ "$SKIP_SHELLY" != true ]] && ! (is_pkg_installed "$SHELLY_PKG" || is_pkg_installed shelly || is_installed shelly); then
        failed+=("Shelly")
    fi
    if [[ "$SKIP_PAMAC" != true ]] && ! is_installed pamac; then
        failed+=("Pamac")
    fi
    if [[ "$SKIP_LINUXTOYS" != true ]] && ! (is_pkg_installed linuxtoys-bin || is_pkg_installed linuxtoys || is_installed linuxtoys); then
        failed+=("LinuxToys")
    fi
    if [[ "$SKIP_DNS" != true && "${DNS_PROVIDER,,}" != "none" ]]; then
        local dns_ok=false
        if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet systemd-resolved; then
            [[ -f /etc/systemd/resolved.conf.d/99-wellarch-dns.conf ]] && dns_ok=true
        else
            if [[ -f /etc/NetworkManager/conf.d/99-dns-provider.conf ]]; then
                dns_ok=true
            elif [[ "$SKIP_RESOLV_CONF" != true && -f /etc/resolv.conf && -n "${DNS_SERVERS:-}" ]]; then
                local first_srv="${DNS_SERVERS%%,*}"
                grep -Fq "nameserver ${first_srv}" /etc/resolv.conf 2>/dev/null && dns_ok=true
            fi
        fi
        if [[ "$dns_ok" != true ]]; then
            failed+=("DNS")
        fi
    fi
    if [[ "$SKIP_SHELL" != true ]]; then
        if ! is_installed zsh; then
            failed+=("Zsh")
        fi
        if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
            failed+=("Oh My Zsh")
        fi
    fi

    if [[ ${#failed[@]} -gt 0 ]]; then
        local failed_str
        failed_str=$(join_by_space "${failed[@]}")
        echo -e "${AMARELO}⚠️  Pós-instalação: itens ausentes: ${failed_str}${NC}"
        FAILED_ITEMS+=("Post-check: ${failed_str}")
    else
        echo -e "${VERDE}✅ Pós-instalação OK${NC}"
    fi
}

if [[ "$POST_CHECK" == true && "$DRY_RUN" != true ]]; then
    post_install_check
fi

# ==============================================================================
# RELATÓRIO FINAL
# ==============================================================================
END_TIME=$(date +%s)
ELAPSED=$((END_TIME - START_TIME))
ELAPSED_MIN=$((ELAPSED / 60))
ELAPSED_SEC=$((ELAPSED % 60))

echo ""
echo -e "${AZUL}════════════════════════════════════════════════════════════${NC}"
echo -e "${VERDE}✨ RELATÓRIO FINAL DA INSTALAÇÃO ✨${NC}"
echo -e "${AZUL}════════════════════════════════════════════════════════════${NC}"
echo ""

echo -e "${AMARELO}⏱️  TEMPO DE EXECUÇÃO:${NC} ${ELAPSED_MIN}m ${ELAPSED_SEC}s"
echo ""

echo -e "${AMARELO}📋 CONFIGURAÇÕES SELECIONADAS:${NC}"
echo -e "   AUR Helper: ${VERDE}$AUR_HELPER${NC}"
echo -e "   Mirrors:    ${VERDE}$([[ "$SKIP_MIRRORS" == true ]] && echo "pulado" || echo "$MIRROR_COUNTRIES")${NC}"
echo -e "   Shelly:     ${VERDE}$([[ "$SKIP_SHELLY" == true ]] && echo "pulado" || echo "$SHELLY_PKG")${NC}"
echo -e "   Pamac:      ${VERDE}$([[ "$SKIP_PAMAC" == true ]] && echo "pulado" || echo "$PAMAC_PKG")${NC}"
echo -e "   DNS:        ${VERDE}$([[ "$SKIP_DNS" == true ]] && echo "pulado" || echo "$DNS_PROVIDER")${NC}"
echo -e "   Tema Zsh:   ${VERDE}$([[ "$SKIP_SHELL" == true ]] && echo "pulado" || echo "${WELLARCH_ZSH_THEME:-padrão}")${NC}"
echo ""

if [[ ${#SKIPPED_STEPS[@]} -gt 0 ]]; then
    echo -e "${AMARELO}⏭️  ETAPAS PULADAS:${NC}"
    for step in "${SKIPPED_STEPS[@]}"; do
        echo -e "   ${AMARELO}•${NC} $step"
    done
    echo ""
fi

if [[ ${#INSTALLED_PACKAGES[@]} -gt 0 ]]; then
    echo -e "${AMARELO}📦 PACOTES/ETAPAS APLICADOS: ${#INSTALLED_PACKAGES[@]}${NC}"
    for pkg in "${INSTALLED_PACKAGES[@]}"; do
        echo -e "   ${VERDE}✓${NC} $pkg"
    done
    echo ""
fi

if [[ ${#INSTALLED_FLATPAKS[@]} -gt 0 ]]; then
    echo -e "${AMARELO}📱 APLICATIVOS FLATPAK INSTALADOS: ${#INSTALLED_FLATPAKS[@]}${NC}"
    for flatpak_app in "${INSTALLED_FLATPAKS[@]}"; do
        echo -e "   ${VERDE}✓${NC} $flatpak_app"
    done
    echo ""
fi

if [[ ${#FAILED_ITEMS[@]} -gt 0 ]]; then
    echo -e "${AMARELO}❌ ITENS QUE FALHARAM: ${#FAILED_ITEMS[@]}${NC}"
    for failed in "${FAILED_ITEMS[@]}"; do
        echo -e "   ${VERMELHO}✗${NC} $failed"
    done
    echo ""
fi

echo -e "${AZUL}════════════════════════════════════════════════════════════${NC}"
if [[ "$DRY_RUN" == true ]]; then
    echo -e "${AMARELO}🧪 SIMULAÇÃO (DRY-RUN) CONCLUÍDA — NENHUMA ALTERAÇÃO FEITA.${NC}"
elif [[ ${#FAILED_ITEMS[@]} -gt 0 ]]; then
    echo -e "${AMARELO}⚠️  SETUP CONCLUÍDO COM ${#FAILED_ITEMS[@]} FALHA(S). VERIFIQUE O LOG.${NC}"
else
    echo -e "${VERDE}✨🎉 SETUP COMPLETO! SISTEMA OTIMIZADO. 🎉✨${NC}"
fi
echo -e "${AZUL}════════════════════════════════════════════════════════════${NC}"
echo ""
echo -e "${AMARELO}📝 LOG COMPLETO DISPONÍVEL EM:${NC} $LOGFILE"
echo ""

log_to_file "=== WELLARCH v${VERSION} finalizado em ${ELAPSED_MIN}m ${ELAPSED_SEC}s ==="
log_to_file "Pacotes/etapas: ${#INSTALLED_PACKAGES[@]} | Flatpaks: ${#INSTALLED_FLATPAKS[@]} | Falhas: ${#FAILED_ITEMS[@]}"

if [[ "$DRY_RUN" != true ]] && is_installed notify-send; then
    if [[ ${#FAILED_ITEMS[@]} -gt 0 ]]; then
        notify-send -i dialog-warning "WELLARCH v${VERSION}" "Setup concluído com ${#FAILED_ITEMS[@]} falha(s) em ${ELAPSED_MIN}m ${ELAPSED_SEC}s." 2>/dev/null || true
    else
        notify-send -i dialog-information "WELLARCH v${VERSION}" "Setup completo em ${ELAPSED_MIN}m ${ELAPSED_SEC}s! ✨" 2>/dev/null || true
    fi
fi

if [[ "$ASSUME_YES" != true ]]; then
    restart_choice=$(prompt_yes_no "Deseja reiniciar o computador agora?" "n")
    if [[ "$restart_choice" == "y" ]]; then
        RESTART_SYSTEM=true
    else
        RESTART_SYSTEM=false
    fi
fi

if [[ "$RESTART_SYSTEM" == true ]]; then
    if [[ "$DRY_RUN" == true ]]; then
        echo -e "${AMARELO}(dry-run) reinício do sistema solicitado; pulando.${NC}"
    else
        echo -e "${AMARELO}🔁 Reiniciando o sistema...${NC}"
        sudo_run systemctl reboot
    fi
fi

if [[ ${#FAILED_ITEMS[@]} -gt 0 ]]; then
    exit 1
fi

exit 0
