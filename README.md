<div align="center">

# Alienware Linux Control

🔥 **Universal Thermal Management System for Alienware Laptops** 🔥

A comprehensive, cross-distribution thermal management solution that provides intelligent cooling, interactive control, and seamless system integration for Alienware laptops running Linux.

[![License](https://img.shields.io/badge/License-GPL%20v3-blue.svg)](LICENSE)
[![Shell](https://img.shields.io/badge/Shell-Bash-green.svg)](https://www.gnu.org/software/bash/)
[![Python](https://img.shields.io/badge/Python-3.6%2B-yellow.svg)](https://www.python.org/)
[![Distros](https://img.shields.io/badge/Distros-Ubuntu%20%7C%20Fedora%20%7C%20Arch%20%7C%20openSUSE-blue.svg)](#system-requirements)

</div>

---

## ✨ **Features**

### 🌡️ **Smart Thermal Management**
- **Multi-condition triggers**: CPU temperature, battery temperature, and charger status
- **Automatic Cool mode**: Activates when CPU ≥60°C, battery ≥32°C, or charger connected
- **Intelligent hysteresis**: Prevents rapid mode switching with configurable thresholds
- **Resume detection**: Automatically handles suspend/resume cycles
- **BIOS integration**: Uses Dell Command Configure Toolkit (CCTK) for hardware control

### 🎯 **Thermal Profiles**
- **Quiet**: Ultra-silent operation for office work and battery life
- **Balanced**: Optimal balance between performance and cooling
- **Cool**: Prioritizes cooling with aggressive fan curves
- **Performance**: Maximum performance mode (may increase noise)

### 🖥️ **User Experience**
- **Interactive management**: GUI-like terminal interface for easy control
- **Live monitoring**: Real-time temperature and status display
- **Service management**: Systemd integration with automatic startup
- **Convenient aliases**: Simple commands like `aw-status`, `aw-cool`, `aw-performance`

### 🔧 **System Integration**
- **Universal installer**: Supports Ubuntu, Fedora, Arch, SUSE, and more
- **Automatic detection**: Identifies Alienware systems and available features
- **Configuration management**: User and system-level config files
- **Logging**: Comprehensive logging with configurable levels

## 🚀 Quick Start

### Prerequisites

1. **Alienware/Dell laptop** with thermal management support
2. **Dell Command Configure Toolkit (CCTK)** - [Download here](https://www.dell.com/support/kbdoc/000175395)
3. **Linux system** with systemd support
4. **Python 3** and basic system tools

### One-Line Installation

```bash
git clone https://github.com/vadim-alienware/alienware-linux-control.git
cd alienware-linux-control
./install.sh
```

### Interactive Installation

For more control over the installation:

```bash
./install.sh --interactive
```

### Verify Installation

```bash
# Check thermal status
aw-status

# Interactive thermal control
aw-interactive

# Live monitoring
aw-monitor
```

## 📖 Usage Guide

### Basic Commands

```bash
# Show current thermal status
alienware-thermal-status.sh status
aw-status  # Alias

# Interactive thermal mode selection
alienware-thermal-status.sh interactive
aw-interactive  # Alias

# Live temperature monitoring
alienware-thermal-status.sh monitor
aw-monitor  # Alias

# Set thermal modes directly
alienware-thermal-status.sh set quiet
aw-quiet  # Alias

alienware-thermal-status.sh set cool
aw-cool  # Alias

alienware-thermal-status.sh set performance
aw-performance  # Alias
```

### Service Management

```bash
# Check service status
sudo systemctl status alienware-thermal-control
aw-service  # Alias

# Restart the service
sudo systemctl restart alienware-thermal-control
aw-restart  # Alias

# View service logs
journalctl -u alienware-thermal-control -f
```

### Configuration

Edit your thermal configuration:
```bash
nano ~/.config/alienware-control/thermal-config.conf
```

Key configuration options:
```ini
# Temperature thresholds (°C)
CPU_TEMP_THRESHOLD_HIGH=60.0
CPU_TEMP_THRESHOLD_LOW=55.0
BATTERY_TEMP_THRESHOLD_HIGH=32.0

# Monitoring interval (seconds)
MONITOR_INTERVAL=5

# Feature toggles
AUTO_COOL_ON_CHARGER=true
AUTO_COOL_ON_CPU_TEMP=true
AUTO_COOL_ON_BATTERY_TEMP=true
```

## 🏗️ Architecture

### Components

```
alienware-linux-control/
├── scripts/
│   ├── alienware-thermal-v4.py      # Main thermal management daemon
│   └── alienware-thermal-status.sh  # Interactive management interface
├── services/
│   ├── alienware-thermal-control.service  # Systemd service
│   └── alienware-thermal-monitor.*        # Optional monitoring timer
├── configs/
│   ├── thermal-config.conf          # User configuration template
│   └── system-config.conf           # System configuration
└── install.sh                       # Universal installer
```

### How It Works

1. **Thermal Daemon** (`alienware-thermal-v4.py`) runs as a systemd service
2. **Monitors** CPU temperature, battery temperature, and charger status every 5 seconds
3. **Automatically switches** to Cool mode when thresholds are exceeded
4. **Preserves** user power management settings when switching thermal modes
5. **Handles** suspend/resume cycles intelligently
6. **Provides** status and control via the interactive script

### Thermal Logic

```
┌─────────────────────────────────────────────────────────────┐
│                    Thermal Management Logic                 │
├─────────────────────────────────────────────────────────────┤
│ Cool Mode Triggers (ANY condition):                        │
│ • CPU Temperature ≥ 60°C                                   │
│ • Battery Temperature ≥ 32°C                               │
│ • Charger Connected                                         │
│                                                             │
│ Exit Cool Mode (ALL conditions):                           │
│ • CPU Temperature < 55°C (with hysteresis)                 │
│ • Battery Temperature < 32°C                               │
│ • Charger Disconnected                                     │
│                                                             │
│ Special Handling:                                          │
│ • Resume from suspend → Re-evaluate all conditions         │
│ • Power profile preservation → Reapply after mode change  │
│ • State synchronization → Match BIOS and service states   │
└─────────────────────────────────────────────────────────────┘
```

## 🔧 Advanced Configuration

### Custom Temperature Sensors

If your system uses different sensor paths, update the configuration:

```ini
# Find your sensors first
find /sys/class/hwmon -name temp*_input | head -10

# Update config
TEMP_FILES=/sys/class/hwmon/hwmon5/temp1_input,/sys/class/hwmon/hwmon6/temp1_input
```

### Integration with Other Tools

The system can coexist with:
- **TLP** (power management)
- **auto-cpufreq** (CPU frequency scaling)
- **thermald** (Intel thermal daemon)
- **Custom power scripts**

### Service Customization

Modify the systemd service for your needs:
```bash
sudo systemctl edit alienware-thermal-control.service
```

## 🛠️ Development

### Project Structure

- **Python daemon**: Core thermal management logic
- **Bash interface**: User-friendly interaction layer
- **Systemd integration**: Service management and startup
- **Configuration system**: Flexible user and system configuration

### Building from Source

```bash
git clone https://github.com/vadim-alienware/alienware-linux-control.git
cd alienware-linux-control

# Test without installation
./scripts/alienware-thermal-status.sh status

# Install development version
./install.sh --interactive
```

### Contributing

1. Fork the repository
2. Create a feature branch
3. Test on your Alienware system
4. Submit a pull request

## 🐛 Troubleshooting

### Common Issues

**Service won't start**
```bash
# Check CCTK availability
/opt/dell/dcc/cctk --help

# Check service logs
journalctl -u alienware-thermal-control -n 50
```

**Temperature readings show 0°C**
```bash
# Find correct sensor paths
find /sys/class/hwmon -name temp*_input -exec cat {} \;

# Update configuration with correct paths
nano ~/.config/alienware-control/thermal-config.conf
```

**Thermal mode changes don't work**
```bash
# Test CCTK directly
sudo /opt/dell/dcc/cctk --ThermalManagement
sudo /opt/dell/dcc/cctk --ThermalManagement=Cool

# Check BIOS settings for thermal management enablement
```

### Debug Mode

Enable debug logging:
```bash
# Edit config
LOG_LEVEL=DEBUG

# Restart service
sudo systemctl restart alienware-thermal-control

# Watch debug output
journalctl -u alienware-thermal-control -f
```

### Getting Help

1. **Check logs**: `journalctl -u alienware-thermal-control -n 100`
2. **Test components**: Run `aw-status` and `aw-interactive`
3. **Verify CCTK**: Test `/opt/dell/dcc/cctk --ThermalManagement`
4. **System info**: Check `dmidecode -t system` for hardware details

## 📋 System Requirements

### Supported Systems
- **Dell Alienware laptops** with CCTK support
- **Linux distributions**: Ubuntu 20.04+, Fedora 32+, Arch Linux, openSUSE, etc.
- **Systemd** for service management
- **Python 3.6+**

### Recommended Setup
- **Dell Command Configure Toolkit** installed
- **lm-sensors** for temperature monitoring
- **systemd** version 245+

## 🎯 Comparison with Existing Solutions

| Feature | Alienware Linux Control | ThermalD | laptop-mode-tools |
|---------|-------------------------|----------|------------------|
| Alienware-specific | ✅ | ❌ | ❌ |
| Multiple triggers | ✅ | ❌ | ❌ |
| Interactive control | ✅ | ❌ | ❌ |
| Resume detection | ✅ | ❌ | ❌ |
| BIOS integration | ✅ | ❌ | ❌ |
| User-friendly | ✅ | ❌ | ❌ |

## 📈 Roadmap

- [ ] **GUI Application**: Desktop application for thermal control
- [ ] **LED Control**: Integration with AlienFX lighting
- [ ] **Fan Curve Editor**: Custom fan curve configuration
- [ ] **Power Profiles**: Integration with system power profiles
- [ ] **Mobile App**: Remote monitoring and control
- [ ] **Multi-system**: Support for other Dell gaming laptops

## 🤝 Contributing

We welcome contributions! Areas where help is needed:

- **Testing** on different Alienware models
- **Packaging** for various Linux distributions  
- **Documentation** improvements
- **Feature development** from the roadmap
- **Bug reports** and fixes

## 📄 License

This project is licensed under the GPL-3.0 License - see the [LICENSE](LICENSE) file for details.

## 🙏 Acknowledgments

- **Dell/Alienware** for CCTK and thermal management APIs
- **Linux community** for thermal management expertise
- **Contributors** who test and improve this project

## 📞 Support

- **Issues**: [GitHub Issues](https://github.com/vadim-alienware/alienware-linux-control/issues)
- **Discussions**: [GitHub Discussions](https://github.com/vadim-alienware/alienware-linux-control/discussions)
- **Wiki**: [Project Wiki](https://github.com/vadim-alienware/alienware-linux-control/wiki)

---

**Made with ❤️ for the Alienware Linux community**

*If this project helps you, please consider starring ⭐ the repository!*
