using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Threading;
using Microsoft.Win32;
using NAudio.CoreAudioApi;

namespace Isola.Services;

/// <summary>
/// Calls in Zoom, Teams and Webex, as on the Mac: while one is on (the app using the microphone) the island counts
/// the call's time, and a banner as it starts offers Mute and Leave. Mute is Windows' own (the microphone itself), so
/// it works whatever the app; Ctrl+Alt+Shift+M toggles it any time.
/// </summary>
sealed class CallControls
{
    public static CallControls Shared { get; } = new();
    const string ActivityId = "isola.call";
    public const string MuteKeys = "Ctrl+Alt+Shift+M";

    /// <summary>An app it knows: words in its microphone record and process name, and the keys that leave a call.</summary>
    sealed record CallApp(string Name, string[] Matches, string[] Processes, byte[]? Leave, string? MeetingClass = null);

    static readonly CallApp[] Apps =
    {
        new("Zoom", new[] { "zoom" }, new[] { "Zoom" }, new byte[] { Native.VK_MENU, 0x51 /* Alt+Q */ }, "ZPContentViewWndClass"),
        new("Teams", new[] { "teams" }, new[] { "ms-teams", "Teams" }, new byte[] { Native.VK_CONTROL, Native.VK_SHIFT, 0x48 /* Ctrl+Shift+H */ }),
        new("Webex", new[] { "webex", "ciscocollab" }, new[] { "CiscoCollabHost", "webexmta" }, null),
    };

    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromSeconds(2) };
    (CallApp app, DateTime since)? current;

    CallControls()
    {
        timer.Tick += (_, _) => Check();
    }

    public void Start() => timer.Start();

    void Check()
    {
        if (!Settings.Current.LiveCalls)
        {
            if (current is not null) Ended();
            return;
        }
        var users = MicrophoneUsers();
        var app = Apps.FirstOrDefault(a => users.Any(u => a.Matches.Any(m => u.Contains(m, StringComparison.OrdinalIgnoreCase))));
        if (app is not null && current is null)
        {
            current = (app, DateTime.UtcNow);
            Update();
            var banner = new Banner("", Ui.Green, "On a call", $"{app.Name} · {MuteKeys} mutes",
                new BannerAction("Mute", "", ToggleMute))
            {
                SecondAction = app.Leave is null ? null : new BannerAction("Leave", "", Leave),
            };
            Hub.Island.ShowBanner(banner, 6);
        }
        else if (app is null && current is not null)
            Ended();
    }

    void Update()
    {
        if (current is not { } call) return;
        var muted = InputMuted();
        Activities.Set(new LiveActivity(ActivityId, muted ? "" : "", muted ? Ui.Red : Ui.Green, muted ? "Muted" : "On a call")
        {
            Subtitle = call.app.Name,
            Since = call.since,
            Priority = 3,
            Mic = muted ? MicUse.Off : MicUse.On,
        });
    }

    void Ended()
    {
        // The microphone isn't left off after the call.
        if (InputMuted()) SetInputMuted(false);
        current = null;
        Activities.End(ActivityId);
    }

    public void ToggleMute()
    {
        var mute = !InputMuted();
        if (!SetInputMuted(mute))
        {
            Hub.Island.ShowToolBanner(new Banner("", Ui.Orange, "Couldn't mute", "There's no microphone Windows can mute"), 3);
            return;
        }
        Hub.Island.ShowToolBanner(new Banner("", mute ? Ui.Red : Ui.Green, mute ? "Muted" : "Unmuted", ""), 1.5);
        Update();
    }

    /// <summary>Brings the call's window forward and presses the app's own keys for leaving.</summary>
    void Leave()
    {
        if (current is not { } call || call.app.Leave is not { } keys) return;
        var window = CallWindow(call.app);
        if (window == IntPtr.Zero) return;
        Native.BringForward(window);
        var wait = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(150) };
        wait.Tick += (_, _) =>
        {
            wait.Stop();
            if (Native.GetForegroundWindow() == window) Native.Chord(keys);
        };
        wait.Start();
    }

    /// <summary>The app's meeting window where it has one by name, else its frontmost visible window.</summary>
    static IntPtr CallWindow(CallApp app)
    {
        var ids = new HashSet<uint>(app.Processes.SelectMany(n =>
        {
            try { return Process.GetProcessesByName(n).Select(p => (uint)p.Id).ToArray(); }
            catch { return Array.Empty<uint>(); }
        }));
        IntPtr meeting = IntPtr.Zero, first = IntPtr.Zero;
        EnumWindows((hwnd, _) =>
        {
            if (!IsWindowVisible(hwnd)) return true;
            GetWindowThreadProcessId(hwnd, out var pid);
            if (!ids.Contains(pid)) return true;
            if (first == IntPtr.Zero) first = hwnd;
            if (app.MeetingClass is not null)
            {
                var name = new StringBuilder(64);
                Native.GetClassName(hwnd, name, name.Capacity);
                if (name.ToString() == app.MeetingClass) { meeting = hwnd; return false; }
            }
            return true;
        }, IntPtr.Zero);
        return meeting != IntPtr.Zero ? meeting : first;
    }

    /// <summary>
    /// The apps using the microphone right now, by the names Windows records them under (a packaged app's name, or a
    /// program's path): the same records the privacy icon in the taskbar comes from.
    /// </summary>
    static List<string> MicrophoneUsers()
    {
        var found = new List<string>();
        try
        {
            using var store = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone");
            if (store is null) return found;
            Collect(store, found);
            using var programs = store.OpenSubKey("NonPackaged");
            if (programs is not null) Collect(programs, found);
        }
        catch { }
        return found;
    }

    static void Collect(RegistryKey parent, List<string> found)
    {
        foreach (var name in parent.GetSubKeyNames())
        {
            if (name == "NonPackaged") continue;
            using var app = parent.OpenSubKey(name);
            if (app?.GetValue("LastUsedTimeStart") is long start && start > 0 && app.GetValue("LastUsedTimeStop") is long stop && stop == 0)
                found.Add(name);
        }
    }

    // MARK: The default microphone

    /// <summary>The default microphones for calls and for everything else, usually the same one.</summary>
    static List<MMDevice> Microphones()
    {
        var list = new List<MMDevice>();
        try
        {
            using var devices = new MMDeviceEnumerator();
            foreach (var role in new[] { Role.Communications, Role.Console })
            {
                try
                {
                    var device = devices.GetDefaultAudioEndpoint(DataFlow.Capture, role);
                    if (list.All(d => d.ID != device.ID)) list.Add(device);
                }
                catch { }
            }
        }
        catch { }
        return list;
    }

    public static bool InputMuted()
    {
        var mics = Microphones();
        try { return mics.Count > 0 && mics[0].AudioEndpointVolume.Mute; }
        catch { return false; }
        finally { foreach (var m in mics) m.Dispose(); }
    }

    static bool SetInputMuted(bool mute)
    {
        var mics = Microphones();
        var done = false;
        foreach (var m in mics)
        {
            try
            {
                m.AudioEndpointVolume.Mute = mute;
                done = true;
            }
            catch { }
            m.Dispose();
        }
        return done;
    }

    delegate bool EnumProc(IntPtr hwnd, IntPtr data);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc proc, IntPtr data);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint process);
}
