using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Shapes;
using Isola.Services;

namespace Isola;

/// <summary>
/// The Ring, as on the Mac: a circle of Isola's tools around the pointer (Ctrl+Alt+Space). Click one, or press its
/// number; Escape or a click anywhere else puts it away. The tools spring out round the ring in turn, and going away
/// they fold back into the middle as the disc shrinks and fades, while a chosen tool swells and fades where it was.
/// </summary>
sealed class RingWindow : Window
{
    const double Size = 300, Disc = 270, Button = 46, Hovered = 54, Radius = 98, Folded = 30;
    /// <summary>How long the Ring takes to go away.</summary>
    const double Vanish = 0.26;

    sealed record Item(int Id, string Title, string? Glyph, Color Tint, Func<FrameworkElement>? Icon, Action<IntPtr> Perform);

    static RingWindow? current;

    public static void Toggle()
    {
        if (current is not null) current.Hide(null);
        else
        {
            current = new RingWindow(Native.GetForegroundWindow());
            current.Show();
        }
    }

    static readonly Color Pink = Ui.Rgb(255, 55, 95), Indigo = Ui.Rgb(94, 92, 230);

    static readonly Item[] Items =
    {
        new(1, "Capture", "", Ui.Blue, null, _ => Capture.Markup()),
        new(2, "Copy Text", Ui.Font, Ui.Teal, null, _ => Capture.Text()),
        new(3, "Dictate", "", Pink, null, _ => Dictation.Shared.Toggle()),
        new(4, "Colour", Ui.Color, Ui.Orange, null, _ => Tools.PickColour()),
        new(5, "File Tray", Ui.Folder, Indigo, null, _ => Hub.Island.OpenTab(IslandTab.Tray)),
        new(6, "Clipboard", Ui.Paste, Ui.Mint, null, _ => Hub.Island.OpenTab(IslandTab.Clipboard)),
        new(7, "Left Half", null, Ui.Purple, () => Tools.ScreenIcon(20, 0, 0.5), front => WindowSnap.Snap(WindowSnap.Spot.Left, front)),
        new(8, "Right Half", null, Ui.Purple, () => Tools.ScreenIcon(20, 0.5, 0.5), front => WindowSnap.Snap(WindowSnap.Spot.Right, front)),
    };

    /// <summary>The window that was in front, for snapping to act on it rather than on the Ring.</summary>
    readonly IntPtr front;
    readonly Canvas canvas = new() { Width = Size, Height = Size };
    readonly Ellipse disc;
    readonly ScaleTransform discScale = new(0.6, 0.6, Size / 2, Size / 2);
    readonly StackPanel centre = new() { Width = 92, IsHitTestVisible = false };
    readonly ScaleTransform centreScale = new(0.8, 0.8, 46, 17);
    readonly TextBlock centreTitle, centreHint;
    readonly List<(Item item, Grid holder, ScaleTransform scale, ScaleTransform hover, TranslateTransform offset, DropShadowEffect glow)> buttons = new();
    bool hiding;

    RingWindow(IntPtr front)
    {
        this.front = front;
        WindowStyle = WindowStyle.None;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        ResizeMode = ResizeMode.NoResize;
        ShowInTaskbar = false;
        Topmost = true;
        Width = Size;
        Height = Size;
        UseLayoutRounding = true;

        disc = new Ellipse
        {
            Width = Disc, Height = Disc, Fill = Ui.Brush(Ui.Rgb(28, 28, 30, 214)), Stroke = Ui.White(0.18), StrokeThickness = 1,
            Effect = new DropShadowEffect { BlurRadius = 36, ShadowDepth = 6, Direction = 270, Opacity = 0.35 },
            RenderTransform = discScale, Opacity = 0,
        };
        discScale.CenterX = Disc / 2;
        discScale.CenterY = Disc / 2;
        Canvas.SetLeft(disc, (Size - Disc) / 2);
        Canvas.SetTop(disc, (Size - Disc) / 2);
        canvas.Children.Add(disc);

        centreTitle = Ui.Label("Isola", 13, FontWeights.SemiBold);
        centreTitle.HorizontalAlignment = HorizontalAlignment.Center;
        centreHint = Ui.Label("Pick a tool", 10, FontWeights.Normal, 0.55);
        centreHint.HorizontalAlignment = HorizontalAlignment.Center;
        centreHint.Margin = new Thickness(0, 2, 0, 0);
        centre.Children.Add(centreTitle);
        centre.Children.Add(centreHint);
        centre.RenderTransform = centreScale;
        centre.Opacity = 0;
        Canvas.SetLeft(centre, (Size - 92) / 2);
        Canvas.SetTop(centre, Size / 2 - 17);
        canvas.Children.Add(centre);

        foreach (var item in Items) AddButton(item);
        Content = canvas;

        SourceInitialized += (_, _) => Place();
        Loaded += (_, _) =>
        {
            Place();
            Appear();
            Activate();
            // Windows may keep the focus where it was; then it is taken as a shortcut's window may, so the number
            // keys, Escape and a click elsewhere work.
            if (!IsActive) Native.BringForward(new WindowInteropHelper(this).Handle);
            Focus();
        };
        DpiChanged += (_, _) => Place();
        // A click anywhere else takes the focus from it, and puts it away.
        Deactivated += (_, _) => Hide(null);
        KeyDown += (_, e) =>
        {
            // With Alt still held from the shortcut, the key comes as a system key.
            var key = e.Key == Key.System ? e.SystemKey : e.Key;
            e.Handled = true;
            if (key == Key.Escape) { Hide(null); return; }
            var digit = key is >= Key.D1 and <= Key.D9 ? key - Key.D0 : key is >= Key.NumPad1 and <= Key.NumPad9 ? key - Key.NumPad0 : 0;
            foreach (var b in buttons)
                if (b.item.Id == digit) { Hide(b.item); return; }
        };
    }

    void AddButton(Item item)
    {
        var face = new Ellipse
        {
            Width = Button, Height = Button,
            Fill = new LinearGradientBrush(Lighter(item.Tint), item.Tint, 90),
        };
        var glow = new DropShadowEffect { Color = item.Tint, BlurRadius = 6, ShadowDepth = 0, Opacity = 0.5 };
        face.Effect = glow;
        FrameworkElement icon = item.Icon?.Invoke() ?? Ui.Glyph(item.Glyph ?? "", 18);
        icon.IsHitTestVisible = false;
        icon.HorizontalAlignment = HorizontalAlignment.Center;
        icon.VerticalAlignment = VerticalAlignment.Center;
        var holder = new Grid { Width = Button, Height = Button, Cursor = Cursors.Hand, Background = Brushes.Transparent, Opacity = 0 };
        holder.Children.Add(face);
        holder.Children.Add(icon);
        var scale = new ScaleTransform(0.5, 0.5, Button / 2, Button / 2);
        var hover = new ScaleTransform(1, 1, Button / 2, Button / 2);
        var (x, y) = At(item, Folded);
        var offset = new TranslateTransform(x, y);
        holder.RenderTransform = new TransformGroup { Children = { scale, hover, offset } };
        Canvas.SetLeft(holder, (Size - Button) / 2);
        Canvas.SetTop(holder, (Size - Button) / 2);
        holder.MouseEnter += (_, _) => Hover(item, true);
        holder.MouseLeave += (_, _) => Hover(item, false);
        holder.MouseLeftButtonUp += (_, e) =>
        {
            e.Handled = true;
            Hide(item);
        };
        buttons.Add((item, holder, scale, hover, offset, glow));
        canvas.Children.Add(holder);
    }

    /// <summary>Where ITEM sits at a distance from the middle: the first at the top, then clockwise.</summary>
    static (double x, double y) At(Item item, double radius)
    {
        var angle = (item.Id - 1) / (double)Items.Length * 2 * Math.PI - Math.PI / 2;
        return (Math.Cos(angle) * radius, Math.Sin(angle) * radius);
    }

    static Color Lighter(Color c) => Color.FromRgb((byte)(c.R + (255 - c.R) * 0.25), (byte)(c.G + (255 - c.G) * 0.25), (byte)(c.B + (255 - c.B) * 0.25));

    void Hover(Item item, bool inside)
    {
        if (hiding) return;
        foreach (var b in buttons)
            if (b.item == item)
            {
                var to = inside ? Hovered / Button : 1;
                var spring = new BackEase { Amplitude = 0.4, EasingMode = EasingMode.EaseOut };
                b.hover.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(to, TimeSpan.FromMilliseconds(250)) { EasingFunction = spring });
                b.hover.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(to, TimeSpan.FromMilliseconds(250)) { EasingFunction = spring });
                b.glow.BeginAnimation(DropShadowEffect.BlurRadiusProperty, new DoubleAnimation(inside ? 16 : 6, TimeSpan.FromMilliseconds(200)));
            }
        centreTitle.Text = inside ? item.Title : "Isola";
        centreHint.Text = inside ? $"Press {item.Id}" : "Pick a tool";
    }

    /// <summary>Centred on the pointer, kept inside its screen's work area, measured in that screen's pixels.</summary>
    void Place()
    {
        var hwnd = new WindowInteropHelper(this).Handle;
        if (hwnd == IntPtr.Zero) return;
        Native.GetCursorPos(out var pointer);
        var monitor = MonitorFromPoint(pointer, 2 /* MONITOR_DEFAULTTONEAREST */);
        var info = new Native.MONITORINFO { cbSize = Marshal.SizeOf<Native.MONITORINFO>() };
        Native.GetMonitorInfo(monitor, ref info);
        var scale = GetDpiForMonitor(monitor, 0, out var dpi, out _) == 0 ? dpi / 96.0 : 1;
        var side = (int)Math.Round(Size * scale);
        var area = info.rcWork;
        var x = Math.Clamp(pointer.X - side / 2, area.Left, Math.Max(area.Left, area.Right - side));
        var y = Math.Clamp(pointer.Y - side / 2, area.Top, Math.Max(area.Top, area.Bottom - side));
        Native.SetWindowPos(hwnd, Native.HWND_TOPMOST, x, y, side, side, 0);
    }

    void Appear()
    {
        var spring = new BackEase { Amplitude = 0.3, EasingMode = EasingMode.EaseOut };
        Animate(discScale, 1, 340, spring);
        disc.BeginAnimation(OpacityProperty, new DoubleAnimation(1, TimeSpan.FromMilliseconds(200)));
        Animate(centreScale, 1, 250, new CubicEase { EasingMode = EasingMode.EaseOut });
        centre.BeginAnimation(OpacityProperty, new DoubleAnimation(1, TimeSpan.FromMilliseconds(250)));
        // Out in order round the ring.
        for (var i = 0; i < buttons.Count; i++)
        {
            var b = buttons[i];
            var delay = TimeSpan.FromSeconds(i * 0.015);
            var ease = new BackEase { Amplitude = 0.45, EasingMode = EasingMode.EaseOut };
            var (x, y) = At(b.item, Radius);
            Animate(b.scale, 1, 320, ease, delay);
            b.offset.BeginAnimation(TranslateTransform.XProperty, new DoubleAnimation(x, TimeSpan.FromMilliseconds(320)) { EasingFunction = ease, BeginTime = delay });
            b.offset.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(y, TimeSpan.FromMilliseconds(320)) { EasingFunction = ease, BeginTime = delay });
            b.holder.BeginAnimation(OpacityProperty, new DoubleAnimation(1, TimeSpan.FromMilliseconds(160)) { BeginTime = delay });
        }
    }

    /// <summary>Puts the Ring away, and then does CHOSEN, if a tool was picked.</summary>
    void Hide(Item? chosen)
    {
        if (hiding) return;
        hiding = true;
        if (current == this) current = null;
        IsHitTestVisible = false;
        var easeIn = new CubicEase { EasingMode = EasingMode.EaseIn };
        Animate(discScale, chosen is null ? 0.6 : 0.85, 200, easeIn);
        disc.BeginAnimation(OpacityProperty, new DoubleAnimation(0, TimeSpan.FromMilliseconds(200)) { EasingFunction = easeIn });
        Animate(centreScale, 0.8, 120, easeIn);
        centre.BeginAnimation(OpacityProperty, new DoubleAnimation(0, TimeSpan.FromMilliseconds(120)));
        // Back in the other way round, quicker; the chosen one stays where it was, swelling as it fades.
        for (var i = 0; i < buttons.Count; i++)
        {
            var b = buttons[i];
            if (b.item == chosen)
            {
                Animate(b.scale, 1.35, 220, easeIn);
                b.holder.BeginAnimation(OpacityProperty, new DoubleAnimation(0, TimeSpan.FromMilliseconds(220)) { EasingFunction = easeIn });
                continue;
            }
            var delay = TimeSpan.FromSeconds((buttons.Count - 1 - i) * 0.012);
            var (x, y) = At(b.item, Folded);
            Animate(b.scale, 0.5, 170, easeIn, delay);
            b.offset.BeginAnimation(TranslateTransform.XProperty, new DoubleAnimation(x, TimeSpan.FromMilliseconds(170)) { EasingFunction = easeIn, BeginTime = delay });
            b.offset.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(y, TimeSpan.FromMilliseconds(170)) { EasingFunction = easeIn, BeginTime = delay });
            b.holder.BeginAnimation(OpacityProperty, new DoubleAnimation(0, TimeSpan.FromMilliseconds(170)) { EasingFunction = easeIn, BeginTime = delay });
        }
        Tools.After(Vanish, () =>
        {
            Close();
            if (chosen is null) return;
            // The window that was in front goes back in front, for snapping and for dictation to type into; then
            // the tool, with the Ring gone so it isn't in the picture.
            if (front != IntPtr.Zero) Native.SetForegroundWindow(front);
            Tools.After(0.04, () => chosen.Perform(front));
        });
    }

    static void Animate(ScaleTransform t, double to, double ms, IEasingFunction ease, TimeSpan? delay = null)
    {
        t.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(to, TimeSpan.FromMilliseconds(ms)) { EasingFunction = ease, BeginTime = delay ?? TimeSpan.Zero });
        t.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(to, TimeSpan.FromMilliseconds(ms)) { EasingFunction = ease, BeginTime = delay ?? TimeSpan.Zero });
    }

    [DllImport("user32.dll")] static extern IntPtr MonitorFromPoint(Native.POINT point, uint flags);
    [DllImport("shcore.dll")] static extern int GetDpiForMonitor(IntPtr monitor, int type, out uint dpiX, out uint dpiY);
}
