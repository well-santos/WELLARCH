#!/bin/bash
# ==============================================================================
# WELLARCH System Validation Module
# Orchestrates environment checks defined in lib/common.sh.
# ==============================================================================

# shellcheck disable=SC2034

validate_environment() {
    check_not_root
    check_dependencies
    check_arch_linux
    check_sudo

    echo "🌐 Verificando conectividade com internet..."
    check_internet

    echo "💾 Verificando espaço em disco..."
    if ! check_disk_space "$HOME"; then
        if [[ "${ASSUME_YES:-false}" == true ]]; then
            log_warn "Continuando com pouco espaço em disco (--yes ativo)."
        else
            local cont_space
            cont_space=$(prompt_yes_no "Deseja continuar mesmo assim?" "n")
            if [[ "$cont_space" != "y" ]]; then
                echo -e "${VERMELHO}Operação cancelada.${NC}"
                exit 0
            fi
        fi
    fi
}
