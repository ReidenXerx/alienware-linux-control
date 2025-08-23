#!/bin/bash

# Alienware Thermal Status and Interactive Management Script v1.0.0
# Provides interactive thermal monitoring, status display, and control
# Companion script to alienware-thermal-v4.py

VERSION="1.0.0"
SCRIPT_NAME="alienware-thermal-status"
THERMAL_SCRIPT="alienware-thermal-v4.py"
CONFIG_FILE="$HOME/.config/alienware-control/thermal-config.conf"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
PURPLE='\033[0;35m'
MAGENTA='\033[0;95m'
NC='\033[0m' # No Color

# Paths
CCTK_PATH="/opt/dell/dcc/cctk"
STATE_DIR="/var/tmp/alienware-control"
THERMAL_STATE_FILE="$STATE_DIR/thermal_state"
STEALTH_SCRIPT_PATH="$(dirname "$0")/alienware-stealth-mode.sh"

# Temperature sensor paths
TEMP_FILES=(
    "/sys/class/hwmon/hwmon7/temp1_input"
    "/sys/class/hwmon/hwmon8/temp1_input"
)

# Battery paths
BATTERY_TEMP_PATH="/sys/class/power_supply/BAT0/temp"
BATTERY_STATUS_PATH="/sys/class/power_supply/BAT0/status"
AC_STATUS_PATH="/sys/class/power_supply/AC/online"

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

# Check if thermal service is running
check_thermal_service() {
    if systemctl is-active --quiet alienware-thermal-control.service 2>/dev/null ||
       systemctl is-active --quiet alienware-thermal-v4.service 2>/dev/null; then
        return 0
    else
        return 1
    fi
}

# Get service status
get_service_status() {
    if systemctl is-active --quiet alienware-thermal-control.service 2>/dev/null; then
        echo "alienware-thermal-control.service"
    elif systemctl is-active --quiet alienware-thermal-v4.service 2>/dev/null; then
        echo "alienware-thermal-v4.service"
    else
        echo "not-running"
    fi
}

# Read CPU temperature
read_cpu_temperature() {
    local max_temp=0
    for temp_file in "${TEMP_FILES[@]}"; do
        if [ -f "$temp_file" ]; then
            local temp_raw=$(cat "$temp_file" 2>/dev/null || echo "0")
            local temp_celsius=$((temp_raw / 1000))
            if [ "$temp_celsius" -gt "$max_temp" ]; then
                max_temp=$temp_celsius
            fi
        fi
    done
    echo "$max_temp"
}

# Read battery temperature
read_battery_temperature() {
    if [ -f "$BATTERY_TEMP_PATH" ]; then
        local temp_raw=$(cat "$BATTERY_TEMP_PATH" 2>/dev/null || echo "0")
        echo $((temp_raw / 10))
    else
        echo "0"
    fi
}

# Read charger status
read_charger_status() {
    if [ -f "$AC_STATUS_PATH" ]; then
        local online=$(cat "$AC_STATUS_PATH" 2>/dev/null || echo "0")
        [ "$online" = "1" ] && return 0 || return 1
    elif [ -f "$BATTERY_STATUS_PATH" ]; then
        local status=$(cat "$BATTERY_STATUS_PATH" 2>/dev/null || echo "Unknown")
        [ "$status" = "Charging" ] && return 0 || return 1
    fi
    return 1
}

# Get current thermal mode from CCTK
get_current_thermal_mode() {
    if [ -x "$CCTK_PATH" ]; then
        local result=$("$CCTK_PATH" --ThermalManagement 2>/dev/null)
        echo "$result" | grep -oP '=\K.*' || echo "Unknown"
    else
        echo "CCTK Not Available"
    fi
}

# Set thermal mode
set_thermal_mode() {
    local mode="$1"
    if [ -x "$CCTK_PATH" ]; then
        sudo "$CCTK_PATH" "--ThermalManagement=$mode" >/dev/null 2>&1
        return $?
    else
        error "CCTK not available"
        return 1
    fi
}

# Show quick thermal status
show_quick_status() {
    local cpu_temp=$(read_cpu_temperature)
    local battery_temp=$(read_battery_temperature)
    local thermal_mode=$(get_current_thermal_mode)
    local service_status=$(get_service_status)
    
    echo -e "${PURPLE}╔════════════════════════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${PURPLE}║${NC}                    ${CYAN}🛸 ALIENWARE THERMAL QUICK STATUS${NC}                        ${PURPLE}║${NC}"
    echo -e "${PURPLE}╠════════════════════════════════════════════════════════════════════════════════════╣${NC}"
    echo -e "${PURPLE}║${NC} Thermal Mode: ${MAGENTA}$thermal_mode${NC}                                                ${PURPLE}║${NC}"
    echo -e "${PURPLE}║${NC} CPU Temperature: ${YELLOW}${cpu_temp}°C${NC}                                                ${PURPLE}║${NC}"
    echo -e "${PURPLE}║${NC} Battery Temperature: ${YELLOW}${battery_temp}°C${NC}                                          ${PURPLE}║${NC}"
    
    if read_charger_status; then
        echo -e "${PURPLE}║${NC} Charger Status: ${GREEN}🔌 Connected${NC}                                             ${PURPLE}║${NC}"
    else
        echo -e "${PURPLE}║${NC} Charger Status: ${YELLOW}🔋 Disconnected${NC}                                         ${PURPLE}║${NC}"
    fi
    
    if [ "$service_status" != "not-running" ]; then
        echo -e "${PURPLE}║${NC} Service Status: ${GREEN}✅ Running ($service_status)${NC}                     ${PURPLE}║${NC}"
    else
        echo -e "${PURPLE}║${NC} Service Status: ${RED}❌ Not Running${NC}                                          ${PURPLE}║${NC}"
    fi
    
    echo -e "${PURPLE}╚════════════════════════════════════════════════════════════════════════════════════╝${NC}"
}

# Show comprehensive status
show_comprehensive_status() {
    local cpu_temp=$(read_cpu_temperature)
    local battery_temp=$(read_battery_temperature)
    local thermal_mode=$(get_current_thermal_mode)
    local service_status=$(get_service_status)
    
    echo -e "${CYAN}🛸 Alienware Thermal Management System Status${NC}"
    echo "================================================="
    echo ""
    
    # System Detection
    echo -e "${YELLOW}System Information:${NC}"
    if [ -f "/sys/class/dmi/id/sys_vendor" ]; then
        echo "  Vendor: $(cat /sys/class/dmi/id/sys_vendor)"
    fi
    if [ -f "/sys/class/dmi/id/product_name" ]; then
        echo "  Model: $(cat /sys/class/dmi/id/product_name)"
    fi
    echo ""
    
    # Thermal Status
    echo -e "${YELLOW}Thermal Status:${NC}"
    echo "  Current Mode: $thermal_mode"
    echo "  CPU Temperature: ${cpu_temp}°C"
    echo "  Battery Temperature: ${battery_temp}°C"
    
    if read_charger_status; then
        echo "  Charger Status: 🔌 Connected"
    else
        echo "  Charger Status: 🔋 Disconnected"
    fi
    echo ""
    
    # Service Status
    echo -e "${YELLOW}Service Status:${NC}"
    if [ "$service_status" != "not-running" ]; then
        echo "  Status: ✅ Running"
        echo "  Service: $service_status"
        echo "  Logs: journalctl -u $service_status -f"
    else
        echo "  Status: ❌ Not Running"
        echo "  Note: Run 'sudo systemctl start alienware-thermal-control' to start"
    fi
    echo ""
    
    # Temperature Thresholds
    if [ -f "$CONFIG_FILE" ]; then
        echo -e "${YELLOW}Configuration (from $CONFIG_FILE):${NC}"
        grep -E "(CPU_TEMP_THRESHOLD|BATTERY_TEMP_THRESHOLD|MONITOR_INTERVAL)" "$CONFIG_FILE" | while read -r line; do
            echo "  $line"
        done
        echo ""
    fi
    
    # Available thermal modes
    echo -e "${YELLOW}Available Thermal Modes:${NC}"
    echo "  Quiet      - Prioritize silence over cooling"
    echo "  Balanced   - Balance between performance and cooling"
    echo "  Cool       - Prioritize cooling over noise"
    echo "  Performance - Maximum performance (may be noisy)"
    echo ""
}

# Show live monitoring
show_live_monitoring() {
    echo -e "${CYAN}🌡️ Live Thermal Monitoring${NC}"
    echo "Press Ctrl+C to stop monitoring"
    echo "==============================="
    
    while true; do
        clear
        echo -e "${CYAN}🛸 Live Alienware Thermal Status - $(date)${NC}"
        echo "======================================================="
        
        local cpu_temp=$(read_cpu_temperature)
        local battery_temp=$(read_battery_temperature)
        local thermal_mode=$(get_current_thermal_mode)
        
        # Temperature status with color coding
        local cpu_status=""
        if [ "$cpu_temp" -ge 75 ]; then
            cpu_status="${RED}CRITICAL${NC}"
        elif [ "$cpu_temp" -ge 65 ]; then
            cpu_status="${YELLOW}HIGH${NC}"
        elif [ "$cpu_temp" -ge 55 ]; then
            cpu_status="${CYAN}NORMAL${NC}"
        else
            cpu_status="${GREEN}OPTIMAL${NC}"
        fi
        
        local battery_status=""
        if [ "$battery_temp" -ge 40 ]; then
            battery_status="${RED}CRITICAL${NC}"
        elif [ "$battery_temp" -ge 35 ]; then
            battery_status="${YELLOW}HIGH${NC}"
        elif [ "$battery_temp" -ge 28 ]; then
            battery_status="${CYAN}NORMAL${NC}"
        else
            battery_status="${GREEN}OPTIMAL${NC}"
        fi
        
        echo "CPU Temperature: ${cpu_temp}°C [$cpu_status]"
        echo "Battery Temperature: ${battery_temp}°C [$battery_status]"
        echo "Thermal Mode: $thermal_mode"
        
        if read_charger_status; then
            echo "Charger: ${GREEN}🔌 Connected${NC}"
        else
            echo "Charger: ${YELLOW}🔋 Disconnected${NC}"
        fi
        
        echo ""
        echo "Press Ctrl+C to exit"
        sleep 3
    done
}

# Interactive thermal mode selection
interactive_thermal_control() {
    echo -e "${CYAN}🛸 Interactive Alienware Thermal Control${NC}"
    echo "========================================="
    echo ""
    
    local current_mode=$(get_current_thermal_mode)
    echo -e "Current thermal mode: ${MAGENTA}$current_mode${NC}"
    echo ""
    
    echo "Available thermal modes:"
    echo ""
    echo -e "[1] ${CYAN}Quiet${NC}       - Ultra quiet operation (minimal fan noise)"
    echo -e "[2] ${CYAN}Balanced${NC}    - Balance between performance and cooling"
    echo -e "[3] ${CYAN}Cool${NC}        - Prioritize cooling (more aggressive fans)"
    echo -e "[4] ${CYAN}Performance${NC} - Maximum performance (may be noisy)"
    echo ""
    echo -e "[s] Show current status"
    echo -e "[m] Live monitoring mode"
    echo -e "[q] Quit"
    echo ""
    
    while true; do
        read -p "Select thermal mode (1-4), or option [s/m/q]: " choice
        
        case "$choice" in
            1)
                echo ""
                log "Setting thermal mode to Quiet..."
                if set_thermal_mode "Quiet"; then
                    success "Thermal mode set to Quiet"
                else
                    error "Failed to set thermal mode"
                fi
                echo ""
                show_quick_status
                return 0
                ;;
            2)
                echo ""
                log "Setting thermal mode to Balanced..."
                if set_thermal_mode "Balanced"; then
                    success "Thermal mode set to Balanced"
                else
                    error "Failed to set thermal mode"
                fi
                echo ""
                show_quick_status
                return 0
                ;;
            3)
                echo ""
                log "Setting thermal mode to Cool..."
                if set_thermal_mode "Cool"; then
                    success "Thermal mode set to Cool"
                else
                    error "Failed to set thermal mode"
                fi
                echo ""
                show_quick_status
                return 0
                ;;
            4)
                echo ""
                log "Setting thermal mode to Performance..."
                if set_thermal_mode "Performance"; then
                    success "Thermal mode set to Performance"
                else
                    error "Failed to set thermal mode"
                fi
                echo ""
                show_quick_status
                return 0
                ;;
            "s"|"S")
                echo ""
                show_comprehensive_status
                echo ""
                ;;
            "m"|"M")
                show_live_monitoring
                echo ""
                ;;
            "q"|"Q"|"quit"|"exit")
                echo "Goodbye!"
                return 0
                ;;
            *)
                echo "Invalid selection. Please try again."
                ;;
        esac
        echo ""
    done
}

# Service management functions
start_service() {
    echo "Starting Alienware thermal control service..."
    if sudo systemctl start alienware-thermal-control.service 2>/dev/null; then
        success "Service started successfully"
        sudo systemctl enable alienware-thermal-control.service
        info "Service enabled for auto-start"
    else
        error "Failed to start service"
        info "Checking if legacy service exists..."
        if sudo systemctl start alienware-thermal-v4.service 2>/dev/null; then
            success "Legacy service started successfully"
        else
            error "Failed to start any thermal service"
        fi
    fi
}

stop_service() {
    echo "Stopping Alienware thermal control service..."
    if sudo systemctl stop alienware-thermal-control.service 2>/dev/null ||
       sudo systemctl stop alienware-thermal-v4.service 2>/dev/null; then
        success "Service stopped successfully"
    else
        error "Failed to stop service"
    fi
}

restart_service() {
    echo "Restarting Alienware thermal control service..."
    stop_service
    sleep 2
    start_service
}

# Generate report for monitoring service
generate_report() {
    local cpu_temp=$(read_cpu_temperature)
    local battery_temp=$(read_battery_temperature)
    local thermal_mode=$(get_current_thermal_mode)
    
    echo "$(date): CPU=${cpu_temp}°C BAT=${battery_temp}°C MODE=${thermal_mode} CHG=$(read_charger_status && echo 'Y' || echo 'N')"
}

# Show help
show_help() {
    echo -e "${CYAN}🛸 Alienware Thermal Status Script v${VERSION}${NC}"
    echo "=================================================="
    echo ""
    echo -e "${YELLOW}Commands:${NC}"
    echo "  status          - Show comprehensive thermal status"
    echo "  quick           - Show quick thermal status"
    echo "  monitor         - Live thermal monitoring (updates every 3s)"
    echo "  interactive     - Interactive thermal mode control"
    echo "  set <mode>      - Set thermal mode (quiet/balanced/cool/performance)"
    echo "  current         - Show current thermal mode"
    echo ""
    echo -e "${YELLOW}Service Management:${NC}"
    echo "  start-service   - Start thermal control service"
    echo "  stop-service    - Stop thermal control service"
    echo "  restart-service - Restart thermal control service"
    echo "  service-status  - Show service status"
    echo ""
    echo -e "${YELLOW}System Commands:${NC}"
    echo "  report          - Generate monitoring report (for systemd timer)"
    echo "  temps           - Show temperature readings only"
    echo ""
    echo -e "${YELLOW}Stealth Mode:${NC}"
    echo "  stealth-enable  - Enable stealth mode (minimize all lighting)"
    echo "  stealth-disable - Disable stealth mode (restore lighting)"
    echo "  stealth-toggle  - Toggle stealth mode on/off"
    echo "  stealth-status  - Show stealth mode status"
    echo ""
    echo -e "${YELLOW}Examples:${NC}"
    echo "  $0 status                    # Show full status"
    echo "  $0 quick                     # Quick status overview"
    echo "  $0 monitor                   # Live monitoring"
    echo "  $0 interactive               # Interactive mode selection"
    echo "  $0 set cool                  # Set to Cool mode"
    echo ""
    echo -e "${YELLOW}Integration:${NC}"
    echo "  This script works with alienware-thermal-v4.py service"
    echo "  Config file: ~/.config/alienware-control/thermal-config.conf"
}

# Main command processing
case "$1" in
    "status")
        show_comprehensive_status
        ;;
    "quick")
        show_quick_status
        ;;
    "monitor")
        show_live_monitoring
        ;;
    "interactive")
        interactive_thermal_control
        ;;
    "set")
        if [ -n "$2" ]; then
            case "$2" in
                "quiet"|"balanced"|"cool"|"performance")
                    mode_name=$(echo "$2" | sed 's/.*/\u&/')  # Capitalize first letter
                    log "Setting thermal mode to $mode_name..."
                    if set_thermal_mode "$mode_name"; then
                        success "Thermal mode set to $mode_name"
                        show_quick_status
                    else
                        error "Failed to set thermal mode to $mode_name"
                    fi
                    ;;
                *)
                    error "Invalid thermal mode: $2"
                    echo "Available modes: quiet, balanced, cool, performance"
                    ;;
            esac
        else
            error "Please specify thermal mode"
            echo "Usage: $0 set <mode>"
            echo "Available modes: quiet, balanced, cool, performance"
        fi
        ;;
    "current")
        mode=$(get_current_thermal_mode)
        echo -e "Current thermal mode: ${MAGENTA}$mode${NC}"
        ;;
    "start-service")
        start_service
        ;;
    "stop-service")
        stop_service
        ;;
    "restart-service")
        restart_service
        ;;
    "service-status")
        local service_status=$(get_service_status)
        if [ "$service_status" != "not-running" ]; then
            success "Service is running: $service_status"
            systemctl status "$service_status" --no-pager -l
        else
            error "Service is not running"
        fi
        ;;
    "report")
        generate_report
        ;;
    "temps")
        cpu_temp=$(read_cpu_temperature)
        battery_temp=$(read_battery_temperature)
        echo "CPU: ${cpu_temp}°C"
        echo "Battery: ${battery_temp}°C"
        ;;
    "stealth-enable")
        if [ -x "$STEALTH_SCRIPT_PATH" ]; then
            "$STEALTH_SCRIPT_PATH" enable
        else
            error "Stealth mode script not found at $STEALTH_SCRIPT_PATH"
        fi
        ;;
    "stealth-disable")
        if [ -x "$STEALTH_SCRIPT_PATH" ]; then
            "$STEALTH_SCRIPT_PATH" disable
        else
            error "Stealth mode script not found at $STEALTH_SCRIPT_PATH"
        fi
        ;;
    "stealth-toggle")
        if [ -x "$STEALTH_SCRIPT_PATH" ]; then
            "$STEALTH_SCRIPT_PATH" toggle
        else
            error "Stealth mode script not found at $STEALTH_SCRIPT_PATH"
        fi
        ;;
    "stealth-status")
        if [ -x "$STEALTH_SCRIPT_PATH" ]; then
            "$STEALTH_SCRIPT_PATH" status
        else
            error "Stealth mode script not found at $STEALTH_SCRIPT_PATH"
        fi
        ;;
    "help"|"-h"|"--help"|"")
        show_help
        ;;
    *)
        echo -e "${RED}Unknown command: $1${NC}"
        echo ""
        show_help
        exit 1
        ;;
esac
