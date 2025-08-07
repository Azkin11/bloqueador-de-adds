#!/bin/bash

#==============================================================================
# Script de Instalación Automática de AdGuard Home
#==============================================================================
# 
# DESCRIPCIÓN:
# Este script automatiza la instalación completa de AdGuard Home en sistemas
# Linux (Debian/Ubuntu o CentOS/RHEL), configurándolo como servidor DNS con
# bloqueo de anuncios para toda la red local.
#
# REQUISITOS:
# - Sistema Linux (Debian/Ubuntu o CentOS/RHEL)
# - Permisos de root o sudo
# - Conexión a Internet
#
# USO:
# sudo bash adguard_installer.sh
#
# FUNCIONALIDADES:
# ✓ Detección automática del sistema operativo
# ✓ Instalación de dependencias
# ✓ Descarga de la última versión de AdGuard Home
# ✓ Configuración del servicio systemd
# ✓ Configuración DNS optimizada
# ✓ Interfaz web protegida con credenciales
# ✓ Reglas de firewall para redirección DNS
# ✓ Verificación del estado del servicio
#
# AUTOR: Asistente IA Claude
# VERSIÓN: 1.0
#==============================================================================

set -euo pipefail

# Colores para mensajes
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # Sin color

# Variables globales
ADGUARD_DIR="/opt/adguardhome"
ADGUARD_USER="adguard"
CONFIG_FILE="$ADGUARD_DIR/AdGuardHome.yaml"
SERVICE_FILE="/etc/systemd/system/adguardhome.service"
WEB_PORT=3000
DNS_PORT=53
ADMIN_USER="admin"
ADMIN_PASS=""

#==============================================================================
# FUNCIONES AUXILIARES
#==============================================================================

print_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[ÉXITO]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[ADVERTENCIA]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_separator() {
    echo "=================================================================="
}

check_root() {
    if [[ $EUID -ne 0 ]]; then
        print_error "Este script debe ejecutarse como root o con sudo"
        print_info "Uso: sudo bash $0"
        exit 1
    fi
}

detect_os() {
    if [[ -f /etc/os-release ]]; then
        source /etc/os-release
        OS=$ID
        OS_VERSION=$VERSION_ID
    else
        print_error "No se pudo detectar el sistema operativo"
        exit 1
    fi

    case $OS in
        ubuntu|debian)
            PKG_MANAGER="apt"
            PKG_UPDATE="apt update"
            PKG_INSTALL="apt install -y"
            ;;
        centos|rhel|fedora)
            PKG_MANAGER="yum"
            PKG_UPDATE="yum update -y"
            PKG_INSTALL="yum install -y"
            if command -v dnf >/dev/null 2>&1; then
                PKG_MANAGER="dnf"
                PKG_UPDATE="dnf update -y"
                PKG_INSTALL="dnf install -y"
            fi
            ;;
        *)
            print_error "Sistema operativo no soportado: $OS"
            print_info "Solo se soportan: Ubuntu, Debian, CentOS, RHEL, Fedora"
            exit 1
            ;;
    esac
}

generate_password() {
    ADMIN_PASS=$(openssl rand -base64 12 | tr -d "=+/" | cut -c1-12)
}

install_dependencies() {
    print_info "Instalando dependencias del sistema..."
    
    $PKG_UPDATE

    case $PKG_MANAGER in
        apt)
            $PKG_INSTALL curl wget tar gzip systemd openssl iptables
            ;;
        yum|dnf)
            $PKG_INSTALL curl wget tar gzip systemd openssl iptables
            ;;
    esac

    print_success "Dependencias instaladas correctamente"
}

create_user() {
    print_info "Creando usuario del sistema para AdGuard Home..."
    
    if ! id "$ADGUARD_USER" &>/dev/null; then
        useradd --system --no-create-home --shell /bin/false "$ADGUARD_USER"
        print_success "Usuario $ADGUARD_USER creado"
    else
        print_info "Usuario $ADGUARD_USER ya existe"
    fi
}

download_adguard() {
    print_info "Descargando la última versión de AdGuard Home..."
    
    # Detectar arquitectura
    ARCH=$(uname -m)
    case $ARCH in
        x86_64) ARCH="amd64" ;;
        aarch64) ARCH="arm64" ;;
        armv7l) ARCH="armv7" ;;
        *) 
            print_error "Arquitectura no soportada: $ARCH"
            exit 1
            ;;
    esac

    # Obtener la última versión
    LATEST_VERSION=$(curl -s https://api.github.com/repos/AdguardTeam/AdGuardHome/releases/latest | grep '"tag_name":' | cut -d '"' -f 4)
    
    if [[ -z "$LATEST_VERSION" ]]; then
        print_error "No se pudo obtener la última versión de AdGuard Home"
        exit 1
    fi

    DOWNLOAD_URL="https://github.com/AdguardTeam/AdGuardHome/releases/download/${LATEST_VERSION}/AdGuardHome_linux_${ARCH}.tar.gz"
    
    print_info "Descargando AdGuard Home $LATEST_VERSION para $ARCH..."
    
    cd /tmp
    wget -O adguardhome.tar.gz "$DOWNLOAD_URL"
    
    print_success "AdGuard Home descargado correctamente"
}

install_adguard() {
    print_info "Instalando AdGuard Home..."
    
    # Crear directorio de instalación
    mkdir -p "$ADGUARD_DIR"
    
    # Descomprimir
    cd /tmp
    tar -xzf adguardhome.tar.gz
    
    # Mover archivos
    mv AdGuardHome/AdGuardHome "$ADGUARD_DIR/"
    chmod +x "$ADGUARD_DIR/AdGuardHome"
    
    # Establecer permisos
    chown -R "$ADGUARD_USER:$ADGUARD_USER" "$ADGUARD_DIR"
    
    # Limpiar archivos temporales
    rm -rf /tmp/adguardhome.tar.gz /tmp/AdGuardHome
    
    print_success "AdGuard Home instalado en $ADGUARD_DIR"
}

create_systemd_service() {
    print_info "Creando servicio systemd..."
    
    cat > "$SERVICE_FILE" << EOF
[Unit]
Description=AdGuard Home: Network-level blocker
Documentation=https://github.com/AdguardTeam/AdGuardHome/wiki
After=network.target
Wants=network.target

[Service]
Type=notify
User=$ADGUARD_USER
Group=$ADGUARD_USER
WorkingDirectory=$ADGUARD_DIR
ExecStart=$ADGUARD_DIR/AdGuardHome --no-check-update -c $CONFIG_FILE -w $ADGUARD_DIR
ExecReload=/bin/kill -HUP \$MAINPID
TimeoutStopSec=30
KillMode=mixed
Restart=always
RestartSec=2

# Capabilities
AmbientCapabilities=CAP_NET_BIND_SERVICE
NoNewPrivileges=yes

# Security measures
MemoryDenyWriteExecute=true
PrivateTmp=true
PrivateDevices=true
ProtectHome=true
ProtectSystem=strict
ReadWritePaths=$ADGUARD_DIR
ProtectControlGroups=true
ProtectKernelModules=true
ProtectKernelTunables=true
SystemCallArchitectures=native
SystemCallFilter=~@clock @debug @module @mount @obsolete @privileged @reboot @setuid @swap @cpu-emulation
RestrictAddressFamilies=AF_INET AF_INET6 AF_NETLINK AF_UNIX
RestrictRealtime=true
RestrictSUIDSGID=true
LockPersonality=true

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    print_success "Servicio systemd creado"
}

create_config() {
    print_info "Generando configuración de AdGuard Home..."
    
    generate_password
    
    # Hash de la contraseña (bcrypt)
    PASSWORD_HASH=$(echo -n "$ADMIN_PASS" | "$ADGUARD_DIR/AdGuardHome" --generate-password)
    
    cat > "$CONFIG_FILE" << EOF
# Configuración de AdGuard Home
# Generado automáticamente por el script de instalación

bind_host: 0.0.0.0
bind_port: $WEB_PORT
beta_bind_port: 0
users:
  - name: $ADMIN_USER
    password: $PASSWORD_HASH
auth_attempts: 5
block_auth_min: 15
http_proxy: ""
language: es
rlimit_nofile: 0
debug_pprof: false
web_session_ttl: 720

dns:
  bind_hosts:
    - 0.0.0.0
  port: $DNS_PORT
  statistics_interval: 1
  querylog_enabled: true
  querylog_file_enabled: true
  querylog_interval: 2160h
  querylog_size_memory: 1000
  anonymize_client_ip: false
  protection_enabled: true
  blocking_mode: default
  blocking_ipv4: ""
  blocking_ipv6: ""
  blocked_response_ttl: 10
  parental_block_host: family-block.dns.adguard.com
  safebrowsing_block_host: standard-block.dns.adguard.com
  ratelimit: 20
  ratelimit_whitelist: []
  refuse_any: true
  upstream_dns:
    - 1.1.1.1
    - 9.9.9.9
    - 208.67.222.222
    - 8.8.8.8
  upstream_dns_file: ""
  bootstrap_dns:
    - 9.9.9.10
    - 149.112.112.10
    - 2620:fe::10
    - 2620:fe::fe:10
  all_servers: false
  fastest_addr: false
  fastest_timeout: 1s
  allowed_clients: []
  disallowed_clients: []
  blocked_hosts:
    - version.bind
    - id.server
    - hostname.bind
  trusted_proxies:
    - 127.0.0.0/8
    - ::1/128
  cache_size: 4194304
  cache_ttl_min: 0
  cache_ttl_max: 0
  cache_optimistic: false
  bogus_nxdomain: []
  aaaa_disabled: false
  enable_dnssec: false
  edns_client_subnet: false
  max_goroutines: 300
  ipset: []
  filtering_enabled: true
  filters_update_interval: 24
  parental_enabled: false
  safesearch_enabled: false
  safebrowsing_enabled: false
  safebrowsing_cache_size: 1048576
  safesearch_cache_size: 1048576
  parental_cache_size: 1048576
  cache_time: 30
  rewrites: []
  blocked_services: []
  upstream_timeout: 10s
  private_networks: []
  use_private_ptr_resolvers: true
  local_ptr_upstreams: []

tls:
  enabled: false
  server_name: ""
  force_https: false
  port_https: 443
  port_dns_over_tls: 853
  port_dns_over_quic: 784
  port_dnscrypt: 0
  dnscrypt_config_file: ""
  allow_unencrypted_doh: false
  strict_sni_check: false
  certificate_chain: ""
  private_key: ""
  certificate_path: ""
  private_key_path: ""

filters:
  - enabled: true
    url: https://adguardteam.github.io/AdguardFilters/SpanishFilter/sections/adservers.txt
    name: AdGuard Base filter
    id: 1
  - enabled: true
    url: https://easylist.to/easylist/easylist.txt
    name: EasyList
    id: 2
  - enabled: true
    url: https://easylist.to/easylist/easyprivacy.txt
    name: EasyPrivacy
    id: 3
  - enabled: true
    url: https://malware-filter.gitlab.io/malware-filter/phishing-filter-hosts.txt
    name: Phishing Army Extended
    id: 4
  - enabled: true
    url: https://raw.githubusercontent.com/AdguardTeam/AdguardFilters/master/MobileFilter/sections/adservers.txt
    name: AdGuard Mobile Ads filter
    id: 5

whitelist_filters: []

user_rules: []

dhcp:
  enabled: false
  interface_name: ""
  dhcpv4:
    gateway_ip: ""
    subnet_mask: ""
    range_start: ""
    range_end: ""
    lease_duration: 86400
    icmp_timeout_msec: 1000
    options: []
  dhcpv6:
    range_start: ""
    lease_duration: 86400
    ra_slaac_only: false
    ra_allow_slaac: false

clients: []

log_compress: false
log_localtime: false
log_max_backups: 0
log_max_size: 100
log_max_age: 3
log_file: ""
verbose: false

schema_version: 14
EOF

    chown "$ADGUARD_USER:$ADGUARD_USER" "$CONFIG_FILE"
    chmod 640 "$CONFIG_FILE"
    
    print_success "Configuración generada correctamente"
}

setup_firewall() {
    print_info "Configurando reglas de firewall..."
    
    # Verificar si iptables está disponible
    if ! command -v iptables >/dev/null 2>&1; then
        print_warning "iptables no está disponible. Saltando configuración de firewall."
        return
    fi

    # Permitir tráfico en puertos necesarios
    iptables -I INPUT -p tcp --dport $WEB_PORT -j ACCEPT
    iptables -I INPUT -p tcp --dport $DNS_PORT -j ACCEPT
    iptables -I INPUT -p udp --dport $DNS_PORT -j ACCEPT
    
    # Redirigir tráfico DNS local hacia AdGuard Home
    iptables -t nat -I OUTPUT -p udp --dport 53 ! -d 127.0.0.1 -j REDIRECT --to-port $DNS_PORT
    iptables -t nat -I OUTPUT -p tcp --dport 53 ! -d 127.0.0.1 -j REDIRECT --to-port $DNS_PORT
    
    # Guardar reglas (dependiendo del sistema)
    case $PKG_MANAGER in
        apt)
            if command -v iptables-persistent >/dev/null 2>&1 || command -v netfilter-persistent >/dev/null 2>&1; then
                netfilter-persistent save
            fi
            ;;
        yum|dnf)
            if command -v iptables-save >/dev/null 2>&1; then
                iptables-save > /etc/sysconfig/iptables 2>/dev/null || true
            fi
            ;;
    esac
    
    print_success "Reglas de firewall configuradas"
}

start_service() {
    print_info "Iniciando y habilitando el servicio AdGuard Home..."
    
    systemctl enable adguardhome
    systemctl start adguardhome
    
    # Esperar a que el servicio esté listo
    sleep 5
    
    print_success "Servicio AdGuard Home iniciado y habilitado"
}

verify_installation() {
    print_info "Verificando la instalación..."
    
    if systemctl is-active --quiet adguardhome; then
        print_success "AdGuard Home está ejecutándose correctamente"
    else
        print_error "AdGuard Home no está ejecutándose"
        print_info "Verificando logs del servicio:"
        systemctl status adguardhome --no-pager
        exit 1
    fi
    
    # Verificar que los puertos estén abiertos
    if ss -tuln | grep -q ":$WEB_PORT "; then
        print_success "Interfaz web disponible en puerto $WEB_PORT"
    else
        print_warning "La interfaz web no está disponible en puerto $WEB_PORT"
    fi
    
    if ss -tuln | grep -q ":$DNS_PORT "; then
        print_success "Servidor DNS disponible en puerto $DNS_PORT"
    else
        print_warning "Servidor DNS no está disponible en puerto $DNS_PORT"
    fi
}

show_final_info() {
    local SERVER_IP=$(hostname -I | awk '{print $1}')
    
    print_separator
    print_success "¡INSTALACIÓN DE ADGUARD HOME COMPLETADA!"
    print_separator
    echo ""
    echo -e "${GREEN}Información de acceso:${NC}"
    echo -e "  📱 Interfaz Web: http://$SERVER_IP:$WEB_PORT"
    echo -e "  👤 Usuario: $ADMIN_USER"
    echo -e "  🔑 Contraseña: $ADMIN_PASS"
    echo ""
    echo -e "${BLUE}Configuración DNS:${NC}"
    echo -e "  🌐 Servidor DNS: $SERVER_IP:$DNS_PORT"
    echo -e "  📂 Directorio: $ADGUARD_DIR"
    echo -e "  ⚙️  Configuración: $CONFIG_FILE"
    echo ""
    echo -e "${YELLOW}Comandos útiles:${NC}"
    echo -e "  Reiniciar: systemctl restart adguardhome"
    echo -e "  Estado: systemctl status adguardhome"
    echo -e "  Logs: journalctl -u adguardhome -f"
    echo ""
    echo -e "${GREEN}Pasos siguientes:${NC}"
    echo -e "  1. Accede a la interfaz web usando las credenciales mostradas"
    echo -e "  2. Configura tu router o dispositivos para usar $SERVER_IP como DNS"
    echo -e "  3. Personaliza las listas de bloqueo según tus necesidades"
    echo ""
    print_warning "¡IMPORTANTE! Guarda la contraseña mostrada arriba."
    print_separator
}

#==============================================================================
# FUNCIÓN PRINCIPAL
#==============================================================================

main() {
    clear
    print_separator
    echo -e "${GREEN}  INSTALADOR AUTOMÁTICO DE ADGUARD HOME  ${NC}"
    print_separator
    echo ""
    print_info "Iniciando instalación automática..."
    echo ""
    
    # Verificaciones previas
    check_root
    detect_os
    print_success "Sistema detectado: $OS $OS_VERSION"
    
    # Proceso de instalación
    install_dependencies
    create_user
    download_adguard
    install_adguard
    create_systemd_service
    create_config
    setup_firewall
    start_service
    
    # Verificación y finalización
    verify_installation
    show_final_info
}

#==============================================================================
# EJECUCIÓN
#==============================================================================

# Capturar interrupciones
trap 'print_error "Instalación interrumpida por el usuario"; exit 1' INT TERM

# Ejecutar función principal
main "$@"

# Fin del script
exit 0
