#!/bin/bash
# ==============================================================================
# WELLARCH Flatpak Module
# Flatpak and app installation helpers.
# ==============================================================================

wellarch_setup_flatpak() {
    show_progress "Configuração do Flatpak"

    if [[ "${SKIP_FLATPAK:-false}" == true ]]; then
        echo -e "${AMARELO}⏭️  Pulando Flatpak (--skip-flatpak)${NC}"
        add_skipped_step "Configuração do Flatpak"
        return 0
    fi

    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo -e "${AMARELO}(dry-run) configuraria Flatpak e Flathub${NC}"
        return 0
    fi

    if ! is_installed flatpak; then
        echo "📦 Instalando Flatpak..."
        if ! sudo_run_retry "Instalação do Flatpak" pacman -S --needed flatpak --noconfirm; then
            echo -e "${AMARELO}⚠️ Falha ao instalar Flatpak.${NC}"
            FAILED_ITEMS+=("Flatpak")
            return 0
        fi
        INSTALLED_PACKAGES+=("Flatpak")
        record_installed_item pacman flatpak
    else
        echo "✅ Flatpak já está instalado."
    fi

    if ! flatpak remote-list --columns=name 2>/dev/null | grep -Fxq "flathub"; then
        echo "🌐 Adicionando Flathub..."
        if ! run_with_retry "Configuração do Flathub" flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo; then
            echo -e "${AMARELO}⚠️ Falha ao adicionar Flathub.${NC}"
            FAILED_ITEMS+=("Flathub")
            return 0
        fi
        echo -e "${VERDE}✅ Flathub configurado!${NC}"
    else
        echo "✅ Repositório Flathub já ativo. Pulando."
    fi
}

wellarch_install_flatpak_apps() {
    show_progress "Instalação de Apps Flatpak"

    if [[ "${SKIP_FLATPAK:-false}" == true ]]; then
        echo -e "${AMARELO}⏭️  Pulando apps Flatpak (--skip-flatpak)${NC}"
        add_skipped_step "Apps Flatpak"
        return 0
    fi

    if [[ ${#SELECTED_APPS[@]} -eq 0 ]]; then
        echo "ℹ️  Nenhum aplicativo Flatpak selecionado para instalar."
        return 0
    fi

    if [[ "${DRY_RUN:-false}" == true ]]; then
        local app
        for app in "${SELECTED_APPS[@]}"; do
            echo -e "${AMARELO}   (dry-run) instalaria Flatpak: $app${NC}"
        done
        return 0
    fi

    if ! is_installed flatpak; then
        echo -e "${AMARELO}⚠️ Flatpak não está instalado; pulando apps Flatpak.${NC}"
        FAILED_ITEMS+=("Apps Flatpak (flatpak ausente)")
        return 0
    fi

    echo "📱 Instalando aplicativos Flatpak selecionados..."
    local app
    for app in "${SELECTED_APPS[@]}"; do
        if flatpak list --app --columns=application 2>/dev/null | grep -Fxq "$app"; then
            echo -e "   ℹ️  $app já instalado. Pulando."
            continue
        fi

        echo -e "   ⬇️  Instalando $app..."
        if run_with_retry "Instalação do Flatpak $app" flatpak install flathub "$app" -y; then
            INSTALLED_FLATPAKS+=("$app")
            record_installed_item flatpak "$app"
        else
            echo -e "   ${AMARELO}⚠️  Erro. Reparando e tentando novamente...${NC}"
            sudo_run flatpak repair || true
            if run_with_retry "Instalação do Flatpak $app (retry)" flatpak install flathub "$app" -y; then
                INSTALLED_FLATPAKS+=("$app")
                record_installed_item flatpak "$app"
            else
                echo -e "   ${VERMELHO}❌ Falha ao instalar $app${NC}"
                FAILED_ITEMS+=("$app")
            fi
        fi
    done
}
