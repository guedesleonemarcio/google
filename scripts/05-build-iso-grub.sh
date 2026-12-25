#!/usr/bin/env bash
# =============================================================================
# Etapa 05: Monta a ISO híbrida BIOS + UEFI bootável com GRUB2 contendo:
#   - Modo Texto (padrão)
#   - Instalador Gráfico Calamares direto pelo GRUB
#   - Modo Live Gráfico (XFCE)
#   - Modo Seguro (nomodeset)
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_root

if [ ! -f "${ISO_DIR}/live/filesystem.squashfs" ]; then
    log_err "filesystem.squashfs não encontrado em ${ISO_DIR}/live/. Execute 04-build-squashfs.sh primeiro."
    exit 1
fi

log_info "=== Etapa 05: Gerando ISO híbrida BIOS + UEFI com GRUB2 ==="

mkdir -p "${ISO_DIR}/boot/grub/fonts" "${OUTPUT_DIR}"

# Copia menu GRUB customizado
cp -v "${PROJECT_ROOT}/config/grub/grub.cfg" "${ISO_DIR}/boot/grub/grub.cfg"

# Copia fonte unicode do GRUB para acentuação e gfxterm
for font_path in /usr/share/grub/unicode.pf2 "${CHROOT_DIR}/usr/share/grub/unicode.pf2"; do
    if [ -f "${font_path}" ]; then
        cp -v "${font_path}" "${ISO_DIR}/boot/grub/fonts/unicode.pf2"
        break
    fi
done

rm -f "${ISO_OUTPUT}" "${ISO_OUTPUT}.sha256"

log_info "Executando grub-mkrescue para gerar ${ISO_OUTPUT} (BIOS + UEFI)..."
grub-mkrescue \
    -o "${ISO_OUTPUT}" \
    "${ISO_DIR}" \
    -- \
    -volid "${ISO_VOLID}"

# Gera checksum SHA256 da ISO final
(
    cd "${OUTPUT_DIR}"
    sha256sum "$(basename "${ISO_OUTPUT}")" > "$(basename "${ISO_OUTPUT}").sha256"
)

ISO_SIZE="$(du -sh "${ISO_OUTPUT}" | cut -f1)"
log_ok "========================================================================="
log_ok "ISO gerada com sucesso!"
log_ok "  Arquivo  : ${ISO_OUTPUT}"
log_ok "  Tamanho  : ${ISO_SIZE}"
log_ok "  SHA256   : ${ISO_OUTPUT}.sha256"
log_ok "  Login    : ${DEFAULT_USER} / Senha: ${DEFAULT_PASS}"
log_ok "========================================================================="
