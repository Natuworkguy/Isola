using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Media.Imaging;
using Isola.Services;

namespace Isola;

/// <summary>Runs the island through its states for pictures. Only in the pictures branch.</summary>
static class Demo
{
    static readonly string? Out = Environment.GetEnvironmentVariable("ISOLA_DEMO");
    static readonly DateTime began = DateTime.Now;

    static void Log(string text) => File.AppendAllText(Path.Combine(Out!, "demo.log"), $"{(DateTime.Now - began).TotalSeconds:0.00} {text}\n");

    static void Shot(string name)
    {
        try
        {
            var area = SystemParameters.WorkArea;
            using var bmp = new System.Drawing.Bitmap(760, 350);
            using (var g = System.Drawing.Graphics.FromImage(bmp)) g.CopyFromScreen((int)(area.Left + area.Width / 2 - 380), (int)area.Top, 0, 0, bmp.Size);
            bmp.Save(Path.Combine(Out!, name + ".png"));
            Log("shot " + name);
        }
        catch (Exception e) { Log(name + " " + e.Message); }
    }

    static void Song(bool playing)
    {
        var art = new BitmapImage(new Uri(Path.Combine(Environment.GetEnvironmentVariable("ISOLA_ASSETS")!, "cover.png")));
        art.Freeze();
        var p = new NowPlayer("demo", "Music", null, (_, _) => { })
        {
            Title = "Slow Tide", Artist = "The Harbour Lights", Artwork = art, Tint = Ui.VibrantColor(art), IsPlaying = playing, Duration = 224, CanSeek = true,
        };
        p.Position = 71;
        p.PositionAt = DateTime.UtcNow;
        Hub.Media.SetLinked("demo", p);
    }

    public static async void Run()
    {
        if (Out is null) return;
        AppDomain.CurrentDomain.UnhandledException += (_, e) => Log("died " + e.ExceptionObject);
        var island = Hub.Island;
        async Task Step(string name, Action act, double hold = 1.8)
        {
            Log("step " + name);
            try { act(); } catch (Exception e) { Log(name + " failed " + e); }
            await Task.Delay(TimeSpan.FromSeconds(hold - 0.4));
            Shot(name);
            await Task.Delay(400);
        }
        await Task.Delay(2500);
        LiveActivity Build(params StepState[] s) => new("demo.steps", "\uE90F", Ui.Orange, "Build")
        {
            Subtitle = "Release", Steps = new[] { "Fetch", "Compile", "Test" }.Select((t, i) => new ActivityStep(t, s[i])).ToArray(),
        };
        await Step("01-idle", () => { });
        await Step("02-music", () => Song(true));
        await Step("03-music-and-timer", () => Views.Countdown_Start(TimeSpan.FromMinutes(5)));
        await Step("04-open-home", () => island.OpenTab(IslandTab.Home), 2.2);
        foreach (var (name, ids) in new[] { ("04b", "analog,world,date,month,progress"), ("04c", "timer,focus,stopwatch,uptime,disk"), ("04d", "awake,moon,dice,counter,shortcuts"), ("04e", "network,clipboard,tray,colors,mixer") })
            await Step(name + "-widgets", () => { Settings.Current.HomeWidgets = ids.Split(',').ToList(); Settings.Save(); });
        await Step("05-media", () => { island.OpenTab(IslandTab.Media); });
        await Step("06-system", () => island.OpenTab(IslandTab.System));
        await Step("07-tools", () => island.OpenTab(IslandTab.Tools));
        await Step("08-tray", () => island.OpenTab(IslandTab.Tray));
        await Step("09-clipboard", () => island.OpenTab(IslandTab.Clipboard));
        await Step("10-back-to-media", () => island.OpenTab(IslandTab.Media), 1);
        await Step("11-closed-again", () => island.Collapse());
        await Step("12-steps", () => Activities.Set(Build(StepState.Done, StepState.Active, StepState.Pending), true));
        await Step("13-steps-done", () => Activities.Set(Build(StepState.Done, StepState.Done, StepState.Active), true));
        await Step("14-after-steps", () => { Activities.DismissPeek(); Activities.End("demo.steps"); });
        await Step("15-charging", () => island.ShowBanner(new Banner(Ui.Charging, Ui.Green, "Charging", "82%"), 2.6), 2.4);
        await Step("16-drive", () => island.ShowBanner(new Banner(Ui.Drive, Ui.Orange, "Backup", "E: · 412 GB free", new BannerAction("Eject", "", () => { })), 2.8), 2.6);
        await Step("17-ringing", () => island.ShowBanner(new Banner("\uE823", Ui.Orange, "Timer done", "5 minutes are up", new BannerAction("Stop", "\uE71A", () => { }))
            { SecondAction = new BannerAction("Repeat", Ui.Sync, () => { }), Ringing = true }, 2.8), 2.6);
        await Step("18-volume", () => island.ShowHud(HudKind.Volume, 0.5, false), 1.2);
        for (var i = 1; i <= 6; i++) { island.ShowHud(HudKind.Volume, 0.5 + i * 0.0625, false); await Task.Delay(120); }
        await Step("19-volume-up", () => { });
        await Step("20-privacy", () => Activities.SetPrivacy(Privacy.Microphone, true), 2.2);
        await Step("21-timer-gone", () => { Activities.SetPrivacy(Privacy.Microphone, false); Views.Countdown_Stop(); });
        await Step("22-open-from-music", () => island.OpenTab(IslandTab.Media));
        await Step("23-back", () => island.Collapse());
        await Step("24-paused", () => Song(false), 1.6);
        await Step("25-gone", () => Hub.Media.SetLinked("demo", null), 3);
        Log("done");
        try { File.Copy(Path.Combine(Settings.Folder, "errors.log"), Path.Combine(Out!, "errors.log")); } catch { }
        Hub.Quit();
    }

    static class Views
    {
        public static void Countdown_Start(TimeSpan t) => Isola.Views.Countdown.Timer.Start(t);
        public static void Countdown_Stop() => Isola.Views.Countdown.Timer.Cancel();
    }
}
