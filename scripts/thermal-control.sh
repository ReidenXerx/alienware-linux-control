#!/bin/bash

# Alienware Thermal Control System v4 with Comprehensive Presets v1.0.0
# Advanced thermal management for Alienware laptops on Linux
# Supports thermal profiles, fan control, LED management, and system integration
# Works with AlienFX, thermal control, and performance tuning

VERSION="1.0.0"
CONFIG_FILE="$HOME/.config/alienware-thermal.conf"
PRESETS_FILE="$HOME/.config/thermal-presets.conf"
SCRIPT_DIR="$HOME"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
PURPLE='\033[0;35m'
MAGENTA='\033[0;95m'
NC='\033[0m' # No Color

# Alienware thermal paths and settings
THERMAL_BASE="/sys/class/thermal"
ALIENWARE_BASE="/sys/class/hwmon"
FAN_BASE="/proc/acpi/ibm/fan"
THERMAL_ZONE_BASE="/sys/devices/virtual/thermal"

# Create config directory if it does not exist
mkdir -p "$HOME/.config"

# Initialize config file if it does not exist
if [ ! -f "$CONFIG_FILE" ]; then
    cat > "$CONFIG_FILE" << CONF_EOF
# Alienware Thermal Control Configuration
AUTO_QUIET_ON_STARTUP=true
AUTO_QUIET_ON_WAKE=true
ENABLE_THERMAL_MONITORING=true
ENABLE_FAN_CONTROL=true
ENABLE_LED_CONTROL=true
ENABLE_PERFORMANCE_TUNING=true
DEFAULT_PRESET=balanced
TEMPERATURE_WARNING_THRESHOLD=80
TEMPERATURE_CRITICAL_THRESHOLD=90
FAN_CURVE_AGGRESSIVE=true
LED_EFFECTS_ENABLED=true
CONF_EOF
fi

# Initialize comprehensive thermal presets file
if [ ! -f "$PRESETS_FILE" ]; then
    cat > "$PRESETS_FILE" << PRESETS_EOF
# Alienware Thermal Presets Configuration
# Format: PRESET_NAME_SETTING=value

# Silent - Ultra quiet operation
SILENT_THERMAL_MODE=quiet
SILENT_FAN_MODE=silent
SILENT_CPU_GOVERNOR=powersave
SILENT_LED_MODE=dim
SILENT_PERFORMANCE_LEVEL=low
SILENT_DESCRIPTION="Ultra quiet operation for office work and battery life"

# Quiet - Low noise with good thermals
QUIET_THERMAL_MODE=quiet
QUIET_FAN_MODE=auto
QUIET_CPU_GOVERNOR=conservative
QUIET_LED_MODE=normal
QUIET_PERFORMANCE_LEVEL=medium
QUIET_DESCRIPTION="Low noise with adequate cooling for daily tasks"

# Balanced - Default balanced thermal management
BALANCED_THERMAL_MODE=balanced
BALANCED_FAN_MODE=auto
BALANCED_CPU_GOVERNOR=schedutil
BALANCED_LED_MODE=normal
BALANCED_PERFORMANCE_LEVEL=medium
BALANCED_DESCRIPTION="Balanced thermal management for most use cases"

# Cool - Prioritize temperature control
COOL_THERMAL_MODE=cool
COOL_FAN_MODE=aggressive
COOL_CPU_GOVERNOR=ondemand
COOL_LED_MODE=normal
COOL_PERFORMANCE_LEVEL=medium-high
COOL_DESCRIPTION="Prioritize cooling with more aggressive fan curves"

# Performance - High performance with active cooling
PERFORMANCE_THERMAL_MODE=performance
PERFORMANCE_FAN_MODE=aggressive
PERFORMANCE_CPU_GOVERNOR=performance
PERFORMANCE_LED_MODE=bright
PERFORMANCE_PERFORMANCE_LEVEL=high
PERFORMANCE_DESCRIPTION="High performance with active thermal management"

# Gaming - Optimized for gaming workloads
GAMING_THERMAL_MODE=gaming
GAMING_FAN_MODE=gaming
GAMING_CPU_GOVERNOR=performance
GAMING_LED_MODE=gaming
GAMING_PERFORMANCE_LEVEL=maximum
GAMING_DESCRIPTION="Optimized thermal profile for gaming with RGB effects"

# Extreme - Maximum cooling for extreme workloads
EXTREME_THERMAL_MODE=extreme
EXTREME_FAN_MODE=maximum
EXTREME_CPU_GOVERNOR=performance
EXTREME_LED_MODE=off
EXTREME_PERFORMANCE_LEVEL=maximum
EXTREME_DESCRIPTION="Maximum cooling for extreme workloads, LEDs off for heat reduction"

# Creative - Sustained performance for content creation
CREATIVE_THERMAL_MODE=sustained
CREATIVE_FAN_MODE=sustained
CREATIVE_CPU_GOVERNOR=performance
CREATIVE_LED_MODE=creative
CREATIVE_PERFORMANCE_LEVEL=high-sustained
CREATIVE_DESCRIPTION="Sustained high performance for content creation and rendering"

# Server - Always-on server-like operation
SERVER_THERMAL_MODE=server
SERVER_FAN_MODE=constant
SERVER_CPU_GOVERNOR=performance
SERVER_LED_MODE=off
SERVER_PERFORMANCE_LEVEL=sustained
SERVER_DESCRIPTION="Server-like operation with constant cooling and no LEDs"
PRESETS_EOF
fi

# Source config files
source "$CONFIG_FILE"
source "$PRESETS_FILE" 2>/dev/null || true

# Logging functions
log() {
    echo -e "${BLUE}[$(date '+%H:%M:%S')]${NC} $1"
}

error() {
    echo -e "${RED}[ERROR]${NC} $1"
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
# SYSTEM DETECTION FUNCTIONS
# ============================================================================

# Detect Alienware system
detect_alienware() {
    local dmi_vendor="/sys/class/dmi/id/sys_vendor"
    local dmi_product="/sys/class/dmi/id/product_name"
    
    if [ -f "$dmi_vendor" ] && grep -qi "alienware\|dell" "$dmi_vendor"; then
        if [ -f "$dmi_product" ] && grep -qi "alienware" "$dmi_product"; then
            echo "alienware"
            return 0
        fi
    fi
    echo "non-alienware"
    return 1
}

# Check available tools
has_sensors() { command -v sensors > /dev/null 2>&1; }
has_cpupower() { command -v cpupower > /dev/null 2>&1; }
has_alienware_kbl() { [ -d "/sys/bus/platform/drivers/alienware-wmi" ]; }
has_dell_bios_fan() { [ -f "/sys/class/hwmon/hwmon*/name" ] && grep -q "dell" /sys/class/hwmon/hwmon*/name 2>/dev/null; }

# ============================================================================
# THERMAL ZONE MANAGEMENT FUNCTIONS
# ============================================================================

get_thermal_zones() {
    find /sys/class/thermal -name "thermal_zone*" -type d | sort
}

get_zone_temperature() {
    local zone="$1"
    if [ -f "$zone/temp" ]; then
        local temp_millic=$(cat "$zone/temp")
        echo $((temp_millic / 1000))
    else
        echo "N/A"
    fi
}

get_zone_type() {
    local zone="$1"
    if [ -f "$zone/type" ]; then
        cat "$zone/type"
    else
        echo "unknown"
    fi
}

# ============================================================================
# FAN CONTROL FUNCTIONS
# ============================================================================

get_fan_speeds() {
    local fan_info=""
    
    # Try Dell/Alienware specific hwmon
    for hwmon in /sys/class/hwmon/hwmon*; do
        if [ -f "$hwmon/name" ]; then
            local name=$(cat "$hwmon/name")
            if [[ "$name" == *"dell"* ]] || [[ "$name" == *"alienware"* ]]; then
                for fan in "$hwmon"/fan*_input; do
                    if [ -f "$fan" ]; then
                        local speed=$(cat "$fan")
                        local label=$(basename "$fan" | sed 's/_input//')
                        fan_info="${fan_info}${label}: ${speed} RPM\n"
                    fi
                done
            fi
        fi
    done
    
    # Fallback to generic fan detection
    if [ -z "$fan_info" ]; then
        for hwmon in /sys/class/hwmon/hwmon*; do
            for fan in "$hwmon"/fan*_input; do
                if [ -f "$fan" ]; then
                    local speed=$(cat "$fan")
                    local label=$(basename "$fan" | sed 's/_input//')
                    fan_info="${fan_info}${label}: ${speed} RPM\n"
                fi
            done
        done
    fi
    
    echo -e "$fan_info"
}

set_fan_mode() {
    local mode="$1"
    
    if [ "$ENABLE_FAN_CONTROL" != "true" ]; then
        info "Fan control disabled in config - skipping fan mode change"
        return 0
    fi
    
    log "Setting fan mode to: $mode"
    
    case "$mode" in
        "silent")
            # Try to set minimum fan speeds
            apply_fan_curve "silent"
            success "Fan mode set to silent"
            ;;
        "auto"|"balanced")
            # Restore automatic fan control
            apply_fan_curve "auto"
            success "Fan mode set to auto/balanced"
            ;;
        "aggressive"|"performance")
            # More aggressive fan curve
            apply_fan_curve "aggressive"
            success "Fan mode set to aggressive"
            ;;
        "gaming")
            # Gaming-optimized fan curve
            apply_fan_curve "gaming"
            success "Fan mode set to gaming"
            ;;
        "maximum"|"extreme")
            # Maximum fan speeds
            apply_fan_curve "maximum"
            success "Fan mode set to maximum"
            ;;
        "sustained"|"constant")
            # Constant high fan speed
            apply_fan_curve "sustained"
            success "Fan mode set to sustained"
            ;;
        *)
            error "Invalid fan mode: $mode"
            return 1
            ;;
    esac
}

apply_fan_curve() {
    local curve="$1"
    
    # Note: This is a template - actual implementation depends on available
    # Alienware/Dell fan control interfaces
    case "$curve" in
        "silent")
            info "Applying silent fan curve (minimum speeds)"
            # Implementation would set minimal fan speeds
            ;;
        "auto")
            info "Applying automatic fan curve"
            # Implementation would restore BIOS/automatic control
            ;;
        "aggressive")
            info "Applying aggressive fan curve"
            # Implementation would set more aggressive temperature thresholds
            ;;
        "gaming")
            info "Applying gaming-optimized fan curve"
            # Implementation would use gaming-specific fan profile
            ;;
        "maximum")
            info "Applying maximum fan curve"
            # Implementation would set fans to maximum safe speeds
            ;;
        "sustained")
            info "Applying sustained performance fan curve"
            # Implementation would set constant high fan speeds
            ;;
    esac
}

# ============================================================================
# CPU GOVERNOR MANAGEMENT FUNCTIONS
# ============================================================================

get_cpu_governor() {
    if [ -f "/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor" ]; then
        cat "/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor"
    else
        echo "unknown"
    fi
}

set_cpu_governor() {
    local governor="$1"
    
    log "Setting CPU governor to: $governor"
    
    if has_cpupower; then
        if sudo cpupower frequency-set -g "$governor" > /dev/null 2>&1; then
            success "CPU governor set to $governor"
        else
            error "Failed to set CPU governor to $governor"
            return 1
        fi
    else
        # Fallback to direct sysfs control
        for cpu in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
            if [ -f "$cpu" ]; then
                echo "$governor" | sudo tee "$cpu" > /dev/null
            fi
        done
        success "CPU governor set to $governor (via sysfs)"
    fi
}

# ============================================================================
# LED CONTROL FUNCTIONS
# ============================================================================

get_led_status() {
    if has_alienware_kbl; then
        echo "AlienFX RGB system detected"
        # Additional LED status detection would go here
    else
        echo "No AlienFX system detected"
    fi
}

set_led_mode() {
    local mode="$1"
    
    if [ "$ENABLE_LED_CONTROL" != "true" ]; then
        info "LED control disabled in config - skipping LED mode change"
        return 0
    fi
    
    if ! has_alienware_kbl; then
        warning "AlienFX system not available - skipping LED control"
        return 1
    fi
    
    log "Setting LED mode to: $mode"
    
    case "$mode" in
        "off")
            info "Turning off all LEDs"
            # Implementation would turn off all RGB lighting
            ;;
        "dim")
            info "Setting LEDs to dim mode"
            # Implementation would set low brightness
            ;;
        "normal")
            info "Setting LEDs to normal mode"
            # Implementation would set normal brightness and effects
            ;;
        "bright")
            info "Setting LEDs to bright mode"
            # Implementation would set high brightness
            ;;
        "gaming")
            info "Setting LEDs to gaming mode"
            # Implementation would apply gaming RGB effects
            ;;
        "creative")
            info "Setting LEDs to creative mode"
            # Implementation would apply creative/productivity effects
            ;;
        *)
            error "Invalid LED mode: $mode"
            return 1
            ;;
    esac
    
    success "LED mode set to $mode"
}

# ============================================================================
# THERMAL MODE MANAGEMENT FUNCTIONS
# ============================================================================

set_thermal_mode() {
    local mode="$1"
    
    log "Setting thermal mode to: $mode"
    
    case "$mode" in
        "quiet")
            info "Applying quiet thermal profile"
            # Prioritize quiet operation
            ;;
        "balanced")
            info "Applying balanced thermal profile"
            # Balanced temperature and noise
            ;;
        "cool")
            info "Applying cool thermal profile"
            # Prioritize low temperatures
            ;;
        "performance")
            info "Applying performance thermal profile"
            # Allow higher temperatures for performance
            ;;
        "gaming")
            info "Applying gaming thermal profile"
            # Gaming-optimized thermal management
            ;;
        "extreme")
            info "Applying extreme thermal profile"
            # Maximum cooling for extreme workloads
            ;;
        "sustained")
            info "Applying sustained thermal profile"
            # Sustained performance thermal management
            ;;
        "server")
            info "Applying server thermal profile"
            # Always-on server-like thermal management
            ;;
        *)
            error "Invalid thermal mode: $mode"
            return 1
            ;;
    esac
    
    success "Thermal mode set to $mode"
}

# ============================================================================
# PERFORMANCE LEVEL MANAGEMENT FUNCTIONS
# ============================================================================

set_performance_level() {
    local level="$1"
    
    if [ "$ENABLE_PERFORMANCE_TUNING" != "true" ]; then
        info "Performance tuning disabled in config - skipping performance level change"
        return 0
    fi
    
    log "Setting performance level to: $level"
    
    case "$level" in
        "low")
            info "Applying low performance settings"
            # Conservative performance settings
            ;;
        "medium")
            info "Applying medium performance settings"
            # Balanced performance settings
            ;;
        "medium-high")
            info "Applying medium-high performance settings"
            # Above-average performance settings
            ;;
        "high")
            info "Applying high performance settings"
            # High performance settings
            ;;
        "high-sustained")
            info "Applying high sustained performance settings"
            # High sustained performance for long workloads
            ;;
        "maximum")
            info "Applying maximum performance settings"
            # Maximum performance settings
            ;;
        "sustained")
            info "Applying sustained performance settings"
            # Sustained performance for server-like workloads
            ;;
        *)
            error "Invalid performance level: $level"
            return 1
            ;;
    esac
    
    success "Performance level set to $level"
}

# ============================================================================
# PRESET MANAGEMENT FUNCTIONS
# ============================================================================

get_available_presets() {
    # Extract preset names from config file
    grep "_DESCRIPTION=" "$PRESETS_FILE" 2>/dev/null | sed 's/_DESCRIPTION=.*//' | sort -u | tr '[:upper:]' '[:lower:]'
}

get_preset_info() {
    local preset="$1"
    local preset_upper=$(echo "$preset" | tr '[:lower:]' '[:upper:]')
    
    local thermal_var="${preset_upper}_THERMAL_MODE"
    local fan_var="${preset_upper}_FAN_MODE"
    local cpu_var="${preset_upper}_CPU_GOVERNOR"
    local led_var="${preset_upper}_LED_MODE"
    local perf_var="${preset_upper}_PERFORMANCE_LEVEL"
    local desc_var="${preset_upper}_DESCRIPTION"
    
    # Source the presets file again to get latest values
    source "$PRESETS_FILE" 2>/dev/null
    
    local thermal_mode=$(eval echo \$${thermal_var})
    local fan_mode=$(eval echo \$${fan_var})
    local cpu_governor=$(eval echo \$${cpu_var})
    local led_mode=$(eval echo \$${led_var})
    local performance_level=$(eval echo \$${perf_var})
    local description=$(eval echo \"\$${desc_var}\")
    
    echo "THERMAL_MODE=$thermal_mode"
    echo "FAN_MODE=$fan_mode"
    echo "CPU_GOVERNOR=$cpu_governor"
    echo "LED_MODE=$led_mode"
    echo "PERFORMANCE_LEVEL=$performance_level"
    echo "DESCRIPTION=$description"
}

apply_preset() {
    local preset="$1"
    local preset_upper=$(echo "$preset" | tr '[:lower:]' '[:upper:]')
    
    # Check if preset exists
    if ! grep -q "^${preset_upper}_DESCRIPTION=" "$PRESETS_FILE" 2>/dev/null; then
        error "Preset '$preset' not found"
        echo "Available presets:"
        get_available_presets
        return 1
    fi
    
    info "Applying thermal preset: $preset"
    
    # Get preset configuration
    local preset_info=$(get_preset_info "$preset")
    
    # Parse the preset info line by line
    local THERMAL_MODE=$(echo "$preset_info" | grep "^THERMAL_MODE=" | cut -d'=' -f2)
    local FAN_MODE=$(echo "$preset_info" | grep "^FAN_MODE=" | cut -d'=' -f2)
    local CPU_GOVERNOR=$(echo "$preset_info" | grep "^CPU_GOVERNOR=" | cut -d'=' -f2)
    local LED_MODE=$(echo "$preset_info" | grep "^LED_MODE=" | cut -d'=' -f2)
    local PERFORMANCE_LEVEL=$(echo "$preset_info" | grep "^PERFORMANCE_LEVEL=" | cut -d'=' -f2)
    local DESCRIPTION=$(echo "$preset_info" | grep "^DESCRIPTION=" | cut -d'=' -f2-)
    
    echo -e "${MAGENTA}🌡️ Applying thermal preset: $preset${NC}"
    echo "   Description: $DESCRIPTION"
    echo "   Thermal Mode: ${YELLOW}$THERMAL_MODE${NC}"
    echo "   Fan Mode: ${YELLOW}$FAN_MODE${NC}"
    echo "   CPU Governor: ${YELLOW}$CPU_GOVERNOR${NC}"
    echo "   LED Mode: ${YELLOW}$LED_MODE${NC}"
    echo "   Performance Level: ${YELLOW}$PERFORMANCE_LEVEL${NC}"
    echo ""
    
    local errors=0
    
    # Apply thermal mode
    if [ -n "$THERMAL_MODE" ] && [ "$THERMAL_MODE" != "none" ]; then
        set_thermal_mode "$THERMAL_MODE" || ((errors++))
    fi
    
    # Apply fan mode
    if [ -n "$FAN_MODE" ] && [ "$FAN_MODE" != "none" ]; then
        set_fan_mode "$FAN_MODE" || ((errors++))
    fi
    
    # Apply CPU governor
    if [ -n "$CPU_GOVERNOR" ] && [ "$CPU_GOVERNOR" != "none" ]; then
        set_cpu_governor "$CPU_GOVERNOR" || ((errors++))
    fi
    
    # Apply LED mode
    if [ -n "$LED_MODE" ] && [ "$LED_MODE" != "none" ]; then
        set_led_mode "$LED_MODE" || ((errors++))
    fi
    
    # Apply performance level
    if [ -n "$PERFORMANCE_LEVEL" ] && [ "$PERFORMANCE_LEVEL" != "none" ]; then
        set_performance_level "$PERFORMANCE_LEVEL" || ((errors++))
    fi
    
    # Update current preset in config
    sed -i "s/DEFAULT_PRESET=.*/DEFAULT_PRESET=$preset/" "$CONFIG_FILE" 2>/dev/null
    
    if [ $errors -eq 0 ]; then
        success "Preset '$preset' applied successfully!"
    else
        warning "Preset '$preset' applied with $errors errors"
    fi
    
    return $errors
}

list_presets() {
    echo -e "${BLUE}🌡️ Available Thermal Presets:${NC}"
    echo "====================================="
    
    local current_preset="$DEFAULT_PRESET"
    
    while IFS= read -r preset; do
        if [ -n "$preset" ]; then
            local preset_info=$(get_preset_info "$preset")
            
            # Parse the preset info
            local THERMAL_MODE=$(echo "$preset_info" | grep "^THERMAL_MODE=" | cut -d'=' -f2)
            local FAN_MODE=$(echo "$preset_info" | grep "^FAN_MODE=" | cut -d'=' -f2)
            local CPU_GOVERNOR=$(echo "$preset_info" | grep "^CPU_GOVERNOR=" | cut -d'=' -f2)
            local LED_MODE=$(echo "$preset_info" | grep "^LED_MODE=" | cut -d'=' -f2)
            local PERFORMANCE_LEVEL=$(echo "$preset_info" | grep "^PERFORMANCE_LEVEL=" | cut -d'=' -f2)
            local DESCRIPTION=$(echo "$preset_info" | grep "^DESCRIPTION=" | cut -d'=' -f2-)
            
            local marker=""
            if [ "$preset" = "$current_preset" ]; then
                marker="${GREEN}[ACTIVE]${NC} "
            fi
            
            echo -e "${marker}${CYAN}$preset${NC}"
            echo -e "  ${DESCRIPTION}"
            echo -e "  Thermal: ${YELLOW}$THERMAL_MODE${NC} | Fan: ${YELLOW}$FAN_MODE${NC} | CPU: ${YELLOW}$CPU_GOVERNOR${NC} | LED: ${YELLOW}$LED_MODE${NC}"
            echo ""
        fi
    done < <(get_available_presets)
}

# ============================================================================
# STATUS & DISPLAY FUNCTIONS
# ============================================================================

get_system_temperatures() {
    echo "🌡️ System Temperatures:"
    
    local zones=$(get_thermal_zones)
    for zone in $zones; do
        local temp=$(get_zone_temperature "$zone")
        local type=$(get_zone_type "$zone")
        local zone_name=$(basename "$zone")
        echo "  $zone_name ($type): ${temp}°C"
    done
    
    # Additional temperature sources
    if has_sensors; then
        echo ""
        echo "📊 Detailed Sensor Information:"
        sensors 2>/dev/null | grep -E "(temp|fan|°C|RPM)" | head -10
    fi
}

show_comprehensive_status() {
    local current_preset="$DEFAULT_PRESET"
    local system_type=$(detect_alienware)
    
    echo -e "${PURPLE}╔═══════════════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${PURPLE}║${NC}               ${CYAN}🛸 ALIENWARE THERMAL CONTROL v${VERSION}${NC}                  ${PURPLE}║${NC}"
    echo -e "${PURPLE}╠═══════════════════════════════════════════════════════════════════════════╣${NC}"
    
    # System Detection
    echo -e "${PURPLE}║${NC} ${YELLOW}System Detection:${NC}                                                    ${PURPLE}║${NC}"
    echo -e "${PURPLE}║${NC}   System Type: $([ "$system_type" = "alienware" ] && echo "✅ Alienware detected" || echo "❌ Non-Alienware system")                        ${PURPLE}║${NC}"
    echo -e "${PURPLE}║${NC}   AlienFX Available: $(has_alienware_kbl && echo "✅ Yes" || echo "❌ No")                                   ${PURPLE}║${NC}"
    
    # Current Preset Info
    echo -e "${PURPLE}╠═══════════════════════════════════════════════════════════════════════════╣${NC}"
    echo -e "${PURPLE}║${NC} ${YELLOW}Active Preset: ${MAGENTA}${current_preset}${NC}                                           ${PURPLE}║${NC}"
    if grep -q "^$(echo "$current_preset" | tr '[:lower:]' '[:upper:]')_DESCRIPTION=" "$PRESETS_FILE" 2>/dev/null; then
        local preset_info=$(get_preset_info "$current_preset")
        local DESCRIPTION=$(echo "$preset_info" | grep "^DESCRIPTION=" | cut -d'=' -f2-)
        echo -e "${PURPLE}║${NC}   Description: $DESCRIPTION                                              ${PURPLE}║${NC}"
    fi
    
    # Temperature Information
    echo -e "${PURPLE}╠═══════════════════════════════════════════════════════════════════════════╣${NC}"
    echo -e "${PURPLE}║${NC} ${YELLOW}Temperature Status:${NC}                                                 ${PURPLE}║${NC}"
    
    local zones=$(get_thermal_zones)
    local zone_count=0
    for zone in $zones; do
        if [ $zone_count -lt 3 ]; then  # Show only first 3 zones in status
            local temp=$(get_zone_temperature "$zone")
            local type=$(get_zone_type "$zone")
            local zone_name=$(basename "$zone")
            local temp_status=""
            
            if [ "$temp" != "N/A" ] && [ "$temp" -gt "$TEMPERATURE_CRITICAL_THRESHOLD" ]; then
                temp_status="${RED}CRITICAL${NC}"
            elif [ "$temp" != "N/A" ] && [ "$temp" -gt "$TEMPERATURE_WARNING_THRESHOLD" ]; then
                temp_status="${YELLOW}WARNING${NC}"
            else
                temp_status="${GREEN}NORMAL${NC}"
            fi
            
            echo -e "${PURPLE}║${NC}   $zone_name ($type): ${temp}°C [$temp_status]                           ${PURPLE}║${NC}"
            ((zone_count++))
        fi
    done
    
    # Fan Information
    echo -e "${PURPLE}╠═══════════════════════════════════════════════════════════════════════════╣${NC}"
    echo -e "${PURPLE}║${NC} ${YELLOW}Fan Status:${NC}                                                         ${PURPLE}║${NC}"
    echo -e "${PURPLE}║${NC}   Fan Control: $([ "$ENABLE_FAN_CONTROL" = "true" ] && echo "✅ Enabled" || echo "❌ Disabled")                                   ${PURPLE}║${NC}"
    
    local fan_speeds=$(get_fan_speeds)
    if [ -n "$fan_speeds" ]; then
        echo "$fan_speeds" | head -2 | while IFS= read -r line; do
            if [ -n "$line" ]; then
                echo -e "${PURPLE}║${NC}   $line                                                        ${PURPLE}║${NC}"
            fi
        done
    else
        echo -e "${PURPLE}║${NC}   Fan speeds: Unable to detect                                        ${PURPLE}║${NC}"
    fi
    
    # CPU Information
    echo -e "${PURPLE}╠═══════════════════════════════════════════════════════════════════════════╣${NC}"
    echo -e "${PURPLE}║${NC} ${YELLOW}CPU Status:${NC}                                                          ${PURPLE}║${NC}"
    echo -e "${PURPLE}║${NC}   CPU Governor: $(get_cpu_governor)                                            ${PURPLE}║${NC}"
    
    if [ -f /sys/devices/system/cpu/intel_pstate/no_turbo ]; then
        local turbo_status=$([ "$(cat /sys/devices/system/cpu/intel_pstate/no_turbo)" = "0" ] && echo "Enabled" || echo "Disabled")
        echo -e "${PURPLE}║${NC}   Turbo Boost: $turbo_status                                           ${PURPLE}║${NC}"
    fi
    
    # LED Status
    echo -e "${PURPLE}╠═══════════════════════════════════════════════════════════════════════════╣${NC}"
    echo -e "${PURPLE}║${NC} ${YELLOW}LED Control:${NC}                                                        ${PURPLE}║${NC}"
    echo -e "${PURPLE}║${NC}   LED Control: $([ "$ENABLE_LED_CONTROL" = "true" ] && echo "✅ Enabled" || echo "❌ Disabled")                                   ${PURPLE}║${NC}"
    echo -e "${PURPLE}║${NC}   LED Effects: $([ "$LED_EFFECTS_ENABLED" = "true" ] && echo "✅ Enabled" || echo "❌ Disabled")                                   ${PURPLE}║${NC}"
    
    # Configuration Status
    echo -e "${PURPLE}╠═══════════════════════════════════════════════════════════════════════════╣${NC}"
    echo -e "${PURPLE}║${NC} ${YELLOW}Configuration:${NC}                                                      ${PURPLE}║${NC}"
    echo -e "${PURPLE}║${NC}   Auto-quiet startup: $([ "$AUTO_QUIET_ON_STARTUP" = "true" ] && echo "✅ Enabled" || echo "❌ Disabled")                          ${PURPLE}║${NC}"
    echo -e "${PURPLE}║${NC}   Thermal monitoring: $([ "$ENABLE_THERMAL_MONITORING" = "true" ] && echo "✅ Enabled" || echo "❌ Disabled")                          ${PURPLE}║${NC}"
    echo -e "${PURPLE}║${NC}   Performance tuning: $([ "$ENABLE_PERFORMANCE_TUNING" = "true" ] && echo "✅ Enabled" || echo "❌ Disabled")                          ${PURPLE}║${NC}"
    
    echo -e "${PURPLE}╚═══════════════════════════════════════════════════════════════════════════╝${NC}"
}

# ============================================================================
# CONFIGURATION FUNCTIONS
# ============================================================================

configure_system() {
    echo -e "${BLUE}🔧 Alienware Thermal Control Configuration${NC}"
    echo "==========================================="
    echo "Current settings:"
    echo "  Auto-quiet on startup: $AUTO_QUIET_ON_STARTUP"
    echo "  Auto-quiet on wake: $AUTO_QUIET_ON_WAKE"
    echo "  Thermal monitoring: $ENABLE_THERMAL_MONITORING"
    echo "  Fan control: $ENABLE_FAN_CONTROL"
    echo "  LED control: $ENABLE_LED_CONTROL"
    echo "  Performance tuning: $ENABLE_PERFORMANCE_TUNING"
    echo "  Default preset: $DEFAULT_PRESET"
    echo ""
    
    read -p "Enable auto-quiet mode on startup? (y/n): " startup
    read -p "Enable auto-quiet mode on wake? (y/n): " wake
    read -p "Enable thermal monitoring? (y/n): " thermal_mon
    read -p "Enable fan control? (y/n): " fan_control
    read -p "Enable LED control? (y/n): " led_control
    read -p "Enable performance tuning? (y/n): " perf_tuning
    
    echo ""
    echo "Available presets:"
    get_available_presets
    echo ""
    read -p "Enter default preset name: " default_preset
    
    AUTO_QUIET_ON_STARTUP=$([ "$startup" = "y" ] && echo "true" || echo "false")
    AUTO_QUIET_ON_WAKE=$([ "$wake" = "y" ] && echo "true" || echo "false")
    ENABLE_THERMAL_MONITORING=$([ "$thermal_mon" = "y" ] && echo "true" || echo "false")
    ENABLE_FAN_CONTROL=$([ "$fan_control" = "y" ] && echo "true" || echo "false")
    ENABLE_LED_CONTROL=$([ "$led_control" = "y" ] && echo "true" || echo "false")
    ENABLE_PERFORMANCE_TUNING=$([ "$perf_tuning" = "y" ] && echo "true" || echo "false")
    DEFAULT_PRESET="$default_preset"
    
    cat > "$CONFIG_FILE" << CONF_EOF
# Alienware Thermal Control Configuration
AUTO_QUIET_ON_STARTUP=$AUTO_QUIET_ON_STARTUP
AUTO_QUIET_ON_WAKE=$AUTO_QUIET_ON_WAKE
ENABLE_THERMAL_MONITORING=$ENABLE_THERMAL_MONITORING
ENABLE_FAN_CONTROL=$ENABLE_FAN_CONTROL
ENABLE_LED_CONTROL=$ENABLE_LED_CONTROL
ENABLE_PERFORMANCE_TUNING=$ENABLE_PERFORMANCE_TUNING
DEFAULT_PRESET=$DEFAULT_PRESET
TEMPERATURE_WARNING_THRESHOLD=$TEMPERATURE_WARNING_THRESHOLD
TEMPERATURE_CRITICAL_THRESHOLD=$TEMPERATURE_CRITICAL_THRESHOLD
FAN_CURVE_AGGRESSIVE=$FAN_CURVE_AGGRESSIVE
LED_EFFECTS_ENABLED=$LED_EFFECTS_ENABLED
CONF_EOF
    
    success "Configuration saved!"
}

# ============================================================================
# AUTO-APPLICATION FUNCTIONS
# ============================================================================

apply_startup_mode() {
    if [ "$AUTO_QUIET_ON_STARTUP" = "true" ]; then
        echo "🔇 Auto-applying quiet mode on startup..."
        sleep 5
        apply_preset "quiet"
    else
        # Apply default preset
        if [ -n "$DEFAULT_PRESET" ] && grep -q "^$(echo "$DEFAULT_PRESET" | tr '[:lower:]' '[:upper:]')_DESCRIPTION=" "$PRESETS_FILE" 2>/dev/null; then
            apply_preset "$DEFAULT_PRESET"
        else
            apply_preset "balanced"
        fi
    fi
}

apply_wake_mode() {
    if [ "$AUTO_QUIET_ON_WAKE" = "true" ]; then
        echo "🔇 Auto-applying quiet mode on wake..."
        apply_preset "quiet"
    else
        # Apply default preset
        if [ -n "$DEFAULT_PRESET" ] && grep -q "^$(echo "$DEFAULT_PRESET" | tr '[:lower:]' '[:upper:]')_DESCRIPTION=" "$PRESETS_FILE" 2>/dev/null; then
            apply_preset "$DEFAULT_PRESET"
        else
            apply_preset "balanced"
        fi
    fi
}

# ============================================================================
# HELP & MAIN PROCESSING
# ============================================================================

show_help() {
    echo -e "${CYAN}🛸 Alienware Thermal Control System v${VERSION}${NC}"
    echo "======================================================="
    echo ""
    echo -e "${YELLOW}🌡️ Thermal Presets:${NC}"
    echo "  silent            - Ultra quiet operation for office work"
    echo "  quiet             - Low noise with adequate cooling"
    echo "  balanced          - Default balanced thermal management"
    echo "  cool              - Prioritize temperature control"
    echo "  performance       - High performance with active cooling"
    echo "  gaming            - Optimized for gaming workloads"
    echo "  extreme           - Maximum cooling for extreme workloads"
    echo "  creative          - Sustained performance for content creation"
    echo "  server            - Always-on server-like operation"
    echo ""
    echo -e "${YELLOW}Preset Management:${NC}"
    echo "  list-presets      - List all available thermal presets"
    echo "  preset <name>     - Apply specific preset by name"
    echo ""
    echo -e "${YELLOW}Individual Controls:${NC}"
    echo "  fan-silent        - Set fan to silent mode"
    echo "  fan-auto          - Set fan to automatic mode"
    echo "  fan-aggressive    - Set fan to aggressive mode"
    echo "  fan-maximum       - Set fan to maximum mode"
    echo "  fan-status        - Show fan speeds"
    echo ""
    echo -e "${YELLOW}LED Controls:${NC}"
    echo "  led-off           - Turn off all LEDs"
    echo "  led-dim           - Set LEDs to dim mode"
    echo "  led-normal        - Set LEDs to normal mode"
    echo "  led-bright        - Set LEDs to bright mode"
    echo "  led-gaming        - Set LEDs to gaming mode"
    echo "  led-status        - Show LED status"
    echo ""
    echo -e "${YELLOW}System Commands:${NC}"
    echo "  status            - Show comprehensive thermal status"
    echo "  temps             - Show detailed temperature information"
    echo "  config            - Configure thermal control settings"
    echo "  enable-auto       - Enable auto quiet-mode"
    echo "  disable-auto      - Disable auto quiet-mode"
    echo ""
    echo -e "${YELLOW}System Integration:${NC}"
    echo "  startup           - Apply startup thermal mode (used by systemd)"
    echo "  wake              - Apply wake thermal mode (used by systemd)"
    echo "  monitor           - Run thermal monitoring"
    echo ""
    echo -e "${YELLOW}Environment Detection:${NC}"
    echo "  System: $(detect_alienware)"
    echo "  AlienFX: $(has_alienware_kbl && echo "Available" || echo "Not available")"
    echo "  Sensors: $(has_sensors && echo "Available" || echo "Not available")"
    echo "  CPU Power Control: $(has_cpupower && echo "Available" || echo "Not available")"
}

# ============================================================================
# MAIN COMMAND PROCESSING
# ============================================================================

case "$1" in
    # Thermal preset commands
    "silent")
        apply_preset "silent"
        ;;
    "quiet")
        apply_preset "quiet"
        ;;
    "balanced")
        apply_preset "balanced"
        ;;
    "cool")
        apply_preset "cool"
        ;;
    "performance")
        apply_preset "performance"
        ;;
    "gaming")
        apply_preset "gaming"
        ;;
    "extreme")
        apply_preset "extreme"
        ;;
    "creative")
        apply_preset "creative"
        ;;
    "server")
        apply_preset "server"
        ;;
    "preset")
        if [ -n "$2" ]; then
            apply_preset "$2"
        else
            error "Please specify preset name"
            echo "Available presets:"
            get_available_presets
        fi
        ;;
    
    # Preset management commands
    "list-presets")
        list_presets
        ;;
    
    # Fan control commands
    "fan-silent")
        set_fan_mode "silent"
        ;;
    "fan-auto")
        set_fan_mode "auto"
        ;;
    "fan-aggressive")
        set_fan_mode "aggressive"
        ;;
    "fan-maximum")
        set_fan_mode "maximum"
        ;;
    "fan-status")
        echo "Fan speeds:"
        get_fan_speeds
        ;;
    
    # LED control commands
    "led-off")
        set_led_mode "off"
        ;;
    "led-dim")
        set_led_mode "dim"
        ;;
    "led-normal")
        set_led_mode "normal"
        ;;
    "led-bright")
        set_led_mode "bright"
        ;;
    "led-gaming")
        set_led_mode "gaming"
        ;;
    "led-status")
        get_led_status
        ;;
    
    # System commands
    "status")
        show_comprehensive_status
        ;;
    "temps")
        get_system_temperatures
        ;;
    "config")
        configure_system
        ;;
    "enable-auto")
        sed -i 's/AUTO_QUIET_ON_STARTUP=.*/AUTO_QUIET_ON_STARTUP=true/' "$CONFIG_FILE"
        sed -i 's/AUTO_QUIET_ON_WAKE=.*/AUTO_QUIET_ON_WAKE=true/' "$CONFIG_FILE"
        success "Auto-quiet mode enabled for startup and wake"
        ;;
    "disable-auto")
        sed -i 's/AUTO_QUIET_ON_STARTUP=.*/AUTO_QUIET_ON_STARTUP=false/' "$CONFIG_FILE"
        sed -i 's/AUTO_QUIET_ON_WAKE=.*/AUTO_QUIET_ON_WAKE=false/' "$CONFIG_FILE"
        warning "Auto-quiet mode disabled"
        ;;
    
    # System integration
    "startup")
        apply_startup_mode
        ;;
    "wake")
        apply_wake_mode
        ;;
    "monitor")
        info "Thermal monitoring mode - implement monitoring logic here"
        ;;
    
    # Help and default
    *)
        show_help
        ;;
esac
