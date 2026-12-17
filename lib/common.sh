#!/bin/bash
# ==============================================================================
# WELLARCH Common Library v16.1.0
# Shared functions, colors, and constants for all WELLARCH scripts
# ==============================================================================

# shellcheck disable=SC2034  # Variables are used by sourcing scripts

# Prevent multiple sourcing
[[ -n "${_WELLARCH_COMMON_LOADED:-}" ]] && return 0
readonly _WELLARCH_COMMON_LOADED=1

# ==============================================================================
# VERSION AND CONSTANTS
# ==============================================================================
readonly WELLARCH_VERSION="16.1.0"

# External URLs & packages (exported for use by sourcing scripts)
readonly CHAOTIC_KEY="3056513887B78AEB"
readonly CHAOTIC_KEYSERVER="keyserver.ubuntu.com"
readonly CHAOTIC_KEYSERVER_FALLBACK="hkps://keyserver.ubuntu.com:443"
readonly CHAOTIC_KEYRING_URL="https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-keyring.pkg.tar.zst"
readonly CHAOTIC_MIRRORLIST_URL="https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-mirrorlist.pkg.tar.zst"
readonly -a LINUXTOYS_AUR_PKGS=("linuxtoys-bin" "linuxtoys")
readonly OHMYZSH_INSTALL_URL="https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/9112b53fa8b5ab556c7c893aa8be8a247ac512a0/tools/install.sh"
readonly OHMYZSH_SHA256="5b16896b831243ebd2f409ecd99c3d231385cc706fbc564625057929ebee5e6e"

# DNS Providers (associative array for use by sourcing scripts)
declare -A DNS_PROVIDERS=(
    ["cloudflare"]="1.1.1.1,1.0.0.1,2606:4700:4700::1111,2606:4700:4700::1001"
    ["quad9"]="9.9.9.9,149.112.112.112,2620:fe::fe,2620:fe::9"
    ["google"]="8.8.8.8,8.8.4.4,2001:4860:4860::8888,2001:4860:4860::8844"
    ["adguard"]="94.140.14.14,94.140.15.15,2a10:50c0::ad1:ff,2a10:50c0::ad2:ff"
)

# Default configuration paths
readonly WELLARCH_CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/wellarch"
readonly WELLARCH_CONFIG_FILE="${WELLARCH_CONFIG_DIR}/config"
readonly WELLARCH_CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/wellarch"
readonly WELLARCH_LOG_FILE="${WELLARCH_CACHE_DIR}/wellarch.log"
readonly WELLARCH_MANIFEST_FILE="${WELLARCH_MANIFEST_FILE:-${WELLARCH_CONFIG_DIR}/installed-manifest}"

# ==============================================================================
# COLOR DEFINITIONS
# ==============================================================================
setup_colors() {
    if [[ -t 1 ]]; then
        readonly GREEN='\033[0;32m'
        readonly RED='\033[0;31m'
        readonly YELLOW='\033[1;33m'
        readonly CYAN='\033[0;36m'
        readonly PURPLE='\033[0;35m'
        readonly BOLD='\033[1m'
        readonly NC='\033[0m'
        # Portuguese aliases for compatibility
        readonly VERDE="$GREEN"
        readonly VERMELHO="$RED"
        readonly AMARELO="$YELLOW"
        readonly AZUL="$CYAN"
        readonly ROXO="$PURPLE"
    else
        readonly GREEN='' RED='' YELLOW='' CYAN='' PURPLE='' BOLD='' NC=''
        readonly VERDE='' VERMELHO='' AMARELO='' AZUL='' ROXO=''
    fi
}

# Initialize colors
setup_colors

# ==============================================================================
# BASH VERSION CHECK
# ==============================================================================
check_bash_version() {
    local required_major="${1:-4}"
    local required_minor="${2:-0}"

    if ((BASH_VERSINFO[0] < required_major)) || \
       ((BASH_VERSINFO[0] == required_major && BASH_VERSINFO[1] < required_minor)); then
        echo -e "${RED}❌ ERRO: Requer Bash ${required_major}.${required_minor} ou superior.${NC}" >&2
        echo -e "${RED}   Versão atual: ${BASH_VERSION}${NC}" >&2
        exit 1
    fi
}

# ==============================================================================
# LOGGING FUNCTIONS
# ==============================================================================
LOG_LEVEL_NUM=2  # Default: info

set_log_level() {
    case "${1,,}" in
        debug)        LOG_LEVEL_NUM=3 ;;
        info)         LOG_LEVEL_NUM=2 ;;
        warn|warning) LOG_LEVEL_NUM=1 ;;
        error)        LOG_LEVEL_NUM=0 ;;
        *)
            echo -e "${RED}❌ LOG_LEVEL inválido: $1 (use debug|info|warn|error)${NC}" >&2
            return 1
            ;;
    esac
}

join_by_space() {
    local IFS=' '
    printf '%s' "$*"
}

log_to_file() {
    local log_file="${LOGFILE:-$WELLARCH_LOG_FILE}"
    local IFS=' '
    local msg="$*"
    msg="${msg//$'\n'/ }"
    mkdir -p "$(dirname "$log_file")"
    echo "$(date '+%Y-%m-%dT%H:%M:%S%z') ${msg}" >> "$log_file"
}

log_debug() {
    local IFS=' '
    if ((LOG_LEVEL_NUM >= 3)); then
        echo -e "${CYAN}[DEBUG]${NC} $*"
    fi
    log_to_file "[DEBUG] $*"
}

log_info() {
    local IFS=' '
    if ((LOG_LEVEL_NUM >= 2)); then
        echo -e "${CYAN}$*${NC}"
    fi
    log_to_file "[INFO] $*"
}

log_warn() {
    local IFS=' '
    if ((LOG_LEVEL_NUM >= 1)); then
        echo -e "${YELLOW}⚠️ $*${NC}"
    fi
    log_to_file "[WARN] $*"
}

log_error() {
    local IFS=' '
    if ((LOG_LEVEL_NUM >= 0)); then
        echo -e "${RED}❌ $*${NC}" >&2
    fi
    log_to_file "[ERROR] $*"
}

log_success() {
    local IFS=' '
    echo -e "${GREEN}✅ $*${NC}"
    log_to_file "[SUCCESS] $*"
}

record_installed_item() {
    local type="$1"
    local name="$2"
    if [[ "${DRY_RUN:-false}" == true ]]; then
        log_to_file "(dry-run) manifest: ${type}|${name}"
        return 0
    fi
    local manifest_file="${WELLARCH_MANIFEST_FILE}"
    mkdir -p "$(dirname "$manifest_file")"
    grep -Fqx -- "$type|$name" "$manifest_file" 2>/dev/null || \
        printf '%s|%s\n' "$type" "$name" >> "$manifest_file"
}

ACTIVE_CHILD_PID=""

stop_active_child() {
    if [[ -n "${ACTIVE_CHILD_PID:-}" ]]; then
        if ! kill "$ACTIVE_CHILD_PID" 2>/dev/null; then
            sudo -n kill "$ACTIVE_CHILD_PID" 2>/dev/null || true
        fi
        wait "$ACTIVE_CHILD_PID" 2>/dev/null || true
        ACTIVE_CHILD_PID=""
    fi
}

run_quiet_with_progress() {
    local label="$1"
    shift
    local log_file="${LOGFILE:-$WELLARCH_LOG_FILE}"
    local IFS=' '
    mkdir -p "$(dirname "$log_file")"

    if [[ "${DRY_RUN:-false}" == true ]]; then
        log_to_file "(dry-run) $*"
        return 0
    fi

    log_to_file "CMD: $*"
    if [[ "${VERBOSE:-false}" == true ]]; then
        "$@" </dev/null 2>&1 | tee -a "$log_file"
        return "${PIPESTATUS[0]}"
    fi

    local pid key frame=0 rc=0 last_line="" toggled_verbose=false
    "$@" </dev/null >>"$log_file" 2>&1 &
    pid=$!
    ACTIVE_CHILD_PID="$pid"
    while kill -0 "$pid" 2>/dev/null; do
        if [[ "${VERBOSE:-false}" != true && -t 0 && -t 1 ]]; then
            if read -r -t 0.1 -n 1 key; then
                if [[ "$key" =~ [vV] ]]; then
                    VERBOSE=true
                    toggled_verbose=true
                    printf '\nDetalhes ativados. Log: %s\n' "$log_file"
                fi
            fi
        fi

        if [[ -t 1 ]]; then
            if [[ "${VERBOSE:-false}" == true ]]; then
                last_line=$(tail -n 1 "$log_file" 2>/dev/null || true)
                if [[ -n "$last_line" ]]; then
                    printf '\r%-80s\r%s' "" "$last_line"
                fi
            else
                frame=$(( (frame + 1) % 4 ))
                case "$frame" in
                    1) printf '\r%s.  ' "$label" ;;
                    2) printf '\r%s.. ' "$label" ;;
                    3) printf '\r%s... ' "$label" ;;
                    *) printf '\r%s    ' "$label" ;;
                esac
            fi
        fi
        sleep 1
    done
    wait "$pid" || rc=$?
    ACTIVE_CHILD_PID=""
    if [[ -t 1 ]]; then
        if [[ "$toggled_verbose" == true ]]; then
            printf '\n'
        else
            printf '\r%-80s\r' ""
        fi
    fi
    return "$rc"
}

# ==============================================================================
# UTILITY FUNCTIONS
# ==============================================================================

is_installed() {
    command -v "$1" &>/dev/null
}

is_pkg_installed() {
    pacman -Qi "$1" >/dev/null 2>&1
}

# Get official repository for a package (community was merged into extra in Arch Linux)
get_official_repo() {
    local pkg="$1"
    local repo
    for repo in core extra multilib; do
        if pacman -Si "${repo}/$pkg" >/dev/null 2>&1; then
            echo "$repo"
            return 0
        fi
    done
    return 1
}

is_chaotic_pkg() {
    pacman -Si "chaotic-aur/$1" >/dev/null 2>&1
}

resolve_dns_servers() {
    local provider="${1:-cloudflare}"
    case "${provider,,}" in
        none|"")
            DNS_SERVERS=""
            ;;
        *)
            if [[ -n "${DNS_PROVIDERS[${provider,,}]:-}" ]]; then
                DNS_SERVERS="${DNS_PROVIDERS[${provider,,}]}"
            else
                log_warn "Provedor DNS desconhecido '$provider'; mantendo vazio."
                DNS_SERVERS=""
                return 1
            fi
            ;;
    esac
    return 0
}

die() {
    log_error "ERRO CRÍTICO: $1"
    log_error "Script interrompido."
    exit "${2:-1}"
}

parar_com_erro() {
    die "$1" "${2:-1}"
}

# ==============================================================================
# INPUT VALIDATION
# ==============================================================================

# Prompt for yes/no; accepts s/sim/y/yes (case-insensitive), echoes y or n
prompt_yes_no() {
    local prompt="$1"
    local default="${2:-n}"
    local assume_yes="${ASSUME_YES:-false}"

    if [[ "$assume_yes" == true ]]; then
        echo "y"
        return 0
    fi

    local choice
    read -r -p "$prompt (s/n) [$default]: " choice || choice=""
    choice="${choice:-$default}"

    if [[ "${choice,,}" =~ ^(y|yes|s|sim)$ ]]; then
        echo "y"
    else
        echo "n"
    fi
}

# ==============================================================================
# SYSTEM CHECKS
# ==============================================================================

# Check internet connectivity via HTTPS first (handles ICMP-blocked networks), fallback to ping
check_internet() {
    if is_installed curl; then
        if curl -fsSI --connect-timeout 5 --max-time 8 https://archlinux.org >/dev/null 2>&1; then
            return 0
        fi
    fi

    if is_installed ping; then
        if ping -c 1 -W 3 1.1.1.1 &>/dev/null || ping -c 1 -W 3 8.8.8.8 &>/dev/null; then
            return 0
        fi
    fi

    die "Sem conexão com internet. Verifique sua conexão de rede."
}

check_disk_space() {
    local path="${1:-/}"
    local required_kb="${2:-$((3 * 1024 * 1024))}"
    local available

    available=$(df -kP "$path" 2>/dev/null | awk 'NR==2 {print $4}') || available=0
    if [[ ! "$available" =~ ^[0-9]+$ ]]; then
        available=0
    fi
    if ((available < required_kb)); then
        local available_human required_human
        available_human=$(numfmt --to=iec-i --suffix=B $((available * 1024)) 2>/dev/null || echo "${available}KB")
        required_human=$(numfmt --to=iec-i --suffix=B $((required_kb * 1024)) 2>/dev/null || echo "${required_kb}KB")
        log_warn "Apenas ${available_human} disponíveis em ${path}. Recomendado: ${required_human} ou mais."
        return 1
    fi
    return 0
}

check_not_root() {
    if [[ $EUID -eq 0 ]]; then
        die "Não execute como root. Use ./wellarch.sh (o script pedirá a senha quando necessário)."
    fi
}

check_arch_linux() {
    local os_release="${WELLARCH_OS_RELEASE:-/etc/os-release}"
    if [[ ! -r "$os_release" ]]; then
        die "Não foi possível identificar a distribuição ($os_release ausente)."
    fi

    local os_id="" os_id_like=""
    os_id=$(grep -E '^ID=' "$os_release" | head -n1 | cut -d= -f2- | tr -d "\"'" | tr '[:upper:]' '[:lower:]' || true)
    os_id_like=$(grep -E '^ID_LIKE=' "$os_release" | head -n1 | cut -d= -f2- | tr -d "\"'" | tr '[:upper:]' '[:lower:]' || true)

    if [[ "$os_id" == "arch" ]]; then
        return 0
    fi

    if [[ "$os_id" == "manjaro" ]]; then
        die "Manjaro não é suportado pelo WELLARCH (utiliza repositórios e Pamac próprios)."
    fi

    if [[ " $os_id_like " == *" arch "* || "$os_id" =~ ^(endeavouros|cachyos|garuda)$ ]]; then
        log_warn "Derivado de Arch detectado (ID=$os_id). Chaotic-AUR e pacotes podem se comportar de forma diferente."
        if [[ "${ASSUME_YES:-false}" != true ]]; then
            local ans
            ans=$(prompt_yes_no "Deseja continuar mesmo assim?" "n")
            if [[ "$ans" != "y" ]]; then
                log_info "Operação cancelada."
                exit 0
            fi
        fi
        return 0
    fi

    die "Este script foi feito para Arch Linux (detectado: ${os_id:-desconhecido})."
}

check_sudo() {
    if [[ "${DRY_RUN:-false}" == true ]]; then
        log_info "(dry-run) pulando validação de permissões sudo."
        return 0
    fi
    log_info "🔑 Validando permissões sudo..."
    if ! sudo -v; then
        die "Acesso sudo recusado. Você precisa de privilégios sudo."
    fi
}

check_dependencies() {
    local required_cmds=(
        pacman sudo grep awk df tee mkdir rm cp sed mktemp getent
    )
    local missing=()
    local cmd

    for cmd in "${required_cmds[@]}"; do
        if ! is_installed "$cmd"; then
            missing+=("$cmd")
        fi
    done

    if ! is_installed curl && ! is_installed ping; then
        missing+=("curl|ping")
    fi

    if [[ ${#missing[@]} -gt 0 ]]; then
        die "Dependências ausentes: $(join_by_space "${missing[@]}"). Instale os pacotes necessários."
    fi
}

validate_environment() {
    if [[ "${WELLARCH_ENV_PRECHECKED:-false}" != true ]]; then
        check_not_root
        check_arch_linux
    fi
    check_dependencies
    check_sudo

    echo "🌐 Verificando conectividade com internet..."
    check_internet

    echo "💾 Verificando espaço em disco..."
    local low_space=false
    if ! check_disk_space "/" "$((3 * 1024 * 1024))"; then
        low_space=true
    fi
    local root_dev="" home_dev=""
    root_dev=$(df -kP "/" 2>/dev/null | awk 'NR==2 {print $1}' || true)
    home_dev=$(df -kP "$HOME" 2>/dev/null | awk 'NR==2 {print $1}' || true)
    if [[ -n "$home_dev" && "$home_dev" != "$root_dev" ]]; then
        if ! check_disk_space "$HOME" "$((1 * 1024 * 1024))"; then
            low_space=true
        fi
    fi

    if [[ "$low_space" == true ]]; then
        if [[ "${ASSUME_YES:-false}" == true ]]; then
            log_warn "Continuando com pouco espaço em disco (--yes ativo)."
        else
            local cont_space
            cont_space=$(prompt_yes_no "Deseja continuar mesmo assim?" "n")
            if [[ "$cont_space" != "y" ]]; then
                echo -e "${VERMELHO}Operação cancelada.${NC}"
                exit 0
            fi
        fi
    fi
}

# ==============================================================================
# CONFIGURATION FILE SUPPORT
# ==============================================================================

_escape_config_value() {
    local val="$1"
    val="${val//\\/\\\\}"
    val="${val//\"/\\\"}"
    printf '%s' "$val"
}

_trim_whitespace() {
    local s="$1"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
}

_unquote_config_scalar() {
    local raw="$1"
    raw=$(_trim_whitespace "$raw")
    local len=${#raw}
    local out=""

    if [[ "$len" -eq 0 ]]; then
        printf '%s' ""
        return 0
    fi

    local first="${raw:0:1}"
    if [[ "$first" == '"' ]]; then
        local i=1 ch="" closed=false
        while ((i < len)); do
            ch="${raw:i:1}"
            if [[ "$ch" == '\' && $((i + 1)) -lt len ]]; then
                local next_ch="${raw:i+1:1}"
                if [[ "$next_ch" == '"' || "$next_ch" == '\' ]]; then
                    out+="$next_ch"
                    i=$((i + 2))
                    continue
                fi
            fi
            if [[ "$ch" == '"' ]]; then
                closed=true
                i=$((i + 1))
                break
            fi
            out+="$ch"
            i=$((i + 1))
        done
        if [[ "$closed" != true ]]; then
            return 1
        fi
        local rest
        rest=$(_trim_whitespace "${raw:i}")
        if [[ -n "$rest" && "${rest:0:1}" != "#" ]]; then
            return 1
        fi
        printf '%s' "$out"
        return 0
    elif [[ "$first" == "'" ]]; then
        local i=1 ch="" closed=false
        while ((i < len)); do
            ch="${raw:i:1}"
            if [[ "$ch" == "'" ]]; then
                closed=true
                i=$((i + 1))
                break
            fi
            out+="$ch"
            i=$((i + 1))
        done
        if [[ "$closed" != true ]]; then
            return 1
        fi
        local rest
        rest=$(_trim_whitespace "${raw:i}")
        if [[ -n "$rest" && "${rest:0:1}" != "#" ]]; then
            return 1
        fi
        printf '%s' "$out"
        return 0
    else
        # Unquoted value: strip inline comment preceded by whitespace
        local i=0 ch="" prev=""
        while ((i < len)); do
            ch="${raw:i:1}"
            if [[ "$ch" == "#" && ( "$i" -eq 0 || "$prev" == " " || "$prev" == $'\t' ) ]]; then
                break
            fi
            out+="$ch"
            prev="$ch"
            i=$((i + 1))
        done
        out=$(_trim_whitespace "$out")
        printf '%s' "$out"
        return 0
    fi
}

_parse_config_array_tokens() {
    local text="$1"
    local len=${#text}
    local i=0 ch=""
    while ((i < len)); do
        ch="${text:i:1}"
        if [[ "$ch" == " " || "$ch" == $'\t' || "$ch" == $'\r' || "$ch" == $'\n' ]]; then
            i=$((i + 1))
            continue
        fi
        if [[ "$ch" == "#" ]]; then
            break
        fi
        local token=""
        if [[ "$ch" == '"' ]]; then
            i=$((i + 1))
            local closed=false
            while ((i < len)); do
                ch="${text:i:1}"
                if [[ "$ch" == '\' && $((i + 1)) -lt len ]]; then
                    local next_ch="${text:i+1:1}"
                    if [[ "$next_ch" == '"' || "$next_ch" == '\' ]]; then
                        token+="$next_ch"
                        i=$((i + 2))
                        continue
                    fi
                fi
                if [[ "$ch" == '"' ]]; then
                    closed=true
                    i=$((i + 1))
                    break
                fi
                token+="$ch"
                i=$((i + 1))
            done
            if [[ "$closed" != true ]]; then
                return 1
            fi
            SELECTED_APPS+=("$token")
        elif [[ "$ch" == "'" ]]; then
            i=$((i + 1))
            local closed=false
            while ((i < len)); do
                ch="${text:i:1}"
                if [[ "$ch" == "'" ]]; then
                    closed=true
                    i=$((i + 1))
                    break
                fi
                token+="$ch"
                i=$((i + 1))
            done
            if [[ "$closed" != true ]]; then
                return 1
            fi
            SELECTED_APPS+=("$token")
        else
            while ((i < len)); do
                ch="${text:i:1}"
                if [[ "$ch" == " " || "$ch" == $'\t' || "$ch" == $'\r' || "$ch" == $'\n' || "$ch" == "#" ]]; then
                    break
                fi
                token+="$ch"
                i=$((i + 1))
            done
            if [[ -n "$token" ]]; then
                SELECTED_APPS+=("$token")
            fi
        fi
    done
    return 0
}

load_config_file() {
    local config_file="$1"
    if [[ ! -r "$config_file" ]]; then
        log_error "Arquivo de configuração ilegível ou não encontrado: $config_file"
        return 1
    fi

    local line="" trimmed="" key="" raw_val="" val=""
    local lineno=0 in_selected_apps=false

    while IFS= read -r line || [[ -n "$line" ]]; do
        lineno=$((lineno + 1))
        line="${line%$'\r'}"
        trimmed=$(_trim_whitespace "$line")

        if [[ "$in_selected_apps" == true ]]; then
            if [[ "$trimmed" == *")"* ]]; then
                local before_close="${trimmed%%)*}"
                local after_close
                after_close=$(_trim_whitespace "${trimmed#*)}")
                if [[ -n "$after_close" && "${after_close:0:1}" != "#" ]]; then
                    log_error "Sintaxe inválida após ')' em ${config_file}:${lineno}"
                    return 1
                fi
                if ! _parse_config_array_tokens "$before_close"; then
                    log_error "Erro ao ler SELECTED_APPS em ${config_file}:${lineno}"
                    return 1
                fi
                in_selected_apps=false
            else
                if ! _parse_config_array_tokens "$trimmed"; then
                    log_error "Erro ao ler SELECTED_APPS em ${config_file}:${lineno}"
                    return 1
                fi
            fi
            continue
        fi

        if [[ -z "$trimmed" || "${trimmed:0:1}" == "#" ]]; then
            continue
        fi

        if [[ ! "$trimmed" =~ ^([A-Z_][A-Z0-9_]*)=(.*)$ ]]; then
            log_error "Sintaxe inválida em ${config_file}:${lineno}: ${trimmed}"
            return 1
        fi

        key="${BASH_REMATCH[1]}"
        raw_val="${BASH_REMATCH[2]}"

        if [[ "$key" == "SELECTED_APPS" ]]; then
            raw_val=$(_trim_whitespace "$raw_val")
            if [[ "${raw_val:0:1}" != "(" ]]; then
                log_error "SELECTED_APPS deve usar formato de array (...) em ${config_file}:${lineno}"
                return 1
            fi
            SELECTED_APPS=()
            local inner="${raw_val:1}"
            if [[ "$inner" == *")"* ]]; then
                local before_close="${inner%%)*}"
                local after_close
                after_close=$(_trim_whitespace "${inner#*)}")
                if [[ -n "$after_close" && "${after_close:0:1}" != "#" ]]; then
                    log_error "Sintaxe inválida após ')' em ${config_file}:${lineno}"
                    return 1
                fi
                if ! _parse_config_array_tokens "$before_close"; then
                    log_error "Erro ao ler SELECTED_APPS em ${config_file}:${lineno}"
                    return 1
                fi
            else
                if ! _parse_config_array_tokens "$inner"; then
                    log_error "Erro ao ler SELECTED_APPS em ${config_file}:${lineno}"
                    return 1
                fi
                in_selected_apps=true
            fi
            continue
        fi

        if ! val=$(_unquote_config_scalar "$raw_val"); then
            log_error "Valor malformado para ${key} em ${config_file}:${lineno}"
            return 1
        fi

        case "$key" in
            AUR_HELPER)         AUR_HELPER="$val" ;;
            SHELLY_PKG)         SHELLY_PKG="$val" ;;
            PAMAC_PKG)          PAMAC_PKG="$val" ;;
            DNS_PROVIDER)       DNS_PROVIDER="$val" ;;
            DNS_SERVERS)        DNS_SERVERS="$val" ;;
            LOG_LEVEL)
                LOG_LEVEL="$val"
                CONFIG_LOG_LEVEL_SET=true
                ;;
            MIRROR_COUNTRIES)   MIRROR_COUNTRIES="$val" ;;
            WELLARCH_ZSH_THEME)
                WELLARCH_ZSH_THEME="$val"
                CONFIG_ZSH_THEME_SET=true
                ;;
            DOWNLOAD_TIMEOUT)
                DOWNLOAD_TIMEOUT="$val"
                DOWNLOAD_TIMEOUT_EXPLICIT=true
                ;;
            DOWNLOAD_RETRIES)   DOWNLOAD_RETRIES="$val" ;;
            DOWNLOAD_BACKOFF)   DOWNLOAD_BACKOFF="$val" ;;
            SKIP_UPDATE)        SKIP_UPDATE="$val" ;;
            SKIP_MIRRORS)       SKIP_MIRRORS="$val" ;;
            SKIP_CHAOTIC)       SKIP_CHAOTIC="$val" ;;
            SKIP_FLATPAK)       SKIP_FLATPAK="$val" ;;
            SKIP_SHELLY)        SKIP_SHELLY="$val" ;;
            SKIP_PAMAC)         SKIP_PAMAC="$val" ;;
            SKIP_EXTRAS)        SKIP_EXTRAS="$val" ;;
            SKIP_LINUXTOYS)     SKIP_LINUXTOYS="$val" ;;
            SKIP_DNS)           SKIP_DNS="$val" ;;
            SKIP_SHELL)         SKIP_SHELL="$val" ;;
            SKIP_CLEANUP)       SKIP_CLEANUP="$val" ;;
            SKIP_GPU)           SKIP_GPU="$val" ;;
            FORCE_RESOLV_LOCK)  FORCE_RESOLV_LOCK="$val" ;;
            SKIP_RESOLV_CONF)   SKIP_RESOLV_CONF="$val" ;;
            RESTART_SYSTEM)     RESTART_SYSTEM="$val" ;;
            REMOVE_ORPHANS)     REMOVE_ORPHANS="$val" ;;
            VERBOSE)            VERBOSE="$val" ;;
            POST_CHECK)         POST_CHECK="$val" ;;
            *)
                log_warn "Chave desconhecida em ${config_file}:${lineno}: ${key} (ignorada)"
                ;;
        esac
    done < "$config_file"

    if [[ "$in_selected_apps" == true ]]; then
        log_error "SELECTED_APPS não fechado com ')' em ${config_file}"
        return 1
    fi

    return 0
}

_normalize_bool_var() {
    local var_name="$1"
    local val="${!var_name:-false}"
    val="${val,,}"
    if [[ "$val" != "true" && "$val" != "false" ]]; then
        log_error "Valor booleano inválido para ${var_name}: '${!var_name}' (use true ou false)"
        return 1
    fi
    printf -v "$var_name" '%s' "$val"
    return 0
}

validate_config() {
    AUR_HELPER="${AUR_HELPER:-paru}"
    AUR_HELPER="${AUR_HELPER,,}"
    if [[ "$AUR_HELPER" != "paru" && "$AUR_HELPER" != "yay" ]]; then
        log_error "AUR_HELPER inválido: '${AUR_HELPER}' (use paru ou yay)"
        return 1
    fi

    PAMAC_PKG="${PAMAC_PKG:-pamac-all}"
    PAMAC_PKG="${PAMAC_PKG,,}"
    if [[ "$PAMAC_PKG" != "pamac-all" && "$PAMAC_PKG" != "pamac-aur" ]]; then
        log_error "PAMAC_PKG inválido: '${PAMAC_PKG}' (use pamac-all ou pamac-aur)"
        return 1
    fi

    SHELLY_PKG="${SHELLY_PKG:-shelly-bin}"
    if [[ ! "$SHELLY_PKG" =~ ^[a-z0-9][a-z0-9@._+-]*$ ]]; then
        log_error "SHELLY_PKG inválido: '${SHELLY_PKG}'"
        return 1
    fi

    DNS_PROVIDER="${DNS_PROVIDER:-cloudflare}"
    DNS_PROVIDER="${DNS_PROVIDER,,}"
    case "$DNS_PROVIDER" in
        cloudflare|quad9|google|adguard|none) ;;
        *)
            log_error "DNS_PROVIDER inválido: '${DNS_PROVIDER}' (use cloudflare|quad9|google|adguard|none)"
            return 1
            ;;
    esac

    if [[ -n "${DNS_SERVERS:-}" ]]; then
        local -a raw_servers=() cleaned_servers=()
        local srv trimmed_srv
        IFS=',' read -ra raw_servers <<< "$DNS_SERVERS"
        for srv in "${raw_servers[@]}"; do
            trimmed_srv=$(_trim_whitespace "$srv")
            [[ -z "$trimmed_srv" ]] && continue
            if [[ ! "$trimmed_srv" =~ ^[0-9a-fA-F:.]+$ ]]; then
                log_error "Servidor DNS inválido em DNS_SERVERS: '${trimmed_srv}'"
                return 1
            fi
            cleaned_servers+=("$trimmed_srv")
        done
        local saved_ifs="$IFS"
        IFS=','
        DNS_SERVERS="${cleaned_servers[*]}"
        IFS="$saved_ifs"
    fi

    MIRROR_COUNTRIES="${MIRROR_COUNTRIES:-Brazil}"
    if [[ ! "$MIRROR_COUNTRIES" =~ ^[A-Za-z0-9,\ _-]+$ ]]; then
        log_error "MIRROR_COUNTRIES inválido: '${MIRROR_COUNTRIES}'"
        return 1
    fi

    if [[ -n "${WELLARCH_ZSH_THEME:-}" && ! "$WELLARCH_ZSH_THEME" =~ ^[A-Za-z0-9._/-]+$ ]]; then
        log_error "WELLARCH_ZSH_THEME inválido: '${WELLARCH_ZSH_THEME}'"
        return 1
    fi

    if declare -p SELECTED_APPS >/dev/null 2>&1 && [[ ${#SELECTED_APPS[@]} -gt 0 ]]; then
        local app
        for app in "${SELECTED_APPS[@]}"; do
            if [[ ! "$app" =~ ^[A-Za-z0-9._-]+$ ]]; then
                log_error "ID de aplicativo Flatpak inválido em SELECTED_APPS: '${app}'"
                return 1
            fi
        done
    fi

    local bool_var
    for bool_var in \
        SKIP_UPDATE SKIP_MIRRORS SKIP_CHAOTIC SKIP_FLATPAK SKIP_SHELLY \
        SKIP_PAMAC SKIP_EXTRAS SKIP_LINUXTOYS SKIP_DNS SKIP_SHELL \
        SKIP_CLEANUP SKIP_GPU FORCE_RESOLV_LOCK SKIP_RESOLV_CONF \
        RESTART_SYSTEM REMOVE_ORPHANS VERBOSE POST_CHECK; do
        _normalize_bool_var "$bool_var" || return 1
    done

    DOWNLOAD_TIMEOUT="${DOWNLOAD_TIMEOUT:-300}"
    if [[ ! "$DOWNLOAD_TIMEOUT" =~ ^[0-9]+$ ]]; then
        log_error "DOWNLOAD_TIMEOUT inválido: '${DOWNLOAD_TIMEOUT}' (use inteiro >= 0)"
        return 1
    fi

    DOWNLOAD_RETRIES="${DOWNLOAD_RETRIES:-3}"
    if [[ ! "$DOWNLOAD_RETRIES" =~ ^[0-9]+$ || $((10#$DOWNLOAD_RETRIES)) -lt 1 ]]; then
        log_error "DOWNLOAD_RETRIES inválido: '${DOWNLOAD_RETRIES}' (use inteiro >= 1)"
        return 1
    fi

    DOWNLOAD_BACKOFF="${DOWNLOAD_BACKOFF:-3}"
    if [[ ! "$DOWNLOAD_BACKOFF" =~ ^[0-9]+$ || $((10#$DOWNLOAD_BACKOFF)) -lt 1 ]]; then
        log_error "DOWNLOAD_BACKOFF inválido: '${DOWNLOAD_BACKOFF}' (use inteiro >= 1)"
        return 1
    fi

    LOG_LEVEL="${LOG_LEVEL:-info}"
    set_log_level "$LOG_LEVEL" || return 1

    return 0
}

save_config() {
    local config_file="${1:-$WELLARCH_CONFIG_FILE}"
    mkdir -p "$(dirname "$config_file")"

    local apps_serialized=""
    if declare -p SELECTED_APPS >/dev/null 2>&1 && [[ ${#SELECTED_APPS[@]} -gt 0 ]]; then
        local app escaped_app
        for app in "${SELECTED_APPS[@]}"; do
            escaped_app=$(_escape_config_value "$app")
            apps_serialized+="\"${escaped_app}\" "
        done
        apps_serialized="${apps_serialized% }"
    fi

    local dns_servers_line='# DNS_SERVERS=""'
    if [[ -n "${DNS_SERVERS:-}" ]]; then
        dns_servers_line="DNS_SERVERS=\"$(_escape_config_value "$DNS_SERVERS")\""
    fi

    cat > "$config_file" << EOF
# WELLARCH Configuration File (v${WELLARCH_VERSION})
# Generated on $(date '+%Y-%m-%d %H:%M:%S')

# AUR Helper: paru or yay
AUR_HELPER="$(_escape_config_value "${AUR_HELPER:-paru}")"

# Shelly Package from AUR (default: shelly-bin)
SHELLY_PKG="$(_escape_config_value "${SHELLY_PKG:-shelly-bin}")"

# Pamac Package (optional): pamac-all or pamac-aur
PAMAC_PKG="$(_escape_config_value "${PAMAC_PKG:-pamac-all}")"

# DNS Provider: cloudflare, quad9, google, adguard, or none
DNS_PROVIDER="$(_escape_config_value "${DNS_PROVIDER:-cloudflare}")"
${dns_servers_line}

# Mirror countries for reflector (comma-separated, e.g. "Brazil" or "Brazil,United States")
MIRROR_COUNTRIES="$(_escape_config_value "${MIRROR_COUNTRIES:-Brazil}")"

# Oh My Zsh theme (default: duellj)
WELLARCH_ZSH_THEME="$(_escape_config_value "${WELLARCH_ZSH_THEME:-duellj}")"

# Selected Flatpak app IDs
SELECTED_APPS=(${apps_serialized})

# Skip flags (true/false)
SKIP_UPDATE="$(_escape_config_value "${SKIP_UPDATE:-false}")"
SKIP_MIRRORS="$(_escape_config_value "${SKIP_MIRRORS:-false}")"
SKIP_CHAOTIC="$(_escape_config_value "${SKIP_CHAOTIC:-false}")"
SKIP_FLATPAK="$(_escape_config_value "${SKIP_FLATPAK:-false}")"
SKIP_SHELLY="$(_escape_config_value "${SKIP_SHELLY:-false}")"
SKIP_PAMAC="$(_escape_config_value "${SKIP_PAMAC:-true}")"
SKIP_EXTRAS="$(_escape_config_value "${SKIP_EXTRAS:-false}")"
SKIP_LINUXTOYS="$(_escape_config_value "${SKIP_LINUXTOYS:-false}")"
SKIP_DNS="$(_escape_config_value "${SKIP_DNS:-false}")"
SKIP_SHELL="$(_escape_config_value "${SKIP_SHELL:-false}")"
SKIP_CLEANUP="$(_escape_config_value "${SKIP_CLEANUP:-false}")"
SKIP_GPU="$(_escape_config_value "${SKIP_GPU:-false}")"

# Other options
FORCE_RESOLV_LOCK="$(_escape_config_value "${FORCE_RESOLV_LOCK:-false}")"
SKIP_RESOLV_CONF="$(_escape_config_value "${SKIP_RESOLV_CONF:-false}")"
REMOVE_ORPHANS="$(_escape_config_value "${REMOVE_ORPHANS:-false}")"
RESTART_SYSTEM="$(_escape_config_value "${RESTART_SYSTEM:-false}")"

# Advanced options
DOWNLOAD_TIMEOUT="$(_escape_config_value "${DOWNLOAD_TIMEOUT:-300}")"
DOWNLOAD_RETRIES="$(_escape_config_value "${DOWNLOAD_RETRIES:-3}")"
LOG_LEVEL="$(_escape_config_value "${LOG_LEVEL:-info}")"
EOF

    log_success "Configuração salva em $config_file"
}

# ==============================================================================
# BACKUP, TEMP DIRS AND RESTORE
# ==============================================================================

declare -a BACKUP_FILES=()
declare -a TMP_DIRS=()

backup_file() {
    local src="$1"
    local bak="${2:-${src}.wellarch.bak}"

    if [[ "${DRY_RUN:-false}" == true ]]; then
        log_to_file "(dry-run) backup ${src} -> ${bak}"
        return 0
    fi

    if [[ -L "$src" ]]; then
        log_debug "Pulando backup de symlink para não desreferenciar: $src"
        return 0
    fi

    if [[ -f "$src" && ! -f "$bak" ]]; then
        local bak_dir
        bak_dir="$(dirname "$bak")"
        if [[ $EUID -eq 0 || -w "$bak_dir" ]]; then
            cp -p "$src" "$bak" || return 1
        else
            sudo cp -p "$src" "$bak" || return 1
        fi
        BACKUP_FILES+=("$src|$bak")
        log_info "📄 Backup criado: $bak"
    fi
}

restore_backups() {
    if [[ ${#BACKUP_FILES[@]} -eq 0 ]]; then
        return 0
    fi

    log_warn "Restaurando backups críticos..."
    local pair src bak src_dir attrs restored
    for pair in "${BACKUP_FILES[@]}"; do
        src="${pair%%|*}"
        bak="${pair##*|}"
        if [[ -f "$bak" ]]; then
            if [[ ! -L "$src" && -f "$src" ]] && command -v lsattr >/dev/null 2>&1; then
                attrs=""
                if [[ $EUID -eq 0 ]]; then
                    attrs=$(lsattr "$src" 2>/dev/null | awk '{print $1}' || true)
                else
                    attrs=$(sudo -n lsattr "$src" 2>/dev/null | awk '{print $1}' || sudo lsattr "$src" 2>/dev/null | awk '{print $1}' || true)
                fi
                if [[ "$attrs" == *i* ]]; then
                    if [[ $EUID -eq 0 ]]; then
                        chattr -i "$src" 2>/dev/null || true
                    else
                        sudo -n chattr -i "$src" 2>/dev/null || sudo chattr -i "$src" 2>/dev/null || true
                    fi
                fi
            fi

            src_dir="$(dirname "$src")"
            restored=false
            if [[ $EUID -eq 0 || ( -w "$src_dir" && ( ! -e "$src" || -w "$src" ) ) ]]; then
                if cp -p "$bak" "$src" 2>/dev/null; then
                    restored=true
                fi
            else
                if sudo cp -p "$bak" "$src" 2>/dev/null; then
                    restored=true
                fi
            fi

            if [[ "$restored" == true ]]; then
                log_info "Restaurado: $src"
            else
                log_warn "Falha ao restaurar: $src (backup preservado em $bak)"
            fi
        fi
    done
    BACKUP_FILES=()
}

# ==============================================================================
# TEMPORARY DIRECTORY MANAGEMENT
# ==============================================================================

cleanup_temp_dirs() {
    local d
    for d in "${TMP_DIRS[@]:-}"; do
        if [[ -n "$d" && "$d" == /* && -d "$d" ]]; then
            rm -rf -- "$d" 2>/dev/null || true
            log_debug "Removed temp dir: $d"
        fi
    done
    TMP_DIRS=()
}

# ==============================================================================
# SUDO KEEPALIVE
# ==============================================================================

SUDO_KEEPALIVE_PID=""

start_sudo_keepalive() {
    [[ -n "$SUDO_KEEPALIVE_PID" ]] && return 0

    local parent_pid=$$
    (
        local sleep_pid=""
        trap '[[ -n "${sleep_pid:-}" ]] && kill "$sleep_pid" 2>/dev/null || true; exit 0' TERM INT EXIT
        while kill -0 "$parent_pid" 2>/dev/null; do
            sudo -n -v 2>/dev/null || break
            sleep 60 &
            sleep_pid=$!
            wait "$sleep_pid" 2>/dev/null || true
        done
    ) </dev/null >/dev/null 2>&1 &
    SUDO_KEEPALIVE_PID=$!
}

stop_sudo_keepalive() {
    if [[ -n "$SUDO_KEEPALIVE_PID" ]]; then
        kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
        wait "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
        SUDO_KEEPALIVE_PID=""
    fi
}

# ==============================================================================
# COMMAND EXECUTION HELPERS
# ==============================================================================

try_cmd() {
    local log_file="${LOGFILE:-$WELLARCH_LOG_FILE}"
    local IFS=' '
    mkdir -p "$(dirname "$log_file")"

    if [[ "${DRY_RUN:-false}" == true ]]; then
        log_to_file "(dry-run) $*"
        return 0
    fi

    log_to_file "CMD: $*"
    if [[ "${VERBOSE:-false}" == true ]]; then
        "$@" 2>&1 | tee -a "$log_file"
        return "${PIPESTATUS[0]}"
    else
        "$@" >>"$log_file" 2>&1
    fi
}

_run_with_retry_impl() {
    local use_sudo="$1"
    local label="$2"
    shift 2
    local max_retries="${DOWNLOAD_RETRIES:-3}"
    local backoff="${DOWNLOAD_BACKOFF:-3}"
    local timeout="${DOWNLOAD_TIMEOUT:-300}"
    local attempt=1
    local IFS=' '

    if [[ "${DRY_RUN:-false}" == true ]]; then
        if [[ "$use_sudo" == true ]]; then
            log_to_file "(dry-run) [$label] sudo $*"
        else
            log_to_file "(dry-run) [$label] $*"
        fi
        return 0
    fi

    if [[ ! "$max_retries" =~ ^[0-9]+$ || $((10#$max_retries)) -lt 1 ]]; then
        max_retries=3
    fi
    if [[ ! "$backoff" =~ ^[0-9]+$ || $((10#$backoff)) -lt 1 ]]; then
        backoff=3
    fi
    if [[ ! "$timeout" =~ ^[0-9]+$ ]]; then
        timeout=300
    fi

    local -a cmd=()
    if [[ "$use_sudo" == true && $EUID -ne 0 ]]; then
        cmd+=(sudo)
    fi
    if ((10#$timeout > 0)) && is_installed timeout; then
        cmd+=(timeout "$timeout")
    fi
    cmd+=("$@")

    while true; do
        if try_cmd "${cmd[@]}"; then
            return 0
        fi

        if ((attempt >= 10#$max_retries)); then
            return 1
        fi

        log_warn "[$label] Tentativa ${attempt}/${max_retries} falhou. Aguardando ${backoff}s..."
        sleep "$backoff"
        attempt=$((attempt + 1))
        backoff=$((backoff * 2))
    done
}

run_with_retry() {
    _run_with_retry_impl false "$@"
}

sudo_run() {
    local IFS=' '
    if [[ "${DRY_RUN:-false}" == true ]]; then
        log_to_file "(dry-run) sudo $*"
        return 0
    fi

    if [[ $EUID -eq 0 ]]; then
        try_cmd "$@"
    else
        try_cmd sudo "$@"
    fi
}

sudo_run_retry() {
    _run_with_retry_impl true "$@"
}

pacman_run() {
    sudo_run pacman "$@"
}

# ==============================================================================
# PROGRESS DISPLAY
# ==============================================================================

CURRENT_STEP=0
TOTAL_STEPS=14

show_progress() {
    local step_name="$1"
    if ((TOTAL_STEPS <= 0)); then
        TOTAL_STEPS=1
    fi
    CURRENT_STEP=$((CURRENT_STEP + 1))
    local bar_width=30
    local completed=$((CURRENT_STEP * bar_width / TOTAL_STEPS))
    if ((completed > bar_width)); then
        completed=$bar_width
    elif ((completed < 0)); then
        completed=0
    fi
    local remaining=$((bar_width - completed))
    local bar=""
    local empty=""
    printf -v bar '%*s' "$completed" ''
    printf -v empty '%*s' "$remaining" ''
    bar=${bar// /#}
    empty=${empty// /-}
    printf "${PURPLE}[%s%s]${NC} ${GREEN}%02d/%02d %s${NC}\n" \
        "$bar" "$empty" "$CURRENT_STEP" "$TOTAL_STEPS" "$step_name"
    log_to_file "[${CURRENT_STEP}/${TOTAL_STEPS}] ${step_name}"
}

reset_progress() {
    CURRENT_STEP=0
}

set_total_steps() {
    TOTAL_STEPS="$1"
}

# ==============================================================================
# HARDWARE DETECTION
# ==============================================================================

# Detecta GPU presente no sistema. Retorna: intel|nvidia|amd|none|unknown
detect_gpu() {
    local out=""
    if command -v lspci >/dev/null 2>&1; then
        out=$(lspci -nnk 2>/dev/null | grep -iE 'vga|3d|display' | tr '[:upper:]' '[:lower:]' || true)
    elif command -v lshw >/dev/null 2>&1; then
        out=$(lshw -C display 2>/dev/null | tr '[:upper:]' '[:lower:]' || true)
    else
        echo "unknown"
        return 0
    fi

    if echo "$out" | grep -q "nvidia"; then
        echo "nvidia"
        return 0
    fi
    if echo "$out" | grep -Eiq "amd|advanced micro devices|radeon|amdgpu"; then
        echo "amd"
        return 0
    fi
    if echo "$out" | grep -q "intel"; then
        echo "intel"
        return 0
    fi

    if [[ -z "$out" ]]; then
        echo "none"
    else
        echo "unknown"
    fi
}

is_intel_cpu() {
    grep -qi "GenuineIntel" /proc/cpuinfo 2>/dev/null
}

is_amd_cpu() {
    grep -qi "AuthenticAMD" /proc/cpuinfo 2>/dev/null
}
