#!/bin/bash
# ==============================================================================
# WELLARCH Packages Module
# Shelly (default), Pamac (optional), themes, and extra applications.
# ==============================================================================

wellarch_install_shelly() {
    show_progress "Instalação do Shelly"

    if [[ "${SKIP_SHELLY:-false}" == true ]]; then
        echo -e "${AMARELO}⏭️  Pulando Shelly (--skip-shelly)${NC}"
        add_skipped_step "Instalação do Shelly"
        return 0
    fi

    local shelly_pkg="${SHELLY_PKG:-shelly-bin}"

    if is_pkg_installed "$shelly_pkg" || is_pkg_installed "shelly" || is_installed shelly; then
        echo "✅ Shelly já está instalado. Pulando."
        return 0
    fi

    echo "🛍️  Instalando Shelly ($shelly_pkg)..."
    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo -e "${AMARELO}(dry-run) instalaria Shelly ($shelly_pkg)${NC}"
        return 0
    fi

    local -a shelly_candidates=("$shelly_pkg")
    if [[ "$shelly_pkg" != "shelly" ]]; then
        shelly_candidates+=("shelly")
    fi

    if ! install_pkg_preferred "Shelly" "${shelly_candidates[@]}"; then
        log_warn "Falha ao instalar Shelly; continuando com as próximas etapas."
    fi
}

wellarch_install_pamac() {
    show_progress "Instalação do Pamac"

    if [[ "${SKIP_PAMAC:-true}" == true ]]; then
        echo -e "${AMARELO}⏭️  Pulando Pamac (--skip-pamac / opcional)${NC}"
        add_skipped_step "Instalação do Pamac"
        return 0
    fi

    local pamac_pkg="${PAMAC_PKG:-pamac-all}"

    if is_installed pamac; then
        local existing_pamac="pamac"
        if is_pkg_installed pamac-all; then
            existing_pamac="pamac-all"
        elif is_pkg_installed pamac-aur; then
            existing_pamac="pamac-aur"
        fi
        echo "✅ Pamac já está instalado (${existing_pamac}). Pulando."
        return 0
    fi

    echo "🛍️  Instalando $pamac_pkg..."
    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo -e "${AMARELO}(dry-run) instalaria $pamac_pkg${NC}"
        return 0
    fi

    if ! install_pkg_preferred "Pamac" "$pamac_pkg"; then
        log_warn "Falha ao instalar $pamac_pkg (possível incompatibilidade temporária com pacman/libalpm no Arch). Continuando."
    fi
}

wellarch_install_extras() {
    show_progress "Temas, Aplicativos e Ferramentas"

    if [[ "${SKIP_EXTRAS:-false}" == true ]]; then
        echo -e "${AMARELO}⏭️  Pulando apps e temas essenciais (--skip-extras)${NC}"
        add_skipped_step "Apps e Temas Essenciais"
        return 0
    fi

    local had_failure=false

    # Temas
    echo -e "${AZUL}🎨 Instalando Temas...${NC}"
    if ! install_pkg_preferred "Cursor Fluent" "fluent-cursor-theme-git" "fluent-cursor-theme"; then
        had_failure=true
    fi
    if ! install_pkg_preferred "GNOME Themes Extra" "gnome-themes-extra"; then
        had_failure=true
    fi

    # Aplicativos
    echo -e "${AZUL}📱 Instalando Aplicativos...${NC}"
    if is_pkg_installed gdm; then
        if ! install_pkg_preferred "GDM Settings" "gdm-settings"; then
            had_failure=true
        fi
    else
        echo "ℹ️  GDM não detectado; pulando GDM Settings."
    fi

    # Ferramentas de Desenvolvimento
    echo -e "${AZUL}⚙️  Instalando Ferramentas de Desenvolvimento...${NC}"
    if ! install_pkg_preferred "Visual Studio Code" "visual-studio-code-bin"; then
        had_failure=true
    fi

    if [[ "$had_failure" == true ]]; then
        echo -e "${AMARELO}⚠️  Etapa de temas e aplicativos concluída com falhas.${NC}"
    else
        echo -e "${VERDE}✅ Etapa de temas e aplicativos concluída!${NC}"
    fi
}
