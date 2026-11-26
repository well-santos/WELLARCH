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
        return 0
    fi

    if [[ "${DRY_RUN:-false}" == true ]]; then
        echo -e "${AMARELO}(dry-run) configuraria DNS (${provider}: ${DNS_SERVERS})${NC}"
        return 0
    fi

    echo "🌐 Configurando DNS (${provider} - IPv4 e IPv6)..."
    local nm_conf="/etc/NetworkManager/conf.d/99-dns-provider.conf"
    local resolved_conf_dir="/etc/systemd/resolved.conf.d"
    local resolved_conf="${resolved_conf_dir}/99-wellarch-dns.conf"
    local resolv_conf="/etc/resolv.conf"
    local resolv_backup="/etc/resolv.conf.wellarch.bak"

    local -a servers=() ipv4_servers=() ipv6_servers=()
    IFS=',' read -ra servers <<< "$DNS_SERVERS"
    local server
    for server in "${servers[@]}"; do
        if [[ "$server" == *:* ]]; then
            ipv6_servers+=("$server")
        else
            ipv4_servers+=("$server")
        fi
    done

    local space_servers="${DNS_SERVERS//,/ }"
    local resolved_active=false
    if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet systemd-resolved; then
        resolved_active=true
    fi

    sudo_run mkdir -p /etc/NetworkManager/conf.d/

    if [[ "$resolved_active" == true ]]; then
        echo "   ℹ️  systemd-resolved ativo; integrando NetworkManager + drop-in global."
        printf '[main]\ndns=systemd-resolved\n' | sudo_run tee "$nm_conf" >/dev/null
        record_installed_item config nm-dns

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
    printf '[main]\ndns=default\n\n[global-dns-domain-*]\nservers=%s\n' "$space_servers" | sudo_run tee "$nm_conf" >/dev/null
    record_installed_item config nm-dns
    echo "   📄 Configuração do NetworkManager criada para $provider."

    if [[ "${SKIP_RESOLV_CONF:-false}" != true ]]; then
        backup_file "$resolv_conf" "$resolv_backup"
        if [[ -L "$resolv_conf" ]]; then
            echo "   ℹ️  resolv.conf é um symlink gerenciado pelo sistema; mantendo."
        else
            if sudo_run lsattr "$resolv_conf" 2>/dev/null | awk '{print $1}' | grep -q "i"; then
                sudo_run chattr -i "$resolv_conf" || true
            fi
            sudo_run rm -f "$resolv_conf" || true
            for server in "${servers[@]}"; do
                printf 'nameserver %s\n' "$server" | sudo_run tee -a "$resolv_conf" >/dev/null
            done
        fi

        if [[ "${FORCE_RESOLV_LOCK:-false}" == true && ! -L "$resolv_conf" ]]; then
            echo "   🔒 Travando resolv.conf (opção forçada)."
            sudo_run chattr +i "$resolv_conf" || true
        fi
    fi

    if command -v nmcli >/dev/null 2>&1; then
        local ipv4_csv="" ipv6_csv=""
        local saved_ifs="$IFS"
        IFS=','
        ipv4_csv="${ipv4_servers[*]}"
        ipv6_csv="${ipv6_servers[*]}"
        IFS="$saved_ifs"

        local -a active_conns=()
        while IFS=':' read -r conn_name conn_type; do
            [[ -z "$conn_name" ]] && continue
            if [[ "$conn_type" == "802-3-ethernet" || "$conn_type" == "802-11-wireless" ]]; then
                active_conns+=("$conn_name")
            fi
        done < <(nmcli -t -f NAME,TYPE connection show --active 2>/dev/null || true)

        if [[ ${#active_conns[@]} -eq 0 ]]; then
            echo "   ℹ️  Nenhuma conexão ethernet/wifi ativa encontrada para ajustar via nmcli."
        else
            local conn
            for conn in "${active_conns[@]}"; do
                echo "   🔧 Aplicando DNS na conexão: $conn"
                sudo_run nmcli connection modify "$conn" ipv4.ignore-auto-dns yes ipv6.ignore-auto-dns yes || true
                if [[ -n "$ipv4_csv" ]]; then
                    sudo_run nmcli connection modify "$conn" ipv4.dns "$ipv4_csv" || true
                fi
                if [[ -n "$ipv6_csv" ]]; then
                    sudo_run nmcli connection modify "$conn" ipv6.dns "$ipv6_csv" || true
                fi
                sudo_run nmcli connection up "$conn" || sudo_run nmcli connection reload || true
            done
        fi
    fi

    if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet NetworkManager; then
        echo "   🔄 Reiniciando NetworkManager..."
        sudo_run systemctl restart NetworkManager || true
    fi

    echo -e "${VERDE}✅ DNS configurado (IPv4/IPv6)!${NC}"
    INSTALLED_PACKAGES+=("DNS: $provider")
}
