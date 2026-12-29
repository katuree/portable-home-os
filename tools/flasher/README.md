# HomeOS Flasher Tool

C# WinForms application for flashing Portable Home OS to USB drives. Built with .NET Framework 4.8 for maximum compatibility and minimal size.

## Features

- **USB Drive Detection**: Automatically finds removable USB drives (excludes system/boot disks)
- **Configuration Wizard**: Guided setup for all Portable Home OS settings
- **Safe Flashing**: Requires typed confirmation before erasing
- **Image Verification**: SHA-256 verification of the disk image
- **Settings Update**: Update configuration without reflashing
- **No Secret Storage**: All credentials are written to the USB and not saved on the PC

## Requirements

- Windows 10/11 with .NET Framework 4.8 (pre-installed on most modern Windows)
- Administrator privileges
- Portable Home OS image (`output/alpine-ram.img`)

## Building

### Prerequisites

- .NET Framework 4.8 SDK or Visual Studio 2019/2022
- MSBuild (included with Visual Studio or .NET SDK)

### Build with MSBuild

```batch
cd tools\flasher
msbuild HomeOSFlasher.csproj /p:Configuration=Release
```

The compiled EXE will be in `tools\flasher\bin\Release\HomeOSFlasher.exe`.

### Build with csc.exe (Direct Compilation)

```batch
cd tools\flasher
C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe ^
  /target:winexe ^
  /out:HomeOSFlasher.exe ^
  /reference:System.dll,System.Core.dll,System.Management.dll,System.Windows.Forms.dll,System.Drawing.dll ^
  Program.cs MainForm.cs MainForm.Designer.cs
```

## Usage

1. **Run as Administrator**: Right-click `HomeOSFlasher.exe` and select "Run as administrator"

2. **Select USB Drive**: 
   - Insert a removable USB drive
   - Click "Refresh" to detect available drives
   - Select the target drive from the dropdown
   - **WARNING**: Verify this is NOT your system drive!

3. **Enter Configuration**:
   - **Home PC Address**: Tailscale IP or hostname of your home PC
   - **RDP Port**: Usually 3389 (default)
   - **MAC Address**: MAC address of your home PC (for Wake-on-LAN)
   - **RDP Username/Password**: Credentials for remote desktop
   - **Tailscale Auth Key** (optional): For VPN connectivity
   - **Wi-Fi** (optional): Network name and password
   - **TrueNAS** (optional): SSH address and key file for remote WoL

4. **Flash the Drive**:
   - Click "Flash USB Drive"
   - Type "FLASH" in the confirmation box
   - Click OK to proceed
   - Wait for the process to complete

5. **Update Settings Only**:
   - Check "Update settings only" or click "Update Settings Only"
   - This updates configuration files without reflashing the image

## Security Notes

- **No Secrets Stored**: The tool does not save any passwords or keys to the PC
- **Administrator Required**: Elevated privileges needed for raw disk access
- **Drive Verification**: The tool attempts to exclude system/boot disks, but ALWAYS verify the selected drive
- **Typed Confirmation**: Requires typing "FLASH" to prevent accidental erasure

## Implementation Status

### Completed
- ✅ WinForms UI with all required fields
- ✅ USB drive detection via WMI
- ✅ Administrator privilege check
- ✅ Input validation
- ✅ Project structure and build files

### TODO (Requires Further Implementation)
- ⏳ Raw disk write implementation
- ⏳ SHA-256 image verification
- ⏳ Read-back verification
- ⏳ Configuration file writing (homeos.conf, tailscale.key, rdp.creds)
- ⏳ NetworkManager profile creation
- ⏳ TrueNAS key file copying

## Architecture

```
tools/flasher/
├── HomeOSFlasher.csproj    # Project file
├── Program.cs              # Entry point
├── MainForm.cs             # Main form logic
├── MainForm.Designer.cs    # Form designer
└── bin/Release/            # Compiled output
    └── HomeOSFlasher.exe
```

## Troubleshooting

### "No removable USB drives found"
- Ensure the USB drive is inserted
- Click "Refresh" to rescan
- Check that the drive is not a system/boot disk

### "Administrator privileges required"
- Right-click the EXE and select "Run as administrator"
- Or run from an elevated command prompt

### "Image file not found"
- Ensure `output/alpine-ram.img` exists
- Or modify the code to prompt for the image file location

## Future Enhancements

- [ ] Automatic image file selection dialog
- [ ] Progress bar for flash operation
- [ ] Log file for troubleshooting
- [ ] Support for multiple image formats
- [ ] Automatic driver installation
- [ ] Post-flash verification and boot test

## License

Part of the Portable Home OS project. See LICENSE file in the repository root.