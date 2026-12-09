using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using Isola.Services;

namespace Isola;

/// <summary>
/// Capturing part of the screen, as on the Mac: drawn on in the markup window (Ctrl+Alt+Shift+S), or read for its
/// text, which is copied (Ctrl+Alt+Shift+T). The screen freezes under a crosshair: drag over an area, or click a
/// window to take just that window. Escape or a right-click cancels.
/// </summary>
static class Capture
{
    public static void Markup() => Area(image => new MarkupWindow(image).Show());

    public static void Text() => Area(Ocr.CopyText);

    static List<CaptureOverlay>? overlays;

    /// <summary>Lets the user pick an area or a window and hands back its picture, unless cancelled.</summary>
    public static void Area(Action<BitmapSource> then)
    {
        if (overlays is not null) return;
        var shot = Screenshot(out var origin);
        if (shot is null)
        {
            Hub.Island.ShowToolBanner(new Banner("", Ui.Orange, "Couldn't capture the screen", ""), 3);
            return;
        }
        var windows = Windows();
        overlays = new List<CaptureOverlay>();
        void Done(Int32Rect? picked)
        {
            if (overlays is null) return;
            foreach (var o in overlays) o.Close();
            overlays = null;
            if (picked is not { } r) return;
            // From the whole screen's picture, only what was picked (and never past its edges).
            var x = Math.Max(r.X - origin.X, 0);
            var y = Math.Max(r.Y - origin.Y, 0);
            var w = Math.Min(r.Width, shot.PixelWidth - x);
            var h = Math.Min(r.Height, shot.PixelHeight - y);
            if (w < 2 || h < 2) return;
            var part = new WriteableBitmap(new FormatConvertedBitmap(new CroppedBitmap(shot, new Int32Rect(x, y, w, h)), PixelFormats.Bgra32, null, 0));
            part.Freeze();
            then(part);
        }
        foreach (var monitor in Monitors())
            overlays.Add(new CaptureOverlay(shot, origin, monitor, windows, Done));
        foreach (var o in overlays) o.Show();
        // The one under the pointer takes the keyboard, for Escape.
        Native.GetCursorPos(out var pointer);
        (overlays.FirstOrDefault(o => o.Contains(pointer)) ?? overlays.FirstOrDefault())?.Activate();
    }

    /// <summary>Every screen at once, in pixels, and where its top left corner is (it can be left of or above zero).</summary>
    static BitmapSource? Screenshot(out Int32Point origin)
    {
        int x = Native.GetSystemMetrics(76), y = Native.GetSystemMetrics(77);
        int w = Native.GetSystemMetrics(78), h = Native.GetSystemMetrics(79);
        origin = new Int32Point(x, y);
        IntPtr screen = IntPtr.Zero, memory = IntPtr.Zero, bitmap = IntPtr.Zero;
        try
        {
            screen = GetDC(IntPtr.Zero);
            memory = CreateCompatibleDC(screen);
            bitmap = CreateCompatibleBitmap(screen, w, h);
            var old = SelectObject(memory, bitmap);
            const int SRCCOPY = 0x00CC0020, CAPTUREBLT = 0x40000000;
            BitBlt(memory, 0, 0, w, h, screen, x, y, SRCCOPY | CAPTUREBLT);
            SelectObject(memory, old);
            var source = Imaging.CreateBitmapSourceFromHBitmap(bitmap, IntPtr.Zero, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions());
            source.Freeze();
            return source;
        }
        catch
        {
            return null;
        }
        finally
        {
            if (bitmap != IntPtr.Zero) Native.DeleteObject(bitmap);
            if (memory != IntPtr.Zero) DeleteDC(memory);
            if (screen != IntPtr.Zero) ReleaseDC(IntPtr.Zero, screen);
        }
    }

    static List<Native.RECT> Monitors()
    {
        var list = new List<Native.RECT>();
        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, (monitor, _, _, _) =>
        {
            var info = new Native.MONITORINFO { cbSize = Marshal.SizeOf<Native.MONITORINFO>() };
            if (Native.GetMonitorInfo(monitor, ref info)) list.Add(info.rcMonitor);
            return true;
        }, IntPtr.Zero);
        return list;
    }

    /// <summary>The windows on screen, front to back, by the frame you see: the ones a click can take.</summary>
    static List<Native.RECT> Windows()
    {
        var list = new List<Native.RECT>();
        var me = (uint)Environment.ProcessId;
        EnumWindows((hwnd, _) =>
        {
            if (!IsWindowVisible(hwnd) || Native.IsIconic(hwnd)) return true;
            GetWindowThreadProcessId(hwnd, out var pid);
            if (pid == me) return true;
            if (DwmGetWindowAttribute(hwnd, 14 /* DWMWA_CLOAKED */, out int cloaked, sizeof(int)) == 0 && cloaked != 0) return true;
            if (DwmGetWindowAttribute(hwnd, 9 /* DWMWA_EXTENDED_FRAME_BOUNDS */, out Native.RECT frame, Marshal.SizeOf<Native.RECT>()) != 0
                && !Native.GetWindowRect(hwnd, out frame)) return true;
            if (frame.Right - frame.Left < 40 || frame.Bottom - frame.Top < 30) return true;
            list.Add(frame);
            return true;
        }, IntPtr.Zero);
        return list;
    }

    public readonly record struct Int32Point(int X, int Y);

    delegate bool MonitorProc(IntPtr monitor, IntPtr dc, IntPtr rect, IntPtr data);
    delegate bool WindowProc(IntPtr hwnd, IntPtr data);
    [DllImport("user32.dll")] static extern bool EnumDisplayMonitors(IntPtr dc, IntPtr clip, MonitorProc proc, IntPtr data);
    [DllImport("user32.dll")] static extern bool EnumWindows(WindowProc proc, IntPtr data);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint process);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr hwnd, int attribute, out int value, int size);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr hwnd, int attribute, out Native.RECT value, int size);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr hwnd);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr hwnd, IntPtr dc);
    [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
    [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleBitmap(IntPtr dc, int w, int h);
    [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr obj);
    [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
    [DllImport("gdi32.dll")] static extern bool BitBlt(IntPtr dest, int x, int y, int w, int h, IntPtr src, int sx, int sy, int op);
}

/// <summary>
/// One screen, frozen, under the capture crosshair: the area being dragged stays bright, the rest dims, and the
/// window under the pointer lights up until a drag starts.
/// </summary>
sealed class CaptureOverlay : Window
{
    readonly Native.RECT monitor;
    readonly List<Native.RECT> windows;
    readonly Action<Int32Rect?> done;
    readonly Canvas canvas = new();
    readonly Path dim = new() { Fill = Ui.Black(0.42), IsHitTestVisible = false };
    readonly Rectangle selection = new()
    {
        Stroke = Brushes.White, StrokeThickness = 1.5, IsHitTestVisible = false, Visibility = Visibility.Collapsed,
        Effect = new DropShadowEffect { BlurRadius = 6, ShadowDepth = 0, Opacity = 0.6 },
    };
    readonly Rectangle highlight = new()
    {
        Stroke = Ui.Brush(Ui.Blue), StrokeThickness = 2, Fill = Ui.Brush(Ui.Rgb(10, 132, 255, 40)), RadiusX = 6, RadiusY = 6,
        IsHitTestVisible = false, Visibility = Visibility.Collapsed,
    };
    readonly TextBlock sizeText = new() { FontFamily = Ui.Mono, FontSize = 11, Foreground = Brushes.White };
    readonly Border sizeLabel;
    Point? start;
    bool dragging;
    Native.RECT? hovered;

    public CaptureOverlay(BitmapSource shot, Capture.Int32Point origin, Native.RECT monitor, List<Native.RECT> windows, Action<Int32Rect?> done)
    {
        this.monitor = monitor;
        this.windows = windows;
        this.done = done;
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.NoResize;
        ShowInTaskbar = false;
        Topmost = true;
        Background = Brushes.Black;
        Cursor = Cursors.Cross;
        UseLayoutRounding = true;

        var part = new Int32Rect(monitor.Left - origin.X, monitor.Top - origin.Y, monitor.Right - monitor.Left, monitor.Bottom - monitor.Top);
        var frozen = new Image { Source = new CroppedBitmap(shot, part), Stretch = Stretch.Fill };
        RenderOptions.SetBitmapScalingMode(frozen, BitmapScalingMode.HighQuality);
        sizeLabel = Ui.Capsule(new Border
        {
            Child = sizeText, Background = Ui.Black(0.7), Padding = new Thickness(8, 3, 8, 3), Height = 22,
            Visibility = Visibility.Collapsed, IsHitTestVisible = false,
        });
        var hint = Ui.Capsule(new Border
        {
            Background = Ui.Black(0.7), Padding = new Thickness(14, 0, 14, 0), Height = 32, IsHitTestVisible = false,
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 28, 0, 0),
            Child = Ui.Label("Drag over an area, or click a window. Esc cancels.", 12.5, FontWeights.SemiBold, 0.95),
        });
        hint.Child.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center);
        canvas.Children.Add(dim);
        canvas.Children.Add(highlight);
        canvas.Children.Add(selection);
        canvas.Children.Add(sizeLabel);
        var root = new Grid();
        root.Children.Add(frozen);
        root.Children.Add(canvas);
        root.Children.Add(hint);
        Content = root;

        // Placed by pixels, over exactly its screen, whatever that screen's scale.
        SourceInitialized += (_, _) => Cover();
        Loaded += (_, _) => { Cover(); Dim(null); };
        DpiChanged += (_, _) => Cover();
        SizeChanged += (_, _) => Dim(null);

        MouseMove += (_, e) => Moved(e.GetPosition(canvas), e.LeftButton == MouseButtonState.Pressed);
        MouseLeftButtonDown += (_, e) =>
        {
            start = e.GetPosition(canvas);
            dragging = false;
            CaptureMouse();
        };
        MouseLeftButtonUp += (_, e) =>
        {
            ReleaseMouseCapture();
            if (start is not { } from) return;
            var to = e.GetPosition(canvas);
            start = null;
            if (dragging)
            {
                var picked = ToPixels(new Rect(from, to));
                if (picked.Width >= 2 && picked.Height >= 2) done(picked);
                return;
            }
            // A click: the window under it, or the whole screen when there's none.
            var r = hovered ?? monitor;
            done(new Int32Rect(r.Left, r.Top, r.Right - r.Left, r.Bottom - r.Top));
        };
        MouseRightButtonUp += (_, _) => done(null);
        KeyDown += (_, e) => { if (e.Key == Key.Escape) done(null); };
    }

    public bool Contains(Native.POINT p) => p.X >= monitor.Left && p.X < monitor.Right && p.Y >= monitor.Top && p.Y < monitor.Bottom;

    void Cover()
    {
        var hwnd = new WindowInteropHelper(this).Handle;
        if (hwnd == IntPtr.Zero) return;
        Native.SetWindowPos(hwnd, Native.HWND_TOPMOST, monitor.Left, monitor.Top, monitor.Right - monitor.Left, monitor.Bottom - monitor.Top, 0);
    }

    /// <summary>Pixels per unit of this window's layout, across and down.</summary>
    (double x, double y) Scale() => (
        (monitor.Right - monitor.Left) / Math.Max(canvas.ActualWidth, 1),
        (monitor.Bottom - monitor.Top) / Math.Max(canvas.ActualHeight, 1));

    Int32Rect ToPixels(Rect r)
    {
        var (sx, sy) = Scale();
        int x = (int)Math.Round(r.X * sx), y = (int)Math.Round(r.Y * sy);
        return new Int32Rect(monitor.Left + x, monitor.Top + y, (int)Math.Round(r.Right * sx) - x, (int)Math.Round(r.Bottom * sy) - y);
    }

    Rect FromPixels(Native.RECT r)
    {
        var (sx, sy) = Scale();
        var left = Math.Max(r.Left, monitor.Left) - monitor.Left;
        var top = Math.Max(r.Top, monitor.Top) - monitor.Top;
        var right = Math.Min(r.Right, monitor.Right) - monitor.Left;
        var bottom = Math.Min(r.Bottom, monitor.Bottom) - monitor.Top;
        return new Rect(left / sx, top / sy, Math.Max(right - left, 0) / sx, Math.Max(bottom - top, 0) / sy);
    }

    void Moved(Point p, bool pressed)
    {
        if (pressed && start is { } from)
        {
            if (!dragging && (p - from).Length < 4) return;
            dragging = true;
            highlight.Visibility = Visibility.Collapsed;
            var r = new Rect(from, p);
            selection.Visibility = Visibility.Visible;
            Canvas.SetLeft(selection, r.X);
            Canvas.SetTop(selection, r.Y);
            selection.Width = r.Width;
            selection.Height = r.Height;
            var pixels = ToPixels(r);
            sizeText.Text = $"{pixels.Width} × {pixels.Height}";
            sizeLabel.Visibility = Visibility.Visible;
            // Under the area, or inside it when there's no room below.
            Canvas.SetLeft(sizeLabel, r.X);
            Canvas.SetTop(sizeLabel, r.Bottom + 30 > canvas.ActualHeight ? r.Bottom - 30 : r.Bottom + 8);
            Dim(r);
            return;
        }
        // Not dragging: the window under the pointer lights up, in front of the ones behind it.
        var (sx, sy) = Scale();
        int px = monitor.Left + (int)(p.X * sx), py = monitor.Top + (int)(p.Y * sy);
        hovered = null;
        foreach (var w in windows)
            if (px >= w.Left && px < w.Right && py >= w.Top && py < w.Bottom) { hovered = w; break; }
        if (hovered is { } found)
        {
            var r = FromPixels(found);
            highlight.Visibility = Visibility.Visible;
            Canvas.SetLeft(highlight, r.X);
            Canvas.SetTop(highlight, r.Y);
            highlight.Width = r.Width;
            highlight.Height = r.Height;
            Dim(r);
        }
        else
        {
            highlight.Visibility = Visibility.Collapsed;
            Dim(null);
        }
    }

    /// <summary>Dims everything but CLEAR.</summary>
    void Dim(Rect? clear)
    {
        var all = new RectangleGeometry(new Rect(0, 0, canvas.ActualWidth, canvas.ActualHeight));
        dim.Data = clear is { } c ? new CombinedGeometry(GeometryCombineMode.Exclude, all, new RectangleGeometry(c)) : all;
    }
}
