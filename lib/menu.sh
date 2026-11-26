#!/bin/bash

# ==============================================================================
# BIBLIOTECA DE MENUS INTERATIVOS - WELLARCH
# ==============================================================================

menu_select() {
    local prompt="$1"
    shift
    local default_option="$1"
    shift
    local options=("$default_option" "$@")
    local cleaned=()
    declare -A seen_options=()
    local item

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

    if [[ ! -t 0 && ! -e /dev/tty ]]; then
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
            if [[ "${options[$i]}" == "$default_option" ]]; then
                echo -e "  ${VERDE}[${num}]${NC} ${options[$i]} ${AMARELO}(padrão)${NC}" >&2
            else
                echo -e "  ${VERDE}[${num}]${NC} ${options[$i]}" >&2
            fi
        done
        echo "" >&2
        read -r -p "Escolha uma opção [1-${#options[@]}] (Enter = padrão): " choice
        if [[ -z "$choice" ]]; then
            echo "$default_option"
            return 0
        fi

        if [[ "$choice" =~ ^[0-9]+$ ]]; then
            if ((choice >= 1 && choice <= ${#options[@]})); then
                echo "${options[$((choice - 1))]}"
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

    if [[ "${ASSUME_YES:-false}" == true ]]; then
        printf '%s\n' "${options[@]}"
        return 0
    fi

    if [[ ! -t 0 && ! -e /dev/tty ]]; then
        echo ""
        return 0
    fi

    local selected=()
    local input=""
    local choice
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
        read -r -p "Seleção [0]: " input

        if [[ -z "$input" || "$input" == "0" ]]; then
            echo ""
            return 0
        fi

        if [[ "${input,,}" =~ ^(all|todos|tudo)$ ]]; then
            printf '%s\n' "${options[@]}"
            return 0
        fi

        selected=()
        seen_sel=()
        choices=()
        local normalized_input="${input//,/ }"
        local original_ifs="$IFS"
        IFS=$' \t' read -r -a choices <<< "$normalized_input"
        IFS="$original_ifs"

        for choice in "${choices[@]}"; do
            if [[ "$choice" =~ ^[0-9]+$ ]] && ((choice >= 1 && choice <= ${#options[@]})); then
                local val="${options[$((choice - 1))]}"
                if [[ -z "${seen_sel[$val]+x}" ]]; then
                    seen_sel["$val"]=1
                    selected+=("$val")
                fi
            fi
        done

        if [[ ${#selected[@]} -gt 0 ]]; then
            printf '%s\n' "${selected[@]}"
            return 0
        fi

        echo -e "${VERMELHO}Nenhuma opção válida foi escolhida.${NC}" >&2
    done
}

# Fallback de prompt_choice caso menu.sh seja usado sem common.sh
if ! declare -f prompt_choice >/dev/null 2>&1; then
    prompt_choice() {
        local prompt="$1"
        local default="$2"
        local choice

        if [[ "${ASSUME_YES:-false}" == true ]]; then
            echo "$default"
        else
            read -r -p "$prompt [$default]: " choice
            echo "${choice:-$default}"
        fi
    }
fi

# Exibe confirmação simples (S/N ou Y/N)
confirm() {
    local prompt="$1"
    local default="${2:-n}"

    if [[ "${ASSUME_YES:-false}" == true ]]; then
        echo "y"
        return 0
    fi

    if command -v fzf &>/dev/null && [[ -t 0 && -t 1 ]]; then
        local result
        result=$(printf 'Sim\nNão\n' | fzf --height 5 --border --header "$prompt" --no-info || true)
        if [[ "$result" == "Sim" ]]; then
            echo "y"
        else
            echo "n"
        fi
        return 0
    fi

    local choice
    read -r -p "$prompt (s/n) [$default]: " choice
    choice="${choice:-$default}"
    if [[ "${choice,,}" =~ ^(s|sim|y|yes)$ ]]; then
        echo "y"
    else
        echo "n"
    fi
}

export -f menu_select
export -f menu_multiselect
export -f confirm
