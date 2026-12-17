$OutputEncoding = [Console]::OutputEncoding = [Text.Encoding]::UTF8
# Unigine Superposition: скачать с офсайта и тихо поставить на клиента.
#
# Грабля, которая породила рецепт (172007, 2026-12-17): каталог `superposition` пропал из
# client-tools на хосте (бэклог п.270 его ещё перечисляет), `szcli push` его не знает, а в
# заявке симптом «вилітав після Superposition в 8K». Бесплатная редакция (Basic) пресет
# «8K Optimized» имеет, но CLI-прогона (superposition_cli) в ней нет — запуск пресета делает
# оператор в GUI, рецепт только ставит.
#
#   szcli exec <СЗ> -f tools\recipes\client\install-superposition.ps1 --detach
$Url  = 'https://assets.unigine.com/d/Unigine_Superposition-1.1.exe'   # ← официальный инсталлятор
$Dir  = 'C:\ProgramData\szdiag\superposition'
$Dest = 'C:\Program Files\Unigine\Superposition Benchmark'

if (Test-Path (Join-Path $Dest 'Superposition.exe')) { "уже стоит: $Dest"; return }
New-Item -ItemType Directory -Force -Path $Dir | Out-Null
$exe = Join-Path $Dir 'Unigine_Superposition-1.1.exe'
$sw = [Diagnostics.Stopwatch]::StartNew()
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
"качаю $Url"
& curl.exe -L --fail -sS -o $exe $Url
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $exe)) { "СКАЧИВАНИЕ УПАЛО (curl $LASTEXITCODE)"; return }
"скачано: {0:N0} МБ за {1:N0} с" -f ((Get-Item $exe).Length/1MB), $sw.Elapsed.TotalSeconds
$sig = Get-AuthenticodeSignature $exe
"подпись: $($sig.Status) / $($sig.SignerCertificate.Subject)"
# Inno Setup — тихая установка
$p = Start-Process $exe -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART',"/DIR=`"$Dest`"" -Wait -PassThru
"установщик: exit $($p.ExitCode)"
'Superposition.exe: ' + $(if (Test-Path (Join-Path $Dest 'Superposition.exe')) { 'есть' } else { 'НЕТ' })
Get-ChildItem $Dest -Filter *.exe -EA 0 | Select-Object Name | Format-Table -Auto | Out-String
