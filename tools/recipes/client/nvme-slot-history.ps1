# V kakom slote (PCI-put) stoyal NVMe na moment kazhdogo otvala (READ ONLY). Grablya: SZ 170956 - klient
# govorit "otvalivalsya i v M.2_4, i v M.2_2"; nomer porta Storport odin i tot zhe (2), otlichaet tolko AdapterGuid,
# a sam put - prizraki Enum\PCI (VEN_144D) s LocationInformation i datami.
$ErrorActionPreference = 'SilentlyContinue'
$log = 'Microsoft-Windows-Storage-Storport/Operational'
'=== otvaly 500: AdapterGuid ==='
Get-WinEvent -FilterHashtable @{LogName=$log; Id=500} | Sort-Object TimeCreated | ForEach-Object {
  $a = if ($_.Message -match 'Adapter Guid: \{([^}]+)\}') { $Matches[1] }; "{0:dd.MM.yy HH:mm:ss} {1}" -f $_.TimeCreated, $a }
'=== 516 po AdapterGuid i CSTS ==='
Get-WinEvent -FilterHashtable @{LogName=$log; Id=516} | ForEach-Object {
  $d = @{}; ([xml]$_.ToXml()).Event.EventData.Data | ForEach-Object { $d[$_.Name] = $_.'#text' }
  [pscustomobject]@{ T=$_.TimeCreated; K="$($d.AdapterGuid) port=$($d.PortNumber) boot=$($d.BootDevice) $($d.MiniportEventDescription) CSTS=$($d.Parameter2Value)" } } |
  Group-Object K | ForEach-Object { "$($_.Count) x $($_.Name) | $($_.Group[-1].T) .. $($_.Group[0].T)" }
'=== NVMe-kontrollery, vklyuchaya prizraki ==='
Get-PnpDevice | Where-Object { $_.InstanceId -match '^PCI\\VEN_144D' } | ForEach-Object {
  $p = @{}; Get-PnpDeviceProperty -InstanceId $_.InstanceId | ForEach-Object { $p[$_.KeyName] = $_.Data }
  "{0} | {1} | {2}" -f $_.Status, $_.InstanceId, $p['DEVPKEY_Device_LocationInfo']
  "   install {0} | first {1} | arrival {2} | removal {3}" -f $p['DEVPKEY_Device_InstallDate'], $p['DEVPKEY_Device_FirstInstallDate'], $p['DEVPKEY_Device_LastArrivalDate'], $p['DEVPKEY_Device_LastRemovalDate']
  "   parent {0}" -f $p['DEVPKEY_Device_Parent']
  "   path {0}" -f ($p['DEVPKEY_Device_LocationPaths'] -join ' ; ') }
