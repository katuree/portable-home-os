# Deploy Portable Home OS to a physical USB disk.
# Run from an elevated PowerShell prompt. Refuses to write until required
# deployment secrets are present in config/.
[CmdletBinding(SupportsShouldProcess)]
param(
  [int]$DiskNumber = 3,
  [string]$Image = "$PSScriptRoot\..\output\alpine-ram.img",
  [string]$ConfigDir = "$PSScriptRoot\..\config"
)
$ErrorActionPreference = 'Stop'
$disk = Get-Disk -Number $DiskNumber
if ($disk.IsBoot -or $disk.IsSystem) { throw "Refusing to touch boot/system disk $DiskNumber ($($disk.FriendlyName))." }
if ($disk.Size -lt (Get-Item $Image).Length) { throw "Disk is smaller than image." }
$required = @('homeos.conf','tailscale.key','rdp.creds','truenas_key')
$missing = $required | Where-Object { -not (Test-Path (Join-Path $ConfigDir $_)) }
if ($missing) { throw "Missing required deployment files: $($missing -join ', '). Add them to $ConfigDir; no write performed." }
if (-not $PSCmdlet.ShouldProcess("Disk $DiskNumber ($($disk.FriendlyName))", 'write Portable Home OS image')) { exit 0 }
$driveLetters = Get-Partition -DiskNumber $DiskNumber | Get-Volume | Where-Object DriveLetter | ForEach-Object DriveLetter
foreach ($letter in $driveLetters) {
  if (Test-Path "${letter}:\") { fsutil volume dismount "${letter}:\" 2>$null }
  $p = Get-Partition -DiskNumber $DiskNumber | Where-Object { $_.DriveLetter -eq $letter }
  if ($p) { $p | Remove-PartitionAccessPath -AccessPath "${letter}:\" -ErrorAction SilentlyContinue }
  mountvol "${letter}:" /D 2>$null
}
$esp = Get-Partition -DiskNumber $DiskNumber | Where-Object { $_.PartitionNumber -eq 1 }
# Removable media cannot be taken offline through Set-Disk; dismount every volume instead.
try { Set-Disk -Number $DiskNumber -IsReadOnly $false -ErrorAction Stop } catch {}
$src = [IO.File]::OpenRead((Resolve-Path $Image))
$raw = [IO.File]::Open("\\.\PhysicalDrive$DiskNumber", [IO.FileMode]::Open, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
try {
  $buf = New-Object byte[] (4MB); $done = 0
  while (($n = $src.Read($buf, 0, $buf.Length)) -gt 0) {
    $raw.Write($buf, 0, $n); $done += $n
    Write-Progress -Activity 'Writing Home OS image' -Status "$done / $($src.Length) bytes" -PercentComplete (($done/$src.Length)*100)
  }
  $raw.Flush()
} finally { $src.Dispose(); $raw.Dispose() }
try { Set-Disk -Number $DiskNumber -IsOffline $false -ErrorAction Stop } catch {}
Write-Host "Image written: $done bytes"
$letter = 'E'
try { $esp | Set-Partition -NewDriveLetter $letter -ErrorAction Stop } catch { $letter = ($esp | Get-Volume).DriveLetter }
if (-not $letter) { throw 'Image written, but the ESP could not be assigned a drive letter; copy config files manually before boot.' }
$dest = "${letter}:\"
foreach ($name in $required) { Copy-Item (Join-Path $ConfigDir $name) (Join-Path $dest $name) -Force }
Write-Host "Deployment config copied to ESP $dest"
Write-Host 'Reinsert the USB or safely eject it, then run scripts/verify-usb.ps1.'
