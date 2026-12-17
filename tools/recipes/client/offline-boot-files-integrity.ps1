# Read-only: цілісність файлів раннього завантаження офлайн-Windows (СЗ 170967).
# Граблі: Boot Manager показує «0x00000000 + Enter повторити» — коду немає, причину треба шукати по файлах:
# битий підпис winload/ntoskrnl/boot-драйвера (запис через нестабільну RAM), битий кущ SYSTEM, недобитий hiberfil.
param([string]$Root = 'D:', [int]$EspVolume = 2)

"== hiberfil header (HIBR/WAKE = є образ для resume, RSTR = resume йде, нулі = порожній)"
$hf = "$Root\hiberfil.sys"
if (Test-Path -LiteralPath $hf) {
  # NTFS не дає відкрити hiberfil.sys навіть SYSTEM'у (Access denied) — тоді лише розмір/час
  try {
    $fs = [IO.File]::Open($hf,'Open','Read','ReadWrite'); $b = New-Object byte[] 16; [void]$fs.Read($b,0,16); $len = $fs.Length; $fs.Close()
    'size={0:N0}  sig="{1}"  hex={2}' -f $len,([Text.Encoding]::ASCII.GetString($b,0,4) -replace '[^\x20-\x7E]','.'),(($b[0..7] | % { $_.ToString('X2') }) -join ' ')
  } catch { $i = Get-Item -LiteralPath $hf -Force; 'не читається ({0}); size={1:N0} LastWrite={2}' -f $_.Exception.GetType().Name, $i.Length, $i.LastWriteTime }
}

"== підписи ланцюга завантаження"
$files = @(
  "\\?\GLOBALROOT\Device\HarddiskVolume$EspVolume\EFI\Microsoft\Boot\bootmgfw.efi",
  "\\?\GLOBALROOT\Device\HarddiskVolume$EspVolume\EFI\Boot\bootx64.efi",
  "$Root\Windows\System32\winload.efi", "$Root\Windows\System32\winresume.efi",
  "$Root\Windows\System32\ntoskrnl.exe", "$Root\Windows\System32\hal.dll",
  "$Root\Windows\System32\ci.dll", "$Root\Windows\System32\bootvid.dll", "$Root\Windows\System32\kdcom.dll"
)
foreach ($f in $files) {
  try { $s = Get-AuthenticodeSignature -LiteralPath $f -EA Stop; '{0,-14} {1}' -f $s.Status, $f } catch { "MISSING/ERR    $f : $($_.Exception.Message)" }
}

"== підписи драйверів (тільки не-Valid; NotSigned у інбокс-драйверів офлайн — норма: каталог офлайн-ОС не перевіряється, дивитись лише HashMismatch)"
$bad = Get-ChildItem "$Root\Windows\System32\drivers" -Filter *.sys -EA SilentlyContinue | % {
  $s = Get-AuthenticodeSignature -LiteralPath $_.FullName
  if ($s.Status -notin 'Valid','NotSigned') { '{0,-14} {1}  {2:N0}  {3}' -f $s.Status, $_.Name, $_.Length, $_.LastWriteTime }
}
if ($bad) { $bad } else { 'усі .sys Valid' }

"== кущ SYSTEM: контрольна сума base block і обхід hbin"
foreach ($h in 'SYSTEM','SOFTWARE') {
  $p = "$Root\Windows\System32\config\$h"
  $bytes = [IO.File]::ReadAllBytes($p)
  $x = [uint32]0; for ($i = 0; $i -lt 0x1FC; $i += 4) { $x = $x -bxor [BitConverter]::ToUInt32($bytes,$i) }
  $stored = [BitConverter]::ToUInt32($bytes,0x1FC)
  $hiveLen = [BitConverter]::ToUInt32($bytes,0x28)
  [int64]$off = 0x1000; $n = 0; $err = $null; [int64]$end = 0x1000 + [int64]$hiveLen
  while ($off -lt $end) {
    if ($off + 12 -gt $bytes.Length) { $err = 'file shorter than hiveLen (file=0x{0:X}, need 0x{1:X})' -f [int64]$bytes.Length, $end; break }
    $sig = [Text.Encoding]::ASCII.GetString($bytes,[int]$off,4)
    if ($sig -ne 'hbin') { $err = 'no hbin @0x{0:X} (got {1})' -f $off, ($sig -replace '[^\x20-\x7E]','.'); break }
    [int64]$sz = [BitConverter]::ToUInt32($bytes,[int]$off+8)
    if ($sz -eq 0 -or ($sz % 0x1000) -ne 0) { $err = 'bad hbin size 0x{0:X} @0x{1:X}' -f $sz, $off; break }
    $off += $sz; $n++
  }
  '{0,-9} checksum {1} (calc 0x{2:X8} / stored 0x{3:X8})  hiveLen=0x{4:X}  hbins={5}  {6}' -f $h, ($(if ($x -eq $stored) {'OK'} else {'BAD'})), $x, $stored, $hiveLen, $n, ($(if ($err) {"ERR: $err"} else {'обхід OK'}))
}
