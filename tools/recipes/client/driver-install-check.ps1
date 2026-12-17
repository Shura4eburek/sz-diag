# Read-only check after bulk driver install (SDI etc.). SZ 170087: need to see what was installed, what failed, and whether the installer is still running.
param([string]$Since='2026-12-03 11:38')
$ErrorActionPreference='SilentlyContinue'; $s=[datetime]$Since
"now=$(Get-Date) boot=$((Get-CimInstance Win32_OperatingSystem).LastBootUpTime)"
'--- installers running'; Get-Process | ? {$_.ProcessName -match '^SDI|drvinst|pnputil|msiexec|setup|install'} | % {"$($_.ProcessName) pid=$($_.Id) start=$($_.StartTime)"}
'--- problem devices'; Get-PnpDevice -PresentOnly | ? {$_.Status -ne 'OK'} | % {"$($_.Status) $($_.Class) $($_.FriendlyName) $($_.InstanceId) code=$((Get-PnpDeviceProperty -InstanceId $_.InstanceId DEVPKEY_Device_ProblemCode).Data)"}
'--- devices with driver (re)installed since'
Get-PnpDevice -PresentOnly | % { $d=$_; $i=(Get-PnpDeviceProperty -InstanceId $d.InstanceId DEVPKEY_Device_InstallDate).Data; if($i -gt $s){ $v=@{}; Get-PnpDeviceProperty -InstanceId $d.InstanceId DEVPKEY_Device_DriverVersion,DEVPKEY_Device_DriverProvider,DEVPKEY_Device_DriverInfPath | % {$v[$_.KeyName]=$_.Data}; "$i | $($d.Status) | $($d.Class) | $($d.FriendlyName) | $($v['DEVPKEY_Device_DriverVersion']) | $($v['DEVPKEY_Device_DriverProvider']) | $($v['DEVPKEY_Device_DriverInfPath'])" } } | sort
'--- new oem inf'; Get-ChildItem C:\Windows\INF\oem*.inf | ? {$_.CreationTime -gt $s} | % {"$($_.CreationTime) $($_.Name)"}
'--- System warn/err'; Get-WinEvent -FilterHashtable @{LogName='System';StartTime=$s;Level=1,2,3} | sort RecordId | select -Last 50 | % {$m=$_.Message -replace '\s+',' '; "$($_.TimeCreated) L$($_.Level) $($_.ProviderName) $($_.Id) $($m.Substring(0,[Math]::Min(140,$m.Length)))"}
'--- PnP install failures (Kernel-PnP 411/442, UserPnp 20001 status)'
Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Kernel-PnP/Configuration';StartTime=$s;Id=411,442} | % {$m=$_.Message -replace '\s+',' '; "$($_.TimeCreated) $($_.Id) $($m.Substring(0,[Math]::Min(220,$m.Length)))"}
'--- setupapi errors'
$on=$false; Get-Content C:\Windows\INF\setupapi.dev.log | % { if($_ -match 'Section start (\d{4}/\d\d/\d\d \d\d:\d\d:\d\d)'){ $on=([datetime]$matches[1] -gt $s) }; if($on -and $_ -match '^!!!'){ $_ } } | group | sort Count -Desc | select -First 25 | % {"$($_.Count)x $($_.Name)"}
'--- reboot pending'; Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'; [bool](Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' PendingFileRenameOperations)
