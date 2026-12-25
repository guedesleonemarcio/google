#!/usr/bin/env bash
# =============================================================================
# Executado SOMENTE quando rodando dentro do Oracle VirtualBox
# (ConditionVirtualization=oracle). Garante que os módulos do kernel
# (vboxguest, vboxsf, vboxvideo) estejam carregados e recompila via rcvboxadd
# caso o kernel tenha sido atualizado.
# =============================================================================
set -u

KVER="$(uname -r)"
echo "[vbox-ga-check] Ambiente Oracle VirtualBox detectado (kernel ${KVER})."

# Tenta carregar módulos já compilados ou mainline do kernel Debian 13
modprobe vboxguest 2>/dev/null || true
modprobe vboxsf 2>/dev/null || true
modprobe vboxvideo 2>/dev/null || true

# Se o módulo vboxguest ainda não estiver carregado e o rcvboxadd existir, compila para o kernel atual
if ! lsmod | grep -q '^vboxguest'; then
    if [ -x /sbin/rcvboxadd ]; then
        echo "[vbox-ga-check] Módulo vboxguest não carregado. Executando /sbin/rcvboxadd quicksetup ${KVER}..."
        /sbin/rcvboxadd quicksetup "${KVER}" || /sbin/rcvboxadd setup || true
        modprobe vboxguest 2>/dev/null || true
        modprobe vboxsf 2>/dev/null || true
    fi
fi

# Garante que o VBoxService esteja rodando (sincronização de relógio, shared folders, etc.)
if systemctl list-unit-files vboxadd-service.service >/dev/null 2>&1; then
    systemctl start vboxadd-service.service 2>/dev/null || true
fi

exit 0
