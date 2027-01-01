# verify-vhd-cfg.ps1 — Verify Windows shows HOMEOS_CFG partition in VHD
#
# This script:
# 1. Attaches the VHD to Windows
# 2. Lists all partitions and checks for HOMEOS_CFG
# 3. Detaches the VHD
#
# Usage: powershell -ExecutionPolicy Bypass -File scripts/verify-vhd-cfg.ps1
# Requires: Administrator privileges

param(
    [string]$VhdPath = "G:\Obsidian_Vaults\Mugen\Projects\portable-home-os\output\cfg-test.vhd"
)

# Check for administrator privileges
$isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Error "This script requires administrator privileges. Run as Administrator."
    exit 1
}

# Check if VHD exists
if (-not (Test-Path $VhdPath)) {
    Write-Error "VHD not found: $VhdPath"
    exit 1
}

Write-Host "=== VHD HOMEOS_CFG Verification ===" -ForegroundColor Cyan
Write-Host "VHD Path: $VhdPath"
Write-Host ""

# Attach VHD
Write-Host "Attaching VHD..." -ForegroundColor Yellow
try {
    $vhd = Mount-DiskImage -ImagePath $VhdPath -PassThru
    Start-Sleep -Seconds 3
    Write-Host "VHD attached successfully" -ForegroundColor Green
} catch {
    Write-Error "Failed to attach VHD: $_"
    exit 1
}

# Get disk number
$diskNumber = $vhd | Get-Disk | Select-Object -ExpandProperty Number
Write-Host "Disk Number: $diskNumber"
Write-Host ""

# List all partitions
Write-Host "=== Partitions on VHD ===" -ForegroundColor Cyan
try {
    $partitions = Get-Partition -DiskNumber $diskNumber | Sort-Object PartitionNumber
    
    foreach ($part in $partitions) {
        $partInfo = $part | Get-PartitionSupportedSize
        $sizeGB = [math]::Round($part.Size / 1GB, 2)
        
        Write-Host "Partition $($part.PartitionNumber):"
        Write-Host "  Size: $sizeGB GB"
        Write-Host "  Offset: $($part.Offset)"
        
        # Try to get drive letter if assigned
        if ($part.DriveLetter) {
            $driveLetter = $part.DriveLetter
            Write-Host "  Drive Letter: ${driveLetter}:"
            
            # Try to get volume info
            try {
                $volume = Get-Volume -DriveLetter $driveLetter -ErrorAction SilentlyContinue
                if ($volume) {
                    Write-Host "  File System: $($volume.FileSystem)"
                    Write-Host "  Volume Label: $($volume.FileSystemLabel)"
                    
                    # Check if this is HOMEOS_CFG
                    if ($volume.FileSystemLabel -eq "HOMEOS_CFG") {
                        Write-Host "  ✓ FOUND HOMEOS_CFG partition!" -ForegroundColor Green
                    }
                }
            } catch {
                Write-Host "  Volume info: Not accessible"
            }
        } else {
            Write-Host "  Drive Letter: (none)"
        }
        
        Write-Host ""
    }
    
    # Check specifically for HOMEOS_CFG
    $cfgPartition = $partitions | Where-Object {
        $vol = $_ | Get-Volume -ErrorAction SilentlyContinue
        $vol.FileSystemLabel -eq "HOMEOS_CFG"
    }
    
    if ($cfgPartition) {
        Write-Host "=== VERIFICATION PASSED ===" -ForegroundColor Green
        Write-Host "HOMEOS_CFG partition found with correct label" -ForegroundColor Green
        $result = "PASS"
    } else {
        Write-Host "=== VERIFICATION FAILED ===" -ForegroundColor Red
        Write-Host "HOMEOS_CFG partition not found or label incorrect" -ForegroundColor Red
        $result = "FAIL"
    }
    
} catch {
    Write-Error "Failed to list partitions: $_"
    $result = "FAIL"
}

# Detach VHD
Write-Host ""
Write-Host "Detaching VHD..." -ForegroundColor Yellow
try {
    Dismount-DiskImage -ImagePath $VhdPath
    Write-Host "VHD detached successfully" -ForegroundColor Green
} catch {
    Write-Warning "Failed to detach VHD: $_"
}

Write-Host ""
Write-Host "Result: $result"
exit $(if ($result -eq "PASS") { 0 } else { 1 })