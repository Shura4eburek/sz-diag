# Compare recent boots: what ran / logged in the boot window. SZ 170087: lag on some boots and not on others, no process history in System log.
param([string]$From='2026-12-03 11:38',[int]$WindowSec=150)
$ErrorActionPreference='SilentlyContinue'
$boots=@(Get-WinEvent -FilterHashtable @{LogName='System';ProviderName='Microsoft-Windows-Kernel-General';Id=12;StartTime=[datetime]$From} | sort TimeCreated | % TimeCreated)
"now=$(Get-Date -f HH:mm:ss) boots: " + (($boots | % {$_.ToString('HH:mm:ss')}) -join ' ')
$logs='System','Application','Microsoft-Windows-Windows Defender/Operational','Microsoft-Windows-TaskScheduler/Operational','Microsoft-Windows-WindowsUpdateClient/Operational','Microsoft-Windows-AppXDeploymentServer/Operational','Microsoft-Windows-Kernel-PnP/Configuration','Microsoft-Windows-Bits-Client/Operational','Microsoft-Windows-DeviceSetupManager/Admin','Microsoft-Windows-Store/Operational','Setup'
$tab=@{}; $n=0
foreach($b in $boots){ $n++; foreach($l in $logs){ Get-WinEvent -FilterHashtable @{LogName=$l;StartTime=$b;EndTime=$b.AddSeconds($WindowSec)} | % { $k="$($l -replace 'Microsoft-Windows-','') | $($_.ProviderName -replace 'Microsoft-Windows-','') | $($_.Id)"; if(-not $tab[$k]){$tab[$k]=@(0)*($boots.Count+1)}; $tab[$k][$n]++ } } }
'--- event counts that DIFFER between boots'
$tab.Keys | sort | % { $v=$tab[$_][1..$boots.Count]; if(($v | select -Unique).Count -gt 1){ "$($v -join ' ') | $_" } }
'--- shutdown durations (1074 -> KG13) and servicing between'
Get-WinEvent -FilterHashtable @{LogName='System';StartTime=[datetime]$From;Id=1074,13,109,19,43,577} | ? ProviderName -match 'User32|Kernel-General|Kernel-Power|WindowsUpdateClient' | sort RecordId | % {$m=$_.Message -replace '\s+',' '; "$($_.TimeCreated.ToString('HH:mm:ss')) $($_.ProviderName -replace 'Microsoft-Windows-','') $($_.Id) $($m.Substring(0,[Math]::Min(110,$m.Length)))"}
'--- boot perf 100/101/103/109/110'
Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Diagnostics-Performance/Operational';StartTime=[datetime]$From} | sort TimeCreated | % { $e=([xml]$_.ToXml()).Event.EventData.Data; $h=@{}; $e|%{$h[$_.Name]=$_.'#text'}; "$($_.TimeCreated.ToString('HH:mm:ss')) id=$($_.Id) boot=$($h['BootTime']) main=$($h['MainPathBootTime']) post=$($h['BootPostBootTime']) explorer=$($h['BootExplorerInit']) apps=$($h['BootNumStartupApps']) name=$($h['Name']) total=$($h['TotalTime'])" }
'--- prefetch touched per boot window'
$pf=Get-ChildItem C:\Windows\Prefetch\*.pf; "count=$($pf.Count)"; foreach($b in $boots){ "[$($b.ToString('HH:mm:ss'))] " + (($pf | ? {$_.LastWriteTime -ge $b -and $_.LastWriteTime -lt $b.AddSeconds($WindowSec)} | % {$_.BaseName -replace '-[0-9A-F]{8}$',''}) -join ' ') }
'--- cpu now'; Get-Process | sort CPU -Desc | select -First 12 | % {"$([math]::Round($_.CPU,1))s $($_.ProcessName) $($_.StartTime.ToString('HH:mm:ss'))"}
'--- mouse/driver/mem state'; Get-PnpDevice -Class Mouse -PresentOnly | % { (Get-PnpDeviceProperty -InstanceId $_.InstanceId DEVPKEY_Device_UpperFilters,DEVPKEY_Device_LowerFilters,DEVPKEY_Device_LocationInfo).Data -join ',' }
Get-CimInstance Win32_PhysicalMemory | % ConfiguredClockSpeed
Get-ChildItem C:\Windows\INF\oem*.inf | ? CreationTime -gt ([datetime]'2026-12-03 11:50') | % {"$($_.CreationTime) $($_.Name)"}
[bool](Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager').PendingFileRenameOperations
wpr -status; Get-ChildItem C:\Windows\Temp\sz170087\*.etl | % {"$($_.Name) $($_.Length)"}
