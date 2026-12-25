#!/usr/bin/env bash
# =============================================================================
# Orquestrador Principal - Build completo do Sistema Operacional Debian 13
# Uso:
#   sudo ./build.sh                -> executa todas as etapas (00 a 05)
#   sudo ./build.sh --from 03      -> retoma a partir da etapa 03
#   sudo ./build.sh --clean        -> limpa work/ antes de construir do zero
#   sudo ./build.sh --help         -> mostra ajuda
# =============================================================================
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/common.sh
source "${PROJECT_ROOT}/scripts/common.sh"

START_STEP=0
DO_CLEAN=false

show_help() {
    cat << 'EOF'
Uso: sudo ./build.sh [opções]

Opções:
  --from <NN>   Retoma o build a partir da etapa especificada:
                  00 = Verificar host e instalar ferramentas de build
                  01 = Debootstrap Debian 13 (trixie)
                  02 = Configurar chroot (AMD RX 580, Wi-Fi, BR ABNT2, XFCE, Calamares, opc)
                  03 = Instalar Oracle VirtualBox Guest Additions
                  04 = Gerar filesystem.squashfs (12 cores / limite 3GB RAM)
                  05 = Gerar ISO híbrida BIOS + UEFI com GRUB2
  --clean       Executa limpeza (99-clean.sh) antes de iniciar o build
  -h, --help    Mostra esta ajuda
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --from)
            shift
            if [ $# -eq 0 ]; then
                log_err "Informe o número da etapa após --from (00..05)."
                exit 1
            fi
            START_STEP="$((10#$1))"
            ;;
        --clean)
            DO_CLEAN=true
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            log_err "Opção desconhecida: $1"
            show_help
            exit 1
            ;;
    esac
    shift
done

require_root

# Garante permissão de execução nos scripts (útil ao copiar do Windows para a VM Linux)
chmod +x "${PROJECT_ROOT}/build.sh" \
         "${PROJECT_ROOT}/scripts/"*.sh \
         "${PROJECT_ROOT}/config/bin/"* \
         "${PROJECT_ROOT}/config/calamares/"*.sh \
         "${PROJECT_ROOT}/config/systemd/"*.sh

if [ "${DO_CLEAN}" = true ]; then
    "${PROJECT_ROOT}/scripts/99-clean.sh"
fi

START_TS="$(date +%s)"

STEPS=(
    "00:${PROJECT_ROOT}/scripts/00-check-host.sh"
    "01:${PROJECT_ROOT}/scripts/01-debootstrap.sh"
    "02:${PROJECT_ROOT}/scripts/02-configure-chroot.sh"
    "03:${PROJECT_ROOT}/scripts/03-install-vbox-additions.sh"
    "04:${PROJECT_ROOT}/scripts/04-build-squashfs.sh"
    "05:${PROJECT_ROOT}/scripts/05-build-iso-grub.sh"
)

log_info "========================================================================="
log_info " Iniciando Build do ${OS_PRETTY_NAME}"
log_info " Base: Debian 13 (${DEBIAN_RELEASE} / ${DEBIAN_ARCH}) | CPUs: ${BUILD_JOBS} | RAM SquashFS: ${SQUASHFS_MEM_LIMIT}"
log_info "========================================================================="

for entry in "${STEPS[@]}"; do
    step_num="${entry%%:*}"
    step_script="${entry#*:}"
    if [ "$((10#${step_num}))" -ge "${START_STEP}" ]; then
        "${step_script}"
    else
        log_info "Pulando etapa ${step_num} (--from ${START_STEP})."
    fi
done

END_TS="$(date +%s)"
ELAPSED="$((END_TS - START_TS))"
MINS="$((ELAPSED / 60))"
SECS="$((ELAPSED % 60))"

log_ok "Build finalizado em ${MINS}m ${SECS}s!"
log_ok "ISO pronta em: ${ISO_OUTPUT}"
