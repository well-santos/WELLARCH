#!/bin/bash
# ==============================================================================
# WELLARCH - Automação e Otimização para Arch Linux
# Version: 16.0.0
# ==============================================================================

set -euo pipefail
set -o errtrace
IFS=$'\n\t'

SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" ]]; then
    SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
fi

# Find lib directory (support multiple installation locations)
LIB_DIR="${WELLARCH_LIB_DIR:-}"
if [[ -z "$LIB_DIR" ]]; then
    for candidate in \
        "${SCRIPT_DIR}/lib" \
        "$(dirname "$SCRIPT_DIR")/lib" \
        "$HOME/.local/lib/wellarch" \
        "$HOME/.local/wellarch/lib" \
        "/usr/local/lib/wellarch" \
        "/usr/lib/wellarch"; do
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
    "${LIB_DIR}/system.sh" \
    "${LIB_DIR}/steps.sh" \
    "${LIB_DIR}/mirrors.sh" \
    "${LIB_DIR}/aur.sh" \
    "${LIB_DIR}/flatpak.sh" \
    "${LIB_DIR}/packages.sh" \
    "${LIB_DIR}/linuxtoys.sh" \
    "${LIB_DIR}/dns.sh" \
    "${LIB_DIR}/system_setup.sh"; do
    if [[ -f "$lib_file" ]]; then
        # shellcheck source=/dev/null
        source "$lib_file"
    fi
done

check_bash_version 4 0

VERSION="${WELLARCH_VERSION}"
LOGFILE="${WELLARCH_LOG_FILE}"
mkdir -p "$(dirname "$LOGFILE")"

# Configurações gerais
VERBOSE=false
LOG_LEVEL="info"
DOWNLOAD_TIMEOUT="${DOWNLOAD_TIMEOUT:-300}"
DOWNLOAD_RETRIES="${DOWNLOAD_RETRIES:-3}"
DOWNLOAD_BACKOFF="${DOWNLOAD_BACKOFF:-3}"
NON_INTERACTIVE=false
SKIP_RESOLV_CONF=false
POST_CHECK=false
WELLARCH_SUCCEEDED=false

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
            if sudo_run_retry "Instalação de $display_name" pacman -S --needed "${repo}/$pkg" --noconfirm; then
                echo -e "${VERDE}✅ $display_name instalado (${pkg})!${NC}"
                INSTALLED_PACKAGES+=("$display_name")
                record_installed_item pacman "$pkg"
                return 0
            fi
        fi
    done

    for pkg in "${candidates[@]}"; do
        if is_chaotic_pkg "$pkg"; then
            if sudo_run_retry "Instalação de $display_name (Chaotic AUR)" pacman -S --needed "chaotic-aur/$pkg" --noconfirm; then
                echo -e "${VERDE}✅ $display_name instalado (${pkg}) via Chaotic AUR!${NC}"
                INSTALLED_PACKAGES+=("$display_name")
                record_installed_item pacman "$pkg"
                return 0
            fi
        fi
    done

    if is_installed "$helper"; then
        for pkg in "${candidates[@]}"; do
            if try_cmd "$helper" -S --needed "$pkg" --noconfirm; then
                echo -e "${VERDE}✅ $display_name instalado (${pkg}) via AUR!${NC}"
                INSTALLED_PACKAGES+=("$display_name")
                record_installed_item pacman "$pkg"
                return 0
            fi
        done
    fi

    echo -e "${VERMELHO}❌ Falha ao instalar $display_name.${NC}"
    FAILED_ITEMS+=("$display_name")
    return 1
}

on_err() {
    local line=${1:-${BASH_LINENO[0]:-?}}
    local exit_code=${2:-$?}
    echo -e "${VERMELHO}❌ Erro na linha ${line} (exit ${exit_code}).${NC}" >&2
}

cleanup() {
    local exit_code=$?
    stop_sudo_keepalive
    cleanup_temp_dirs

    # Restaura backups apenas em caso de falha/interrupção; nunca em saída bem-sucedida
    if [[ "${WELLARCH_SUCCEEDED:-false}" != true && "$exit_code" -ne 0 ]]; then
        restore_backups
    fi
}

trap 'on_err ${LINENO} $?' ERR
trap cleanup EXIT
trap 'WELLARCH_SUCCEEDED=false; exit 130' INT TERM

ensure_base_devel() {
    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo "(dry-run) verificaria dependências de compilação"
        return 0
    fi

    if ! pacman -Qg base-devel >/dev/null 2>&1; then
        echo "🔧 Instalando base-devel (dependências de compilação)..."
        sudo_run_retry "Instalação de base-devel" pacman -S --needed base-devel --noconfirm
        log_to_file "base-devel instalado"
    else
        log_to_file "base-devel já presente"
    fi
    if ! is_installed git; then
        sudo_run_retry "Instalação de git" pacman -S --needed git --noconfirm
    fi
}

ORIGINAL_IFS="$IFS"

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

if [[ -n "${WELLARCH_CONFIG:-}" && -f "$WELLARCH_CONFIG" ]]; then
    # shellcheck source=/dev/null
    source "$WELLARCH_CONFIG"
    CONFIG_LOADED=true
fi

while [[ $# -gt 0 ]]; do
    case "${1-}" in
    --uninstall)
        if [[ -f "${SCRIPT_DIR}/wellarch-remove.sh" ]]; then
            exec bash "${SCRIPT_DIR}/wellarch-remove.sh"
        elif [[ -f "$HOME/.local/bin/wellarch-remove.sh" ]]; then
            exec bash "$HOME/.local/bin/wellarch-remove.sh"
        else
            echo -e "${VERMELHO}❌ Script de desinstalação não encontrado.${NC}"
            echo "Baixe de: https://github.com/well-santos/WELLARCH"
            exit 1
        fi
        ;;
    --config)
        if [[ -z "${2-}" ]]; then
            echo -e "${VERMELHO}❌ --config requer um caminho para arquivo.${NC}" >&2
            exit 1
        fi
        CONFIG_FILE="$2"
        if [[ -f "$CONFIG_FILE" ]]; then
            # shellcheck source=/dev/null
            source "$CONFIG_FILE"
            CONFIG_LOADED=true
            echo -e "${AZUL}📄 Configuração carregada de $CONFIG_FILE${NC}"
        else
            echo -e "${VERMELHO}❌ Arquivo de configuração não encontrado: $CONFIG_FILE${NC}" >&2
            exit 1
        fi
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
        shift 2
        ;;
    --download-timeout)
        if [[ -z "${2-}" || ! "${2-}" =~ ^[0-9]+$ ]]; then
            echo -e "${VERMELHO}❌ --download-timeout requer um número (segundos).${NC}" >&2
            exit 1
        fi
        DOWNLOAD_TIMEOUT="$2"
        shift 2
        ;;
    --download-retries)
        if [[ -z "${2-}" || ! "${2-}" =~ ^[0-9]+$ ]]; then
            echo -e "${VERMELHO}❌ --download-retries requer um número.${NC}" >&2
            exit 1
        fi
        DOWNLOAD_RETRIES="$2"
        shift 2
        ;;
    --non-interactive)
        NON_INTERACTIVE=true
        shift
        ;;
    --version)
        echo -e "WELLARCH v${VERSION}"
        exit 0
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
    --help | -h)
        cat <<EOF
${AZUL}WELLARCH v${VERSION} - Automação para Arch Linux${NC}

${AMARELO}USO:${NC}
  $0 [OPÇÕES]

${AMARELO}OPÇÕES GERAIS:${NC}
  --dry-run              Simula execução sem fazer alterações
  --verbose              Ativa mensagens de debug e saída detalhada
  --log-level NIVEL      Define nível de log (debug|info|warn|error)
  --download-timeout SEG Timeout de downloads em segundos (0 desativa)
  --download-retries N   Número de tentativas para downloads
  --non-interactive      Evita prompts (use com --yes)
  --version              Exibe versão do script
  --yes, -y              Assume respostas padrão/sim para todos os prompts
  --force-resolv-lock    Trava /etc/resolv.conf com chattr +i (sem systemd-resolved)
  --skip-resolv-conf     Não sobrescreve /etc/resolv.conf
  --post-check           Executa verificação pós-instalação
  --config ARQUIVO       Carrega configuração de arquivo
  --save-config          Salva configurações atuais para arquivo
  --uninstall            Executa script de desinstalação
  --help, -h             Exibe este menu de ajuda

${AMARELO}OPÇÕES DE SKIP (pular etapas):${NC}
  --skip-mirrors         Pula otimização de mirrors (reflector)
  --skip-update          Pula atualização do sistema (pacman -Syu)
  --skip-chaotic         Pula configuração do Chaotic AUR
  --skip-flatpak         Pula instalação de Flatpak e apps
  --skip-shelly          Pula instalação do Shelly (padrão ativo)
  --skip-pamac           Pula instalação do Pamac (opcional)
  --skip-extras          Pula apps e temas essenciais
  --skip-linuxtoys       Pula instalação do LinuxToys (AUR)
  --skip-dns             Pula configuração de DNS
  --skip-shell           Pula configuração do Zsh / Oh My Zsh
  --skip-cleanup         Pula limpeza do sistema
  --skip-gpu             Pula detecção de GPU e recomendação de microcode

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
        exit 0
        ;;
    *)
        echo -e "${VERMELHO}❌ Opção desconhecida: ${1}${NC}" >&2
        echo "Use '$0 --help' para ver as opções disponíveis." >&2
        exit 1
        ;;
    esac
done

set_log_level "$LOG_LEVEL" || exit 1
if [[ "$NON_INTERACTIVE" == true && "$ASSUME_YES" != true ]]; then
    log_error "❌ --non-interactive requer --yes para evitar prompts."
    exit 1
fi

if [[ -z "${DNS_SERVERS:-}" ]]; then
    resolve_dns_servers "$DNS_PROVIDER" || true
fi

# ==============================================================================
# PREPARAÇÃO VISUAL
# ==============================================================================
if [[ -t 1 ]]; then
    clear
fi
echo -e "${AZUL}"
cat <<"EOF"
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
║                       para Arch Linux v16.0.0                             ║
║                                                                           ║
╚═══════════════════════════════════════════════════════════════════════════╝
EOF
echo -e "${NC}"
echo ""
echo -e "${ROXO}👤 Desenvolvido para: ${AMARELO}Wesley${NC}"
echo -e "${ROXO}📦 Gerenciador de instalação e otimização do sistema${NC}"
echo -e "═══════════════════════════════════════════════════════════"
echo -e "📝 ${VERDE}RESUMO DAS ETAPAS:${NC}"
echo -e "   1. Validação do Sistema e Mirrors (Reflector)"
echo -e "   2. Atualização do Sistema (pacman -Syu)"
echo -e "   3. Chaotic AUR & AUR Helper"
echo -e "   4. Flatpak & Flathub + Aplicativos"
echo -e "   5. Gerenciador Shelly (padrão) e Pamac (opcional)"
echo -e "   6. Apps, Temas Essenciais e LinuxToys (AUR)"
echo -e "   7. Configuração de DNS (systemd-resolved / NetworkManager)"
echo -e "   8. Configuração do Shell (Zsh + Oh My Zsh)"
echo -e "   9. Limpeza do Sistema"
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
        aur_choice=$(menu_select "Selecione o AUR Helper" "Yay (alternativa)" "Paru (padrão, mais rápido)")
    else
        aur_choice=$(menu_select "Selecione o AUR Helper" "Paru (padrão, mais rápido)" "Yay (alternativa)")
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
            shelly_choice=$(menu_select "Instalar o Shelly ($SHELLY_PKG)" "Não" "Sim (padrão)")
        else
            shelly_choice=$(menu_select "Instalar o Shelly ($SHELLY_PKG)" "Sim (padrão)" "Não")
        fi
        case "${shelly_choice,,}" in
        *"não"*)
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
        pamac_choice=$(menu_select "Selecione opção do Pamac" \
            "Não instalar (padrão, recomendado)" \
            "Pamac-all (GUI + Flatpak + AUR)" \
            "Pamac-aur (apenas CLI + AUR)")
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
        dns_choice=$(menu_select "Selecione o provedor de DNS" \
            "Cloudflare (padrão, 1.1.1.1) - Privacidade" \
            "Quad9 (9.9.9.9) - Segurança" \
            "Google (8.8.8.8) - Velocidade" \
            "AdGuard (94.140.14.14) - Bloqueia anúncios" \
            "Manter padrão do sistema (sem alterações)")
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
echo ""
echo -e "${ROXO}╔═════════════════════════════════════════════════════════╗${NC}"
echo -e "${ROXO}║${NC}   ${AMARELO}📝 RESUMO DAS CONFIGURAÇÕES${NC}                          ${ROXO}║${NC}"
echo -e "${ROXO}╠═════════════════════════════════════════════════════════╣${NC}"
echo -e "${ROXO}║${NC}   AUR Helper:     ${VERDE}${AUR_HELPER}${NC}"
echo -e "${ROXO}║${NC}   Shelly:         ${VERDE}$([[ "$SKIP_SHELLY" == true ]] && echo "pulado" || echo "$SHELLY_PKG")${NC}"
echo -e "${ROXO}║${NC}   Pamac:          ${VERDE}$([[ "$SKIP_PAMAC" == true ]] && echo "pulado" || echo "$PAMAC_PKG")${NC}"
echo -e "${ROXO}║${NC}   LinuxToys:      ${VERDE}$([[ "$SKIP_LINUXTOYS" == true ]] && echo "pulado" || echo "AUR (linuxtoys-bin)")${NC}"
echo -e "${ROXO}║${NC}   DNS:            ${VERDE}$([[ "$SKIP_DNS" == true ]] && echo "pulado" || echo "$DNS_PROVIDER")${NC}"
echo -e "${ROXO}║${NC}   Flatpaks:       ${VERDE}${#SELECTED_APPS[@]} selecionado(s)${NC}"
echo -e "${ROXO}║${NC}   Dry-run:        ${VERDE}${DRY_RUN}${NC}"
echo -e "${ROXO}╚═════════════════════════════════════════════════════════╝${NC}"
echo ""

if [[ "$ASSUME_YES" != true ]]; then
    final_confirm=$(confirm "Confirmar e iniciar instalação?")
    if [[ "$final_confirm" != "y" ]]; then
        echo -e "${VERMELHO}❌ Operação cancelada.${NC}"
        exit 0
    fi
fi

START_TIME=$(date +%s)
log_to_file "=== WELLARCH v${VERSION} iniciado ==="
log_to_file "Configurações: AUR=${AUR_HELPER} SHELLY=${SHELLY_PKG}(skip=${SKIP_SHELLY}) PAMAC=${PAMAC_PKG}(skip=${SKIP_PAMAC}) DNS=${DNS_PROVIDER} FLATPAKS=${#SELECTED_APPS[@]}"

# ==============================================================================
# INÍCIO DA EXECUÇÃO
# ==============================================================================
echo ""
echo -e "${AMARELO}🚀 Iniciando WELLARCH v${VERSION}...${NC}"

ensure_intel_microcode() {
    if is_intel_cpu; then
        if ! is_pkg_installed intel-ucode >/dev/null 2>&1; then
            echo -e "${AMARELO}ℹ️ CPU Intel detectada. Recomendado instalar 'intel-ucode'.${NC}"
            if [[ "$ASSUME_YES" == true || "$DRY_RUN" == true ]]; then
                install_pkg_preferred "Intel microcode" intel-ucode || true
            else
                local ans_micro
                ans_micro=$(prompt_yes_no "Instalar intel-ucode agora?" "y")
                if [[ "$ans_micro" == "y" ]]; then
                    install_pkg_preferred "Intel microcode" intel-ucode || true
                else
                    echo "Pulando instalação de intel-ucode."
                fi
            fi
        fi
    fi
}

validate_environment

if [[ "$SKIP_GPU" != true ]]; then
    GPU_VENDOR=$(detect_gpu || true)
    echo -e "${AZUL}🔍 GPU detectada: ${VERDE}${GPU_VENDOR}${NC}"
    ensure_intel_microcode || true
else
    echo -e "${AMARELO}⏭️  Pulando detecção de GPU / microcode (--skip-gpu)${NC}"
    add_skipped_step "Detecção de GPU / Microcode"
fi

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

    echo "🔄 Atualizando sistema com pacman -Syu..."
    if sudo_run_retry "Atualização do Sistema (pacman -Syu)" pacman -Syu --noconfirm; then
        echo -e "${VERDE}✅ Sistema atualizado!${NC}"
        INSTALLED_PACKAGES+=("System Update")
    else
        echo -e "${AMARELO}⚠️  Aviso durante atualização do sistema.${NC}"
        FAILED_ITEMS+=("System Update")
    fi
}

set_total_steps 13
reset_progress

# 1. Mirrors -> 2. System Update -> 3. Chaotic-AUR -> 4. AUR Helper
wellarch_setup_reflector
update_system
wellarch_setup_chaotic_aur
wellarch_install_aur_helper

# 5. Flatpak & 6. Apps Flatpak
wellarch_setup_flatpak
wellarch_install_flatpak_apps

# 7. Shelly (padrão) & 8. Pamac (opcional)
wellarch_install_shelly
wellarch_install_pamac

# 9. Apps/Temas Essenciais & 10. LinuxToys (AUR)
wellarch_install_extras
wellarch_install_linuxtoys

# 11. DNS & 12. Shell (Zsh) & 13. Limpeza
wellarch_setup_dns
wellarch_configure_oh_my_zsh
wellarch_cleanup_system

IFS="$ORIGINAL_IFS"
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
    if [[ "$SKIP_FLATPAK" != true ]] && ! is_installed flatpak; then
        failed+=("Flatpak")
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
    if [[ ${#failed[@]} -gt 0 ]]; then
        echo -e "${AMARELO}⚠️  Pós-instalação: itens ausentes: ${failed[*]}${NC}"
        FAILED_ITEMS+=("Post-check: ${failed[*]}")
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
echo -e "   Shelly:     ${VERDE}$([[ "$SKIP_SHELLY" == true ]] && echo "pulado" || echo "$SHELLY_PKG")${NC}"
echo -e "   Pamac:      ${VERDE}$([[ "$SKIP_PAMAC" == true ]] && echo "pulado" || echo "$PAMAC_PKG")${NC}"
echo -e "   DNS:        ${VERDE}$([[ "$SKIP_DNS" == true ]] && echo "pulado" || echo "$DNS_PROVIDER")${NC}"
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
echo -e "${VERDE}✨🎉 SETUP COMPLETO! SISTEMA OTIMIZADO. 🎉✨${NC}"
echo -e "${AZUL}════════════════════════════════════════════════════════════${NC}"
echo ""
echo -e "${AMARELO}📝 LOG COMPLETO DISPONÍVEL EM:${NC} $LOGFILE"
echo ""

if [[ "$SAVE_CONFIG" == true ]]; then
    save_config "${CONFIG_FILE:-$WELLARCH_CONFIG_FILE}"
    echo ""
fi

log_to_file "=== WELLARCH v${VERSION} finalizado em ${ELAPSED_MIN}m ${ELAPSED_SEC}s ==="
log_to_file "Pacotes/etapas: ${#INSTALLED_PACKAGES[@]} | Flatpaks: ${#INSTALLED_FLATPAKS[@]} | Falhas: ${#FAILED_ITEMS[@]}"

if is_installed notify-send; then
    notify-send -i dialog-information "WELLARCH v${VERSION}" "Setup completo em ${ELAPSED_MIN}m ${ELAPSED_SEC}s! ✨" 2>/dev/null || true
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
