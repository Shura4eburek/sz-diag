# Все события System (Warning+) в окне, когда стояла конкретная видеокарта.
# Грабля: diag показывает только Critical/Error и общий счётчик — при свапах GPU на тестовой ОС
# нельзя понять, что сыпалось именно на одной карте (СЗ 171491: 5090 vs 4070 Ti).
# Параметры: From/To — 'yyyy-MM-dd HH:mm'.
param([string]$From = '2026-12-10 15:13', [string]$To = '2026-12-11 16:15')
$f = [datetime]::ParseExact($From, 'yyyy-MM-dd HH:mm', $null)
$t = [datetime]::ParseExact($To, 'yyyy-MM-dd HH:mm', $null)
$ev = Get-WinEvent -FilterHashtable @{LogName = 'System'; StartTime = $f; EndTime = $t; Level = 1, 2, 3} -EA 0
"=== Счётчик по провайдеру/Id ==="
$ev | Group-Object { ('{0}/{1}' -f $_.ProviderName, $_.Id) } | Sort-Object Count -Descending |
    Select-Object -First 30 | ForEach-Object { ('{0,5}  {1}' -f $_.Count, $_.Name) }
"=== Не disk-153, последние 40 ==="
$ev | Where-Object { -not ($_.ProviderName -eq 'disk' -and $_.Id -eq 153) } | Select-Object -First 40 |
    ForEach-Object { ('{0:dd.MM HH:mm:ss} {1}/{2}: {3}' -f $_.TimeCreated, $_.ProviderName, $_.Id, (($_.Message -replace '\s+', ' ')).Substring(0, [Math]::Min(160, ($_.Message -replace '\s+', ' ').Length))) }
"=== USB4 / контроллер, к которому висит UAS ==="
$p = (Get-PnpDeviceProperty -InstanceId 'USB\VID_0BDA&PID_9210\MSFT30012345679039' -KeyName DEVPKEY_Device_Parent -EA 0).Data
while ($p -and $p -notmatch '^PCI\\') { "  $p"; $p = (Get-PnpDeviceProperty -InstanceId $p -KeyName DEVPKEY_Device_Parent -EA 0).Data }
if ($p) { ('  {0} = {1}' -f $p, (Get-PnpDevice -InstanceId $p).FriendlyName) }
