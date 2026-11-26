#!/bin/bash
# ==============================================================================
# WELLARCH Mirrors Module
# Reflector and mirror optimization helpers.
# ==============================================================================

wellarch_setup_reflector() {
    show_progress "Otimização de Mirrors"

    if [[ "${SKIP_MIRRORS:-false}" == true ]]; then
        echo -e "${AMARELO}⏭️  Pulando otimização de mirrors (--skip-mirrors)${NC}"
        add_skipped_step "Otimização de Mirrors"
        return 0
    fi

    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo -e "${AMARELO}(dry-run) pulando atualização de mirrors com reflector${NC}"
        return 0
    fi

    if ! is_installed reflector; then
        echo "🔧 Instalando reflector para ordenação de mirrors..."
        if sudo_run_retry "Instalação do reflector" pacman -S --needed reflector --noconfirm; then
            record_installed_item pacman reflector
        else
            echo -e "${AMARELO}⚠️ Não foi possível instalar reflector automaticamente.${NC}"
            return 0
        fi
    else
        echo "✅ reflector já instalado."
    fi

    echo "🔄 Atualizando /etc/pacman.d/mirrorlist..."
    backup_file /etc/pacman.d/mirrorlist /etc/pacman.d/mirrorlist.wellarch.bak

    if sudo_run reflector --country Brazil --protocol https --latest 15 --sort rate --age 24 --save /etc/pacman.d/mirrorlist; then
        echo -e "${VERDE}✅ Mirrors otimizados (Brasil)!${NC}"
    elif sudo_run reflector --country "Brazil,United States" --protocol https --latest 15 --sort rate --save /etc/pacman.d/mirrorlist; then
        echo -e "${VERDE}✅ Mirrors otimizados (Brasil + EUA)!${NC}"
    elif sudo_run reflector --protocol https --latest 15 --sort rate --save /etc/pacman.d/mirrorlist; then
        echo -e "${VERDE}✅ Mirrors otimizados (global HTTPS)!${NC}"
    else
        echo -e "${AMARELO}⚠️ Falha ao executar reflector; mantendo mirrorlist atual.${NC}"
        return 0
    fi

    INSTALLED_PACKAGES+=("Reflector")
}
