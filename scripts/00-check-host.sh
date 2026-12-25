#!/usr/bin/env bash
# =============================================================================
# Etapa 00: Verifica recursos da VM host (8GB RAM / 12 cores / espaço em disco)
# e instala as dependências necessárias para gerar a ISO do Debian 13 (Trixie).
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_root

log_info "=== Etapa 00: Verificando ambiente da VM host ==="

# Detecta CPUs e RAM disponíveis na VM VirtualBox
HOST_CPUS="$(nproc 2>/dev/null || echo 1)"
HOST_RAM_MB="$(awk '/MemTotal/ {printf "%d", $2/1024}' /proc/meminfo 2>/dev/null || echo 0)"
FREE_DISK_GB="$(df -BG --output=avail "${PROJECT_ROOT}" | tail -n1 | tr -dc '0-9')"

log_info "Hardware detectado na VM host:"
log_info "  - CPUs disponíveis : ${HOST_CPUS} núcleos (usando BUILD_JOBS=${BUILD_JOBS})"
log_info "  - RAM total        : ${HOST_RAM_MB} MB (limite squashfs=${SQUASHFS_MEM_LIMIT})"
log_info "  - Espaço livre     : ${FREE_DISK_GB} GB em ${PROJECT_ROOT}"

if [ "${HOST_RAM_MB}" -lt 3500 ]; then
    log_warn "RAM abaixo de 4GB detectada (${HOST_RAM_MB} MB). Considere reduzir SQUASHFS_MEM_LIMIT em config.env."
fi

if [ "${FREE_DISK_GB}" -lt 18 ]; then
    log_err "Espaço em disco insuficiente (${FREE_DISK_GB} GB). São recomendados pelo menos 20 GB livres."
    exit 1
fi

# Verifica se estamos em um sistema baseado em Debian/Ubuntu com apt-get
if ! command -v apt-get >/dev/null 2>&1; then
    log_err "Este script de preparação espera uma VM host Debian/Ubuntu (apt-get não encontrado)."
    exit 1
fi

log_info "Instalando ferramentas de build necessárias na VM host..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq

HOST_PACKAGES=(
    debootstrap
    squashfs-tools
    xorriso
    grub-common
    grub-pc-bin
    grub-efi-amd64-bin
    mtools
    dosfstools
    curl
    wget
    ca-certificates
    zstd
    xz-utils
    rsync
    bzip2
    tar
)

apt-get install -y "${HOST_PACKAGES[@]}"

# Garante que o debootstrap da VM host conheça a suíte Debian 13 (trixie)
if [ ! -f "/usr/share/debootstrap/scripts/${DEBIAN_RELEASE}" ]; then
    log_warn "Script do debootstrap para '${DEBIAN_RELEASE}' não encontrado no host (host Debian/Ubuntu mais antigo)."
    if [ -f "/usr/share/debootstrap/scripts/sid" ]; then
        log_info "Criando link simbólico /usr/share/debootstrap/scripts/${DEBIAN_RELEASE} -> sid..."
        ln -sf sid "/usr/share/debootstrap/scripts/${DEBIAN_RELEASE}"
    else
        log_err "Não foi possível localizar o script base do debootstrap para criar ${DEBIAN_RELEASE}."
        exit 1
    fi
fi

mkdir -p "${WORK_DIR}" "${CACHE_DIR}" "${OUTPUT_DIR}"

log_ok "Ambiente da VM host validado e pronto para o build do Debian 13 (${DEBIAN_RELEASE})!"
