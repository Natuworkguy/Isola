using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using Isola.Services;
using Isola.Views;

namespace Isola;

/// <summary>
/// The keyboard shortcuts of Isola's tools, all with Ctrl and Alt like Ctrl+Alt+A for the island, as on the Mac: the
/// Ring, capturing the screen or the text on it, dictation, muting a call, and snapping windows. Each tool can be
/// turned off in Settings, and then its keys are left free for other apps.
/// </summary>
static class Tools
{
    public enum Shortcut
    {
        Ring = 10, Capture, CaptureText, Dictate, Mute,
        SnapLeft, SnapRight, SnapTop, SnapBottom, Maximize, Center,
        TopLeft, TopRight, BottomLeft, BottomRight, ThirdLeft, ThirdCenter, ThirdRight,
    }

    static uint Key(Shortcut s) => s switch
    {
        Shortcut.Ring => 0x20,
        Shortcut.Capture => 'S',
        Shortcut.CaptureText => 'T',
        Shortcut.Dictate => 'D',
        Shortcut.Mute => 'M',
        Shortcut.SnapLeft => 0x25,
        Shortcut.SnapRight => 0x27,
        Shortcut.SnapTop => 0x26,
        Shortcut.SnapBottom => 0x28,
        Shortcut.Maximize => 0x0D,
        Shortcut.Center => 'C',
        Shortcut.TopLeft => 'U',
        Shortcut.TopRight => 'I',
        Shortcut.BottomLeft => 'J',
        Shortcut.BottomRight => 'K',
        Shortcut.ThirdLeft => 'D',
        Shortcut.ThirdCenter => 'F',
        _ => 'G',
    };

    /// <summary>Capturing, dictation and muting add Shift, so Ctrl+Alt+D and the like stay with window thirds.</summary>
    static bool Shifted(Shortcut s) => s is Shortcut.Capture or Shortcut.CaptureText or Shortcut.Dictate or Shortcut.Mute;

    /// <summary>The keys, as Settings and the Tools tab show them.</summary>
    public static string Label(Shortcut s)
    {
        var key = s switch
        {
            Shortcut.Ring => "Space",
            Shortcut.SnapLeft => "←",
            Shortcut.SnapRight => "→",
            Shortcut.SnapTop => "↑",
            Shortcut.SnapBottom => "↓",
            Shortcut.Maximize => "Enter",
            _ => ((char)Key(s)).ToString(),
        };
        return "Ctrl+Alt+" + (Shifted(s) ? "Shift+" : "") + key;
    }

    /// <summary>Whether the tool behind the shortcut is switched on.</summary>
    static bool On(Shortcut s)
    {
        var settings = Settings.Current;
        return s switch
        {
            Shortcut.Ring => settings.ToolRing,
            Shortcut.Capture => settings.ToolCapture,
            Shortcut.CaptureText => settings.ToolCaptureText,
            Shortcut.Dictate => settings.ToolDictate,
            Shortcut.Mute => settings.LiveCalls,
            _ => settings.ToolSnap,
        };
    }

    public static void Perform(Shortcut s)
    {
        switch (s)
        {
            case Shortcut.Ring: RingWindow.Toggle(); break;
            case Shortcut.Capture: Capture.Markup(); break;
            case Shortcut.CaptureText: Capture.Text(); break;
            case Shortcut.Dictate: Dictation.Shared.Toggle(); break;
            case Shortcut.Mute: CallControls.Shared.ToggleMute(); break;
            case Shortcut.SnapLeft: WindowSnap.Snap(WindowSnap.Spot.Left); break;
            case Shortcut.SnapRight: WindowSnap.Snap(WindowSnap.Spot.Right); break;
            case Shortcut.SnapTop: WindowSnap.Snap(WindowSnap.Spot.Top); break;
            case Shortcut.SnapBottom: WindowSnap.Snap(WindowSnap.Spot.Bottom); break;
            case Shortcut.Maximize: WindowSnap.Snap(WindowSnap.Spot.Maximize); break;
            case Shortcut.Center: WindowSnap.Snap(WindowSnap.Spot.Center); break;
            case Shortcut.TopLeft: WindowSnap.Snap(WindowSnap.Spot.TopLeft); break;
            case Shortcut.TopRight: WindowSnap.Snap(WindowSnap.Spot.TopRight); break;
            case Shortcut.BottomLeft: WindowSnap.Snap(WindowSnap.Spot.BottomLeft); break;
            case Shortcut.BottomRight: WindowSnap.Snap(WindowSnap.Spot.BottomRight); break;
            case Shortcut.ThirdLeft: WindowSnap.Snap(WindowSnap.Spot.ThirdLeft); break;
            case Shortcut.ThirdCenter: WindowSnap.Snap(WindowSnap.Spot.ThirdCenter); break;
            case Shortcut.ThirdRight: WindowSnap.Snap(WindowSnap.Spot.ThirdRight); break;
        }
    }

    static HwndSource? window;
    static readonly HashSet<Shortcut> registered = new();

    /// <summary>Registers the shortcuts of the tools that are on, and again whenever the settings change.</summary>
    public static void Start()
    {
        if (window is not null) return;
        // A window that is never shown, only there to receive the shortcuts.
        window = new HwndSource(new HwndSourceParameters("Isola Tools") { ParentWindow = new IntPtr(-3) /* HWND_MESSAGE */, Width = 0, Height = 0 });
        window.AddHook(Hook);
        Settings.Changed += Apply;
        Apply();
    }

    static void Apply()
    {
        if (window is null) return;
        const uint alt = 0x1, control = 0x2, shift = 0x4, noRepeat = 0x4000;
        foreach (Shortcut s in Enum.GetValues(typeof(Shortcut)))
        {
            var on = On(s);
            if (on && !registered.Contains(s))
            {
                if (Native.RegisterHotKey(window.Handle, (int)s, control | alt | (Shifted(s) ? shift : 0) | noRepeat, Key(s)))
                    registered.Add(s);
            }
            else if (!on && registered.Remove(s))
                Native.UnregisterHotKey(window.Handle, (int)s);
        }
    }

    static IntPtr Hook(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (msg == Native.WM_HOTKEY && Enum.IsDefined(typeof(Shortcut), (int)wParam.ToInt64()))
        {
            handled = true;
            Perform((Shortcut)(int)wParam.ToInt64());
        }
        return IntPtr.Zero;
    }

    /// <summary>The colour under the pointer, picked with the eyedropper, copied as a hex code.</summary>
    public static void PickColour()
    {
        new ColorSampler(c =>
        {
            var hex = $"#{c.R:X2}{c.G:X2}{c.B:X2}";
            try { Clipboard.SetText(hex); } catch { }
            Hub.Island.ShowToolBanner(new Banner(Ui.Color, c, $"Copied {hex}", ""), 2);
        }).Show();
    }

    /// <summary>Runs THEN a moment from now: after the island or the Ring is out of the way (and out of the picture).</summary>
    public static void After(double seconds, Action then)
    {
        var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(seconds) };
        timer.Tick += (_, _) =>
        {
            timer.Stop();
            then();
        };
        timer.Start();
    }

    /// <summary>A small screen with part of it filled, for the window-snapping tools: LEFT, WIDTH of 0 to 1.</summary>
    public static FrameworkElement ScreenIcon(double size, double left, double width, Brush? brush = null)
    {
        brush ??= Brushes.White;
        double w = size, h = size * 0.72, inset = 2.2;
        var screen = new Grid { Width = w, Height = h };
        screen.Children.Add(new Border { BorderBrush = brush, BorderThickness = new Thickness(1.6), CornerRadius = new CornerRadius(2.5) });
        screen.Children.Add(new Border
        {
            Background = brush, CornerRadius = new CornerRadius(1.2), HorizontalAlignment = HorizontalAlignment.Left,
            Margin = new Thickness(inset + (w - 2 * inset) * left, inset, 0, inset), Width = Math.Max(1, (w - 2 * inset) * width),
        });
        return screen;
    }
}
