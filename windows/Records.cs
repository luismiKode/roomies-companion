// SPDX-License-Identifier: GPL-3.0-or-later
// Reads the records Claude Code keeps on this PC: who is working, on what, and how many tokens have been written today. It only reads.
// The same rules as Sources/Registro.swift.
using System.Globalization;
using System.Text;
using System.Text.Json;

namespace Roomies;

/// <summary>The numbers are the ones the Kode understands.</summary>
internal enum Status { Working = 1, Done = 2, Asks = 3, Nap = 4 }
internal enum Doing { Thinks = 0, Writes, Hammer, Web, Reads, Paints, Mail }

internal sealed record Chat(string Id, string Title)
{
    public Status Status = Status.Working; public int Helpers; public Doing Doing; public double Idle; public string Info = "";
}

internal sealed class Records
{
    private sealed class Log
    {
        public long Read; public byte[] Rest = [];
        public DateTimeOffset Last = DateTimeOffset.MinValue, Tool = DateTimeOffset.MinValue;
        public bool Working, Asked, Running;
        public string Folder = "", Question = "", Said = "";
        public Doing Doing; public Say Order = Say.Nothing, Stop = Say.Nothing; public Lang? Lang;
        public List<(string What, string How)> Plan = [];
    }
    private sealed record Session(string Cli, string Local, string Title, bool Archived)
    {
        public bool Blocked; public string Detail = "", Needs = ""; public List<(string To, double At)> Sent = [];
    }

    private const double Quiet = 600, QuietHelper = 120, Sleeps = 600, Leaves = 1800, BetweenTools = 20, Talk = 45;
    private readonly string projects; private readonly string[] sessionFolders; private readonly Lang home;
    private Dictionary<string, Log> logs = [];
    private Dictionary<string, (DateTime, Session)> sessions = [];
    private Dictionary<string, Session> byCli = [];
    private Dictionary<string, int> tokensOf = [];      // by message id: every piece of an answer repeats the whole count
    private List<string> recent = [];
    private DateTimeOffset day = DateTimeOffset.MinValue, lastSearch = DateTimeOffset.MinValue, lastSessions = DateTimeOffset.MinValue;
    private byte[][] marks = [];

    public int TokensToday { get; private set; }
    public Dictionary<string, int> Models { get; private set; } = [];
    public List<(string From, string To)> Talks { get; private set; } = [];

    public Records(string user, string[] sessionFolders, Lang? lang = null) { projects = Path.Combine(user, ".claude", "projects"); this.sessionFolders = sessionFolders; home = lang ?? Language.OfPc; }

    /// <summary>Where the Claude app keeps its list of chats: the plain installer, and the Store one, whose AppData is its own.</summary>
    public static string[] ClaudeFolders()
    {
        var r = new List<string> { Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Claude", "claude-code-sessions") };
        var p = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Packages");
        if (Directory.Exists(p)) r.AddRange(Directory.GetDirectories(p, "Claude_*").Select(d => Path.Combine(d, "LocalCache", "Roaming", "Claude", "claude-code-sessions")));
        return [.. r];
    }

    public List<Chat> Look(DateTimeOffset now)
    {
        var today = new DateTimeOffset(now.LocalDateTime.Date);
        if (today != day)
        {
            day = today; tokensOf = []; TokensToday = 0; Models = []; logs = []; lastSearch = DateTimeOffset.MinValue;
            marks = [.. new[] { today, today.AddDays(1) }.Select(d => Encoding.UTF8.GetBytes("\"timestamp\":\"" + d.UtcDateTime.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture)))];
        }
        if ((now - lastSearch).TotalSeconds >= 10) { lastSearch = now; recent = Recent(today.UtcDateTime); }
        if ((now - lastSessions).TotalSeconds >= 4) { lastSessions = now; ReadSessions(); }
        foreach (var f in recent) ReadLog(f);

        double Ago(DateTimeOffset t) => t == DateTimeOffset.MinValue ? double.MaxValue : (now - t).TotalSeconds;
        var helpers = new Dictionary<string, int>();
        foreach (var f in recent)
        {
            var p = f.Split(Path.DirectorySeparatorChar); var i = Array.LastIndexOf(p, "subagents");
            if (i > 0 && logs.TryGetValue(f, out var l) && l.Working && Ago(l.Last) < QuietHelper) helpers[p[i - 1]] = helpers.GetValueOrDefault(p[i - 1]) + 1;
        }
        var all = new Dictionary<string, Chat>();
        foreach (var path in recent.Where(f => !f.Split(Path.DirectorySeparatorChar).Contains("subagents")))
        {
            if (!logs.TryGetValue(path, out var f) || f.Last == DateTimeOffset.MinValue) continue;
            var id = Path.GetFileNameWithoutExtension(path); var s = byCli.GetValueOrDefault(id);
            double idle = Math.Max(0, Ago(f.Last)); int n = helpers.GetValueOrDefault(id);
            var c = new Chat(id, s is { Title.Length: > 0 } ? s.Title : f.Folder.TrimEnd('\\', '/').Split('\\', '/').Last())
            { Helpers = n, Idle = idle, Doing = f.Running || Ago(f.Tool) < BetweenTools ? f.Doing : Doing.Thinks };
            if (f.Asked && idle < Leaves) c.Status = Status.Asks;
            else if (n > 0 || (f.Working && !f.Asked && idle < Quiet)) c.Status = Status.Working;
            else if (idle >= Leaves || s?.Archived == true) continue;
            else if (s?.Blocked == true) c.Status = Status.Asks;
            else c.Status = idle < Sleeps ? Status.Done : Status.Nap;
            c.Info = Info(c, f, s, f.Lang ?? home);
            if (!all.TryGetValue(id, out var o) || c.Idle < o.Idle) all[id] = c;      // the same chat can be in two folders
        }
        var t = now.ToUnixTimeMilliseconds() / 1000.0;
        var cli = new Dictionary<string, string>(); foreach (var s in byCli.Values) cli.TryAdd(s.Local, s.Cli);
        Talks = [.. byCli.Values.SelectMany(s => s.Sent.Where(m => t - m.At < Talk && t >= m.At - 5 && cli.ContainsKey(m.To)).Select(m => (s.Cli, cli[m.To])))];
        return [.. all.Values.OrderBy(c => c.Id, StringComparer.Ordinal)];
    }

    /// <summary>One line of what it's on: what it's asking you, the step it's at or how it ended.</summary>
    private static string Info(Chat c, Log f, Session? s, Lang l)
    {
        static string First(params string?[] t) => t.FirstOrDefault(x => !string.IsNullOrEmpty(x)) ?? "";
        string Its(string? t) => Say.Own(t).In(l);
        int min = (int)(c.Idle / 60), n = c.Helpers;
        switch (c.Status)
        {
            case Status.Asks:
                var wait = new Say("Esperando tu respuesta", "Waiting for your answer").In(l);
                return f.Asked ? First(f.Question, wait) : First(Its(s?.Needs), f.Question, Its(s?.Detail), wait);
            case Status.Working:
                var step = Its(f.Plan.FirstOrDefault(p => p.How == "in_progress").What);
                return f.Working ? First(step, f.Order.In(l), Words[(int)c.Doing].In(l))
                    : First(f.Question, step, (n == 1 ? new Say("Esperando a su ayudante", "Waiting for 1 helper") : new Say($"Esperando a {n} ayudantes", $"Waiting for {n} helpers")).In(l));
            default:
                return First(f.Question, f.Stop.In(l), f.Working ? new Say($"Sin noticias desde hace {min} min", $"No news for {min} min").In(l) : Its(s?.Detail),
                    (min < 1 ? new Say("Acaba de terminar", "Just finished") : new Say($"Terminó hace {min} min", $"Finished {min} min ago")).In(l));
        }
    }
    private static readonly Say[] Words = [new("Pensando", "Thinking"), new("Escribiendo", "Writing"), new("Trabajando", "Working"), new("Mirando en internet", "Using the browser"), new("Leyendo", "Reading"), new("Dibujando", "Making visuals"), new("Con mensajes", "On messages")];

    private static readonly EnumerationOptions Deep = new() { RecurseSubdirectories = true, IgnoreInaccessible = true };

    private List<string> Recent(DateTime since)
    {
        if (!Directory.Exists(projects)) return [];
        // for a file that is still open, Windows can keep an old date in the folder: ask the file itself if it's one we already follow
        try { return [.. new DirectoryInfo(projects).EnumerateFiles("*.jsonl", Deep).Where(f => { if (logs.ContainsKey(f.FullName)) return true; f.Refresh(); return f.LastWriteTimeUtc >= since; }).Select(f => f.FullName)]; }
        catch (IOException) { return recent; }
    }

    private static FileStream Open(string f) => new(f, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 1 << 16);

    /// <summary>What the Claude app writes down about each chat: its title, whether it's archived, whether it needs you and whom it has written to.</summary>
    private void ReadSessions()
    {
        var now = new Dictionary<string, (DateTime, Session)>();
        foreach (var folder in sessionFolders.Where(Directory.Exists))
        {
            List<FileInfo> files;
            try { files = [.. new DirectoryInfo(folder).EnumerateFiles("local_*.json", Deep)]; } catch (IOException) { continue; }
            foreach (var f in files)
            {
                if (sessions.TryGetValue(f.FullName, out var was) && was.Item1 == f.LastWriteTimeUtc) { now[f.FullName] = was; continue; }
                try
                {
                    using var h = Open(f.FullName); using var d = JsonDocument.Parse(h); var j = d.RootElement;
                    if (Str(j, "cliSessionId") is not { } cli) continue;
                    var s = new Session(cli, Str(j, "sessionId") ?? "", Str(j, "title") ?? "", Flag(j, "isArchived"));
                    if (Get(j, "postTurnSummary") is { ValueKind: JsonValueKind.Object } p && Str(j, "postTurnSummaryFor") == Str(j, "lastAssistantUuid"))
                    {
                        s.Blocked = Str(p, "status_category") == "blocked"; s.Detail = Str(p, "status_detail") ?? ""; s.Needs = Str(p, "needs_action") ?? "";
                    }
                    s.Sent = [.. Items(Get(j, "peerReceipts")).TakeLast(5).Where(r => Str(r, "targetSessionId") != null && Get(r, "sentAt") is { ValueKind: JsonValueKind.Number })
                        .Select(r => (Str(r, "targetSessionId")!, r.GetProperty("sentAt").GetDouble() / 1000))];
                    now[f.FullName] = (f.LastWriteTimeUtc, s);
                }
                catch (Exception x) when (x is IOException or UnauthorizedAccessException or JsonException) { if (was.Item2 != null) now[f.FullName] = was; }
            }
        }
        sessions = now; byCli = [];
        foreach (var (_, s) in now.Values) byCli.TryAdd(s.Cli, s);
    }

    private void ReadLog(string path)
    {
        var f = logs.GetValueOrDefault(path) ?? new Log();
        try
        {
            using var h = Open(path);
            if (h.Length < f.Read) f = new Log();      // it has been rewritten
            h.Position = f.Read;
            var piece = new byte[(int)Math.Clamp(h.Length - f.Read, 1, 4 << 20)];
            for (int n; (n = h.Read(piece)) > 0;)
            {
                f.Read += n;
                byte[] b = [.. f.Rest, .. piece.AsSpan(0, n)];
                int from = 0; (int, int)? last = null;
                for (int e; (e = b.AsSpan(from).IndexOf((byte)10)) >= 0; from += e + 1)
                {
                    var line = b.AsSpan(from, e); var k = Interest(line);
                    if (k == 2 && Todays(line)) { Line(b.AsMemory(from, e), f); last = null; }      // already read: twice, the plan would move two steps
                    else if (k != 0) last = (from, e);
                }
                if (last is var (o, m)) Line(b.AsMemory(o, m), f);
                f.Rest = b[from..];
            }
        }
        catch (Exception x) when (x is IOException or UnauthorizedAccessException) { }
        logs[path] = f;
    }

    /// <summary>Before parsing a line (some take megabytes): 2 if it has tokens or you wrote it, 1 if it only tells whether it's working, 0 if nothing.</summary>
    private static int Interest(ReadOnlySpan<byte> l) =>
        l.IndexOf("\"type\":\"assistant\""u8) >= 0 || l.IndexOf("\"origin\":{\"kind\":\"human\""u8) >= 0 ? 2 : l.IndexOf("\"type\":\"user\""u8) >= 0 && l.IndexOf("\"isMeta\":true"u8) < 0 ? 1 : 0;
    /// <summary>Roughly, by the written date (in UTC, so two days will do); Line() looks properly.</summary>
    private bool Todays(ReadOnlySpan<byte> l) { foreach (var m in marks) if (l.IndexOf(m) >= 0) return true; return false; }

    private void Line(ReadOnlyMemory<byte> line, Log f)
    {
        JsonDocument d;
        try { d = JsonDocument.Parse(line); } catch (JsonException) { return; }
        using var _ = d; var j = d.RootElement;
        if (j.ValueKind != JsonValueKind.Object || Str(j, "type") is not ("user" or "assistant") || Get(j, "message") is not { ValueKind: JsonValueKind.Object } m
            || !DateTimeOffset.TryParse(Str(j, "timestamp"), CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var t)) return;
        if (Str(j, "cwd") is { } c) f.Folder = c;
        var content = Get(m, "content");
        if (Str(j, "type") == "assistant")
        {
            if (t >= day && Str(m, "id") is { } id && Get(m, "usage") is { ValueKind: JsonValueKind.Object } u && Get(u, "output_tokens") is { ValueKind: JsonValueKind.Number } o)
            {
                int n = o.GetInt32(), before = tokensOf.GetValueOrDefault(id);
                if (n > before) { tokensOf[id] = n; TokensToday += n - before; var k = Family(Str(m, "model") ?? ""); Models[k] = Models.GetValueOrDefault(k) + n - before; }
            }
            f.Working = Str(m, "stop_reason") is not ("end_turn" or "stop_sequence" or "refusal");
            var asked = false;
            foreach (var h in Items(content).Where(h => Str(h, "type") == "tool_use"))
            {
                var name = Str(h, "name") ?? ""; var input = Get(h, "input") ?? default;
                Note(name, input, f);
                asked |= name is "AskUserQuestion" or "ExitPlanMode";
                if (DoingOf(name, Str(input, "file_path") ?? "") is { } q) { f.Doing = q; f.Tool = t; f.Running = true; }
            }
            if (!f.Working) { f.Running = false; f.Order = Say.Nothing; f.Stop = Flag(j, "isApiErrorMessage") ? new("Se paró por un error", "Stopped by an error") : Say.Nothing; }
            f.Asked = asked;
        }
        else if (!Flag(j, "isMeta"))
        {
            var text = content is { ValueKind: JsonValueKind.String } s ? s.GetString()! : null;
            if (text != null && (text.StartsWith("<command-name>") || text.StartsWith("<local-command-"))) return;      // a /model isn't an order
            const string stop = "[Request interrupted";
            f.Working = !(text?.StartsWith(stop) ?? Items(content).Any(x => Str(x, "text")?.StartsWith(stop) == true));
            f.Stop = f.Working ? Say.Nothing : new("Lo paraste tú", "You stopped it");
            if (f.Asked) f.Question = "";
            if (!f.Working) { f.Plan = []; f.Order = Say.Nothing; }
            f.Asked = f.Running = false;
            var tool = Items(content).Any(x => Str(x, "type") == "tool_result");
            if (!tool && !(Get(j, "origin") is { } g && Str(g, "kind") == "task-notification"))
            {
                f.Question = ""; f.Plan = []; f.Order = Say.Nothing;
                if (f.Working && !Flag(j, "isCompactSummary")) foreach (var x in text != null ? [text] : Items(content).Select(x => Str(x, "text")).OfType<string>()) Hear(x, f);
            }
            f.Tool = tool ? (t > f.Tool ? t : f.Tool) : DateTimeOffset.MinValue;      // you wrote it: time to think
        }
        if (t > f.Last) f.Last = t;
    }

    /// <summary>Learns the language from what you write; what's pasted between tags doesn't count.</summary>
    private static void Hear(string x, Log f)
    {
        if (x.StartsWith('<')) return;
        var u = x.Length > 300 ? x[..300] : x;
        f.Said = f.Said + " " + u; if (f.Said.Length > 600) f.Said = f.Said[^600..];
        f.Lang = (u.Length >= 40 ? Language.Of(u) : null) ?? Language.Of(f.Said.Trim()) ?? f.Lang;
    }

    /// <summary>From the tools Claude tells its story with: the plan, the question at the end and the sentence that explains each command.</summary>
    private static void Note(string name, JsonElement a, Log f)
    {
        var n = name.Split("__").Last();
        if (n == "wrap_up") { f.Question = Str(a, "ask") ?? ""; f.Plan = []; return; }
        if (f.Asked) f.Question = "";
        switch (n)
        {
            case "AskUserQuestion": f.Question = Items(Get(a, "questions")).Select(q => Str(q, "question")).FirstOrDefault() ?? ""; break;
            case "ExitPlanMode": f.Question = new Say("El plan espera tu visto bueno", "The plan is ready for your OK").In(f.Lang ?? Language.OfPc); break;
            case "update_plan" or "TodoWrite":
                if ((Get(a, "items") ?? Get(a, "todos")) is { ValueKind: JsonValueKind.Array } i) f.Plan = [.. Items(i).Select(x => (Str(x, "content") ?? "", Str(x, "status") ?? ""))];
                void Move(string from, string to) { var k = f.Plan.FindIndex(p => p.How == from); if (k >= 0) f.Plan[k] = (f.Plan[k].What, to); }
                if (Flag(a, "advance")) { Move("in_progress", "completed"); Move("pending", "in_progress"); }
                foreach (var k in Items(Get(a, "done"), JsonValueKind.Number)) if (k.TryGetInt32(out var v) && v >= 1 && v <= f.Plan.Count) f.Plan[v - 1] = (f.Plan[v - 1].What, "completed");
                if (Get(a, "start") is { ValueKind: JsonValueKind.Number } st && st.TryGetInt32(out var w) && w >= 1 && w <= f.Plan.Count) { Move("in_progress", "completed"); f.Plan[w - 1] = (f.Plan[w - 1].What, "in_progress"); }
                break;
            default:
                if (Str(a, "description") is { Length: > 0 } d) f.Order = Say.Own(d);
                else if (Str(a, "file_path") is { } p)
                {
                    var u = p.Split('\\', '/').Last();
                    f.Order = Ext(p) is "png" or "jpg" or "jpeg" or "webp" or "gif" ? new("Mirando una imagen", "Looking at an image") : n == "Read" ? new("Leyendo " + u, "Reading " + u) : new("Editando " + u, "Editing " + u);
                }
                else if (n == "WebSearch" && Str(a, "query") is { } q) f.Order = new("Buscando: " + q, "Searching: " + q);
                else if (DoingOf(name, "") != null) f.Order = Say.Own(Str(a, "action_summary") ?? Str(a, "summary"));
                break;
        }
    }

    /// <summary>From the last tool it used; null if it says nothing new.</summary>
    public static Doing? DoingOf(string name, string file)
    {
        var n = name.ToLowerInvariant();
        bool Has(params string[] p) => p.Any(n.Contains);
        if (Has("askuserquestion", "exitplanmode", "update_plan", "wrap_up", "toolsearch", "todowrite")) return null;
        if (Has("gmail", "slack", "sendmessage", "send_message", "calendar", "_draft", "create_event")) return Doing.Mail;
        if (n is "edit" or "write" or "notebookedit" or "multiedit") return Ext(file) is "svg" or "css" or "html" or "png" or "xcassets" ? Doing.Paints : Doing.Writes;
        if (Has("visualize", "imagen", "image", "canva", "figma", "davinci", "chart")) return Doing.Paints;
        if (Has("websearch", "webfetch", "browser", "chrome", "playwright", "fetch")) return Doing.Web;
        if (n is "read" or "grep" or "glob" or "ls" or "skill" || Has("search", "read", "list", "get_", "_ver_", "guide")) return Doing.Reads;
        return n is "agent" or "task" or "workflow" ? Doing.Thinks : Doing.Hammer;
    }

    public static string Family(string m) => new[] { "Opus", "Sonnet", "Haiku", "Fable" }.FirstOrDefault(x => m.Contains(x, StringComparison.OrdinalIgnoreCase)) ?? "Other";
    private static string Ext(string f) { var i = f.LastIndexOf('.'); return i < 0 ? "" : f[(i + 1)..].ToLowerInvariant(); }

    private static JsonElement? Get(JsonElement j, string k) => j.ValueKind == JsonValueKind.Object && j.TryGetProperty(k, out var v) && v.ValueKind != JsonValueKind.Null ? v : null;
    private static string? Str(JsonElement j, string k) => Get(j, k) is { ValueKind: JsonValueKind.String } v ? v.GetString() : null;
    private static bool Flag(JsonElement j, string k) => Get(j, k) is { ValueKind: JsonValueKind.True };
    private static IEnumerable<JsonElement> Items(JsonElement? a, JsonValueKind of = JsonValueKind.Object) => a is { ValueKind: JsonValueKind.Array } v ? v.EnumerateArray().Where(x => x.ValueKind == of) : [];
}
