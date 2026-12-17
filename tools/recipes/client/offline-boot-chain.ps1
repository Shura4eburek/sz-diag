# Read-only: чому друга (не завантажена зараз) Windows падає в WinRE.
# Граблі (СЗ 170967): на столі машина вантажиться з сервісного SSD, клієнтська ОС — на іншому диску.
# ESP клієнтського диска без літери → bcdedit /enum бачить лише свій BCD. Читаємо чужий BCD через
# \\?\GLOBALROOT\Device\HarddiskVolumeN без монтування ESP; заголовки кустів реєстру — без reg load
# (reg load реплеїть логи = запис на клієнтський диск).
param([string]$Root = 'D:')

"== BCD на всіх ESP"
foreach ($n in 1..12) {
  $f = "\\?\GLOBALROOT\Device\HarddiskVolume$n\EFI\Microsoft\Boot\BCD"
  if (Test-Path -LiteralPath $f) { "--- HarddiskVolume$n"; bcdedit /store $f /enum osloader | Out-String -Width 200 }
}

"== заголовки кустів (seq1 != seq2 = брудний, потрібен реплей .LOG1/.LOG2)"
foreach ($h in 'SYSTEM','SOFTWARE','SAM','SECURITY','DEFAULT') {
  $p = "$Root\Windows\System32\config\$h"
  try {
    $fs = [IO.File]::Open($p,'Open','Read','ReadWrite'); $b = New-Object byte[] 16; [void]$fs.Read($b,0,16); $fs.Close()
    '{0,-9} sig={1} seq1={2} seq2={3}' -f $h,[Text.Encoding]::ASCII.GetString($b,0,4),[BitConverter]::ToUInt32($b,4),[BitConverter]::ToUInt32($b,8)
  } catch { "$h: $_" }
}
Get-ChildItem "$Root\Windows\System32\config" -Force -EA SilentlyContinue | ? { $_.Name -match '^(SYSTEM|SOFTWARE)(\.LOG\d)?$' } | Select Name,Length | Format-Table -Auto | Out-String

"== Startup Repair / pending / dirty / BitLocker"
Get-Content "$Root\Windows\System32\LogFiles\Srt\SrtTrail.txt" -EA SilentlyContinue | Select -Last 40
Get-Item "$Root\Windows\WinSxS\pending.xml*" -Force -EA SilentlyContinue | Select Name,Length,LastWriteTime
fsutil dirty query $Root
manage-bde -status $Root 2>&1 | Select-String 'Conversion|Protection|Lock'

"== NTFS 55/131/98 та вимкнення з офлайн System.evtx"
Get-WinEvent -Path "$Root\Windows\System32\winevt\Logs\System.evtx" -FilterXPath "*[System[(EventID=55 or EventID=131 or EventID=98 or EventID=41 or EventID=6008 or EventID=1001 or EventID=29)]]" -MaxEvents 30 -EA SilentlyContinue |
  Select TimeCreated,Id,@{n='Msg';e={ $m = $_.Message -replace '\s+',' '; $m.Substring(0,[Math]::Min(200,$m.Length)) }} | Format-Table -Auto -Wrap | Out-String -Width 260
