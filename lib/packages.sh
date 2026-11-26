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

    ensure_base_devel
    if ! install_pkg_preferred "Shelly" "$shelly_pkg" "shelly"; then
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
        echo "✅ Pamac já está instalado. Pulando."
        return 0
    fi

    echo "🛍️  Instalando $pamac_pkg..."
    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo -e "${AMARELO}(dry-run) instalaria $pamac_pkg${NC}"
        return 0
    fi

    ensure_base_devel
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

    # Temas
    echo -e "${AZUL}🎨 Instalando Temas...${NC}"
    install_pkg_preferred "Cursor Fluent" "fluent-cursor-theme-git" "fluent-cursor-theme" || true
    install_pkg_preferred "GNOME Themes Extra" "gnome-themes-extra" || true

    # Aplicativos
    echo -e "${AZUL}📱 Instalando Aplicativos...${NC}"
    if is_pkg_installed gdm || [[ "${DRY_RUN:-false}" == true ]]; then
        install_pkg_preferred "GDM Settings" "gdm-settings" || true
    else
        echo "ℹ️  GDM não detectado; pulando GDM Settings."
    fi

    # Ferramentas de Desenvolvimento
    echo -e "${AZUL}⚙️  Instalando Ferramentas de Desenvolvimento...${NC}"
    install_pkg_preferred "Visual Studio Code" "visual-studio-code-bin" || true

    echo -e "${VERDE}✅ Etapa de temas e aplicativos concluída!${NC}"
}
