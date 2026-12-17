#!/bin/bash
# ==============================================================================
# WELLARCH Mirrors Module
# Reflector and mirror optimization helpers.
# ==============================================================================

_fetch_mirrorlist_curl() {
    local countries="${1:-Brazil}"
    if ! is_installed curl; then
        return 1
    fi

    local country_code="BR"
    local upper="${countries^^}"
    if [[ "$upper" =~ (^|,)([A-Z]{2})(,|$) ]]; then
        country_code="${BASH_REMATCH[2]}"
    elif [[ "$upper" == *"BRAZIL"* ]]; then
        country_code="BR"
    elif [[ "$upper" == *"UNITED STATES"* ]]; then
        country_code="US"
    fi

    local tmpdir tmp_list
    tmpdir=$(mktemp -d)
    TMP_DIRS+=("$tmpdir")
    tmp_list="${tmpdir}/mirrorlist"

    local url="https://archlinux.org/mirrorlist/?country=${country_code}&protocol=https&use_mirror_status=on"
    if ! run_with_retry "Download de mirrorlist (${country_code})" curl -fsSL --connect-timeout 10 --max-time 30 -o "$tmp_list" "$url"; then
        return 1
    fi

    sed -i 's/^#Server/Server/' "$tmp_list"
    if [[ ! -s "$tmp_list" ]] || ! grep -Eq '^Server[[:space:]]*=' "$tmp_list"; then
        return 1
    fi

    backup_file /etc/pacman.d/mirrorlist /etc/pacman.d/mirrorlist.wellarch.bak
    if sudo_run install -m 644 "$tmp_list" /etc/pacman.d/mirrorlist; then
        echo -e "${VERDE}✅ Mirrorlist inicial obtida via HTTPS (${country_code})!${NC}"
        return 0
    fi
    return 1
}

wellarch_setup_reflector() {
    show_progress "Otimização de Mirrors"

    if [[ "${SKIP_MIRRORS:-false}" == true ]]; then
        echo -e "${AMARELO}⏭️  Pulando otimização de mirrors (--skip-mirrors)${NC}"
        add_skipped_step "Otimização de Mirrors"
        return 0
    fi

    local countries="${MIRROR_COUNTRIES:-Brazil}"

    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo -e "${AMARELO}(dry-run) pulando atualização de mirrors com reflector (${countries})${NC}"
        return 0
    fi

    if ! is_installed reflector; then
        if [[ "${SKIP_UPDATE:-false}" == true ]]; then
            echo -e "${AMARELO}⚠️  reflector não instalado e --skip-update ativo (evitando pacman -S sem -Syu).${NC}"
            if _fetch_mirrorlist_curl "$countries"; then
                INSTALLED_PACKAGES+=("Mirrors (HTTPS)")
            else
                echo -e "${AMARELO}ℹ️  Mantendo mirrorlist atual.${NC}"
                add_skipped_step "Otimização de Mirrors (reflector ausente com --skip-update)"
            fi
            return 0
        fi

        _fetch_mirrorlist_curl "$countries" || true
        echo "🔧 Instalando reflector com atualização segura (pacman -Syu --needed reflector)..."
        if pacman_run -Syu --needed reflector --noconfirm; then
            record_installed_item pacman reflector
            # shellcheck disable=SC2034  # Lida em wellarch.sh e lib/aur.sh
            SYSTEM_UPDATED=true
        else
            echo -e "${AMARELO}⚠️ Não foi possível instalar reflector automaticamente.${NC}"
            FAILED_ITEMS+=("Reflector")
            return 0
        fi
    else
        echo "✅ reflector já instalado."
    fi

    echo "🔄 Atualizando /etc/pacman.d/mirrorlist (${countries})..."
    local tmpdir tmp_list updated_label=""
    tmpdir=$(mktemp -d)
    TMP_DIRS+=("$tmpdir")
    tmp_list="${tmpdir}/mirrorlist"

    local -a common_opts=(--protocol https --latest 15 --sort rate --connection-timeout 5 --download-timeout 5 --save "$tmp_list")

    if sudo_run reflector --country "$countries" --age 24 "${common_opts[@]}" && \
        [[ -s "$tmp_list" ]] && grep -Eq '^Server[[:space:]]*=' "$tmp_list"; then
        updated_label="$countries"
    elif [[ "$countries" != *"United States"* ]] && \
        sudo_run reflector --country "${countries},United States" "${common_opts[@]}" && \
        [[ -s "$tmp_list" ]] && grep -Eq '^Server[[:space:]]*=' "$tmp_list"; then
        updated_label="${countries} + EUA"
    elif sudo_run reflector "${common_opts[@]}" && \
        [[ -s "$tmp_list" ]] && grep -Eq '^Server[[:space:]]*=' "$tmp_list"; then
        updated_label="global HTTPS"
    else
        echo -e "${AMARELO}⚠️ Falha ao executar reflector ou mirrorlist vazia; mantendo mirrorlist atual.${NC}"
        FAILED_ITEMS+=("Reflector")
        return 0
    fi

    backup_file /etc/pacman.d/mirrorlist /etc/pacman.d/mirrorlist.wellarch.bak
    if sudo_run install -m 644 "$tmp_list" /etc/pacman.d/mirrorlist; then
        echo -e "${VERDE}✅ Mirrors otimizados (${updated_label})!${NC}"
        INSTALLED_PACKAGES+=("Reflector")
    else
        echo -e "${AMARELO}⚠️ Falha ao gravar /etc/pacman.d/mirrorlist.${NC}"
        FAILED_ITEMS+=("Reflector")
    fi
}
