#!/bin/bash
# ==============================================================================
# WELLARCH DNS Module
# Modern DNS setup supporting systemd-resolved and NetworkManager.
# ==============================================================================

wellarch_setup_dns() {
    show_progress "Configuração de DNS"

    if [[ "${SKIP_DNS:-false}" == true ]]; then
        echo -e "${AMARELO}⏭️  Pulando configuração de DNS (--skip-dns)${NC}"
        add_skipped_step "Configuração de DNS"
        return 0
    fi

    local provider="${DNS_PROVIDER:-cloudflare}"
    provider="${provider,,}"
    if [[ "$provider" == "none" ]]; then
        echo "⏭️ DNS: Mantendo configuração padrão do sistema."
        add_skipped_step "Configuração de DNS (padrão do sistema)"
        return 0
    fi

    if [[ -z "${DNS_SERVERS:-}" ]]; then
        resolve_dns_servers "$provider" || true
    fi

    if [[ -z "${DNS_SERVERS:-}" ]]; then
        echo -e "${AMARELO}⚠️ DNS_SERVERS vazio; pulando configuração de DNS.${NC}"
        add_skipped_step "Configuração de DNS (DNS_SERVERS vazio)"
        return 0
    fi

    local -a raw_servers=() servers=() ipv4_servers=() ipv6_servers=()
    IFS=',' read -ra raw_servers <<< "$DNS_SERVERS"
    local server
    for server in "${raw_servers[@]}"; do
        server="${server#"${server%%[![:space:]]*}"}"
        server="${server%"${server##*[![:space:]]}"}"
        [[ -z "$server" ]] && continue
        servers+=("$server")
        if [[ "$server" == *:* ]]; then
            ipv6_servers+=("$server")
        else
            ipv4_servers+=("$server")
        fi
    done

    if [[ ${#servers[@]} -eq 0 ]]; then
        echo -e "${AMARELO}⚠️ Nenhum servidor DNS válido encontrado; pulando configuração de DNS.${NC}"
        add_skipped_step "Configuração de DNS (sem servidores válidos)"
        return 0
    fi

    local saved_ifs="$IFS"
    IFS=','
    local csv_servers="${servers[*]}"
    IFS=' '
    local space_servers="${servers[*]}"
    IFS="$saved_ifs"

    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo -e "${AMARELO}(dry-run) configuraria DNS (${provider}: ${csv_servers})${NC}"
        return 0
    fi

    echo "🌐 Configurando DNS (${provider} - IPv4 e IPv6)..."
    local nm_conf="/etc/NetworkManager/conf.d/99-dns-provider.conf"
    local resolved_conf_dir="/etc/systemd/resolved.conf.d"
    local resolved_conf="${resolved_conf_dir}/99-wellarch-dns.conf"
    local resolv_conf="/etc/resolv.conf"
    local resolv_backup="/etc/resolv.conf.wellarch.bak"

    local nm_present=false
    if is_installed NetworkManager || is_installed nmcli || [[ -d /etc/NetworkManager ]]; then
        nm_present=true
    fi

    local resolved_active=false
    if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet systemd-resolved; then
        resolved_active=true
    fi

    if [[ "$resolved_active" == true ]]; then
        echo "   ℹ️  systemd-resolved ativo; configurando drop-in global."
        if [[ "$nm_present" == true ]]; then
            sudo_run mkdir -p /etc/NetworkManager/conf.d/
            printf '[main]\ndns=systemd-resolved\n' | sudo_run tee "$nm_conf" >/dev/null
            record_installed_item config nm-dns
        fi

        sudo_run mkdir -p "$resolved_conf_dir"
        printf '[Resolve]\nDNS=%s\nDomains=~.\n' "$space_servers" | sudo_run tee "$resolved_conf" >/dev/null
        record_installed_item config systemd-resolved-dns

        sudo_run systemctl restart systemd-resolved || true
        if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet NetworkManager; then
            sudo_run systemctl restart NetworkManager || true
        fi
        echo -e "${VERDE}✅ DNS configurado via systemd-resolved!${NC}"
        INSTALLED_PACKAGES+=("DNS: $provider")
        return 0
    fi

    # Fallback para sistemas sem systemd-resolved (NetworkManager padrão)
    if [[ "$nm_present" == true ]]; then
        sudo_run mkdir -p /etc/NetworkManager/conf.d/
        if [[ "${FORCE_RESOLV_LOCK:-false}" == true ]]; then
            printf '[main]\ndns=none\n' | sudo_run tee "$nm_conf" >/dev/null
            echo "   📄 NetworkManager configurado com dns=none (resolv.conf travado)."
        else
            printf '[main]\ndns=default\n\n[global-dns-domain-*]\nservers=%s\n' "$csv_servers" | sudo_run tee "$nm_conf" >/dev/null
            echo "   📄 Configuração do NetworkManager criada para $provider."
        fi
        record_installed_item config nm-dns
    fi

    if [[ "${SKIP_RESOLV_CONF:-false}" != true ]]; then
        if [[ -L "$resolv_conf" ]]; then
            echo "   ℹ️  resolv.conf é um symlink gerenciado pelo sistema; mantendo."
        else
            backup_file "$resolv_conf" "$resolv_backup"
            if [[ -f "$resolv_conf" ]] && command -v lsattr >/dev/null 2>&1; then
                local attrs=""
                if [[ $EUID -eq 0 ]]; then
                    attrs=$(lsattr "$resolv_conf" 2>/dev/null | awk '{print $1}' || true)
                else
                    attrs=$(sudo lsattr "$resolv_conf" 2>/dev/null | awk '{print $1}' || true)
                fi
                if [[ "$attrs" == *i* ]]; then
                    sudo_run chattr -i "$resolv_conf" || true
                fi
            fi

            local tmpdir tmp_resolv
            tmpdir=$(mktemp -d)
            TMP_DIRS+=("$tmpdir")
            tmp_resolv="${tmpdir}/resolv.conf"
            for server in "${servers[@]}"; do
                printf 'nameserver %s\n' "$server" >> "$tmp_resolv"
            done
            sudo_run install -m 644 "$tmp_resolv" "$resolv_conf"

            if [[ "${FORCE_RESOLV_LOCK:-false}" == true ]]; then
                echo "   🔒 Travando resolv.conf (opção forçada)."
                sudo_run chattr +i "$resolv_conf" || true
                record_installed_item config resolv-lock
            fi
        fi
    fi

    local nm_active=false
    if command -v systemctl >/dev/null 2>&1; then
        if systemctl is-active --quiet NetworkManager; then
            nm_active=true
        fi
    elif [[ "$nm_present" == true ]]; then
        nm_active=true
    fi

    if [[ "$nm_active" == true ]] && command -v nmcli >/dev/null 2>&1; then
        local ipv4_csv="" ipv6_csv=""
        saved_ifs="$IFS"
        IFS=','
        ipv4_csv="${ipv4_servers[*]}"
        ipv6_csv="${ipv6_servers[*]}"
        IFS="$saved_ifs"

        local -a active_uuids=()
        local conn_uuid conn_type
        while IFS=':' read -r conn_uuid conn_type; do
            [[ -z "$conn_uuid" ]] && continue
            if [[ "$conn_type" == "802-3-ethernet" || "$conn_type" == "802-11-wireless" ]]; then
                active_uuids+=("$conn_uuid")
            fi
        done < <(nmcli -t -f UUID,TYPE connection show --active 2>/dev/null || true)

        if [[ ${#active_uuids[@]} -eq 0 ]]; then
            echo "   ℹ️  Nenhuma conexão ethernet/wifi ativa encontrada para ajustar via nmcli."
        else
            local conn_name
            for conn_uuid in "${active_uuids[@]}"; do
                conn_name=$(nmcli -g connection.id connection show uuid "$conn_uuid" 2>/dev/null || echo "$conn_uuid")
                echo "   🔧 Aplicando DNS na conexão: $conn_name"
                record_installed_item nm-conn "$conn_uuid"
                sudo_run nmcli connection modify uuid "$conn_uuid" ipv4.ignore-auto-dns yes ipv6.ignore-auto-dns yes || true
                if [[ -n "$ipv4_csv" ]]; then
                    sudo_run nmcli connection modify uuid "$conn_uuid" ipv4.dns "$ipv4_csv" || true
                fi
                if [[ -n "$ipv6_csv" ]]; then
                    sudo_run nmcli connection modify uuid "$conn_uuid" ipv6.dns "$ipv6_csv" || true
                fi
                sudo_run nmcli connection up uuid "$conn_uuid" || sudo_run nmcli connection reload || true
            done
        fi
    fi

    if [[ "$nm_active" == true ]] && command -v systemctl >/dev/null 2>&1; then
        echo "   🔄 Reiniciando NetworkManager..."
        sudo_run systemctl restart NetworkManager || true
    fi

    echo -e "${VERDE}✅ DNS configurado (IPv4/IPv6)!${NC}"
    INSTALLED_PACKAGES+=("DNS: $provider")
}
