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

    local zsh_theme="${WELLARCH_ZSH_THEME-duellj}"

    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo -e "${AMARELO}(dry-run) instalaria zsh, Oh My Zsh, tema ${zsh_theme:-padrão} e definiria como shell padrão${NC}"
        return 0
    fi

    install_pkg_preferred "Zsh" "zsh" || true
    install_pkg_preferred "Git" "git" || true
    install_pkg_preferred "Curl" "curl" || true

    local omz_ok=false
    local omz_newly_installed=false

    if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
        if ! is_installed curl || ! is_installed git || ! is_installed sha256sum; then
            FAILED_ITEMS+=("Oh My Zsh")
            echo -e "${AMARELO}⚠️ Dependências ausentes para Oh My Zsh (requer curl, git e sha256sum).${NC}"
        else
            echo "🌀 Instalando Oh My Zsh..."
            local omz_tmpdir ohmyzsh_script
            omz_tmpdir=$(mktemp -d)
            TMP_DIRS+=("$omz_tmpdir")
            ohmyzsh_script="${omz_tmpdir}/install.sh"

            local keep_zshrc="no"
            if [[ -f "$HOME/.zshrc" ]]; then
                if grep -q 'oh-my-zsh.sh' "$HOME/.zshrc" 2>/dev/null; then
                    keep_zshrc="yes"
                elif [[ ! -f "$HOME/.zshrc.pre-wellarch.bak" ]]; then
                    cp -p "$HOME/.zshrc" "$HOME/.zshrc.pre-wellarch.bak" || true
                fi
            fi

            if ! run_with_retry "Download do Oh My Zsh" curl -fsSL --max-time "${DOWNLOAD_TIMEOUT:-300}" \
                -o "$ohmyzsh_script" "$OHMYZSH_INSTALL_URL"; then
                FAILED_ITEMS+=("Oh My Zsh")
                echo -e "${AMARELO}⚠️ Falha ao baixar o instalador do Oh My Zsh.${NC}"
            elif ! echo "${OHMYZSH_SHA256}  $ohmyzsh_script" | sha256sum -c --status 2>/dev/null; then
                FAILED_ITEMS+=("Oh My Zsh")
                echo -e "${AMARELO}⚠️ Falha na verificação SHA-256 do instalador do Oh My Zsh.${NC}"
            elif ! RUNZSH=no CHSH=no KEEP_ZSHRC="$keep_zshrc" run_quiet_with_progress "Instalando Oh My Zsh" bash "$ohmyzsh_script"; then
                FAILED_ITEMS+=("Oh My Zsh")
                echo -e "${AMARELO}⚠️ Falha ao instalar Oh My Zsh (veja o log em ${LOGFILE:-$WELLARCH_LOG_FILE}).${NC}"
            else
                omz_ok=true
                omz_newly_installed=true
                INSTALLED_PACKAGES+=("Oh My Zsh")
                record_installed_item config oh-my-zsh
                echo -e "${VERDE}✅ Oh My Zsh instalado!${NC}"
            fi
            rm -rf -- "$omz_tmpdir" 2>/dev/null || true
        fi
    else
        omz_ok=true
        echo "✅ Oh My Zsh já instalado."
    fi

    if [[ "$omz_ok" == true && -d "$HOME/.oh-my-zsh" && -f "$HOME/.zshrc" ]]; then
        if [[ -z "$zsh_theme" ]]; then
            echo "ℹ️  Tema do Oh My Zsh vazio; mantendo configuração atual."
        elif [[ "$omz_newly_installed" != true && "${CLI_ZSH_THEME_SET:-false}" != true && "${CONFIG_ZSH_THEME_SET:-false}" != true ]] && grep -q '^ZSH_THEME=' "$HOME/.zshrc"; then
            echo "ℹ️  Oh My Zsh já possui tema configurado em ~/.zshrc; mantendo (use --zsh-theme para alterar)."
        else
            if grep -q '^ZSH_THEME=' "$HOME/.zshrc"; then
                sed -i --follow-symlinks "s|^ZSH_THEME=.*|ZSH_THEME=\"${zsh_theme}\"|" "$HOME/.zshrc"
            elif grep -q 'oh-my-zsh\.sh' "$HOME/.zshrc"; then
                local zshrc_tmpdir tmp_zshrc
                zshrc_tmpdir=$(mktemp -d)
                TMP_DIRS+=("$zshrc_tmpdir")
                tmp_zshrc="${zshrc_tmpdir}/zshrc"
                awk -v theme="$zsh_theme" '
                    !inserted && /oh-my-zsh\.sh/ {
                        print "ZSH_THEME=\"" theme "\""
                        inserted = 1
                    }
                    { print }
                ' "$HOME/.zshrc" > "$tmp_zshrc"
                cat "$tmp_zshrc" > "$HOME/.zshrc"
                rm -rf -- "$zshrc_tmpdir" 2>/dev/null || true
            else
                echo "ZSH_THEME=\"${zsh_theme}\"" >> "$HOME/.zshrc"
            fi
            echo -e "${VERDE}✅ Tema do Oh My Zsh definido para ${zsh_theme}${NC}"
        fi
    elif [[ "$omz_ok" == true ]]; then
        echo -e "${AMARELO}⚠️ ~/.zshrc não encontrado; tema do Oh My Zsh não aplicado.${NC}"
    fi

    if is_installed zsh; then
        local zsh_path=""
        zsh_path="$(command -v zsh)"
        local target_user="${USER:-${LOGNAME:-$(id -un)}}"
        local configured_shell=""
        if command -v getent >/dev/null 2>&1; then
            configured_shell="$(getent passwd "$target_user" 2>/dev/null | cut -d: -f7 || true)"
        fi

        if ! grep -Fxq "$zsh_path" /etc/shells 2>/dev/null; then
            printf '%s\n' "$zsh_path" | sudo_run tee -a /etc/shells >/dev/null
        fi

        if [[ "$configured_shell" != "$zsh_path" ]]; then
            if command -v chsh >/dev/null 2>&1 && sudo_run chsh -s "$zsh_path" "$target_user"; then
                if command -v getent >/dev/null 2>&1; then
                    configured_shell="$(getent passwd "$target_user" 2>/dev/null | cut -d: -f7 || true)"
                fi
                if [[ "$configured_shell" == "$zsh_path" ]]; then
                    record_installed_item config zsh-default-shell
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
            local profile_schema="org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:${profile_id}/"
            if gsettings set "$profile_schema" use-custom-command false >/dev/null 2>&1 && \
                gsettings set "$profile_schema" custom-command "" >/dev/null 2>&1 && \
                gsettings set "$profile_schema" login-shell true >/dev/null 2>&1; then
                echo -e "${VERDE}✅ GNOME Terminal configurado para usar o shell padrão (login).${NC}"
            else
                echo "ℹ️  Não foi possível ajustar o GNOME Terminal (sem sessão gráfica/DBus ativa)."
            fi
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
        echo -e "${AMARELO}(dry-run) limparia cache do pacman (paccache -rk 2), cache AUR, runtimes Flatpak e logs (órfãos: ${REMOVE_ORPHANS:-false})${NC}"
        return 0
    fi

    if ! is_installed paccache; then
        if pacman_run -S --needed pacman-contrib --noconfirm; then
            record_installed_item pacman pacman-contrib
            INSTALLED_PACKAGES+=("pacman-contrib")
        else
            echo -e "${AMARELO}⚠️  Falha ao instalar pacman-contrib.${NC}"
            FAILED_ITEMS+=("pacman-contrib")
        fi
    fi

    if is_installed paccache; then
        echo "   📦 Limpando cache do Pacman (mantendo 2 versões)..."
        sudo_run paccache -rk 2 || true
    fi

    local -a orphans=()
    mapfile -t orphans < <(pacman -Qdtq 2>/dev/null || true)
    if [[ ${#orphans[@]} -gt 0 ]]; then
        echo "   🗑️ Órfãos encontrados: $(join_by_space "${orphans[@]}")"
        if [[ "${REMOVE_ORPHANS:-false}" == true ]]; then
            if pacman_run -Rns "${orphans[@]}" --noconfirm; then
                echo -e "   ${VERDE}✅ Órfãos removidos.${NC}"
            else
                echo -e "   ${AMARELO}⚠️  Falha ao remover pacotes órfãos.${NC}"
                FAILED_ITEMS+=("Remoção de órfãos")
            fi
        elif [[ "${ASSUME_YES:-false}" == true ]]; then
            echo "   ℹ️  Modo automático (--yes): pulando remoção de órfãos (use --remove-orphans para remover)."
        else
            local ansor
            ansor=$(prompt_yes_no "Remover pacotes órfãos acima?" "n")
            if [[ "$ansor" == "y" ]]; then
                if pacman_run -Rns "${orphans[@]}" --noconfirm; then
                    echo -e "   ${VERDE}✅ Órfãos removidos.${NC}"
                else
                    echo -e "   ${AMARELO}⚠️  Falha ao remover pacotes órfãos.${NC}"
                    FAILED_ITEMS+=("Remoção de órfãos")
                fi
            else
                echo "   ✅ Pulando remoção de órfãos."
            fi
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
    if is_installed journalctl; then
        sudo_run journalctl --vacuum-time=7d || true
    else
        echo "   ℹ️  journalctl não disponível; pulando limpeza de logs."
    fi
}
