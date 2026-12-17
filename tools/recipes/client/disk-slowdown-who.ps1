# Kto tormozit disk pryamo seychas (READ ONLY). Grablya: SZ 170956 - pod FurMark + nagruzkoy D skorost D upala
# v 3-4 raza (zapis 260 MB/s vmesto 1 GB/s, chtenie 1.8 vmesto 6.1 GB/s, IO do 227 ms) i ne vosstanovilas posle
# FurMark; nuzhno otlichit vinu diska/shiny ot chuzhogo IO (Windows Update, Defender, indeksator) i CPU.
$ErrorActionPreference = 'SilentlyContinue'
'=== FurMark ==='
Get-Process furmark | Select-Object Id, StartTime, CPU | Format-Table -AutoSize | Out-String
Get-ScheduledTask -TaskName 'szdiag-furmark-*' | ForEach-Object { $i = $_ | Get-ScheduledTaskInfo; "$($_.TaskName) $($_.State) last=$($i.LastRunTime) result=$($i.LastTaskResult)" }
'=== CPU / disk (5 s) ==='
$c = Get-Counter '\Processor(_Total)\% Processor Time', '\Processor(_Total)\% DPC Time', '\Processor(_Total)\% Interrupt Time', '\PhysicalDisk(*)\Disk Read Bytes/sec', '\PhysicalDisk(*)\Disk Write Bytes/sec', '\PhysicalDisk(*)\Avg. Disk sec/Transfer', '\PhysicalDisk(*)\Current Disk Queue Length' -SampleInterval 5 -MaxSamples 1
$c.CounterSamples | Where-Object { $_.InstanceName -ne '_total' -or $_.Path -like '*processor*' } | ForEach-Object { "{0,-70} {1,14:N3}" -f ($_.Path -replace '^\\\\[^\\]+',''), $_.CookedValue }
'=== top IO processes (5 s) ==='
$a = Get-CimInstance Win32_PerfRawData_PerfProc_Process | Select-Object Name, IDProcess, IOReadBytesPersec, IOWriteBytesPersec, PercentProcessorTime
Start-Sleep -Seconds 5
$b = Get-CimInstance Win32_PerfRawData_PerfProc_Process | Select-Object Name, IDProcess, IOReadBytesPersec, IOWriteBytesPersec, PercentProcessorTime
$b | ForEach-Object { $p = $_; $o = $a | Where-Object { $_.IDProcess -eq $p.IDProcess -and $_.Name -eq $p.Name } | Select-Object -First 1
  if ($o) { [pscustomobject]@{ Name=$p.Name; Pid=$p.IDProcess; ReadMBs=[math]::Round(($p.IOReadBytesPersec-$o.IOReadBytesPersec)/5MB,1); WriteMBs=[math]::Round(($p.IOWriteBytesPersec-$o.IOWriteBytesPersec)/5MB,1); CPUpct=[math]::Round(($p.PercentProcessorTime-$o.PercentProcessorTime)/5e7/[Environment]::ProcessorCount*100,1) } } } |
  Where-Object { $_.Name -ne '_Total' -and $_.Name -ne 'Idle' } | Sort-Object { $_.ReadMBs + $_.WriteMBs } -Descending | Select-Object -First 8 | Format-Table -AutoSize | Out-String
'=== po CPU ==='
$b | ForEach-Object { $p = $_; $o = $a | Where-Object { $_.IDProcess -eq $p.IDProcess -and $_.Name -eq $p.Name } | Select-Object -First 1
  if ($o) { [pscustomobject]@{ Name=$p.Name; CPUpct=[math]::Round(($p.PercentProcessorTime-$o.PercentProcessorTime)/5e7/[Environment]::ProcessorCount*100,1) } } } |
  Where-Object { $_.Name -notin '_Total','Idle' } | Sort-Object CPUpct -Descending | Select-Object -First 6 | Format-Table -AutoSize | Out-String
'=== Windows Update / TiWorker / MsMpEng ==='
Get-Process TiWorker, TrustedInstaller, MoUsoCoreWorker, wuauclt, MsMpEng, SearchIndexer, CompatTelRunner | Select-Object Name, Id, StartTime, CPU | Format-Table -AutoSize | Out-String
Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='Microsoft-Windows-WindowsUpdateClient'; StartTime=(Get-Date '17:18')} | Select-Object -First 8 | ForEach-Object { "$($_.TimeCreated) $($_.Id) $(($_.Message -replace '\s+',' ').Substring(0,[Math]::Min(160,($_.Message -replace '\s+',' ').Length)))" }
'=== NVMe link / power ==='
Get-PnpDevice -PresentOnly | Where-Object { $_.InstanceId -match '^PCI\\VEN_144D' } | ForEach-Object { "$($_.InstanceId -replace '.*\\','') gen=$((Get-PnpDeviceProperty -InstanceId $_.InstanceId -KeyName DEVPKEY_PciDevice_CurrentLinkSpeed).Data) x$((Get-PnpDeviceProperty -InstanceId $_.InstanceId -KeyName DEVPKEY_PciDevice_CurrentLinkWidth).Data)" }
powercfg /getactivescheme
& "C:\Windows\System32\nvidia-smi.exe" --query-gpu=pstate,utilization.gpu,power.draw --format=csv,noheader
