# DebianOPC 13 (Trixie) — Construtor de Sistema Operacional do Zero

Conjunto de scripts modulares para construir, **do zero** via `debootstrap`, uma ISO híbrida (**BIOS + UEFI**) bootável e instalável baseada no **Debian 13 (`trixie`)**, otimizada para ser compilada em uma **VM Oracle VirtualBox com 8 GB de RAM e 12 núcleos Xeon**.

---

## Recursos Incluídos no Sistema

| Recurso | Implementação |
| :--- | :--- |
| **Base do SO** | Debian 13 (`trixie`) `amd64` construído do zero com `debootstrap` (`main`, `contrib`, `non-free`, `non-free-firmware`) |
| **Modo de Boot Padrão** | **Modo Texto** (`multi-user.target`) com comando rápido `gui` / `startx` para abrir o XFCE (ou `gui lightdm` para tela de login) |
| **Ambiente Gráfico** | **XFCE4** + `xfce4-goodies` + `xorg` + `lightdm` (sob demanda) + áudio PipeWire + Firefox ESR |
| **Teclado & Mouse** | Teclado **Brasileiro ABNT2** (`br` / `abnt2`) no console e no X11 + mouse `libinput` (X11) e `gpm` (console texto) |
| **Vídeo AMD RX 580 8GB VRAM** | `firmware-amd-graphics` (microcódigo `polaris10` no `initramfs` com Early KMS), `amdgpu` (`dpm=1`, `audio=1`), `xserver-xorg-video-amdgpu`, Mesa OpenGL + Vulkan RADV (`mesa-vulkan-drivers`), VAAPI/VDPAU (`mesa-va-drivers`, `mesa-vdpau-drivers`, `vainfo`), OpenCL, `radeontop`, `lm-sensors` e `OutputClass` (`MatchDriver "amdgpu"`, `TearFree`, `DRI3`) — 100% compatível com a GPU virtual do VirtualBox! |
| **Rede, Wi-Fi & SSH** | `NetworkManager` (`nmtui`/`nmcli` + applet XFCE), `wpasupplicant`, `iw`, `rfkill`, firmwares Wi-Fi (`iwlwifi`, `realtek`, `atheros`, `brcm80211`, `linux-nonfree`) e servidor SSH **`openssh-server`** (`sshd` habilitado no boot com chaves regeneradas na instalação e IP exibido no `/etc/issue`) |
| **Oracle VirtualBox Guest Additions** | Instalado diretamente da ISO oficial da Oracle dentro do chroot compilado para o kernel Debian 13 (`KERN_VER` + `rcvboxadd quicksetup`) + verificação automática no boot (`vbox-ga-check.service` somente em VirtualBox) |
| **Usuário Padrão** | Usuário **`opc`** / senha **`opc123`** (com `sudo`, `video`, `audio`, `netdev`, `plugdev`, `vboxsf`) |
| **Instalador no GRUB + Calamares** | Menu **GRUB2** (BIOS + UEFI) com entrada dedicada **"INSTALAR NO DISCO (Instalador Grafico Calamares)"**, além de modo Live Texto, Live XFCE e Modo Seguro (`nomodeset`). Suporte a instalação do GRUB tanto online quanto offline! |

---

## Pré-requisitos na VM de Build (Oracle VirtualBox)

* **SO da VM de build:** Debian 12/13 ou Ubuntu 22.04/24.04 (`amd64`).
* **RAM:** 8 GB (os scripts constroem **em disco** e limitam o `mksquashfs` a `-mem 3G` para nunca estourar a memória da VM).
* **CPU:** 12 núcleos Xeon (aproveitados automaticamente via `nproc` na compilação DKMS/VirtualBox GA e compressão `zstd` do `squashfs`).
* **Disco livre:** Pelo menos **20 GB livres** no disco virtual da VM.
* **Rede:** Acesso à internet para baixar pacotes do Debian 13 e a ISO do VirtualBox Guest Additions (ou informe uma ISO local em `config.env`).

> **Pasta Compartilhada do VirtualBox (`vboxsf`):** Se você montar esta pasta do Windows direto na VM (ex.: `/media/sf_debian12`) e executar `sudo bash /media/sf_debian12/orchestrator.sh`, o **`orchestrator.sh` detecta automaticamente o `vboxsf`**, faz o staging seguro para um disco Linux local (`/var/tmp/debian13-opc-builder`), executa todo o build sem erros de permissão POSIX e **copia a ISO final de volta para a sua pasta do Windows (`output/`)** ao terminar!

---

## Como Executar dentro da VM Oracle VirtualBox (via `orchestrator.sh`)

O ponto de entrada recomendado para rodar dentro da VM VirtualBox é o **[`orchestrator.sh`](orchestrator.sh)**:

### 1. Modo Automático (um único comando)

```bash
# Rodando direto da pasta compartilhada VirtualBox ou de uma pasta local na VM:
sudo bash ./orchestrator.sh --auto-swap
```

### 2. Modo Interativo (Menu no Terminal da VM)

```bash
sudo bash ./orchestrator.sh --menu
```

### 3. Principais Opções do Orchestrator

```bash
# Diagnosticar hardware da VM VirtualBox (CPUs, RAM, disco, vboxsf, CD Guest Additions)
bash ./orchestrator.sh --check

# Ver status das etapas concluídas (checkpoint) e tamanho da ISO
bash ./orchestrator.sh --status

# Retomar automaticamente a partir da etapa onde parou (ex: queda de rede)
sudo bash ./orchestrator.sh --resume

# Usar ISO local do VirtualBox Guest Additions (ou insira o CD pelo menu Dispositivos da VM)
sudo bash ./orchestrator.sh --vbox-iso /dev/cdrom

# Alterar compressão para XZ (ISO menor) e exportar para outro diretório
sudo bash ./orchestrator.sh --comp xz --copy-output-to /media/sf_debian12/output

# Limpar tudo e reconstruir do zero
sudo bash ./orchestrator.sh --clean-all
```

Ao final, a ISO híbrida (BIOS + UEFI) e o log completo estarão em:

```text
output/debianopc-13.0-amd64.iso
output/debianopc-13.0-amd64.iso.sha256
logs/build-YYYYMMDD-HHMMSS.log
```

*(O script simples [`build.sh`](build.sh) também continua disponível caso prefira execução direta sem checkpoint/staging.)*

---

## Opções do Menu GRUB da ISO Gerada

Ao dar boot pela ISO (no VirtualBox ou em PC real via pendrive):

1. **DebianOPC 13 - Iniciar em Modo Texto (Login/Senha - Padrao)**
   Entra no terminal texto (TTY1) exibindo a **tela de login e senha** (sem autologin). Faça login com **`opc`** / **`opc123`**.
2. **DebianOPC 13 - INSTALAR NO DISCO (Login -> Instalador Calamares)**
   Abre a **tela de login e senha gráfica (LightDM)** e, após autenticar com **`opc`** / **`opc123`**, inicia diretamente o instalador gráfico **Calamares**.
3. **DebianOPC 13 - Iniciar Live em Ambiente Grafico XFCE (Login/Senha)**
   Abre a **tela de login e senha gráfica (LightDM)** e, após autenticar com **`opc`** / **`opc123`**, entra no desktop **XFCE** (com atalho na área de trabalho para o Calamares).
4. **DebianOPC 13 - Modo Seguro / Recuperacao (nomodeset - Texto)**
   Fallback sem KMS para diagnóstico de vídeo (também com tela de login e senha).

---

## Comandos Rápidos no Modo Texto

Após fazer login com `opc` / `opc123`:

* `gui` — Abre a **tela de login e senha gráfica (LightDM)** para entrar no ambiente gráfico **XFCE** (`gui startx` inicia diretamente via `startx` se preferir).
* `wifi` (ou `nmtui`) — Abre a interface de texto do NetworkManager para conectar em redes **Wi-Fi**.
* `gpu-info` — Verifica a placa **AMD Radeon RX 580 8GB VRAM** (driver `amdgpu`, 8192 MB VRAM, firmware `polaris10`, temperatura, OpenGL/Vulkan/VAAPI) ou GPU do VirtualBox. Use `sudo radeontop` para monitorar uso da RX 580 em tempo real.
* `instalar` — Abre o instalador gráfico **Calamares** (funciona tanto no terminal texto quanto dentro do XFCE).

> **Após a instalação pelo Calamares:** O sistema instalado no disco continua iniciando em **Modo Texto** por padrão (`multi-user.target`), com o comando `gui` / `startx` disponível a qualquer momento, e também cria uma entrada extra no GRUB do disco chamado **"DebianOPC 13 - Iniciar Direto em Ambiente Grafico (XFCE)"** caso queira iniciar direto na interface gráfica.

---

## Estrutura do Projeto

```text
.
├── orchestrator.sh                          # Orchestrator completo para VM VirtualBox (staging vboxsf, checkpoints, logs, menu, swap)
├── build.sh                                 # Script direto de build sequencial (00 -> 05)
├── config.env                               # Variáveis centrais (Debian 13, opc/opc123, 12 cores, 8GB RAM)
├── scripts/
│   ├── common.sh                            # Funções compartilhadas (logs, mount/umount seguro)
│   ├── 00-check-host.sh                     # Valida VM host e instala dependências de build
│   ├── 01-debootstrap.sh                    # Constrói base Debian 13 (trixie) do zero
│   ├── 02-configure-chroot.sh               # Prepara mounts e executa configuração no chroot
│   ├── 02b-chroot-inner.sh                  # Instala kernel, AMD RX 580, Wi-Fi, BR ABNT2, XFCE, Calamares, opc
│   ├── 03-install-vbox-additions.sh         # Instala Oracle VirtualBox Guest Additions oficial para o kernel alvo
│   ├── 04-build-squashfs.sh                 # Compacta rootfs em filesystem.squashfs (12 cores / teto 3GB RAM)
│   ├── 05-build-iso-grub.sh                 # Gera ISO híbrida BIOS + UEFI com GRUB2
│   └── 99-clean.sh                          # Limpeza segura
└── config/
    ├── grub/grub.cfg                        # Menu GRUB2 da ISO Live + Instalador Calamares
    ├── calamares/                           # settings.conf, módulos e scripts de pós-instalação + GRUB offline
    ├── x11/                                 # Teclado BR ABNT2 (00-keyboard.conf) e AMD RX 580 (20-amdgpu.conf)
    ├── systemd/                             # os-boot-mode.service (GRUB -> Calamares/XFCE/Texto) e vbox-ga-check
    └── bin/                                 # Comandos gui, instalar, calamares-session e wifi
```
