#!/bin/bash
# ==============================================================================
# WELLARCH Remover v16.0.0
# Script para remover/desfazer alterações do WELLARCH
# ==============================================================================

set -euo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

LIB_COMMON=""
for candidate in \
    "${SCRIPT_DIR}/lib/common.sh" \
    "$HOME/.local/wellarch/lib/common.sh" \
    "/usr/local/lib/wellarch/common.sh"; do
    if [[ -f "$candidate" ]]; then
        LIB_COMMON="$candidate"
        break
    fi
done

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
        echo -e "${VERMELHO}❌ ERRO: $1 ${NC}"
        exit 1
    }

    is_pkg_installed() {
        pacman -Qi "$1" >/dev/null 2>&1
    }
fi

VERSION="${WELLARCH_VERSION:-16.0.0}"
LOGFILE="${HOME}/.cache/wellarch/wellarch-remove.log"
mkdir -p "$(dirname "$LOGFILE")"

if [[ "$USING_COMMON_LIB" != true ]]; then
    log_to_file() {
        echo "$(date '+%Y-%m-%dT%H:%M:%S%z') $*" >> "$LOGFILE"
    }

    prompt_yes_no() {
        local prompt="$1"
        local default="${2:-n}"
        local choice
        read -r -p "$prompt (s/n) [$default]: " choice
        choice="${choice:-$default}"
        [[ "${choice,,}" =~ ^(y|yes|s|sim)$ ]] && echo "y" || echo "n"
    }
fi

SHELLY_PKG="${SHELLY_PKG:-shelly-bin}"

# ==============================================================================
# VERIFICAÇÕES INICIAIS
# ==============================================================================
if [[ -t 1 ]]; then
    clear
fi
echo -e "${AZUL}WELLARCH REMOVER v${VERSION}${NC}"
echo -e "${ROXO}:: Script de Desinstalação para WELLARCH ::${NC}"
echo -e "-------------------------------------------------------------"
echo -e "${VERMELHO}⚠️  AVISO: Este script removerá alterações feitas pelo WELLARCH${NC}"
echo ""

log_to_file "=== WELLARCH REMOVER v${VERSION} iniciado ==="

if [ "$EUID" -eq 0 ]; then
    echo -e "${VERMELHO}⚠️  Não rode como root. Use ./wellarch-remove.sh${NC}"
    exit 1
fi

confirm=$(prompt_yes_no "Tem certeza que deseja remover as alterações do WELLARCH?" "n")
if [[ "$confirm" != "y" ]]; then
    echo -e "${VERDE}Operação cancelada.${NC}"
    exit 0
fi

if ! sudo -v; then
    parar_com_erro "Acesso sudo recusado. Você precisa de privilégios sudo."
fi

MANIFEST_FILE="${WELLARCH_MANIFEST_FILE:-${HOME}/.config/wellarch/installed-manifest}"
manifest_contains() {
    grep -Fqx -- "$1|$2" "$MANIFEST_FILE" 2>/dev/null
}

echo -e "${AMARELO}🗑️  Iniciando remoção...${NC}"
echo ""

# 1. Remover AUR Helper
echo -e "${AZUL}1. Removendo AUR Helper...${NC}"
for pkg in paru paru-bin yay yay-bin; do
    if manifest_contains pacman "$pkg" && is_pkg_installed "$pkg"; then
        echo "   Removendo $pkg..."
        sudo pacman -Rns "$pkg" --noconfirm || true
        echo -e "   ${VERDE}✓ $pkg removido${NC}"
    fi
done
echo ""

# 2. Remover Chaotic AUR
echo -e "${AZUL}2. Removendo Chaotic AUR...${NC}"
if manifest_contains config chaotic-aur && grep -q "chaotic-aur" /etc/pacman.conf 2>/dev/null; then
    echo "   Removendo entrada Chaotic AUR de /etc/pacman.conf..."
    sudo sed -i '/\[chaotic-aur\]/,/^$/d' /etc/pacman.conf
    sudo sed -i '/chaotic-mirrorlist/d' /etc/pacman.conf
    sudo pacman-key --delete 3056513887B78AEB 2>/dev/null || true
    sudo pacman -Rns chaotic-keyring chaotic-mirrorlist --noconfirm 2>/dev/null || true
    echo -e "   ${VERDE}✓ Chaotic AUR removido${NC}"
else
    echo -e "   ℹ️  Chaotic AUR não foi instalado pelo WELLARCH"
fi
echo ""

# 3. Restaurar pacman.conf se backup existir
echo -e "${AZUL}3. Restaurando pacman.conf...${NC}"
if [ -f "/etc/pacman.conf.bak" ]; then
    restore_conf=$(prompt_yes_no "Backup encontrado em /etc/pacman.conf.bak. Deseja restaurar?" "n")
    if [[ "$restore_conf" == "y" ]]; then
        sudo mv /etc/pacman.conf.bak /etc/pacman.conf
        echo -e "   ${VERDE}✓ pacman.conf restaurado${NC}"
    else
        echo "   ℹ️  Backup mantido em /etc/pacman.conf.bak"
    fi
else
    echo -e "   ℹ️  Nenhum backup de pacman.conf encontrado"
fi
echo ""

# 4. Remover Shelly
echo -e "${AZUL}4. Removendo Shelly...${NC}"
REMOVED_SHELLY=false
for pkg in "$SHELLY_PKG" shelly-bin shelly; do
    if manifest_contains pacman "$pkg" && is_pkg_installed "$pkg"; then
        echo "   Removendo $pkg..."
        sudo pacman -Rns "$pkg" --noconfirm 2>/dev/null || true
        REMOVED_SHELLY=true
    fi
done
if [[ "$REMOVED_SHELLY" == true ]]; then
    echo -e "   ${VERDE}✓ Shelly removido${NC}"
else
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
    echo "   Removendo ${packages_to_remove[*]}..."
    sudo pacman -Rns "${packages_to_remove[@]}" --noconfirm 2>/dev/null || true
    echo -e "   ${VERDE}✓ Pamac removido${NC}"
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
        echo "   Removendo $pkg..."
        sudo pacman -Rns "$pkg" --noconfirm 2>/dev/null || true
        REMOVED_EXTRA=true
    fi
done
if [[ "$REMOVED_EXTRA" == true ]]; then
    echo -e "   ${VERDE}✓ Apps e temas essenciais removidos${NC}"
else
    echo -e "   ℹ️  Nenhum app/tema essencial instalado pelo WELLARCH"
fi
echo ""

# 7. Remover LinuxToys
echo -e "${AZUL}7. Removendo LinuxToys...${NC}"
REMOVED_LT=false
for pkg in linuxtoys-bin linuxtoys; do
    if manifest_contains pacman "$pkg" && is_pkg_installed "$pkg"; then
        echo "   Removendo $pkg..."
        sudo pacman -Rns "$pkg" --noconfirm 2>/dev/null || true
        REMOVED_LT=true
    fi
done
MARKER_FILE="$HOME/.config/linuxtoys_installed.marker"
if [ -f "$MARKER_FILE" ]; then
    rm -f "$MARKER_FILE"
fi
if [[ "$REMOVED_LT" == true ]]; then
    echo -e "   ${VERDE}✓ LinuxToys removido${NC}"
else
    echo -e "   ℹ️  LinuxToys não foi instalado pelo WELLARCH"
fi
echo ""

# 8. Remover Flatpak e aplicativos
echo -e "${AZUL}8. Removendo Flatpak e aplicativos...${NC}"
if manifest_contains pacman flatpak || grep -q '^flatpak|' "$MANIFEST_FILE" 2>/dev/null; then
    if [[ -f "$MANIFEST_FILE" ]]; then
        while IFS='|' read -r type app; do
            if [[ "$type" == flatpak && -n "$app" ]]; then
                sudo flatpak uninstall --system "$app" -y --noninteractive 2>/dev/null || \
                    flatpak uninstall "$app" -y --noninteractive 2>/dev/null || true
            fi
        done < "$MANIFEST_FILE"
    fi
    if manifest_contains pacman flatpak && is_pkg_installed flatpak; then
        sudo pacman -Rns flatpak --noconfirm || true
    fi
    echo -e "   ${VERDE}✓ Itens Flatpak removidos${NC}"
else
    echo -e "   ℹ️  Flatpak não foi instalado pelo WELLARCH"
fi
echo ""

# 9. Remover configuração de DNS
echo -e "${AZUL}9. Removendo configuração de DNS...${NC}"
DNS_CHANGED=false
if [ -f "/etc/NetworkManager/conf.d/99-dns-provider.conf" ]; then
    sudo rm -f /etc/NetworkManager/conf.d/99-dns-provider.conf
    DNS_CHANGED=true
fi
if [ -f "/etc/systemd/resolved.conf.d/99-wellarch-dns.conf" ]; then
    sudo rm -f /etc/systemd/resolved.conf.d/99-wellarch-dns.conf
    DNS_CHANGED=true
fi
if [ -f "/etc/resolv.conf" ]; then
    if sudo lsattr /etc/resolv.conf 2>/dev/null | awk '{print $1}' | grep -q "i"; then
        echo "   Removendo travamento de /etc/resolv.conf..."
        sudo chattr -i /etc/resolv.conf || true
    fi
fi
if [ -f "/etc/resolv.conf.wellarch.bak" ]; then
    echo "   Restaurando backup do resolv.conf..."
    sudo mv /etc/resolv.conf.wellarch.bak /etc/resolv.conf
    DNS_CHANGED=true
fi
if [[ "$DNS_CHANGED" == true ]]; then
    if command -v systemctl >/dev/null 2>&1; then
        if systemctl is-active --quiet systemd-resolved; then
            sudo systemctl restart systemd-resolved || true
        fi
        if systemctl is-active --quiet NetworkManager; then
            sudo systemctl restart NetworkManager || true
        fi
    fi
    echo -e "   ${VERDE}✓ Configuração de DNS removida${NC}"
else
    echo -e "   ℹ️  Configuração de DNS do WELLARCH não encontrada"
fi
echo ""

# 10. Limpeza de configurações e cache WELLARCH
echo -e "${AZUL}10. Limpando configurações e manifesto do WELLARCH...${NC}"
if [ -d "${HOME}/.config/wellarch" ]; then
    remove_config=$(prompt_yes_no "Remover configurações do WELLARCH em ~/.config/wellarch?" "n")
    if [[ "$remove_config" == "y" ]]; then
        rm -rf "${HOME}/.config/wellarch"
        echo -e "   ${VERDE}✓ Configurações removidas${NC}"
    fi
fi
if [ -d "${HOME}/.cache/wellarch" ]; then
    remove_cache=$(prompt_yes_no "Remover cache do WELLARCH em ~/.cache/wellarch?" "n")
    if [[ "$remove_cache" == "y" ]]; then
        rm -rf "${HOME}/.cache/wellarch"
        echo -e "   ${VERDE}✓ Cache removido${NC}"
    fi
fi
if [[ -f "$MANIFEST_FILE" ]]; then
    rm -f "$MANIFEST_FILE"
fi
echo ""

log_to_file "=== WELLARCH REMOVER v${VERSION} finalizado ==="

echo -e "${AZUL}════════════════════════════════════════════════════════════${NC}"
echo -e "${VERDE}✓ REMOÇÃO COMPLETA${NC}"
echo -e "${AZUL}════════════════════════════════════════════════════════════${NC}"
echo ""
echo -e "${AMARELO}📝 RESUMO:${NC}"
echo "   • AUR Helper removido (se instalado pelo WELLARCH)"
echo "   • Chaotic AUR removido (se configurado pelo WELLARCH)"
echo "   • Shelly / Pamac removidos (se instalados pelo WELLARCH)"
echo "   • Apps/temas essenciais e LinuxToys removidos"
echo "   • Flatpak e aplicativos removidos"
echo "   • Configurações de DNS removidas"
echo ""
echo -e "${AMARELO}ℹ️  NOTAS:${NC}"
echo "   • Arquivos pessoais criados pelos apps foram preservados"
echo "   • Backup de pacman.conf mantido em /etc/pacman.conf.bak se existir"
echo "   • Log disponível em: $LOGFILE"
echo ""

exit 0
