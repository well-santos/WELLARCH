#!/bin/bash
# ==============================================================================
# WELLARCH AUR Module
# Chaotic-AUR and AUR Helper setup functions.
# ==============================================================================

wellarch_setup_chaotic_aur() {
    show_progress "Configuração do Chaotic AUR"

    if [[ "${SKIP_CHAOTIC:-false}" == true ]]; then
        echo -e "${AMARELO}⏭️  Pulando Chaotic AUR (--skip-chaotic)${NC}"
        add_skipped_step "Configuração do Chaotic AUR"
        return 0
    fi

    if grep -Eq '^[[:space:]]*\[chaotic-aur\][[:space:]]*$' /etc/pacman.conf 2>/dev/null; then
        echo "✅ Chaotic AUR já está configurado. Pulando."
        return 0
    fi

    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo -e "${AMARELO}(dry-run) configuraria Chaotic AUR em /etc/pacman.conf${NC}"
        return 0
    fi

    echo "🌀 Configurando Chaotic AUR..."
    backup_file /etc/pacman.conf /etc/pacman.conf.bak

    if [[ ! -d /etc/pacman.d/gnupg ]]; then
        sudo_run pacman-key --init || true
        sudo_run pacman-key --populate archlinux || true
    fi

    if ! sudo_run_retry "Chave Chaotic AUR" pacman-key --recv-key "$CHAOTIC_KEY" --keyserver "$CHAOTIC_KEYSERVER"; then
        log_warn "Falha com $CHAOTIC_KEYSERVER; tentando fallback HKPS ($CHAOTIC_KEYSERVER_FALLBACK)..."
        if ! sudo_run_retry "Chave Chaotic AUR (HKPS)" pacman-key --recv-key "$CHAOTIC_KEY" --keyserver "$CHAOTIC_KEYSERVER_FALLBACK"; then
            parar_com_erro "Recebimento da chave Chaotic AUR ($CHAOTIC_KEY)"
        fi
    fi

    if ! sudo_run pacman-key --lsign-key "$CHAOTIC_KEY"; then
        log_warn "Chave secreta local do pacman ausente ou keyring não inicializado; inicializando com pacman-key --init..."
        sudo_run pacman-key --init || true
        sudo_run pacman-key --populate archlinux || true
        if ! sudo_run pacman-key --lsign-key "$CHAOTIC_KEY"; then
            parar_com_erro "Assinatura local da chave Chaotic AUR"
        fi
    fi

    if ! pacman_run -U \
        "$CHAOTIC_KEYRING_URL" \
        "$CHAOTIC_MIRRORLIST_URL" --noconfirm; then
        parar_com_erro "Configuração do Chaotic AUR (pacman -U)"
    fi

    record_installed_item pacman chaotic-keyring
    record_installed_item pacman chaotic-mirrorlist

    printf '\n[chaotic-aur]\nInclude = /etc/pacman.d/chaotic-mirrorlist\n' | sudo_run tee -a /etc/pacman.conf >/dev/null

    if [[ "${SKIP_UPDATE:-false}" == true ]]; then
        log_warn "--skip-update ativo, mas o Arch exige 'pacman -Syu' ao adicionar um repositório para evitar atualização parcial."
    elif [[ "${SYSTEM_UPDATED:-false}" == true ]]; then
        echo "🔄 Sincronizando banco do Chaotic-AUR (pacman -Syu)..."
    fi

    if ! pacman_run -Syu --noconfirm; then
        parar_com_erro "Configuração do Chaotic AUR (pacman -Syu)"
    fi

    record_installed_item config chaotic-aur
    echo -e "${VERDE}✅ Chaotic AUR configurado!${NC}"
    INSTALLED_PACKAGES+=("Chaotic AUR")
}

wellarch_install_aur_helper() {
    local helper="${AUR_HELPER:-paru}"
    helper="${helper,,}"
    show_progress "Instalação do AUR Helper ($helper)"

    if [[ "$helper" != "paru" && "$helper" != "yay" ]]; then
        parar_com_erro "AUR_HELPER inválido: '${helper}' (use paru ou yay)"
    fi

    if is_installed "$helper"; then
        echo "✅ $helper já está instalado. Pulando."
        return 0
    fi

    echo "📦 Instalando $helper..."

    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo -e "${AMARELO}(dry-run) pulando instalação do $helper${NC}"
        return 0
    fi

    if pacman -Si "$helper" >/dev/null 2>&1; then
        if pacman_run -S --needed "$helper" --noconfirm; then
            echo -e "${VERDE}✅ $helper instalado via repositório!${NC}"
            INSTALLED_PACKAGES+=("$helper")
            record_installed_item pacman "$helper"
            return 0
        fi
    fi

    echo "📦 Instalando ${helper}-bin do AUR..."
    ensure_base_devel

    local tmpdir
    tmpdir=$(mktemp -d)
    TMP_DIRS+=("$tmpdir")

    if ! run_with_retry "Clone do ${helper}-bin" git clone --depth 1 "https://aur.archlinux.org/${helper}-bin.git" "$tmpdir/$helper"; then
        parar_com_erro "Clone do ${helper}-bin"
    fi

    pushd "$tmpdir/$helper" >/dev/null || parar_com_erro "Acesso ao diretório $tmpdir/$helper"

    if [[ $EUID -ne 0 && -t 0 ]]; then
        sudo -n -v 2>/dev/null || sudo -v || true
    fi

    if ! run_quiet_with_progress "Compilando ${helper}-bin" makepkg -si --noconfirm; then
        popd >/dev/null || true
        parar_com_erro "Instalação do ${helper}-bin (makepkg)"
    fi

    popd >/dev/null || true
    if [[ -n "$tmpdir" && "$tmpdir" == /* && -d "$tmpdir" ]]; then
        rm -rf -- "$tmpdir" || true
    fi

    echo -e "${VERDE}✅ ${helper}-bin instalado via AUR!${NC}"
    INSTALLED_PACKAGES+=("${helper}-bin")
    record_installed_item pacman "${helper}-bin"
}
