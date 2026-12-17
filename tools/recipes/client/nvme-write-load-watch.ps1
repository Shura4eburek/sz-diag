# Nagruzka ZAPISYU + obratnoe chtenie so sverkoy na odin NVMe, mimo kesha OS, + fonovoe chtenie faylov klienta,
# + vahta za diskom po SERIJNIKU. Fayly klienta tolko chitayutsya; pishem svoi fayly v <disk>:\szdiag-write-test
# i udalyaem ih.
# Grablya (SZ 170956): otvaly D u klienta shli vmeste s zapisyu (Ntfs 140 "failed to flush", tom stal RAW), a
# test chteniem 30 min / 9.9 TB defekt ne vosproizvel. disk-stress-write.ps1 pishet cherez kesh, i obratnoe
# chtenie vozvrashchaet dannye iz page cache (p.141) - zdes NO_BUFFERING|WRITE_THROUGH na zapisi i NO_BUFFERING
# na sverke. Zapis porciyami v nachale kazhdoy fazy nagruzki: perehody + byudzhet razmazan po vsemu progonu.
# Zapusk: szcli exec <SZ> -f nvme-write-load-watch.ps1 --detach
$Letter     = 'D'
$Serial     = '0025_3844_51A0_7ECB.'   # zashchita ot pereputannyh diskov
$Minutes    = 60
$LoadSec    = 240
$IdleSec    = 30
$WriteCapGB = 400                       # byudzhet zapisi na ves progon
$Writers    = 4                         # potokov zapisi = faylov v porcii
$FileGB     = 8                         # porciya = Writers * FileGB (32 GB)
$MinFreeGB  = 100
$Log        = "C:\ProgramData\szdiag\nvme-write-$Letter-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"

$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Path (Split-Path $Log) -Force | Out-Null
$sw = New-Object IO.StreamWriter($Log, $false, (New-Object Text.UTF8Encoding($false))); $sw.AutoFlush = $true
function Say([string]$m) { $l = "{0:HH:mm:ss}  {1}" -f (Get-Date), $m; $l; $sw.WriteLine($l) }

Add-Type -TypeDefinition @'
using System;
using System.Collections.Concurrent;
using System.Runtime.InteropServices;
using System.Threading;
public static class SzWriteLoad {
  [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  static extern IntPtr CreateFileW(string n, uint a, uint s, IntPtr sec, uint d, uint f, IntPtr t);
  [DllImport("kernel32.dll", SetLastError=true)]
  static extern bool ReadFile(IntPtr h, IntPtr b, uint n, out uint r, IntPtr ov);
  [DllImport("kernel32.dll", SetLastError=true)]
  static extern bool WriteFile(IntPtr h, IntPtr b, uint n, out uint w, IntPtr ov);
  [DllImport("kernel32.dll", SetLastError=true)]
  static extern bool SetFilePointerEx(IntPtr h, long d, IntPtr np, uint m);
  [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  static extern bool DeleteFileW(string n);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32.dll")] static extern IntPtr VirtualAlloc(IntPtr a, UIntPtr s, uint t, uint p);
  [DllImport("msvcrt.dll", CallingConvention=CallingConvention.Cdecl)] static extern int memcmp(IntPtr a, IntPtr b, UIntPtr n);
  const int BS = 1048576; const int NPAT = 64;
  public static long ReadBytes, WriteBytes, VerifyBytes, OpenSkips, MaxMs;
  public static int Errors, Bugs, Mismatch, FilesDone;
  public static volatile bool Stop, Pause;
  public static ConcurrentQueue<string> Msgs = new ConcurrentQueue<string>();
  static string[] files; static long[] sizes; static IntPtr[] pat;
  static SemaphoreSlim writeGo = new SemaphoreSlim(0);
  static string dir; static long fileBlocks; static int seq = 0;
  static void Run(ThreadStart w) {
    Thread t = new Thread(delegate() { try { w(); } catch (Exception ex) { Interlocked.Increment(ref Bugs); Msgs.Enqueue("SCRIPT BUG (ne disk): " + ex.GetType().Name + " " + ex.Message); } });
    t.IsBackground = true; t.Priority = ThreadPriority.BelowNormal; t.Start();
  }
  public static void Start(string[] f, long[] s, int seqR, int rndR, string d, int writers, int fileGB) {
    files = f; sizes = s; dir = d; fileBlocks = (long)fileGB * 1024;
    pat = new IntPtr[NPAT]; Random r = new Random(12345); byte[] tmp = new byte[BS];
    for (int i = 0; i < NPAT; i++) { r.NextBytes(tmp); pat[i] = VirtualAlloc(IntPtr.Zero, (UIntPtr)(uint)BS, 0x3000, 4); Marshal.Copy(tmp, 0, pat[i], BS); }
    for (int i = 0; i < seqR + rndR; i++) { bool q = i < seqR; int seed = i * 7919 + Environment.TickCount; Run(delegate() { Reader(q, seed); }); }
    for (int i = 0; i < writers; i++) Run(Writer);
  }
  public static void RequestWrite(int n) { writeGo.Release(n); }
  static void Fail(string op, string f, long off) {
    int e = Marshal.GetLastWin32Error(); int n = Interlocked.Increment(ref Errors);
    if (n <= 20) Msgs.Enqueue("!!! IO ERROR " + op + " win32=" + e + " off=" + off + " " + f);
    Thread.Sleep(200);
  }
  static void Lat(long t0) { long ms = (DateTime.UtcNow.Ticks - t0) / 10000; if (ms > MaxMs) MaxMs = ms; }
  static void Writer() {
    IntPtr rb = VirtualAlloc(IntPtr.Zero, (UIntPtr)(uint)BS, 0x3000, 4);
    while (!Stop) {
      if (!writeGo.Wait(500)) continue;
      int id = Interlocked.Increment(ref seq); string fn = dir + "\\w" + id + ".bin"; bool ok = true;
      IntPtr h = CreateFileW(fn, 0x40000000, 0, IntPtr.Zero, 2, 0xA0000000, IntPtr.Zero);
      if (h == new IntPtr(-1)) { Fail("create", fn, 0); continue; }
      for (long b = 0; b < fileBlocks && !Stop; b++) {
        uint w; long t0 = DateTime.UtcNow.Ticks;
        if (!WriteFile(h, pat[(b * 31 + id) % NPAT], BS, out w, IntPtr.Zero)) { Fail("write", fn, b * BS); ok = false; break; }
        Lat(t0); Interlocked.Add(ref WriteBytes, w);
      }
      CloseHandle(h);
      if (ok && !Stop) {
        h = CreateFileW(fn, 0x80000000, 1, IntPtr.Zero, 3, 0x20000000, IntPtr.Zero);
        if (h == new IntPtr(-1)) { Fail("open-verify", fn, 0); ok = false; }
        else {
          for (long b = 0; b < fileBlocks && !Stop; b++) {
            uint got; long t0 = DateTime.UtcNow.Ticks;
            if (!ReadFile(h, rb, BS, out got, IntPtr.Zero) || got != BS) { Fail("verify-read", fn, b * BS); break; }
            Lat(t0); Interlocked.Add(ref VerifyBytes, got);
            if (memcmp(rb, pat[(b * 31 + id) % NPAT], (UIntPtr)(uint)BS) != 0) {
              int n = Interlocked.Increment(ref Mismatch); Interlocked.Increment(ref Errors);
              if (n <= 20) Msgs.Enqueue("!!! VERIFY MISMATCH " + fn + " off=" + (b * BS));
            }
          }
          CloseHandle(h);
        }
      }
      DeleteFileW(fn); Interlocked.Increment(ref FilesDone);
    }
  }
  static void Reader(bool sq, int seed) {
    Random r = new Random(seed); int bs = sq ? BS : 65536;
    IntPtr buf = VirtualAlloc(IntPtr.Zero, (UIntPtr)(uint)bs, 0x3000, 4);
    while (!Stop) {
      int i = r.Next(files.Length);
      IntPtr h = CreateFileW(files[i], 0x80000000, 7, IntPtr.Zero, 3, 0x20000000, IntPtr.Zero);
      if (h == new IntPtr(-1)) {
        int e = Marshal.GetLastWin32Error();
        if (e == 5 || e == 32 || e == 2 || e == 3) { Interlocked.Increment(ref OpenSkips); Thread.Sleep(20); } else Fail("open", files[i], 0);
        continue;
      }
      long blocks = sizes[i] / bs; int max = sq ? 2048 : 400;
      long pos = sq ? (long)(r.NextDouble() * blocks) : 0;
      for (int k = 0; k < max && !Stop; k++) {
        while (Pause && !Stop) Thread.Sleep(50);
        long b = sq ? pos + k : (long)(r.NextDouble() * blocks);
        if (b >= blocks) break;
        uint got; long t0 = DateTime.UtcNow.Ticks;
        if (!SetFilePointerEx(h, b * bs, IntPtr.Zero, 0) || !ReadFile(h, buf, (uint)bs, out got, IntPtr.Zero)) { Fail("read", files[i], b * bs); break; }
        Lat(t0); Interlocked.Add(ref ReadBytes, got);
      }
      CloseHandle(h);
    }
  }
}
'@

$num = (Get-Partition -DriveLetter $Letter).DiskNumber
$d = Get-Disk -Number $num
if ($d.SerialNumber.Trim() -ne $Serial) { Say "STOP: $Letter = $($d.SerialNumber), ozhidali $Serial"; $sw.Close(); return }
$freeGB = [math]::Round((Get-PSDrive $Letter).Free / 1GB)
if ($freeGB - $Writers * $FileGB -lt $MinFreeGB) { Say "STOP: svobodno $freeGB GB, porciya $($Writers * $FileGB) GB, porog $MinFreeGB GB"; $sw.Close(); return }
$dir = "${Letter}:\szdiag-write-test"; New-Item -ItemType Directory -Path $dir -Force | Out-Null
Say "START zapis+sverka: $Letter = Disk$num $($d.FriendlyName) SN $($d.SerialNumber), $Minutes min, porciya $($Writers * $FileGB) GB v nachale kazhdoy fazy nagruzki, byudzhet $WriteCapGB GB, svobodno $freeGB GB"
$ErrorActionPreference = 'SilentlyContinue'
$set = @(Get-ChildItem "${Letter}:\" -Recurse -File -Force | Where-Object { $_.Length -gt 64MB -and $_.FullName -notlike '*System Volume Information*' -and $_.FullName -notlike "$dir*" })
if ($set.Count -eq 0) { Say 'STOP: net faylov > 64 MB dlya fonovogo chteniya'; $sw.Close(); return }
Say ("fonovoe chtenie: fajlov {0}, {1:N0} GB" -f $set.Count, (($set | Measure-Object Length -Sum).Sum / 1GB))
$pd = Get-PhysicalDisk | Where-Object DeviceId -eq "$num"
$t0 = Get-Date; $evFrom = $t0; $end = $t0.AddMinutes($Minutes); $drop = $false; $peakT = 0; $tick = 0; $requested = 0
[SzWriteLoad]::Start([string[]]@($set | ForEach-Object FullName), [long[]]@($set | ForEach-Object Length), 2, 6, $dir, $Writers, $FileGB)
function Burst { if (($script:requested + $Writers) * $FileGB -le $WriteCapGB) { [SzWriteLoad]::RequestWrite($Writers); $script:requested += $Writers } }
Burst
$phaseEnd = (Get-Date).AddSeconds($LoadSec); $prevR = 0L; $prevW = 0L; $prevV = 0L; $prevT = Get-Date
while ((Get-Date) -lt $end -and -not $drop) {
  Start-Sleep -Seconds 5; $tick++
  $m = $null; while ([SzWriteLoad]::Msgs.TryDequeue([ref]$m)) { Say $m }
  $from = $evFrom; $evFrom = Get-Date
  $ev = @(Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Storage-Storport/Operational'; Id=500,516,550,551; StartTime=$from} -MaxEvents 20) +
        @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='disk','stornvme','Microsoft-Windows-Ntfs','Microsoft-Windows-WHEA-Logger'; Level=1,2,3; StartTime=$from} -MaxEvents 20)
  foreach ($e in $ev | Where-Object { $_ }) { Say (">>> {0}/{1} {2:HH:mm:ss} {3}" -f $e.ProviderName, $e.Id, $e.TimeCreated, (($e.Message -replace '\s+',' ') -replace '^(.{160}).*','$1')) }
  $live = @(Get-Disk); $here = @($live | Where-Object { $_.SerialNumber -and $_.SerialNumber.Trim() -eq $Serial }).Count
  if ($live.Count -gt 0 -and $here -eq 0) { Say "!!! DISK $Serial PROPAL iz Get-Disk"; $drop = $true }
  if (@($ev | Where-Object { $_ -and $_.Id -in 500,516,550,551,129,11 }).Count -gt 0 -or [SzWriteLoad]::Errors -gt 0) { $drop = $true }
  if ($tick % 6 -eq 0 -or $drop) {
    $now = Get-Date; $s = ($now - $prevT).TotalSeconds
    $r = [SzWriteLoad]::ReadBytes; $w = [SzWriteLoad]::WriteBytes; $v = [SzWriteLoad]::VerifyBytes
    $t = if (-not $drop) { ($pd | Get-StorageReliabilityCounter).Temperature }; if ($t -gt $peakT) { $peakT = $t }
    Say ("{0} zapis {1:N0} | sverka {2:N0} | chtenie {3:N0} MB/s | zapisano {4:N0} GB, svereno {5:N0} GB | T {6} C | max IO {7} ms | oshibok {8}, nesovpadeniy {9}" -f $(if ([SzWriteLoad]::Pause) {'prostoy '} else {'nagruzka'}), (($w-$prevW)/1MB/$s), (($v-$prevV)/1MB/$s), (($r-$prevR)/1MB/$s), ($w/1GB), ($v/1GB), $t, [SzWriteLoad]::MaxMs, [SzWriteLoad]::Errors, [SzWriteLoad]::Mismatch)
    $prevR = $r; $prevW = $w; $prevV = $v; $prevT = $now
  }
  if ((Get-Date) -ge $phaseEnd) {
    [SzWriteLoad]::Pause = -not [SzWriteLoad]::Pause
    if (-not [SzWriteLoad]::Pause) { Burst }
    $phaseEnd = (Get-Date).AddSeconds($(if ([SzWriteLoad]::Pause) { $IdleSec } else { $LoadSec }))
  }
}
[SzWriteLoad]::Stop = $true; Start-Sleep -Seconds 5
$m = $null; while ([SzWriteLoad]::Msgs.TryDequeue([ref]$m)) { Say $m }
Remove-Item $dir -Recurse -Force
Say ("{0}: {1:N1} min, zapisano {2:N0} GB, svereno {3:N0} GB, prochitano {4:N0} GB, oshibok {5}, nesovpadeniy {6}, pik {7} C, max IO {8} ms, sboev skripta {9}, ostalos v {10}: {11}" -f $(if ($drop) { 'OTVAL/OSHIBKA - ostanovleno' } else { 'FINISH bez otvala' }), ((Get-Date) - $t0).TotalMinutes, ([SzWriteLoad]::WriteBytes/1GB), ([SzWriteLoad]::VerifyBytes/1GB), ([SzWriteLoad]::ReadBytes/1GB), [SzWriteLoad]::Errors, [SzWriteLoad]::Mismatch, $peakT, [SzWriteLoad]::MaxMs, [SzWriteLoad]::Bugs, $dir, $(if (Test-Path $dir) { 'NE udalena' } else { 'udalena' }))
$sw.Close()
