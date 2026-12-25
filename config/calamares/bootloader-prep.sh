#!/usr/bin/env bash
# =============================================================================
# Prepara o pacote GRUB correto (UEFI ou BIOS) no sistema alvo antes do
# módulo bootloader do Calamares. Funciona tanto OFFLINE (/opt/grub-debs)
# quanto ONLINE (apt-get).
# =============================================================================
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

GRUB_CACHE_DIR="/opt/grub-debs"

install_grub_pkg() {
    local pkg="$1"
    echo "[bootloader-prep] Garantindo pacote GRUB: ${pkg}"
    if dpkg -s "${pkg}" >/dev/null 2>&1; then
        echo "[bootloader-prep] ${pkg} já está instalado."
        return 0
    fi

    if [ -d "${GRUB_CACHE_DIR}" ] && ls "${GRUB_CACHE_DIR}"/*.deb >/dev/null 2>&1; then
        echo "[bootloader-prep] Tentando instalação offline via ${GRUB_CACHE_DIR}..."
        if dpkg -i "${GRUB_CACHE_DIR}/${pkg}"*.deb 2>/dev/null || apt-get install -y --no-download -o Dir::Cache::archives="${GRUB_CACHE_DIR}" "${pkg}"; then
            dpkg --configure -a || true
            return 0
        fi
    fi

    echo "[bootloader-prep] Instalando ${pkg} via APT online..."
    apt-get update -qq || true
    apt-get install -y "${pkg}"
}

if [ -d /sys/firmware/efi ]; then
    echo "[bootloader-prep] Firmware UEFI detectado."
    install_grub_pkg "grub-efi-amd64"
else
    echo "[bootloader-prep] Firmware BIOS Legacy detectado."
    install_grub_pkg "grub-pc"
fi
