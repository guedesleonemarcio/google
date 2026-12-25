#!/usr/bin/env bash
# =============================================================================
# Pós-instalação executada pelo Calamares dentro do sistema recém-instalado.
# Garante:
#  1. Boot padrão em MODO TEXTO (multi-user.target) sem LightDM automático
#  2. Entrada extra no GRUB instalado para iniciar direto no XFCE se desejado
#  3. Teclado BR ABNT2 preservado no console e no X11
#  4. Remoção de serviços exclusivos do Live ISO (os-boot-mode / live-boot)
#  5. Limpeza do cache temporário /opt/grub-debs
# =============================================================================
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

echo "[post-install] Configurando boot padrão em MODO TEXTO (multi-user.target) com login e senha obrigatórios..."
systemctl set-default multi-user.target
# Mantém LightDM somente no display-manager.service (graphical.target) e NUNCA em multi-user.target
rm -f /etc/systemd/system/multi-user.target.wants/lightdm.service 2>/dev/null || true
if [ -f /usr/lib/systemd/system/lightdm.service ]; then
    ln -sf /usr/lib/systemd/system/lightdm.service /etc/systemd/system/display-manager.service
elif [ -f /lib/systemd/system/lightdm.service ]; then
    ln -sf /lib/systemd/system/lightdm.service /etc/systemd/system/display-manager.service
fi
systemctl disable os-boot-mode.service 2>/dev/null || true
rm -f /etc/systemd/system/os-boot-mode.service \
      /etc/systemd/system/multi-user.target.wants/os-boot-mode.service \
      /etc/systemd/system/getty@tty1.service.d/live-config_autologin.conf \
      /etc/systemd/system/getty@tty1.service.d/autologin.conf \
      /etc/lightdm/lightdm.conf.d/90-installer-session.conf \
      /usr/share/xsessions/calamares-installer.desktop

# Garante que LightDM exija tela de login e senha no sistema instalado (sem autologin)
if [ -f /etc/lightdm/lightdm.conf ]; then
    sed -i 's/^[[:space:]]*autologin-user=/#autologin-user=/' /etc/lightdm/lightdm.conf
fi
mkdir -p /etc/lightdm/lightdm.conf.d
cat > /etc/lightdm/lightdm.conf.d/10-require-login.conf << 'EOF'
[Seat:*]
autologin-user=
autologin-user-timeout=0
allow-guest=false
greeter-hide-users=false
greeter-show-manual-login=true
user-session=xfce
EOF

echo "[post-install] Habilitando serviços essenciais (NetworkManager, ssh, gpm, vbox)..."
systemctl enable NetworkManager.service 2>/dev/null || true
systemctl enable ssh.service 2>/dev/null || true
systemctl enable gpm.service 2>/dev/null || true
systemctl enable vbox-ga-check.service 2>/dev/null || true
systemctl enable vboxadd.service 2>/dev/null || true
systemctl enable vboxadd-service.service 2>/dev/null || true

echo "[post-install] Regenerando chaves de host únicas do servidor SSH (sshd)..."
rm -f /etc/ssh/ssh_host_*
ssh-keygen -A >/dev/null 2>&1 || dpkg-reconfigure -f noninteractive openssh-server || true

echo "[post-install] Garantindo teclado BR (ABNT2) no console e X11..."
cat > /etc/default/keyboard << 'EOF'
XKBMODEL="abnt2"
XKBLAYOUT="br"
XKBVARIANT="abnt2"
XKBOPTIONS=""
BACKSPACE="guess"
EOF

echo "[post-install] Removendo pacotes exclusivos do ambiente Live..."
apt-get purge -y live-boot live-boot-initramfs-tools live-config live-config-systemd calamares calamares-settings-debian 2>/dev/null || true
apt-get autoremove -y 2>/dev/null || true
rm -rf /etc/live /opt/grub-debs /etc/calamares

echo "[post-install] Garantindo integridade do usuário padrão 'opc' (senha 'opc123') no sistema instalado..."
groupadd -f vboxsf
if ! id "opc" >/dev/null 2>&1; then
    echo "[post-install] Usuário 'opc' não encontrado após Calamares; recriando 'opc' com senha padrão 'opc123'..."
    useradd -m -s /bin/bash -c "Usuario OPC" opc
    echo "opc:opc123" | chpasswd
else
    # Verifica se o hash da senha em /etc/shadow está ausente ou bloqueado (! / *)
    OPC_HASH="$(awk -F: '$1=="opc"{print $2}' /etc/shadow 2>/dev/null || true)"
    if [ -z "${OPC_HASH}" ] || [[ "${OPC_HASH}" == "!"* ]] || [[ "${OPC_HASH}" == "*"* ]]; then
        echo "[post-install] Conta 'opc' estava sem hash válido ou bloqueada no /etc/shadow; aplicando senha 'opc123'..."
        echo "opc:opc123" | chpasswd
        passwd -u opc 2>/dev/null || true
    fi
    usermod -s /bin/bash opc 2>/dev/null || true
fi

for grp in sudo video audio netdev plugdev cdrom dip bluetooth vboxsf users; do
    if getent group "${grp}" >/dev/null 2>&1; then
        usermod -aG "${grp}" opc 2>/dev/null || true
    fi
done

# Garante também que root não fique bloqueado caso o Calamares não tenha definido senha de root
ROOT_HASH="$(awk -F: '$1=="root"{print $2}' /etc/shadow 2>/dev/null || true)"
if [ -z "${ROOT_HASH}" ] || [[ "${ROOT_HASH}" == "!"* ]] || [[ "${ROOT_HASH}" == "*"* ]]; then
    echo "root:opc123" | chpasswd
fi

echo "[post-install] Garantindo ~/.xinitrc para todos os usuários em /home..."
for user_home in /home/*; do
    if [ -d "${user_home}" ]; then
        user_name="$(basename "${user_home}")"
        if [ ! -f "${user_home}/.xinitrc" ]; then
            printf '#!/bin/sh\nexec startxfce4\n' > "${user_home}/.xinitrc"
            chmod 755 "${user_home}/.xinitrc"
            chown "${user_name}:${user_name}" "${user_home}/.xinitrc" 2>/dev/null || true
        fi
        # Remove atalho de instalação da área de trabalho no sistema já instalado
        rm -f "${user_home}/Desktop/instalar-sistema.desktop" 2>/dev/null || true
    fi
done

echo "[post-install] Adicionando entrada opcional no GRUB para boot direto em Modo Gráfico (XFCE)..."
cat > /etc/grub.d/41_xfce_graphical << 'EOF'
#!/bin/sh
exec tail -n +3 $0
# Entrada adicional gerada para iniciar diretamente no ambiente gráfico XFCE
menuentry "DebianOPC 13 - Iniciar Direto em Ambiente Grafico (XFCE)" --class gnu-linux --class os {
    insmod gzio
    insmod part_gpt
    insmod part_msdos
    insmod ext2
    search --no-floppy --set=root --file /boot/vmlinuz
    if [ -f /vmlinuz ]; then
        linux /vmlinuz root=LABEL=ROOT_AUTO ro quiet systemd.unit=graphical.target
        initrd /initrd.img
    fi
}
EOF

# Detecta o UUID da partição raiz real instalada para a entrada GRUB gráfica funcionar com precisão
ROOT_UUID="$(findmnt -no UUID / 2>/dev/null || true)"
LATEST_KERNEL="$(ls -1 /boot/vmlinuz-* 2>/dev/null | sort -V | tail -n1 || true)"
LATEST_INITRD=""
if [ -n "${LATEST_KERNEL}" ]; then
    KVER="${LATEST_KERNEL#/boot/vmlinuz-}"
    LATEST_INITRD="/boot/initrd.img-${KVER}"
fi

if [ -n "${ROOT_UUID}" ] && [ -n "${LATEST_KERNEL}" ] && [ -f "${LATEST_INITRD}" ]; then
    cat > /etc/grub.d/41_xfce_graphical << EOF
#!/bin/sh
exec tail -n +3 \$0
menuentry "DebianOPC 13 - Iniciar Direto em Ambiente Grafico (XFCE)" --class gnu-linux --class os {
    insmod gzio
    insmod part_gpt
    insmod part_msdos
    insmod ext2
    search --no-floppy --fs-uuid --set=root ${ROOT_UUID}
    linux ${LATEST_KERNEL} root=UUID=${ROOT_UUID} ro quiet systemd.unit=graphical.target
    initrd ${LATEST_INITRD}
}
EOF
    chmod +x /etc/grub.d/41_xfce_graphical
else
    rm -f /etc/grub.d/41_xfce_graphical
fi

echo "[post-install] Atualizando initramfs e GRUB do sistema instalado..."
update-initramfs -u -k all || true
update-grub || true

echo "[post-install] Concluído com sucesso!"
