#!/usr/bin/env bash
# =============================================================================
# Etapa 02: Copia configurações para o chroot, monta pseudo-filesystems e
# executa o script de instalação/configuração interna (02b-chroot-inner.sh).
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_root

if [ ! -f "${CHROOT_DIR}/etc/debian_version" ]; then
    log_err "Chroot não encontrado em ${CHROOT_DIR}. Execute 01-debootstrap.sh primeiro."
    exit 1
fi

log_info "=== Etapa 02: Preparando e configurando o sistema dentro do chroot ==="

trap 'umount_chroot "${CHROOT_DIR}"' EXIT

# Copia arquivos de configuração customizados para dentro do chroot
log_info "Copiando arquivos de configuração (X11, Calamares, systemd, utilitários CLI)..."

mkdir -p \
    "${CHROOT_DIR}/etc/X11/xorg.conf.d" \
    "${CHROOT_DIR}/etc/modprobe.d" \
    "${CHROOT_DIR}/etc/lightdm/lightdm.conf.d" \
    "${CHROOT_DIR}/usr/share/xsessions" \
    "${CHROOT_DIR}/etc/calamares/modules" \
    "${CHROOT_DIR}/etc/systemd/system" \
    "${CHROOT_DIR}/usr/local/bin" \
    "${CHROOT_DIR}/usr/local/sbin" \
    "${CHROOT_DIR}/tmp/build-config"

cp -v "${PROJECT_ROOT}/config/x11/"*.conf "${CHROOT_DIR}/etc/X11/xorg.conf.d/"
cp -v "${PROJECT_ROOT}/config/modprobe/"*.conf "${CHROOT_DIR}/etc/modprobe.d/"
cp -v "${PROJECT_ROOT}/config/lightdm/10-require-login.conf" "${CHROOT_DIR}/etc/lightdm/lightdm.conf.d/"
cp -v "${PROJECT_ROOT}/config/lightdm/calamares-installer.desktop" "${CHROOT_DIR}/usr/share/xsessions/"
cp -v "${PROJECT_ROOT}/config/bin/"* "${CHROOT_DIR}/usr/local/bin/"
chmod 755 "${CHROOT_DIR}/usr/local/bin/"*

# Cria alias amigável iniciar-xfce -> gui
ln -sf /usr/local/bin/gui "${CHROOT_DIR}/usr/local/bin/iniciar-xfce"

# Copia serviços e scripts systemd
cp -v "${PROJECT_ROOT}/config/systemd/os-boot-mode.service" "${CHROOT_DIR}/etc/systemd/system/"
cp -v "${PROJECT_ROOT}/config/systemd/vbox-ga-check.service" "${CHROOT_DIR}/etc/systemd/system/"
cp -v "${PROJECT_ROOT}/config/systemd/os-boot-mode.sh" "${CHROOT_DIR}/usr/local/sbin/"
cp -v "${PROJECT_ROOT}/config/systemd/vbox-ga-check.sh" "${CHROOT_DIR}/usr/local/sbin/"
chmod 755 "${CHROOT_DIR}/usr/local/sbin/os-boot-mode.sh" "${CHROOT_DIR}/usr/local/sbin/vbox-ga-check.sh"

# Copia arquivos do Calamares para staging (serão aplicados APÓS instalar calamares-settings-debian)
cp -rv "${PROJECT_ROOT}/config/calamares/"* "${CHROOT_DIR}/tmp/build-config/"

# Copia config.env e o script interno do chroot
cp -v "${PROJECT_ROOT}/config.env" "${CHROOT_DIR}/tmp/build-config/config.env"
cp -v "${SCRIPT_DIR}/02b-chroot-inner.sh" "${CHROOT_DIR}/tmp/02b-chroot-inner.sh"
chmod 755 "${CHROOT_DIR}/tmp/02b-chroot-inner.sh"

# Monta /dev, /dev/pts, /proc, /sys, /run
mount_chroot "${CHROOT_DIR}"

# Evita que daemons tentem iniciar durante o apt-get dentro do chroot
cat > "${CHROOT_DIR}/usr/sbin/policy-rc.d" << 'EOF'
#!/bin/sh
exit 101
EOF
chmod 755 "${CHROOT_DIR}/usr/sbin/policy-rc.d"

# Executa o script interno no chroot
log_info "Executando 02b-chroot-inner.sh dentro do chroot (usando ${BUILD_JOBS} núcleos)..."
chroot "${CHROOT_DIR}" /usr/bin/env -i \
    HOME=/root \
    TERM="${TERM:-xterm}" \
    PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
    DEBIAN_FRONTEND=noninteractive \
    PROJECT_ROOT="/" \
    BUILD_JOBS="${BUILD_JOBS}" \
    /tmp/02b-chroot-inner.sh

# Remove policy-rc.d e arquivos temporários de staging
rm -f "${CHROOT_DIR}/usr/sbin/policy-rc.d" "${CHROOT_DIR}/tmp/02b-chroot-inner.sh"
rm -rf "${CHROOT_DIR}/tmp/build-config"

log_ok "Etapa 02 concluída: pacotes, drivers AMD RX 580, Wi-Fi, teclado BR, XFCE, Calamares e usuário ${DEFAULT_USER} configurados!"
