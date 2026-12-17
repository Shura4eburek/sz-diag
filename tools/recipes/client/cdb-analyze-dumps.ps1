# !analyze -v по дампам прямо на клиенте (cdb из Windows SDK Debugging Tools).
# Грабля (170546, 01.12): на хосте (macOS) cdb нет, `szcli dump analyze` нет (backlog п.76/п.279),
# а тянуть MEMORY.DMP на 2 ГБ через pull ради одного имени модуля — долго. Оператор попросил
# ставить cdb в папку агента на рабочем столе, чтобы удалить одним махом:
#   winsdksetup.exe /features OptionId.WindowsDesktopDebuggers /installpath <Root>\kits /quiet
# (подпись Microsoft проверять до запуска). Внимание: SDK регистрирует себя в "Программах" —
# при закрытии СЗ кроме папки снять и запись (winsdksetup /uninstall /quiet).
#
#   szcli exec <СЗ> -f tools\recipes\client\cdb-analyze-dumps.ps1 --as-system --detach --param Root=<папка windbg>
# param() — первым оператором (после комментариев), иначе ParserError InvalidLeftHandSide.
# Полные логи cdb кладутся в <Root>\out\, в вывод — только выжимка.
param(
    [string]$Root = 'C:\Users\User\Desktop\UpdaterSzDiag\windbg',
    [int]$StackLines = 25
)
$OutputEncoding=[Console]::OutputEncoding=[Text.Encoding]::UTF8
$cdb = Join-Path $Root 'kits\Debuggers\x64\cdb.exe'
if (-not (Test-Path $cdb)) { "cdb не найден: $cdb"; exit 2 }
$out = Join-Path $Root 'out'
New-Item -ItemType Directory -Force $out, (Join-Path $Root 'symbols') | Out-Null
$sym = 'srv*' + (Join-Path $Root 'symbols') + '*https://msdl.microsoft.com/download/symbols'

$dumps = @()
$dumps += @(Get-Item 'C:\Windows\MEMORY.DMP' -EA SilentlyContinue)
$dumps += @(Get-ChildItem 'C:\Windows\Minidump' -Filter *.dmp -EA SilentlyContinue)
$dumps += @(Get-ChildItem 'C:\Windows\LiveKernelReports' -Recurse -Filter *.dmp -EA SilentlyContinue)
$dumps = @($dumps | Sort-Object LastWriteTime)

foreach ($d in $dumps) {
    $log = Join-Path $out ($d.BaseName + '.txt')
    '=== {0}  {1:dd.MM HH:mm}  {2} MB' -f $d.Name, $d.LastWriteTime, [int]($d.Length/1MB)
    # cdb лочит дамп только на чтение; MEMORY.DMP 2 ГБ разбирается минутами (символы качаются один раз)
    & $cdb -z $d.FullName -y $sym -logo $log -c '.symfix+; !analyze -v; q' 2>&1 | Out-Null
    $t = Get-Content $log -EA SilentlyContinue
    $keys = 'BUGCHECK_CODE','BUGCHECK_P1','BUGCHECK_P2','BUGCHECK_P3','BUGCHECK_P4','READ_ADDRESS','WRITE_ADDRESS',
            'PROCESS_NAME','MODULE_NAME','IMAGE_NAME','IMAGE_VERSION','SYMBOL_NAME','FAILURE_BUCKET_ID','FAILURE_ID_HASH','TRAP_FRAME','CURRENT_IRQL'
    foreach ($k in $keys) { $t | Where-Object { $_ -match ('^' + $k + ':') } | Select-Object -First 1 | ForEach-Object { '  ' + $_ } }
    $i = [Array]::FindIndex([string[]]$t, [Predicate[string]]{ param($l) $l -match '^STACK_TEXT:' })
    if ($i -ge 0) {
        '  STACK_TEXT:'
        $t[($i+1)..([Math]::Min($t.Count-1, $i+$StackLines))] | Where-Object { $_ -ne '' } | ForEach-Object {
            # адреса/аргументы обрезаем, оставляем модуль!функцию
            $parts = $_ -split ' : '
            '    ' + $(if ($parts.Count -gt 1) { $parts[-1] } else { $_ })
        }
    }
    ''
}
'Логи: ' + $out
