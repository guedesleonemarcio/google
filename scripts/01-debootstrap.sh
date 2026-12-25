#!/usr/bin/env bash
# =============================================================================
# Etapa 01: Cria o sistema raiz (rootfs) Debian 13 (Trixie) do zero usando
# debootstrap com os componentes main, contrib, non-free e non-free-firmware.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_root

log_info "=== Etapa 01: Debootstrap Debian 13 (${DEBIAN_RELEASE} / ${DEBIAN_ARCH}) ==="

if [ -d "${CHROOT_DIR}" ] && [ -f "${CHROOT_DIR}/etc/debian_version" ]; then
    log_warn "Diretório chroot já existe em ${CHROOT_DIR}."
    log_warn "Se quiser recriar do zero, execute ./scripts/99-clean.sh antes."
    log_info "Prosseguindo reutilizando o rootfs existente..."
else
    rm -rf "${CHROOT_DIR}"
    mkdir -p "${CHROOT_DIR}"

    log_info "Baixando e instalando base mínima do Debian 13 (${DEBIAN_RELEASE}) a partir de ${DEBIAN_MIRROR}..."
    debootstrap \
        --arch="${DEBIAN_ARCH}" \
        --variant=minbase \
        --components="main,contrib,non-free,non-free-firmware" \
        --include="systemd,systemd-sysv,locales,sudo,apt-transport-https,ca-certificates,gnupg" \
        "${DEBIAN_RELEASE}" \
        "${CHROOT_DIR}" \
        "${DEBIAN_MIRROR}"
fi

log_info "Configurando repositórios APT (Debian 13 Trixie + non-free-firmware)..."
cat > "${CHROOT_DIR}/etc/apt/sources.list" << EOF
# Repositórios oficiais Debian 13 (${DEBIAN_RELEASE}) com suporte a firmwares proprietários (AMD RX 580 e Wi-Fi)
deb ${DEBIAN_MIRROR} ${DEBIAN_RELEASE} main contrib non-free non-free-firmware
deb ${DEBIAN_MIRROR} ${DEBIAN_RELEASE}-updates main contrib non-free non-free-firmware
deb ${DEBIAN_SECURITY_MIRROR} ${DEBIAN_RELEASE}-security main contrib non-free non-free-firmware
EOF

log_info "Configurando hostname (${HOSTNAME}) e /etc/hosts..."
echo "${HOSTNAME}" > "${CHROOT_DIR}/etc/hostname"
cat > "${CHROOT_DIR}/etc/hosts" << EOF
127.0.0.1   localhost
127.0.1.1   ${HOSTNAME}

::1         localhost ip6-localhost ip6-loopback
ff02::1     ip6-allnodes
ff02::2     ip6-allrouters
EOF

log_ok "Etapa 01 concluída: sistema base Debian 13 (${DEBIAN_RELEASE}) pronto em ${CHROOT_DIR}."
