# WELLARCH

Automação, pós-instalação e otimização modular para **Arch Linux**, projetada para transformar uma instalação base em um desktop pronto para uso diário com foco em estabilidade, segurança e reversão limpa.

![Versão](https://img.shields.io/badge/vers%C3%A3o-v16.1.0-1793d1)
![Arch Linux](https://img.shields.io/badge/Arch%20Linux-suportado-1793d1?logo=archlinux&logoColor=white)
![Bash](https://img.shields.io/badge/Bash-4.0%2B-4EAA25?logo=gnubash&logoColor=white)
[![CI](https://github.com/well-santos/WELLARCH/actions/workflows/lint.yml/badge.svg)](https://github.com/well-santos/WELLARCH/actions/workflows/lint.yml)
[![Licença GPLv3](https://img.shields.io/badge/licen%C3%A7a-GPLv3-blue.svg)](LICENSE)

## Índice

- [Início Rápido](#início-rápido)
- [Pré-Requisitos](#pré-requisitos)
- [As 14 Etapas de Execução](#as-14-etapas-de-execução)
- [Exemplos de Uso](#exemplos-de-uso)
- [Arquivo de Configuração e Precedência](#arquivo-de-configuração-e-precedência)
- [Referência de Flags e Variáveis de Ambiente](#referência-de-flags-e-variáveis-de-ambiente)
- [Segurança, Arquivos e Logs](#segurança-arquivos-e-logs)
- [Desinstalação e Reversão](#desinstalação-e-reversão)
- [Novidades da v16.1.0](#novidades-da-v1610)
- [Estrutura do Projeto, Testes e Contribuição](#estrutura-do-projeto-testes-e-contribuição)

---

## Início Rápido

### Opção 1: Instalação rápida via `curl`

```bash
curl -sSL https://raw.githubusercontent.com/well-santos/WELLARCH/main/install.sh | bash
```

Passando argumentos diretamente para o script (via `bash -s --`):

```bash
# Simular todas as etapas antes de aplicar mudanças
curl -sSL https://raw.githubusercontent.com/well-santos/WELLARCH/main/install.sh | bash -s -- --dry-run --yes

# Executar automaticamente com saída detalhada
curl -sSL https://raw.githubusercontent.com/well-santos/WELLARCH/main/install.sh | bash -s -- --yes --verbose
```

O instalador ([`install.sh`](install.sh)) sincroniza o projeto em `~/.local/wellarch` (via `git`, com fallback atômico por `curl`), cria os atalhos `~/.local/bin/wellarch` e `~/.local/bin/wellarch-remove.sh` e orienta a adicionar `~/.local/bin` ao seu `PATH` se necessário:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

### Opção 2: Clone manual via `git`

```bash
git clone https://github.com/well-santos/WELLARCH.git
cd WELLARCH
./wellarch.sh
```

> [!TIP]
> Antes da primeira execução real, faça uma simulação completa com `./wellarch.sh --dry-run --yes` para visualizar todas as 14 etapas sem modificar arquivos ou pacotes no sistema.

---

## Pré-Requisitos

| Requisito | Detalhe |
|---|---|
| **Sistema operacional** | Arch Linux puro (derivados baseados em Arch exibem aviso com confirmação; Manjaro não é suportado) |
| **Shell** | Bash `4.0` ou superior |
| **Permissões** | Usuário comum com acesso `sudo` — **nunca execute como `root`** |
| **Rede** | Conexão ativa com a internet (validada via HTTPS com fallback ICMP) |
| **Espaço em disco** | ~3 GB livres em `/` (e ~1 GB em `$HOME` caso esteja em partição separada) |

---

## As 14 Etapas de Execução

O [`wellarch.sh`](wellarch.sh) executa um fluxo sequencial de 14 etapas, registrando cada item alterado em um manifesto para permitir reversão posterior:

| # | Etapa | O que faz | Padrão | Flag para pular |
|---|---|---|---|---|
| 01 | **Otimização de Mirrors** | Configura `reflector` com países escolhidos (com fallback HTTPS e validação do arquivo antes de substituir `/etc/pacman.d/mirrorlist`) | Ativa (`Brazil`) | `--skip-mirrors` |
| 02 | **Atualização do Sistema** | Executa `pacman -Syu` completo, evitando atualizações parciais | Ativa | `--skip-update` |
| 03 | **GPU e Microcode** | Detecta a GPU e instala `intel-ucode` ou `amd-ucode` (avisa se o hook `microcode` não estiver no `mkinitcpio`) | Ativa | `--skip-gpu` |
| 04 | **Chaotic-AUR** | Inicializa o keyring (`pacman-key --init` se necessário), importa a chave GPG (com fallback HKPS) e habilita `[chaotic-aur]` | Ativa | `--skip-chaotic` |
| 05 | **AUR Helper** | Instala **Paru** ou **Yay** (com fallback `-bin` via AUR quando necessário) | Ativa (`paru`) | — |
| 06 | **Flatpak e Flathub** | Instala `flatpak` e adiciona ou reabilita o repositório `flathub` no escopo `--system` | Ativa | `--skip-flatpak` |
| 07 | **Aplicativos Flatpak** | Instala os aplicativos selecionados no menu ou no `--config` com `--system --noninteractive -y` | Ativa (8 apps em `--yes`) | `--skip-flatpak` |
| 08 | **Shelly** | Instala o gerenciador de pacotes gráfico `shelly-bin` (fallback para `shelly`) | Ativa | `--skip-shelly` |
| 09 | **Pamac** | Oferece `pamac-all` (GUI+CLI+AUR+Flatpak+Snap) ou `pamac-aur` (GUI+CLI+AUR); falha não-fatal | **Desativada** | `--skip-pamac` |
| 10 | **Temas, Apps e Ferramentas** | Instala `fluent-cursor-theme-git`, `gnome-themes-extra`, `gdm-settings` (se `gdm` estiver instalado) e `visual-studio-code-bin` | Ativa | `--skip-extras` |
| 11 | **LinuxToys** | Instala LinuxToys via AUR (`linuxtoys-bin` / `linuxtoys`) | Ativa | `--skip-linuxtoys` |
| 12 | **Configuração de DNS** | Configura DNS IPv4/IPv6 via `systemd-resolved` ou `NetworkManager` | Ativa (`cloudflare`) | `--skip-dns` |
| 13 | **Shell (Zsh + Oh My Zsh)** | Instala `zsh`, Oh My Zsh (verificado por SHA-256), aplica tema (sem sobrescrever tema customizado existente), define shell padrão e ajusta GNOME Terminal se ativo | Ativa (`duellj`) | `--skip-shell` |
| 14 | **Limpeza Segura** | Mantém as 2 últimas versões no cache (`paccache -rk 2`), trata órfãos com segurança, limpa cache AUR (`--aur`), runtimes Flatpak não usados e logs do `journald` | Ativa | `--skip-cleanup` |

### Aplicativos Flatpak Disponíveis

No modo interativo, você escolhe quais apps deseja instalar. Ao usar `--yes` sem um `--config`, todos os 8 aplicativos abaixo são selecionados:

| Aplicativo | ID Flathub |
|---|---|
| ZapZap (WhatsApp) | `com.rtosta.zapzap` |
| Telegram | `org.telegram.desktop` |
| Vesktop | `dev.vencord.Vesktop` |
| Easy Effects | `com.github.wwmm.easyeffects` |
| Ignition | `io.github.flattool.Ignition` |
| Brave Browser | `com.brave.Browser` |
| AdwSteamGtk | `io.github.Foldex.AdwSteamGtk` |
| GNOME Extension Manager | `com.mattjakeman.ExtensionManager` |

### Provedores de DNS Suportados

| Provedor | Servidores IPv4 | Servidores IPv6 | Observação |
|---|---|---|---|
| `cloudflare` *(padrão)* | `1.1.1.1`, `1.0.0.1` | `2606:4700:4700::1111`, `2606:4700:4700::1001` | Privacidade e baixa latência |
| `quad9` | `9.9.9.9`, `149.112.112.112` | `2620:fe::fe`, `2620:fe::9` | Foco em segurança e bloqueio de ameaças |
| `google` | `8.8.8.8`, `8.8.4.4` | `2001:4860:4860::8888`, `2001:4860:4860::8844` | Alta disponibilidade |
| `adguard` | `94.140.14.14`, `94.140.15.15` | `2a10:50c0::ad1:ff`, `2a10:50c0::ad2:ff` | Bloqueio de anúncios e rastreadores |
| `none` | — | — | Mantém a configuração padrão do sistema |

> [!NOTE]
> Quando `systemd-resolved` está ativo, o WELLARCH grava um drop-in em `/etc/systemd/resolved.conf.d/99-wellarch-dns.conf` e configura `dns=systemd-resolved` no NetworkManager. Quando inativo, aplica os servidores via `nmcli` (separados por vírgula em interfaces `ethernet`/`wifi`) e registra os UUIDs modificados para reversão limpa. Também é possível definir `DNS_SERVERS` manualmente via arquivo de configuração.

---

## Exemplos de Uso

```bash
# 1. Modo interativo completo (recomendado na primeira vez)
./wellarch.sh

# 2. Simulação completa sem modificar o sistema
./wellarch.sh --dry-run --yes

# 3. Instalação automática com verificação pós-instalação
./wellarch.sh --yes --post-check

# 4. Personalizar mirrors, tema do Zsh e pular etapas específicas
./wellarch.sh --mirror-countries "Brazil,United States" --zsh-theme agnoster --skip-flatpak --skip-dns

# 5. Salvar escolhas em ~/.config/wellarch/config e reutilizar depois
./wellarch.sh --save-config
./wellarch.sh --config ~/.config/wellarch/config --yes

# 6. Automação totalmente sem TTY (CI / provisionamento)
./wellarch.sh --yes --non-interactive --config ~/.config/wellarch/config
```

---

## Arquivo de Configuração e Precedência

Copie o modelo [`config.example`](config.example) para criar seu perfil reutilizável:

```bash
mkdir -p ~/.config/wellarch
cp config.example ~/.config/wellarch/config
```

O arquivo é lido por um **parser seguro** (sem `source` arbitrário de shell) e validado antes de qualquer alteração no sistema. A ordem de precedência aplicada é sempre:

1. **Flags passadas na linha de comando** *(maior prioridade — sobrescrevem qualquer arquivo)*
2. Arquivo indicado via `--config ARQUIVO`
3. Arquivo indicado na variável `WELLARCH_CONFIG`
4. Padrões internos do WELLARCH

---

## Referência de Flags e Variáveis de Ambiente

### Opções Gerais

| Flag | Descrição |
|---|---|
| `--dry-run` | Simula a execução sem alterar arquivos, pacotes ou manifesto |
| `--yes`, `-y` | Aceita confirmações automaticamente (não remove órfãos sem `--remove-orphans`) |
| `--non-interactive` | Impede prompts interativos (exige `--yes`) |
| `--remove-orphans` | Remove pacotes órfãos (`pacman -Rns`) na etapa de limpeza sem perguntar |
| `--config ARQUIVO` | Carrega configurações de um arquivo com parser seguro |
| `--save-config` | Salva as configurações confirmadas em `~/.config/wellarch/config` (ou no caminho de `--config`) |
| `--mirror-countries LISTA` | Define países para o `reflector` (ex.: `"Brazil,United States"`) |
| `--zsh-theme TEMA` | Define o tema do Oh My Zsh (padrão: `duellj`) |
| `--force-resolv-lock` | Trava `/etc/resolv.conf` com `chattr +i` e usa `dns=none` no NetworkManager (apenas sem `systemd-resolved`) |
| `--skip-resolv-conf` | Não sobrescreve `/etc/resolv.conf` |
| `--log-level NIVEL` | Define o nível de log: `debug`, `info`, `warn` ou `error` |
| `--download-timeout SEG` | Timeout de downloads em segundos (`0` desativa; Flatpak usa padrão de `900s` se omitido) |
| `--download-retries N` | Número máximo de tentativas para downloads (`>= 1`, padrão: `3`) |
| `--post-check` | Executa verificação pós-instalação ao final (AUR Helper, Chaotic-AUR, Flatpak/apps, Shelly, Pamac, LinuxToys, DNS e Zsh/Oh My Zsh) |
| `--uninstall [OPÇÕES]` | Executa [`wellarch-remove.sh`](wellarch-remove.sh) repassando opções extras (ex.: `--uninstall --dry-run --yes`) |
| `--verbose` | Ativa saída detalhada e nível de log `debug` (salvo se `--log-level` for especificado) |
| `--version` | Exibe a versão atual do script |
| `--help`, `-h` | Exibe a ajuda completa no terminal e sai |

### Flags para Pular Etapas (`--skip-*`)

| Flag | Etapa ignorada |
|---|---|
| `--skip-mirrors` | Otimização de mirrors (`reflector`) |
| `--skip-update` | Atualização do sistema (`pacman -Syu`) |
| `--skip-gpu` | Detecção de GPU e instalação de microcode (`intel-ucode` / `amd-ucode`) |
| `--skip-chaotic` | Configuração do repositório Chaotic-AUR |
| `--skip-flatpak` | Instalação do Flatpak, Flathub e aplicativos Flatpak |
| `--skip-shelly` | Instalação do gerenciador Shelly (ativo por padrão) |
| `--skip-pamac` | Instalação do Pamac (já desativada por padrão) |
| `--skip-extras` | Temas, GDM Settings e Visual Studio Code |
| `--skip-linuxtoys` | Instalação do LinuxToys via AUR |
| `--skip-dns` | Configuração de DNS |
| `--skip-shell` | Configuração do Zsh e Oh My Zsh |
| `--skip-cleanup` | Limpeza de cache, órfãos e logs |

### Variáveis de Ambiente Suportadas

| Variável | Descrição | Padrão |
|---|---|---|
| `WELLARCH_CONFIG` | Caminho padrão de configuração carregado automaticamente | — |
| `WELLARCH_LIB_DIR` | Sobrescreve o diretório das bibliotecas `lib/` | Auto-detectado |
| `WELLARCH_MANIFEST_FILE` | Sobrescreve o caminho do manifesto de itens instalados | `~/.config/wellarch/installed-manifest` |
| `WELLARCH_REF` / `WELLARCH_COMMIT` | Branch, tag ou commit baixado pelo `install.sh` | `main` |
| `WELLARCH_INSTALL_DIR` | Diretório de instalação usado pelo `install.sh` | `~/.local/wellarch` |
| `WELLARCH_BIN_DIR` | Diretório onde o `install.sh` cria os symlinks | `~/.local/bin` |

---

## Segurança, Arquivos e Logs

- **Simulação segura (`--dry-run`):** não modifica o sistema, não cria arquivos `.bak` e não escreve no manifesto de instalação.
- **Rollback apenas em falhas:** backups críticos (como `/etc/pacman.conf.bak`, `/etc/pacman.d/mirrorlist.wellarch.bak` e `/etc/resolv.conf.wellarch.bak`) só são restaurados automaticamente se o script falhar ou for interrompido (`INT`/`TERM`) — nunca quando termina com sucesso.
- **Proteção contra symlinks:** `backup_file` e o removedor não desreferenciam nem sobrescrevem symlinks (ex.: `/etc/resolv.conf` gerenciado pelo `systemd-resolved`).
- **Integridade do Oh My Zsh:** o instalador remoto do Oh My Zsh é validado por checksum `SHA-256` antes da execução.
- **Remoção controlada de órfãos:** sob `--yes`, pacotes órfãos são preservados a menos que `--remove-orphans` seja informado explicitamente.

### Caminhos Gerados

| Caminho | Finalidade |
|---|---|
| `~/.config/wellarch/config` | Perfil de configuração salvo com `--save-config` |
| `~/.config/wellarch/installed-manifest` | Registro de pacotes/configs aplicados (lido pelo removedor) |
| `~/.cache/wellarch/wellarch.log` | Log completo de execução do `wellarch.sh` |
| `~/.cache/wellarch/wellarch-remove.log` | Log completo de execução do `wellarch-remove.sh` |
| `~/.local/wellarch/` | Cópia local instalada pelo `install.sh` |
| `~/.local/bin/wellarch` e `~/.local/bin/wellarch-remove.sh` | Symlinks criados pelo `install.sh` |

---

## Desinstalação e Reversão

O removedor ([`wellarch-remove.sh`](wellarch-remove.sh)) desfaz apenas o que foi registrado no manifesto `~/.config/wellarch/installed-manifest` e aceita as flags `--dry-run`, `--yes` / `-y`, `--version` e `--help` / `-h`.

```bash
# Via script principal (recomendado)
./wellarch.sh --uninstall
./wellarch.sh --uninstall --dry-run --yes

# Diretamente pelo script ou pelo symlink instalado
./wellarch-remove.sh --help
~/.local/bin/wellarch-remove.sh --yes
```

| Categoria | Itens |
|---|---|
| **Removidos / revertidos automaticamente** | AUR Helper, seção `[chaotic-aur]` (via `awk` seguro), `chaotic-keyring`/`chaotic-mirrorlist`, Shelly, Pamac, apps/temas extras, LinuxToys, Flatpak e apps Flatpak, drop-ins de DNS (`NetworkManager` / `systemd-resolved`), conexões `nmcli` registradas, trava `+i` e backup de `/etc/resolv.conf` |
| **Opcionais com confirmação *(padrão `n`)*** | Restauração de `/etc/pacman.conf.bak` e `/etc/pacman.d/mirrorlist.wellarch.bak`, remoção de `reflector` e limpeza de `~/.config/wellarch` e `~/.cache/wellarch` |
| **Preservados intencionalmente** | Pacotes essenciais (`base-devel`, `git`, `curl`, `zsh`, `pacman-contrib`, `intel-ucode`/`amd-ucode`), Oh My Zsh, arquivos pessoais e `~/.local/wellarch` *(removível manualmente com `rm -rf ~/.local/wellarch ~/.local/bin/wellarch ~/.local/bin/wellarch-remove.sh`)* |

---

## Novidades da v16.1.0

- **Configuração e CLI mais seguras:** parser de configuração próprio sem `source`, validação estrita de variáveis, precedência garantida das flags CLI sobre `--config`, flags desconhecidas recusadas com erro explícito, suporte a `--mirror-countries`, `--zsh-theme` e `--remove-orphans`, além de 14 etapas alinhadas no fluxo e no menu.
- **Hardware e confiabilidade no Arch:** suporte a microcode AMD (`amd-ucode`), correção da ordem `sudo timeout` em `sudo_run_retry`, criação de `pacman_run` sem timeout curto, inicialização automática do keyring (`pacman-key --init`) para o Chaotic-AUR quando faltar chave secreta local, e detecção segura em `/etc/os-release` sem `ID_LIKE`.
- **Flatpak e DNS aprimorados:** Flatpak executado com `sudo --system --noninteractive` para evitar travamentos em prompts ocultos do Polkit/stdin (com timeout mínimo padrão de `900s` e progresso), correções de `lsattr`, sintaxe de vírgula e rastreamento de UUIDs no NetworkManager, além de proteção de symlinks nos backups.
- **Instalador e removedor evoluídos:** `wellarch-remove.sh` executável com `--dry-run`/`--yes`/`--help`/`--version`, remoção segura de `[chaotic-aur]` com `awk` e reversão via `nmcli`; `install.sh` com staging atômico via `curl`, symlinks em `~/.local/bin` e execução compatível sem TTY.
- **Qualidade e CI:** suíte ampliada para 130 verificações unitárias e de regressão, além de integração automatizada em container `archlinux:latest` no GitHub Actions.

<details>
<summary>Destaques consolidados da série v16.0.0</summary>

- **Shelly como padrão (`shelly-bin`):** substitui o Pamac como gerenciador gráfico padrão, evitando quebras ligadas a atualizações de `pacman` / `libalpm` (Pamac segue opcional com `SKIP_PAMAC=true`).
- **LinuxToys via AUR:** instalado por pacote AUR (`linuxtoys-bin` / `linuxtoys`) sem depender de checksum fixo em script remoto mutável.
- **Limpeza de repositórios e IDs:** removida consulta ao extinto repositório `community` e corrigido o ID oficial do Vesktop (`dev.vencord.Vesktop`) e a listagem Flatpak via `--columns=application`.
- **Prompts e `--dry-run`:** `cleanup()` não restaura mais backups em saída com sucesso (`exit 0`), `--dry-run` não grava backups nem manifesto e prompts aceitam `s`/`sim`/`y`/`yes`.

</details>

---

## Estrutura do Projeto, Testes e Contribuição

```text
WELLARCH/
├── wellarch.sh              # Script principal (orquestra as 14 etapas)
├── install.sh               # Instalador rápido (curl / git + symlinks)
├── wellarch-remove.sh       # Removedor e reversão via manifesto
├── config.example           # Exemplo completo de configuração
├── Makefile                 # Atalhos para lint, formatação e testes
├── lib/                     # Módulos (common, menu, mirrors, aur, flatpak, packages, linuxtoys, dns, system_setup)
├── tests/                   # Suíte unitária, regressão e guardas de dry-run
└── .github/workflows/       # CI: lint (shellcheck/shfmt) + integração em Arch Linux
```

Comandos úteis para desenvolvimento (veja detalhes em [CONTRIBUTING.md](CONTRIBUTING.md)):

```bash
make install-tools   # Instala shellcheck e shfmt
make check           # Executa shellcheck, shfmt e bash -n
make format          # Formata os scripts com shfmt
make test            # Executa a suíte de testes unitários e dry-run
make test-dry-run    # Testa apenas os guardas de dry-run
make dry-run         # Simula uma execução completa do wellarch.sh
```

---

**Versão:** `v16.1.0` · **Licença:** [GPLv3](LICENSE) · **Desenvolvido para:** Wesley ([well-santos](https://github.com/well-santos))
