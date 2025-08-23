#!/bin/bash

# Alienware Stealth Mode Control Script v1.0.0
# Provides stealth mode functionality to reduce/disable lighting while preserving state
# Compatible with AlienFX, CCTK keyboard backlight, and screen brightness controls

VERSION="1.0.0"
SCRIPT_NAME="alienware-stealth-mode"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
PURPLE='\033[0;35m'
MAGENTA='\033[0;95m'
NC='\033[0m' # No Color

# Paths and configuration
STATE_DIR="/var/tmp/alienware-control"
STEALTH_STATE_FILE="$STATE_DIR/stealth_state.json"
LIGHTING_BACKUP_FILE="$STATE_DIR/lighting_backup.json"
CONFIG_DIR_USER="$HOME/.config/alienware-control"

# CCTK and system paths
CCTK_PATH="/opt/dell/dcc/cctk"
ALIENWARE_WMI_BASE="/sys/devices/platform/alienware-wmi"
ALIENFX_BRIGHTNESS="$ALIENWARE_WMI_BASE/leds/alienware::global_brightness"
ALIENFX_RGB_ZONES="$ALIENWARE_WMI_BASE/rgb_zones"
LIGHTING_CONTROL_STATE="$ALIENWARE_WMI_BASE/rgb_zones/lighting_control_state"

# Create required directories
mkdir -p "$STATE_DIR" "$CONFIG_DIR_USER"
sudo mkdir -p "$STATE_DIR" 2>/dev/null || true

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

# ============================================================================
# STATE MANAGEMENT FUNCTIONS
# ============================================================================

# Check if stealth mode is currently enabled
is_stealth_mode_enabled() {
    if [ -f "$STEALTH_STATE_FILE" ]; then
        local state=$(jq -r '.stealth_enabled // false' "$STEALTH_STATE_FILE" 2>/dev/null)
        [ "$state" = "true" ]
    else
        return 1
    fi
}

# Save current lighting state to backup file
save_lighting_state() {
    log "Saving current lighting state..."
    
    local backup_data="{}"
    local timestamp=$(date -Iseconds)
    
    # Initialize backup structure
    backup_data=$(echo "$backup_data" | jq --arg ts "$timestamp" '.timestamp = $ts')
    backup_data=$(echo "$backup_data" | jq '.alienfx = {}')
    backup_data=$(echo "$backup_data" | jq '.keyboard = {}')
    backup_data=$(echo "$backup_data" | jq '.screen = {}')
    
    # Save AlienFX global brightness
    if [ -f "$ALIENFX_BRIGHTNESS/brightness" ]; then
        local brightness=$(cat "$ALIENFX_BRIGHTNESS/brightness" 2>/dev/null || echo "15")
        backup_data=$(echo "$backup_data" | jq --argjson val "$brightness" '.alienfx.global_brightness = $val')
        info "Saved AlienFX brightness: $brightness"
    fi
    
    # Save RGB zone states
    if [ -d "$ALIENFX_RGB_ZONES" ]; then
        for zone_file in "$ALIENFX_RGB_ZONES"/zone*; do
            if [ -f "$zone_file" ]; then
                local zone_name=$(basename "$zone_file")
                local zone_state=$(cat "$zone_file" 2>/dev/null || echo "red: 0, green: 0, blue: 0")
                
                # Parse RGB values
                local red=$(echo "$zone_state" | grep -o 'red: [0-9]*' | cut -d' ' -f2)
                local green=$(echo "$zone_state" | grep -o 'green: [0-9]*' | cut -d' ' -f2)
                local blue=$(echo "$zone_state" | grep -o 'blue: [0-9]*' | cut -d' ' -f2)
                
                backup_data=$(echo "$backup_data" | jq --arg zone "$zone_name" --argjson r "${red:-0}" --argjson g "${green:-0}" --argjson b "${blue:-0}" '.alienfx.zones[$zone] = {"red": $r, "green": $g, "blue": $b}')
                info "Saved $zone_name: R:$red G:$green B:$blue"
            fi
        done
    fi
    
    # Save keyboard backlight timeouts via CCTK
    if [ -x "$CCTK_PATH" ]; then
        local kbd_ac=$(sudo "$CCTK_PATH" --KbdBacklightTimeoutAc 2>/dev/null | grep -o '=.*' | cut -c2- || echo "Never")
        local kbd_batt=$(sudo "$CCTK_PATH" --KbdBacklightTimeoutBatt 2>/dev/null | grep -o '=.*' | cut -c2- || echo "Never")
        
        backup_data=$(echo "$backup_data" | jq --arg val "$kbd_ac" '.keyboard.timeout_ac = $val')
        backup_data=$(echo "$backup_data" | jq --arg val "$kbd_batt" '.keyboard.timeout_battery = $val')
        info "Saved keyboard backlight - AC: $kbd_ac, Battery: $kbd_batt"
    fi
    
    # Save screen brightness settings
    if [ -x "$CCTK_PATH" ]; then
        local brightness_ac=$(sudo "$CCTK_PATH" --BrightnessAc 2>/dev/null | grep -o '=.*' | cut -c2- 2>/dev/null || echo "")
        local brightness_batt=$(sudo "$CCTK_PATH" --BrightnessBattery 2>/dev/null | grep -o '=.*' | cut -c2- 2>/dev/null || echo "")
        
        if [ -n "$brightness_ac" ]; then
            backup_data=$(echo "$backup_data" | jq --argjson val "$brightness_ac" '.screen.brightness_ac = $val')
            info "Saved screen brightness AC: $brightness_ac"
        fi
        if [ -n "$brightness_batt" ]; then
            backup_data=$(echo "$backup_data" | jq --argjson val "$brightness_batt" '.screen.brightness_battery = $val')
            info "Saved screen brightness Battery: $brightness_batt"
        fi
    fi
    
    # Write backup to file
    echo "$backup_data" | sudo tee "$LIGHTING_BACKUP_FILE" > /dev/null
    success "Lighting state saved to $LIGHTING_BACKUP_FILE"
}

# Restore lighting state from backup file
restore_lighting_state() {
    if [ ! -f "$LIGHTING_BACKUP_FILE" ]; then
        error "No lighting backup found at $LIGHTING_BACKUP_FILE"
        return 1
    fi
    
    log "Restoring lighting state..."
    
    # First, restore the lighting control state to 'running' to enable lighting
    if [ -f "$LIGHTING_CONTROL_STATE" ]; then
        echo "running" | sudo tee "$LIGHTING_CONTROL_STATE" > /dev/null
        info "Set lighting control state to 'running' (logo and back lighting enabled)"
        success "AlienFX logo and back lighting turned on via proper control"
    else
        warning "Lighting control state file not found: $LIGHTING_CONTROL_STATE"
    fi
    
    # Restore AlienFX global brightness
    local brightness=$(jq -r '.alienfx.global_brightness // 15' "$LIGHTING_BACKUP_FILE" 2>/dev/null)
    if [ -f "$ALIENFX_BRIGHTNESS/brightness" ] && [ "$brightness" != "null" ]; then
        echo "$brightness" | sudo tee "$ALIENFX_BRIGHTNESS/brightness" > /dev/null
        info "Restored AlienFX brightness: $brightness"
    fi
    
    # Restore RGB zones
    if [ -d "$ALIENFX_RGB_ZONES" ]; then
        local zones=$(jq -r '.alienfx.zones // {} | keys[]' "$LIGHTING_BACKUP_FILE" 2>/dev/null)
        for zone in $zones; do
            local red=$(jq -r ".alienfx.zones[\"$zone\"].red // 0" "$LIGHTING_BACKUP_FILE" 2>/dev/null)
            local green=$(jq -r ".alienfx.zones[\"$zone\"].green // 0" "$LIGHTING_BACKUP_FILE" 2>/dev/null)
            local blue=$(jq -r ".alienfx.zones[\"$zone\"].blue // 0" "$LIGHTING_BACKUP_FILE" 2>/dev/null)
            
            if [ -f "$ALIENFX_RGB_ZONES/$zone" ]; then
                echo "red: $red, green: $green, blue: $blue" | sudo tee "$ALIENFX_RGB_ZONES/$zone" > /dev/null
                info "Restored $zone: R:$red G:$green B:$blue"
            fi
        done
    fi
    
    # Restore keyboard backlight timeouts
    if [ -x "$CCTK_PATH" ]; then
        local kbd_ac=$(jq -r '.keyboard.timeout_ac // "Never"' "$LIGHTING_BACKUP_FILE" 2>/dev/null)
        local kbd_batt=$(jq -r '.keyboard.timeout_battery // "Never"' "$LIGHTING_BACKUP_FILE" 2>/dev/null)
        
        if [ "$kbd_ac" != "null" ]; then
            sudo "$CCTK_PATH" --KbdBacklightTimeoutAc="$kbd_ac" >/dev/null 2>&1
            info "Restored keyboard backlight AC timeout: $kbd_ac"
        fi
        if [ "$kbd_batt" != "null" ]; then
            sudo "$CCTK_PATH" --KbdBacklightTimeoutBatt="$kbd_batt" >/dev/null 2>&1
            info "Restored keyboard backlight battery timeout: $kbd_batt"
        fi
    fi
    
    # Restore screen brightness
    if [ -x "$CCTK_PATH" ]; then
        local brightness_ac=$(jq -r '.screen.brightness_ac // null' "$LIGHTING_BACKUP_FILE" 2>/dev/null)
        local brightness_batt=$(jq -r '.screen.brightness_battery // null' "$LIGHTING_BACKUP_FILE" 2>/dev/null)
        
        if [ "$brightness_ac" != "null" ] && [ -n "$brightness_ac" ]; then
            sudo "$CCTK_PATH" --BrightnessAc="$brightness_ac" >/dev/null 2>&1
            info "Restored screen brightness AC: $brightness_ac"
        fi
        if [ "$brightness_batt" != "null" ] && [ -n "$brightness_batt" ]; then
            sudo "$CCTK_PATH" --BrightnessBattery="$brightness_batt" >/dev/null 2>&1
            info "Restored screen brightness Battery: $brightness_batt"
        fi
    fi
    
    success "Lighting state restored successfully"
}

# Update stealth mode state
update_stealth_state() {
    local enabled="$1"
    local timestamp=$(date -Iseconds)
    
    local state_data="{}"
    state_data=$(echo "$state_data" | jq --arg ts "$timestamp" '.timestamp = $ts')
    state_data=$(echo "$state_data" | jq --arg enabled "$enabled" '.stealth_enabled = ($enabled == "true")')
    
    echo "$state_data" | sudo tee "$STEALTH_STATE_FILE" > /dev/null
}

# ============================================================================
# LIGHTING CONTROL FUNCTIONS
# ============================================================================

# Apply stealth mode lighting settings
apply_stealth_lighting() {
    log "Applying stealth mode lighting settings..."
    
    # Set AlienFX global brightness to 0 - this actually works to disable illumination
    if [ -f "$ALIENFX_BRIGHTNESS/brightness" ]; then
        echo "0" | sudo tee "$ALIENFX_BRIGHTNESS/brightness" > /dev/null
        info "Set AlienFX global brightness to 0 (all AlienFX lighting disabled)"
        success "AlienFX logo and back lighting turned off"
    else
        warning "AlienFX brightness control not found: $ALIENFX_BRIGHTNESS/brightness"
    fi
    
    # Set RGB zones to 0 as well for completeness
    if [ -d "$ALIENFX_RGB_ZONES" ]; then
        for zone_file in "$ALIENFX_RGB_ZONES"/zone*; do
            if [ -f "$zone_file" ]; then
                local zone_name=$(basename "$zone_file")
                echo "red: 0, green: 0, blue: 0" | sudo tee "$zone_file" > /dev/null 2>&1
                info "Set $zone_name RGB to 0"
            fi
        done
    fi
    
    # Reduce keyboard backlight timeout to minimize keyboard lighting on keypress
    if [ -x "$CCTK_PATH" ]; then
        sudo "$CCTK_PATH" --KbdBacklightTimeoutAc=5s >/dev/null 2>&1
        sudo "$CCTK_PATH" --KbdBacklightTimeoutBatt=5s >/dev/null 2>&1
        info "Reduced keyboard backlight timeout to 5 seconds (minimizes keypress lighting)"
    fi
    
    # Note: This approach turns off AlienFX lighting but keyboard may still light briefly on keypress
    info "Stealth mode: AlienFX lighting disabled, keyboard timeout reduced"
    info "Keyboard will briefly light on keypress but timeout after 5 seconds"
    
    success "Stealth mode lighting applied"
}

# ============================================================================
# MAIN STEALTH MODE FUNCTIONS
# ============================================================================

# Enable stealth mode
enable_stealth_mode() {
    if is_stealth_mode_enabled; then
        warning "Stealth mode is already enabled"
        return 0
    fi
    
    echo -e "${PURPLE}🥷 Enabling Alienware Stealth Mode${NC}"
    echo "=================================="
    
    # Save current lighting state
    save_lighting_state
    
    # Apply stealth lighting settings
    apply_stealth_lighting
    
    # Update stealth state
    update_stealth_state "true"
    
    echo ""
    success "🥷 Stealth mode enabled successfully!"
    info "Your lighting settings have been saved and can be restored with: $(basename $0) disable"
    echo ""
}

# Disable stealth mode
disable_stealth_mode() {
    if ! is_stealth_mode_enabled; then
        warning "Stealth mode is not currently enabled"
        return 0
    fi
    
    echo -e "${CYAN}🌟 Disabling Alienware Stealth Mode${NC}"
    echo "==================================="
    
    # Restore previous lighting state
    restore_lighting_state
    
    # Update stealth state
    update_stealth_state "false"
    
    echo ""
    success "🌟 Stealth mode disabled - lighting restored!"
    echo ""
}

# Toggle stealth mode
toggle_stealth_mode() {
    if is_stealth_mode_enabled; then
        disable_stealth_mode
    else
        enable_stealth_mode
    fi
}

# Show stealth mode status
show_stealth_status() {
    local is_enabled=$(is_stealth_mode_enabled && echo "true" || echo "false")
    local last_change=""
    
    if [ -f "$STEALTH_STATE_FILE" ]; then
        last_change=$(jq -r '.timestamp // "unknown"' "$STEALTH_STATE_FILE" 2>/dev/null)
    fi
    
    echo -e "${PURPLE}╔═══════════════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${PURPLE}║${NC}                    ${CYAN}🥷 ALIENWARE STEALTH MODE STATUS${NC}                    ${PURPLE}║${NC}"
    echo -e "${PURPLE}╠═══════════════════════════════════════════════════════════════════════════╣${NC}"
    
    if [ "$is_enabled" = "true" ]; then
        echo -e "${PURPLE}║${NC} Status: ${GREEN}🥷 STEALTH MODE ENABLED${NC}                                        ${PURPLE}║${NC}"
        echo -e "${PURPLE}║${NC} Description: Logo/back lighting suspended, keyboard timeout reduced      ${PURPLE}║${NC}"
    else
        echo -e "${PURPLE}║${NC} Status: ${YELLOW}🌟 NORMAL MODE (Stealth Disabled)${NC}                           ${PURPLE}║${NC}"
        echo -e "${PURPLE}║${NC} Description: Normal lighting configuration active                        ${PURPLE}║${NC}"
    fi
    
    if [ -n "$last_change" ] && [ "$last_change" != "unknown" ]; then
        echo -e "${PURPLE}║${NC} Last changed: $last_change                                        ${PURPLE}║${NC}"
    fi
    
    echo -e "${PURPLE}╠═══════════════════════════════════════════════════════════════════════════╣${NC}"
    echo -e "${PURPLE}║${NC} ${YELLOW}Available Controls:${NC}                                                  ${PURPLE}║${NC}"
    
    # Show available lighting controls
    if [ -f "$LIGHTING_CONTROL_STATE" ]; then
        local lighting_state=$(cat "$LIGHTING_CONTROL_STATE" 2>/dev/null || echo "N/A")
        local current_state=$(echo "$lighting_state" | grep -o '\[.*\]' | tr -d '[]')
        echo -e "${PURPLE}║${NC}   Lighting Control State: ${CYAN}$current_state${NC} ($lighting_state)            ${PURPLE}║${NC}"
    else
        echo -e "${PURPLE}║${NC}   Lighting Control State: ${RED}Not Available${NC}                            ${PURPLE}║${NC}"
    fi
    
    if [ -f "$ALIENFX_BRIGHTNESS/brightness" ]; then
        local brightness=$(cat "$ALIENFX_BRIGHTNESS/brightness" 2>/dev/null || echo "N/A")
        echo -e "${PURPLE}║${NC}   AlienFX Global Brightness: ${CYAN}$brightness/15${NC}                              ${PURPLE}║${NC}"
    else
        echo -e "${PURPLE}║${NC}   AlienFX Global Brightness: ${RED}Not Available${NC}                           ${PURPLE}║${NC}"
    fi
    
    if [ -d "$ALIENFX_RGB_ZONES" ]; then
        local zone_count=$(find "$ALIENFX_RGB_ZONES" -name "zone*" -type f | wc -l)
        echo -e "${PURPLE}║${NC}   AlienFX RGB Zones: ${CYAN}$zone_count zones detected${NC}                         ${PURPLE}║${NC}"
    else
        echo -e "${PURPLE}║${NC}   AlienFX RGB Zones: ${RED}Not Available${NC}                                ${PURPLE}║${NC}"
    fi
    
    if [ -x "$CCTK_PATH" ]; then
        echo -e "${PURPLE}║${NC}   CCTK Controls: ${GREEN}✅ Available${NC}                                       ${PURPLE}║${NC}"
    else
        echo -e "${PURPLE}║${NC}   CCTK Controls: ${RED}❌ Not Available${NC}                                  ${PURPLE}║${NC}"
    fi
    
    echo -e "${PURPLE}╚═══════════════════════════════════════════════════════════════════════════╝${NC}"
    
    if [ -f "$LIGHTING_BACKUP_FILE" ]; then
        local backup_time=$(jq -r '.timestamp // "unknown"' "$LIGHTING_BACKUP_FILE" 2>/dev/null)
        info "Lighting backup available from: $backup_time"
    fi
    
    echo ""
    echo -e "${YELLOW}Usage:${NC}"
    echo "  $(basename $0) enable    - Enable stealth mode"
    echo "  $(basename $0) disable   - Disable stealth mode and restore lighting"
    echo "  $(basename $0) toggle    - Toggle stealth mode on/off"
    echo "  $(basename $0) status    - Show this status information"
}

# ============================================================================
# HELP AND MAIN PROCESSING
# ============================================================================

show_help() {
    echo -e "${CYAN}🥷 Alienware Stealth Mode Control v${VERSION}${NC}"
    echo "=========================================="
    echo ""
    echo "DESCRIPTION:"
    echo "  Controls stealth mode for Alienware laptops by managing lighting"
    echo "  while preserving the original lighting state for restoration."
    echo ""
    echo "USAGE:"
    echo "  $(basename $0) <command>"
    echo ""
    echo "COMMANDS:"
    echo "  enable     Enable stealth mode (save current state, minimize lighting)"
    echo "  disable    Disable stealth mode (restore previous lighting state)"
    echo "  toggle     Toggle stealth mode on/off"
    echo "  status     Show current stealth mode status and available controls"
    echo "  help       Show this help information"
    echo ""
    echo "FEATURES:"
    echo "  • Saves and restores AlienFX global brightness settings"
    echo "  • Controls AlienFX RGB zone lighting (logo, keyboard zones)"
    echo "  • Manages keyboard backlight timeout settings via CCTK"
    echo "  • Optional screen brightness reduction (disabled by default)"
    echo "  • JSON-based state management for reliable operation"
    echo ""
    echo "EXAMPLES:"
    echo "  $(basename $0) enable     # Enter stealth mode"
    echo "  $(basename $0) disable    # Exit stealth mode"
    echo "  $(basename $0) toggle     # Toggle stealth mode"
    echo ""
    echo "STATE FILES:"
    echo "  Stealth state: $STEALTH_STATE_FILE"
    echo "  Lighting backup: $LIGHTING_BACKUP_FILE"
    echo ""
}

# Check dependencies
check_dependencies() {
    local missing_deps=()
    
    if ! command -v jq > /dev/null 2>&1; then
        missing_deps+=("jq")
    fi
    
    if [ ${#missing_deps[@]} -gt 0 ]; then
        error "Missing required dependencies: ${missing_deps[*]}"
        echo "Please install missing packages:"
        echo "  Fedora: sudo dnf install ${missing_deps[*]}"
        echo "  Ubuntu: sudo apt install ${missing_deps[*]}"
        return 1
    fi
    
    return 0
}

# Main script logic
main() {
    # Check dependencies
    if ! check_dependencies; then
        exit 1
    fi
    
    # Handle command
    case "${1:-status}" in
        "enable"|"on")
            enable_stealth_mode
            ;;
        "disable"|"off")
            disable_stealth_mode
            ;;
        "toggle")
            toggle_stealth_mode
            ;;
        "status"|"")
            show_stealth_status
            ;;
        "help"|"-h"|"--help")
            show_help
            ;;
        *)
            error "Unknown command: $1"
            echo ""
            show_help
            exit 1
            ;;
    esac
}

# Run main function with all arguments
main "$@"
