$OutputEncoding = [Console]::OutputEncoding = [Text.Encoding]::UTF8
# Где искать следы вылетов CS2 (172007): WER-события по cs2.exe, краш-дампы игры (.mdmp),
# console.log, логи Steam про запуск/завершение 730. Только чтение.
$steam = 'C:\Program Files (x86)\Steam'
$game  = Join-Path $steam 'steamapps\common\Counter-Strike Global Offensive'
'=== Application 1000/1001/1002 по cs2 (30 днів) ==='
Get-WinEvent -FilterHashtable @{LogName='Application';Id=1000,1001,1002;StartTime=(Get-Date).AddDays(-30)} -EA 0 |
  Where-Object { $_.Message -match 'cs2' } | Select-Object -First 20 TimeCreated,Id,@{n='m';e={($_.Message -replace '\s+',' ').Substring(0,[Math]::Min(220,$_.Message.Length))}} |
  Format-Table -Auto -Wrap | Out-String -Width 260
'=== WER ReportArchive/Queue по cs2 ==='
Get-ChildItem 'C:\ProgramData\Microsoft\Windows\WER\ReportArchive','C:\ProgramData\Microsoft\Windows\WER\ReportQueue',"$env:LOCALAPPDATA\Microsoft\Windows\WER" -Directory -Recurse -EA 0 |
  Where-Object Name -match 'cs2' | Select-Object FullName,LastWriteTime | Format-Table -Auto | Out-String -Width 260
'=== Краш-дампи гри (*.mdmp / *.dmp у теці гри) ==='
Get-ChildItem $game -Recurse -Include *.mdmp,*.dmp -EA 0 | Select-Object FullName,Length,LastWriteTime | Format-Table -Auto | Out-String -Width 260
'=== console.log ==='
Get-ChildItem $game -Recurse -Filter console.log -EA 0 | ForEach-Object { "$($_.FullName)  $($_.LastWriteTime)  $($_.Length) б"; Get-Content $_.FullName -Tail 25 -EA 0 }
'=== Steam logs: запуски/завершення 730 ==='
foreach ($f in 'content_log.txt','connection_log.txt','gameprocess_log.txt','compat_log.txt','bootstrap_log.txt') {
  $p = Join-Path $steam "logs\$f"
  if (Test-Path $p) { "--- $f"; Select-String -Path $p -Pattern '730|cs2' -EA 0 | Select-Object -Last 25 | ForEach-Object { $_.Line } }
}
'=== Steam dumps ==='
Get-ChildItem (Join-Path $steam 'dumps') -EA 0 | Select-Object Name,LastWriteTime | Format-Table -Auto | Out-String
