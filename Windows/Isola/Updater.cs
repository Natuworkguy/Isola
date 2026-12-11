using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Reflection;
using System.Text;
using System.Text.Json;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Threading;
using Isola.Services;

namespace Isola;

/// <summary>
/// Keeping Isola up to date, as on the Mac. Once a day (and from Settings) it looks for something newer: the latest
/// release, or with Dev builds on, the newest commit on the dev branch that changes the Windows app. Finding one, it
/// says so in the island, and Update puts it in place with the project's own installer (install.ps1), which closes
/// Isola, installs the new one and starts it. A release arrives ready built; a dev build is built on this PC, so it
/// takes a few minutes.
/// </summary>
static class Updater
{
    const string Repo = "Natuworkguy/Isola";
    const string Api = "https://api.github.com/repos/" + Repo;

    /// <summary>Something newer: what to call it, where to read about it, and whether it's a dev build.</summary>
    public sealed record Update(string Label, string Page, bool Dev);

    static readonly HttpClient Http = MakeClient();
    static readonly DispatcherTimer daily = new() { Interval = TimeSpan.FromHours(24) };
    /// <summary>Counts checks, so an answer that comes back after a newer check (Dev builds turned on or off) is let go.</summary>
    static int generation;
    /// <summary>The check was asked for from the tray menu, so its answer shows in the island whatever it is.</summary>
    static bool announcing;

    public static string Status { get; private set; } = "";
    public static Update? Newer { get; private set; }
    public static bool Updating { get; private set; }
    /// <summary>Settings listens, to show what a check found.</summary>
    public static event Action? Changed;

    static HttpClient MakeClient()
    {
        var http = new HttpClient { Timeout = TimeSpan.FromSeconds(15) };
        http.DefaultRequestHeaders.UserAgent.ParseAdd("Isola");
        http.DefaultRequestHeaders.Accept.ParseAdd("application/vnd.github+json");
        return http;
    }

    static readonly Assembly Me = Assembly.GetExecutingAssembly();

    static string? Stamp(string key) =>
        Me.GetCustomAttributes<AssemblyMetadataAttribute>().FirstOrDefault(a => a.Key == key)?.Value;

    public static string Version => Me.GetName().Version?.ToString(3) ?? "1.0.0";

    /// <summary>
    /// The commit this copy was built from: stamped in by install.ps1 or CI, or else the one .NET adds to the version
    /// when it builds from a clone ("" when neither is known).
    /// </summary>
    public static string Commit
    {
        get
        {
            var commit = Stamp("IsolaCommit");
            if (string.IsNullOrEmpty(commit))
            {
                var info = Me.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion ?? "";
                var plus = info.IndexOf('+');
                commit = plus >= 0 ? info[(plus + 1)..] : "";
            }
            commit = commit.Trim().ToLowerInvariant();
            return commit.Length is >= 7 and <= 40 && commit.All(Uri.IsHexDigit) ? commit : "";
        }
    }

    /// <summary>"dev" for a copy built from the dev branch (install.ps1 -Dev, or CI for a push to dev), "" otherwise.</summary>
    public static string Channel => Stamp("IsolaChannel") ?? "";

    /// <summary>Following the dev branch rather than releases: as set in Settings, or on for a copy installed from dev.</summary>
    public static bool Dev => Settings.Current.DevUpdates ?? Channel == "dev";

    /// <summary>The version, with the dev build's commit when there is one: 0.3.0 (dev 1a2b3c4).</summary>
    public static string VersionText => Channel == "dev" && Commit.Length > 0 ? $"{Version} (dev {Commit[..7]})" : Version;

    public static void Start()
    {
        Tools.After(20, () => Check(quietly: true));
        daily.Tick += (_, _) => Check(quietly: true);
        daily.Start();
    }

    /// <summary>QUIETLY: only something newer is worth a banner; asked from Settings, the answer shows there either way.</summary>
    /// <summary>ANNOUNCE: asked from the tray menu, where there's nowhere else to show it, so the answer shows in the island.</summary>
    public static async void Check(bool quietly = false, bool announce = false)
    {
        if ((quietly && !Settings.Current.CheckUpdates) || Updating) return;
        var mine = ++generation;
        // Kept until an answer comes: Settings may start a newer check for the same change before this one answers.
        if (announce) announcing = true;
        var dev = Dev;
        if (Newer is not null && Newer.Dev != dev) Newer = null;
        Say("Checking…");
        try
        {
            if (dev) await CheckDev(mine);
            else await CheckRelease(mine);
        }
        catch
        {
            if (mine == generation) Settled("Couldn't reach GitHub to check.", failed: true);
        }
    }

    static async Task CheckRelease(int mine)
    {
        using var release = JsonDocument.Parse(await Http.GetStringAsync($"{Api}/releases/latest"));
        if (mine != generation) return;
        var tag = release.RootElement.GetProperty("tag_name").GetString() ?? "";
        var page = release.RootElement.GetProperty("html_url").GetString() ?? $"https://github.com/{Repo}/releases";
        var found = tag.TrimStart('v', 'V');
        if (IsNewer(found, Version))
            Found(new Update(found, page, false), $"Isola {found} is out", $"You have {Version}", $"Isola {found} is out.");
        else
        {
            Newer = null;
            Settled($"Isola {Version} is the latest.");
        }
    }

    /// <summary>
    /// The dev branch, against the commit this copy was built from. Only commits that change the Windows app count (and
    /// the welcome tour's pictures, which it shares with the Mac), so a change to the Mac app alone asks for no rebuild.
    /// </summary>
    static async Task CheckDev(int mine)
    {
        var branch = $"https://github.com/{Repo}/commits/dev";
        var commit = Commit;
        if (commit.Length == 0)
        {
            // A copy that doesn't know its commit can't tell, so it offers the latest dev build; that one is stamped, so
            // after it updates only when dev moves on.
            Found(new Update("the latest dev build", branch, true), "Get the dev build of Isola", "Builds the latest from dev",
                "This copy doesn't say which commit it was built from, so Update gets the latest dev build.");
            return;
        }
        using var response = await Http.GetAsync($"{Api}/compare/{commit}...dev");
        if (mine != generation) return;
        if (response.StatusCode == System.Net.HttpStatusCode.NotFound)
        {
            Found(new Update("the latest dev build", branch, true), "Get the dev build of Isola", "Builds the latest from dev",
                "This copy was built from a commit that isn't on GitHub, so Update gets the latest dev build.");
            return;
        }
        response.EnsureSuccessStatusCode();
        using var compare = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        if (mine != generation) return;
        var root = compare.RootElement;
        var state = root.GetProperty("status").GetString();
        var ahead = root.TryGetProperty("ahead_by", out var a) ? a.GetInt32() : 0;
        var files = new List<string>();
        if (root.TryGetProperty("files", out var list))
            foreach (var f in list.EnumerateArray())
                if (f.TryGetProperty("filename", out var name) && name.GetString() is { } n) files.Add(n);
        // GitHub lists at most 300 files: a longer list is taken to touch the Windows app too.
        var forWindows = files.Count >= 300 || files.Any(f => f.StartsWith("Windows/") || f.StartsWith("macOS/Resources/"));
        if (state is not ("ahead" or "diverged") || ahead == 0 || !forWindows)
        {
            Newer = null;
            Settled($"You have the latest dev build ({commit[..7]}).");
            return;
        }
        var head = "dev";
        if (root.TryGetProperty("commits", out var commits) && commits.GetArrayLength() > 0
            && commits[commits.GetArrayLength() - 1].GetProperty("sha").GetString() is { Length: >= 7 } sha)
            head = sha[..7];
        var page = root.TryGetProperty("html_url", out var url) ? url.GetString() ?? branch : branch;
        var count = $"{ahead} new commit{(ahead == 1 ? "" : "s")}";
        Found(new Update($"dev {head}", page, true), "A new dev build of Isola", $"{count} on dev", $"Dev has {count} since yours.");
    }

    static void Found(Update update, string title, string subtitle, string status)
    {
        var again = Newer == update && !announcing;
        Newer = update;
        announcing = false;
        Say(status);
        if (again) return;
        // Isola's own news, so like a tool's banner it shows even with the island turned off.
        Hub.Island.ShowToolBanner(new Banner(Ui.Download, Ui.Blue, title, subtitle, new BannerAction("Update", Ui.Download, Install))
        {
            SecondAction = new BannerAction("What's new", Ui.Info, () => Open(update.Page)),
        }, 10);
    }

    /// <summary>Where the update writes what it does, for when it stops.</summary>
    public static string Log => System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Isola", "update.log");

    /// <summary>
    /// Runs install.ps1 from GitHub (main's for a release, dev's with -Dev for a dev build) in a hidden PowerShell. It
    /// closes Isola only once the new one is ready, so if anything stops it, this copy is still here to say so.
    /// </summary>
    public static void Install()
    {
        if (Updating) return;
        var dev = Newer?.Dev ?? Dev;
        // A release uses main's installer, and dev's until main has one; a dev build always uses dev's.
        var raw = $"https://raw.githubusercontent.com/{Repo}";
        var first = dev ? $"{raw}/dev/install.ps1" : $"{raw}/main/install.ps1";
        var second = $"{raw}/dev/install.ps1";
        var log = Log.Replace("'", "''");
        var script =
            "[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12; " +
            $"try {{ try {{ $s = Invoke-RestMethod -UseBasicParsing -Uri '{first}' }} catch {{ $s = Invoke-RestMethod -UseBasicParsing -Uri '{second}' }}; " +
            $"& ([scriptblock]::Create($s)){(dev ? " -Dev" : "")} *> '{log}' }} " +
            $"catch {{ $_ | Out-File -Append -LiteralPath '{log}'; exit 1 }}";
        try
        {
            Directory.CreateDirectory(System.IO.Path.GetDirectoryName(Log)!);
            var process = Process.Start(new ProcessStartInfo("powershell.exe",
                "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand " +
                Convert.ToBase64String(Encoding.Unicode.GetBytes(script)))
            {
                UseShellExecute = false, CreateNoWindow = true,
            });
            if (process is null) throw new InvalidOperationException();
            process.EnableRaisingEvents = true;
            process.Exited += (_, _) => Application.Current?.Dispatcher.InvokeAsync(() => Stopped(process.ExitCode));
        }
        catch
        {
            Say("Couldn't start the update.");
            return;
        }
        Updating = true;
        Say(dev ? "Building the new dev version. Isola restarts when it's ready." : "Downloading the update. Isola restarts when it's ready.");
        Hub.Island.ShowToolBanner(new Banner(Ui.Download, Ui.Blue, "Updating Isola",
            dev ? "Building it takes a few minutes" : "It restarts when it's ready"), 5);
    }

    /// <summary>The installer closes Isola when it succeeds, so getting here means it stopped.</summary>
    static void Stopped(int code)
    {
        Updating = false;
        if (code == 0) { Say(""); return; }
        Say("The update stopped. What happened is in update.log, in Isola's folder in AppData\\Local.");
        Hub.Island.ShowToolBanner(new Banner(Ui.Warning, Ui.Orange, "Couldn't update Isola", "The log says what happened",
            new BannerAction("Show log", Ui.Info, () => Open(Log))), 10);
    }

    /// <summary>Nothing newer (or no answer): said in Settings, and in the island too when the tray menu asked.</summary>
    static void Settled(string text, bool failed = false)
    {
        Say(text);
        if (!announcing) return;
        announcing = false;
        Hub.Island.ShowToolBanner(failed
            ? new Banner(Ui.Warning, Ui.Orange, "Couldn't check for updates", "GitHub didn't answer")
            : new Banner(Ui.Check, Ui.Green, "Isola is up to date", Dev ? "On the dev branch" : $"You have {VersionText}"), 4);
    }

    static void Say(string status)
    {
        Status = status;
        Changed?.Invoke();
    }

    static void Open(string target)
    {
        try { Process.Start(new ProcessStartInfo(target) { UseShellExecute = true }); }
        catch { }
    }

    /// <summary>Version numbers compared part by part: 1.10.0 is newer than 1.9.2.</summary>
    public static bool IsNewer(string a, string b)
    {
        static int[] Parts(string v) => v.Split('.').Select(p => int.TryParse(p, out var n) ? n : 0).ToArray();
        var x = Parts(a);
        var y = Parts(b);
        for (var i = 0; i < Math.Max(x.Length, y.Length); i++)
        {
            var p = i < x.Length ? x[i] : 0;
            var q = i < y.Length ? y[i] : 0;
            if (p != q) return p > q;
        }
        return false;
    }
}
