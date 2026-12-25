#!/usr/bin/env bash
# =============================================================================
# ORCHESTRATOR - Construtor de Sistema Operacional Debian 13 (Trixie)
# Projetado especificamente para rodar dentro de uma VM Oracle VirtualBox
# (otimizado para 8 GB de RAM e 12 núcleos Xeon).
#
# Recursos do Orchestrator:
#  - Detecta automaticamente se está rodando em pasta compartilhada VirtualBox
#    (vboxsf) e faz staging automático em disco Linux local (/var/tmp/...)
#    copiando a ISO final de volta para a pasta compartilhada no término!
#  - Auto-detecta CD do VirtualBox Guest Additions (/dev/cdrom) se inserido.
#  - Checkpoints de progresso (permite --resume exato do ponto de falha).
#  - Logging completo com timestamp em logs/build-YYYYMMDD-HHMMSS.log.
#  - Proteção de RAM/Swap (opção --auto-swap para criar swap temporário).
#  - Modo automático (--auto) ou menu interativo (--menu).
#  - Desmontagem segura automática em caso de erro ou Ctrl+C.
# =============================================================================
set -euo pipefail

ORIG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STAGING_BASE="/var/tmp/debian13-opc-builder"

# Cores
C_RESET='\033[0m'
C_BOLD='\033[1m'
C_CYAN='\033[1;36m'
C_BLUE='\033[1;34m'
C_GREEN='\033[1;32m'
C_YELLOW='\033[1;33m'
C_RED='\033[1;31m'

o_info()  { printf "${C_BLUE}[ORCH][INFO]${C_RESET}  %s\n" "$*"; }
o_ok()    { printf "${C_GREEN}[ORCH][OK]${C_RESET}    %s\n" "$*"; }
o_warn()  { printf "${C_YELLOW}[ORCH][AVISO]${C_RESET} %s\n" "$*" >&2; }
o_err()   { printf "${C_RED}[ORCH][ERRO]${C_RESET}  %s\n" "$*" >&2; }
o_step()  { printf "\n${C_CYAN}${C_BOLD}═══════════════════════════════════════════════════════════════════════${C_RESET}\n${C_CYAN}${C_BOLD}  %s${C_RESET}\n${C_CYAN}${C_BOLD}═══════════════════════════════════════════════════════════════════════${C_RESET}\n" "$*"; }

# Opções padrão
MODE="auto"            # auto | menu | status | check
RESUME=false
DO_CLEAN=false
DO_CLEAN_ALL=false
AUTO_SWAP=false
START_STEP=""
ONLY_STEP=""
COPY_OUTPUT_TO=""
CUSTOM_STAGING=""
OPT_JOBS=""
OPT_RAM_LIMIT=""
OPT_COMP=""
OPT_VBOX_ISO=""

# Variáveis internas de runtime
ACTIVE_DIR="${ORIG_DIR}"
IS_STAGED=false
SWAP_CREATED=""
CURRENT_STAGE=""
LOG_FILE=""

show_help() {
    cat << 'EOF'
DebianOPC 13 (Trixie) - Orchestrator para VM Oracle VirtualBox

Uso:
  sudo bash ./orchestrator.sh [opções]

Modos de execução:
  --auto                    Executa o pipeline completo automaticamente (padrão)
  --menu, --interactive     Abre menu interativo no terminal da VM
  --status                  Mostra o status atual das etapas, recursos da VM e ISO
  --check                   Apenas diagnostica a VM VirtualBox (sem iniciar build)

Controle de etapas:
  --resume                  Retoma automaticamente a partir da última etapa incompleta
  --from <00..05>           Inicia a partir de uma etapa específica
  --only <00..05>           Executa somente uma etapa específica
  --clean                   Limpa chroot/iso/estado antes de iniciar
  --clean-all               Limpa tudo (inclusive cache do VirtualBox GA e output/)

Ajustes de recursos & VirtualBox:
  --jobs <N>                Número de núcleos de CPU (padrão: todos detectados, ex: 12)
  --ram-limit <TAM>         Limite de RAM para mksquashfs (padrão: 3G para VM de 8GB)
  --comp <zstd|xz>          Compressão do squashfs (padrão: zstd)
  --vbox-iso <CAMINHO>      Usa ISO local do VirtualBox Guest Additions (ex: /dev/cdrom)
  --auto-swap               Cria swap temporário de 4GB em disco se swap atual < 2GB
  --workdir <DIR>           Diretório Linux local usado quando rodando de pasta vboxsf
  --copy-output-to <DIR>    Copia a ISO final (.iso e .sha256) para o diretório informado

Exemplos dentro da VM VirtualBox:
  # Rodando direto de uma pasta compartilhada do Windows (/media/sf_debian12):
  sudo bash /media/sf_debian12/orchestrator.sh --auto-swap

  # Retomando após uma queda de internet:
  sudo bash ./orchestrator.sh --resume

  # Abrindo o menu interativo:
  sudo bash ./orchestrator.sh --menu
EOF
}

# Parse de argumentos
ORIG_ARGS=("$@")
while [ $# -gt 0 ]; do
    case "$1" in
        --auto)           MODE="auto" ;;
        --menu|--interactive) MODE="menu" ;;
        --status)         MODE="status" ;;
        --check)          MODE="check" ;;
        --resume)         RESUME=true ;;
        --clean)          DO_CLEAN=true ;;
        --clean-all)      DO_CLEAN_ALL=true ;;
        --auto-swap)      AUTO_SWAP=true ;;
        --from)
            shift; START_STEP="${1:-}"
            [ -n "${START_STEP}" ] || { o_err "Informe 00..05 após --from"; exit 1; }
            ;;
        --only)
            shift; ONLY_STEP="${1:-}"
            [ -n "${ONLY_STEP}" ] || { o_err "Informe 00..05 após --only"; exit 1; }
            ;;
        --jobs)
            shift; OPT_JOBS="${1:-}"
            [ -n "${OPT_JOBS}" ] || { o_err "Informe número de núcleos após --jobs"; exit 1; }
            ;;
        --ram-limit)
            shift; OPT_RAM_LIMIT="${1:-}"
            [ -n "${OPT_RAM_LIMIT}" ] || { o_err "Informe limite (ex: 3G) após --ram-limit"; exit 1; }
            ;;
        --comp)
            shift; OPT_COMP="${1:-}"
            [[ "${OPT_COMP}" =~ ^(zstd|xz)$ ]] || { o_err "--comp deve ser 'zstd' ou 'xz'"; exit 1; }
            ;;
        --vbox-iso)
            shift; OPT_VBOX_ISO="${1:-}"
            [ -n "${OPT_VBOX_ISO}" ] || { o_err "Informe caminho da ISO após --vbox-iso"; exit 1; }
            ;;
        --workdir)
            shift; CUSTOM_STAGING="${1:-}"
            [ -n "${CUSTOM_STAGING}" ] || { o_err "Informe diretório após --workdir"; exit 1; }
            ;;
        --copy-output-to)
            shift; COPY_OUTPUT_TO="${1:-}"
            [ -n "${COPY_OUTPUT_TO}" ] || { o_err "Informe diretório após --copy-output-to"; exit 1; }
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            o_err "Opção desconhecida: $1"
            show_help
            exit 1
            ;;
    esac
    shift
done

if [ -n "${CUSTOM_STAGING}" ]; then
    STAGING_BASE="${CUSTOM_STAGING}"
fi

# -----------------------------------------------------------------------------
# Verificação de sistema Linux e root
# -----------------------------------------------------------------------------
if [ "$(uname -s)" != "Linux" ]; then
    o_err "Este orchestrator deve ser executado dentro de uma VM Linux (Oracle VirtualBox)."
    exit 1
fi

if [ "$(id -u)" -ne 0 ] && [ "${MODE}" != "status" ] && [ "${MODE}" != "check" ]; then
    o_err "Execute como root dentro da VM: sudo bash $0 ${ORIG_ARGS[*]}"
    exit 1
fi

# -----------------------------------------------------------------------------
# Detecção de VirtualBox + Sistema de Arquivos (vboxsf vs ext4/xfs/btrfs)
# -----------------------------------------------------------------------------
detect_fs_type() {
    df -T "$1" 2>/dev/null | awk 'NR==2 {print $2}'
}

detect_virtualbox_env() {
    local virt="desconhecido"
    local product="desconhecido"
    if command -v systemd-detect-virt >/dev/null 2>&1; then
        virt="$(systemd-detect-virt 2>/dev/null || echo none)"
    fi
    if [ -r /sys/class/dmi/id/product_name ]; then
        product="$(cat /sys/class/dmi/id/product_name 2>/dev/null || echo desconhecido)"
    fi

    local cpus ram_mb swap_mb free_gb fs_type
    cpus="$(nproc 2>/dev/null || echo 1)"
    ram_mb="$(awk '/MemTotal/ {printf "%d", $2/1024}' /proc/meminfo)"
    swap_mb="$(awk '/SwapTotal/ {printf "%d", $2/1024}' /proc/meminfo)"
    fs_type="$(detect_fs_type "${ORIG_DIR}")"
    free_gb="$(df -BG --output=avail "${ORIG_DIR}" | tail -n1 | tr -dc '0-9')"

    o_step "Diagnóstico do Ambiente da VM"
    o_info "Virtualização    : ${virt} (DMI: ${product})"
    o_info "Kernel da VM     : $(uname -r) ($(uname -m))"
    o_info "CPUs (Xeon/VM)   : ${cpus} núcleos disponíveis"
    o_info "Memória RAM      : ${ram_mb} MB | Swap: ${swap_mb} MB"
    o_info "Pasta de origem  : ${ORIG_DIR} (FS: ${fs_type}, Livre: ${free_gb} GB)"

    if [[ "${virt}" == "oracle" ]] || [[ "${product}" == *"VirtualBox"* ]]; then
        o_ok "Oracle VirtualBox detectado!"
    else
        o_warn "VirtualBox não detectado via DMI (rodando em: ${virt}/${product}). Prosseguindo normalmente."
    fi

    # Verifica se origem está em pasta compartilhada VirtualBox (vboxsf / cifs / fuse)
    if [[ "${fs_type}" =~ ^(vboxsf|cifs|smb|9p|fuse\.|vfat|ntfs)$ ]]; then
        o_warn "Pasta de origem está em filesystem não-POSIX (${fs_type})!"
        o_info "O debootstrap/chroot requer ext4/xfs/btrfs nativo do Linux."
        o_info "Staging automático será usado em: ${STAGING_BASE}"
        local staging_parent
        staging_parent="$(dirname "${STAGING_BASE}")"
        local staging_free_gb
        staging_free_gb="$(df -BG --output=avail "${staging_parent}" | tail -n1 | tr -dc '0-9')"
        o_info "Espaço livre em ${staging_parent}: ${staging_free_gb} GB"
        if [ "${staging_free_gb}" -lt 20 ]; then
            o_warn "Espaço livre em ${staging_parent} (${staging_free_gb} GB) é menor que 20 GB! Use --workdir em um disco maior."
        fi
    fi

    # Verifica CD de Guest Additions inserido na VM
    if [ -z "${OPT_VBOX_ISO}" ] && [ -b /dev/cdrom ]; then
        if blkid /dev/cdrom 2>/dev/null | grep -qi "VBox_GAs"; then
            o_ok "CD do Oracle VirtualBox Guest Additions detectado automaticamente em /dev/cdrom!"
        fi
    fi
}

# -----------------------------------------------------------------------------
# Staging automático quando rodando a partir de pasta compartilhada vboxsf
# -----------------------------------------------------------------------------
prepare_workspace() {
    local fs_type
    fs_type="$(detect_fs_type "${ORIG_DIR}")"

    if [[ "${fs_type}" =~ ^(vboxsf|cifs|smb|9p|fuse\.|vfat|ntfs)$ ]]; then
        IS_STAGED=true
        ACTIVE_DIR="${STAGING_BASE}"
        if [ -z "${COPY_OUTPUT_TO}" ]; then
            COPY_OUTPUT_TO="${ORIG_DIR}/output"
        fi

        o_info "Sincronizando scripts/configs de ${ORIG_DIR} (${fs_type}) -> ${ACTIVE_DIR} (disco Linux local)..."
        mkdir -p "${ACTIVE_DIR}"

        if command -v rsync >/dev/null 2>&1; then
            rsync -a --delete \
                --exclude 'work/' \
                --exclude 'output/' \
                --exclude 'logs/' \
                --exclude '.git/' \
                "${ORIG_DIR}/" "${ACTIVE_DIR}/"
        else
            cp -a "${ORIG_DIR}/config.env" "${ORIG_DIR}/build.sh" "${ORIG_DIR}/orchestrator.sh" "${ACTIVE_DIR}/"
            rm -rf "${ACTIVE_DIR}/scripts" "${ACTIVE_DIR}/config"
            cp -a "${ORIG_DIR}/scripts" "${ORIG_DIR}/config" "${ACTIVE_DIR}/"
        fi
    else
        IS_STAGED=false
        ACTIVE_DIR="${ORIG_DIR}"
    fi

    # Garante LF e permissão de execução nos scripts do workspace ativo
    find "${ACTIVE_DIR}" -maxdepth 4 -type f \( -name "*.sh" -o -name "*.env" -o -path "*/config/bin/*" \) -exec sed -i 's/\r$//' {} + 2>/dev/null || true
    chmod +x "${ACTIVE_DIR}/build.sh" \
             "${ACTIVE_DIR}/orchestrator.sh" \
             "${ACTIVE_DIR}/scripts/"*.sh \
             "${ACTIVE_DIR}/config/bin/"* \
             "${ACTIVE_DIR}/config/calamares/"*.sh \
             "${ACTIVE_DIR}/config/systemd/"*.sh 2>/dev/null || true

    # Auto-detecta CD VirtualBox Guest Additions se o usuário não especificou --vbox-iso
    if [ -z "${OPT_VBOX_ISO}" ]; then
        if [ -b /dev/cdrom ] && blkid /dev/cdrom 2>/dev/null | grep -qi "VBox_GAs"; then
            OPT_VBOX_ISO="/dev/cdrom"
            o_info "Usando CD de Guest Additions inserido na VM: ${OPT_VBOX_ISO}"
        elif [ -f /usr/share/virtualbox/VBoxGuestAdditions.iso ]; then
            OPT_VBOX_ISO="/usr/share/virtualbox/VBoxGuestAdditions.iso"
            o_info "Usando ISO local de Guest Additions encontrada: ${OPT_VBOX_ISO}"
        fi
    fi

    # Exporta sobrescritas para config.env
    [ -n "${OPT_JOBS}" ]      && export BUILD_JOBS="${OPT_JOBS}"
    [ -n "${OPT_RAM_LIMIT}" ] && export SQUASHFS_MEM_LIMIT="${OPT_RAM_LIMIT}"
    [ -n "${OPT_COMP}" ]      && export SQUASHFS_COMP="${OPT_COMP}"
    [ -n "${OPT_VBOX_ISO}" ]  && export VBOX_GA_LOCAL_ISO="${OPT_VBOX_ISO}"

    export PROJECT_ROOT="${ACTIVE_DIR}"
    # shellcheck source=config.env
    source "${ACTIVE_DIR}/config.env"

    mkdir -p "${ACTIVE_DIR}/logs" "${WORK_DIR}" "${CACHE_DIR}" "${OUTPUT_DIR}"
    STATE_FILE="${WORK_DIR}/orchestrator.state"
}

# -----------------------------------------------------------------------------
# Gerenciamento de Swap temporário para segurança extra nos 8GB RAM da VM
# -----------------------------------------------------------------------------
setup_temp_swap_if_needed() {
    if [ "${AUTO_SWAP}" != true ]; then
        return 0
    fi
    local swap_mb
    swap_mb="$(awk '/SwapTotal/ {printf "%d", $2/1024}' /proc/meminfo)"
    if [ "${swap_mb}" -ge 2048 ]; then
        o_info "Swap atual já é suficiente (${swap_mb} MB). Nenhum swap temporário necessário."
        return 0
    fi

    local swap_path="${WORK_DIR}/orchestrator.swap"
    o_info "Swap atual baixo (${swap_mb} MB). Criando swap temporário de 4 GB em ${swap_path}..."
    fallocate -l 4G "${swap_path}" 2>/dev/null || dd if=/dev/zero of="${swap_path}" bs=1M count=4096 status=progress
    chmod 600 "${swap_path}"
    mkswap "${swap_path}" >/dev/null
    swapon "${swap_path}"
    SWAP_CREATED="${swap_path}"
    o_ok "Swap temporário de 4 GB ativado para proteção da VM de 8 GB RAM."
}

cleanup_orchestrator() {
    local exit_code=$?

    # Desmonta chroot/ISO de forma segura caso interrompido no meio
    if [ -n "${ACTIVE_DIR:-}" ] && [ -f "${ACTIVE_DIR}/scripts/common.sh" ]; then
        # shellcheck source=scripts/common.sh
        source "${ACTIVE_DIR}/scripts/common.sh" 2>/dev/null || true
        umount_chroot "${CHROOT_DIR:-}" 2>/dev/null || true
        if [ -n "${WORK_DIR:-}" ] && mountpoint -q "${WORK_DIR}/vbox-iso-mnt" 2>/dev/null; then
            umount -lf "${WORK_DIR}/vbox-iso-mnt" 2>/dev/null || true
        fi
    fi

    # Desativa swap temporário se foi criado pelo orchestrator
    if [ -n "${SWAP_CREATED}" ] && [ -f "${SWAP_CREATED}" ]; then
        swapoff "${SWAP_CREATED}" 2>/dev/null || true
        rm -f "${SWAP_CREATED}" 2>/dev/null || true
        o_info "Swap temporário removido."
    fi

    if [ "${exit_code}" -ne 0 ] && [ -n "${CURRENT_STAGE}" ]; then
        o_err "Build interrompido na etapa ${CURRENT_STAGE} (código ${exit_code})."
        if [ -n "${LOG_FILE}" ]; then
            o_err "Verifique o log completo em: ${LOG_FILE}"
        fi
        o_info "Para retomar exatamente de onde parou, execute:"
        echo "  sudo bash ${ORIG_DIR}/orchestrator.sh --resume"
    fi
}
trap cleanup_orchestrator EXIT

# -----------------------------------------------------------------------------
# Checkpoints de Estado
# -----------------------------------------------------------------------------
STAGES=(
    "00|Verificar VM host e instalar dependências|scripts/00-check-host.sh"
    "01|Debootstrap Debian 13 (Trixie)|scripts/01-debootstrap.sh"
    "02|Configurar chroot (AMD RX580, Wi-Fi, BR, XFCE, Calamares, opc)|scripts/02-configure-chroot.sh"
    "03|Instalar Oracle VirtualBox Guest Additions|scripts/03-install-vbox-additions.sh"
    "04|Gerar filesystem.squashfs (12 cores / teto RAM)|scripts/04-build-squashfs.sh"
    "05|Gerar ISO híbrida BIOS + UEFI com GRUB2|scripts/05-build-iso-grub.sh"
)

is_stage_done() {
    local code="$1"
    [ -f "${STATE_FILE}" ] && grep -qx "STAGE_${code}=DONE" "${STATE_FILE}" 2>/dev/null
}

mark_stage_done() {
    local code="$1"
    mkdir -p "$(dirname "${STATE_FILE}")"
    touch "${STATE_FILE}"
    sed -i "/^STAGE_${code}=/d" "${STATE_FILE}"
    echo "STAGE_${code}=DONE" >> "${STATE_FILE}"
}

reset_state_from() {
    local from_num="$1"
    [ -f "${STATE_FILE}" ] || return 0
    for item in "${STAGES[@]}"; do
        local code="${item%%|*}"
        if [ "$((10#${code}))" -ge "$((10#${from_num}))" ]; then
            sed -i "/^STAGE_${code}=/d" "${STATE_FILE}"
        fi
    done
}

show_status() {
    local check_dir="${ORIG_DIR}"
    local fs_type
    fs_type="$(detect_fs_type "${ORIG_DIR}")"
    if [[ "${fs_type}" =~ ^(vboxsf|cifs|smb|9p|fuse\.|vfat|ntfs)$ ]] && [ -d "${STAGING_BASE}" ]; then
        check_dir="${STAGING_BASE}"
    fi

    export PROJECT_ROOT="${check_dir}"
    # shellcheck source=config.env
    source "${check_dir}/config.env"
    STATE_FILE="${WORK_DIR}/orchestrator.state"

    detect_virtualbox_env

    o_step "Status das Etapas do Pipeline (${check_dir})"
    for item in "${STAGES[@]}"; do
        IFS='|' read -r code title script_rel <<< "${item}"
        if is_stage_done "${code}"; then
            printf "  ${C_GREEN}[CONCLUÍDA]${C_RESET} Etapa %s - %s\n" "${code}" "${title}"
        else
            printf "  ${C_YELLOW}[PENDENTE]${C_RESET}  Etapa %s - %s\n" "${code}" "${title}"
        fi
    done

    echo ""
    if [ -f "${ISO_OUTPUT}" ]; then
        o_ok "ISO disponível: ${ISO_OUTPUT} ($(du -sh "${ISO_OUTPUT}" | cut -f1))"
    else
        o_info "ISO ainda não gerada (${ISO_OUTPUT})."
    fi
}

# -----------------------------------------------------------------------------
# Execução do Pipeline
# -----------------------------------------------------------------------------
run_pipeline() {
    detect_virtualbox_env
    prepare_workspace

    # Configura log em arquivo + terminal simultaneamente
    LOG_FILE="${ACTIVE_DIR}/logs/build-$(date +%Y%m%d-%H%M%S).log"
    exec > >(tee -a "${LOG_FILE}") 2>&1

    o_step "Iniciando Orchestrator - ${OS_PRETTY_NAME}"
    o_info "Workspace ativo  : ${ACTIVE_DIR} (staged=${IS_STAGED})"
    o_info "Arquivo de log   : ${LOG_FILE}"
    o_info "Configuração     : Debian 13 (${DEBIAN_RELEASE}) | Jobs=${BUILD_JOBS} | SquashFS=${SQUASHFS_COMP} (mem=${SQUASHFS_MEM_LIMIT})"
    o_info "Usuário padrão   : ${DEFAULT_USER} / Senha: ${DEFAULT_PASS}"
    if [ -n "${VBOX_GA_LOCAL_ISO:-}" ]; then
        o_info "VirtualBox GA    : ISO local (${VBOX_GA_LOCAL_ISO})"
    else
        o_info "VirtualBox GA    : Download oficial Oracle (${VBOX_GA_VERSION})"
    fi

    # Limpeza se solicitada
    if [ "${DO_CLEAN_ALL}" = true ]; then
        "${ACTIVE_DIR}/scripts/99-clean.sh" --all
        rm -f "${STATE_FILE}"
    elif [ "${DO_CLEAN}" = true ]; then
        "${ACTIVE_DIR}/scripts/99-clean.sh"
        rm -f "${STATE_FILE}"
    fi

    setup_temp_swap_if_needed

    if [ -n "${START_STEP}" ]; then
        reset_state_from "${START_STEP}"
    fi

    local total_start
    total_start="$(date +%s)"

    for item in "${STAGES[@]}"; do
        IFS='|' read -r code title script_rel <<< "${item}"
        local code_int="$((10#${code}))"

        if [ -n "${ONLY_STEP}" ] && [ "${code_int}" -ne "$((10#${ONLY_STEP}))" ]; then
            continue
        fi

        if [ -n "${START_STEP}" ] && [ "${code_int}" -lt "$((10#${START_STEP}))" ]; then
            o_info "Pulando Etapa ${code} (--from ${START_STEP})."
            continue
        fi

        if [ "${RESUME}" = true ] && is_stage_done "${code}"; then
            o_ok "Pulando Etapa ${code} (já concluída no checkpoint): ${title}"
            continue
        fi

        CURRENT_STAGE="${code}"
        local stage_start
        stage_start="$(date +%s)"

        o_step "Etapa ${code}/05: ${title}"
        "${ACTIVE_DIR}/${script_rel}"

        local stage_end stage_dur
        stage_end="$(date +%s)"
        stage_dur="$((stage_end - stage_start))"
        mark_stage_done "${code}"
        o_ok "Etapa ${code} concluída em $((stage_dur / 60))m $((stage_dur % 60))s."
    done

    CURRENT_STAGE=""

    # Copia ISO final de volta para pasta compartilhada do VirtualBox / destino se aplicável
    if [ -n "${COPY_OUTPUT_TO}" ] && [ -f "${ISO_OUTPUT}" ]; then
        o_step "Copiando ISO final para destino (${COPY_OUTPUT_TO})"
        mkdir -p "${COPY_OUTPUT_TO}"
        cp -fv "${ISO_OUTPUT}" "${COPY_OUTPUT_TO}/"
        if [ -f "${ISO_OUTPUT}.sha256" ]; then
            cp -fv "${ISO_OUTPUT}.sha256" "${COPY_OUTPUT_TO}/"
        fi
        o_ok "ISO copiada com sucesso para ${COPY_OUTPUT_TO}/$(basename "${ISO_OUTPUT}")!"
    fi

    local total_end total_dur
    total_end="$(date +%s)"
    total_dur="$((total_end - total_start))"

    o_step "BUILD ORQUESTRADO CONCLUÍDO COM SUCESSO!"
    o_ok "Tempo total : $((total_dur / 60))m $((total_dur % 60))s"
    if [ -f "${ISO_OUTPUT}" ]; then
        o_ok "ISO local   : ${ISO_OUTPUT} ($(du -sh "${ISO_OUTPUT}" | cut -f1))"
    fi
    if [ -n "${COPY_OUTPUT_TO}" ] && [ -f "${COPY_OUTPUT_TO}/$(basename "${ISO_OUTPUT}")" ]; then
        o_ok "ISO export. : ${COPY_OUTPUT_TO}/$(basename "${ISO_OUTPUT}")"
    fi
    o_ok "Log salvo   : ${LOG_FILE}"
}

# -----------------------------------------------------------------------------
# Menu Interativo para uso direto no terminal da VM VirtualBox
# -----------------------------------------------------------------------------
run_menu() {
    while true; do
        clear 2>/dev/null || true
        printf "${C_CYAN}${C_BOLD}"
        cat << 'EOF'
╔══════════════════════════════════════════════════════════════════════╗
║       DebianOPC 13 (Trixie) - Orchestrator para VirtualBox VM       ║
║   AMD RX 580 8GB | Wi-Fi | Teclado BR | VBox GA | XFCE | Calamares  ║
╚══════════════════════════════════════════════════════════════════════╝
EOF
        printf "${C_RESET}\n"
        echo "  1) Executar build COMPLETO do zero (Etapas 00 -> 05)"
        echo "  2) Retomar build a partir da última etapa incompleta (--resume)"
        echo "  3) Executar build completo com Swap temporário 4GB (--auto-swap)"
        echo "  4) Executar apenas uma etapa específica (00..05)"
        echo "  5) Mostrar status das etapas e diagnóstico da VM"
        echo "  6) Limpar chroot e ISO temporária (mantém cache VirtualBox GA)"
        echo "  7) Limpar TUDO (work/, cache/ e output/)"
        echo "  0) Sair"
        echo ""
        read -rp "Escolha uma opção [0-7]: " opt

        case "${opt}" in
            1)
                DO_CLEAN=false; RESUME=false; START_STEP="00"; ONLY_STEP=""
                ( run_pipeline ) || o_warn "Build finalizado com erro. Verifique o log acima."
                read -rp "Pressione ENTER para voltar ao menu..." _
                ;;
            2)
                DO_CLEAN=false; RESUME=true; START_STEP=""; ONLY_STEP=""
                ( run_pipeline ) || o_warn "Build finalizado com erro. Verifique o log acima."
                read -rp "Pressione ENTER para voltar ao menu..." _
                ;;
            3)
                DO_CLEAN=false; RESUME=false; AUTO_SWAP=true; START_STEP="00"; ONLY_STEP=""
                ( run_pipeline ) || o_warn "Build finalizado com erro. Verifique o log acima."
                read -rp "Pressione ENTER para voltar ao menu..." _
                ;;
            4)
                read -rp "Informe o número da etapa (00, 01, 02, 03, 04 ou 05): " step_choice
                if [[ "${step_choice}" =~ ^0[0-5]$ ]]; then
                    ONLY_STEP="${step_choice}"; RESUME=false; START_STEP=""
                    ( run_pipeline ) || o_warn "Etapa ${step_choice} finalizada com erro."
                else
                    o_err "Etapa inválida: ${step_choice}"
                fi
                read -rp "Pressione ENTER para voltar ao menu..." _
                ;;
            5)
                show_status
                read -rp "Pressione ENTER para voltar ao menu..." _
                ;;
            6)
                prepare_workspace
                "${ACTIVE_DIR}/scripts/99-clean.sh"
                rm -f "${STATE_FILE}"
                read -rp "Pressione ENTER para voltar ao menu..." _
                ;;
            7)
                prepare_workspace
                "${ACTIVE_DIR}/scripts/99-clean.sh" --all
                rm -f "${STATE_FILE}"
                read -rp "Pressione ENTER para voltar ao menu..." _
                ;;
            0)
                o_info "Encerrando orchestrator."
                exit 0
                ;;
            *)
                o_warn "Opção inválida."
                sleep 1
                ;;
        esac
    done
}

# -----------------------------------------------------------------------------
# Ponto de entrada
# -----------------------------------------------------------------------------
case "${MODE}" in
    check)
        detect_virtualbox_env
        ;;
    status)
        show_status
        ;;
    menu)
        run_menu
        ;;
    auto)
        run_pipeline
        ;;
esac
