#!/usr/bin/env bash
# =============================================================================
# Limpeza segura do diretório de trabalho (desmonta chroot antes de remover)
# Uso:
#   sudo ./scripts/99-clean.sh         -> limpa chroot e iso (mantém cache VBox e output)
#   sudo ./scripts/99-clean.sh --all   -> limpa tudo (incluindo cache e output)
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_root

log_info "=== Limpeza segura do ambiente de build ==="

# Desmonta eventuais montagens residuais do chroot e da ISO do VirtualBox
umount_chroot "${CHROOT_DIR}"

if mountpoint -q "${WORK_DIR}/vbox-iso-mnt" 2>/dev/null; then
    umount -lf "${WORK_DIR}/vbox-iso-mnt" 2>/dev/null || true
fi

# Trava de segurança: NUNCA executa rm -rf se ainda houver qualquer sistema de arquivos montado no chroot!
if chroot_has_mounts "${CHROOT_DIR}"; then
    log_err "ABORTADO POR SEGURANÇA: ainda existem sistemas de arquivos montados dentro de ${CHROOT_DIR}:"
    findmnt -rn -o TARGET | grep "^$(readlink -f "${CHROOT_DIR}")/" || true
    log_err "Desmonte manualmente com 'sudo umount -R ${CHROOT_DIR}/sys ${CHROOT_DIR}/proc ${CHROOT_DIR}/dev ${CHROOT_DIR}/run' ou reinicie a VM antes de remover."
    exit 1
fi

rm -rf "${CHROOT_DIR}" "${ISO_DIR}" "${WORK_DIR}/vbox-iso-mnt"
log_ok "Diretórios temporários (chroot e iso) removidos com segurança."

if [ "${1:-}" = "--all" ]; then
    rm -rf "${WORK_DIR}" "${OUTPUT_DIR}"
    log_ok "Cache (${CACHE_DIR}) e saída (${OUTPUT_DIR}) também removidos."
else
    log_info "Cache em ${CACHE_DIR} e ISOs em ${OUTPUT_DIR} preservados (use --all para remover tudo)."
fi
