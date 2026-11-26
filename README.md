# WELLARCH

Automação, pós-instalação e otimização para Arch Linux.

O **WELLARCH** é um script de shell modular projetado para transformar uma instalação base do Arch Linux em um sistema pronto para uso diário, com foco em estabilidade, compatibilidade com o Arch atual, segurança e facilidade de reversão.

---

## ✨ Novidades da v16.0.0

- **Shelly como padrão (`shelly-bin`):** Substitui o Pamac como gerenciador padrão, evitando quebras recorrentes ligadas a atualizações do `pacman` / `libalpm`.
- **Pamac opcional:** Mantido como opção no menu (`SKIP_PAMAC=true` por padrão) e não-fatal caso falhe ao compilar.
- **LinuxToys via AUR:** Instalado por pacote AUR (`linuxtoys-bin` / `linuxtoys`) sem depender de checksum fixo em script remoto mutável.
- **DNS moderno para Arch Linux:** Detecta `systemd-resolved` ativo e configura drop-in (`/etc/systemd/resolved.conf.d/99-wellarch-dns.conf`) + `dns=systemd-resolved` no NetworkManager; quando inativo, aplica `nmcli` corretamente (separado por vírgula apenas em interfaces `ethernet`/`wifi`).
- **Correções críticas de execução:**
  - `cleanup()` não restaura mais backups quando o script termina com sucesso (`exit 0`).
  - `--dry-run` não cria backups nem grava itens no manifesto de instalação.
  - `--config` funciona de ponta a ponta com `--yes`, salvando também `SHELLY_PKG`, `SKIP_SHELLY`, `SKIP_PAMAC`, `SKIP_SHELL`, `SKIP_GPU` e `SELECTED_APPS`.
  - Flags desconhecidas agora falham com erro explícito em vez de executar o script silenciosamente.
  - Removida consulta ao repositório extinto `community` (apenas `core`, `extra` e `multilib`).
  - Corrigida detecção de Flatpaks instalados (`--columns=application`) e ID oficial do Vesktop (`dev.vencord.Vesktop`).
  - Limpeza de cache do AUR não remove órfãos sem permissão nem apaga o cache do `pacman` mantido pelo `paccache`.
  - Nova flag `--skip-shell` e suporte efetivo para `--skip-gpu`.
  - Prompts unificados aceitando `s`/`sim`/`y`/`yes`.

---

## Funcionalidades

- **Reflector & Atualização:** Otimiza a `mirrorlist` antes de atualizar o sistema (`pacman -Syu`), com fallbacks automáticos caso mirrors do Brasil falhem.
- **Chaotic-AUR & AUR Helper:** Configura o Chaotic-AUR (com fallback HKPS para chave GPG) e instala **Paru** ou **Yay** (`-bin` via AUR quando necessário).
- **Shelly (padrão) e Pamac (opcional):** Instala o **Shelly** (`shelly-bin`) por padrão e oferece **Pamac** (`pamac-all` ou `pamac-aur`) opcionalmente.
- **Flatpak & Flathub:** Configura Flathub e instala aplicativos selecionados (ZapZap, Telegram, Vesktop, Easy Effects, Ignition, Brave, AdwSteamGtk, GNOME Extension Manager).
- **Apps, Temas e LinuxToys:** Instala cursor Fluent (`fluent-cursor-theme-git`), GNOME Themes Extra, GDM Settings (quando `gdm` está presente), Visual Studio Code (`visual-studio-code-bin`) e LinuxToys (`linuxtoys-bin`).
- **DNS:** Configura Cloudflare, Quad9, Google ou AdGuard via `systemd-resolved` ou `NetworkManager`.
- **Shell (Zsh + Oh My Zsh):** Instala e define Zsh como shell padrão, aplica o tema `duellj` e configura o GNOME Terminal se instalado.
- **Limpeza Segura:** Mantém as 2 últimas versões no cache do `pacman` (`paccache -rk 2`), pergunta antes de remover órfãos, limpa cache AUR (`--aur`), runtimes Flatpak não utilizados e logs do `journald`.

---

## Instalação

### Opção 1: Instalação Rápida (via curl)

```bash
curl -sSL https://raw.githubusercontent.com/well-santos/WELLARCH/main/install.sh | bash
```

Com argumentos:

```bash
curl -sSL https://raw.githubusercontent.com/well-santos/WELLARCH/main/install.sh | bash -s -- --yes --verbose
curl -sSL https://raw.githubusercontent.com/well-santos/WELLARCH/main/install.sh | bash -s -- --dry-run --yes
```

### Opção 2: Instalação via Git

```bash
git clone https://github.com/well-santos/WELLARCH.git && cd WELLARCH && chmod +x wellarch.sh && ./wellarch.sh
```

---

## Pré-Requisitos

- Arch Linux (derivados baseados em Arch exibem aviso com confirmação; Manjaro não é suportado)
- Acesso `sudo` (execute como usuário comum, nunca como `root`)
- Conexão com a internet (validada via HTTPS com fallback ICMP)
- ~3 GB de espaço livre recomendados

---

## Flags Disponíveis

| Flag | Descrição |
|------|-----------|
| `--dry-run` | Simula a execução sem fazer alterações no sistema ou no manifesto |
| `--yes`, `-y` | Assume respostas padrão/sim para todos os prompts interativos |
| `--config ARQUIVO` | Carrega configurações de um arquivo |
| `--save-config` | Salva as configurações atuais para arquivo |
| `--uninstall` | Executa o script de desinstalação (`wellarch-remove.sh`) |
| `--force-resolv-lock` | Trava `/etc/resolv.conf` com `chattr +i` (apenas sem `systemd-resolved`) |
| `--skip-resolv-conf` | Não sobrescreve `/etc/resolv.conf` |
| `--log-level NIVEL` | Define nível de log: `debug`, `info`, `warn`, `error` |
| `--download-timeout SEG` | Timeout de downloads em segundos (`0` desativa) |
| `--download-retries N` | Número de tentativas para downloads |
| `--non-interactive` | Evita prompts (use com `--yes`) |
| `--post-check` | Executa verificação pós-instalação |
| `--skip-mirrors` | Pula otimização de mirrors (`reflector`) |
| `--skip-update` | Pula atualização do sistema (`pacman -Syu`) |
| `--skip-chaotic` | Pula configuração do Chaotic AUR |
| `--skip-flatpak` | Pula instalação de Flatpak e apps |
| `--skip-shelly` | Pula instalação do Shelly |
| `--skip-pamac` | Pula instalação do Pamac |
| `--skip-extras` | Pula apps e temas essenciais |
| `--skip-linuxtoys` | Pula instalação do LinuxToys |
| `--skip-dns` | Pula configuração de DNS |
| `--skip-shell` | Pula configuração do Zsh / Oh My Zsh |
| `--skip-cleanup` | Pula limpeza do sistema |
| `--skip-gpu` | Pula detecção de GPU e recomendação de `intel-ucode` |
| `--verbose` | Exibe saída detalhada durante a execução |
| `--version` | Exibe a versão do script |
| `--help`, `-h` | Exibe a ajuda e sai |

---

## Desinstalação

```bash
./wellarch.sh --uninstall
# ou diretamente:
./wellarch-remove.sh
# ou se instalado via install.sh:
~/.local/bin/wellarch-remove.sh
```

O removedor desfaz apenas o que foi registrado no manifesto do WELLARCH (`~/.config/wellarch/installed-manifest`), incluindo AUR Helper, Chaotic-AUR, Shelly, Pamac, LinuxToys, extras, Flatpaks e configurações de DNS (`NetworkManager` e `systemd-resolved`).

---

## Testes e Lint

```bash
make check   # shellcheck + shfmt + bash -n
make test    # suíte de testes unitários e dry-run
```

---

**Desenvolvido para:** Wesley  
**Versão:** v16.0.0  
**Licença:** GPLv3
