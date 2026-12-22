// SPDX-License-Identifier: GPL-3.0-or-later
// Roomies for Windows: tells the Kode which Claude Code chats are working and today's tokens. An icon next to the clock and nothing else.
//   --test          the tests
//   --look <file>   writes once what it would tell the Kode, with no Bluetooth
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32;

namespace Roomies;

internal static class Program
{
    public const string Name = "Roomies for Windows", Guide = "https://github.com/luismiKode/roomies-companion#pair-your-kode-with-claude";
    private static readonly string User = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);

    [STAThread]
    private static int Main(string[] args)
    {
        if (args is ["--test", ..]) return Tests.Run(args.ElementAtOrDefault(1));
        if (args is ["--look", var to]) { File.WriteAllText(to, Look()); return 0; }
        using var one = new Mutex(true, @"Local\roomies-for-windows", out var first);
        if (!first) return 0;
        ApplicationConfiguration.Initialize();
        Application.SetColorMode(SystemColorMode.System);
        using var tray = new Tray(User);
        Application.Run();
        return 0;
    }

    private static string Look()
    {
        var r = new Records(User, Records.ClaudeFolders()); var b = new StringBuilder(); var chats = r.Look(DateTimeOffset.Now);
        b.AppendLine($"tokens today: {r.TokensToday}");
        foreach (var c in chats) b.AppendLine($"{c.Id[..Math.Min(8, c.Id.Length)]}  {c.Status} {c.Doing}  helpers {c.Helpers}  idle {(int)c.Idle} s  {c.Title}\n    {c.Info}");
        return b.ToString();
    }
}

internal sealed class Tray : IDisposable
{
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private readonly Records records; private readonly Cast cast; private readonly Radio radio = new(); private readonly string user;
    private readonly NotifyIcon icon = new(); private readonly System.Windows.Forms.Timer clock = new() { Interval = 2000 };
    private bool busy; private Usage? plan; private long tAsked = long.MinValue / 2, tPlan;

    public Tray(string user)
    {
        this.user = user; records = new(user, Records.ClaudeFolders());
        cast = new(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), Program.Name, "cast.json"));
        var state = new ToolStripMenuItem { Enabled = false }; var login = new ToolStripMenuItem("Open at sign-in");
        var m = new ContextMenuStrip();
        m.Items.AddRange([state, new ToolStripSeparator(), new ToolStripMenuItem("How to pair your Kode", null, (_, _) => Process.Start(new ProcessStartInfo(Program.Guide) { UseShellExecute = true })), login, new ToolStripSeparator(), new ToolStripMenuItem("Quit", null, (_, _) => Application.Exit())]);
        login.Click += (_, _) => AtLogin = !AtLogin;
        m.Opening += (_, _) => { state.Text = radio.State; login.Checked = AtLogin; };
        icon.Icon = Icon.ExtractAssociatedIcon(Environment.ProcessPath!); icon.Text = Program.Name; icon.ContextMenuStrip = m;
        icon.MouseClick += (_, e) => { if (e.Button == MouseButtons.Left) { SetForegroundWindow(m.Handle); m.Show(Cursor.Position); } };
        icon.Visible = true;
        clock.Tick += async (_, _) => await Tick(); clock.Start();
    }

    private async Task Tick()
    {
        if (busy) return;
        busy = true;
        try
        {
            if (Environment.TickCount64 - tAsked > 600_000) { tAsked = Environment.TickCount64; AskPlan(); }
            var q = await Task.Run(() => cast.Give(records.Look(DateTimeOffset.Now), DateTimeOffset.Now));
            await radio.Tell(q, records.Talks, records.TokensToday, plan, records.Models);
            var t = $"Roomies: {radio.State}"; icon.Text = t.Length > 63 ? t[..63] : t;
        }
        catch (Exception x) when (x is IOException or UnauthorizedAccessException) { }      // a record was being moved: next time
        finally { busy = false; }
    }

    private async void AskPlan()
    {
        var p = await Task.Run(() => Usage.Ask(user));
        if (p != null) { plan = p; tPlan = Environment.TickCount64; } else if (Environment.TickCount64 - tPlan > 3_600_000) plan = null;
    }

    private static bool AtLogin
    {
        get { using var k = Registry.CurrentUser.OpenSubKey(RunKey); return k?.GetValue(Program.Name) is string s && s == $"\"{Environment.ProcessPath}\""; }
        set { using var k = Registry.CurrentUser.CreateSubKey(RunKey); if (value) k.SetValue(Program.Name, $"\"{Environment.ProcessPath}\""); else k.DeleteValue(Program.Name, false); }
    }

    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr h);
    public void Dispose() { clock.Dispose(); icon.Visible = false; icon.Dispose(); radio.Dispose(); }
}
