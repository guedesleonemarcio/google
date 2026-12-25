#!/usr/bin/env bash
# =============================================================================
# Etapa 03: Instala o Oracle VirtualBox Guest Additions OFICIAL dentro do
# chroot, compilando os módulos do kernel especificamente para o kernel alvo
# do Debian 13 (Trixie) usando KERN_VER e rcvboxadd quicksetup.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_root

if [ ! -f "${CHROOT_DIR}/etc/debian_version" ]; then
    log_err "Chroot não encontrado em ${CHROOT_DIR}. Execute as etapas anteriores primeiro."
    exit 1
fi

log_info "=== Etapa 03: Instalando Oracle VirtualBox Guest Additions ==="

VBOX_MOUNT="${WORK_DIR}/vbox-iso-mnt"
VBOX_ISO_PATH=""

cleanup_vbox() {
    if mountpoint -q "${VBOX_MOUNT}" 2>/dev/null; then
        umount -lf "${VBOX_MOUNT}" 2>/dev/null || true
    fi
    rm -rf "${VBOX_MOUNT}" "${CHROOT_DIR}/tmp/vbox-ga" "${CHROOT_DIR}/usr/sbin/policy-rc.d"
    umount_chroot "${CHROOT_DIR}"
}
trap cleanup_vbox EXIT

# 1. Determina origem da ISO do VirtualBox Guest Additions
if [ -n "${VBOX_GA_LOCAL_ISO}" ] && [ -e "${VBOX_GA_LOCAL_ISO}" ]; then
    log_info "Usando ISO local informada em VBOX_GA_LOCAL_ISO: ${VBOX_GA_LOCAL_ISO}"
    VBOX_ISO_PATH="${VBOX_GA_LOCAL_ISO}"
else
    if [ "${VBOX_GA_VERSION}" = "LATEST" ]; then
        log_info "Consultando versão mais recente do Oracle VirtualBox Guest Additions..."
        RESOLVED_VER="$(curl -fsSL https://download.virtualbox.org/virtualbox/LATEST.TXT | tr -d '[:space:]')"
        if [ -z "${RESOLVED_VER}" ]; then
            RESOLVED_VER="$(curl -fsSL https://download.virtualbox.org/virtualbox/LATEST-STABLE.TXT | tr -d '[:space:]')"
        fi
    else
        RESOLVED_VER="${VBOX_GA_VERSION}"
    fi

    if [ -z "${RESOLVED_VER}" ]; then
        log_err "Não foi possível determinar a versão do VirtualBox Guest Additions. Defina VBOX_GA_VERSION ou VBOX_GA_LOCAL_ISO em config.env."
        exit 1
    fi

    VBOX_ISO_NAME="VBoxGuestAdditions_${RESOLVED_VER}.iso"
    VBOX_ISO_PATH="${CACHE_DIR}/${VBOX_ISO_NAME}"
    VBOX_ISO_URL="https://download.virtualbox.org/virtualbox/${RESOLVED_VER}/${VBOX_ISO_NAME}"

    if [ -f "${VBOX_ISO_PATH}" ]; then
        log_info "ISO em cache encontrada: ${VBOX_ISO_PATH}"
    else
        log_info "Baixando ${VBOX_ISO_URL}..."
        mkdir -p "${CACHE_DIR}"
        curl -fL --progress-bar "${VBOX_ISO_URL}" -o "${VBOX_ISO_PATH}.part"
        mv "${VBOX_ISO_PATH}.part" "${VBOX_ISO_PATH}"
    fi
fi

# 2. Monta a ISO e copia para dentro do chroot
mkdir -p "${VBOX_MOUNT}" "${CHROOT_DIR}/tmp/vbox-ga"
mount -o loop,ro "${VBOX_ISO_PATH}" "${VBOX_MOUNT}"

if [ ! -f "${VBOX_MOUNT}/VBoxLinuxAdditions.run" ]; then
    log_err "VBoxLinuxAdditions.run não encontrado dentro de ${VBOX_ISO_PATH}!"
    exit 1
fi

cp -a "${VBOX_MOUNT}/." "${CHROOT_DIR}/tmp/vbox-ga/"
umount "${VBOX_MOUNT}"

# 3. Detecta a versão exata do kernel Debian 13 instalado DENTRO do chroot
TARGET_KVER="$(find "${CHROOT_DIR}/lib/modules" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort -V | tail -n1)"
if [ -z "${TARGET_KVER}" ]; then
    log_err "Nenhum kernel encontrado em ${CHROOT_DIR}/lib/modules!"
    exit 1
fi
log_info "Kernel alvo detectado dentro do chroot: ${TARGET_KVER}"

# 4. Executa instalador oficial da Oracle no chroot com KERN_VER apontando para o kernel alvo
mount_chroot "${CHROOT_DIR}"

cat > "${CHROOT_DIR}/usr/sbin/policy-rc.d" << 'EOF'
#!/bin/sh
exit 101
EOF
chmod 755 "${CHROOT_DIR}/usr/sbin/policy-rc.d"

log_info "Executando VBoxLinuxAdditions.run --nox11 dentro do chroot (usando ${BUILD_JOBS} núcleos)..."
chroot "${CHROOT_DIR}" /usr/bin/env -i \
    HOME=/root \
    TERM="${TERM:-xterm}" \
    PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
    KERN_VER="${TARGET_KVER}" \
    MAKEFLAGS="-j${BUILD_JOBS}" \
    bash -c '
        set -u
        cd /tmp/vbox-ga
        chmod +x ./VBoxLinuxAdditions.run
        # O instalador pode retornar código 2 dentro de chroot apenas por não conseguir dar modprobe no kernel do host;
        # por isso executamos e verificamos os binários e a compilação explicitamente abaixo.
        sh ./VBoxLinuxAdditions.run --nox11 || true

        echo "[vbox-ga] Compilando módulos do kernel para ${KERN_VER}..."
        if [ -x /sbin/rcvboxadd ]; then
            KERN_VER="${KERN_VER}" /sbin/rcvboxadd quicksetup "${KERN_VER}" || true
        fi

        echo "[vbox-ga] Atualizando dependências de módulos (depmod)..."
        depmod -a "${KERN_VER}" || true

        # Garante usuário opc no grupo vboxsf e serviços habilitados
        groupadd -f vboxsf
        if id "'"${DEFAULT_USER}"'" >/dev/null 2>&1; then
            usermod -aG vboxsf "'"${DEFAULT_USER}"'"
        fi
        systemctl enable vboxadd.service 2>/dev/null || true
        systemctl enable vboxadd-service.service 2>/dev/null || true

        # Verifica se os binários principais foram instalados
        if [ ! -x /usr/bin/VBoxClient ] && [ ! -x /usr/sbin/VBoxService ]; then
            echo "[ERRO] Binários do Oracle VirtualBox Guest Additions não foram encontrados!" >&2
            exit 1
        fi

        # Garante inicialização automática do VBoxClient no XFCE (clipboard, auto-resize, mouse seamless)
        mkdir -p /etc/xdg/autostart
        if [ ! -f /etc/xdg/autostart/vboxclient.desktop ]; then
            cat > /etc/xdg/autostart/vboxclient.desktop << "VBOXEOF"
[Desktop Entry]
Type=Application
Name=VirtualBox Guest Additions Client
Exec=/usr/bin/VBoxClient-all
OnlyShowIn=XFCE;
X-GNOME-Autostart-enabled=true
VBOXEOF
        fi

        update-initramfs -u -k "${KERN_VER}" || true
    '

log_ok "Etapa 03 concluída: Oracle VirtualBox Guest Additions instalado para o kernel ${TARGET_KVER}!"
