#!/usr/bin/env bash
# =============================================================================
# Funções utilitárias compartilhadas por todos os scripts de build
# =============================================================================

set -euo pipefail

# Resolve PROJECT_ROOT a partir da localização de scripts/common.sh
COMMON_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PROJECT_ROOT="$(cd "${COMMON_DIR}/.." && pwd)"

# Carrega configuração central
if [ ! -f "${PROJECT_ROOT}/config.env" ]; then
    echo "[ERRO] Arquivo config.env não encontrado em ${PROJECT_ROOT}" >&2
    exit 1
fi
# shellcheck source=../config.env
source "${PROJECT_ROOT}/config.env"

# Cores para logs legíveis no terminal
C_RESET='\033[0m'
C_BLUE='\033[1;34m'
C_GREEN='\033[1;32m'
C_YELLOW='\033[1;33m'
C_RED='\033[1;31m'

log_info()  { printf "${C_BLUE}[INFO]${C_RESET}  %s\n" "$*"; }
log_ok()    { printf "${C_GREEN}[OK]${C_RESET}    %s\n" "$*"; }
log_warn()  { printf "${C_YELLOW}[AVISO]${C_RESET} %s\n" "$*" >&2; }
log_err()   { printf "${C_RED}[ERRO]${C_RESET}  %s\n" "$*" >&2; }

require_root() {
    if [ "$(id -u)" -ne 0 ]; then
        log_err "Este script precisa ser executado como root (use: sudo $0)."
        exit 1
    fi
}

mount_chroot() {
    local target="${1:-${CHROOT_DIR}}"
    log_info "Montando sistemas de arquivos virtuais em ${target}..."
    mkdir -p "${target}/dev" "${target}/dev/pts" "${target}/proc" "${target}/sys" "${target}/run"

    mountpoint -q "${target}/dev"     || mount --bind /dev "${target}/dev"
    mountpoint -q "${target}/dev/pts" || mount -t devpts devpts "${target}/dev/pts" -o gid=5,mode=620
    mountpoint -q "${target}/proc"    || mount -t proc proc "${target}/proc"
    mountpoint -q "${target}/sys"     || mount -t sysfs sysfs "${target}/sys"
    mountpoint -q "${target}/run"     || mount --bind /run "${target}/run"

    # Garante resolução DNS dentro do chroot
    cp -L /etc/resolv.conf "${target}/etc/resolv.conf" 2>/dev/null || true
}

umount_chroot() {
    local target="${1:-${CHROOT_DIR}}"
    if [ ! -d "${target}" ]; then
        return 0
    fi
    # Resolve caminho absoluto sem barra final
    local abs_target
    abs_target="$(readlink -f "${target}" 2>/dev/null || echo "${target%/}")"

    log_info "Desmontando sistemas de arquivos virtuais de ${abs_target}..."

    # Desmonta TODOS os pontos de montagem (incluindo submontagens como sys/fs/cgroup, dev/pts, etc.)
    # do caminho mais profundo para o mais raso
    if command -v findmnt >/dev/null 2>&1; then
        local mp
        while IFS= read -r mp; do
            [ -n "${mp}" ] || continue
            umount "${mp}" 2>/dev/null || umount -l "${mp}" 2>/dev/null || true
        done < <(findmnt -rn -o TARGET | awk -v p="${abs_target}/" 'index($0, p) == 1' | sort -r)
    fi

    # Fallback explícito caso algum ponto ainda reste
    for mp in "${abs_target}/dev/pts" "${abs_target}/dev" "${abs_target}/proc" "${abs_target}/sys" "${abs_target}/run"; do
        if mountpoint -q "${mp}" 2>/dev/null; then
            umount -R "${mp}" 2>/dev/null || umount -lf "${mp}" 2>/dev/null || true
        fi
    done
}

chroot_has_mounts() {
    local target="${1:-${CHROOT_DIR}}"
    [ -d "${target}" ] || return 1
    local abs_target
    abs_target="$(readlink -f "${target}" 2>/dev/null || echo "${target%/}")"
    if command -v findmnt >/dev/null 2>&1; then
        findmnt -rn -o TARGET | awk -v p="${abs_target}/" 'index($0, p) == 1 {found=1} END {exit !found}'
        return $?
    fi
    return 1
}
