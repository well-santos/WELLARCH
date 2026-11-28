#!/bin/bash
# ==============================================================================
# WELLARCH System Setup Module
# Shell (Zsh / Oh My Zsh) and system cleanup helpers.
# ==============================================================================

wellarch_configure_oh_my_zsh() {
    show_progress "Configuração do Shell (Zsh)"

    if [[ "${SKIP_SHELL:-false}" == true ]]; then
        echo -e "${AMARELO}⏭️  Pulando configuração do Shell (--skip-shell)${NC}"
        add_skipped_step "Configuração do Shell (Zsh)"
        return 0
    fi

    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo -e "${AMARELO}(dry-run) instalaria zsh, Oh My Zsh, tema duellj e definiria como shell padrão${NC}"
        return 0
    fi

    install_pkg_preferred "Zsh" "zsh" || true
    install_pkg_preferred "Git" "git" || true
    install_pkg_preferred "Curl" "curl" || true

    if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
        echo "🌀 Instalando Oh My Zsh..."
        local ohmyzsh_script
        ohmyzsh_script=$(mktemp)

        local keep_zshrc="no"
        if [[ -f "$HOME/.zshrc" ]]; then
            if grep -q 'oh-my-zsh.sh' "$HOME/.zshrc" 2>/dev/null; then
                keep_zshrc="yes"
            else
                cp "$HOME/.zshrc" "$HOME/.zshrc.pre-wellarch.bak" || true
            fi
        fi

        if run_with_retry "Download do Oh My Zsh" curl -fsSL --max-time "${DOWNLOAD_TIMEOUT:-300}" \
            -o "$ohmyzsh_script" "$OHMYZSH_INSTALL_URL" && \
            echo "${OHMYZSH_SHA256}  $ohmyzsh_script" | sha256sum -c --status 2>/dev/null && \
            RUNZSH=no CHSH=no KEEP_ZSHRC="$keep_zshrc" run_quiet_with_progress "Instalando Oh My Zsh" bash "$ohmyzsh_script"; then
            rm -f "$ohmyzsh_script"
        else
            rm -f "$ohmyzsh_script"
            FAILED_ITEMS+=("Oh My Zsh")
            echo -e "${AMARELO}⚠️ Falha ao baixar, validar ou instalar Oh My Zsh.${NC}"
        fi
    else
        echo "✅ Oh My Zsh já instalado."
    fi

    if [[ -f "$HOME/.zshrc" ]]; then
        if grep -q '^ZSH_THEME=' "$HOME/.zshrc"; then
            sed -i 's/^ZSH_THEME=.*/ZSH_THEME="duellj"/' "$HOME/.zshrc"
        else
            echo 'ZSH_THEME="duellj"' >> "$HOME/.zshrc"
        fi
        echo -e "${VERDE}✅ Tema do Oh My Zsh definido para duellj${NC}"
    else
        echo -e "${AMARELO}⚠️ ~/.zshrc não encontrado; tema do Oh My Zsh não aplicado.${NC}"
    fi

    if is_installed zsh; then
        local zsh_path=""
        zsh_path="$(command -v zsh)"
        local target_user="${USER:-$LOGNAME}"
        local configured_shell=""
        if command -v getent >/dev/null 2>&1; then
            configured_shell="$(getent passwd "$target_user" | cut -d: -f7)"
        fi

        if ! grep -Fxq "$zsh_path" /etc/shells 2>/dev/null; then
            printf '%s\n' "$zsh_path" | sudo_run tee -a /etc/shells >/dev/null
        fi

        if [[ "$configured_shell" != "$zsh_path" ]]; then
            if command -v chsh >/dev/null 2>&1 && sudo_run chsh -s "$zsh_path" "$target_user"; then
                configured_shell="$(getent passwd "$target_user" | cut -d: -f7)"
                if [[ "$configured_shell" == "$zsh_path" ]]; then
                    echo -e "${VERDE}✅ Zsh definido como shell padrão. Faça logout/login para aplicar.${NC}"
                else
                    echo -e "${AMARELO}⚠️ chsh não confirmou o Zsh como shell padrão.${NC}"
                    FAILED_ITEMS+=("Shell padrão: zsh")
                fi
            else
                echo -e "${AMARELO}⚠️ Não foi possível definir o Zsh como shell padrão.${NC}"
                FAILED_ITEMS+=("Shell padrão: zsh")
            fi
        else
            echo -e "${VERDE}✅ Zsh já é o shell padrão.${NC}"
        fi
    fi

    if is_installed gnome-terminal && command -v gsettings >/dev/null 2>&1; then
        local profile_id=""
        profile_id=$(gsettings get org.gnome.Terminal.ProfilesList default 2>/dev/null || true)
        profile_id=${profile_id//\'/}
        if [[ -n "$profile_id" ]]; then
            gsettings set "org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:${profile_id}/" use-custom-command false >/dev/null 2>&1 || true
            gsettings set "org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:${profile_id}/" custom-command "" >/dev/null 2>&1 || true
            gsettings set "org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:${profile_id}/" login-shell true >/dev/null 2>&1 || true
            echo -e "${VERDE}✅ GNOME Terminal configurado para usar o shell padrão (login).${NC}"
        fi
    fi
}

wellarch_cleanup_system() {
    show_progress "Limpeza do Sistema"

    if [[ "${SKIP_CLEANUP:-false}" == true ]]; then
        echo -e "${AMARELO}⏭️  Pulando limpeza (--skip-cleanup)${NC}"
        add_skipped_step "Limpeza do Sistema"
        return 0
    fi

    echo -e "${AZUL}🧹 Limpeza do Sistema...${NC}"

    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo -e "${AMARELO}(dry-run) limparia cache do pacman (paccache -rk 2), órfãos, cache AUR, runtimes Flatpak e logs${NC}"
        return 0
    fi

    if ! is_installed paccache; then
        if ! sudo_run_retry "Instalação do pacman-contrib" pacman -S --needed pacman-contrib --noconfirm; then
            echo -e "${AMARELO}⚠️  Falha ao instalar pacman-contrib.${NC}"
        fi
    fi

    if is_installed paccache; then
        echo "   📦 Limpando cache do Pacman (mantendo 2 versões)..."
        sudo_run paccache -rk 2 || true
    fi

    local -a orphans=()
    mapfile -t orphans < <(pacman -Qdtq 2>/dev/null || true)
    if [[ ${#orphans[@]} -gt 0 ]]; then
        echo "   🗑️ Órfãos encontrados: ${orphans[*]}"
        local ansor
        ansor=$(prompt_yes_no "Remover pacotes órfãos acima?" "n")
        if [[ "$ansor" == "y" ]]; then
            sudo_run pacman -Rns "${orphans[@]}" --noconfirm || true
            echo -e "   ${VERDE}✅ Órfãos removidos.${NC}"
        else
            echo "   ✅ Pulando remoção de órfãos."
        fi
    else
        echo "   ✅ Nenhum órfão encontrado."
    fi

    echo "   🦄 Limpando cache do AUR Helper..."
    local helper="${AUR_HELPER:-paru}"
    if is_installed "$helper"; then
        if ! try_cmd "$helper" -Sc --aur --noconfirm; then
            echo -e "   ${AMARELO}⚠️  Aviso ao limpar cache AUR do $helper.${NC}"
        fi
    else
        echo "   ℹ️  $helper não encontrado; pulando limpeza do cache."
    fi

    echo "   📱 Limpando runtimes Flatpak..."
    if is_installed flatpak; then
        sudo_run flatpak uninstall --system --unused -y --noninteractive || true
    else
        echo "   ℹ️  Flatpak não instalado; pulando limpeza."
    fi

    echo "   📜 Limpando logs do journald (>7 dias)..."
    sudo_run journalctl --vacuum-time=7d || true
}
