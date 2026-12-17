# Перевірка відновлення битого кущу офлайн-Windows НА КОПІЇ (СЗ 170967).
# Граблі: кущ SYSTEM на диску клієнта брудний і з обрізаним хвостом hbin → Boot Manager «0x00000000».
# reg load сам реплеїть .LOG1/.LOG2 і пише результат у файл — тому вантажимо копію на сервісному диску,
# оригінал на клієнтському диску не чіпаємо. Запускати --as-system (reg load потрібен SeRestorePrivilege).
param([string]$Root = 'D:', [string]$Hive = 'SYSTEM', [string]$Work = 'C:\szdiag-tmp\hive-test')

$src = "$Root\Windows\System32\config"
$dst = Join-Path $Work $Hive
New-Item -ItemType Directory -Force -Path $dst | Out-Null
# .LOG1/.LOG2 приховані+системні: Test-Path/Copy-Item без -Force їх мовчки пропускають (граблі 170967 —
# перший прогін пішов без логів, і reg load «самовилікував» кущ, відкинувши хвіст)
Get-ChildItem -LiteralPath $src -Force | ? { $_.Name -in $Hive, "$Hive.LOG1", "$Hive.LOG2" } |
  % { Copy-Item -LiteralPath $_.FullName -Destination $dst -Force; (Get-Item -LiteralPath (Join-Path $dst $_.Name) -Force).Attributes = 'Normal' }
"== копія"; Get-ChildItem $dst -Force | Select Name,Length | Format-Table -Auto | Out-String

function Walk([string]$p) {
  $bytes = [IO.File]::ReadAllBytes($p)
  $hiveLen = [BitConverter]::ToUInt32($bytes,0x28)
  [int64]$off = 0x1000; $n = 0; [int64]$end = 0x1000 + [int64]$hiveLen
  while ($off -lt $end) {
    if ($off + 12 -gt $bytes.Length) { return "short file (file=0x{0:X}, need 0x{1:X})" -f [int64]$bytes.Length, $end }
    if ([Text.Encoding]::ASCII.GetString($bytes,[int]$off,4) -ne 'hbin') { return "seq={0}/{1} hiveLen=0x{2:X} hbins={3} ERR no hbin @0x{4:X}" -f [BitConverter]::ToUInt32($bytes,4),[BitConverter]::ToUInt32($bytes,8),$hiveLen,$n,$off }
    [int64]$sz = [BitConverter]::ToUInt32($bytes,[int]$off+8)
    if ($sz -eq 0 -or ($sz % 0x1000) -ne 0) { return "bad hbin size @0x{0:X}" -f $off }
    $off += $sz; $n++
  }
  "seq={0}/{1} hiveLen=0x{2:X} hbins={3} обхід OK" -f [BitConverter]::ToUInt32($bytes,4),[BitConverter]::ToUInt32($bytes,8),$hiveLen,$n
}
"== до завантаження: " + (Walk "$dst\$Hive")

$key = "HKLM\SZTEST_$Hive"
"== reg load"
reg load $key "$dst\$Hive" 2>&1
if ($LASTEXITCODE -eq 0) {
  if ($Hive -eq 'SYSTEM') {
    Get-ItemProperty "Registry::$key\Select" -EA SilentlyContinue | Select Current,Default,LastKnownGood,Failed | Format-List | Out-String
    $cs = 'ControlSet{0:D3}' -f (Get-ItemProperty "Registry::$key\Select").Current
    "services у ${cs}: " + (Get-ChildItem "Registry::$key\$cs\Services" -EA SilentlyContinue | Measure).Count
    "boot-start (Start=0): " + ((Get-ChildItem "Registry::$key\$cs\Services" -EA SilentlyContinue | ? { (Get-ItemProperty $_.PSPath -EA SilentlyContinue).Start -eq 0 } | % PSChildName) -join ', ')
    "ComputerName: " + (Get-ItemProperty "Registry::$key\$cs\Control\ComputerName\ComputerName" -EA SilentlyContinue).ComputerName
  } else {
    "top keys: " + ((Get-ChildItem "Registry::$key" -EA SilentlyContinue | % PSChildName) -join ', ')
  }
  [gc]::Collect(); [gc]::WaitForPendingFinalizers()
  "== reg unload"; reg unload $key 2>&1
  "== після unload: " + (Walk "$dst\$Hive")
} else { "reg load не вдався: код $LASTEXITCODE" }
Get-ChildItem $dst -Force | Select Name,Length,LastWriteTime | Format-Table -Auto | Out-String
