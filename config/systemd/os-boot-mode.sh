#!/usr/bin/env bash
# =============================================================================
# Decide o comportamento do Live ISO conforme parâmetro passado pelo GRUB,
# garantindo TELA DE LOGIN E SENHA em todas as etapas (nunca autologin):
#   - boot-installer : inicia LightDM (login/senha) -> sessão Calamares
#   - boot-xfce      : inicia LightDM (login/senha) -> sessão XFCE
#   - (padrão)       : entrega o TTY1 em Modo Texto (login/senha no console)
# =============================================================================
set -u

# Remove qualquer resquício de autologin no TTY1 ou sessão temporária anterior
rm -f /etc/systemd/system/getty@tty1.service.d/live-config_autologin.conf \
      /etc/systemd/system/getty@tty1.service.d/autologin.conf \
      /etc/lightdm/lightdm.conf.d/90-installer-session.conf 2>/dev/null || true

CMDLINE="$(cat /proc/cmdline 2>/dev/null || true)"

case " ${CMDLINE} " in
    *" boot-installer "*)
        echo "=================================================================="
        echo "  Iniciando Tela de Login Grafica -> Instalador Calamares..."
        echo "=================================================================="
        mkdir -p /etc/lightdm/lightdm.conf.d
        cat > /etc/lightdm/lightdm.conf.d/90-installer-session.conf << 'EOF'
[Seat:*]
autologin-user=
autologin-user-timeout=0
allow-guest=false
user-session=calamares-installer
EOF
        systemctl start --no-block lightdm.service || true
        ;;
    *" boot-xfce "*)
        echo "Iniciando Tela de Login Grafica (LightDM -> XFCE)..."
        systemctl start --no-block lightdm.service || true
        ;;
    *)
        # Modo texto padrão: sai imediatamente para o getty@tty1 exigir login e senha
        exit 0
        ;;
esac
