$OutputEncoding = [Console]::OutputEncoding = [Text.Encoding]::UTF8
# Залогинен ли Steam и стоит ли CS2 — перед тем как гонять игру тестом (172007, 2026-12-17).
#
# Агент живёт под SYSTEM, HKCU у него чужой — читаем ветку реально залогиненного пользователя
# через HKEY_USERS\<SID> (SID — владелец explorer.exe). Имя аккаунта НЕ печатаем: это данные
# клиента, для теста достаточно «да/нет».
#
#   szcli exec <СЗ> -f tools\recipes\client\steam-cs2-check.ps1
$expl = Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" | Select-Object -First 1
if (-not $expl) { 'нет живой сессии пользователя'; return }
$o = Invoke-CimMethod -InputObject $expl -MethodName GetOwner
$sid = (New-Object Security.Principal.NTAccount($o.Domain, $o.User)).Translate([Security.Principal.SecurityIdentifier]).Value
$k = "Registry::HKEY_USERS\$sid\Software\Valve\Steam"
$ap = Get-ItemProperty "$k\ActiveProcess" -EA 0
$st = Get-ItemProperty $k -EA 0
'Steam процесс: ' + $(if (Get-Process steam -EA 0) { 'запущен' } else { 'НЕ запущен' })
'залогинен (ActiveUser≠0): ' + $(if ($ap.ActiveUser) { 'да' } else { 'нет' })
'автовход: ' + $(if ($st.AutoLoginUser) { 'да' } else { 'нет' })
$sp = ($st.SteamPath -replace '/', '\')
$cs = $null
$libs = @($sp) + @(Select-String -Path (Join-Path $sp 'steamapps\libraryfolders.vdf') -Pattern '"path"\s+"([^"]+)"' -EA 0 |
  ForEach-Object { $_.Matches[0].Groups[1].Value -replace '\\\\', '\' })
foreach ($l in $libs | Select-Object -Unique) {
  $f = Join-Path $l 'steamapps\common\Counter-Strike Global Offensive\game\bin\win64\cs2.exe'
  if (Test-Path $f) { $cs = $f; break }
}
'CS2: ' + $(if ($cs) { $cs } else { 'не найден' })
