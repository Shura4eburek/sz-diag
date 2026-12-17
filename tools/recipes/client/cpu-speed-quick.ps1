# Fixed-work CPU speed probe + effective frequency. SZ 170087: on a "bad" boot every process burned ~3x CPU time; need a number per boot to compare.
$ErrorActionPreference='SilentlyContinue'
"now=$(Get-Date -f HH:mm:ss) boot=$((Get-CimInstance Win32_OperatingSystem).LastBootUpTime.ToString('HH:mm:ss'))"
Add-Type 'public static class W{public static double Run(){var s=System.Diagnostics.Stopwatch.StartNew();ulong x=1;for(int i=0;i<300000000;i++){x=x*6364136223846793005UL+1442695040888963407UL;}if(x==0)System.Console.Write("");return s.Elapsed.TotalMilliseconds;}}'
$p=Get-Process -Id $PID; [void][W]::Run()
foreach($c in 0,8,16,24){ $p.ProcessorAffinity=[IntPtr]([int64]1 -shl $c); $r=1..3|%{[W]::Run()}; "cpu$c ms: " + (($r|%{[math]::Round($_)}) -join ' ') }
$p.ProcessorAffinity=[IntPtr]([int64]4294967295)
Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation | ? Name -match '_Total$' | % {"$($_.Name) perf%=$($_.PercentProcessorPerformance) MHz=$($_.ProcessorFrequency) limit%=$($_.PercentPerformanceLimit) flags=$($_.PerformanceLimitFlags)"}
Get-WinEvent -FilterHashtable @{LogName='System';ProviderName='Microsoft-Windows-Kernel-Processor-Power';Id=35,36,37,86;StartTime=(Get-Date).AddDays(-2)} | % {"$($_.TimeCreated) $($_.Id)"}
