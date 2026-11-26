#!/bin/bash
# ==============================================================================
# WELLARCH LinuxToys Module
# Installs LinuxToys via AUR (linuxtoys-bin / linuxtoys).
# ==============================================================================

wellarch_install_linuxtoys() {
    show_progress "Instalação do LinuxToys"

    if [[ "${SKIP_LINUXTOYS:-false}" == true ]]; then
        echo -e "${AMARELO}⏭️  Pulando LinuxToys (--skip-linuxtoys)${NC}"
        add_skipped_step "Instalação do LinuxToys"
        return 0
    fi

    if is_pkg_installed linuxtoys-bin || is_pkg_installed linuxtoys || is_installed linuxtoys; then
        echo "✅ LinuxToys já está instalado. Pulando."
        return 0
    fi

    echo "🧸 Instalando LinuxToys via AUR..."
    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo -e "${AMARELO}(dry-run) instalaria LinuxToys via AUR (linuxtoys-bin)${NC}"
        return 0
    fi

    ensure_base_devel
    if ! install_pkg_preferred "LinuxToys" "${LINUXTOYS_AUR_PKGS[@]}"; then
        log_warn "Falha ao instalar LinuxToys via AUR; continuando."
        return 0
    fi
}
