param(
    [string]$Drive   = 'D:',   # том для временного файла (свободное место нужно с запасом)
    [int]$TotalGB    = 60,     # сколько писать: на DRAM-less QLC/TLC (NV2/NV3) должно хватить, чтобы выйти за SLC-кэш
    [int]$MinFreeGB  = 50,     # ниже этого остатка свободного места не опускаемся
    [int]$BlockMB    = 4
)
$OutputEncoding = [Console]::OutputEncoding = [Text.UTF8Encoding]::new()
# Последовательная ЗАПИСЬ мимо кэша ОС (WriteThrough + NO_BUFFERING) с замером скорости по каждому ГБ,
# затем чтение того же файла обратно — видно, где кончается SLC-кэш и какая скорость «после кэша».
#
# Грабля (СЗ 170697, 08.12.2026): клиент «знос SSD 85 %, швидкість впала» на Kingston NV3 1TB.
# `disk-linear-scan.ps1` меряет только ЧТЕНИЕ (raw), а жалоба на NV3 почти всегда про запись после
# исчерпания SLC-кэша; `disk-stress-write.ps1` — это 105-минутная нагрузка со сверкой, не бенч.
# Нужен короткий замер «скорость записи по мере заполнения», как в HD Tune File Benchmark.
#
# ДАННЫЕ КЛИЕНТА НЕ ТРОГАЕМ: пишется один собственный файл szdiag-slc-*.bin в корне тома, удаляется
# в finally (и при ошибке). Существующие файлы не открываются.
#   szcli exec <СЗ> -f tools\recipes\client\ssd-write-slc.ps1 --detach --param Drive=D: --param TotalGB=60

$vol = Get-Volume -DriveLetter $Drive.TrimEnd(':') -EA Stop
$freeGB = [math]::Floor($vol.SizeRemaining / 1GB)
$gb = [math]::Min($TotalGB, $freeGB - $MinFreeGB)
if ($gb -lt 4) { "FATAL: na $Drive svobodno $freeGB GB, pisat nechego (MinFree $MinFreeGB)"; return }
$file = Join-Path ($Drive + '\') ("szdiag-slc-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".bin")
"START write: $file, $gb GB, block ${BlockMB}MB, svobodno bylo $freeGB GB"

$block = New-Object byte[] ($BlockMB * 1MB)
(New-Object Random 170697).NextBytes($block)   # несжимаемые данные: контроллеры Phison/SMI сжатие не любят, но честнее так
$perGB = 1024 / $BlockMB
$NoBuffering = [IO.FileOptions]0x20000000
$opts = [IO.FileOptions]::WriteThrough -bor $NoBuffering
$speeds = @()
try {
    $fs = New-Object IO.FileStream($file, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None, 4096, $opts)
    $swAll = [Diagnostics.Stopwatch]::StartNew()
    for ($g = 1; $g -le $gb; $g++) {
        $sw = [Diagnostics.Stopwatch]::StartNew()
        for ($i = 0; $i -lt $perGB; $i++) { $fs.Write($block, 0, $block.Length) }
        $sw.Stop()
        $mbs = [math]::Round(1024 / $sw.Elapsed.TotalSeconds)
        $speeds += $mbs
        "{0:HH:mm:ss}  write {1,3} GB  {2,6} MB/s" -f (Get-Date), $g, $mbs
    }
    $fs.Close()
    $swAll.Stop()
    "WRITE total: $gb GB za $([math]::Round($swAll.Elapsed.TotalSeconds)) s, srednee $([math]::Round($gb*1024/$swAll.Elapsed.TotalSeconds)) MB/s"
    $first = $speeds | Select -First 5; $last = $speeds | Select -Last 10
    "WRITE pervye 5 GB: $([math]::Round(($first | Measure -Average).Average)) MB/s; poslednie 10 GB: $([math]::Round(($last | Measure -Average).Average)) MB/s; min $(($speeds | Measure -Minimum).Minimum) MB/s"
    $drop = 0; for ($k = 0; $k -lt $speeds.Count; $k++) { if ($speeds[$k] -lt 0.5 * $first[0]) { $drop = $k + 1; break } }
    if ($drop) { "SLC-kesh konchilsya primerno na $drop GB (skorost upala nizhe 50 % ot nachalnoy)" } else { "Padeniya nizhe 50 % ot nachalnoy za $gb GB ne bylo" }

    $fs = New-Object IO.FileStream($file, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::None, 4096, $NoBuffering)
    $swAll = [Diagnostics.Stopwatch]::StartNew()
    $n = 0; while (($r = $fs.Read($block, 0, $block.Length)) -gt 0) { $n += $r }
    $fs.Close(); $swAll.Stop()
    "READ back: $([math]::Round($n/1GB,1)) GB, $([math]::Round($n/1MB/$swAll.Elapsed.TotalSeconds)) MB/s"
} catch {
    "ERROR: $($_.Exception.Message)"
} finally {
    if ($fs) { $fs.Dispose() }
    Remove-Item $file -Force -EA SilentlyContinue
    "Fayl udalen: $(-not (Test-Path $file))"
}
