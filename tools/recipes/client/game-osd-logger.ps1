$OutputEncoding = [Console]::OutputEncoding = [Text.Encoding]::UTF8
# Игровой оверлей (RTSS) + запись показателей, пока оператор играет (СЗ 170697, статтеры PUBG).
#
# Зачем: оператору нужно видеть FPS / 1% low / фризы и сенсоры прямо в игре, а нам — тот же
# ряд в CSV, чтобы потом привязать каждый фриз к нагрузке и температурам. Настраивать
# Afterburner руками через его cfg не стали: формат профиля (`[Source ...]`, ShowInOSD)
# не документирован, а у свежей установки профиль почти пустой. Вместо этого свой процесс
# пишет текст прямо в слот OSD RTSS (shared memory `RTSSSharedMemoryV2`, как AIDA/HWiNFO).
#
# Грабли, зашитые здесь:
#  - Shared memory RTSS живёт в namespace СЕАНСА ПОЛЬЗОВАТЕЛЯ: из session 0 агента
#    OpenExisting('RTSSSharedMemoryV2') = «файл не найден». AIDA64_SensorValues видна и оттуда.
#    Поэтому воркер запускается задачей в интерактивном сеансе (/it /rl highest — RTSS
#    поднят с повышением, писать в его память из medium integrity нельзя).
#  - Консольное окно поверх игры в безрамочном режиме выбивает игру из фокуса —
#    запуск через wscript (окно 0), не powershell -WindowStyle Hidden (мелькает).
#  - Счётчики производительности на русской Windows локализованы, Get-Counter с английскими
#    именами падает — берём Win32_PerfFormattedData_* (имена классов не локализуются).
#  - 1% low честно считается только покадрово: PresentMon (ETW, в процесс игры не лезет —
#    с BattlEye совместимо). RTSS-fps — запасной, если PresentMon кадров не дал.
#  - Тексты OSD — латиницей: OSD RTSS в ANSI-кодировке системы, кириллица шрифтом RTSS не
#    гарантирована; знак ° (0xB0) одинаков в 1251/1252 — пишем через Encoding.Default.
#
# Запуск / статус / стоп (exec идёт от агента, сам ставит задачу в сеанс пользователя):
#   szcli push <СЗ> presentmon
#   szcli exec <СЗ> -f tools/recipes/client/game-osd-logger.ps1 --param Mode=start --param Game=TslGame.exe
#   szcli exec <СЗ> -f tools/recipes/client/game-osd-logger.ps1 --param Mode=status
#   szcli exec <СЗ> -f tools/recipes/client/game-osd-logger.ps1 --param Mode=stop
#   szcli pull <СЗ> C:\ProgramData\szdiag\osd\*.csv
#
# Выход: C:\ProgramData\szdiag\osd\sensors-<время>.csv (1 строка/с, flush — переживает вырубон)
#        C:\ProgramData\szdiag\osd\frames-<время>.csv (PresentMon, каждый кадр)

$Mode  = 'start'
$Game  = 'TslGame.exe'
$Hours = 6

$ErrorActionPreference = 'Stop'
$dir  = 'C:\ProgramData\szdiag\osd'
$task = 'szdiag-osd'
New-Item -ItemType Directory -Force -Path $dir | Out-Null

if ($Mode -eq 'status') {
    $w = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | ? { $_.CommandLine -match 'osd\\worker.ps1' }
    $pm = Get-Process PresentMon -ErrorAction SilentlyContinue
    "воркер: {0}   PresentMon: {1}" -f ($(if ($w) { "жив, pid $($w.ProcessId)" } else { 'нет' })), ($(if ($pm) { "жив, pid $($pm.Id)" } else { 'нет' }))
    Get-ChildItem $dir -Filter *.csv | Sort LastWriteTime | Select -Last 4 | % { "{0}  {1:N1} МБ  {2:HH:mm:ss}" -f $_.Name, ($_.Length/1MB), $_.LastWriteTime }
    $last = Get-ChildItem $dir -Filter 'sensors-*.csv' | Sort LastWriteTime | Select -Last 1
    if ($last) { '--- последние строки'; Get-Content $last.FullName -Tail 5 }
    if (Test-Path "$dir\worker.log") { '--- worker.log'; Get-Content "$dir\worker.log" -Tail 8 }
    return
}

if ($Mode -eq 'stop') {
    New-Item -ItemType File -Force -Path "$dir\stop.flag" | Out-Null
    Start-Sleep 4
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | ? { $_.CommandLine -match 'osd\\worker.ps1' } | % { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Get-Process PresentMon -ErrorAction SilentlyContinue | Stop-Process -Force
    schtasks /delete /tn $task /f 2>$null | Out-Null
    Remove-Item "$dir\stop.flag" -Force -ErrorAction SilentlyContinue
    'остановлено, задача снята. Файлы:'
    Get-ChildItem $dir -Filter *.csv | % { "  {0}  {1:N1} МБ" -f $_.FullName, ($_.Length/1MB) }
    return
}

# --- start ---
# прежний воркер — до копирования PresentMon.exe (занятый файл не перезаписать)
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | ? { $_.CommandLine -match 'osd\\worker.ps1' } | % { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Get-Process PresentMon -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep 2
$pmSrc = Get-ChildItem 'C:\Users\*\Desktop\*\tools\presentmon\PresentMon.exe', 'C:\Users\*\Desktop\*\*\tools\presentmon\PresentMon.exe' -ErrorAction SilentlyContinue | Select -First 1
if ($pmSrc) { Copy-Item $pmSrc.FullName "$dir\PresentMon.exe" -Force } elseif (-not (Test-Path "$dir\PresentMon.exe")) { 'PresentMon не доставлен (szcli push <СЗ> presentmon) — пишу без покадровых данных' }

$user = (Get-CimInstance Win32_ComputerSystem).UserName
if (-not $user) { 'в сеансе никто не залогинен — оверлей некуда выводить'; return }

$worker = @'
param([string]$Game, [double]$Hours)
$ErrorActionPreference = 'Continue'
$dir = 'C:\ProgramData\szdiag\osd'
$log = "$dir\worker.log"
function L($m) { Add-Content $log ("{0:HH:mm:ss} {1}" -f (Get-Date), $m) }
Remove-Item "$dir\stop.flag" -Force -ErrorAction SilentlyContinue
$ts = Get-Date -Format 'yyyyMMdd-HHmmss'
$framesCsv = "$dir\frames-$ts.csv"
$sensCsv   = "$dir\sensors-$ts.csv"
L "старт: игра $Game, $Hours ч, $sensCsv"

# Грабля: PresentMon держит свой --output_file эксклюзивно — читать CSV на лету нельзя
# («файл используется другим процессом»). Поэтому --output_stdout: строки забирает C#-класс
# (обработчик OutputDataReceived — в PowerShell без runspace его не повесить), сам пишет
# frames.csv и отдаёт frametime очередью.
Add-Type -TypeDefinition @"
using System; using System.IO; using System.Text; using System.Diagnostics; using System.Collections.Concurrent;
public class PmTee {
    public ConcurrentQueue<double> Q = new ConcurrentQueue<double>();
    public Process P; StreamWriter W; int iFt = -1;
    public void Start(string exe, string args, string csv) {
        W = new StreamWriter(csv, false, new UTF8Encoding(false));
        var psi = new ProcessStartInfo(exe, args);
        psi.UseShellExecute = false; psi.RedirectStandardOutput = true; psi.RedirectStandardError = true; psi.CreateNoWindow = true;
        P = new Process(); P.StartInfo = psi;
        P.OutputDataReceived += (s, e) => { if (e.Data != null) Line(e.Data); };
        P.ErrorDataReceived += (s, e) => { };
        P.Start(); P.BeginOutputReadLine(); P.BeginErrorReadLine();
    }
    void Line(string ln) {
        lock (W) W.WriteLine(ln);
        var c = ln.Split(',');
        if (iFt < 0) { iFt = Array.IndexOf(c, "MsBetweenPresents"); if (iFt < 0) iFt = Array.IndexOf(c, "FrameTime"); return; }
        if (c[0] == "Application" || c.Length <= iFt) return;
        double ms;
        if (double.TryParse(c[iFt], System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out ms) && ms > 0) Q.Enqueue(ms);
    }
    public void Flush() { lock (W) W.Flush(); }
    public void Stop() { try { if (!P.HasExited) P.Kill(); } catch { } lock (W) { W.Flush(); W.Close(); } }
}
"@
$pm = $null
if (Test-Path "$dir\PresentMon.exe") {
    $pm = New-Object PmTee
    $pm.Start("$dir\PresentMon.exe", "--process_name $Game --output_stdout --stop_existing_session --session_name SzDiagOsd", $framesCsv)
    L "PresentMon pid $($pm.P.Id) (stdout)"
}

# --- RTSS shared memory ---
$OWNER = 'SzDiagOsd'
function Open-Rtss {
    try {
        $m = [IO.MemoryMappedFiles.MemoryMappedFile]::OpenExisting('RTSSSharedMemoryV2', [IO.MemoryMappedFiles.MemoryMappedFileRights]::ReadWrite)
        $v = $m.CreateViewAccessor(0, 0, [IO.MemoryMappedFiles.MemoryMappedFileAccess]::ReadWrite)
        # 'RTSS' в C — многосимвольная константа 0x52545353 (в байтах 'SSTR'), не ASCII-порядок
        if ($v.ReadUInt32(0) -ne 0x52545353) { return $null }
        return @{ M = $m; V = $v }
    } catch { return $null }
}
function Read-Str($v, [long]$off, [int]$len) {
    $b = New-Object byte[] $len; [void]$v.ReadArray($off, $b, 0, $len)
    $z = [Array]::IndexOf($b, [byte]0); if ($z -lt 0) { $z = $len }
    [Text.Encoding]::ASCII.GetString($b, 0, $z)
}
function Write-Str($v, [long]$off, [int]$len, [string]$s) {
    $b = New-Object byte[] $len
    $src = [Text.Encoding]::Default.GetBytes($s); [Array]::Copy($src, $b, [Math]::Min($src.Length, $len - 1))
    $v.WriteArray($off, $b, 0, $len)
}
function Get-Slot($r) {
    $v = $r.V; $ver = $v.ReadUInt32(4); $es = $v.ReadUInt32(20); $ao = $v.ReadUInt32(24); $an = $v.ReadUInt32(28)
    foreach ($pass in 0, 1) {
        for ($i = 1; $i -lt $an; $i++) {
            $o = [long]$ao + [long]$i * $es
            $own = Read-Str $v ($o + 256) 256
            if ($pass -eq 0 -and $own -eq $OWNER) { return $o }
            if ($pass -eq 1 -and $own -eq '') { Write-Str $v ($o + 256) 256 $OWNER; return $o }
        }
    }
    return $null
}
function Set-Osd($r, [string]$text) {
    $v = $r.V; $o = Get-Slot $r; if ($null -eq $o) { return }
    if ($v.ReadUInt32(4) -ge 0x20007) { Write-Str $v ($o + 512) 4096 $text } else { Write-Str $v $o 256 $text }
    $v.Write(32, [uint32]($v.ReadUInt32(32) + 1))   # dwOSDFrame++ — RTSS перечитывает OSD
}
function Clear-Osd($r) {
    if (-not $r) { return }
    $v = $r.V; $o = Get-Slot $r; if ($null -eq $o) { return }
    Write-Str $v $o 256 ''; Write-Str $v ($o + 512) 4096 ''; Write-Str $v ($o + 256) 256 ''
    $v.Write(32, [uint32]($v.ReadUInt32(32) + 1))
}
function Rtss-Fps($r, [string]$exe) {
    $v = $r.V; $es = $v.ReadUInt32(8); $ao = $v.ReadUInt32(12); $an = $v.ReadUInt32(16)
    $best = $null
    for ($i = 0; $i -lt $an; $i++) {
        $o = [long]$ao + [long]$i * $es
        if ($v.ReadUInt32($o) -eq 0) { continue }
        $name = Read-Str $v ($o + 4) 260
        if ($name -notmatch [regex]::Escape($exe)) { continue }
        $t0 = $v.ReadUInt32($o + 268); $t1 = $v.ReadUInt32($o + 272); $fr = $v.ReadUInt32($o + 276)
        if ($t1 -gt $t0) { $best = 1000.0 * $fr / ($t1 - $t0) }
    }
    $best
}

# --- AIDA64 shared memory ---
# --- Afterburner (MAHM) — частота, мощность, температура CPU точнее AIDA: у старой AIDA на Zen5
# нет ни VID, ни мощности пакета, а «CPU Core» с Super I/O врёт (1.63 В на X3D).
# Память MAHM, как и RTSS, живёт в namespace сеанса. Запись: имя [260] … float data @1300.
function Mahm {
    $h = @{}
    try {
        $m = [IO.MemoryMappedFiles.MemoryMappedFile]::OpenExisting('MAHMSharedMemory')
        $v = $m.CreateViewAccessor()
        if ($v.ReadUInt32(0) -eq 0x4D41484D) {
            $hs = $v.ReadUInt32(8); $n = $v.ReadUInt32(12); $es = $v.ReadUInt32(16)
            for ($i = 0; $i -lt $n; $i++) {
                $o = [long]$hs + [long]$i * $es
                $name = Read-Str $v $o 260
                if ($name -match '^(CPU usage|CPU clock|CPU power|CPU temperature|CPU1 temperature)$') { $h[$name] = $v.ReadSingle($o + 1300) }
            }
        }
        $v.Dispose(); $m.Dispose()
    } catch {}
    $h
}
# Чужой слот, оставшийся от убитого процесса (AIDA с HWMonEnableRTSS=1, убитая Stop-Process),
# RTSS показывает вечно — владелец сам не почистил. Чистим всё, кроме своего слота.
function Clear-Foreign($r) {
    $v = $r.V; $es = $v.ReadUInt32(20); $ao = $v.ReadUInt32(24); $an = $v.ReadUInt32(28)
    for ($i = 1; $i -lt $an; $i++) {
        $o = [long]$ao + [long]$i * $es
        $own = Read-Str $v ($o + 256) 256
        if ($own -and $own -ne $OWNER -and $own -match 'AIDA') {
            Write-Str $v $o 256 ''; Write-Str $v ($o + 512) 4096 ''; Write-Str $v ($o + 256) 256 ''
            L "очищен чужой слот OSD: $own"
        }
    }
    $v.Write(32, [uint32]($v.ReadUInt32(32) + 1))
}
# Встроенный график RTSS (v2.12+): объект 'GR00' в буфере слота (смещение 4608 от начала слота),
# в тексте — <OBJ=смещение>. Заголовок: sig,size,width,height,margin (5×DWORD), flags, min, max, count, float[].
function Set-Graph($r, [float[]]$data, [int]$w, [int]$h, [float]$min, [float]$max) {
    $v = $r.V; $o = Get-Slot $r; if ($null -eq $o) { return $false }
    $b = [long]$o + 4608
    $v.Write($b, [uint32]0x47523030); $v.Write($b + 4, [uint32](36 + 4 * $data.Length))
    $v.Write($b + 8, [int]$w); $v.Write($b + 12, [int]$h); $v.Write($b + 16, [int]1)
    $v.Write($b + 20, [uint32]0); $v.Write($b + 24, [float]$min); $v.Write($b + 28, [float]$max); $v.Write($b + 32, [uint32]$data.Length)
    for ($k = 0; $k -lt $data.Length; $k++) { $v.Write($b + 36 + 4 * $k, [float]$data[$k]) }
    $true
}

function Aida {
    $h = @{}
    try {
        $m = [IO.MemoryMappedFiles.MemoryMappedFile]::OpenExisting('AIDA64_SensorValues')
        $v = $m.CreateViewAccessor(); $b = New-Object byte[] 65536; [void]$v.ReadArray(0, $b, 0, 65536)
        $s = [Text.Encoding]::ASCII.GetString($b).Split([char]0)[0]
        $v.Dispose(); $m.Dispose()
        foreach ($e in ([xml]"<r>$s</r>").r.ChildNodes) { $h[$e.id] = $e.value }
    } catch {}
    $h
}

function N($x, [string]$fmt) {
    if ($null -eq $x -or "$x" -eq '') { return '' }
    if ($fmt -and ($x -is [double])) { return $x.ToString($fmt, [Globalization.CultureInfo]::InvariantCulture) }
    return "$x"
}

$win = New-Object 'System.Collections.Generic.Queue[object]'   # (ticks, ms) за 60 с
$st50 = 0; $st100 = 0; $framesTotal = 0
function Read-Frames {
    $new = New-Object 'System.Collections.Generic.List[double]'
    if (-not $pm) { return ,$new }
    $ms = 0.0
    while ($pm.Q.TryDequeue([ref]$ms)) { $new.Add($ms) }
    $pm.Flush()
    return ,$new
}

$sw = [IO.StreamWriter]::new($sensCsv, $false, [Text.Encoding]::UTF8)
$sw.AutoFlush = $true
$sw.WriteLine('time,fps,fps_1pct_low_60s,ft_avg_ms,ft_max_ms,frames,stutter50_total,stutter100_total,rtss_fps,cpu_temp_c,cpu_load_pct,cpu_core_max_pct,cpu_eff_mhz,gpu_temp_c,gpu_load_pct,gpu_clock_mhz,gpu_mem_mhz,gpu_power_w,vram_used_mb,ram_free_mb,mobo_temp_c,ssd_temp_c,ssd_temp2_c,vcpu_v,fps_01pct_low_60s,cpu_power_w,cpu_clock_mhz,gpu_v,vram_total_mb,ram_used_mb,ram_total_mb')
$rtss = Open-Rtss
L ("RTSS shm: " + $(if ($rtss) { 'есть' } else { 'нет' }))
if ($rtss) { try { Clear-Foreign $rtss } catch { L "чистка слотов: $_" } }
$ramTotalMb = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1MB)
$smi = "$env:SystemRoot\System32\nvidia-smi.exe"
$start = Get-Date; $deadline = $start.AddHours($Hours)
$inv = [Globalization.CultureInfo]::InvariantCulture

try {
while ((Get-Date) -lt $deadline -and -not (Test-Path "$dir\stop.flag")) {
    $t0 = Get-Date
    if (-not $rtss) { $rtss = Open-Rtss }

    # кадры
    $fr = Read-Frames
    $now = [DateTime]::UtcNow.Ticks
    $sum = 0.0; $max = 0.0
    foreach ($ms in $fr) { $win.Enqueue(@($now, $ms)); $sum += $ms; if ($ms -gt $max) { $max = $ms }; if ($ms -gt 50) { $st50++ }; if ($ms -gt 100) { $st100++ } }
    $framesTotal += $fr.Count
    while ($win.Count -gt 0 -and ($now - $win.Peek()[0]) -gt 600000000) { [void]$win.Dequeue() }
    $fps = if ($sum -gt 0) { 1000.0 * $fr.Count / $sum } else { $null }
    $ftAvg = if ($fr.Count) { $sum / $fr.Count } else { $null }
    $low = $null; $low01 = $null
    if ($win.Count -ge 100) {
        $arr = New-Object double[] $win.Count; $j = 0; foreach ($e in $win) { $arr[$j++] = $e[1] }
        [Array]::Sort($arr); $p99 = $arr[[int][Math]::Floor(0.99 * ($arr.Length - 1))]
        if ($p99 -gt 0) { $low = 1000.0 / $p99 }
        $p999 = $arr[[int][Math]::Floor(0.999 * ($arr.Length - 1))]; if ($p999 -gt 0) { $low01 = 1000.0 / $p999 }
    }
    $rfps = if ($rtss) { try { Rtss-Fps $rtss $Game } catch { $null } } else { $null }

    # CPU / RAM
    $cpuLoad = $null; $coreMax = $null; $mhz = $null; $ramFree = $null
    try {
        $pi = Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation -Property Name, PercentProcessorTime, PercentProcessorPerformance, ProcessorFrequency
        $tot = $pi | ? Name -eq '_Total'
        $cores = $pi | ? { $_.Name -notmatch '_Total' }
        # PercentProcessorUtility учитывает буст выше базовой частоты и на 9800X3D упирается в 100 —
        # для загрузки берём PercentProcessorTime
        $cpuLoad = [double]$tot.PercentProcessorTime
        $coreMax = ($cores | Measure-Object PercentProcessorTime -Maximum).Maximum
        $mhz = [Math]::Round([double]$tot.ProcessorFrequency * [double]$tot.PercentProcessorPerformance / 100)
        $ramFree = (Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory -Property AvailableMBytes).AvailableMBytes
    } catch {}

    # GPU
    $g = @($null) * 7
    try { $g = (& $smi --query-gpu=temperature.gpu,utilization.gpu,clocks.gr,clocks.mem,power.draw,memory.used,memory.total --format=csv,noheader,nounits 2>$null | Select -First 1).Split(',') | % { $_.Trim() } } catch {}

    $a = Aida
    $mh = Mahm
    $ramUsed = if ($ramFree) { $ramTotalMb - [double]$ramFree } else { $null }
    # Грабля: $(if ...) без вывода внутри литерала @(...) роняет элементы и сдвигает колонки —
    # строку собираем в типизированный список, каждое значение через N().
    $nFr = if ($fr) { $fr.Count } else { 0 }
    $cells = New-Object 'System.Collections.Generic.List[string]'
    foreach ($x in @(
        (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'),
        (N $fps 'F1'), (N $low 'F1'), (N $ftAvg 'F2'), (N $(if ($nFr) { $max } else { $null }) 'F2'),
        "$nFr", "$st50", "$st100", (N $rfps 'F1'),
        (N $a['TCPU']), (N $cpuLoad), (N $coreMax), (N $mhz),
        (N $g[0]), (N $g[1]), (N $g[2]), (N $g[3]), (N $g[4]), (N $g[5]), (N $ramFree),
        (N $a['TMOBO']), (N $a['THDD1']), (N $a['THDD1TS2']), (N $a['VCPU']),
        (N $low01 'F1'), (N $mh['CPU power'] 'F1'), (N $mh['CPU clock'] 'F0'), (N $a['VGPU1']), (N $g[6]), (N $ramUsed), (N $ramTotalMb))) { $cells.Add([string]$x) }
    $sw.WriteLine([string]::Join(',', $cells))

    if ($rtss) {
        # Вид — по просьбе оператора, ничего лишнего: FPS (сейчас / 1% / 0.1%), график кадров,
        # CPU и GPU (нагрузка, частота, напряжение, мощность, температура), VRAM и RAM «занято / всего».
        # Колонки — паддингом (шрифт моноширинный), <A=n> съедает пробелы. Напряжение CPU: на этой
        # связке (AIDA 8.40 + Zen5) честного источника нет — «--», а не враньё Super I/O.
        function P($x, [int]$w, [string]$f = 'F0') {
            $s = if ($null -eq $x -or "$x" -eq '') { '--' } else { try { ([double]$x).ToString($f, $inv) } catch { "$x" } }
            $s.PadLeft($w)
        }
        if ($fps) { $holdFps = $fps; $holdAt = Get-Date }
        elseif ($holdAt -and ((Get-Date) - $holdAt).TotalSeconds -le 3) { $fps = $holdFps }
        $fpsNow = if ($fps) { $fps } elseif ($rfps) { $rfps } else { $null }
        $el = (Get-Date) - $start

        # график: последние ~2400 кадров (≈10 с), по 12 кадров в точку — максимум, чтобы фриз не сгладился
        $gData = $null
        if ($win.Count -ge 24) {
            $take = [Math]::Min(2400, $win.Count); $all = $win.ToArray(); $from = $all.Length - $take
            $pts = [int][Math]::Ceiling($take / 12.0); $gData = New-Object float[] $pts
            for ($q = 0; $q -lt $pts; $q++) {
                $mx = 0.0
                for ($z = $from + $q * 12; $z -lt [Math]::Min($all.Length, $from + ($q + 1) * 12); $z++) { if ($all[$z][1] -gt $mx) { $mx = $all[$z][1] } }
                $gData[$q] = [float][Math]::Min(50.0, $mx)
            }
        }
        $graph = ''
        if ($gData -and $rtss.V.ReadUInt32(4) -ge 0x2000C) { if (Set-Graph $rtss $gData -46 -3 0 50) { $graph = '<OBJ=00000000>' } }

        $cpuT = if ($mh['CPU temperature']) { $mh['CPU temperature'] } elseif ($mh['CPU1 temperature']) { $mh['CPU1 temperature'] } else { $a['TCPU'] }
        $cpuL = if ($mh['CPU usage']) { $mh['CPU usage'] } else { $cpuLoad }
        $cpuF = if ($mh['CPU clock']) { [double]$mh['CPU clock'] / 1000 } elseif ($mhz) { [double]$mhz / 1000 } else { $null }
        $gF   = if ($g[2]) { [double]$g[2] / 1000 } else { $null }
        $vU   = if ($g[5]) { [double]$g[5] / 1024 } else { $null }
        $vT   = if ($g[6]) { [double]$g[6] / 1024 } else { $null }
        $rU   = if ($null -ne $ramUsed) { $ramUsed / 1024 } else { $null }
        $rT   = $ramTotalMb / 1024

        $txt  = '<C0=FFB040><C1=FFFFFF><C2=8C96A0><C3=50D0FF>'
        $txt += "<C0>FPS  <C1>$(P $fpsNow 4)   <C2>1% <C1>$(P $low 4)   <C2>0.1% <C1>$(P $low01 4)       <C2>REC $('{0:hh\:mm\:ss}' -f $el)`n"
        if ($graph) { $txt += "<C3>$graph`n<C2>frametime 0-50 ms, last 10 s`n" }
        $txt += "<C0>CPU  <C1>$(P $cpuL 3)<C2>%  <C1>$(P $cpuF 5 'F2')<C2>GHz  <C1>$(P $null 5)<C2>V  <C1>$(P $mh['CPU power'] 4)<C2>W  <C1>$(P $cpuT 3)<C2>C`n"
        $txt += "<C0>GPU  <C1>$(P $g[1] 3)<C2>%  <C1>$(P $gF 5 'F2')<C2>GHz  <C1>$(P $a['VGPU1'] 5 'F3')<C2>V  <C1>$(P $g[4] 4)<C2>W  <C1>$(P $g[0] 3)<C2>C`n"
        $txt += "<C0>VRAM <C1>$(P $vU 5 'F1') <C2>/ <C1>$(P $vT 4 'F1')<C2> GB`n"
        $txt += "<C0>RAM  <C1>$(P $rU 5 'F1') <C2>/ <C1>$(P $rT 4 'F1')<C2> GB"
        try { Set-Osd $rtss $txt } catch { L "OSD: $_"; $rtss = $null }
    }

    $left = 1000 - ((Get-Date) - $t0).TotalMilliseconds
    if ($left -gt 0) { Start-Sleep -Milliseconds ([int]$left) }
}
} finally {
    L "стоп: кадров $framesTotal, фризов >50ms $st50, >100ms $st100"
    try { Clear-Osd $rtss } catch {}
    $sw.Close()
    if ($pm) { $pm.Stop() }
}
'@
Set-Content -Path "$dir\worker.ps1" -Value $worker -Encoding UTF8
$cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File ""$dir\worker.ps1"" -Game ""$Game"" -Hours $Hours"
Set-Content -Path "$dir\run.vbs" -Value ("CreateObject(""WScript.Shell"").Run ""{0}"", 0, False" -f $cmd.Replace('"', '""')) -Encoding ASCII


schtasks /create /tn $task /tr "wscript.exe ""$dir\run.vbs""" /sc once /st 00:00 /ru $user /it /rl highest /f | Out-Null
schtasks /run /tn $task | Out-Null
Start-Sleep 6
"задача $task запущена в сеансе $user"
Get-Content "$dir\worker.log" -Tail 4 -ErrorAction SilentlyContinue
