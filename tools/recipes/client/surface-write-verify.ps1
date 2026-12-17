# Повний запис + читання зі звіркою всієї поверхні диска (РУЙНІВНО: стирає ВСЕ на диску).
# Звідки: СЗ 170515 — NVMe (MSI M450) дає тисячі "disk 7 bad block" при читанні MFT, а SMART MediaErrors = 0
# і записано за життя менше, ніж зайнято на NTFS. Треба відрізнити "ніколи не записані блоки / битий образ"
# від справжнього дефекту SSD: пишемо всю поверхню шаблоном зі штампом зміщення і читаємо назад.
# Штамп зміщення в кожному 4К ловить і помилки читання, і підміну адрес (FTL віддає чужий блок).
#
# Параметри:  -UniqueId  (обов'язково) UniqueId диска з Get-Disk, напр. eui.6479A7B0AAC004AD — захист від
#             промаху номером диска; -Log  файл прогресу (за замовч. C:\ProgramData\szdiag\surface-<id>.log)
# Запуск:     szcli exec <СЗ> -f surface-write-verify.ps1 --param UniqueId=eui.XXXX --detach
# Прогрес:    Get-Content <Log> -Tail 5
# Параметри — звичайні присвоєння, не блок параметрів PowerShell: szcli --param підміняє саме присвоєння
# змінної на початку скрипта (перший запуск на 170515 упав "missing mandatory parameters: UniqueId").
# Слово "param" з дужкою не писати навіть у коментарі — szcli вставляє туди свій блок (бэклог).
$UniqueId = ''
$Log = ''
# Продовження запису після обриву (СЗ 170515: світло зникало двічі на 26 % і 44 %). Шаблон детермінований
# (seed + штамп зміщення), тож уже записану частину переписувати не треба: запис стартує з StartPct,
# читання зі звіркою — завжди по всій поверхні. Брати з запасом 2–4 % нижче останньої відмітки логу:
# хвіст перед вимкненням міг не дописатись (кеш диска), і тоді звірка покаже там хибні розбіжності.
$StartPct = 0
$ErrorActionPreference = 'Stop'
if (-not $UniqueId) { throw 'Не задано UniqueId (--param UniqueId=eui.XXXX)' }
$d = Get-Disk | Where-Object { $_.UniqueId -eq $UniqueId }
if (@($d).Count -ne 1) { throw "Диск з UniqueId $UniqueId не знайдено однозначно" }
if ($d.IsBoot -or $d.IsSystem) { throw "Диск $($d.Number) — завантажувальний/системний для поточної ОС, відмова" }
if (-not $Log) { $Log = "C:\ProgramData\szdiag\surface-$($UniqueId -replace '[^\w]','_').log" }
"$(Get-Date -f s) START disk=$($d.Number) '$($d.FriendlyName)' size=$($d.Size) uid=$UniqueId startPct=$StartPct" | Out-File $Log -Encoding utf8

if ($d.IsReadOnly) { Set-Disk -Number $d.Number -IsReadOnly $false }
if ([int]$StartPct -gt 0 -and $d.PartitionStyle -ne 'RAW') { throw "StartPct=$StartPct, але на диску є розмітка ($($d.PartitionStyle)) — продовжувати нема чого, запускай з нуля" }
if ($d.PartitionStyle -ne 'RAW') { Clear-Disk -Number $d.Number -RemoveData -RemoveOEM -Confirm:$false }
"$(Get-Date -f s) cleared" | Out-File $Log -Append -Encoding utf8

Add-Type -TypeDefinition @'
using System; using System.IO; using System.Diagnostics; using Microsoft.Win32.SafeHandles; using System.Runtime.InteropServices;
public static class SzSurf {
  [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  static extern SafeFileHandle CreateFile(string n, uint a, uint s, IntPtr sa, uint c, uint f, IntPtr t);
  const int CH = 16 << 20; const int SUB = 1 << 20;
  static byte[] Basis() { var b = new byte[CH]; new Random(170515).NextBytes(b); return b; }
  static void Fill(byte[] dst, byte[] basis, long off, int len) {
    Buffer.BlockCopy(basis, 0, dst, 0, len);
    for (int i = 0; i < len; i += 4096) { long v = off + i; for (int k = 0; k < 8; k++) dst[i + k] = (byte)(v >> (8 * k)); }
  }
  static void L(string log, string m) { File.AppendAllText(log, DateTime.Now.ToString("s") + " " + m + Environment.NewLine); }
  static FileStream Open(int disk, bool write) {
    // FILE_FLAG_WRITE_THROUGH 0x80000000; GENERIC_READ|WRITE; share RW; OPEN_EXISTING
    var h = CreateFile(@"\\.\PhysicalDrive" + disk, write ? 0xC0000000 : 0x80000000, 3, IntPtr.Zero, 3, write ? 0x80000000u : 0u, IntPtr.Zero);
    if (h.IsInvalid) throw new IOException("CreateFile PhysicalDrive" + disk + " err " + Marshal.GetLastWin32Error());
    return new FileStream(h, write ? FileAccess.ReadWrite : FileAccess.Read, 4096); // буфер 0 — "Positive number required"; блоки по 1 МБ йдуть повз буфер
  }
  public static void Run(int disk, long size, string log, long startOff) {
    var basis = Basis(); var buf = new byte[CH]; var exp = new byte[CH];
    foreach (bool write in new[] { true, false }) {
      string pass = write ? "WRITE" : "READ"; long bad = 0, mism = 0; int lastPct = -1; var sw = Stopwatch.StartNew();
      using (var fs = Open(disk, write)) {
        for (long off = write ? startOff : 0; off < size; off += CH) {
          int len = (int)Math.Min(CH, size - off);
          Fill(exp, basis, off, len);
          for (int s = 0; s < len; s += SUB) {        // по 1 МБ, щоб локалізувати збій
            int sl = Math.Min(SUB, len - s); long at = off + s;
            try {
              fs.Position = at;
              if (write) fs.Write(exp, s, sl);
              else {
                int got = 0; while (got < sl) { int r = fs.Read(buf, s + got, sl - got); if (r <= 0) throw new IOException("short read"); got += r; }
                for (int i = 0; i < sl; i++) if (buf[s + i] != exp[s + i]) { mism++; if (mism <= 50) L(log, "MISMATCH @" + (at + i) + " (LBA " + ((at + i) / 512) + ")"); break; }
              }
            } catch (IOException e) { bad++; if (bad <= 200) L(log, pass + " ERR @" + at + " (LBA " + (at / 512) + ") 1MB: " + e.Message); }
          }
          if (write && off % (1L << 30) == 0) fs.Flush();
          int pct = (int)(100 * (off + len) / size);
          if (pct != lastPct && pct % 2 == 0) { lastPct = pct; L(log, string.Format("{0} {1}% {2:F0} MB/s errMB={3} mismMB={4}", pass, pct, (off + len) / 1048576.0 / sw.Elapsed.TotalSeconds, bad, mism)); }
        }
        if (write) fs.Flush();
      }
      L(log, string.Format("{0} DONE {1:F1} min errMB={2} mismMB={3}", pass, sw.Elapsed.TotalMinutes, bad, mism));
    }
  }
}
'@
try { $startOff = [long]([math]::Floor([long]$d.Size * [int]$StartPct / 100 / 16MB)) * 16MB   # кратно блоку 16 МБ
  [SzSurf]::Run($d.Number, [long]$d.Size, $Log, $startOff) } catch { "$(Get-Date -f s) FATAL $($_.Exception.Message)" | Out-File $Log -Append -Encoding utf8; throw }
"$(Get-Date -f s) END" | Out-File $Log -Append -Encoding utf8
Get-Content $Log -Tail 6
