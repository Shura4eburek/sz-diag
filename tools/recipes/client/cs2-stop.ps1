$OutputEncoding = [Console]::OutputEncoding = [Text.Encoding]::UTF8
# Закрыть CS2 перед перезапуском с параметрами теста (172007, 2026-12-17).
#
# Грабля: оператор запустил CS2 из библиотеки — без -condebug/+map, карту руками не выбрать
# удалённо. Перезапуск с параметрами требует сначала закрыть игру; CloseMainWindow на cs2 из
# --in-session не сработал (окно не реагирует) — добиваем Stop-Process.
#
#   szcli exec <СЗ> -f tools\recipes\client\cs2-stop.ps1 --in-session
Get-Process cs2 -EA 0 | ForEach-Object { "закрываю cs2 pid=$($_.Id)"; $_.CloseMainWindow() | Out-Null }
Start-Sleep 8
Get-Process cs2 -EA 0 | ForEach-Object { "не закрылся — Stop-Process pid=$($_.Id)"; Stop-Process -Id $_.Id -Force }
Start-Sleep 3
'cs2 сейчас: ' + $(if (Get-Process cs2 -EA 0) { 'ещё жив' } else { 'закрыт' })
