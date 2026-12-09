using System;
using System.Runtime.InteropServices;
using System.Text;

namespace Isola.Services;

/// <summary>
/// Moving the front window into a half, a quarter or a third of its screen, filling it, or centring it, from the
/// keyboard (Ctrl+Alt and an arrow, U I J K, D F G, Enter or C) or the Ring, as on the Mac.
/// </summary>
static class WindowSnap
{
    public enum Spot
    {
        Left, Right, Top, Bottom, Maximize, Center,
        TopLeft, TopRight, BottomLeft, BottomRight,
        ThirdLeft, ThirdCenter, ThirdRight,
    }

    public static string Title(Spot spot) => spot switch
    {
        Spot.Left => "Left Half",
        Spot.Right => "Right Half",
        Spot.Top => "Top Half",
        Spot.Bottom => "Bottom Half",
        Spot.Maximize => "Fill Screen",
        Spot.Center => "Centre",
        Spot.TopLeft => "Top Left",
        Spot.TopRight => "Top Right",
        Spot.BottomLeft => "Bottom Left",
        Spot.BottomRight => "Bottom Right",
        Spot.ThirdLeft => "Left Third",
        Spot.ThirdCenter => "Middle Third",
        _ => "Right Third",
    };

    /// <summary>Where SPOT is in a screen's work area (x, y, width, height in pixels, y going down).</summary>
    static (int x, int y, int w, int h) Place(Spot spot, Native.RECT area, int currentW, int currentH)
    {
        int x = area.Left, y = area.Top, w = area.Right - area.Left, h = area.Bottom - area.Top;
        int halfW = w / 2, halfH = h / 2, third = w / 3;
        return spot switch
        {
            Spot.Left => (x, y, halfW, h),
            Spot.Right => (x + halfW, y, w - halfW, h),
            Spot.Top => (x, y, w, halfH),
            Spot.Bottom => (x, y + halfH, w, h - halfH),
            Spot.Maximize => (x, y, w, h),
            Spot.Center => (x + (w - Math.Min(currentW, w)) / 2, y + (h - Math.Min(currentH, h)) / 2, Math.Min(currentW, w), Math.Min(currentH, h)),
            Spot.TopLeft => (x, y, halfW, halfH),
            Spot.TopRight => (x + halfW, y, w - halfW, halfH),
            Spot.BottomLeft => (x, y + halfH, halfW, h - halfH),
            Spot.BottomRight => (x + halfW, y + halfH, w - halfW, h - halfH),
            Spot.ThirdLeft => (x, y, third, h),
            Spot.ThirdCenter => (x + third, y, third, h),
            _ => (x + 2 * third, y, w - 2 * third, h),
        };
    }

    /// <summary>Snaps WINDOW (the front window when none is given).</summary>
    public static void Snap(Spot spot, IntPtr window = default)
    {
        var hwnd = window == IntPtr.Zero ? Native.GetForegroundWindow() : window;
        if (!Movable(hwnd)) return;
        if (IsZoomed(hwnd)) ShowWindow(hwnd, SW_RESTORE);

        var monitor = Native.MonitorFromWindow(hwnd, 2 /* MONITOR_DEFAULTTONEAREST */);
        var info = new Native.MONITORINFO { cbSize = Marshal.SizeOf<Native.MONITORINFO>() };
        if (!Native.GetMonitorInfo(monitor, ref info)) return;
        if (spot == Spot.Maximize)
        {
            // Filling the screen is Windows' own maximise: no borders, and the window remembers its size for later.
            ShowWindow(hwnd, SW_MAXIMIZE);
            return;
        }

        Native.GetWindowRect(hwnd, out var outer);
        // Windows 10 and 11 draw an invisible resizing border around most windows: the frame you see is inside the
        // window's rectangle. Placed by what you see, the gaps between snapped windows close up.
        var seen = outer;
        if (DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS, out Native.RECT frame, Marshal.SizeOf<Native.RECT>()) == 0)
            seen = frame;
        int left = seen.Left - outer.Left, top = seen.Top - outer.Top, right = outer.Right - seen.Right, bottom = outer.Bottom - seen.Bottom;

        var (x, y, w, h) = Place(spot, info.rcWork, seen.Right - seen.Left, seen.Bottom - seen.Top);
        const uint flags = Native.SWP_NOACTIVATE | 0x0004 /* SWP_NOZORDER */;
        // Moved and sized, then moved again: a window with a minimum size may have been pushed off the first time.
        var moved = Native.SetWindowPos(hwnd, IntPtr.Zero, x - left, y - top, w + left + right, h + top + bottom, flags);
        Native.SetWindowPos(hwnd, IntPtr.Zero, x - left, y - top, w + left + right, h + top + bottom, flags);
        if (!moved)
            Hub.Island.ShowToolBanner(new Banner("", Ui.Orange, "Couldn't move that window",
                "Windows keeps apps running as administrator out of reach"), 3);
    }

    /// <summary>A window of an app: not the desktop, the taskbar or Isola's own.</summary>
    static bool Movable(IntPtr hwnd)
    {
        if (hwnd == IntPtr.Zero || hwnd == Native.GetShellWindow() || hwnd == Native.GetDesktopWindow()) return false;
        GetWindowThreadProcessId(hwnd, out var process);
        if (process == (uint)Environment.ProcessId) return false;
        var name = new StringBuilder(64);
        Native.GetClassName(hwnd, name, name.Capacity);
        return name.ToString() is not ("Progman" or "WorkerW" or "Shell_TrayWnd" or "Shell_SecondaryTrayWnd");
    }

    const int SW_MAXIMIZE = 3, SW_RESTORE = 9, DWMWA_EXTENDED_FRAME_BOUNDS = 9;
    [DllImport("user32.dll")] static extern bool IsZoomed(IntPtr hwnd);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr hwnd, int command);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint process);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr hwnd, int attribute, out Native.RECT value, int size);
}
