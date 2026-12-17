# Istoriya Storport/Operational po diskam i dnyam (READ ONLY). Grablya: SZ 170956 - System zabit 47k sobytiy
# disk/51 i hranit tolko 5 minut, a Storport/Operational derzhit mesyacy: taymauty (500), sbrosy (550),
# IO >30 s (557), surprise remove (551). Privyazka po Class Disk Device Guid, a ne po nomeru porta (port plavaet).
$ErrorActionPreference = 'SilentlyContinue'
'=== Disk GUID -> disk ==='
Get-Disk | Select-Object Number, SerialNumber, Guid, Path | Format-List
Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Ntfs/Operational','System'; ProviderName='Microsoft-Windows-Ntfs'; Id=98,145,142,4,10} -MaxEvents 6 | ForEach-Object { "$($_.TimeCreated) $($_.Id) $($_.Message -replace '\s+',' ')" }
$log = 'Microsoft-Windows-Storage-Storport/Operational'
$i = Get-WinEvent -ListLog $log
$old = Get-WinEvent -LogName $log -Oldest -MaxEvents 1
"log: $($i.RecordCount) zapisey, s $($old.TimeCreated)"
$ev = Get-WinEvent -FilterHashtable @{LogName=$log; Id=500,549,550,551,554,557}
$rows = foreach ($e in $ev) {
  $g = if ($e.Message -match 'Disk Device Guid is \{([0-9a-f]{8})') { $Matches[1] } else { '-' }
  $p = if ($e.Message -match 'Port = (\d+)') { $Matches[1] } else { '-' }
  [pscustomobject]@{ T=$e.TimeCreated; D=$e.TimeCreated.ToString('yyyy-MM-dd'); Id=$e.Id; G=$g; P=$p; M=$e.Message }
}
'=== den | disk | port | id:sht ==='
$rows | Group-Object D,G,P | Sort-Object { $_.Group[0].D } | ForEach-Object {
  "{0} | {1}" -f $_.Name, (($_.Group | Group-Object Id | Sort-Object Name | ForEach-Object { "$($_.Name):$($_.Count)" }) -join ' ') }
'=== 500 / 550 / 551 poimenno ==='
$rows | Where-Object { $_.Id -in 500,550,551 } | Sort-Object T | ForEach-Object { "{0:dd.MM.yy HH:mm:ss} {1} {2} port {3}" -f $_.T, $_.Id, $_.G, $_.P }
'=== 549: polnyy tekst - pervoe, i vse za segodnya ==='
$f = $rows | Where-Object Id -eq 549 | Sort-Object T
$f | Select-Object -First 1 | ForEach-Object { "$($_.T) $($_.M -replace '\s+',' ')" }
$f | Where-Object { $_.T -gt (Get-Date).Date } | ForEach-Object { "$($_.T) $($_.M -replace '\s+',' ')" }
'=== 549 po tekstu oshibki ==='
$f | ForEach-Object { $x = if ($_.M -match '(?s)\}:\s*(.{0,200})') { $Matches[1] -replace '\s+',' ' } else { '?' }; "$($_.G) $x" } | Group-Object | Sort-Object Count -Descending | Select-Object -First 12 | ForEach-Object { "$($_.Count) x $($_.Name)" }
'=== 516 / 524 miniport: obrazcy XML ==='
foreach ($id in 516,524) { Get-WinEvent -FilterHashtable @{LogName=$log; Id=$id} -MaxEvents 2 | ForEach-Object { "$($_.TimeCreated) $id"; (([xml]$_.ToXml()).Event.EventData.Data | ForEach-Object { "$($_.Name)=$($_.'#text')" }) -join '; ' } }
'=== Dampy: BugCheck iz zagolovka ==='
Get-ChildItem C:\Windows\Minidump\*.dmp | ForEach-Object {
  $fs = [IO.File]::Open($_.FullName,'Open','Read','ReadWrite'); $b = New-Object byte[] 128; [void]$fs.Read($b,0,128); $fs.Close()
  "{0}: 0x{1:X} p1=0x{2:X} p2=0x{3:X} p3=0x{4:X} p4=0x{5:X}" -f $_.Name, [BitConverter]::ToUInt32($b,0x38), [BitConverter]::ToUInt64($b,0x40), [BitConverter]::ToUInt64($b,0x48), [BitConverter]::ToUInt64($b,0x50), [BitConverter]::ToUInt64($b,0x58) }
