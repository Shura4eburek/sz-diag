# GPU-качели без аккаунта и установки: случайные рывки FurMark, чередование OpenGL/Vulkan-демо.
# Грабля (170546, 03.12): ровный FurMark 60 мин чист, TDR 0x141 пришёл почти в простое; Steam разлогинен,
# 3dmark/ycruncher в push нет (stress-transient.ps1 без ycruncher бросает throw), у Unigine Basic нет цикла.
# Не замена игры: это power virus с рывками.
# `exec --in-session --detach` запустил это под SYSTEM в сессии 0: нагрузка есть, окна на мониторе нет.
# Поэтому запуск задачей с InteractiveToken (как start-furmark.ps1); вывод — в $Log, session= в первой строке.
param(
    [int]$TotalMin = 45,
    # индекс dGPU зависит от сессии (170546: сессия 0 -> 1, сессия 1 -> 0); проверять по LOW-LOAD в логе
    [int]$VkIndex = 0,
    [string]$Log = "$env:TEMP\szdiag-transient.log"
)
$fm = 'C:\Users\User\Desktop\UpdaterSzDiag\tools\furmark\furmark.exe'
if (-not (Test-Path $fm)) { "no furmark: $fm"; exit 2 }
if (Get-Process furmark -EA 0) { 'furmark already running'; exit 3 }
$demos = 'furmark-gl','furmark-vk','furmark-knot-gl','furmark-knot-vk'
$end = (Get-Date).AddMinutes($TotalMin); $n = 0
'START {0:dd.MM HH:mm:ss} session={1}' -f (Get-Date), (Get-Process -Id $PID).SessionId | Out-File $Log -Encoding ascii
while ((Get-Date) -lt $end) {
    $demo = $demos[$n % $demos.Count]; $n++
    $on = Get-Random -Minimum 10 -Maximum 46; $off = Get-Random -Minimum 3 -Maximum 21
    $t = Get-Date
    $a = "--demo $demo --width 1920 --height 1080 --max-time $($on + 30) --no-score-box --disable-demo-options"
    if ($demo -match "vk") { $a += " --gpu-index $VkIndex" }
    $p = Start-Process $fm -ArgumentList $a -WorkingDirectory (Split-Path $fm) -PassThru
    Start-Sleep -Seconds ([Math]::Max(5, $on - 3))
    $g = (& "$env:SystemRoot\System32\nvidia-smi.exe" --query-gpu=utilization.gpu,power.draw,clocks.gr,temperature.gpu --format=csv,noheader,nounits) -join ' '
    Start-Sleep -Seconds 3
    # EARLY EXIT = процесс умер сам раньше срока: возможный вылет, сверять с nvlddmkm
    $s = if ($p.HasExited) { 'EARLY EXIT ' + $p.ExitCode } else { 'ok' }
    $w = [regex]::Match($g, '[\d.]+,\s*([\d.]+)').Groups[1].Value
    if ($w -and [double]::Parse($w, [Globalization.CultureInfo]::InvariantCulture) -lt 150) { $s += ' LOW-LOAD' }
    if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -EA 0 }
    '{0} {1:HH:mm:ss} {2} on={3} off={4} gpu=[{5}] {6}' -f $n, $t, $demo, $on, $off, $g, $s | Out-File $Log -Append -Encoding ascii
    Start-Sleep -Seconds $off
}
'END {0:dd.MM HH:mm:ss} cycles={1}' -f (Get-Date), $n | Out-File $Log -Append -Encoding ascii
