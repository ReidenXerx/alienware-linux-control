#!/bin/bash

# Alienware Linux Control - Universal Installer
# Supports multiple Linux distributions with automatic detection
# Version: 1.0.0

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
PURPLE='\033[0;35m'
NC='\033[0m' # No Color

# Script paths
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_PREFIX="/usr/local/bin"
CONFIG_DIR_USER="$HOME/.config/alienware-control"
CONFIG_DIR_SYSTEM="/etc/alienware-control"
SERVICE_DIR="/etc/systemd/system"
STATE_DIR="/var/tmp/alienware-control"

# Installation settings
INSTALL_SERVICES=true
INSTALL_DEPENDENCIES=true
ENABLE_AUTO_START=true
ENABLE_MONITORING_TIMER=false
RESTRICT_TO_ALIENWARE=true

# Dell Command | Configure path
CCTK_PATH="/opt/dell/dcc/cctk"

# Logging functions
log() {
    echo -e "${BLUE}[$(date '+%H:%M:%S')]${NC} $1"
}

error() {
    echo -e "${RED}[ERROR]${NC} $1" >&2
}

success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

info() {
    echo -e "${CYAN}[INFO]${NC} $1"
}

# Check if running as root
check_root() {
    if [ "$EUID" -eq 0 ]; then
        error "Do not run this script as root. It will use sudo when needed."
        exit 1
    fi
}

# Detect Linux distribution
detect_distro() {
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        DISTRO=$ID
        DISTRO_VERSION=$VERSION_ID
        DISTRO_NAME=$PRETTY_NAME
    elif [ -f /etc/redhat-release ]; then
        DISTRO="rhel"
        DISTRO_NAME=$(cat /etc/redhat-release)
    elif [ -f /etc/debian_version ]; then
        DISTRO="debian"
        DISTRO_NAME="Debian $(cat /etc/debian_version)"
    else
        DISTRO="unknown"
        DISTRO_NAME="Unknown Linux"
    fi
    
    log "Detected: $DISTRO_NAME"
}

# Detect system type
detect_system() {
    local vendor=""
    local model=""
    
    if [ -f "/sys/class/dmi/id/sys_vendor" ]; then
        vendor=$(cat /sys/class/dmi/id/sys_vendor)
    fi
    
    if [ -f "/sys/class/dmi/id/product_name" ]; then
        model=$(cat /sys/class/dmi/id/product_name)
    fi
    
    log "System: $vendor $model"
    
    if [ "$RESTRICT_TO_ALIENWARE" = true ]; then
        if [[ "$vendor" == *"Alienware"* ]] || [[ "$model" == *"Alienware"* ]]; then
            success "Alienware system detected"
            return 0
        else
            error "This installer is designed for Alienware systems only"
            echo "Detected: $vendor $model"
            echo ""
            read -p "Continue anyway? (y/N): " force_install
            case "$force_install" in
                [Yy]* ) 
                    warning "Continuing installation on non-Alienware system"
                    return 0
                    ;;
                * ) 
                    echo "Installation cancelled"
                    exit 1
                    ;;
            esac
        fi
    fi
    
    return 0
}

# Get package manager for the distribution
get_package_manager() {
    case "$DISTRO" in
        "ubuntu"|"debian"|"pop"|"mint"|"elementary")
            PKG_MANAGER="apt"
            PKG_INSTALL="sudo apt update && sudo apt install -y"
            PKG_CHECK="dpkg -l | grep -q"
            ;;
        "fedora"|"rhel"|"centos"|"rocky"|"almalinux")
            PKG_MANAGER="dnf"
            PKG_INSTALL="sudo dnf install -y"
            PKG_CHECK="rpm -q"
            ;;
        "opensuse"|"opensuse-leap"|"opensuse-tumbleweed")
            PKG_MANAGER="zypper"
            PKG_INSTALL="sudo zypper install -y"
            PKG_CHECK="rpm -q"
            ;;
        "arch"|"manjaro"|"endeavouros")
            PKG_MANAGER="pacman"
            PKG_INSTALL="sudo pacman -S --noconfirm"
            PKG_CHECK="pacman -Q"
            ;;
        "alpine")
            PKG_MANAGER="apk"
            PKG_INSTALL="sudo apk add"
            PKG_CHECK="apk info | grep -q"
            ;;
        *)
            error "Unsupported distribution: $DISTRO"
            echo "Supported distributions: Ubuntu, Debian, Fedora, openSUSE, Arch Linux, Alpine"
            exit 1
            ;;
    esac
    
    info "Using package manager: $PKG_MANAGER"
}

# Automatic CCTK installation
install_cctk_automatically() {
    log "Attempting automatic CCTK installation..."
    
    local cctk_installed=false
    local temp_dir="/tmp/cctk_install_$$"
    
    # Create temporary directory
    mkdir -p "$temp_dir"
    cd "$temp_dir"
    
    case "$DISTRO" in
        "ubuntu"|"debian"|"pop"|"mint"|"elementary")
            info "Downloading CCTK for Debian/Ubuntu..."
            # Try to download the latest CCTK .deb package
            if curl -L -o "cctk.deb" "https://dl.dell.com/FOLDER10899486M/1/command-configure_4.12.0-366.ubuntu22_amd64.deb" 2>/dev/null; then
                info "Installing CCTK package..."
                if sudo dpkg -i "cctk.deb" 2>/dev/null || sudo apt-get install -f -y 2>/dev/null; then
                    cctk_installed=true
                fi
            fi
            ;;
        "fedora"|"rhel"|"centos"|"rocky"|"almalinux")
            info "Downloading CCTK for RHEL/Fedora..."
            # Try to download the latest CCTK .rpm package
            if curl -L -o "cctk.rpm" "https://dl.dell.com/FOLDER10899486M/1/command-configure-4.12.0-366.rhel9.x86_64.rpm" 2>/dev/null; then
                info "Installing CCTK package..."
                if sudo rpm -i "cctk.rpm" 2>/dev/null || sudo dnf install -y "./cctk.rpm" 2>/dev/null; then
                    cctk_installed=true
                fi
            fi
            ;;
        "opensuse"|"opensuse-leap"|"opensuse-tumbleweed")
            info "Downloading CCTK for openSUSE..."
            # Try RHEL package on openSUSE
            if curl -L -o "cctk.rpm" "https://dl.dell.com/FOLDER10899486M/1/command-configure-4.12.0-366.rhel9.x86_64.rpm" 2>/dev/null; then
                info "Installing CCTK package..."
                if sudo rpm -i "cctk.rpm" 2>/dev/null || sudo zypper install -y "./cctk.rpm" 2>/dev/null; then
                    cctk_installed=true
                fi
            fi
            ;;
        "arch"|"manjaro"|"endeavouros")
            info "Attempting CCTK installation on Arch Linux..."
            # Check if AUR helper is available
            if command -v yay >/dev/null 2>&1; then
                info "Using yay to install CCTK from AUR..."
                if yay -S --noconfirm dell-command-configure 2>/dev/null; then
                    cctk_installed=true
                fi
            elif command -v paru >/dev/null 2>&1; then
                info "Using paru to install CCTK from AUR..."
                if paru -S --noconfirm dell-command-configure 2>/dev/null; then
                    cctk_installed=true
                fi
            else
                warning "No AUR helper found. Trying manual installation..."
                # Try to extract and install from RPM
                if curl -L -o "cctk.rpm" "https://dl.dell.com/FOLDER10899486M/1/command-configure-4.12.0-366.rhel9.x86_64.rpm" 2>/dev/null; then
                    if command -v rpm2cpio >/dev/null 2>&1; then
                        info "Extracting CCTK from RPM..."
                        rpm2cpio cctk.rpm | cpio -idmv 2>/dev/null
                        if [ -f "opt/dell/dcc/cctk" ]; then
                            sudo mkdir -p "/opt/dell/dcc"
                            sudo cp -r opt/dell/dcc/* "/opt/dell/dcc/"
                            sudo chmod +x "/opt/dell/dcc/cctk"
                            cctk_installed=true
                        fi
                    fi
                fi
            fi
            ;;
    esac
    
    # Cleanup
    cd /
    rm -rf "$temp_dir"
    
    if [ "$cctk_installed" = true ]; then
        success "CCTK installed successfully!"
        return 0
    else
        warning "Automatic CCTK installation failed"
        return 1
    fi
}

# Check for required tools
check_requirements() {
    log "Checking system requirements..."
    
    # Check for Dell Command | Configure Toolkit
    if [ ! -x "$CCTK_PATH" ]; then
        warning "Dell Command | Configure Toolkit (CCTK) not found at $CCTK_PATH"
        echo ""
        
        # Offer automatic installation
        read -p "Would you like to try automatic CCTK installation? (Y/n): " auto_install_cctk
        case "$auto_install_cctk" in
            [Nn]* )
                info "Skipping automatic CCTK installation"
                ;;
            * )
                if install_cctk_automatically; then
                    success "CCTK installation completed successfully!"
                    # Verify installation
                    if [ -x "$CCTK_PATH" ]; then
                        success "CCTK is now available and ready to use"
                        return 0
                    fi
                fi
                ;;
        esac
        
        # If automatic installation failed or was skipped
        if [ ! -x "$CCTK_PATH" ]; then
            echo ""
            error "CCTK installation failed or was skipped"
            echo "CCTK is required for thermal management on Dell/Alienware systems."
            echo ""
            echo "📋 Manual installation options:"
            echo "  1. Download from Dell: https://www.dell.com/support/kbdoc/000175395"
            echo "  2. Use distribution packages (if available)"
            echo "  3. Check your system's package manager"
            echo ""
            
            # Show distribution-specific instructions
            case "$DISTRO" in
                "ubuntu"|"debian"|"pop"|"mint"|"elementary")
                    echo "💡 For Ubuntu/Debian:"
                    echo "     wget https://dl.dell.com/FOLDER10899486M/1/command-configure_4.12.0-366.ubuntu22_amd64.deb"
                    echo "     sudo dpkg -i command-configure_*.deb"
                    ;;
                "fedora"|"rhel"|"centos"|"rocky"|"almalinux")
                    echo "💡 For Fedora/RHEL:"
                    echo "     wget https://dl.dell.com/FOLDER10899486M/1/command-configure-4.12.0-366.rhel9.x86_64.rpm"
                    echo "     sudo rpm -i command-configure-*.rpm"
                    ;;
                "arch"|"manjaro"|"endeavouros")
                    echo "💡 For Arch Linux:"
                    echo "     yay -S dell-command-configure  # or paru -S dell-command-configure"
                    ;;
            esac
            
            echo ""
            read -p "Continue without CCTK? (thermal management will not work) (y/N): " continue_no_cctk
            case "$continue_no_cctk" in
                [Yy]* ) 
                    warning "Continuing without CCTK - thermal management will be disabled"
                    ;;
                * ) 
                    echo "Installation cancelled. Please install CCTK and run the installer again."
                    exit 1
                    ;;
            esac
        fi
    else
        success "Dell Command | Configure Toolkit found"
    fi
    
    # Check for Python 3
    if ! command -v python3 > /dev/null 2>&1; then
        error "Python 3 is required but not installed"
        exit 1
    else
        success "Python 3 found: $(python3 --version)"
    fi
    
    # Check for systemd
    if ! command -v systemctl > /dev/null 2>&1; then
        error "Systemd is required but not found"
        exit 1
    else
        success "Systemd found"
    fi
}

# Install required packages
install_dependencies() {
    if [ "$INSTALL_DEPENDENCIES" = true ]; then
        log "Installing dependencies..."
        
        case "$DISTRO" in
            "ubuntu"|"debian"|"pop"|"mint"|"elementary")
                DEPS="python3 python3-psutil lm-sensors curl wget systemd jq"
                ;;
            "fedora"|"rhel"|"centos"|"rocky"|"almalinux")
                DEPS="python3 python3-psutil lm_sensors curl wget systemd rpm2cpio jq"
                ;;
            "opensuse"|"opensuse-leap"|"opensuse-tumbleweed")
                DEPS="python3 python3-psutil sensors curl wget systemd rpm2cpio jq"
                ;;
            "arch"|"manjaro"|"endeavouros")
                DEPS="python python-psutil lm_sensors curl wget systemd rpmextract jq"
                ;;
            "alpine")
                DEPS="python3 py3-psutil lm-sensors curl wget openrc jq"
                ;;
        esac
        
        eval "$PKG_INSTALL $DEPS"
        success "Dependencies installed"
    fi
}

# Create directories
create_directories() {
    log "Creating directories..."
    
    # User config directory
    mkdir -p "$CONFIG_DIR_USER"
    success "Created user config directory: $CONFIG_DIR_USER"
    
    # System state directory
    sudo mkdir -p "$STATE_DIR"
    sudo chown root:root "$STATE_DIR"
    sudo chmod 755 "$STATE_DIR"
    success "Created state directory: $STATE_DIR"
    
    # System config directory (optional)
    sudo mkdir -p "$CONFIG_DIR_SYSTEM"
    success "Created system config directory: $CONFIG_DIR_SYSTEM"
}

# Install scripts
install_scripts() {
    log "Installing thermal management scripts..."
    
    # Copy main thermal script
    sudo cp "$SCRIPT_DIR/scripts/alienware-thermal-v4.py" "$INSTALL_PREFIX/"
    sudo chmod +x "$INSTALL_PREFIX/alienware-thermal-v4.py"
    success "Installed: $INSTALL_PREFIX/alienware-thermal-v4.py"
    
    # Copy thermal status script
    sudo cp "$SCRIPT_DIR/scripts/alienware-thermal-status.sh" "$INSTALL_PREFIX/"
    sudo chmod +x "$INSTALL_PREFIX/alienware-thermal-status.sh"
    success "Installed: $INSTALL_PREFIX/alienware-thermal-status.sh"
    
    # Copy stealth mode script
    sudo cp "$SCRIPT_DIR/scripts/alienware-stealth-mode.sh" "$INSTALL_PREFIX/"
    sudo chmod +x "$INSTALL_PREFIX/alienware-stealth-mode.sh"
    success "Installed: $INSTALL_PREFIX/alienware-stealth-mode.sh"
    
    # Remove existing thermal control script if it was replaced
    if [ "$SCRIPT_DIR/scripts/thermal-control.sh" -nt "$INSTALL_PREFIX/thermal-control.sh" ] 2>/dev/null; then
        sudo rm -f "$INSTALL_PREFIX/thermal-control.sh"
        info "Removed old thermal-control.sh"
    fi
}

# Install configurations
install_configs() {
    log "Installing configuration files..."
    
    # Install user config if it doesn't exist
    if [ ! -f "$CONFIG_DIR_USER/thermal-config.conf" ]; then
        if [ -f "$SCRIPT_DIR/config/thermal-config.conf" ]; then
            cp "$SCRIPT_DIR/config/thermal-config.conf" "$CONFIG_DIR_USER/"
            success "Installed user config: $CONFIG_DIR_USER/thermal-config.conf"
        else
            # Create default config if none exists
            cat > "$CONFIG_DIR_USER/thermal-config.conf" << 'EOF'
# Alienware Thermal Control Configuration
# Temperature thresholds (Celsius)
CPU_TEMP_THRESHOLD=70
BATTERY_TEMP_THRESHOLD=35
TEMP_HYSTERESIS=5

# Monitoring settings
MONITOR_INTERVAL=30
LOG_LEVEL=INFO

# Thermal mode preferences
DEFAULT_CHARGING_MODE=Balanced
DEFAULT_BATTERY_MODE=Cool
EMERGENCY_MODE=Cool

# Service settings
ENABLE_NOTIFICATIONS=true
AUTO_START=true
EOF
            success "Created default user config: $CONFIG_DIR_USER/thermal-config.conf"
        fi
    else
        warning "User config exists, creating backup..."
        cp "$CONFIG_DIR_USER/thermal-config.conf" "$CONFIG_DIR_USER/thermal-config.conf.backup.$(date +%Y%m%d_%H%M%S)"
        if [ -f "$SCRIPT_DIR/config/thermal-config.conf" ]; then
            cp "$SCRIPT_DIR/config/thermal-config.conf" "$CONFIG_DIR_USER/thermal-config.conf.new"
            info "New config saved as: $CONFIG_DIR_USER/thermal-config.conf.new"
        fi
    fi
    
    # Install system config if it exists
    if [ -f "$SCRIPT_DIR/config/system-config.conf" ]; then
        sudo cp "$SCRIPT_DIR/config/system-config.conf" "$CONFIG_DIR_SYSTEM/"
        success "Installed system config: $CONFIG_DIR_SYSTEM/system-config.conf"
    fi
}

# Install systemd services
install_services() {
    if [ "$INSTALL_SERVICES" = true ]; then
        log "Installing systemd services..."
        
        # Stop any existing services
        sudo systemctl stop alienware-thermal-v4.service 2>/dev/null || true
        sudo systemctl stop alienware-thermal-control.service 2>/dev/null || true
        
        # Install main service
        sudo cp "$SCRIPT_DIR/services/alienware-thermal-control.service" "$SERVICE_DIR/"
        success "Installed service: $SERVICE_DIR/alienware-thermal-control.service"
        
        # Install monitoring service and timer (optional)
        if [ "$ENABLE_MONITORING_TIMER" = true ]; then
            sudo cp "$SCRIPT_DIR/services/alienware-thermal-monitor.service" "$SERVICE_DIR/"
            sudo cp "$SCRIPT_DIR/services/alienware-thermal-monitor.timer" "$SERVICE_DIR/"
            success "Installed monitoring timer"
        fi
        
        # Reload systemd
        sudo systemctl daemon-reload
        
        # Enable and start service if requested
        if [ "$ENABLE_AUTO_START" = true ]; then
            sudo systemctl enable alienware-thermal-control.service
            sudo systemctl start alienware-thermal-control.service
            success "Service enabled and started"
            
            if [ "$ENABLE_MONITORING_TIMER" = true ]; then
                sudo systemctl enable alienware-thermal-monitor.timer
                sudo systemctl start alienware-thermal-monitor.timer
                success "Monitoring timer enabled and started"
            fi
        else
            info "Service installed but not started (use: sudo systemctl start alienware-thermal-control.service)"
        fi
        
        # Disable conflicting legacy service if it exists
        if systemctl is-enabled alienware-thermal-v4.service >/dev/null 2>&1; then
            sudo systemctl disable alienware-thermal-v4.service
            info "Disabled legacy alienware-thermal-v4.service"
        fi
    fi
}

# Create bash aliases
install_aliases() {
    log "Installing bash aliases..."
    
    ALIAS_FILE="$HOME/.bash_aliases"
    
    # Create aliases file if it doesn't exist
    if [ ! -f "$ALIAS_FILE" ]; then
        touch "$ALIAS_FILE"
    fi
    
    # Check if our aliases already exist
    if ! grep -q "# Alienware Linux Control aliases" "$ALIAS_FILE"; then
        cat >> "$ALIAS_FILE" << 'EOF'

# Alienware Linux Control aliases
alias aw-thermal='alienware-thermal-status.sh'
alias aw-status='alienware-thermal-status.sh quick'
alias aw-monitor='alienware-thermal-status.sh monitor'
alias aw-interactive='alienware-thermal-status.sh interactive'
alias aw-quiet='alienware-thermal-status.sh set quiet'
alias aw-balanced='alienware-thermal-status.sh set balanced'
alias aw-cool='alienware-thermal-status.sh set cool'
alias aw-performance='alienware-thermal-status.sh set performance'
alias aw-service='alienware-thermal-status.sh service-status'
alias aw-restart='alienware-thermal-status.sh restart-service'

# Stealth Mode aliases
alias aw-stealth='alienware-stealth-mode.sh'
alias aw-stealth-on='alienware-stealth-mode.sh enable'
alias aw-stealth-off='alienware-stealth-mode.sh disable'
alias aw-stealth-toggle='alienware-stealth-mode.sh toggle'
alias aw-stealth-status='alienware-stealth-mode.sh status'
EOF
        success "Bash aliases installed"
        info "Run 'source ~/.bashrc' or restart your terminal to use aliases"
    else
        info "Aliases already installed"
    fi
}

# Test installation
test_installation() {
    log "Testing installation..."
    
    # Test thermal status script
    if "$INSTALL_PREFIX/alienware-thermal-status.sh" current >/dev/null 2>&1; then
        success "Thermal status script working"
    else
        warning "Thermal status script test failed (may be normal if CCTK is not available)"
    fi
    
    # Test service status
    if systemctl is-active alienware-thermal-control.service >/dev/null 2>&1; then
        success "Thermal control service is running"
    else
        warning "Thermal control service is not running"
    fi
    
    # Test configuration loading
    if [ -f "$CONFIG_DIR_USER/thermal-config.conf" ]; then
        success "Configuration file exists"
    else
        error "Configuration file missing"
    fi
}

# Show usage instructions
show_usage() {
    echo -e "${CYAN}🛸 Alienware Linux Control - Installation Complete!${NC}"
    echo ""
    echo -e "${YELLOW}Available Commands:${NC}"
    echo "  alienware-thermal-status.sh status       - Show thermal status"
    echo "  alienware-thermal-status.sh interactive  - Interactive thermal control"
    echo "  alienware-thermal-status.sh monitor      - Live thermal monitoring"
    echo "  alienware-thermal-status.sh set <mode>   - Set thermal mode"
    echo "  alienware-stealth-mode.sh enable/disable - Stealth mode control"
    echo ""
    echo -e "${YELLOW}Convenient Aliases (after restart/source):${NC}"
    echo "  aw-thermal          - Thermal management script"
    echo "  aw-status           - Quick thermal status"
    echo "  aw-monitor          - Live monitoring"
    echo "  aw-interactive      - Interactive mode selection"
    echo "  aw-quiet            - Set to Quiet mode"
    echo "  aw-cool             - Set to Cool mode"
    echo "  aw-performance      - Set to Performance mode"
    echo "  aw-service          - Service status"
    echo "  aw-restart          - Restart service"
    echo ""
    echo -e "${YELLOW}Service Management:${NC}"
    echo "  sudo systemctl status alienware-thermal-control   - Service status"
    echo "  sudo systemctl restart alienware-thermal-control  - Restart service"
    echo "  journalctl -u alienware-thermal-control -f        - View logs"
    echo ""
    echo -e "${YELLOW}Configuration:${NC}"
    echo "  Config file: $CONFIG_DIR_USER/thermal-config.conf"
    echo "  Edit config: nano $CONFIG_DIR_USER/thermal-config.conf"
    echo ""
    echo -e "${YELLOW}Getting Started:${NC}"
    echo "  1. Run 'aw-status' to see current thermal status"
    echo "  2. Run 'aw-interactive' for guided thermal control"
    echo "  3. Run 'aw-monitor' for live temperature monitoring"
    echo "  4. Run 'aw-stealth-on' to enable stealth mode (minimal lighting)"
    echo "  5. Run 'aw-stealth-status' to check stealth mode status"
    echo ""
    if [ -x "$CCTK_PATH" ]; then
        echo -e "${GREEN}✅ Dell CCTK found - thermal management is fully functional${NC}"
    else
        echo -e "${YELLOW}⚠️  Dell CCTK not found - install it for full functionality${NC}"
    fi
}

# Interactive configuration
interactive_config() {
    echo -e "${CYAN}🛸 Alienware Linux Control - Interactive Installation${NC}"
    echo ""
    
    read -p "Install dependencies automatically? (Y/n): " install_deps
    case "$install_deps" in
        [Nn]* ) INSTALL_DEPENDENCIES=false ;;
        * ) INSTALL_DEPENDENCIES=true ;;
    esac
    
    read -p "Install and enable systemd services? (Y/n): " install_svcs
    case "$install_svcs" in
        [Nn]* ) INSTALL_SERVICES=false ;;
        * ) INSTALL_SERVICES=true ;;
    esac
    
    if [ "$INSTALL_SERVICES" = true ]; then
        read -p "Enable automatic service startup? (Y/n): " auto_start
        case "$auto_start" in
            [Nn]* ) ENABLE_AUTO_START=false ;;
            * ) ENABLE_AUTO_START=true ;;
        esac
        
        read -p "Enable periodic monitoring timer? (y/N): " monitor_timer
        case "$monitor_timer" in
            [Yy]* ) ENABLE_MONITORING_TIMER=true ;;
            * ) ENABLE_MONITORING_TIMER=false ;;
        esac
    fi
    
    read -p "Restrict installation to Alienware systems only? (Y/n): " restrict_aw
    case "$restrict_aw" in
        [Nn]* ) RESTRICT_TO_ALIENWARE=false ;;
        * ) RESTRICT_TO_ALIENWARE=true ;;
    esac
}

# Main installation function
main() {
    echo -e "${CYAN}🛸 Alienware Linux Control - Universal Installer v1.0.0${NC}"
    echo ""
    
    # Parse command line arguments
    case "$1" in
        "--interactive"|"-i")
            interactive_config
            ;;
        "--help"|"-h")
            echo "Usage: $0 [--interactive|-i] [--help|-h]"
            echo ""
            echo "Options:"
            echo "  --interactive, -i    Run interactive configuration"
            echo "  --help, -h          Show this help"
            exit 0
            ;;
    esac
    
    # Check prerequisites
    check_root
    detect_distro
    detect_system
    get_package_manager
    check_requirements
    
    # Perform installation
    install_dependencies
    create_directories
    install_scripts
    install_configs
    install_services
    install_aliases
    test_installation
    
    echo ""
    success "Installation completed successfully!"
    echo ""
    show_usage
}

# Execute main function
main "$@"
