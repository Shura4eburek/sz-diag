$OutputEncoding = [Console]::OutputEncoding = [Text.Encoding]::UTF8
# «Пропала картинка / не реагируют клавиатура и мышь» — срез ПРЯМО СЕЙЧАС (172007, 2026-12-17). Только чтение.
#
# Грабля: во время теста CS2 оператор сообщил «экран погас, мышь не двигается», а `alive` уже
# врал про питание (бэклог п.308). Нужно за один заход отделить «машина/ОС» от «монитор/ввод»:
# активны ли мониторы и на каком разрешении адаптеры, какие Monitor/USB/HID не в статусе OK,
# что Kernel-PnP успел записать про подключение/отключение устройств и не заблокирована ли сессия.
# Собрано из двух разовых скриптов той заявки (ev + usb). Полная история USB — usb-topology.ps1,
# карта «что воткнуто» — usb-present-map.ps1, мигание картинки за дни — display-blink-recon.ps1.
#
#   szcli exec <СЗ> -f tools\recipes\client\screen-input-lost-now.ps1 --param Minutes=20
param([int]$Minutes = 20)   # ← окно для журналов System и Kernel-PnP
$since = (Get-Date).AddMinutes(-$Minutes)
$short = { param($m, $n) $m = ($m -replace '\s+', ' '); $m.Substring(0, [Math]::Min($n, $m.Length)) }

"=== System Warning/Error/Critical за $Minutes мин ==="
Get-WinEvent -FilterHashtable @{LogName='System'; StartTime=$since; Level=1,2,3} -EA 0 |
  Select-Object -First 25 TimeCreated, ProviderName, Id, @{n='m'; e={ & $short $_.Message 140 }} |
  Format-Table -Auto -Wrap | Out-String -Width 220

'=== Мониторы (WmiMonitorBasicDisplayParams, активные) ==='
Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorBasicDisplayParams -EA 0 |
  Select-Object InstanceName, Active | Format-Table -Auto | Out-String -Width 200

'=== Видеоадаптеры и текущее разрешение ==='
Get-CimInstance Win32_VideoController |
  Select-Object Name, CurrentHorizontalResolution, CurrentVerticalResolution, Status | Format-Table -Auto | Out-String -Width 200

'=== Monitor/USB/HID/клавиатуры/мыши НЕ в статусе OK (присутствующие) ==='
Get-PnpDevice -PresentOnly -EA 0 |
  Where-Object { $_.Class -in 'Monitor','USB','HIDClass','Keyboard','Mouse' -and $_.Status -ne 'OK' } |
  Select-Object Class, FriendlyName, Status | Format-Table -Auto | Out-String -Width 200

'=== Присутствующие USB/HID сейчас ==='
Get-PnpDevice -PresentOnly -EA 0 | Where-Object { $_.InstanceId -like 'USB\*' -or $_.InstanceId -like 'HID\*' } |
  Select-Object Class, FriendlyName, Status | Sort-Object Class | Format-Table -Auto | Out-String -Width 200

"=== Kernel-PnP за $Minutes мин (подключение/отключение устройств) ==="
foreach ($log in 'Microsoft-Windows-Kernel-PnP/Configuration', 'Microsoft-Windows-Kernel-PnP/Device Management') {
  "--- $log"
  Get-WinEvent -FilterHashtable @{LogName=$log; StartTime=$since} -EA 0 |
    Select-Object -First 30 TimeCreated, Id, @{n='m'; e={ & $short $_.Message 160 }} |
    Format-Table -Auto -Wrap | Out-String -Width 220
}

'=== Клавиатуры/мыши — все, включая отсутствующие (Present=False = было и пропало) ==='
Get-PnpDevice -Class Keyboard, Mouse -EA 0 | Select-Object Class, FriendlyName, Status, Present |
  Format-Table -Auto | Out-String -Width 200

'=== Сессия пользователя / блокировка ==='
quser 2>&1
