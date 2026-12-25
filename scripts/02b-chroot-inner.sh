#!/usr/bin/env bash
# =============================================================================
# Etapa 02b (EXECUTADO DENTRO DO CHROOT DEBIAN 13 TRIXIE):
# Instala e configura:
#  - Kernel Debian 13 + headers + live-boot + live-config
#  - Localização pt_BR.UTF-8, fuso America/Sao_Paulo, teclado BR ABNT2 + mouse
#  - Drivers de vídeo AMD Radeon RX 580 8GB VRAM (amdgpu, Vulkan, Mesa, VAAPI)
#  - Rede + Wi-Fi (NetworkManager, wpasupplicant, iw, firmwares Wi-Fi completos)
#  - Ambiente gráfico XFCE4 + Xorg + LightDM (desabilitado no boot!)
#  - Modo texto padrão (multi-user.target) + comandos gui / startx / wifi / instalar
#  - Instalador gráfico Calamares + calamares-settings-debian + cache GRUB offline
#  - Usuário opc (senha opc123) com sudo e grupos de hardware/VirtualBox
# =============================================================================
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive
export LC_ALL=C

# shellcheck disable=SC1091
source /tmp/build-config/config.env

apt_install_optional() {
    for pkg in "$@"; do
        if apt-cache show "${pkg}" >/dev/null 2>&1; then
            apt-get install -y --no-install-recommends "${pkg}" || true
        else
            echo "[chroot] Pacote opcional não disponível no repositório Trixie (ignorado): ${pkg}"
        fi
    done
}

echo "[chroot] 1/10 Atualizando índice APT..."
apt-get update

echo "[chroot] 2/10 Configurando idioma (${LOCALE}), fuso (${TIMEZONE}) e teclado (${KEYMAP_LAYOUT}/${KEYMAP_VARIANT})..."
ln -sf "/usr/share/zoneinfo/${TIMEZONE}" /etc/localtime
echo "${TIMEZONE}" > /etc/timezone

sed -i "s/^# *${LOCALE}/${LOCALE}/" /etc/locale.gen
sed -i 's/^# *en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen
locale-gen
update-locale LANG="${LOCALE}"

# Pré-configura debconf do teclado brasileiro ABNT2
cat << EOF | debconf-set-selections
keyboard-configuration keyboard-configuration/model select Generic 105-key PC (intl.)
keyboard-configuration keyboard-configuration/modelcode string ${KEYMAP_MODEL}
keyboard-configuration keyboard-configuration/layout select Portuguese (Brazil)
keyboard-configuration keyboard-configuration/layoutcode string ${KEYMAP_LAYOUT}
keyboard-configuration keyboard-configuration/variant select Portuguese (Brazil)
keyboard-configuration keyboard-configuration/variantcode string ${KEYMAP_VARIANT}
console-setup console-setup/charmap47 select UTF-8
EOF

apt-get install -y \
    console-setup \
    keyboard-configuration \
    kbd \
    gpm

cat > /etc/default/keyboard << EOF
XKBMODEL="${KEYMAP_MODEL}"
XKBLAYOUT="${KEYMAP_LAYOUT}"
XKBVARIANT="${KEYMAP_VARIANT}"
XKBOPTIONS=""
BACKSPACE="guess"
EOF

echo "[chroot] 3/10 Instalando Kernel Debian 13, headers, live-boot e ferramentas DKMS (para VirtualBox GA)..."
apt-get install -y \
    linux-image-amd64 \
    linux-headers-amd64 \
    initramfs-tools \
    zstd \
    live-boot \
    live-boot-initramfs-tools \
    live-config \
    live-config-systemd \
    dbus \
    dbus-x11 \
    build-essential \
    dkms \
    gcc \
    make \
    perl \
    bzip2 \
    tar \
    squashfs-tools

echo "[chroot] 4/10 Instalando drivers de vídeo AMD Radeon RX 580 8GB VRAM (Polaris 20 / amdgpu / Mesa / Vulkan / VAAPI)..."
apt-get install -y \
    firmware-amd-graphics \
    xorg \
    xinit \
    x11-xserver-utils \
    xserver-xorg-input-all \
    xserver-xorg-input-libinput \
    xserver-xorg-video-amdgpu \
    xserver-xorg-video-ati \
    xserver-xorg-video-vesa \
    xserver-xorg-video-fbdev \
    libgl1-mesa-dri \
    libglx-mesa0 \
    libvulkan1 \
    mesa-vulkan-drivers \
    mesa-va-drivers \
    vainfo \
    mesa-utils \
    vulkan-tools \
    lm-sensors

# Utilitários e drivers extras para RX 580 8GB (VDPAU, monitoramento VRAM/GPU em tempo real e OpenCL)
apt_install_optional mesa-vdpau-drivers radeontop mesa-opencl-icd clinfo

# Habilita Early KMS para amdgpu no initramfs (embute firmware polaris10 da RX 580 no initrd)
if ! grep -qx 'amdgpu' /etc/initramfs-tools/modules 2>/dev/null; then
    echo 'amdgpu' >> /etc/initramfs-tools/modules
fi

# Valida presença dos firmwares Polaris 10/20 (RX 580 8GB)
if ls /lib/firmware/amdgpu/polaris10_* >/dev/null 2>&1; then
    echo "[chroot] Firmwares AMD RX 580 (polaris10) verificados com sucesso!"
else
    echo "[chroot][AVISO] Firmwares polaris10_* não encontrados em /lib/firmware/amdgpu."
fi

echo "[chroot] 5/10 Instalando suporte completo a Rede e Wi-Fi (NetworkManager + firmwares)..."
apt-get install -y \
    network-manager \
    network-manager-applet \
    wpasupplicant \
    iw \
    rfkill \
    wireless-regdb \
    firmware-linux \
    firmware-linux-nonfree \
    firmware-misc-nonfree \
    firmware-iwlwifi \
    firmware-realtek \
    firmware-atheros \
    iproute2 \
    iputils-ping \
    dnsutils \
    net-tools \
    curl \
    wget \
    openssh-client \
    openssh-server

# Configuração segura do servidor SSH (sshd) permitindo login por senha para o usuário opc
mkdir -p /etc/ssh/sshd_config.d
cat > /etc/ssh/sshd_config.d/10-debianopc.conf << 'EOF'
PasswordAuthentication yes
KbdInteractiveAuthentication yes
PermitRootLogin no
EOF

# Firmwares opcionais adicionais (Broadcom / Intel / etc.) caso presentes no Trixie
apt_install_optional firmware-brcm80211 firmware-intel-sound wireless-tools

echo "[chroot] 6/10 Instalando Ambiente Gráfico XFCE4, LightDM (sob demanda) e utilitários..."
apt-get install -y \
    xfce4 \
    xfce4-goodies \
    xfce4-terminal \
    lightdm \
    lightdm-gtk-greeter \
    gvfs \
    gvfs-backends \
    pipewire-audio \
    pavucontrol \
    firefox-esr \
    nano \
    vim \
    htop \
    pciutils \
    usbutils \
    parted \
    gparted \
    dosfstools \
    e2fsprogs \
    ntfs-3g \
    bash-completion

apt_install_optional policykit-1-gnome xfce-polkit lxpolkit fastfetch

echo "[chroot] 7/10 Instalando Instalador Gráfico Calamares + ferramentas GRUB (BIOS & UEFI)..."
apt-get install -y \
    calamares \
    calamares-settings-debian \
    grub-common \
    grub2-common \
    grub-pc-bin \
    grub-efi-amd64-bin \
    efibootmgr \
    os-prober

# Pré-baixa pacotes grub-pc e grub-efi-amd64 em /opt/grub-debs para instalação offline pelo Calamares
# (baixados em chamadas separadas porque grub-pc e grub-efi-amd64 conflitam entre si no APT)
echo "[chroot] Pré-baixando pacotes GRUB (BIOS + UEFI) em /opt/grub-debs para suporte offline no Calamares..."
mkdir -p /opt/grub-debs/partial
apt-get install -y --download-only -o Dir::Cache::archives=/opt/grub-debs grub-pc || true
apt-get install -y --download-only -o Dir::Cache::archives=/opt/grub-debs grub-efi-amd64 grub-efi-amd64-signed shim-signed || true

# Aplica nossas configurações customizadas do Calamares sobre o calamares-settings-debian
echo "[chroot] Aplicando configurações customizadas do Calamares..."
cp -v /tmp/build-config/settings.conf /etc/calamares/settings.conf
cp -v /tmp/build-config/modules/*.conf /etc/calamares/modules/
cp -v /tmp/build-config/bootloader-prep.sh /usr/local/sbin/calamares-bootloader-prep.sh
cp -v /tmp/build-config/post-install.sh /usr/local/sbin/calamares-post-install.sh
chmod 755 /usr/local/sbin/calamares-bootloader-prep.sh /usr/local/sbin/calamares-post-install.sh

echo "[chroot] 8/10 Criando usuário padrão '${DEFAULT_USER}' (senha '${DEFAULT_PASS}') e /etc/skel..."
# Garante grupo vboxsf antes mesmo da etapa do VirtualBox Guest Additions
groupadd -f vboxsf

# Configura /etc/skel para que tanto 'opc' quanto usuários criados no Calamares herdem startx -> XFCE
printf '#!/bin/sh\nexec startxfce4\n' > /etc/skel/.xinitrc
chmod 755 /etc/skel/.xinitrc

# Configura teclado BR no XFCE por padrão para novos usuários
mkdir -p /etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml
cat > /etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml/keyboard-layout.xml << EOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="keyboard-layout" version="1.0">
  <property name="Default" type="empty">
    <property name="XkbDisable" type="bool" value="false"/>
    <property name="XkbLayout" type="string" value="${KEYMAP_LAYOUT}"/>
    <property name="XkbVariant" type="string" value="${KEYMAP_VARIANT}"/>
    <property name="XkbModel" type="string" value="${KEYMAP_MODEL}"/>
  </property>
</channel>
EOF

# Cria usuário padrão opc com senha opc123
if ! id "${DEFAULT_USER}" >/dev/null 2>&1; then
    useradd -m -s /bin/bash -c "Usuario OPC" "${DEFAULT_USER}"
fi
echo "${DEFAULT_USER}:${DEFAULT_PASS}" | chpasswd
echo "root:${ROOT_PASS}" | chpasswd

# Adiciona usuário aos grupos de hardware, rede, sudo e VirtualBox
for grp in sudo video audio netdev plugdev cdrom dip bluetooth vboxsf users; do
    if getent group "${grp}" >/dev/null 2>&1; then
        usermod -aG "${grp}" "${DEFAULT_USER}"
    fi
done

# Atalho na Área de Trabalho do usuário opc no modo Live para abrir o Calamares
mkdir -p "/home/${DEFAULT_USER}/Desktop"
cat > "/home/${DEFAULT_USER}/Desktop/instalar-sistema.desktop" << 'EOF'
[Desktop Entry]
Type=Application
Version=1.0
Name=Instalar DebianOPC 13 no Disco
Comment=Inicia o instalador grafico Calamares
Exec=/usr/local/bin/instalar
Icon=calamares
Terminal=false
Categories=System;
EOF
chmod 755 "/home/${DEFAULT_USER}/Desktop/instalar-sistema.desktop"
cp -a /etc/skel/. "/home/${DEFAULT_USER}/"
chown -R "${DEFAULT_USER}:${DEFAULT_USER}" "/home/${DEFAULT_USER}"

# Permite que o usuário opc rode startx no TTY e use sudo normalmente
cat > /etc/X11/Xwrapper.config << 'EOF'
allowed_users=anybody
needs_root_rights=yes
EOF

# Configura live-config para NÃO sobrescrever usuário opc, senha opc123, configs X11
# e NUNCA ativar autologin (exige tela de login e senha em todas as etapas!)
mkdir -p /etc/live/config.conf.d
cat > /etc/live/config.conf.d/10-custom.conf << EOF
LIVE_USERNAME="${DEFAULT_USER}"
LIVE_USER_FULLNAME="Usuario OPC"
LIVE_USER_DEFAULT_GROUPS="sudo,video,audio,netdev,plugdev,cdrom,dip,bluetooth,vboxsf"
LIVE_NOAUTOLOGIN="true"
LIVE_NOCOMPONENTS="user-setup,sudo,xserver-xorg,lightdm,systemd,sysvinit,gdm3,sddm,slim,lxdm,nodm,xinit"
EOF

echo "[chroot] 9/10 Configurando boot padrão em MODO TEXTO (multi-user.target) com login/senha em todas as etapas..."
systemctl set-default multi-user.target
# Garante LightDM apenas em graphical.target (display-manager.service), nunca em multi-user.target
rm -f /etc/systemd/system/multi-user.target.wants/lightdm.service 2>/dev/null || true
if [ -f /usr/lib/systemd/system/lightdm.service ]; then
    ln -sf /usr/lib/systemd/system/lightdm.service /etc/systemd/system/display-manager.service
elif [ -f /lib/systemd/system/lightdm.service ]; then
    ln -sf /lib/systemd/system/lightdm.service /etc/systemd/system/display-manager.service
fi
systemctl enable NetworkManager.service
systemctl enable ssh.service
systemctl enable gpm.service
systemctl enable os-boot-mode.service
systemctl enable vbox-ga-check.service

# Identidade customizada do sistema (exibe IPv4 atual via \4 para facilitar acesso SSH)
cat > /etc/issue << EOF
===========================================================================
  ${OS_PRETTY_NAME}  (Kernel \r - \m)
  Teclado: BR (ABNT2) | Video: AMD RX 580 + VirtualBox GA | Rede: Wi-Fi + SSH
---------------------------------------------------------------------------
  Login padrao : ${DEFAULT_USER}
  Senha padrao : ${DEFAULT_PASS}
  IP / SSH     : ssh ${DEFAULT_USER}@\4
===========================================================================

EOF

cat > /etc/motd << EOF

===========================================================================
  Bem-vindo ao ${OS_PRETTY_NAME}!
---------------------------------------------------------------------------
  Comandos rapidos no Modo Texto:
    gui               -> Abrir tela de login grafica (LightDM -> XFCE)
    gui startx        -> Iniciar ambiente grafico XFCE direto (startx)
    wifi (ou nmtui)   -> Configurar rede Wi-Fi / Ethernet
    gpu-info          -> Verificar GPU AMD RX 580 8GB VRAM / VirtualBox
    instalar          -> Abrir o instalador grafico Calamares
===========================================================================

EOF

echo "[chroot] 10/10 Atualizando initramfs com firmwares AMD RX 580 e Wi-Fi..."
update-initramfs -u -k all

echo "[chroot] Configuração interna finalizada com sucesso!"
