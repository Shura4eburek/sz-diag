$OutputEncoding = [Console]::OutputEncoding = [Text.Encoding]::UTF8
# Откуда пришёл шкодник: таймлайн вокруг момента заражения (СЗ 170697 — задача \SysCheck2
# создана пользователем 25.11 18:14:22, файлы xmrig/исключения Defender — 20:48).
# Только чтение. Источники, которые есть на типовой винде без Sysmon и аудита:
#  - BAM (Services\bam\State\UserSettings\<SID>) — путь exe + время ПОСЛЕДНЕГО запуска;
#  - журнал Windows PowerShell (400/600 — командная строка движка) и PowerShell/Operational 4104
#    (подозрительные script block'и Windows пишет сама, даже без включённого логирования);
#  - файлы, созданные в окне времени, по всему профилю и D:\ (дропперы, распакованные архивы);
#  - Defender: история обнаружений и события 1116/1117/5001/5007;
#  - Application: MsiInstaller/Application Error в окне.
#
#   szcli exec <СЗ> -f tools/recipes/client/infection-source-timeline.ps1 --param From='2026-11-25 17:30' --param To='2026-11-25 21:00' --timeout 300

$From = '2026-11-25 17:30'
$To   = '2026-11-25 21:00'

$ErrorActionPreference = 'SilentlyContinue'
$f = [datetime]$From; $t = [datetime]$To
function In($d) { $d -ge $f -and $d -le $t }

'== BAM: запуски exe в окне'
Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Services\bam\State\UserSettings' | % {
    $sid = $_.PSChildName; $k = Get-Item $_.PSPath
    foreach ($n in $k.GetValueNames()) {
        $v = $k.GetValue($n)
        if ($v -is [byte[]] -and $v.Length -ge 8) {
            $d = [datetime]::FromFileTime([BitConverter]::ToInt64($v, 0))
            if (In $d) { [pscustomobject]@{ T = $d; Sid = $sid.Split('-')[-1]; Exe = $n } }
        }
    }
} | sort T | % { "{0:dd.MM HH:mm:ss} [{1}] {2}" -f $_.T, $_.Sid, $_.Exe }

'== Windows PowerShell 400/600 (командная строка) в окне'
Get-WinEvent -FilterHashtable @{ LogName = 'Windows PowerShell'; StartTime = $f; EndTime = $t } | ? { $_.Id -in 400, 600, 403 } | % {
    $cl = ($_.Message -split "`n" | ? { $_ -match 'HostApplication=' } | select -First 1).Trim()
    "{0:dd.MM HH:mm:ss} {1} {2}" -f $_.TimeCreated, $_.Id, $cl
} | select -Unique | select -First 40

'== PowerShell/Operational 4104 (script block) в окне'
Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-PowerShell/Operational'; Id = 4104; StartTime = $f; EndTime = $t } | select -First 15 | % {
    $txt = ($_.Properties[2].Value -replace '\s+', ' ')
    "{0:dd.MM HH:mm:ss} {1}" -f $_.TimeCreated, $txt.Substring(0, [Math]::Min(400, $txt.Length))
}

'== Defender в окне (1116 обнаружено, 1117 действие, 5001 RTP выкл, 5007 настройки)'
Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Windows Defender/Operational'; StartTime = $f; EndTime = $t } | ? { $_.Id -in 1116, 1117, 1118, 1119, 5001, 5004, 5007, 5010, 5012 } | % {
    $m = ($_.Message -split "`n" | ? { $_ -match 'Name:|Имя:|Path:|Путь:|New value|Новое значение|Process Name|Имя процесса' }) -join ' | '
    "{0:dd.MM HH:mm:ss} {1} {2}" -f $_.TimeCreated, $_.Id, ($m -replace '\s+', ' ')
} | select -First 30
'-- история угроз Defender (за всё время)'
Get-MpThreatDetection | % { "{0} {1} {2} {3}" -f $_.InitialDetectionTime, $_.ThreatID, $_.ActionSuccess, ($_.Resources -join ';') }
Get-MpThreat | % { "{0} {1} {2}" -f $_.ThreatName, $_.SeverityID, $_.IsActive }

'== Application: установщики и падения в окне'
Get-WinEvent -FilterHashtable @{ LogName = 'Application'; StartTime = $f; EndTime = $t } | ? { $_.ProviderName -match 'MsiInstaller|Application Error|Windows Error Reporting|SecurityCenter' } | % {
    "{0:dd.MM HH:mm:ss} {1} {2}" -f $_.TimeCreated, $_.ProviderName, (($_.Message -replace '\s+', ' ').Substring(0, [Math]::Min(220, ($_.Message -replace '\s+', ' ').Length)))
} | select -First 25

'== файлы, созданные в окне (профили, ProgramData, D:\, без шума)'
$roots = @('C:\Users', 'C:\ProgramData', 'D:\') | ? { Test-Path $_ }
$skip = '\\(steamapps|shadercache|Steam\\appcache|Microsoft\\Edge|Google\\Chrome|INetCache|WebCache|Packages|Windows\\Notifications|CrashDumps|szdiag|SystemHealth\\Update\\(getthem|nig|psutil|requests|urllib3|certifi|idna|charset))\\'
Get-ChildItem $roots -Recurse -File -Force | ? { (In $_.CreationTime) -and $_.FullName -notmatch $skip } |
    sort CreationTime | select -First 120 | % { "{0:dd.MM HH:mm:ss} {1,12} {2}" -f $_.CreationTime, $_.Length, $_.FullName }

'== папки, созданные в окне (распакованные архивы)'
Get-ChildItem $roots -Recurse -Directory -Force -Depth 4 | ? { (In $_.CreationTime) -and $_.FullName -notmatch $skip } |
    sort CreationTime | select -First 60 | % { "{0:dd.MM HH:mm:ss} {1}" -f $_.CreationTime, $_.FullName }
