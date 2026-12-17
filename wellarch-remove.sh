#!/bin/bash
# ==============================================================================
# WELLARCH Remover v16.0.0
# Script para remover/desfazer alterações do WELLARCH
# ==============================================================================

set -euo pipefail
IFS=$'\n\t'

SCRIPT_PATH="${BASH_SOURCE[0]}"
if command -v readlink >/dev/null 2>&1; then
    SCRIPT_PATH="$(readlink -f "$SCRIPT_PATH" 2>/dev/null || printf '%s' "$SCRIPT_PATH")"
fi
SCRIPT_DIR="$(cd -- "$(dirname -- "$SCRIPT_PATH")" && pwd)"

LIB_DIR="${WELLARCH_LIB_DIR:-}"
LIB_COMMON=""
if [[ -n "$LIB_DIR" && -f "${LIB_DIR}/common.sh" ]]; then
    LIB_COMMON="${LIB_DIR}/common.sh"
else
    for candidate in \
        "${SCRIPT_DIR}/lib/common.sh" \
        "$(dirname "$SCRIPT_DIR")/lib/common.sh" \
        "$HOME/.local/lib/wellarch/common.sh" \
        "$HOME/.local/wellarch/lib/common.sh" \
        "/usr/local/lib/wellarch/common.sh" \
        "/usr/lib/wellarch/common.sh"; do
        if [[ -f "$candidate" ]]; then
            LIB_COMMON="$candidate"
            break
        fi
    done
fi

if [[ -n "$LIB_COMMON" ]]; then
    # shellcheck source=lib/common.sh
    source "$LIB_COMMON"
    USING_COMMON_LIB=true
else
    USING_COMMON_LIB=false

    if [[ -t 1 ]]; then
        VERDE='\033[0;32m'
        VERMELHO='\033[0;31m'
        AMARELO='\033[1;33m'
        AZUL='\033[0;36m'
        ROXO='\033[0;35m'
        NC='\033[0m'
    else
        VERDE='' VERMELHO='' AMARELO='' AZUL='' ROXO='' NC=''
    fi

    parar_com_erro() {
        echo -e "${VERMELHO}❌ ERRO: $1 ${NC}" >&2
        exit 1
    }

    is_pkg_installed() {
        pacman -Qi "$1" >/dev/null 2>&1
    }

    join_by_space() {
        local IFS=' '
        printf '%s' "$*"
    }
fi

VERSION="${WELLARCH_VERSION:-16.0.0}"
CONFIG_DIR="${WELLARCH_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/wellarch}"
CACHE_DIR="${WELLARCH_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/wellarch}"
LOGFILE="${CACHE_DIR}/wellarch-remove.log"
MANIFEST_FILE="${WELLARCH_MANIFEST_FILE:-${CONFIG_DIR}/installed-manifest}"
CHAOTIC_KEY_ID="${CHAOTIC_KEY:-3056513887B78AEB}"
SHELLY_PKG="${SHELLY_PKG:-shelly-bin}"

DRY_RUN=false
ASSUME_YES=false

show_help() {
    cat <<EOF
${AZUL}WELLARCH REMOVER v${VERSION}${NC}

${AMARELO}USO:${NC}
  $0 [OPÇÕES]

${AMARELO}OPÇÕES:${NC}
  --dry-run      Simula a remoção sem alterar o sistema
  --yes, -y      Confirma automaticamente a remoção (mantém opções destrutivas/backups em 'n')
  --version      Exibe a versão do script
  --help, -h     Exibe esta ajuda
EOF
}

while [[ $# -gt 0 ]]; do
    case "${1-}" in
    --dry-run)
        DRY_RUN=true
        shift
        ;;
    --yes | -y)
        ASSUME_YES=true
        shift
        ;;
    --version)
        echo -e "WELLARCH REMOVER v${VERSION}"
        exit 0
        ;;
    --help | -h)
        show_help
        exit 0
        ;;
    *)
        echo -e "${VERMELHO}❌ Opção desconhecida: ${1}${NC}" >&2
        echo "Use '$0 --help' para ver as opções disponíveis." >&2
        exit 1
        ;;
    esac
done

if [[ "$USING_COMMON_LIB" != true ]]; then
    log_to_file() {
        local IFS=' '
        local msg="$*"
        msg="${msg//$'\n'/ }"
        mkdir -p "$(dirname "$LOGFILE")"
        echo "$(date '+%Y-%m-%dT%H:%M:%S%z') ${msg}" >> "$LOGFILE"
    }

    prompt_yes_no() {
        local prompt="$1"
        local default="${2:-n}"
        if [[ "${ASSUME_YES:-false}" == true ]]; then
            echo "y"
            return 0
        fi
        local choice=""
        read -r -p "$prompt (s/n) [$default]: " choice || choice=""
        choice="${choice:-$default}"
        [[ "${choice,,}" =~ ^(y|yes|s|sim)$ ]] && echo "y" || echo "n"
    }
fi

# Para ações opcionais/destrutivas (restaurar backups antigos, apagar config/cache),
# respeita o padrão seguro quando --yes está ativo.
prompt_optional_yes_no() {
    local prompt="$1"
    local default="${2:-n}"
    if [[ "${ASSUME_YES:-false}" == true ]]; then
        echo "$default"
        return 0
    fi
    prompt_yes_no "$prompt" "$default"
}

REMOVER_TMP_DIRS=()
# shellcheck disable=SC2317,SC2329
remover_cleanup() {
    if [[ "$USING_COMMON_LIB" == true ]]; then
        stop_sudo_keepalive
    fi
    local d
    for d in "${REMOVER_TMP_DIRS[@]:-}"; do
        if [[ -n "$d" && "$d" == /* && -d "$d" ]]; then
            rm -rf -- "$d" 2>/dev/null || true
        fi
    done
}
trap remover_cleanup EXIT

manifest_contains() {
    grep -Fqx -- "$1|$2" "$MANIFEST_FILE" 2>/dev/null
}

REMOVED_ITEMS=()
FAILED_REMOVALS=()

remove_pacman_pkg() {
    local pkg="$1"
    if ! is_pkg_installed "$pkg"; then
        return 1
    fi
    if [[ "$DRY_RUN" == true ]]; then
        echo -e "   ${AMARELO}(dry-run) removeria pacote pacman: $pkg${NC}"
        REMOVED_ITEMS+=("pacman:$pkg (dry-run)")
        return 0
    fi
    echo "   Removendo $pkg..."
    log_to_file "CMD: sudo pacman -Rns $pkg --noconfirm"
    if sudo pacman -Rns "$pkg" --noconfirm >>"$LOGFILE" 2>&1; then
        echo -e "   ${VERDE}✓ $pkg removido${NC}"
        REMOVED_ITEMS+=("pacman:$pkg")
        return 0
    else
        echo -e "   ${VERMELHO}✗ Falha ao remover $pkg (veja $LOGFILE)${NC}"
        FAILED_REMOVALS+=("pacman:$pkg")
        return 1
    fi
}

# ==============================================================================
# VERIFICAÇÕES INICIAIS
# ==============================================================================
if [[ -t 1 ]]; then
    clear
fi
echo -e "${AZUL}WELLARCH REMOVER v${VERSION}${NC}"
echo -e "${ROXO}:: Script de Desinstalação para WELLARCH ::${NC}"
echo -e "-------------------------------------------------------------"
if [[ "$DRY_RUN" == true ]]; then
    echo -e "${AMARELO}🧪 MODO DRY-RUN: Nenhuma alteração será aplicada.${NC}"
else
    echo -e "${VERMELHO}⚠️  AVISO: Este script removerá alterações feitas pelo WELLARCH${NC}"
fi
echo ""

if [[ "$EUID" -eq 0 ]]; then
    echo -e "${VERMELHO}⚠️  Não rode como root. Use ./wellarch-remove.sh${NC}" >&2
    exit 1
fi

if [[ "$DRY_RUN" != true ]]; then
    mkdir -p "$CACHE_DIR"
    log_to_file "=== WELLARCH REMOVER v${VERSION} iniciado ==="
fi

confirm=$(prompt_yes_no "Tem certeza que deseja remover as alterações do WELLARCH?" "n")
if [[ "$confirm" != "y" ]]; then
    echo -e "${VERDE}Operação cancelada.${NC}"
    exit 0
fi

if [[ "$DRY_RUN" != true ]]; then
    if ! sudo -v; then
        parar_com_erro "Acesso sudo recusado. Você precisa de privilégios sudo."
    fi
    if [[ "$USING_COMMON_LIB" == true ]]; then
        start_sudo_keepalive
    fi
fi

echo -e "${AMARELO}🗑️  Iniciando remoção...${NC}"
echo ""

# 1. Remover AUR Helper
echo -e "${AZUL}1. Removendo AUR Helper...${NC}"
REMOVED_AUR=false
for pkg in paru paru-bin yay yay-bin; do
    if manifest_contains pacman "$pkg" && is_pkg_installed "$pkg"; then
        if remove_pacman_pkg "$pkg"; then
            REMOVED_AUR=true
        fi
    fi
done
if [[ "$REMOVED_AUR" != true ]]; then
    echo -e "   ℹ️  Nenhum AUR Helper instalado pelo WELLARCH encontrado"
fi
echo ""

# 2. Remover Chaotic AUR
echo -e "${AZUL}2. Removendo Chaotic AUR...${NC}"
CHAOTIC_HANDLED=false
if manifest_contains config chaotic-aur && grep -Eq '^[[:space:]]*\[chaotic-aur\][[:space:]]*$' /etc/pacman.conf 2>/dev/null; then
    CHAOTIC_HANDLED=true
    if [[ "$DRY_RUN" == true ]]; then
        echo -e "   ${AMARELO}(dry-run) removeria seção [chaotic-aur] de /etc/pacman.conf e chave ${CHAOTIC_KEY_ID}${NC}"
        REMOVED_ITEMS+=("config:chaotic-aur (dry-run)")
    else
        echo "   Removendo seção [chaotic-aur] de /etc/pacman.conf..."
        chaotic_tmp=$(mktemp -d)
        REMOVER_TMP_DIRS+=("$chaotic_tmp")
        awk '
            /^[[:space:]]*\[chaotic-aur\][[:space:]]*$/ { skip=1; next }
            /^[[:space:]]*\[/ { skip=0 }
            !skip { print }
        ' /etc/pacman.conf > "${chaotic_tmp}/pacman.conf"
        if sudo install -m 644 "${chaotic_tmp}/pacman.conf" /etc/pacman.conf; then
            echo -e "   ${VERDE}✓ Seção [chaotic-aur] removida de /etc/pacman.conf${NC}"
            REMOVED_ITEMS+=("config:chaotic-aur")
        else
            echo -e "   ${VERMELHO}✗ Falha ao atualizar /etc/pacman.conf${NC}"
            FAILED_REMOVALS+=("config:chaotic-aur")
        fi
        sudo pacman-key --delete "$CHAOTIC_KEY_ID" >>"$LOGFILE" 2>&1 || true
        sudo rm -f /var/lib/pacman/sync/chaotic-aur.db /var/lib/pacman/sync/chaotic-aur.db.sig 2>/dev/null || true
    fi
fi

for pkg in chaotic-keyring chaotic-mirrorlist; do
    if (manifest_contains pacman "$pkg" || manifest_contains config chaotic-aur) && is_pkg_installed "$pkg"; then
        CHAOTIC_HANDLED=true
        remove_pacman_pkg "$pkg" || true
    fi
done

if [[ "$CHAOTIC_HANDLED" != true ]]; then
    echo -e "   ℹ️  Chaotic AUR não foi instalado pelo WELLARCH"
fi
echo ""

# 3. Restaurar backups de pacman.conf e mirrorlist (se existirem)
echo -e "${AZUL}3. Backups do Pacman (pacman.conf / mirrorlist)...${NC}"
if [[ -f "/etc/pacman.conf.bak" ]]; then
    echo -e "   ${AMARELO}⚠️  Atenção: restaurar /etc/pacman.conf.bak pode sobrescrever edições feitas após o WELLARCH.${NC}"
    restore_conf=$(prompt_optional_yes_no "Backup encontrado em /etc/pacman.conf.bak. Deseja restaurar?" "n")
    if [[ "$restore_conf" == "y" ]]; then
        if [[ "$DRY_RUN" == true ]]; then
            echo -e "   ${AMARELO}(dry-run) restauraria /etc/pacman.conf.bak -> /etc/pacman.conf${NC}"
        elif sudo mv /etc/pacman.conf.bak /etc/pacman.conf; then
            echo -e "   ${VERDE}✓ pacman.conf restaurado${NC}"
            REMOVED_ITEMS+=("restore:/etc/pacman.conf")
        else
            echo -e "   ${VERMELHO}✗ Falha ao restaurar /etc/pacman.conf${NC}"
            FAILED_REMOVALS+=("restore:/etc/pacman.conf")
        fi
    else
        echo "   ℹ️  Backup mantido em /etc/pacman.conf.bak"
    fi
else
    echo -e "   ℹ️  Nenhum backup de pacman.conf encontrado"
fi

if [[ -f "/etc/pacman.d/mirrorlist.wellarch.bak" ]]; then
    restore_mirrors=$(prompt_optional_yes_no "Backup encontrado em /etc/pacman.d/mirrorlist.wellarch.bak. Deseja restaurar?" "n")
    if [[ "$restore_mirrors" == "y" ]]; then
        if [[ "$DRY_RUN" == true ]]; then
            echo -e "   ${AMARELO}(dry-run) restauraria /etc/pacman.d/mirrorlist.wellarch.bak${NC}"
        elif sudo mv /etc/pacman.d/mirrorlist.wellarch.bak /etc/pacman.d/mirrorlist; then
            echo -e "   ${VERDE}✓ mirrorlist restaurada${NC}"
            REMOVED_ITEMS+=("restore:/etc/pacman.d/mirrorlist")
        else
            echo -e "   ${VERMELHO}✗ Falha ao restaurar mirrorlist${NC}"
            FAILED_REMOVALS+=("restore:/etc/pacman.d/mirrorlist")
        fi
    else
        echo "   ℹ️  Backup mantido em /etc/pacman.d/mirrorlist.wellarch.bak"
    fi
fi

if manifest_contains pacman reflector && is_pkg_installed reflector; then
    remove_reflector=$(prompt_optional_yes_no "Remover pacote reflector (instalado pelo WELLARCH)?" "n")
    if [[ "$remove_reflector" == "y" ]]; then
        remove_pacman_pkg reflector || true
    fi
fi
echo ""

# 4. Remover Shelly
echo -e "${AZUL}4. Removendo Shelly...${NC}"
REMOVED_SHELLY=false
declare -A SEEN_SHELLY=()
for pkg in "$SHELLY_PKG" shelly-bin shelly; do
    [[ -n "${SEEN_SHELLY[$pkg]+x}" ]] && continue
    SEEN_SHELLY["$pkg"]=1
    if manifest_contains pacman "$pkg" && is_pkg_installed "$pkg"; then
        if remove_pacman_pkg "$pkg"; then
            REMOVED_SHELLY=true
        fi
    fi
done
if [[ "$REMOVED_SHELLY" != true ]]; then
    echo -e "   ℹ️  Shelly não foi instalado pelo WELLARCH"
fi
echo ""

# 5. Remover Pamac
echo -e "${AZUL}5. Removendo Pamac...${NC}"
packages_to_remove=()
for pkg in pamac-all pamac-aur; do
    if manifest_contains pacman "$pkg" && is_pkg_installed "$pkg"; then
        packages_to_remove+=("$pkg")
    fi
done
if ((${#packages_to_remove[@]} > 0)); then
    echo "   Pacotes Pamac encontrados: $(join_by_space "${packages_to_remove[@]}")"
    for pkg in "${packages_to_remove[@]}"; do
        remove_pacman_pkg "$pkg" || true
    done
else
    echo -e "   ℹ️  Pamac não foi instalado pelo WELLARCH"
fi
echo ""

# 6. Remover Apps e Temas Essenciais
echo -e "${AZUL}6. Removendo apps e temas essenciais...${NC}"
EXTRA_PKGS=(
    "fluent-cursor-theme-git"
    "fluent-cursor-theme"
    "cursor-fluent"
    "gnome-themes-extra"
    "code"
    "visual-studio-code-bin"
    "gdm-settings"
)
REMOVED_EXTRA=false
for pkg in "${EXTRA_PKGS[@]}"; do
    if manifest_contains pacman "$pkg" && is_pkg_installed "$pkg"; then
        if remove_pacman_pkg "$pkg"; then
            REMOVED_EXTRA=true
        fi
    fi
done
if [[ "$REMOVED_EXTRA" != true ]]; then
    echo -e "   ℹ️  Nenhum app/tema essencial instalado pelo WELLARCH"
fi
echo ""

# 7. Remover LinuxToys
echo -e "${AZUL}7. Removendo LinuxToys...${NC}"
REMOVED_LT=false
for pkg in linuxtoys-bin linuxtoys; do
    if manifest_contains pacman "$pkg" && is_pkg_installed "$pkg"; then
        if remove_pacman_pkg "$pkg"; then
            REMOVED_LT=true
        fi
    fi
done
MARKER_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/linuxtoys_installed.marker"
if [[ -f "$MARKER_FILE" && "$DRY_RUN" != true ]]; then
    rm -f "$MARKER_FILE"
fi
if [[ "$REMOVED_LT" != true ]]; then
    echo -e "   ℹ️  LinuxToys não foi instalado pelo WELLARCH"
fi
echo ""

# 8. Remover Flatpak e aplicativos
echo -e "${AZUL}8. Removendo Flatpak e aplicativos...${NC}"
if manifest_contains pacman flatpak || grep -q '^flatpak|' "$MANIFEST_FILE" 2>/dev/null; then
    if [[ -f "$MANIFEST_FILE" ]]; then
        if command -v flatpak >/dev/null 2>&1; then
            while IFS='|' read -r type app; do
                if [[ "$type" == flatpak && -n "$app" ]]; then
                    if [[ "$DRY_RUN" == true ]]; then
                        echo -e "   ${AMARELO}(dry-run) removeria Flatpak: $app${NC}"
                        REMOVED_ITEMS+=("flatpak:$app (dry-run)")
                    else
                        if ! flatpak list --app --columns=application 2>/dev/null | grep -Fxq "$app"; then
                            continue
                        fi
                        if sudo flatpak uninstall --system "$app" -y --noninteractive >>"$LOGFILE" 2>&1 || \
                            flatpak uninstall "$app" -y --noninteractive >>"$LOGFILE" 2>&1; then
                            echo -e "   ${VERDE}✓ Flatpak $app removido${NC}"
                            REMOVED_ITEMS+=("flatpak:$app")
                        else
                            echo -e "   ${VERMELHO}✗ Falha ao remover Flatpak $app (veja $LOGFILE)${NC}"
                            FAILED_REMOVALS+=("flatpak:$app")
                        fi
                    fi
                fi
            done < "$MANIFEST_FILE"
        elif grep -q '^flatpak|' "$MANIFEST_FILE" 2>/dev/null; then
            echo -e "   ${AMARELO}⚠️  Comando flatpak não encontrado; pulando apps Flatpak.${NC}"
        fi
    fi
    if manifest_contains pacman flatpak && is_pkg_installed flatpak; then
        remove_pacman_pkg flatpak || true
    fi
else
    echo -e "   ℹ️  Flatpak não foi instalado pelo WELLARCH"
fi
echo ""

# 9. Remover configuração de DNS
echo -e "${AZUL}9. Removendo configuração de DNS...${NC}"
DNS_CHANGED=false
if manifest_contains config nm-dns && [[ -f "/etc/NetworkManager/conf.d/99-dns-provider.conf" ]]; then
    if [[ "$DRY_RUN" == true ]]; then
        echo -e "   ${AMARELO}(dry-run) removeria /etc/NetworkManager/conf.d/99-dns-provider.conf${NC}"
    else
        sudo rm -f /etc/NetworkManager/conf.d/99-dns-provider.conf
        REMOVED_ITEMS+=("config:nm-dns")
    fi
    DNS_CHANGED=true
fi
if manifest_contains config systemd-resolved-dns && [[ -f "/etc/systemd/resolved.conf.d/99-wellarch-dns.conf" ]]; then
    if [[ "$DRY_RUN" == true ]]; then
        echo -e "   ${AMARELO}(dry-run) removeria /etc/systemd/resolved.conf.d/99-wellarch-dns.conf${NC}"
    else
        sudo rm -f /etc/systemd/resolved.conf.d/99-wellarch-dns.conf
        REMOVED_ITEMS+=("config:systemd-resolved-dns")
    fi
    DNS_CHANGED=true
fi
if [[ -f "$MANIFEST_FILE" ]] && grep -q '^nm-conn|' "$MANIFEST_FILE" 2>/dev/null; then
    if command -v nmcli >/dev/null 2>&1; then
        while IFS='|' read -r type conn_uuid; do
            if [[ "$type" == "nm-conn" && -n "$conn_uuid" ]]; then
                if [[ "$DRY_RUN" == true ]]; then
                    echo -e "   ${AMARELO}(dry-run) reverteria DNS da conexão NetworkManager: $conn_uuid${NC}"
                else
                    if sudo nmcli connection modify uuid "$conn_uuid" ipv4.dns "" ipv6.dns "" ipv4.ignore-auto-dns no ipv6.ignore-auto-dns no >>"$LOGFILE" 2>&1; then
                        sudo nmcli connection up uuid "$conn_uuid" >>"$LOGFILE" 2>&1 || true
                        echo -e "   ${VERDE}✓ DNS da conexão $conn_uuid revertido${NC}"
                        REMOVED_ITEMS+=("nm-conn:$conn_uuid")
                    else
                        echo -e "   ${AMARELO}⚠️  Conexão $conn_uuid não encontrada ou não revertida${NC}"
                    fi
                fi
                DNS_CHANGED=true
            fi
        done < "$MANIFEST_FILE"
    fi
fi
if [[ ! -L "/etc/resolv.conf" && -f "/etc/resolv.conf" ]] && command -v lsattr >/dev/null 2>&1; then
    resolv_attrs=$(sudo lsattr /etc/resolv.conf 2>/dev/null | awk '{print $1}' || true)
    if [[ "$resolv_attrs" == *i* ]]; then
        if [[ "$DRY_RUN" == true ]]; then
            echo -e "   ${AMARELO}(dry-run) removeria atributo +i de /etc/resolv.conf${NC}"
        else
            echo "   Removendo travamento de /etc/resolv.conf..."
            sudo chattr -i /etc/resolv.conf || true
            REMOVED_ITEMS+=("config:resolv-lock")
        fi
        DNS_CHANGED=true
    fi
fi
if [[ -f "/etc/resolv.conf.wellarch.bak" ]]; then
    if [[ -L "/etc/resolv.conf" ]]; then
        echo -e "   ${AMARELO}⚠️  /etc/resolv.conf é um symlink gerenciado pelo sistema; não sobrescrevendo com o backup.${NC}"
    elif [[ "$DRY_RUN" == true ]]; then
        echo -e "   ${AMARELO}(dry-run) restauraria /etc/resolv.conf.wellarch.bak -> /etc/resolv.conf${NC}"
        DNS_CHANGED=true
    else
        echo "   Restaurando backup do resolv.conf..."
        if sudo mv /etc/resolv.conf.wellarch.bak /etc/resolv.conf; then
            REMOVED_ITEMS+=("restore:/etc/resolv.conf")
            DNS_CHANGED=true
        else
            FAILED_REMOVALS+=("restore:/etc/resolv.conf")
        fi
    fi
fi
if [[ "$DNS_CHANGED" == true ]]; then
    if [[ "$DRY_RUN" != true ]] && command -v systemctl >/dev/null 2>&1; then
        if systemctl is-active --quiet systemd-resolved; then
            sudo systemctl restart systemd-resolved || true
        fi
        if systemctl is-active --quiet NetworkManager; then
            sudo systemctl restart NetworkManager || true
        fi
    fi
    echo -e "   ${VERDE}✓ Configuração de DNS revertida${NC}"
else
    echo -e "   ℹ️  Configuração de DNS do WELLARCH não encontrada"
fi
echo ""

# 10. Limpeza de configurações, manifesto e cache WELLARCH
echo -e "${AZUL}10. Limpando configurações, manifesto e cache do WELLARCH...${NC}"
if [[ "$DRY_RUN" != true ]]; then
    if [[ ${#FAILED_REMOVALS[@]} -eq 0 && -f "$MANIFEST_FILE" ]]; then
        rm -f "$MANIFEST_FILE"
        echo -e "   ${VERDE}✓ Manifesto removido${NC}"
    elif [[ ${#FAILED_REMOVALS[@]} -gt 0 && -f "$MANIFEST_FILE" ]]; then
        echo -e "   ${AMARELO}⚠️  Manifesto mantido em $MANIFEST_FILE devido a falhas para permitir nova tentativa.${NC}"
    fi
    log_to_file "=== WELLARCH REMOVER v${VERSION} finalizado (removidos=${#REMOVED_ITEMS[@]}, falhas=${#FAILED_REMOVALS[@]}) ==="
fi

if [[ -d "$CONFIG_DIR" ]]; then
    remove_config=$(prompt_optional_yes_no "Remover configurações do WELLARCH em ${CONFIG_DIR}?" "n")
    if [[ "$remove_config" == "y" ]]; then
        if [[ "$DRY_RUN" == true ]]; then
            echo -e "   ${AMARELO}(dry-run) removeria ${CONFIG_DIR}${NC}"
        else
            rm -rf -- "$CONFIG_DIR"
            echo -e "   ${VERDE}✓ Configurações removidas${NC}"
        fi
    fi
fi

CACHE_REMOVED=false
if [[ -d "$CACHE_DIR" ]]; then
    remove_cache=$(prompt_optional_yes_no "Remover cache e logs do WELLARCH em ${CACHE_DIR}?" "n")
    if [[ "$remove_cache" == "y" ]]; then
        if [[ "$DRY_RUN" == true ]]; then
            echo -e "   ${AMARELO}(dry-run) removeria ${CACHE_DIR}${NC}"
        else
            rm -rf -- "$CACHE_DIR"
            CACHE_REMOVED=true
            echo -e "   ${VERDE}✓ Cache removido${NC}"
        fi
    fi
fi
echo ""

echo -e "${AZUL}════════════════════════════════════════════════════════════${NC}"
if [[ "$DRY_RUN" == true ]]; then
    echo -e "${AMARELO}🧪 SIMULAÇÃO DE REMOÇÃO CONCLUÍDA (DRY-RUN)${NC}"
elif [[ ${#FAILED_REMOVALS[@]} -gt 0 ]]; then
    echo -e "${AMARELO}⚠️  REMOÇÃO CONCLUÍDA COM ${#FAILED_REMOVALS[@]} FALHA(S)${NC}"
else
    echo -e "${VERDE}✓ REMOÇÃO COMPLETA${NC}"
fi
echo -e "${AZUL}════════════════════════════════════════════════════════════${NC}"
echo ""

if [[ ${#REMOVED_ITEMS[@]} -gt 0 ]]; then
    echo -e "${AMARELO}🗑️  ITENS REMOVIDOS/REVERTIDOS (${#REMOVED_ITEMS[@]}):${NC}"
    for item in "${REMOVED_ITEMS[@]}"; do
        echo -e "   ${VERDE}✓${NC} $item"
    done
    echo ""
else
    echo -e "${AMARELO}ℹ️  Nenhum item precisou ser removido.${NC}"
    echo ""
fi

if [[ ${#FAILED_REMOVALS[@]} -gt 0 ]]; then
    echo -e "${VERMELHO}❌ ITENS COM FALHA (${#FAILED_REMOVALS[@]}):${NC}"
    for item in "${FAILED_REMOVALS[@]}"; do
        echo -e "   ${VERMELHO}✗${NC} $item"
    done
    echo ""
fi

echo -e "${AMARELO}ℹ️  NOTAS (ITENS PRESERVADOS INTENCIONALMENTE):${NC}"
echo "   • Arquivos pessoais criados pelos apps foram preservados"
echo "   • Pacotes de base/sistema (base-devel, git, curl, zsh, pacman-contrib, intel-ucode/amd-ucode) e Oh My Zsh são mantidos por segurança"
echo "   • Instalação local do WELLARCH (se usada via install.sh) pode ser removida com:"
echo "     rm -rf ~/.local/wellarch ~/.local/bin/wellarch ~/.local/bin/wellarch-remove.sh"
if [[ -f "/etc/pacman.conf.bak" ]]; then
    echo "   • Backup de pacman.conf mantido em /etc/pacman.conf.bak"
fi
if [[ "$CACHE_REMOVED" != true && "$DRY_RUN" != true ]]; then
    echo "   • Log disponível em: $LOGFILE"
fi
echo ""

if [[ ${#FAILED_REMOVALS[@]} -gt 0 ]]; then
    exit 1
fi

exit 0
