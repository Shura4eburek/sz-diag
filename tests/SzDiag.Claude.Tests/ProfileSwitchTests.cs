using System.Text.Json;
using SzDiag.Claude;

namespace SzDiag.Claude.Tests;

public class ProfileSwitchTests : IDisposable
{
    private const string SpikeSession = "8c8e3bf5-ea25-4879-a3dc-566095eba936";
    private readonly SessionHarness _h = new();

    public void Dispose() => _h.Dispose();

    private static string Init => Fixture.Line("simple-turn.jsonl", e => e is SystemInit);
    private static string Text => Fixture.Line("simple-turn.jsonl", e => e is AssistantText);
    private static string Result => Fixture.Line("simple-turn.jsonl", e => e is TurnResult);

    private static string UserText(string line)
        => JsonDocument.Parse(line).RootElement.GetProperty("message").GetProperty("content").GetString()!;

    /// <summary>Сессия на claude с одним завершённым ходом и известным session_id.</summary>
    private async Task<ClaudeSession> Talked()
    {
        var s = _h.Manager.Create("161432", "claude");
        await s.SendAsync("проверь диски");
        _h.Last.Emit(Init);
        _h.Last.Emit(Text);
        _h.Last.Emit(Result);
        return s;
    }

    [Fact]
    public async Task Continue_MovesConversation_ResumesOnNewProfile()
    {
        var s = await Talked();

        Assert.True(await s.SwitchProfileAsync("claude2", ProfileSwitchMode.Continue));

        var (rec, to) = Assert.Single(_h.Moves);
        Assert.Equal(("claude", "claude2"), (rec.Profile, to));
        Assert.True(_h.Processes[0].Stopped);
        Assert.Equal("claude2", s.Profile);
        Assert.Equal(SpikeSession, s.SessionId);

        await s.SendAsync("дальше");
        Assert.Equal(SpikeSession, _h.Last.Launch!.ResumeSessionId);
        Assert.Equal("claude2", _h.Launched[^1].Profile);
        Assert.Equal("дальше", UserText(Assert.Single(_h.Last.Written)));
    }

    [Fact]
    public async Task Continue_MoveFails_ProfileKept()
    {
        var s = await Talked();
        _h.MoveError = "файл разговора не найден";

        Assert.False(await s.SwitchProfileAsync("claude2", ProfileSwitchMode.Continue));

        Assert.Equal("claude", s.Profile);
        Assert.Contains(s.History.OfType<DeskNote>(), n => n.Text.Contains("файл разговора не найден"));
    }

    [Fact]
    public async Task Summary_NewConversation_CarryoverPrependedOnce()
    {
        var s = await Talked();
        var said = s.History.OfType<AssistantText>().Single().Text.Trim();

        Assert.True(await s.SwitchProfileAsync("claude2", ProfileSwitchMode.Summary));

        Assert.Empty(_h.Moves);
        Assert.Null(s.SessionId);
        Assert.Equal("claude2", s.Profile);

        await s.SendAsync("дальше");
        Assert.Null(_h.Last.Launch!.ResumeSessionId);
        var first = UserText(Assert.Single(_h.Last.Written));
        Assert.Contains("Оператор: проверь диски", first);
        Assert.Contains("Claude: " + said, first);
        Assert.EndsWith("дальше", first);
        // В ленте — только то, что написал оператор.
        Assert.Equal("дальше", s.History.OfType<DeskUserMessage>().Last().Text);
        Assert.Null(_h.Index.Get("161432")!.Carryover);

        _h.Last.Emit(Result);
        await s.SendAsync("ещё");
        for (var i = 0; i < 100 && _h.Last.Written.Count < 2; i++) await Task.Delay(20);
        Assert.Equal("ещё", UserText(_h.Last.Written[1]));
    }

    [Fact]
    public async Task Summary_SurvivesDeskRestart()
    {
        var s = await Talked();
        await s.SwitchProfileAsync("claude2", ProfileSwitchMode.Summary);

        var again = _h.New().Get("161432")!;
        await again.SendAsync("после перезапуска");
        Assert.Contains("Оператор: проверь диски", UserText(Assert.Single(_h.Last.Written)));
    }

    [Fact]
    public async Task Summary_KeepsLatestWithinLimit()
    {
        var s = _h.Manager.Create("161432", "claude");
        for (var i = 0; i < 30; i++)
        {
            await s.SendAsync($"реплика {i:D2} " + new string('x', 2000));
            if (i == 0) _h.Last.Emit(Init);
            _h.Last.Emit(Result);
        }

        await s.SwitchProfileAsync("claude2", ProfileSwitchMode.Summary);

        var carry = _h.Index.Get("161432")!.Carryover!;
        Assert.InRange(carry.Length, 1, ClaudeSession.CarryoverLimit + 1000);
        Assert.Contains("реплика 29", carry);
        Assert.DoesNotContain("реплика 00", carry);
    }

    [Fact]
    public async Task WhileWorking_Refused()
    {
        var s = _h.Manager.Create("161432", "claude");
        await s.SendAsync("долгое");

        Assert.False(await s.SwitchProfileAsync("claude2", ProfileSwitchMode.Continue));
        Assert.Equal("claude", s.Profile);
        Assert.False(_h.Last.Stopped);
    }

    [Fact]
    public async Task BeforeFirstMessage_JustChangesProfile()
    {
        var s = _h.Manager.Create("161432", "claude");

        Assert.True(await s.SwitchProfileAsync("claude2", ProfileSwitchMode.Continue));
        Assert.Empty(_h.Moves);
        Assert.Equal("claude2", s.Profile);
    }
}

public class ClaudeConversationsTests : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), "szconv-" + Guid.NewGuid().ToString("N"));

    public void Dispose()
    {
        try { Directory.Delete(_dir, true); } catch (IOException) { }
    }

    [Fact]
    public void Copy_PutsConversationUnderSameProject()
    {
        var from = Path.Combine(_dir, ".claude");
        var to = Path.Combine(_dir, ".claude2");
        var project = Path.Combine(from, "projects", "C--szdiag-sessions");
        Directory.CreateDirectory(Path.Combine(project, "abc", "subagents"));
        File.WriteAllText(Path.Combine(project, "abc.jsonl"), "{}\n");
        File.WriteAllText(Path.Combine(project, "abc", "subagents", "a.jsonl"), "{}\n");

        Assert.Null(ClaudeConversations.Copy(from, to, "abc"));

        Assert.True(File.Exists(Path.Combine(to, "projects", "C--szdiag-sessions", "abc.jsonl")));
        Assert.True(File.Exists(Path.Combine(to, "projects", "C--szdiag-sessions", "abc", "subagents", "a.jsonl")));
        Assert.True(File.Exists(Path.Combine(project, "abc.jsonl")));
    }

    [Fact]
    public void Copy_Missing_ReturnsReason()
    {
        Assert.Contains("не найден", ClaudeConversations.Copy(Path.Combine(_dir, "a"), Path.Combine(_dir, "b"), "nope"));
    }
}
