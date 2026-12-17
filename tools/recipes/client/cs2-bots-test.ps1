$OutputEncoding = [Console]::OutputEncoding = [Text.Encoding]::UTF8
# CS2 как воспроизводящий тест «вылетает в КС через 30 мин» (172007, 2026-12-17):
# Deathmatch (рандомный респавн по карте) на de_dust2, 10 на 10 (оператор + 19 ботов), лимит времени.
#
# Грабля: квары из командной строки (+mp_timelimit, +bot_quota) затирает gamemode_deathmatch.cfg
# при загрузке карты. Штатное место для переопределений — gamemode_deathmatch_server.cfg (Valve
# исполняет его ПОСЛЕ режимного). Свой файл кладём только если у клиента такого нет, и помечаем
# маркером — cs2-bots-cleanup снесёт ровно его.
# -condebug пишет консоль в game\csgo\console.log — по нему видно, на чём игра оборвалась.
#
#   szcli exec <СЗ> -f tools\recipes\client\cs2-bots-test.ps1 --in-session
#
# ⚠ 172007: и `steam.exe -applaunch 730 …`, и `explorer steam://run/730//…` из --in-session
# CS2 НЕ подняли (дважды, Steam при этом жив и залогинен) — вероятно, Steam показывает на экране
# окно подтверждения параметров запуска. Рабочий путь: конфиг кладёт рецепт, а параметры
# оператор вставляет в Steam → CS2 → Свойства → Параметры запуска и запускает игру сам.
$Map     = 'de_dust2'
$Bots    = 19        # ← 10 на 10 вместе с игроком
$Minutes = 60

$steamExe = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -EA 0).SteamExe
if (-not $steamExe) { $steamExe = 'C:\Program Files (x86)\Steam\steam.exe' }
$root = Join-Path (Split-Path $steamExe -Parent) 'steamapps\common\Counter-Strike Global Offensive\game\csgo'
$cfg  = Join-Path $root 'cfg\gamemode_deathmatch_server.cfg'
$mark = '// szdiag-test'
if ((Test-Path $cfg) -and -not ((Get-Content $cfg -Raw) -match [regex]::Escape($mark))) {
  "у клиента СВОЙ $cfg — не трогаю, квары только из командной строки"
} else {
  @"
$mark — временный файл SzDiag, снести после теста
bot_quota $Bots
bot_quota_mode normal
bot_difficulty 2
mp_autoteambalance 1
mp_limitteams 0
mp_timelimit $Minutes
mp_maxrounds 0
mp_randomspawn 1
mp_warmuptime 0
mp_do_warmup_period 0
"@ | Set-Content -Path $cfg -Encoding ASCII
  "конфиг: $cfg"
}
$args = "-applaunch 730 -condebug -novid +game_type 1 +game_mode 2 +map $Map"
Start-Process $steamExe -ArgumentList $args
"запуск: steam $args"
Start-Sleep 60
$p = Get-Process cs2 -EA 0
'cs2: ' + $(if ($p) { "жив pid=$($p.Id) старт $($p.StartTime.ToString('HH:mm:ss'))" } else { 'НЕ ЗАПУСТИЛСЯ' })
