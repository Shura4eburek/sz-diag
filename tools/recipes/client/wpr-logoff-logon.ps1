# WPR trace across logoff+logon. SZ 170087: whole-desktop lag exists only while apps start/close (login, restart),
# the event log is silent, manual sampling always came too late. Agent lives in session 0 so the trace survives logoff.
# Stops by itself 25 s after Winlogon 7001 (logon), hard cap 8 min -> cancel.
param([int]$AfterLogon=25,[int]$CapSec=480)
$ErrorActionPreference='Continue'
$dir='C:\Windows\Temp\sz170087'; New-Item $dir -ItemType Directory -Force | Out-Null
$etl="$dir\logoff-logon.etl"; $start=Get-Date
wpr -start CPU -start GPU -start DiskIO -filemode 2>&1 | Out-String
if($LASTEXITCODE -ne 0){ "START FAILED $LASTEXITCODE"; return }
"recording since $($start.ToString('HH:mm:ss'))"
$hit=$null
while(((Get-Date)-$start).TotalSeconds -lt $CapSec){
  $hit=Get-WinEvent -FilterHashtable @{LogName='System';ProviderName='Microsoft-Windows-Winlogon';Id=7001;StartTime=$start} -MaxEvents 1 -EA SilentlyContinue
  if($hit){ break }; Start-Sleep 2 }
if($hit){ "logon at $($hit.TimeCreated.ToString('HH:mm:ss'))"; Start-Sleep $AfterLogon; wpr -stop $etl 'sz170087 logoff-logon' 2>&1 | Out-String; "etl $((Get-Item $etl).Length/1MB) MB" }
else { 'no logon within cap -> cancel'; wpr -cancel 2>&1 | Out-String }
