# Nagruzka CHTENIEM na odin NVMe mimo kesha OS + vahta za nim po SERIJNIKU. Dannye klienta ne menyaet.
# Grablya (SZ 170956): dva odinakovyh 990 PRO - slot-watch.ps1 sravnivaet FriendlyName i propazhu odnogo iz
# dvojnikov ne nazovet; disk-stress.ps1 chitaet cherez kesh, a pri 64 GB OZU eto nagruzka na pamyat, ne na SSD.
# Otval vidno po Storport 500/550/551/516, a v System za sekundy valitsya shkval disk/51.
# Nagruzka preryvistaya (LoadSec/IdleSec): perehody prostoy -> polnaya nagruzka. Pri otvale - STOP.
# Zapusk: szcli exec <SZ> -f nvme-read-load-watch.ps1 --detach
$Letter  = 'D'
$Serial  = '0025_3844_51A0_7ECB.'   # zashchita ot pereputannyh diskov: ne sovpal - ne startuem
$Minutes = 30
$LoadSec = 240
$IdleSec = 30
$Log     = "C:\ProgramData\szdiag\nvme-read-$Letter-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"

$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Path (Split-Path $Log) -Force | Out-Null
$sw = New-Object IO.StreamWriter($Log, $false, (New-Object Text.UTF8Encoding($false))); $sw.AutoFlush = $true
function Say([string]$m) { $l = "{0:HH:mm:ss}  {1}" -f (Get-Date), $m; $l; $sw.WriteLine($l) }

Add-Type -TypeDefinition @'
using System;
using System.Collections.Concurrent;
using System.Runtime.InteropServices;
using System.Threading;
public static class SzReadLoad {
  [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  static extern IntPtr CreateFileW(string n, uint a, uint s, IntPtr sec, uint d, uint f, IntPtr t);
  [DllImport("kernel32.dll", SetLastError=true)]
  static extern bool ReadFile(IntPtr h, IntPtr b, uint n, out uint r, IntPtr ov);
  [DllImport("kernel32.dll", SetLastError=true)]
  static extern bool SetFilePointerEx(IntPtr h, long d, IntPtr np, uint m);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32.dll")] static extern IntPtr VirtualAlloc(IntPtr a, UIntPtr s, uint t, uint p);
  [DllImport("kernel32.dll")] static extern bool VirtualFree(IntPtr a, UIntPtr s, uint t);
  public static long Bytes, Ops, OpenSkips;
  public static int Errors, Bugs;
  public static long MaxMs;
  public static volatile bool Stop, Pause;
  public static ConcurrentQueue<string> Msgs = new ConcurrentQueue<string>();
  static string[] files; static long[] sizes;
  public static void Start(string[] f, long[] s, int seq, int rnd) {
    files = f; sizes = s;
    for (int i = 0; i < seq + rnd; i++) {
      bool isSeq = i < seq; int seed = i * 7919 + Environment.TickCount;
      Thread t = new Thread(delegate() { try { Work(isSeq, seed); } catch (Exception ex) { Interlocked.Increment(ref Bugs); Msgs.Enqueue("SCRIPT BUG (ne disk): " + ex.GetType().Name + " " + ex.Message); } });
      t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Start();
    }
  }
  static void Fail(string op, string f, long off) {
    int e = Marshal.GetLastWin32Error(); int n = Interlocked.Increment(ref Errors);
    if (n <= 20) Msgs.Enqueue("!!! IO ERROR " + op + " win32=" + e + " off=" + off + " " + f);
    Thread.Sleep(200);
  }
  static void Work(bool seq, int seed) {
    Random r = new Random(seed); int bs = seq ? 1048576 : 65536;
    IntPtr buf = VirtualAlloc(IntPtr.Zero, (UIntPtr)(uint)bs, 0x3000, 4);
    while (!Stop) {
      int i = r.Next(files.Length);
      IntPtr h = CreateFileW(files[i], 0x80000000, 7, IntPtr.Zero, 3, 0x20000000, IntPtr.Zero);
      if (h == new IntPtr(-1)) {
        int e = Marshal.GetLastWin32Error();
        if (e == 5 || e == 32 || e == 2 || e == 3) { Interlocked.Increment(ref OpenSkips); Thread.Sleep(20); } else Fail("open", files[i], 0);
        continue;
      }
      long blocks = sizes[i] / bs; int max = seq ? 2048 : 400;
      long pos = seq ? (long)(r.NextDouble() * blocks) : 0;
      for (int k = 0; k < max && !Stop; k++) {
        while (Pause && !Stop) Thread.Sleep(50);
        long b = seq ? pos + k : (long)(r.NextDouble() * blocks);
        if (b >= blocks) break;
        uint got; long t0 = DateTime.UtcNow.Ticks;
        if (!SetFilePointerEx(h, b * bs, IntPtr.Zero, 0) || !ReadFile(h, buf, (uint)bs, out got, IntPtr.Zero)) { Fail("read", files[i], b * bs); break; }
        long ms = (DateTime.UtcNow.Ticks - t0) / 10000; if (ms > MaxMs) MaxMs = ms;
        Interlocked.Add(ref Bytes, got); Interlocked.Increment(ref Ops);
      }
      CloseHandle(h);
    }
    VirtualFree(buf, UIntPtr.Zero, 0x8000);
  }
}
'@

$num = (Get-Partition -DriveLetter $Letter).DiskNumber
$d = Get-Disk -Number $num
if ($d.SerialNumber.Trim() -ne $Serial) { Say "STOP: $Letter = $($d.SerialNumber), ozhidali $Serial"; $sw.Close(); return }
Say "START chtenie: $Letter = Disk$num $($d.FriendlyName) SN $($d.SerialNumber), $Minutes min, $LoadSec s nagruzka / $IdleSec s prostoy"
$ErrorActionPreference = 'SilentlyContinue'
$set = @(Get-ChildItem "${Letter}:\" -Recurse -File -Force | Where-Object { $_.Length -gt 64MB -and $_.FullName -notlike '*System Volume Information*' })
if ($set.Count -eq 0) { Say 'STOP: net faylov > 64 MB'; $sw.Close(); return }
Say ("fajlov {0}, {1:N0} GB" -f $set.Count, (($set | Measure-Object Length -Sum).Sum / 1GB))
$pd = Get-PhysicalDisk | Where-Object DeviceId -eq "$num"
$t0 = Get-Date; $evFrom = $t0; $end = $t0.AddMinutes($Minutes); $drop = $false; $peakT = 0; $busy = 0; $tick = 0
# Grablya: $set.Length - eto dlina MASSIVA, a ne razmery faylov -> long[] iz 1 elementa -> IndexOutOfRange v potoke, PowerShell padaet (exit 2)
[SzReadLoad]::Start([string[]]@($set | ForEach-Object FullName), [long[]]@($set | ForEach-Object Length), 4, 12)
$phaseEnd = (Get-Date).AddSeconds($LoadSec); $prevB = 0L; $prevT = Get-Date
while ((Get-Date) -lt $end -and -not $drop) {
  Start-Sleep -Seconds 5; $tick++
  $m = $null; while ([SzReadLoad]::Msgs.TryDequeue([ref]$m)) { Say $m }
  $from = $evFrom; $evFrom = Get-Date
  $ev = @(Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Storage-Storport/Operational'; Id=500,516,550,551; StartTime=$from} -MaxEvents 20) +
        @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='disk','stornvme','Microsoft-Windows-Ntfs','Microsoft-Windows-WHEA-Logger'; Level=1,2,3; StartTime=$from} -MaxEvents 20)
  foreach ($e in $ev | Where-Object { $_ }) { Say (">>> {0}/{1} {2:HH:mm:ss} {3}" -f $e.ProviderName, $e.Id, $e.TimeCreated, (($e.Message -replace '\s+',' ') -replace '^(.{160}).*','$1')) }
  $live = @(Get-Disk); $here = @($live | Where-Object { $_.SerialNumber -and $_.SerialNumber.Trim() -eq $Serial }).Count
  if ($live.Count -gt 0 -and $here -eq 0) { Say "!!! DISK $Serial PROPAL iz Get-Disk"; $drop = $true }
  if (@($ev | Where-Object { $_ -and $_.Id -in 500,516,550,551,129,11 }).Count -gt 0 -or [SzReadLoad]::Errors -gt 0) { $drop = $true }
  if ($tick % 6 -eq 0 -or $drop) {
    $now = Get-Date; $b = [SzReadLoad]::Bytes
    $t = if (-not $drop) { ($pd | Get-StorageReliabilityCounter).Temperature }; if ($t -gt $peakT) { $peakT = $t }
    Say ("{0} {1:N0} MB/s | vsego {2:N0} GB | T {3} C | max IO {4} ms | oshibok {5}" -f $(if ([SzReadLoad]::Pause) {'prostoy '} else {'nagruzka'}), (($b - $prevB) / 1MB / ($now - $prevT).TotalSeconds), ($b / 1GB), $t, [SzReadLoad]::MaxMs, [SzReadLoad]::Errors)
    $prevB = $b; $prevT = $now
  }
  if ((Get-Date) -ge $phaseEnd) { [SzReadLoad]::Pause = -not [SzReadLoad]::Pause; $phaseEnd = (Get-Date).AddSeconds($(if ([SzReadLoad]::Pause) { $IdleSec } else { $LoadSec })) }
}
[SzReadLoad]::Stop = $true; Start-Sleep -Seconds 3
$m = $null; while ([SzReadLoad]::Msgs.TryDequeue([ref]$m)) { Say $m }
Say ("{0}: {1:N1} min, {2:N0} GB, oshibok {3}, pik {4} C, max IO {5} ms, propuskov otkrytiya {6}, sboev skripta {7}" -f $(if ($drop) { 'OTVAL/OSHIBKA - ostanovleno' } else { 'FINISH bez otvala' }), ((Get-Date) - $t0).TotalMinutes, ([SzReadLoad]::Bytes / 1GB), [SzReadLoad]::Errors, $peakT, [SzReadLoad]::MaxMs, [SzReadLoad]::OpenSkips, [SzReadLoad]::Bugs)
$sw.Close()
