# Syroe chtenie \\.\PhysicalDriveN mimo FS, kesha i Defender - po ocheredi na vseh NVMe, po 20 s (READ ONLY).
# Grablya (SZ 170956): posle obestochivaniya D chitaet rovno ~1.9 GB/s (do etogo 6.28 GB/s tem zhe testom), pri etom
# DEVPKEY_PciDevice_CurrentLinkWidth pokazyvaet x4 Gen4. Nuzhno otdelit "disk/link" ot "FS/Defender/CPU":
# syroe chtenie + sravnenie s sosednim diskom + svezhiy link + MsMpEng.
$Sec = 20
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Threading;
public static class SzRaw {
  [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)] static extern IntPtr CreateFileW(string n, uint a, uint s, IntPtr sec, uint d, uint f, IntPtr t);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool ReadFile(IntPtr h, IntPtr b, uint n, out uint r, IntPtr ov);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool SetFilePointerEx(IntPtr h, long d, IntPtr np, uint m);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32.dll")] static extern IntPtr VirtualAlloc(IntPtr a, UIntPtr s, uint t, uint p);
  public static long Bytes; public static int Err;
  public static double Run(int disk, long sizeBytes, int threads, int bs, int sec, bool rnd) {
    Bytes = 0; Err = 0; DateTime end = DateTime.UtcNow.AddSeconds(sec); Thread[] ts = new Thread[threads];
    for (int i = 0; i < threads; i++) { int seed = i * 977 + 1; ts[i] = new Thread(delegate() {
      IntPtr h = CreateFileW(@"\\.\PhysicalDrive" + disk, 0x80000000, 3, IntPtr.Zero, 3, 0x20000000, IntPtr.Zero);
      if (h == new IntPtr(-1)) { Interlocked.Increment(ref Err); return; }
      IntPtr buf = VirtualAlloc(IntPtr.Zero, (UIntPtr)(uint)bs, 0x3000, 4); Random r = new Random(seed);
      long blocks = sizeBytes / bs; long pos = (long)(r.NextDouble() * (blocks - 100000));
      while (DateTime.UtcNow < end) {
        long b = rnd ? (long)(r.NextDouble() * blocks) : pos++; if (b >= blocks) pos = 0;
        uint got; if (!SetFilePointerEx(h, b * bs, IntPtr.Zero, 0) || !ReadFile(h, buf, (uint)bs, out got, IntPtr.Zero)) { Interlocked.Increment(ref Err); continue; }
        Interlocked.Add(ref Bytes, got); }
      CloseHandle(h); }); ts[i].Start(); }
    foreach (Thread t in ts) t.Join();
    return Bytes / 1048576.0 / sec;
  }
}
'@
'=== link seychas (Get-PnpDeviceProperty, svezhiy zapros) ==='
Get-PnpDevice -PresentOnly | Where-Object { $_.InstanceId -match '^PCI\\VEN_144D' } | ForEach-Object {
  $id = $_.InstanceId; $g = { param($k) (Get-PnpDeviceProperty -InstanceId $id -KeyName $k).Data }
  "{0}  Gen{1} x{2} (max Gen{3} x{4})  {5}" -f ($id -replace '.*\\',''), (& $g DEVPKEY_PciDevice_CurrentLinkSpeed), (& $g DEVPKEY_PciDevice_CurrentLinkWidth), (& $g DEVPKEY_PciDevice_MaxLinkSpeed), (& $g DEVPKEY_PciDevice_MaxLinkWidth), (& $g DEVPKEY_Device_LocationInfo) }
'=== syroe chtenie ==='
foreach ($d in Get-Disk | Where-Object BusType -eq 'NVMe' | Sort-Object Number) {
  $m0 = (Get-Process MsMpEng -ErrorAction SilentlyContinue).CPU
  $seq = [SzRaw]::Run($d.Number, $d.Size, 8, 1MB, $Sec, $false); $e1 = [SzRaw]::Err
  $rnd = [SzRaw]::Run($d.Number, $d.Size, 16, 64KB, 10, $true); $e2 = [SzRaw]::Err
  $m1 = (Get-Process MsMpEng -ErrorAction SilentlyContinue).CPU
  "Disk{0} SN {1}: posledovatelno 8x1MB {2:N0} MB/s | sluchayno 16x64KB {3:N0} MB/s | oshibok {4}/{5} | MsMpEng CPU +{6:N1} s" -f $d.Number, $d.SerialNumber.Trim(), $seq, $rnd, $e1, $e2, ($m1 - $m0)
}
'=== NVMe temperature / power ==='
Get-PhysicalDisk | Where-Object BusType -eq 'NVMe' | ForEach-Object { "Disk$($_.DeviceId) T=$(($_ | Get-StorageReliabilityCounter).Temperature) C" }
powercfg /q SCHEME_CURRENT SUB_PCIEXPRESS ASPM | Select-String 'Current AC'
powercfg /q SCHEME_CURRENT 0012ee47-9041-4b5d-9b77-535fba8b1442 d639518a-e56d-4345-8af2-b9f32fb26109 | Select-String 'Current AC'
"BIOS: $((Get-CimInstance Win32_BIOS).SMBIOSBIOSVersion); boot: $((Get-CimInstance Win32_OperatingSystem).LastBootUpTime)"
