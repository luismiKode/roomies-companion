// SPDX-License-Identifier: GPL-3.0-or-later
// What the Kode is told. Each message is one whole Bluetooth write and starts with 0x01. Also: which character each chat gets, and what is left of the plan.
using System.Diagnostics;
using System.Globalization;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Roomies;

internal static class Messages
{
    public const int Seen = 10;      // the ones that fit in the house
    private static readonly JsonSerializerOptions Plain = new() { Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping };
    private static byte[] Pack(object o) => [1, .. JsonSerializer.SerializeToUtf8Bytes(o, Plain)];

    /// <summary>If there are more than fit: first the ones that need you, then the ones working, then the ones that have just stopped. In the same order.</summary>
    public static List<(int C, Chat Chat)> Fit(List<(int C, Chat Chat)> q)
    {
        if (q.Count <= Seen) return q;
        static double Weight(Chat c) => (c.Status == Status.Asks ? 0 : c.Status == Status.Working ? 1e6 : 2e6) + c.Idle;
        var yes = q.OrderBy(x => Weight(x.Chat)).Take(Seen).Select(x => x.C).ToHashSet();
        return [.. q.Where(x => yes.Contains(x.C))];
    }

    public static byte[] Who(List<(int C, Chat Chat)> q, List<(string From, string To)> talks, int tokens)
    {
        var of = q.ToDictionary(x => x.Chat.Id, x => x.C);
        return Pack(new
        {
            a = q.Select(x => new[] { x.C, (int)x.Chat.Status, Math.Min(3, x.Chat.Helpers), (int)x.Chat.Doing }),
            h = talks.Where(t => of.ContainsKey(t.From) && of.ContainsKey(t.To)).Take(3).Select(t => new[] { of[t.From], of[t.To] }),
            t = tokens,
        });
    }

    /// <summary>What shows when you touch the tokens: what's left of the plan and which models used today's.</summary>
    public static byte[] Breakdown(Usage? p, Dictionary<string, int> models)
    {
        long total = Math.Max(1, models.Values.Sum(x => (long)x)); var f = new List<object[]>();
        if (p?.Session is { } s) f.Add(["5 h", s, $"{s}%"]);
        foreach (var (k, n) in models.Where(m => m.Value > 0).OrderByDescending(m => m.Value).ThenBy(m => m.Key, StringComparer.Ordinal).Take(3)) f.Add([k, Math.Max(1, n * 100L / total), Short(n)]);
        var r = p?.Resets ?? "";
        return Pack(new { f, r = r.Length > 30 ? r[..30] : r, u = p?.Week ?? -1 });
    }
    public static string Short(int n) => n < 1000 ? $"{n}" : n < 999_500 ? $"{(n + 500) / 1000}K" : n >= 99_950_000 ? $"{(n + 500_000) / 1_000_000}M" : (n / 1e6).ToString("0.0", CultureInfo.InvariantCulture) + "M";

    /// <summary>The title ("w") or what it's on ("i"), cut to what fits in one write.</summary>
    public static byte[] Text(int c, string which, string t, int letters, int room)
    {
        var e = StringInfo.ParseCombiningCharacters(t); int n = Math.Min(letters, e.Length);
        for (; ; n--)
        {
            var d = Pack(new Dictionary<string, object> { ["c"] = c, [which] = n < e.Length ? t[..e[n]] : t });
            if (d.Length <= room || n == 0) return d;
        }
    }
}

/// <summary>Which character each chat gets. Once given it doesn't change; when they run out, the one of the chat that has been away the longest is reused.</summary>
internal sealed class Cast
{
    public const int Characters = 32;
    private sealed record Card(int C, double Seen);
    private readonly string file; private readonly Dictionary<string, Card> of = []; private readonly List<string> order = [];

    public Cast(string file)
    {
        this.file = file;
        try { of = (JsonSerializer.Deserialize<Dictionary<string, Card>>(File.ReadAllText(file)) ?? []).Where(x => x.Value.C is >= 0 and < Characters).ToDictionary(); }
        catch (Exception x) when (x is IOException or UnauthorizedAccessException or JsonException) { }
    }

    public List<(int C, Chat Chat)> Give(List<Chat> chats, DateTimeOffset now)
    {
        double t = now.ToUnixTimeSeconds(); var live = chats.ToDictionary(c => c.Id); var changed = false;
        order.RemoveAll(id => !live.ContainsKey(id));
        foreach (var c in chats) if (!order.Contains(c.Id)) order.Add(c.Id);
        foreach (var id in order)
        {
            if (!of.TryGetValue(id, out var card))
            {
                var c = Free(id);
                if (c < 0 && of.Where(x => !live.ContainsKey(x.Key)).OrderBy(x => x.Value.Seen).Select(x => x.Key).FirstOrDefault() is { } old) { c = of[old].C; of.Remove(old); }
                if (c >= 0) { of[id] = new(c, t); changed = true; }
            }
            else if (t - card.Seen > 60) { of[id] = card with { Seen = t }; changed = true; }
        }
        if (changed) Save();
        return [.. order.Where(of.ContainsKey).Select(id => (of[id].C, live[id]))];
    }

    private int Free(string id)
    {
        uint h = 2166136261; foreach (var b in Encoding.UTF8.GetBytes(id)) h = (h ^ b) * 16777619;
        var used = of.Values.Select(x => x.C).ToHashSet();
        return Enumerable.Range(0, Characters).Select(i => (int)((h + (uint)i) % Characters)).Where(c => !used.Contains(c)).DefaultIfEmpty(-1).First();
    }

    private void Save()
    {
        try { Directory.CreateDirectory(Path.GetDirectoryName(file)!); File.WriteAllText(file + ".new", JsonSerializer.Serialize(of)); File.Move(file + ".new", file, true); }
        catch (Exception x) when (x is IOException or UnauthorizedAccessException) { }
    }
}

/// <summary>How much of the plan is left, in %. Claude Code itself is asked (`claude -p /usage`); no key is touched here.</summary>
internal sealed partial record Usage(int? Week, int? Session, string Resets)
{
    public static Usage? Read(string t)
    {
        int? week = null, session = null; var resets = "";
        foreach (var l in t.Split('\n'))
        {
            if (UsedLine().Match(l) is not { Success: true } m) continue;
            var left = Math.Max(0, 100 - int.Parse(m.Groups[2].Value, CultureInfo.InvariantCulture));
            if (m.Groups[1].Value == "session") session = left;
            else { week = left; resets = ResetLine().Match(l) is { Success: true } r ? "Resets " + r.Groups[1].Value.Trim() : ""; }
        }
        return week == null && session == null ? null : new(week, session, resets);
    }

    /// <summary>Takes a few seconds. Null if there's no `claude` or it doesn't answer.</summary>
    public static async Task<Usage?> Ask(string user)
    {
        var dirs = new[] { Path.Combine(user, ".local", "bin") }.Concat((Environment.GetEnvironmentVariable("PATH") ?? "").Split(';', StringSplitOptions.RemoveEmptyEntries));
        var exe = dirs.Where(Path.IsPathFullyQualified).Select(d => Path.Combine(d, "claude.exe")).FirstOrDefault(File.Exists);
        if (exe == null) return null;
        var i = new ProcessStartInfo(exe) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true, RedirectStandardInput = true, StandardOutputEncoding = Encoding.UTF8, WorkingDirectory = Path.GetTempPath() };
        foreach (var a in new[] { "-p", "/usage", "--output-format", "json", "--no-session-persistence", "--strict-mcp-config", "--setting-sources", "" }) i.ArgumentList.Add(a);
        try
        {
            using var p = Process.Start(i); if (p == null) return null;
            using var late = new CancellationTokenSource(TimeSpan.FromSeconds(45));
            try
            {
                p.StandardInput.Close(); _ = p.StandardError.ReadToEndAsync(late.Token);
                using var d = JsonDocument.Parse(await p.StandardOutput.ReadToEndAsync(late.Token));
                return d.RootElement.TryGetProperty("result", out var r) && r.GetString() is { } t ? Read(t) : null;
            }
            finally { if (!p.HasExited) p.Kill(true); }
        }
        catch (Exception x) when (x is JsonException or OperationCanceledException or IOException or InvalidOperationException or System.ComponentModel.Win32Exception) { return null; }
    }

    [GeneratedRegex(@"^Current (session|week \(all models\)): (\d+)% used")] private static partial Regex UsedLine();
    [GeneratedRegex(@"resets ([^(]+)")] private static partial Regex ResetLine();
}
