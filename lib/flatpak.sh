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
        if ! pacman_run -S --needed flatpak --noconfirm; then
            echo -e "${AMARELO}⚠️ Falha ao instalar Flatpak.${NC}"
            FAILED_ITEMS+=("Flatpak")
            return 0
        fi
        INSTALLED_PACKAGES+=("Flatpak")
        record_installed_item pacman flatpak
    else
        echo "✅ Flatpak já está instalado."
    fi

    local flathub_line=""
    flathub_line=$(flatpak remote-list --system --show-disabled --columns=name,options 2>/dev/null | awk '$1 == "flathub" { print; exit }' || true)
    if [[ -n "$flathub_line" ]]; then
        if [[ "$flathub_line" == *"disabled"* ]]; then
            echo "🌐 Reabilitando repositório Flathub..."
            if ! sudo_run flatpak remote-modify --system --enable flathub; then
                echo -e "${AMARELO}⚠️ Falha ao reabilitar Flathub.${NC}"
                FAILED_ITEMS+=("Flathub")
                return 0
            fi
            echo -e "${VERDE}✅ Repositório Flathub reabilitado!${NC}"
        else
            echo "✅ Repositório Flathub já ativo. Pulando."
        fi
    else
        echo "🌐 Adicionando Flathub..."
        if ! sudo_run_retry "Configuração do Flathub" flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo; then
            echo -e "${AMARELO}⚠️ Falha ao adicionar Flathub.${NC}"
            FAILED_ITEMS+=("Flathub")
            return 0
        fi
        echo -e "${VERDE}✅ Flathub configurado!${NC}"
    fi
}

_wellarch_flatpak_install() {
    local app="$1"
    local label="$2"
    local max_retries="${3:-${DOWNLOAD_RETRIES:-3}}"
    local backoff="${DOWNLOAD_BACKOFF:-3}"
    local base_timeout="${DOWNLOAD_TIMEOUT:-300}"
    local flatpak_timeout=0
    local attempt=1

    if [[ ! "$max_retries" =~ ^[0-9]+$ || $((10#$max_retries)) -lt 1 ]]; then
        max_retries=1
    fi
    if [[ ! "$backoff" =~ ^[0-9]+$ || $((10#$backoff)) -lt 1 ]]; then
        backoff=3
    fi
    if [[ ! "$base_timeout" =~ ^[0-9]+$ ]]; then
        base_timeout=300
    fi

    if [[ "${DOWNLOAD_TIMEOUT_EXPLICIT:-false}" == true ]]; then
        flatpak_timeout=$((10#$base_timeout))
    elif ((10#$base_timeout > 0)); then
        flatpak_timeout=$((10#$base_timeout > 900 ? 10#$base_timeout : 900))
    fi

    if [[ $EUID -ne 0 && -t 0 ]]; then
        sudo -n -v 2>/dev/null || sudo -v || true
    fi

    local -a cmd=()
    if [[ $EUID -ne 0 ]]; then
        cmd+=(sudo -n)
    fi
    if ((flatpak_timeout > 0)) && is_installed timeout; then
        cmd+=(timeout "$flatpak_timeout")
    fi
    cmd+=(flatpak install --system --noninteractive -y flathub "$app")

    while true; do
        if run_quiet_with_progress "$label" "${cmd[@]}"; then
            return 0
        fi

        if ((attempt >= 10#$max_retries)); then
            return 1
        fi

        log_warn "[Flatpak $app] Tentativa ${attempt}/${max_retries} falhou. Aguardando ${backoff}s..."
        sleep "$backoff"
        attempt=$((attempt + 1))
        backoff=$((backoff * 2))
    done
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

    if ! flatpak remote-list --system --columns=name 2>/dev/null | grep -Fxq "flathub"; then
        echo -e "${AMARELO}⚠️ Repositório Flathub indisponível; pulando apps Flatpak.${NC}"
        FAILED_ITEMS+=("Apps Flatpak (Flathub indisponível)")
        return 0
    fi

    echo "📱 Instalando aplicativos Flatpak selecionados..."
    local app detail_hint=""
    if [[ "${VERBOSE:-false}" != true && -t 0 && -t 1 ]]; then
        detail_hint="; pressione 'v' para detalhes"
    fi

    for app in "${SELECTED_APPS[@]}"; do
        if flatpak list --app --columns=application 2>/dev/null | grep -Fxq "$app"; then
            echo -e "   ℹ️  $app já instalado. Pulando."
            continue
        fi

        echo -e "   ⬇️  Instalando $app (pode levar alguns minutos na primeira vez${detail_hint})..."
        if _wellarch_flatpak_install "$app" "   ⬇️  Instalando $app"; then
            echo -e "   ${VERDE}✅ $app instalado!${NC}"
            INSTALLED_FLATPAKS+=("$app")
            record_installed_item flatpak "$app"
        else
            echo -e "   ${AMARELO}⚠️  Erro ao instalar $app. Reparando Flatpak e tentando novamente...${NC}"
            sudo_run flatpak repair --system || true
            if _wellarch_flatpak_install "$app" "   ⬇️  Reinstalando $app" 1; then
                echo -e "   ${VERDE}✅ $app instalado!${NC}"
                INSTALLED_FLATPAKS+=("$app")
                record_installed_item flatpak "$app"
            else
                echo -e "   ${VERMELHO}❌ Falha ao instalar $app (veja o log em ${LOGFILE:-$WELLARCH_LOG_FILE})${NC}"
                FAILED_ITEMS+=("$app")
            fi
        fi
    done
}
