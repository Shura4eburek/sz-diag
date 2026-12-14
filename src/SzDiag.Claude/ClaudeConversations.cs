namespace SzDiag.Claude;

/// <summary>Файлы разговоров Claude Code в каталоге профиля: `projects\&lt;каталог&gt;\&lt;session_id&gt;.jsonl`
/// (+ папка `&lt;session_id&gt;\` с выводом субагентов и инструментов). --resume ищет разговор только в
/// своём профиле, поэтому для смены аккаунта посреди разговора его нужно скопировать.</summary>
public static class ClaudeConversations
{
    /// <summary>Скопировать разговор из профиля в профиль под тем же каталогом проекта. Исходник
    /// остаётся: вернуться на прежний аккаунт можно тем же переносом. Копия в целевом профиле
    /// перезаписывается — после A→B→A свежий разговор лежит в B. null — успех, иначе причина.</summary>
    public static string? Copy(string fromConfigDir, string toConfigDir, string sessionId)
    {
        if (string.Equals(Path.GetFullPath(fromConfigDir), Path.GetFullPath(toConfigDir), StringComparison.OrdinalIgnoreCase))
            return null;
        var projects = Path.Combine(fromConfigDir, "projects");
        try
        {
            var file = Directory.Exists(projects)
                ? Directory.EnumerateDirectories(projects)
                    .Select(d => Path.Combine(d, sessionId + ".jsonl"))
                    .Where(File.Exists)
                    .OrderByDescending(File.GetLastWriteTimeUtc)
                    .FirstOrDefault()
                : null;
            if (file is null) return $"файл разговора {sessionId} не найден в {projects}";

            var project = Path.GetFileName(Path.GetDirectoryName(file)!);
            var target = Path.Combine(toConfigDir, "projects", project);
            Directory.CreateDirectory(target);
            File.Copy(file, Path.Combine(target, sessionId + ".jsonl"), overwrite: true);

            var extra = Path.Combine(Path.GetDirectoryName(file)!, sessionId);
            if (Directory.Exists(extra)) CopyDir(extra, Path.Combine(target, sessionId));
            return null;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            return $"разговор не скопирован: {ex.Message}";
        }
    }

    private static void CopyDir(string from, string to)
    {
        Directory.CreateDirectory(to);
        foreach (var f in Directory.EnumerateFiles(from))
            File.Copy(f, Path.Combine(to, Path.GetFileName(f)), overwrite: true);
        foreach (var d in Directory.EnumerateDirectories(from))
            CopyDir(d, Path.Combine(to, Path.GetFileName(d)));
    }
}
