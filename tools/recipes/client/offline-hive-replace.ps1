# Заміна битого кущу офлайн-Windows відновленою копією (після offline-hive-repair-test.ps1). СЗ 170967.
# Пише на диск клієнта — лише за явною згодою оператора. Запускати --as-system.
# Кладемо узгоджений набір кущ+LOG1+LOG2 з тестової теки (саме його перевірили); оригінали → *.szbak-<тег>.
param([string]$Root = 'D:', [string]$Hive = 'SYSTEM', [string]$From = 'C:\szdiag-tmp\hive-test\SYSTEM', [string]$Tag = 'szbak')
$ErrorActionPreference = 'Stop'
$cfg = "$Root\Windows\System32\config"
$names = $Hive, "$Hive.LOG1", "$Hive.LOG2"

function Walk([string]$p) {
  $bytes = [IO.File]::ReadAllBytes($p); $hiveLen = [BitConverter]::ToUInt32($bytes,0x28)
  [int64]$off = 0x1000; [int64]$end = 0x1000 + [int64]$hiveLen; $n = 0
  while ($off -lt $end) {
    if ($off + 12 -gt $bytes.Length -or [Text.Encoding]::ASCII.GetString($bytes,[int]$off,4) -ne 'hbin') { return $false }
    [int64]$sz = [BitConverter]::ToUInt32($bytes,[int]$off+8); if ($sz -eq 0 -or ($sz % 0x1000) -ne 0) { return $false }
    $off += $sz; $n++
  }
  [BitConverter]::ToUInt32($bytes,4) -eq [BitConverter]::ToUInt32($bytes,8)
}

if (-not (Walk "$From\$Hive")) { throw "копія $From\$Hive не пройшла перевірку — зупинка" }
foreach ($n in $names) { if (-not (Test-Path -LiteralPath "$From\$n")) { throw "немає $From\$n" } }

"== бекап оригіналів"
foreach ($n in $names) {
  $o = Join-Path $cfg $n; $b = "$o.$Tag"
  if (Test-Path -LiteralPath $b) { throw "бекап $b уже існує — не перезаписую" }
  Copy-Item -LiteralPath $o -Destination $b -Force
  '{0} -> {1}  {2}' -f $n, (Split-Path $b -Leaf), ((Get-FileHash -LiteralPath $o).Hash -eq (Get-FileHash -LiteralPath $b).Hash)
}

"== заміна"
foreach ($n in $names) {
  $o = Join-Path $cfg $n; $attr = (Get-Item -LiteralPath $o -Force).Attributes
  (Get-Item -LiteralPath $o -Force).Attributes = 'Normal'
  Copy-Item -LiteralPath "$From\$n" -Destination $o -Force
  (Get-Item -LiteralPath $o -Force).Attributes = $attr
  '{0}  hash-match={1}  attr={2}' -f $n, ((Get-FileHash -LiteralPath "$From\$n").Hash -eq (Get-FileHash -LiteralPath $o).Hash), $attr
}
"== перевірка на місці: " + $(if (Walk "$cfg\$Hive") { 'кущ цілий, seq узгоджений' } else { 'ПОМИЛКА' })
Get-ChildItem -LiteralPath $cfg -Force | ? { $_.Name -like "$Hive*" -and $_.Name -notlike '*regtrans*' -and $_.Name -notlike '*.blf' } | Select Name,Length,LastWriteTime | Format-Table -Auto | Out-String
