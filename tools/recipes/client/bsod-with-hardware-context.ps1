# BSOD поточної ОС + на якому залізі кожен (диск переставляли між ПК різних СЗ — граблі 170967/171491:
# сервісний SSD їздив у чужий ПК, і `reboots` змішує падіння з обох машин).
# Залізо — з HKLM\SYSTEM\HardwareConfig (по конфігурації: BIOS/плата + LastUse) і Kernel-Boot/WHEA подій.
param([int]$Days = 5)
$since = (Get-Date).AddDays(-$Days)

"== BugCheck 1001"
Get-WinEvent -FilterHashtable @{LogName='System'; Id=1001; StartTime=$since} -EA SilentlyContinue |
  ? { $_.ProviderName -like '*WER*' -or $_.Message -match '0x000' } |
  Select TimeCreated,@{n='Msg';e={ $m=$_.Message -replace '\s+',' '; $m.Substring(0,[Math]::Min(220,$m.Length)) }} | Format-Table -Auto -Wrap | Out-String -Width 260

"== мінідампи (код @0x38, параметри @0x40)"
Get-ChildItem C:\Windows\Minidump -Filter *.dmp -EA SilentlyContinue | ? LastWriteTime -gt $since | % {
  $fs=[IO.File]::Open($_.FullName,'Open','Read','ReadWrite'); $b=New-Object byte[] 0x60; [void]$fs.Read($b,0,0x60); $fs.Close()
  '{0}  {1}  0x{2:X}  {3}' -f $_.Name,$_.LastWriteTime,[BitConverter]::ToUInt32($b,0x38),((0..3|%{'0x{0:X}' -f [BitConverter]::ToUInt64($b,0x40+8*$_)}) -join ' ')
}
Get-Item C:\Windows\MEMORY.DMP -EA SilentlyContinue | Select Length,LastWriteTime

"== старти ОС і залізо (Kernel-General 12 / Kernel-Power 41 / 6008)"
Get-WinEvent -FilterHashtable @{LogName='System'; Id=12,41,6008,1074; StartTime=$since} -EA SilentlyContinue |
  ? { $_.ProviderName -in 'Microsoft-Windows-Kernel-General','Microsoft-Windows-Kernel-Power','EventLog','User32' } |
  Sort TimeCreated | Select TimeCreated,Id,@{n='Msg';e={ $m=$_.Message -replace '\s+',' '; $m.Substring(0,[Math]::Min(160,$m.Length)) }} | Format-Table -Auto -Wrap | Out-String -Width 240

"== HardwareConfig (кожна плата, на якій стартувала ця ОС)"
$hc = 'HKLM:\SYSTEM\HardwareConfig'
"Current: " + (Get-ItemProperty $hc).LastConfig
Get-ChildItem $hc -EA SilentlyContinue | % {
  $p = Get-ItemProperty $_.PSPath
  $lu = if ($p.LastUse) { try { [DateTime]::FromFileTime([BitConverter]::ToInt64([byte[]]$p.LastUse,0)) } catch { $p.LastUse } } else { '' }
  [pscustomobject]@{ Id=$_.PSChildName; Board="$($p.BaseBoardManufacturer) $($p.BaseBoardProduct)"; BIOS="$($p.BIOSVendor) $($p.BIOSVersion) $($p.BIOSReleaseDate)"; Sys="$($p.SystemManufacturer) $($p.SystemProductName)"; LastUse=$lu }
} | Format-Table -Auto -Wrap | Out-String -Width 260

"== WHEA / disk / storport / usb помилки"
Get-WinEvent -FilterHashtable @{LogName='System'; Level=1,2,3; StartTime=$since} -EA SilentlyContinue |
  ? { $_.ProviderName -match 'WHEA|disk|stor|Ntfs|uaspstor|USBHUB|volmgr|partmgr' } |
  Select -First 40 TimeCreated,Id,ProviderName,@{n='Msg';e={ $m=$_.Message -replace '\s+',' '; $m.Substring(0,[Math]::Min(160,$m.Length)) }} | Format-Table -Auto -Wrap | Out-String -Width 260

"== поточне залізо"
(Get-CimInstance Win32_Processor).Name
$bb = Get-CimInstance Win32_BaseBoard; "$($bb.Manufacturer) $($bb.Product)"
Get-CimInstance Win32_PhysicalMemory | % { "$($_.PartNumber.Trim()) $($_.Capacity/1GB)GB cfg=$($_.ConfiguredClockSpeed)" }
