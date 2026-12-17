#!/bin/bash

# ==============================================================================
# BIBLIOTECA DE MENUS INTERATIVOS - WELLARCH
# ==============================================================================

_has_controlling_tty() {
    ( : < /dev/tty ) 2>/dev/null
}

menu_select() {
    local prompt="$1"
    shift
    local default_option="$1"
    shift
    local options=("$default_option" "$@")
    local cleaned=()
    declare -A seen_options=()
    local item i

    for item in "${options[@]}"; do
        if [[ -n "${seen_options[$item]+x}" ]]; then
            continue
        fi
        seen_options["$item"]=1
        cleaned+=("$item")
    done
    options=("${cleaned[@]}")

    if [[ "${ASSUME_YES:-false}" == true ]]; then
        echo "$default_option"
        return 0
    fi

    if [[ ! -t 0 && ! -p /dev/stdin && ! -f /dev/stdin ]] && ! _has_controlling_tty; then
        echo "$default_option"
        return 0
    fi

    local choice
    while true; do
        echo -e "${AMARELO}${prompt}${NC}" >&2
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" >&2
        echo "" >&2
        for i in "${!options[@]}"; do
            local num=$((i + 1))
            if [[ "${options[$i]}" == "$default_option" && "${options[$i]}" != *"(padrão"* ]]; then
                echo -e "  ${VERDE}[${num}]${NC} ${options[$i]} ${AMARELO}(padrão)${NC}" >&2
            else
                echo -e "  ${VERDE}[${num}]${NC} ${options[$i]}" >&2
            fi
        done
        echo "" >&2
        if ! read -r -p "Escolha uma opção [1-${#options[@]}] (Enter = padrão): " choice; then
            echo "$default_option"
            return 0
        fi
        if [[ -z "$choice" ]]; then
            echo "$default_option"
            return 0
        fi

        if [[ "$choice" =~ ^[0-9]+$ ]]; then
            if ((10#$choice >= 1 && 10#$choice <= ${#options[@]})); then
                echo "${options[$((10#$choice - 1))]}"
                return 0
            fi
        fi

        local opt
        for opt in "${options[@]}"; do
            if [[ "$choice" == "$opt" ]]; then
                echo "$opt"
                return 0
            fi
        done

        echo -e "${VERMELHO}Opção inválida. Tente novamente.${NC}" >&2
        echo "" >&2
    done
}

# Menu de seleção múltipla
# Uso: menu_multiselect "prompt" "opção1" "opção2" ...
# Retorna: opções selecionadas, uma por linha
menu_multiselect() {
    local prompt="$1"
    shift
    local options=("$@")

    if [[ ${#options[@]} -eq 0 ]]; then
        echo ""
        return 0
    fi

    if [[ "${ASSUME_YES:-false}" == true ]]; then
        printf '%s\n' "${options[@]}"
        return 0
    fi

    if [[ ! -t 0 && ! -p /dev/stdin && ! -f /dev/stdin ]] && ! _has_controlling_tty; then
        echo ""
        return 0
    fi

    local selected=()
    local invalid_tokens=()
    local input=""
    local choice i
    local -a choices=()
    declare -A seen_sel=()

    while true; do
        echo -e "${AMARELO}${prompt}${NC}" >&2
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" >&2
        echo "" >&2
        for i in "${!options[@]}"; do
            local num=$((i + 1))
            echo -e "  ${VERDE}[${num}]${NC} ${options[$i]}" >&2
        done
        echo "" >&2
        echo -e "${AZUL}Digite os números separados por espaço ou vírgula (ex: 1 3 5).${NC}" >&2
        echo -e "${AZUL}Digite 'todos' para marcar todos, ou '0' / Enter para nenhum.${NC}" >&2
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" >&2
        if ! read -r -p "Seleção [0]: " input; then
            echo ""
            return 0
        fi

        if [[ -z "$input" || "$input" == "0" ]]; then
            echo ""
            return 0
        fi

        if [[ "${input,,}" =~ ^(all|todos|tudo)$ ]]; then
            printf '%s\n' "${options[@]}"
            return 0
        fi

        selected=()
        invalid_tokens=()
        seen_sel=()
        choices=()
        local normalized_input="${input//,/ }"
        local original_ifs="$IFS"
        IFS=$' \t' read -r -a choices <<< "$normalized_input"
        IFS="$original_ifs"

        for choice in "${choices[@]}"; do
            if [[ "$choice" =~ ^[0-9]+$ ]] && ((10#$choice >= 1 && 10#$choice <= ${#options[@]})); then
                local val="${options[$((10#$choice - 1))]}"
                if [[ -z "${seen_sel[$val]+x}" ]]; then
                    seen_sel["$val"]=1
                    selected+=("$val")
                fi
            else
                invalid_tokens+=("$choice")
            fi
        done

        if [[ ${#invalid_tokens[@]} -gt 0 ]]; then
            local saved_ifs_warn="$IFS"
            IFS=' '
            echo -e "${AMARELO}⚠️  Opções ignoradas (inválidas): ${invalid_tokens[*]}${NC}" >&2
            IFS="$saved_ifs_warn"
        fi

        if [[ ${#selected[@]} -gt 0 ]]; then
            printf '%s\n' "${selected[@]}"
            return 0
        fi

        echo -e "${VERMELHO}Nenhuma opção válida foi escolhida.${NC}" >&2
    done
}

# Exibe confirmação simples (S/N ou Y/N)
confirm() {
    local prompt="$1"
    local default="${2:-n}"

    if declare -f prompt_yes_no >/dev/null 2>&1; then
        prompt_yes_no "$prompt" "$default"
        return 0
    fi

    if [[ "${ASSUME_YES:-false}" == true ]]; then
        echo "y"
        return 0
    fi

    local choice
    read -r -p "$prompt (s/n) [$default]: " choice || choice=""
    choice="${choice:-$default}"
    if [[ "${choice,,}" =~ ^(s|sim|y|yes)$ ]]; then
        echo "y"
    else
        echo "n"
    fi
}
