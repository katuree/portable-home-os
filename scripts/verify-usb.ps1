[CmdletBinding()]
param([int]$DiskNumber = 3, [char]$DriveLetter = 'E')
$ErrorActionPreference = 'Stop'
$part = Get-Partition -DiskNumber $DiskNumber | Where-Object PartitionNumber -eq 1
try { $part | Set-Partition -NewDriveLetter $DriveLetter -ErrorAction Stop } catch {}
$root = "${DriveLetter}:\"
$required = @('EFI\BOOT\BOOTX64.EFI','BOOT\GRUB\GRUB.CFG','homeos.conf','tailscale.key','rdp.creds','truenas_key')
$missing = @($required | Where-Object { -not (Test-Path (Join-Path $root $_)) })
Get-Volume -DriveLetter $DriveLetter | Select-Object DriveLetter,FileSystemLabel,FileSystem,Size | Format-List
Write-Host "ESP root: $root"
if ($missing.Count) { Write-Error ("USB verification failed; missing: " + ($missing -join ', ')); exit 1 }
Get-Item ($required | ForEach-Object { Join-Path $root $_ }) | Select-Object FullName,Length
Write-Host 'USB verification passed.'
