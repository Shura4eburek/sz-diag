$OutputEncoding = [Console]::OutputEncoding = [Text.Encoding]::UTF8
# Лог агента + состояние всех его экземпляров (172007, 2026-12-17).
#
# Грабля: heartbeat пропал, `alive` сказал «питания нет», а машина была жива. Старый агент
# (`--resume`) висел Responding, но последней строкой лога был забор CSV — отвал от hub
# молчаливый, ни строки про heartbeat/переподключение (бэклог п.308). Оператор запустил второй
# экземпляр — на одной СЗ оказалось ДВА агента. Этот рецепт показывает оба, их детей (под
# старым живут наблюдатели `sensors`/фоновые jobs — снимешь агента, умрут и они) и лог целиком
# в UTF-8 (без -Encoding PowerShell 5 отдаёт кириллицу кракозябрами).
#
#   szcli exec <СЗ> -f tools\recipes\client\agent-log-tail.ps1
$Tail = 80   # ← строк лога с конца

$p = Get-CimInstance Win32_Process -Filter "Name='SzDiag.Agent.exe'"
if (-not $p) { 'агент не запущен'; return }
'=== Экземпляры агента ==='
foreach ($x in $p) {
  $gp = Get-Process -Id $x.ProcessId -EA 0
  "pid={0} start={1} cpu_s={2:N1} threads={3} ws_MB={4:N0} responding={5}" -f $x.ProcessId, $x.CreationDate, $gp.CPU, $gp.Threads.Count, ($gp.WorkingSet64/1MB), $gp.Responding
  '  cmd: ' + $x.CommandLine
  Get-CimInstance Win32_Process -Filter "ParentProcessId=$($x.ProcessId)" | ForEach-Object { "  └ $($_.Name) pid=$($_.ProcessId) start=$($_.CreationDate)" }
}
if (@($p).Count -gt 1) { '⚠ НЕСКОЛЬКО экземпляров на одной машине — старый снимать по согласию оператора' }
$dir = Split-Path (@($p)[0].ExecutablePath) -Parent
foreach ($f in 'agent.log', 'updater.log') {
  $path = Join-Path $dir "logs\$f"
  if (Test-Path $path) { "=== $f (последние $Tail) ==="; Get-Content $path -Encoding UTF8 -Tail $Tail }
}
