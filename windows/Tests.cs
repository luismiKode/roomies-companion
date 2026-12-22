// SPDX-License-Identifier: GPL-3.0-or-later
// --test [file]: with a made-up user folder. The same cases as Sources/Prueba.swift.
using System.Globalization;
using System.Text;
using System.Text.Json;

namespace Roomies;

internal static class Tests
{
    public static int Run(string? to)
    {
        int n = 0, bad = 0; var log = new StringBuilder();
        void Ok(bool c, string what) { n++; if (!c) { bad++; log.AppendLine("BAD " + what); } }
        var user = Path.Combine(Path.GetTempPath(), "roomies-" + Guid.NewGuid()); var p = Path.Combine(user, ".claude", "projects", "x"); var s = Path.Combine(user, "sessions"); var sa = Path.Combine(s, "a", "b");
        try
        {
            Directory.CreateDirectory(Path.Combine(p, "one", "subagents")); Directory.CreateDirectory(sa);
            var now = new DateTimeOffset(DateTime.Today).AddHours(12);
            string When(double ago) => now.AddSeconds(-ago).UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture);
            string Claude(string id, int tk, string end, double ago, string content = "[]") => $$"""{"type":"assistant","cwd":"C:\\a\\My folder","timestamp":"{{When(ago)}}","message":{"id":"{{id}}","model":"claude-opus-5-6","stop_reason":"{{end}}","content":{{content}},"usage":{"output_tokens":{{tk}} } } }""" + "\n";
            string Me(string t, double ago) => $$"""{"type":"user","origin":{"kind":"human"},"cwd":"C:\\a\\My folder","timestamp":"{{When(ago)}}","message":{"content":{{(t.StartsWith('[') && t.EndsWith("}]") ? t : JsonSerializer.Serialize(t))}} } }""" + "\n";
            string Use(string tool, string input, double t) => Claude("i" + t, 0, "tool_use", -t, $$"""[{"type":"tool_use","name":"{{tool}}","input":{{input}}}]""");
            const string Result = """[{"type":"tool_result"}]""";
            void Put(string f, string t) => File.WriteAllText(Path.Combine(p, f), t);
            void Add(string f, string t) => File.AppendAllText(Path.Combine(p, f), t);
            void Ses(string id, string more) => File.WriteAllText(Path.Combine(sa, $"local_{id}.json"), $$"""{"cliSessionId":"{{id}}","sessionId":"local_{{id}}"{{more}}}""");
            string Sts(List<Chat> c) => string.Join(' ', c.Select(x => x.Id + ":" + x.Status));

            Ses("one", ",\"title\":\"Producción\"");
            Put("one.jsonl", Claude("old", 9999, "end_turn", 90000) + Me("hi", 60) + Claude("m1", 10, "tool_use", 50) + Claude("m1", 25, "tool_use", 49));
            Put("two.jsonl", Me("hi", 60) + Claude("m2", 100, "end_turn", 30) + Claude("m1", 25, "end_turn", 49));
            Put("three.jsonl", Me("hi", 5000) + Claude("m3", 1, "tool_use", 4000));
            Put("four.jsonl", Claude("m4", 1, "tool_use", 20) + Me("[Request interrupted by user]", 10));
            var r = new Records(user, [s], Lang.En); List<Chat> c = r.Look(now);
            Ok(Sts(c) == "four:Done one:Working two:Done" && c[1].Title == "Producción", "who is there: " + Sts(c));
            Ok(r.TokensToday == 127, $"tokens {r.TokensToday}");
            var half = Claude("m5", 7, "end_turn", 5);
            Add("one.jsonl", half[..^20]); c = r.Look(now.AddSeconds(2)); Ok(c[1].Status == Status.Working && r.TokensToday == 127, "half a line doesn't count");
            Add("one.jsonl", half[^20..]); c = r.Look(now.AddSeconds(4)); Ok(c[1].Status == Status.Done && r.TokensToday == 134, "when it's whole, it ends");
            Add("two.jsonl", Me("go on", 0)); c = r.Look(now.AddSeconds(6)); Ok(c[2] is { Title: "My folder", Status: Status.Working }, "with no title, its folder: " + c[2].Title);
            File.WriteAllText(Path.Combine(p, "one", "subagents", "agent-1.jsonl"), Claude("m6", 3, "tool_use", 1));
            c = r.Look(now.AddSeconds(20)); Ok(c[1] is { Status: Status.Working, Helpers: 1 } && r.TokensToday == 137, "its helpers work for it");
            Ses("two", $",\"title\":\"Two\",\"peerReceipts\":[{{\"targetSessionId\":\"local_one\",\"sentAt\":{now.AddSeconds(25).ToUnixTimeMilliseconds()}}}]");
            r.Look(now.AddSeconds(30)); Ok(r.Talks is [("two", "one")], "two writes to one"); r.Look(now.AddSeconds(90)); Ok(r.Talks.Count == 0, "and they stop talking");
            Ses("four", ",\"title\":\"F\",\"postTurnSummary\":{\"status_category\":\"blocked\"},\"postTurnSummaryFor\":\"u\",\"lastAssistantUuid\":\"u\"");
            c = r.Look(now.AddSeconds(700)); Ok(Sts(c) == "four:Asks one:Nap two:Nap", "after ten minutes they sleep: " + Sts(c));
            Ses("one", ",\"isArchived\":true"); c = r.Look(now.AddSeconds(710)); Ok(c.All(x => x.Id != "one"), "archived, out");
            c = r.Look(now.AddSeconds(3000)); Ok(c.Count == 0, "after half an hour they leave"); r.Look(now.AddDays(1)); Ok(r.TokensToday == 0, "another day, from zero");

            r = new Records(user, [s], Lang.En); string? Info(string id, double t) => r.Look(now.AddSeconds(t)).FirstOrDefault(x => x.Id == id)?.Info;
            Put("six.jsonl", Me("do it", 0)); Ok(Info("six", 1) == "Thinking", "just asked");
            Add("six.jsonl", Use("Bash", """{"description":"Run the tests"}""", 2)); Ok(Info("six", 3) == "Run the tests", "the last thing it said");
            Add("six.jsonl", Use("mcp__ccd_turn__update_plan", """{"items":[{"content":"Uno","status":"in_progress"},{"content":"Dos","status":"pending"},{"content":"Tres","status":"pending"}]}""", 4)); Ok(Info("six", 5) == "Uno", "the step");
            Add("six.jsonl", Use("mcp__ccd_turn__update_plan", """{"advance":true}""", 6)); Ok(Info("six", 7) == "Dos" && Info("six", 8) == "Dos", "moves one, not two");
            Add("six.jsonl", Use("mcp__ccd_turn__update_plan", """{"done":[2],"start":3}""", 9)); Ok(Info("six", 10) == "Tres", "jumps to another");
            Add("six.jsonl", Use("AskUserQuestion", """{"questions":[{"question":"Red or blue?"}]}""", 11)); Ok(Info("six", 12) == "Red or blue?", "the question");
            Add("six.jsonl", Me(Result, -13)); Ok(Info("six", 14) == "Tres", "answered, it goes on");
            Add("six.jsonl", Use("mcp__ccd_turn__wrap_up", """{"ask":"Shall I push it?"}""", 15) + Claude("e", 0, "end_turn", -16)); Ok(Info("six", 17) == "Shall I push it?", "the question at the end");
            Add("six.jsonl", Me("no", -18) + Claude("e2", 0, "end_turn", -19)); Ok(Info("six", 20) == "Just finished" && Info("six", 200) == "Finished 3 min ago", "ends without asking");

            Put("eight.jsonl", Me("Oye, mira a ver por qué no funciona la aplicación del Kode", -300)); Ok(Info("eight", 301) == "Pensando", "in Spanish: " + Info("eight", 301));
            Add("eight.jsonl", Use("Bash", """{"description":"Check the current state of the build and run all the tests"}""", 302)); Ok(Info("eight", 303) == "Trabajando", "what Claude writes in English doesn't show: " + Info("eight", 303));
            Add("eight.jsonl", Use("Bash", """{"description":"Mirar por qué no arranca"}""", 304)); Ok(Info("eight", 305) == "Mirar por qué no arranca", "in Spanish, it does");
            Add("eight.jsonl", Use("Read", """{"file_path":"C:\\a\\main.c"}""", 306)); Ok(Info("eight", 307) == "Leyendo main.c", "reading: " + Info("eight", 307));
            Add("eight.jsonl", Me("Please look at the whole project again and tell me what is wrong with the current build", -308)); Ok(Info("eight", 309) == "Thinking", "if you change language, so does it");
            using (var open = new FileStream(Path.Combine(p, "eight.jsonl"), FileMode.Append, FileAccess.Write, FileShare.Read)) { open.Write(Encoding.UTF8.GetBytes(Claude("z", 0, "end_turn", -310))); open.Flush(); Ok(Info("eight", 311) == "Just finished", "while Claude has it open"); }

            Ok(Records.DoingOf("Edit", "a.c") == Doing.Writes && Records.DoingOf("Write", "a.svg") == Doing.Paints && Records.DoingOf("Bash", "") == Doing.Hammer && Records.DoingOf("WebSearch", "") == Doing.Web && Records.DoingOf("Read", "") == Doing.Reads && Records.DoingOf("SendMessage", "") == Doing.Mail && Records.DoingOf("Agent", "") == Doing.Thinks && Records.DoingOf("update_plan", "") == null, "tools");
            var u = Usage.Read("Current session: 35% used · resets 3pm (Europe/Madrid)\nCurrent week (all models): 10% used · day 7 of 7 · resets Dec 23 at 5pm (Europe/Madrid)\nCurrent week (Fable): 0% used");
            Ok(u == new Usage(90, 65, "Resets Dec 23 at 5pm") && Usage.Read("Not logged in") == null, "the plan: " + u);
            static bool Same(byte[] d, string json) => d[0] == 1 && JsonElement.DeepEquals(JsonDocument.Parse(d.AsMemory(1)).RootElement, JsonDocument.Parse(json).RootElement);
            Ok(Same(Messages.Breakdown(u, new() { ["Opus"] = 4_900_000, ["Sonnet"] = 500_400, ["Haiku"] = 12, ["Other"] = 0 }), """{"f":[["5 h",65,"65%"],["Opus",90,"4.9M"],["Sonnet",9,"500K"],["Haiku",1,"12"]],"r":"Resets Dec 23 at 5pm","u":90}"""), "breakdown");
            Ok(Messages.Short(999_600) == "1.0M" && Records.Family("claude-opus-5-6") == "Opus", "short");
            Ok(Same(Messages.Who([(7, new("x", "") { Helpers = 9, Doing = Doing.Web }), (3, new("y", "") { Status = Status.Asks })], [("y", "x"), ("y", "nobody")], 12), """{"a":[[7,1,3,3],[3,3,0,0]],"h":[[3,7]],"t":12}"""), "who");
            foreach (var t in new[] { "My app", "Producción «2» \"x\" \\ \n", new string('ñ', 300), "🚀🚀", string.Concat(Enumerable.Repeat("¿ñ\"", 90)) })
            {
                var d = Messages.Text(19, "w", t, 60, 100); var back = JsonDocument.Parse(d.AsMemory(1)).RootElement.GetProperty("w").GetString()!;
                Ok(d.Length <= 100 && d[0] == 1 && t.StartsWith(back, StringComparison.Ordinal) && back.Length > 0, "title " + t[..Math.Min(8, t.Length)]);
            }
            List<(int, Chat)> twelve = [.. Enumerable.Range(0, 12).Select(i => (i, new Chat($"{i}", "") { Status = i % 2 == 0 ? Status.Working : Status.Done, Idle = i }))];
            Ok(string.Join(',', Messages.Fit(twelve).Select(x => x.C)) == "0,1,2,3,4,5,6,7,8,10" && Messages.Who(Messages.Fit(twelve), [], 99_999_999).Length < 180, "the ones that fit");

            var file = Path.Combine(user, "cast", "cast.json"); List<Chat> ch = [.. Enumerable.Range(0, 45).Select(i => new Chat($"chat{i}", "t"))];
            var q = new Cast(file).Give(ch[..32], now); Ok(q.Select(x => x.C).Distinct().Count() == 32, "all different");
            var again = new Cast(file); Ok(again.Give([ch[3]], now.AddSeconds(100))[0].C == q[3].C, "the same after restarting");
            for (int i = 0; i < 32; i++) if (i != 7) again.Give([ch[i]], now.AddSeconds(200));
            Ok(again.Give([ch[40]], now.AddSeconds(300))[0].C == q[7].C, "the most forgotten is reused"); Ok(again.Give(ch, now.AddSeconds(500)).Count == 32, "more chats than characters");
        }
        catch (Exception x) { bad++; log.AppendLine(x.ToString()); }
        finally { try { Directory.Delete(user, true); } catch (IOException) { } catch (UnauthorizedAccessException) { } }
        log.AppendLine($"{n} checks, {bad} bad");
        if (to != null) File.WriteAllText(to, log.ToString());
        return bad == 0 ? 0 : 1;
    }
}
