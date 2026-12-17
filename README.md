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

- **Reflector & Atualização:** Otimiza a `mirrorlist` com países configuráveis (`--mirror-countries` / `MIRROR_COUNTRIES`) e validação de conteúdo antes de substituir, atualizando o sistema (`pacman -Syu`) sem risco de atualização parcial.
- **GPU & Microcode:** Detecta GPU e instala microcode adequado para CPUs **Intel** (`intel-ucode`) ou **AMD** (`amd-ucode`), avisando caso o hook `microcode` não esteja ativo no `mkinitcpio`.
- **Chaotic-AUR & AUR Helper:** Configura o Chaotic-AUR (com fallback HKPS para chave GPG) e instala **Paru** ou **Yay** (`-bin` via AUR quando necessário).
- **Shelly (padrão) e Pamac (opcional):** Instala o **Shelly** (`shelly-bin`) por padrão e oferece **Pamac** (`pamac-all`: GUI + CLI + AUR + Flatpak + Snap; ou `pamac-aur`: GUI + CLI + AUR, sem Flatpak/Snap) opcionalmente.
- **Flatpak & Flathub:** Configura (ou reabilita) o Flathub e instala aplicativos selecionados (ZapZap, Telegram, Vesktop, Easy Effects, Ignition, Brave, AdwSteamGtk, GNOME Extension Manager).
- **Apps, Temas e LinuxToys:** Instala cursor Fluent (`fluent-cursor-theme-git`), GNOME Themes Extra, GDM Settings (quando `gdm` está presente), Visual Studio Code (`visual-studio-code-bin`) e LinuxToys (`linuxtoys-bin`).
- **DNS:** Configura Cloudflare, Quad9, Google ou AdGuard via `systemd-resolved` ou `NetworkManager` (protegendo symlinks de `/etc/resolv.conf` e registrando UUIDs modificados via `nmcli` para reversão).
- **Shell (Zsh + Oh My Zsh):** Instala e define Zsh como shell padrão, aplica o tema configurável (`--zsh-theme`, padrão `duellj`, sem sobrescrever tema customizado já existente) e configura o GNOME Terminal se houver sessão gráfica ativa.
- **Limpeza Segura:** Mantém as 2 últimas versões no cache do `pacman` (`paccache -rk 2`), pergunta antes de remover órfãos (em modo `--yes`, só remove órfãos se `--remove-orphans` for informado), limpa cache AUR (`--aur`), runtimes Flatpak não utilizados e logs do `journald`.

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

O instalador grava o repositório em `~/.local/wellarch` e cria symlinks em `~/.local/bin/wellarch` e `~/.local/bin/wellarch-remove.sh` (adicione `~/.local/bin` ao `PATH` caso ainda não esteja).

### Opção 2: Instalação via Git

```bash
git clone https://github.com/well-santos/WELLARCH.git && cd WELLARCH && ./wellarch.sh
```

---

## Pré-Requisitos

- Arch Linux (derivados baseados em Arch exibem aviso com confirmação; Manjaro não é suportado)
- Acesso `sudo` (execute como usuário comum, nunca como `root`)
- Conexão com a internet (validada via HTTPS com fallback ICMP)
- ~3 GB de espaço livre recomendados em `/` (e ~1 GB em `$HOME` se estiver em partição separada)

---

## Flags Disponíveis

| Flag | Descrição |
|------|-----------|
| `--dry-run` | Simula a execução sem fazer alterações no sistema ou no manifesto |
| `--yes`, `-y` | Executa em modo automático: instala os 8 Flatpaks padrão (quando sem `--config`) e mantém órfãos a menos que `--remove-orphans` seja passado |
| `--remove-orphans` | Remove pacotes órfãos (`pacman -Rns`) automaticamente durante a limpeza |
| `--config ARQUIVO` | Carrega configurações de um arquivo via parser seguro (flags da CLI sempre sobrescrevem o arquivo) |
| `--save-config` | Salva as configurações confirmadas para arquivo |
| `--mirror-countries LISTA` | Define países do `reflector` (ex.: `"Brazil,United States"`) |
| `--zsh-theme TEMA` | Define o tema do Oh My Zsh (padrão: `duellj`) |
| `--uninstall [OPÇÕES]` | Executa `wellarch-remove.sh` repassando opções extras (ex.: `--dry-run --yes`) |
| `--force-resolv-lock` | Trava `/etc/resolv.conf` com `chattr +i` e usa `dns=none` no NetworkManager (apenas sem `systemd-resolved`) |
| `--skip-resolv-conf` | Não sobrescreve `/etc/resolv.conf` |
| `--log-level NIVEL` | Define nível de log: `debug`, `info`, `warn`, `error` |
| `--download-timeout SEG` | Timeout de downloads em segundos (`0` desativa; Flatpak usa padrão `900s` se não informado explicitamente) |
| `--download-retries N` | Número de tentativas para downloads (`>= 1`) |
| `--non-interactive` | Evita prompts (use com `--yes`) |
| `--post-check` | Executa verificação pós-instalação (AUR Helper, Chaotic-AUR, Flatpak/apps, Shelly, Pamac, LinuxToys, DNS e Zsh/Oh My Zsh) |
| `--skip-mirrors` | Pula otimização de mirrors (`reflector`) |
| `--skip-update` | Pula atualização do sistema (`pacman -Syu`) |
| `--skip-gpu` | Pula detecção de GPU e microcode (`intel-ucode` / `amd-ucode`) |
| `--skip-chaotic` | Pula configuração do Chaotic AUR |
| `--skip-flatpak` | Pula instalação de Flatpak e apps |
| `--skip-shelly` | Pula instalação do Shelly |
| `--skip-pamac` | Pula instalação do Pamac |
| `--skip-extras` | Pula apps e temas essenciais |
| `--skip-linuxtoys` | Pula instalação do LinuxToys |
| `--skip-dns` | Pula configuração de DNS |
| `--skip-shell` | Pula configuração do Zsh / Oh My Zsh |
| `--skip-cleanup` | Pula limpeza do sistema |
| `--verbose` | Ativa saída detalhada e nível de log `debug` (exceto se `--log-level` for especificado) |
| `--version` | Exibe a versão do script |
| `--help`, `-h` | Exibe a ajuda e sai |

### Variáveis de Ambiente Suportadas

| Variável | Descrição |
|----------|-----------|
| `WELLARCH_CONFIG` | Caminho padrão para arquivo de configuração carregado automaticamente |
| `WELLARCH_LIB_DIR` | Sobrescreve o diretório das bibliotecas `lib/` |
| `WELLARCH_MANIFEST_FILE` | Sobrescreve o caminho do manifesto de itens instalados |
| `WELLARCH_REF` / `WELLARCH_COMMIT` | Branch, tag ou commit usado pelo `install.sh` (padrão: `main`) |
| `WELLARCH_INSTALL_DIR` | Diretório de instalação usado pelo `install.sh` (padrão: `~/.local/wellarch`) |

---

## Desinstalação

```bash
./wellarch.sh --uninstall
# ou com opções:
./wellarch.sh --uninstall --dry-run --yes
# ou diretamente:
./wellarch-remove.sh --help
# ou se instalado via install.sh:
~/.local/bin/wellarch-remove.sh
```

O removedor (`wellarch-remove.sh`) aceita `--dry-run`, `--yes`/`-y`, `--version` e `--help`, e desfaz apenas o que foi registrado no manifesto do WELLARCH (`~/.config/wellarch/installed-manifest`):
- **Removidos/revertidos:** AUR Helper, seção `[chaotic-aur]` (com `awk` seguro), `chaotic-keyring`/`chaotic-mirrorlist`, Shelly, Pamac, apps/temas extras, LinuxToys, Flatpak e apps Flatpak, drop-ins de DNS (`NetworkManager` / `systemd-resolved`), conexões `nmcli` registradas, trava `+i` e backup de `/etc/resolv.conf` (sem sobrescrever symlinks).
- **Opcionais (com confirmação, padrão `n`):** restauração de `/etc/pacman.conf.bak`, `/etc/pacman.d/mirrorlist.wellarch.bak`, remoção de `reflector` e limpeza de `~/.config/wellarch` e `~/.cache/wellarch`.
- **Preservados intencionalmente:** pacotes essenciais do sistema (`base-devel`, `git`, `curl`, `zsh`, `pacman-contrib`, `intel-ucode`/`amd-ucode`), Oh My Zsh, arquivos pessoais e a cópia local em `~/.local/wellarch` (removível manualmente com `rm -rf ~/.local/wellarch ~/.local/bin/wellarch ~/.local/bin/wellarch-remove.sh`).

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
