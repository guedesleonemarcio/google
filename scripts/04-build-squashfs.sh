#!/usr/bin/env bash
# =============================================================================
# Etapa 04: Limpa arquivos temporários do chroot e compacta o sistema raiz em
# live/filesystem.squashfs usando os 12 núcleos do Xeon com teto seguro de RAM
# (3GB de 8GB) para evitar OOM na VM VirtualBox.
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

log_info "=== Etapa 04: Limpando chroot e gerando filesystem.squashfs ==="

# Garante que nada esteja montado antes de compactar o chroot
umount_chroot "${CHROOT_DIR}"

log_info "Limpando caches temporários do chroot (preservando /opt/grub-debs para Calamares)..."
chroot "${CHROOT_DIR}" /usr/bin/env -i PATH="/usr/sbin:/usr/bin:/sbin:/bin" bash -c '
    apt-get autoremove -y >/dev/null 2>&1 || true
    apt-get clean
    rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/* /var/log/*.log /var/log/apt/* /root/.bash_history
    truncate -s 0 /etc/machine-id 2>/dev/null || true
    rm -f /var/lib/dbus/machine-id
'

# Prepara estrutura da ISO
rm -rf "${ISO_DIR}"
mkdir -p "${ISO_DIR}/live" "${ISO_DIR}/boot/grub/fonts"

# Copia kernel e initrd mais recentes do chroot para /live/ na ISO
LATEST_VMLINUZ="$(find "${CHROOT_DIR}/boot" -maxdepth 1 -name 'vmlinuz-*' | sort -V | tail -n1)"
LATEST_INITRD="$(find "${CHROOT_DIR}/boot" -maxdepth 1 -name 'initrd.img-*' | sort -V | tail -n1)"

if [ -z "${LATEST_VMLINUZ}" ] || [ -z "${LATEST_INITRD}" ]; then
    log_err "Kernel (vmlinuz) ou initrd não encontrados em ${CHROOT_DIR}/boot!"
    exit 1
fi

log_info "Copiando kernel ($(basename "${LATEST_VMLINUZ}")) e initrd ($(basename "${LATEST_INITRD}")) para a ISO..."
cp -v "${LATEST_VMLINUZ}" "${ISO_DIR}/live/vmlinuz"
cp -v "${LATEST_INITRD}" "${ISO_DIR}/live/initrd.img"

# Gera imagem squashfs otimizada para 12 núcleos Xeon e 8GB RAM
# IMPORTANTE: Mantém /boot (vmlinuz e initrd.img) e os diretórios de ponto de
# montagem (/proc, /sys, /dev, /run) vazios para que o Calamares (unpackfs)
# instale o sistema completo e bootável no disco alvo!
SQUASHFS_OPTS=(
    -processors "${BUILD_JOBS}"
    -mem "${SQUASHFS_MEM_LIMIT}"
    -b 1M
    -noappend
)

if [ "${SQUASHFS_COMP}" = "zstd" ]; then
    SQUASHFS_OPTS+=(-comp zstd -Xcompression-level 15)
else
    SQUASHFS_OPTS+=(-comp xz -Xbcj x86)
fi

# -e deve ficar POR ÚLTIMO porque no mksquashfs ele consome todos os argumentos seguintes
SQUASHFS_OPTS+=(
    -wildcards
    -e "tmp/*" "var/tmp/*" "proc/*" "sys/*" "run/*"
)

log_info "Compactando rootfs em filesystem.squashfs (comp=${SQUASHFS_COMP}, jobs=${BUILD_JOBS}, mem=${SQUASHFS_MEM_LIMIT})..."
mksquashfs "${CHROOT_DIR}" "${ISO_DIR}/live/filesystem.squashfs" "${SQUASHFS_OPTS[@]}"

# Gera arquivo filesystem.size (usado pelo Calamares para calcular espaço necessário em disco)
du -sx --block-size=1 "${CHROOT_DIR}" | cut -f1 > "${ISO_DIR}/live/filesystem.size"

SQUASH_HR="$(du -sh "${ISO_DIR}/live/filesystem.squashfs" | cut -f1)"
log_ok "Etapa 04 concluída: filesystem.squashfs gerado com sucesso (${SQUASH_HR})."
