#!/usr/bin/env python3
"""
Alienware Smart Thermal Management v4.0 - Enhanced Multi-Condition System with Resume Detection
- CPU temperature monitoring (≥60°C)
- Battery temperature monitoring (≥30°C)
- Charger detection (plugged in = Cool mode)
- Resume-from-sleep detection for power state changes
- Integrated with custom power management system
- Maintains user control over CPU while leveraging Dell's fan control
"""

import subprocess
import time
import sys
import os
import logging
from pathlib import Path
import threading
import signal

# Configuration - Default values, will be overridden by config file if it exists
CPU_TEMP_THRESHOLD_HIGH = 60.0     # CPU: Switch to Cool mode above this
CPU_TEMP_THRESHOLD_LOW = 55.0      # CPU: Return to previous mode below this
BATTERY_TEMP_THRESHOLD_HIGH = 32.0 # Battery: Switch to Cool mode above this
BATTERY_TEMP_THRESHOLD_LOW = 32.0  # Battery: Return to previous mode below this
HYSTERESIS = 2.0                   # Prevent rapid switching
MONITOR_INTERVAL = 5               # Check every 5 seconds

# Temperature sensor paths
TEMP_FILES = [
    "/sys/class/hwmon/hwmon7/temp1_input",
    "/sys/class/hwmon/hwmon8/temp1_input"
]

# Battery paths
BATTERY_TEMP_PATH = "/sys/class/power_supply/BAT0/temp"
BATTERY_STATUS_PATH = "/sys/class/power_supply/BAT0/status"
AC_STATUS_PATH = "/sys/class/power_supply/AC/online"

# Paths
CCTK_PATH = "/opt/dell/dcc/cctk"
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
POWER_STATUS_SCRIPT = os.path.join(SCRIPT_DIR, "alienware-power-control.sh")
ECO_MODE_SCRIPT = os.path.join(SCRIPT_DIR, "alienware-eco-mode.sh")
PERFORMANCE_MODE_SCRIPT = os.path.join(SCRIPT_DIR, "alienware-performance-mode.sh")

# State files
STATE_DIR = "/var/tmp/alienware-control"
THERMAL_STATE_FILE = os.path.join(STATE_DIR, "thermal_state")
POWER_STATE_FILE = os.path.join(STATE_DIR, "power_state")
CHARGER_STATE_FILE = os.path.join(STATE_DIR, "charger_state")
LAST_RESUME_FILE = os.path.join(STATE_DIR, "last_resume")

# Config file
CONFIG_DIR = os.path.expanduser("~/.config/alienware-control")
CONFIG_FILE = os.path.join(CONFIG_DIR, "thermal-config.conf")

class AlienwareEnhancedThermalManager:
    def __init__(self):
        self.current_thermal_mode = None
        self.original_thermal_mode = None
        self.current_power_preset = None
        self.in_cool_mode = False
        self.cool_mode_reasons = set()  # Track why we're in cool mode
        self.last_cpu_temp = 0
        self.last_battery_temp = 0
        self.last_charger_status = None
        self.resume_detected = False
        self.shutdown_event = threading.Event()
        self.last_resume_time = 0  # Track last processed resume event
        
        # Create state and config directories
        os.makedirs(STATE_DIR, exist_ok=True)
        os.makedirs(CONFIG_DIR, exist_ok=True)
        
        # Load configuration
        self.load_config()
        
        # Setup logging
        logging.basicConfig(
            level=logging.INFO,
            format='%(asctime)s - %(levelname)s - %(message)s'
        )
        self.logger = logging.getLogger(__name__)
        
    def load_config(self):
        """Load configuration from file"""
        global CPU_TEMP_THRESHOLD_HIGH, CPU_TEMP_THRESHOLD_LOW
        global BATTERY_TEMP_THRESHOLD_HIGH, BATTERY_TEMP_THRESHOLD_LOW
        global HYSTERESIS, MONITOR_INTERVAL, TEMP_FILES
        
        # Create default config if it doesn't exist
        if not os.path.exists(CONFIG_FILE):
            with open(CONFIG_FILE, 'w') as f:
                f.write(f"# Alienware Thermal Control Configuration\n")
                f.write(f"CPU_TEMP_THRESHOLD_HIGH={CPU_TEMP_THRESHOLD_HIGH}\n")
                f.write(f"CPU_TEMP_THRESHOLD_LOW={CPU_TEMP_THRESHOLD_LOW}\n")
                f.write(f"BATTERY_TEMP_THRESHOLD_HIGH={BATTERY_TEMP_THRESHOLD_HIGH}\n")
                f.write(f"BATTERY_TEMP_THRESHOLD_LOW={BATTERY_TEMP_THRESHOLD_LOW}\n")
                f.write(f"HYSTERESIS={HYSTERESIS}\n")
                f.write(f"MONITOR_INTERVAL={MONITOR_INTERVAL}\n")
                f.write(f"# CPU temperature sensor paths (comma-separated)\n")
                f.write(f"TEMP_FILES={','.join(TEMP_FILES)}\n")
        
        # Load configuration
        try:
            with open(CONFIG_FILE, 'r') as f:
                for line in f:
                    line = line.strip()
                    if not line or line.startswith('#'):
                        continue
                    
                    try:
                        key, value = line.split('=', 1)
                        key = key.strip()
                        value = value.strip()
                        
                        if key == 'CPU_TEMP_THRESHOLD_HIGH':
                            CPU_TEMP_THRESHOLD_HIGH = float(value)
                        elif key == 'CPU_TEMP_THRESHOLD_LOW':
                            CPU_TEMP_THRESHOLD_LOW = float(value)
                        elif key == 'BATTERY_TEMP_THRESHOLD_HIGH':
                            BATTERY_TEMP_THRESHOLD_HIGH = float(value)
                        elif key == 'BATTERY_TEMP_THRESHOLD_LOW':
                            BATTERY_TEMP_THRESHOLD_LOW = float(value)
                        elif key == 'HYSTERESIS':
                            HYSTERESIS = float(value)
                        elif key == 'MONITOR_INTERVAL':
                            MONITOR_INTERVAL = int(value)
                        elif key == 'TEMP_FILES':
                            TEMP_FILES = [p.strip() for p in value.split(',') if p.strip()]
                    except ValueError:
                        continue
        except (IOError, ValueError) as e:
            # Use default values if config can't be read
            pass
    
    def read_cpu_temperature(self):
        """Read maximum CPU temperature from all sensors"""
        max_temp = 0
        for temp_file in TEMP_FILES:
            try:
                with open(temp_file, 'r') as f:
                    temp_raw = int(f.read().strip())
                    temp_celsius = temp_raw / 1000.0
                    max_temp = max(max_temp, temp_celsius)
            except (IOError, ValueError):
                continue
        return max_temp
    
    def read_battery_temperature(self):
        """Read battery temperature"""
        try:
            # Try direct power supply temperature first
            if Path(BATTERY_TEMP_PATH).exists():
                with open(BATTERY_TEMP_PATH, 'r') as f:
                    temp_raw = int(f.read().strip())
                    return temp_raw / 10.0  # Battery temp is in tenths of degrees
            
            # Try hwmon BAT0 sensor as fallback
            for hwmon in Path("/sys/class/hwmon").glob("hwmon*"):
                name_file = hwmon / "name"
                if name_file.exists():
                    name = name_file.read_text().strip()
                    if name == "BAT0":
                        temp_file = hwmon / "temp1_input"
                        if temp_file.exists():
                            temp_raw = int(temp_file.read_text().strip())
                            return temp_raw / 1000.0
        except (IOError, ValueError):
            pass
        return 0
    
    def read_charger_status(self):
        """Read charger connection status"""
        try:
            # Method 1: Check AC adapter status
            if Path(AC_STATUS_PATH).exists():
                with open(AC_STATUS_PATH, 'r') as f:
                    online = f.read().strip()
                    return online == "1"
            
            # Method 2: Check battery status
            if Path(BATTERY_STATUS_PATH).exists():
                with open(BATTERY_STATUS_PATH, 'r') as f:
                    status = f.read().strip()
                    return status == "Charging"
            
        except (IOError, ValueError):
            pass
        return False
    
    def get_current_thermal_mode(self):
        """Get current thermal management mode from CCTK"""
        try:
            result = subprocess.run([CCTK_PATH, "--ThermalManagement"], 
                                  capture_output=True, text=True, check=True)
            mode = result.stdout.strip().split('=')[1]
            return mode
        except (subprocess.CalledProcessError, IndexError) as e:
            self.logger.error(f"Failed to get thermal mode: {e}")
            return None
    
    def set_thermal_mode(self, mode):
        """Set thermal management mode using CCTK"""
        try:
            cmd = [CCTK_PATH, f"--ThermalManagement={mode}"]
            result = subprocess.run(cmd, capture_output=True, text=True, check=True)
            self.logger.info(f"✅ Thermal mode set to: {mode}")
            return True
        except subprocess.CalledProcessError as e:
            self.logger.error(f"❌ Failed to set thermal mode to {mode}: {e}")
            return False
    
    def get_current_power_preset(self):
        """Detect current power preset based on system state"""
        try:
            # Check if we have a saved power preset
            if Path(POWER_STATE_FILE).exists():
                with open(POWER_STATE_FILE, 'r') as f:
                    preset = f.read().strip()
                    if preset in ['eco', 'performance', 'balanced']:
                        return preset
            
            # Try to detect from powerprofilesctl
            result = subprocess.run(['powerprofilesctl', 'get'], 
                                  capture_output=True, text=True, check=True)
            profile = result.stdout.strip()
            
            # Check turbo boost status to differentiate between our custom presets
            if Path('/sys/devices/system/cpu/intel_pstate/no_turbo').exists():
                with open('/sys/devices/system/cpu/intel_pstate/no_turbo', 'r') as f:
                    turbo_disabled = f.read().strip() == '1'
                
                if profile == 'power-saver' and turbo_disabled:
                    return 'eco'
                elif profile == 'performance' and not turbo_disabled:
                    return 'performance'
                else:
                    return 'balanced'
            
            # Fallback mapping
            preset_map = {
                'power-saver': 'eco',
                'performance': 'performance',
                'balanced': 'balanced'
            }
            return preset_map.get(profile, 'balanced')
            
        except Exception as e:
            self.logger.warning(f"Could not detect power preset: {e}")
            return 'balanced'  # Safe default
    
    def apply_power_preset(self, preset):
        """Apply our custom power management preset"""
        try:
            if preset == 'eco':
                if Path(ECO_MODE_SCRIPT).exists():
                    result = subprocess.run([ECO_MODE_SCRIPT], 
                                          capture_output=True, text=True, check=True)
                    self.logger.info("🌱 Reapplied ECO mode power settings")
                else:
                    subprocess.run([POWER_STATUS_SCRIPT, 'eco'], check=True)
                    self.logger.info("🌱 Applied ECO mode via power-status script")
                    
            elif preset == 'performance':
                if Path(PERFORMANCE_MODE_SCRIPT).exists():
                    result = subprocess.run([PERFORMANCE_MODE_SCRIPT], 
                                          capture_output=True, text=True, check=True)
                    self.logger.info("🚀 Reapplied PERFORMANCE mode power settings")
                else:
                    subprocess.run([POWER_STATUS_SCRIPT, 'performance'], check=True)
                    self.logger.info("🚀 Applied PERFORMANCE mode via power-status script")
                    
            elif preset == 'balanced':
                subprocess.run([POWER_STATUS_SCRIPT, 'balanced'], check=True)
                self.logger.info("⚖️  Applied BALANCED mode power settings")
            
            # Save current preset
            with open(POWER_STATE_FILE, 'w') as f:
                f.write(preset)
                
            return True
            
        except subprocess.CalledProcessError as e:
            self.logger.error(f"Failed to apply power preset {preset}: {e}")
            return False
    
    def save_thermal_state(self, thermal_mode):
        """Save original thermal mode to file"""
        try:
            with open(THERMAL_STATE_FILE, 'w') as f:
                f.write(thermal_mode)
        except IOError as e:
            self.logger.error(f"Failed to save thermal state: {e}")
    
    def load_thermal_state(self):
        """Load original thermal mode from file"""
        try:
            if Path(THERMAL_STATE_FILE).exists():
                with open(THERMAL_STATE_FILE, 'r') as f:
                    return f.read().strip()
        except IOError:
            pass
        return None

    def sync_thermal_state(self):
        """Synchronize internal state with actual BIOS thermal mode on startup"""
        current_mode = self.get_current_thermal_mode()
        
        if current_mode == "Cool":
            # We're in Cool mode but service doesn't think so - need to sync
            if not self.in_cool_mode:
                self.logger.info("🔄 Detected Cool mode in BIOS but service state is normal - syncing...")
                
                # Check current conditions to see if Cool mode is justified
                cpu_temp = self.read_cpu_temperature()
                battery_temp = self.read_battery_temperature() 
                charger_connected = self.read_charger_status()
                
                should_cool_reasons = self.should_enter_cool_mode(cpu_temp, battery_temp, charger_connected)
                should_cool = len(should_cool_reasons) > 0
                
                if should_cool:
                    # Cool mode is justified, sync our internal state
                    self.logger.info(f"✅ Cool mode justified by current conditions: {should_cool_reasons}")
                    self.in_cool_mode = True
                    self.cool_mode_reasons = should_cool_reasons
                    # Try to load original thermal mode from state file
                    self.original_thermal_mode = self.load_thermal_state() or "Quiet"
                else:
                    # Cool mode is NOT justified, should restore normal mode
                    self.logger.info(f"⚠️  Cool mode NOT justified by current conditions:")
                    self.logger.info(f"   CPU: {cpu_temp:.1f}°C (threshold: {CPU_TEMP_THRESHOLD_HIGH}°C)")
                    self.logger.info(f"   Battery: {battery_temp:.1f}°C (threshold: {BATTERY_TEMP_THRESHOLD_HIGH}°C)")
                    self.logger.info(f"   Charger: {'Connected' if charger_connected else 'Disconnected'}")
                    self.logger.info("🔄 Restoring optimal thermal mode...")
                    
                    # Set internal state and restore thermal mode
                    self.in_cool_mode = True  # Temporarily set so exit_cool_mode works
                    self.original_thermal_mode = "Quiet"  # Default restore mode
                    self.exit_cool_mode(cpu_temp, battery_temp, charger_connected)
        else:
            # We're not in Cool mode, ensure internal state matches
            if self.in_cool_mode:
                self.logger.info("🔄 BIOS not in Cool mode but service thinks it is - resetting state")
                self.in_cool_mode = False
                self.cool_mode_reasons = set()

    
    def detect_resume_from_sleep(self):
        """Detect if system just resumed from sleep by monitoring systemd journal"""
        try:
            current_time = time.time()
            
            # Only check for resume events if enough time has passed since last check
            if current_time - self.last_resume_time < 15:  # Don't check more than once per 15 seconds
                return False
            
            # Check for recent suspend/resume events in journal with timestamp
            result = subprocess.run([
                'journalctl', '--since', '180 seconds ago', '--output', 'short-iso', '--grep', 
                'PM: suspend exit|systemd-sleep.*Woke up|Waking up from system sleep'
            ], capture_output=True, text=True, check=False)
            
            if result.stdout.strip():
                # Parse the most recent resume event timestamp
                lines = result.stdout.strip().split('\n')
                if lines:
                    # Get the most recent line
                    last_line = lines[-1]
                    try:
                        # Extract timestamp from journal output
                        import re
                        timestamp_match = re.match(r'^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})', last_line)
                        if timestamp_match:
                            from datetime import datetime
                            event_time = datetime.fromisoformat(timestamp_match.group(1)).timestamp()
                            
                            # Only process if this is a new resume event
                            if event_time > self.last_resume_time:
                                self.logger.info(f"🔄 System resume detected from journal (event time: {timestamp_match.group(1)})")
                                self.last_resume_time = event_time
                                return True
                    except (ValueError, AttributeError):
                        # Fallback: if we can't parse timestamp, use current time
                        if current_time - self.last_resume_time > 30:  # Only if it's been more than 30 seconds
                            self.logger.info("🔄 System resume detected from journal (fallback)")
                            self.last_resume_time = current_time
                            return True
                
            # Alternative: Check system uptime vs last check
            try:
                with open('/proc/uptime', 'r') as f:
                    uptime = float(f.read().split()[0])
                
                last_resume = 0
                if Path(LAST_RESUME_FILE).exists():
                    with open(LAST_RESUME_FILE, 'r') as f:
                        last_resume = float(f.read().strip())
                
                # If uptime is less than last recorded resume time, system was suspended
                if uptime < last_resume - 30:  # 30 second buffer
                    self.logger.info("🔄 System resume detected from uptime check")
                    with open(LAST_RESUME_FILE, 'w') as f:
                        f.write(str(uptime))
                    self.last_resume_time = current_time
                    return True
                    
                # Update last resume time file
                with open(LAST_RESUME_FILE, 'w') as f:
                    f.write(str(uptime))
                    
            except (IOError, ValueError):
                pass
                
        except Exception as e:
            self.logger.debug(f"Resume detection error: {e}")
            
        return False
    
    def handle_resume_event(self):
        """Handle system resume - refresh all states"""
        self.logger.info("🔄 Handling system resume event...")
        
        # Refresh thermal and power states
        old_thermal = self.current_thermal_mode
        old_power = self.current_power_preset
        
        self.current_thermal_mode = self.get_current_thermal_mode()
        self.current_power_preset = self.get_current_power_preset()
        
        if old_thermal != self.current_thermal_mode:
            self.logger.info(f"🔍 Thermal mode changed after resume: {old_thermal} → {self.current_thermal_mode}")
        
        if old_power != self.current_power_preset:
            self.logger.info(f"⚡ Power preset changed after resume: {old_power} → {self.current_power_preset}")
        
        # Force re-evaluation of thermal state
        self.resume_detected = True
        self.logger.info("✅ Resume handling complete")
        
        # Sync thermal state after resume
        self.sync_thermal_state()
    
    def should_enter_cool_mode(self, cpu_temp, battery_temp, charger_connected):
        """Determine if we should enter cool mode based on multiple conditions"""
        reasons = set()
        
        # CPU temperature check
        if not self.in_cool_mode:
            if cpu_temp >= CPU_TEMP_THRESHOLD_HIGH:
                reasons.add("cpu_temp")
        else:
            if cpu_temp >= (CPU_TEMP_THRESHOLD_LOW - HYSTERESIS):
                reasons.add("cpu_temp")
        
        # Battery temperature check
        if battery_temp >= BATTERY_TEMP_THRESHOLD_HIGH:
            reasons.add("battery_temp")
        
        # Charger connection check
        if charger_connected:
            reasons.add("charger")
        
        return reasons
    
    def enter_cool_mode(self, reasons, cpu_temp, battery_temp, charger_connected):
        """Switch to Cool mode and preserve power settings"""
        reason_msgs = []
        if "cpu_temp" in reasons:
            reason_msgs.append(f"CPU {cpu_temp:.1f}°C ≥ {CPU_TEMP_THRESHOLD_HIGH}°C")
        if "battery_temp" in reasons:
            reason_msgs.append(f"Battery {battery_temp:.1f}°C ≥ {BATTERY_TEMP_THRESHOLD_HIGH}°C")
        if "charger" in reasons:
            reason_msgs.append("Charger connected")
        
        reason_str = " | ".join(reason_msgs)
        self.logger.info(f"🔥 Activating Cool mode: {reason_str}")
        
        # Save current thermal mode if not already in cool mode
        if not self.in_cool_mode:
            self.original_thermal_mode = self.get_current_thermal_mode()
            if self.original_thermal_mode:
                self.save_thermal_state(self.original_thermal_mode)
                self.logger.info(f"💾 Saved original thermal mode: {self.original_thermal_mode}")
        
        # Detect and save current power preset
        self.current_power_preset = self.get_current_power_preset()
        self.logger.info(f"🔍 Detected current power preset: {self.current_power_preset}")
        
        # Switch to Cool thermal mode
        if self.set_thermal_mode("Cool"):
            self.in_cool_mode = True
            self.cool_mode_reasons = reasons
            self.logger.info("❄️  ACTIVATED: Cool thermal profile")
            
            # CRITICAL: Reapply our power management settings
            # Dell's thermal profile change may have modified CPU management
            self.logger.info("🔄 Reapplying custom power management to counter Dell's changes...")
            if self.apply_power_preset(self.current_power_preset):
                self.logger.info(f"✅ Power preset '{self.current_power_preset}' reapplied successfully")
            else:
                self.logger.warning("⚠️  Failed to reapply power preset")
            
            return True
        return False
    
    def exit_cool_mode(self, cpu_temp, battery_temp, charger_connected):
        """Return to original thermal mode and preserve power settings"""
        if not self.in_cool_mode:
            return True
            
        self.logger.info(f"🌡️  Conditions normalized - exiting Cool mode")
        self.logger.info(f"   CPU: {cpu_temp:.1f}°C | Battery: {battery_temp:.1f}°C | Charger: {'Yes' if charger_connected else 'No'}")
        
        # Restore original thermal mode
        restore_mode = self.original_thermal_mode or self.load_thermal_state() or "Quiet"
        
        if self.set_thermal_mode(restore_mode):
            self.in_cool_mode = False
            self.cool_mode_reasons = set()
            self.logger.info(f"🔄 RESTORED: {restore_mode} thermal profile")
            
            # CRITICAL: Reapply our power management settings again
            # Restoring thermal profile may have changed CPU settings back
            self.logger.info("🔄 Reapplying custom power management after thermal restore...")
            if self.current_power_preset and self.apply_power_preset(self.current_power_preset):
                self.logger.info(f"✅ Power preset '{self.current_power_preset}' reapplied after restore")
            else:
                self.logger.warning("⚠️  Failed to reapply power preset after restore")
            
            # Clean up state files
            for state_file in [THERMAL_STATE_FILE]:
                try:
                    if Path(state_file).exists():
                        os.remove(state_file)
                except OSError:
                    pass
            
            return True
        return False
    
    def get_status_info(self, cpu_temp, battery_temp, charger_connected):
        """Get comprehensive status information"""
        if self.in_cool_mode:
            if cpu_temp >= 75 or battery_temp >= 40:
                emoji = "🚨"
                thermal_status = "CRITICAL COOLING"
            elif cpu_temp >= 65 or battery_temp >= 35:
                emoji = "🔥"
                thermal_status = "HIGH COOLING"
            else:
                emoji = "❄️"
                thermal_status = "COOL MODE"
            
            # Add reason indicators
            reasons = []
            if "cpu_temp" in self.cool_mode_reasons:
                reasons.append("CPU")
            if "battery_temp" in self.cool_mode_reasons:
                reasons.append("BAT")
            if "charger" in self.cool_mode_reasons:
                reasons.append("CHG")
            
            if reasons:
                thermal_status += f" ({'+'.join(reasons)})"
                
        else:
            if cpu_temp >= 55 or battery_temp >= 28:
                emoji = "🌡️"
                thermal_status = f"NORMAL ({self.current_thermal_mode or 'Unknown'})"
            else:
                emoji = "😎"
                thermal_status = f"OPTIMAL ({self.current_thermal_mode or 'Unknown'})"
        
        power_status = f"Power: {self.current_power_preset or 'Unknown'}"
        charger_status = f"Charger: {'🔌' if charger_connected else '🔋'}"
        
        return emoji, thermal_status, power_status, charger_status
    
    def signal_handler(self, signum, frame):
        """Handle shutdown signals gracefully"""
        self.logger.info(f"⏹️  Received signal {signum}, shutting down...")
        self.shutdown_event.set()
    
    def run(self):
        """Main monitoring loop"""
        if os.geteuid() != 0:
            print("❌ This script requires root privileges")
            sys.exit(1)
        
        # Setup signal handlers
        signal.signal(signal.SIGTERM, self.signal_handler)
        signal.signal(signal.SIGINT, self.signal_handler)
        
        self.logger.info("🚀 Alienware Enhanced Thermal Management v4.0 Starting...")
        self.logger.info(f"🎯 CPU Cool mode: ≥{CPU_TEMP_THRESHOLD_HIGH}°C (release <{CPU_TEMP_THRESHOLD_LOW}°C)")
        self.logger.info(f"🔋 Battery Cool mode: ≥{BATTERY_TEMP_THRESHOLD_HIGH}°C")
        self.logger.info(f"🔌 Charger Cool mode: When connected")
        self.logger.info("🔄 Resume-from-sleep detection: ENABLED")
        self.logger.info("🔗 Integrated with custom power management system")
        
        # Get initial states
        self.current_thermal_mode = self.get_current_thermal_mode()
        self.current_power_preset = self.get_current_power_preset()
        
        if self.current_thermal_mode:
            self.logger.info(f"📊 Initial thermal mode: {self.current_thermal_mode}")
        if self.current_power_preset:
            self.logger.info(f"⚡ Initial power preset: {self.current_power_preset}")
        
        # Sync internal state with actual BIOS thermal mode
        self.sync_thermal_state()
        
        try:
            while not self.shutdown_event.is_set():
                # Check for system resume
                if self.detect_resume_from_sleep() or self.resume_detected:
                    self.handle_resume_event()
                    self.resume_detected = False
                
                # Read all conditions
                cpu_temp = self.read_cpu_temperature()
                battery_temp = self.read_battery_temperature()
                charger_connected = self.read_charger_status()
                
                if cpu_temp == 0:
                    self.logger.warning("⚠️  Could not read CPU temperature sensors")
                    time.sleep(MONITOR_INTERVAL)
                    continue
                
                # Determine if we should be in cool mode
                should_cool_reasons = self.should_enter_cool_mode(cpu_temp, battery_temp, charger_connected)
                should_cool = len(should_cool_reasons) > 0
                
                # State transitions
                if should_cool and not self.in_cool_mode:
                    self.enter_cool_mode(should_cool_reasons, cpu_temp, battery_temp, charger_connected)
                elif not should_cool and self.in_cool_mode:
                    self.exit_cool_mode(cpu_temp, battery_temp, charger_connected)
                elif self.in_cool_mode:
                    # Update reasons while in cool mode
                    self.cool_mode_reasons = should_cool_reasons
                
                # Status logging
                emoji, thermal_status, power_status, charger_status = self.get_status_info(cpu_temp, battery_temp, charger_connected)
                self.logger.info(f"{emoji} CPU: {cpu_temp:.1f}°C | BAT: {battery_temp:.1f}°C | {thermal_status} | {power_status} | {charger_status}")
                
                self.last_cpu_temp = cpu_temp
                self.last_battery_temp = battery_temp
                self.last_charger_status = charger_connected
                
                # Wait for next cycle or shutdown signal
                self.shutdown_event.wait(MONITOR_INTERVAL)
                
        except KeyboardInterrupt:
            self.logger.info("\n⏹️  Enhanced thermal management stopped by user")
        
        # Cleanup on shutdown
        self.logger.info("🧹 Performing cleanup...")
        
        # Restore original thermal mode if we're in cool mode
        if self.in_cool_mode:
            self.logger.info("🔄 Restoring original thermal profile...")
            self.exit_cool_mode(self.last_cpu_temp, self.last_battery_temp, self.last_charger_status)
        
        # Clean up state files
        for state_file in [THERMAL_STATE_FILE, POWER_STATE_FILE, CHARGER_STATE_FILE, LAST_RESUME_FILE]:
            try:
                if Path(state_file).exists():
                    os.remove(state_file)
            except OSError:
                pass
        
        self.logger.info("✅ Enhanced thermal management stopped cleanly")

if __name__ == "__main__":
    manager = AlienwareEnhancedThermalManager()
    manager.run()
