# Тексти на екрані — російською (оператор). Живе вікно прогресу для surface-write-verify.ps1 — для оператора біля машини (СЗ 170515: «виведи прогрес на екран,
# красиво»). Читає лог рецепта, малює прогрес-бари запису/читання, швидкість, ETA, помилки, температуру диска.
# Запуск на клієнті в сесії користувача:  powershell -NoProfile -ExecutionPolicy Bypass -File surface-view.ps1 -Log <лог>
# Файл зберігати в UTF-8 з BOM — інакше Windows PowerShell 5 ламає кирилицю й символи блоків.
param([string]$Log = 'C:\ProgramData\szdiag\surface-eui_6479A7B0AAC004AD.log', [string]$Sz = '170515')

$Host.UI.RawUI.WindowTitle = "СЗ $Sz — тест поверхности SSD"
try { $Host.UI.RawUI.WindowSize = New-Object Management.Automation.Host.Size(84, 30) } catch {}
try { [Console]::CursorVisible = $false } catch {}
$W = 50

function Bar([double]$pct, [ConsoleColor]$color) {
  $f = [math]::Floor($W * $pct / 100); if ($f -gt $W) { $f = $W }
  Write-Host '  [' -NoNewline
  Write-Host ('█' * $f) -NoNewline -ForegroundColor $color
  Write-Host ('░' * ($W - $f)) -NoNewline -ForegroundColor DarkGray
  Write-Host ('] {0,5:N1} %' -f $pct)
}
function Fmt([double]$sec) {
  if ($sec -lt 0 -or [double]::IsInfinity($sec) -or [double]::IsNaN($sec)) { return '—' }
  $t = [TimeSpan]::FromSeconds($sec); if ($t.TotalHours -ge 1) { '{0}ч {1:D2}мин' -f [int][math]::Floor($t.TotalHours), $t.Minutes } else { '{0}мин {1:D2}с' -f $t.Minutes, $t.Seconds }
}
function Parse($lines) {
  $st = [ordered]@{ Start = $null; DiskNo = -1; Disk = ''; Size = 0; W = @(); R = @(); WDone = $null; RDone = $null; Errs = @(); Fatal = $null; End = $null }
  foreach ($l in $lines) {
    if ($l -match '^(\S+) START disk=(\d+) ''(.+)'' size=(\d+)') { $st = [ordered]@{ Start = [datetime]$matches[1]; DiskNo = [int]$matches[2]; Disk = $matches[3]; Size = [long]$matches[4]; W = @(); R = @(); WDone = $null; RDone = $null; Errs = @(); Fatal = $null; End = $null } }
    elseif ($l -match '^(\S+) (WRITE|READ) (\d+)% ([\d,\.]+) MB/s errMB=(\d+) mismMB=(\d+)') {
      $p = [pscustomobject]@{ T = [datetime]$matches[1]; Pct = [int]$matches[3]; Avg = [double]($matches[4] -replace ',', '.'); Err = [int]$matches[5]; Mis = [int]$matches[6] }
      if ($matches[2] -eq 'WRITE') { $st.W += $p } else { $st.R += $p }
    }
    elseif ($l -match '^(\S+) (WRITE|READ) DONE ([\d,\.]+) min errMB=(\d+) mismMB=(\d+)') { if ($matches[2] -eq 'WRITE') { $st.WDone = $l } else { $st.RDone = $l } }
    elseif ($l -match 'ERR @|MISMATCH @') { $st.Errs += $l }
    elseif ($l -match 'FATAL') { $st.Fatal = $l }
    elseif ($l -match '^(\S+) END') { $st.End = [datetime]$matches[1] }
  }
  $st
}
function Rate($pts, $size) {   # поточна швидкість за останні ~5 відміток, МБ/с, і % за секунду
  if ($pts.Count -lt 2) { return $null }
  $a = $pts[[math]::Max(0, $pts.Count - 6)]; $b = $pts[-1]; $dt = ($b.T - $a.T).TotalSeconds
  if ($dt -le 0) { return $null }
  [pscustomobject]@{ PctPerSec = ($b.Pct - $a.Pct) / $dt; MBs = ($b.Pct - $a.Pct) / 100 * $size / 1MB / $dt }
}

# Лог рецепта пишеться раз на 2 % (на повільному SSD — раз на ~2 хв), тож між рядками все стоїть.
# Між відмітками досчитуємо прогрес по живому лічильнику байтів диска (Win32_PerfRawData — назви не локалізовані,
# на російській/української Windows Get-Counter з англійськими назвами не працює).
$liveKey = ''; $extra = 0.0; $prevRaw = $null; $prevT = $null; $liveMBs = $null
function RawBytes([int]$no) {
  try {
    $c = Get-CimInstance Win32_PerfRawData_PerfDisk_PhysicalDisk -ErrorAction Stop | Where-Object { $_.Name -match "^$no( |$)" }   # диск без розділів зветься просто "0", без пробілу
    if ($c) { return [pscustomobject]@{ W = [double]$c.DiskWriteBytesPersec; R = [double]$c.DiskReadBytesPersec } }
  } catch {}
  $null
}

while ($true) {
  $lines = if (Test-Path $Log) { Get-Content $Log -ErrorAction SilentlyContinue } else { @() }
  $s = Parse $lines
  $now = Get-Date
  if (-not $tempT -or ($now - $tempT).TotalSeconds -ge 15) { $tempT = $now   # SMART-запит повільний — раз на 15 с
  try { $temp = (Get-PhysicalDisk -ErrorAction Stop | Where-Object FriendlyName -like '*M450*' | Get-StorageReliabilityCounter -ErrorAction Stop).Temperature } catch {} }

  $wp = if ($s.WDone) { 100 } elseif ($s.W.Count) { $s.W[-1].Pct } else { 0 }
  $rp = if ($s.RDone) { 100 } elseif ($s.R.Count) { $s.R[-1].Pct } else { 0 }
  # живий досчет поверх останньої відмітки логу
  $reading = ($s.R.Count -or $s.WDone) -and -not $s.RDone
  $writing = $s.Start -and -not $s.WDone
  $key = "$($s.Start)|$wp|$rp"
  if ($key -ne $liveKey) { $liveKey = $key; $extra = 0.0 }
  $raw = if ($s.DiskNo -ge 0) { RawBytes $s.DiskNo } else { $null }
  if ($raw -and $prevRaw -and $prevT) {
    $d = if ($reading) { $raw.R - $prevRaw.R } elseif ($writing) { $raw.W - $prevRaw.W } else { 0 }
    if ($d -ge 0) { $extra += $d; $liveMBs = $d / 1MB / ($now - $prevT).TotalSeconds }
  }
  $prevRaw = $raw; $prevT = $now
  if ($s.Size -gt 0 -and -not $s.End -and -not $s.Fatal) {
    $add = [math]::Min(1.99, 100.0 * $extra / $s.Size)
    if ($reading) { $rp = [math]::Min(100, $rp + $add) } elseif ($writing) { $wp = [math]::Min(100, $wp + $add) }
  }
  $err = (@($s.W) + @($s.R) | Measure-Object Err -Maximum).Maximum; if (-not $err) { $err = 0 }
  $mis = (@($s.R) | Measure-Object Mis -Maximum).Maximum; if (-not $mis) { $mis = 0 }
  $phase = if ($s.Fatal) { 'АВАРИЯ' } elseif ($s.End) { 'ЗАВЕРШЕНО' } elseif ($s.R.Count -or $s.WDone) { 'ЧТЕНИЕ СО СВЕРКОЙ (2/2)' } elseif ($s.Start) { 'ЗАПИСЬ ШАБЛОНА (1/2)' } else { 'ожидание старта…' }
  $wr = Rate $s.W $s.Size; $rr = Rate $s.R $s.Size
  $eta = $null
  if (-not $s.End -and -not $s.Fatal) {
    if (-not $s.WDone -and $wr -and $wr.PctPerSec -gt 0) { $eta = (100 - $wp) / $wr.PctPerSec + $s.Size / 1MB / 1500 }   # читання — оцінка ~1500 МБ/с
    elseif ($rr -and $rr.PctPerSec -gt 0) { $eta = (100 - $rp) / $rr.PctPerSec }
  }

  [Console]::SetCursorPosition(0, 0); Clear-Host
  Write-Host ''
  Write-Host "   СЗ $Sz · ТЕСТ ПОВЕРХНОСТИ SSD" -ForegroundColor Cyan
  Write-Host "   $($s.Disk)  ·  $([math]::Round($s.Size / 1e9)) ГБ" -ForegroundColor Gray
  Write-Host ('   ' + ('─' * 72)) -ForegroundColor DarkGray
  $pc = if ($s.Fatal) { 'Red' } elseif ($s.End) { 'Green' } else { 'Yellow' }
  Write-Host '   Этап:      ' -NoNewline; Write-Host $phase -ForegroundColor $pc
  if ($s.Start) { Write-Host ('   Старт:     {0:HH:mm:ss}   ·   прошло {1}' -f $s.Start, (Fmt ((($(if ($s.End) { $s.End } else { $now })) - $s.Start).TotalSeconds))) }
  Write-Host ''
  Write-Host '   Запись шаблона'; Bar $wp 'Cyan'
  if ($writing -and ($liveMBs -ne $null -or $wr)) { Write-Host ('            сейчас {0:N0} МБ/с   ·   в среднем за минуты ~{1:N0} МБ/с' -f $(if ($liveMBs -ne $null) { $liveMBs } else { 0 }), $(if ($wr) { $wr.MBs } else { 0 })) -ForegroundColor DarkGray } elseif ($s.WDone) { Write-Host '            готово' -ForegroundColor DarkGray } else { Write-Host '' }
  Write-Host '   Чтение + сверка'; Bar $rp 'Magenta'
  if ($reading -and ($liveMBs -ne $null -or $rr)) { Write-Host ('            сейчас {0:N0} МБ/с   ·   в среднем за минуты ~{1:N0} МБ/с' -f $(if ($liveMBs -ne $null) { $liveMBs } else { 0 }), $(if ($rr) { $rr.MBs } else { 0 })) -ForegroundColor DarkGray } elseif ($s.RDone) { Write-Host '            готово' -ForegroundColor DarkGray } else { Write-Host '' }
  Write-Host ''
  Write-Host '   Всего'; Bar (($wp + $rp) / 2) 'Green'
  Write-Host ''
  Write-Host ('   Осталось:   ~{0}' -f (Fmt $eta)) -NoNewline; if ($eta) { Write-Host ('   (до {0:HH:mm})' -f $now.AddSeconds($eta)) -ForegroundColor DarkGray } else { Write-Host '' }
  if ($null -ne $temp) { $tc = if ($temp -ge 70) { 'Red' } elseif ($temp -ge 60) { 'Yellow' } else { 'Gray' }; Write-Host '   Температура SSD: ' -NoNewline; Write-Host "$temp °C" -ForegroundColor $tc }
  Write-Host ''
  Write-Host '   Ошибки чтения/записи: ' -NoNewline; Write-Host ("{0} МБ" -f $err) -ForegroundColor $(if ($err) { 'Red' } else { 'Green' })
  Write-Host '   Несовпадения данных:  ' -NoNewline; Write-Host ("{0} МБ" -f $mis) -ForegroundColor $(if ($mis) { 'Red' } else { 'Green' })
  foreach ($e in ($s.Errs | Select-Object -Last 3)) { Write-Host "     $e" -ForegroundColor Red }
  if ($s.Fatal) { Write-Host "   $($s.Fatal)" -ForegroundColor Red }
  if ($s.End) {
    Write-Host ''
    if ($err -eq 0 -and $mis -eq 0) { Write-Host '   ✔  ДИСК ЧИСТЫЙ: вся поверхность записана и прочитана без ошибок' -ForegroundColor Black -BackgroundColor Green }
    else { Write-Host '   ✘  ЕСТЬ ОШИБКИ — диск под замену' -ForegroundColor White -BackgroundColor Red }
  }
  Write-Host ''
  Write-Host ('   ' + ('─' * 72)) -ForegroundColor DarkGray
  Write-Host ('   обновлено {0:HH:mm:ss} (раз в секунду) · окно можно закрыть, тест идёт отдельно' -f $now) -ForegroundColor DarkGray
  Start-Sleep -Seconds 1
}
