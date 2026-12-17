# NVMe dropout recon (READ ONLY). Grablya: SZ 170956 - dva 990 PRO otvalivayutsya, a diag.md ne daet
# proshivku, zavodskoy serijnik, PCIe-link NVMe i roditelskiy port (CPU ili chipset), a 47k sobytiy disk/51
# zabivayut vyvod - nuzhny tolko redkie sobytiya vokrug otvala.
$ErrorActionPreference = 'SilentlyContinue'
'=== NVMe: proshivka / serijnik / slot ==='
Get-CimInstance Win32_DiskDrive | Select-Object Index, Model, FirmwareRevision, SerialNumber, PNPDeviceID | Format-List
Get-PhysicalDisk | Select-Object DeviceId, FriendlyName, AdapterSerialNumber, FirmwareVersion, PhysicalLocation | Format-List
'=== NVMe kontrollery: link i tsepochka roditeley ==='
$ctrls = Get-PnpDevice -PresentOnly | Where-Object { $_.InstanceId -match '^PCI\\' -and $_.Class -eq 'SCSIAdapter' }
foreach ($c in $ctrls) {
  "--- $($c.FriendlyName) [$($c.Status)] $($c.InstanceId)"
  foreach ($k in 'DEVPKEY_PciDevice_CurrentLinkSpeed','DEVPKEY_PciDevice_CurrentLinkWidth','DEVPKEY_PciDevice_MaxLinkSpeed','DEVPKEY_PciDevice_MaxLinkWidth','DEVPKEY_Device_LocationInfo','DEVPKEY_Device_DriverVersion') {
    "  $k = $((Get-PnpDeviceProperty -InstanceId $c.InstanceId -KeyName $k).Data)"
  }
  $kids = (Get-PnpDeviceProperty -InstanceId $c.InstanceId -KeyName 'DEVPKEY_Device_Children').Data
  "  children = $($kids -join '; ')"
  $id = $c.InstanceId
  for ($i = 0; $i -lt 8; $i++) {
    $id = (Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_Device_Parent').Data
    if (-not $id) { break }
    "  ^ $((Get-PnpDevice -InstanceId $id).FriendlyName) | $id | $((Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_Device_LocationInfo').Data)"
  }
}
'=== System: ne disk/51, vokrug otvalov ==='
Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='stornvme','storahci','volmgr','Ntfs','Microsoft-Windows-Ntfs','Microsoft-Windows-WHEA-Logger','Microsoft-Windows-WER-SystemErrorReporting','Microsoft-Windows-Kernel-Power','Microsoft-Windows-Kernel-Boot'} |
  Where-Object { $_.Id -notin 50,98 } | Select-Object -First 60 | Sort-Object TimeCreated |
  ForEach-Object { "{0:dd.MM HH:mm:ss} {1}/{2} {3}" -f $_.TimeCreated, $_.ProviderName, $_.Id, (($_.Message -replace '\s+',' ') -replace '^(.{220}).*','$1') }
$e51 = Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='disk'; Id=51}
"disk/51: $($e51.Count), $($e51[-1].TimeCreated) .. $($e51[0].TimeCreated)"
'=== Ntfs/Operational + Storport (errors) ==='
foreach ($l in 'Microsoft-Windows-Ntfs/Operational','Microsoft-Windows-Storage-Storport/Operational','Microsoft-Windows-Storage-Storport/Health') {
  "--- $l"
  Get-WinEvent -FilterHashtable @{LogName=$l; Level=1,2,3} -MaxEvents 4000 | Group-Object Id | Sort-Object Count -Descending |
    Select-Object -First 8 | ForEach-Object { "{0}: {1} sht, {2} .. {3} | {4}" -f $_.Name, $_.Count, $_.Group[-1].TimeCreated, $_.Group[0].TimeCreated, (($_.Group[0].Message -replace '\s+',' ') -replace '^(.{220}).*','$1') }
}
'=== Dampy ==='
Get-ChildItem C:\Windows\Minidump, C:\Windows\MEMORY.DMP, C:\Windows\LiveKernelReports -Recurse -File | Select-Object FullName, Length, LastWriteTime | Format-Table -AutoSize | Out-String -Width 200
'=== Pitanie: ASPM / NVMe ==='
powercfg /getactivescheme
powercfg /q SCHEME_CURRENT SUB_PCIEXPRESS
'=== Dirty bit ==='
fsutil dirty query C:
fsutil dirty query D:
