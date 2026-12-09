using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using Isola.Services;

namespace Isola;

public enum MarkTool { Pen, Arrow, Box, Highlight, Blur, Text }

/// <summary>One thing drawn on a capture. Points are fractions of the picture (0 to 1), so it scales to any size.</summary>
sealed class Mark
{
    public MarkTool Tool;
    public Color Color;
    public List<Point> Points = new();
    public string Text = "";

    public Rect Bounds
    {
        get
        {
            if (Points.Count == 0) return Rect.Empty;
            var a = Points[0];
            var b = Points[^1];
            return new Rect(a, b);
        }
    }
}

/// <summary>
/// The window a capture opens in, as on the Mac: arrows, boxes, a pen, a highlighter, blur and text, then copy it,
/// save it, put it in the File Tray, or copy the text in it.
/// </summary>
sealed class MarkupWindow : Window
{
    static readonly Color Background_ = Ui.Rgb(30, 30, 32);
    static readonly Color[] Colors =
    {
        Ui.Red, Ui.Orange, Ui.Yellow, Ui.Green, Ui.Blue, System.Windows.Media.Colors.White, System.Windows.Media.Colors.Black,
    };
    static readonly (MarkTool tool, string glyph, string title)[] Tools =
    {
        (MarkTool.Pen, "\uE70F", "Pen"),
        (MarkTool.Arrow, "\uE72A", "Arrow"),
        (MarkTool.Box, "\uE739", "Box"),
        (MarkTool.Highlight, "\uE7E6", "Highlighter"),
        (MarkTool.Blur, "\uED1A", "Blur"),
        (MarkTool.Text, Ui.Font, "Text"),
    };

    readonly BitmapSource image;
    readonly BitmapSource blurred;
    readonly MarkupSurface surface;
    readonly Canvas overlay = new();
    readonly List<Mark> marks = new();
    readonly TextBlock status = new() { FontSize = 12, Foreground = Ui.White(0.55), VerticalAlignment = VerticalAlignment.Center };
    readonly List<(MarkTool tool, Border button)> toolButtons = new();
    readonly List<(Color color, Border swatch)> swatches = new();
    readonly Border undo;
    MarkTool tool = MarkTool.Arrow;
    Color color = Ui.Red;
    Mark? drawing;
    TextBox? typing;
    Point typingAt;

    public MarkupWindow(BitmapSource image)
    {
        this.image = image;
        blurred = Blurred(image);
        Title = "Markup";
        Background = Ui.Brush(Background_);
        Foreground = Brushes.White;
        FontFamily = Ui.Text;
        ResizeMode = ResizeMode.CanMinimize;
        SizeToContent = SizeToContent.WidthAndHeight;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        Topmost = true;
        UseLayoutRounding = true;
        using (var stream = typeof(MarkupWindow).Assembly.GetManifestResourceStream("Isola.ico"))
            if (stream is not null)
                Icon = BitmapFrame.Create(stream, BitmapCreateOptions.None, BitmapCacheOption.OnLoad);

        // Shown at most 960 by 640, never bigger than the capture itself.
        var dpi = VisualTreeHelper.GetDpi(Hub.Island).DpiScaleX;
        double w = image.PixelWidth / dpi, h = image.PixelHeight / dpi;
        var fit = Math.Min(1, Math.Min(960 / Math.Max(1, w), 640 / Math.Max(1, h)));
        var shown = new Size(Math.Max(360, w * fit), Math.Max(200, h * fit));

        surface = new MarkupSurface(image, blurred, () => drawing is null ? marks : marks.Append(drawing)) { Width = shown.Width, Height = shown.Height };
        var picture = new Grid { Width = shown.Width, Height = shown.Height };
        picture.Children.Add(surface);
        picture.Children.Add(overlay);
        var frame = new Border
        {
            Child = picture, CornerRadius = new CornerRadius(8), ClipToBounds = true, HorizontalAlignment = HorizontalAlignment.Center,
            Effect = new DropShadowEffect { BlurRadius = 16, ShadowDepth = 2, Direction = 270, Opacity = 0.35 },
        };
        // Rounded corners on the picture itself (the shadow stays outside them).
        picture.Clip = new RectangleGeometry(new Rect(0, 0, shown.Width, shown.Height), 8, 8);

        undo = Ui.Round("\uE7A7", 28, Undo, 12);
        undo.ToolTip = "Undo (Ctrl+Z)";
        var root = new StackPanel { Margin = new Thickness(16) };
        root.Children.Add(Toolbar());
        frame.Margin = new Thickness(0, 12, 0, 12);
        root.Children.Add(frame);
        root.Children.Add(Actions());
        Content = root;
        Paint();

        surface.MouseLeftButtonDown += (_, e) => Down(e.GetPosition(surface));
        surface.MouseMove += (_, e) => { if (e.LeftButton == MouseButtonState.Pressed) Drag(e.GetPosition(surface)); };
        surface.MouseLeftButtonUp += (_, _) => Up();
        surface.Cursor = Cursors.Cross;
        PreviewKeyDown += (_, e) =>
        {
            if (typing is not null) return;
            if (Keyboard.Modifiers == ModifierKeys.Control && e.Key == Key.Z) { Undo(); e.Handled = true; }
            else if (Keyboard.Modifiers == ModifierKeys.Control && e.Key == Key.C) { Copy(); e.Handled = true; }
        };
        SourceInitialized += (_, _) => DarkTitleBar();
        Loaded += (_, _) => Activate();
    }

    // MARK: Layout

    FrameworkElement Toolbar()
    {
        var bar = new DockPanel { LastChildFill = false };
        var track = Ui.Capsule(new Border { Background = Ui.White(0.08), Padding = new Thickness(3), Height = 34 });
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        foreach (var (t, glyph, title) in Tools)
        {
            var button = Ui.Capsule(new Border
            {
                Width = 40, Height = 28, Child = Ui.Glyph(glyph, 13), Cursor = Cursors.Hand, ToolTip = title,
                Margin = new Thickness(row.Children.Count == 0 ? 0 : 2, 0, 0, 0),
            });
            button.MouseLeftButtonUp += (_, _) =>
            {
                Commit();
                tool = t;
                Paint();
            };
            toolButtons.Add((t, button));
            row.Children.Add(button);
        }
        track.Child = row;
        bar.Children.Add(track);

        var colours = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(14, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
        foreach (var c in Colors)
        {
            var swatch = new Border
            {
                Width = 20, Height = 20, CornerRadius = new CornerRadius(10), Background = Ui.Brush(c), Cursor = Cursors.Hand,
                Margin = new Thickness(colours.Children.Count == 0 ? 0 : 6, 0, 0, 0),
                Effect = new DropShadowEffect { BlurRadius = 3, ShadowDepth = 0, Opacity = 0.4 },
            };
            swatch.MouseLeftButtonUp += (_, _) =>
            {
                color = c;
                if (typing is not null) typing.Foreground = Ui.Brush(c);
                Paint();
            };
            swatches.Add((c, swatch));
            colours.Children.Add(swatch);
        }
        bar.Children.Add(colours);

        undo.VerticalAlignment = VerticalAlignment.Center;
        undo.Margin = new Thickness(14, 0, 0, 0);
        DockPanel.SetDock(undo, Dock.Right);
        bar.Children.Add(undo);
        return bar;
    }

    FrameworkElement Actions()
    {
        var bar = new DockPanel { LastChildFill = true };
        var buttons = new StackPanel { Orientation = Orientation.Horizontal };
        buttons.Children.Add(Button("Copy Text", false, () =>
        {
            Ocr.CopyText(Rendered());
            status.Text = "Reading the text…";
        }));
        buttons.Children.Add(Button("Add to Tray", false, AddToTray));
        buttons.Children.Add(Button("Save", false, Save));
        buttons.Children.Add(Button("Copy", true, Copy));
        DockPanel.SetDock(buttons, Dock.Right);
        bar.Children.Add(buttons);
        status.Margin = new Thickness(2, 0, 12, 0);
        bar.Children.Add(status);
        return bar;
    }

    Border Button(string title, bool primary, Action click)
    {
        var normal = primary ? Ui.Brush(Ui.Blue) : Ui.White(0.1);
        var hover = primary ? Ui.Brush(Ui.Rgb(64, 156, 255)) : Ui.White(0.17);
        var button = new Border
        {
            Child = new TextBlock { Text = title, FontSize = 12.5, FontWeight = FontWeights.SemiBold, Foreground = Brushes.White },
            Background = normal, Padding = new Thickness(14, 6, 14, 6), CornerRadius = new CornerRadius(7), Cursor = Cursors.Hand,
            Margin = new Thickness(8, 0, 0, 0),
        };
        Ui.Hover(button, normal, hover);
        button.MouseLeftButtonUp += (_, _) => click();
        return button;
    }

    void Paint()
    {
        foreach (var (t, button) in toolButtons)
        {
            button.Background = t == tool ? Ui.White(0.2) : Brushes.Transparent;
            ((TextBlock)button.Child).Foreground = t == tool ? Brushes.White : Ui.White(0.7);
        }
        foreach (var (c, swatch) in swatches)
        {
            var chosen = c == color;
            swatch.BorderBrush = chosen ? Brushes.White : Ui.White(0.25);
            swatch.BorderThickness = new Thickness(chosen ? 2.5 : 1);
        }
        undo.Opacity = marks.Count > 0 ? 1 : 0.4;
    }

    // MARK: Drawing

    Point Normal(Point p) => new(Math.Clamp(p.X / surface.Width, 0, 1), Math.Clamp(p.Y / surface.Height, 0, 1));

    void Down(Point at)
    {
        var p = Normal(at);
        if (tool == MarkTool.Text)
        {
            Commit();
            StartTyping(p);
            return;
        }
        drawing = new Mark { Tool = tool, Color = color, Points = { p } };
        surface.CaptureMouse();
    }

    void Drag(Point at)
    {
        if (drawing is null) return;
        var p = Normal(at);
        if (tool is MarkTool.Pen or MarkTool.Highlight) drawing.Points.Add(p);
        else drawing.Points = new List<Point> { drawing.Points[0], p };
        surface.InvalidateVisual();
    }

    void Up()
    {
        surface.ReleaseMouseCapture();
        if (drawing is { Points.Count: > 1 } mark) marks.Add(mark);
        drawing = null;
        surface.InvalidateVisual();
        Paint();
    }

    void StartTyping(Point p)
    {
        var size = MarkupSurface.TextSize(surface.Width);
        typingAt = p;
        typing = new TextBox
        {
            Background = Brushes.Transparent, BorderThickness = new Thickness(0), Foreground = Ui.Brush(color),
            CaretBrush = Brushes.White, FontFamily = Ui.Display, FontWeight = FontWeights.Bold, FontSize = size, MinWidth = 40, Padding = new Thickness(0),
        };
        Canvas.SetLeft(typing, p.X * surface.Width - 2);
        Canvas.SetTop(typing, p.Y * surface.Height - size * 0.64);
        typing.KeyDown += (_, e) =>
        {
            if (e.Key == Key.Enter) { Commit(); e.Handled = true; }
            else if (e.Key == Key.Escape) { typing.Text = ""; Commit(); e.Handled = true; }
        };
        typing.LostKeyboardFocus += (_, _) => Commit();
        overlay.Children.Add(typing);
        Dispatcher.BeginInvoke(() => typing?.Focus());
    }

    void Commit()
    {
        if (typing is null) return;
        var text = typing.Text;
        overlay.Children.Remove(typing);
        typing = null;
        if (text.Trim().Length > 0) marks.Add(new Mark { Tool = MarkTool.Text, Color = color, Points = { typingAt }, Text = text });
        surface.InvalidateVisual();
        Paint();
    }

    void Undo()
    {
        if (marks.Count == 0) return;
        marks.RemoveAt(marks.Count - 1);
        surface.InvalidateVisual();
        Paint();
    }

    /// <summary>The capture blurred: shrunk to a few pixels across and stretched back, smoothly.</summary>
    static BitmapSource Blurred(BitmapSource image)
    {
        // About as soft as the Mac's blur: a fourteenth of the size, stretched back.
        var scale = Math.Min(1, Math.Max(1.0 / 14, 2.0 / Math.Max(1, Math.Min(image.PixelWidth, image.PixelHeight))));
        var small = new TransformedBitmap(image, new ScaleTransform(scale, scale));
        small.Freeze();
        return small;
    }

    // MARK: Results

    /// <summary>The picture with its marks, at the capture's full size.</summary>
    BitmapSource Rendered()
    {
        Commit();
        int w = image.PixelWidth, h = image.PixelHeight;
        var visual = new DrawingVisual();
        RenderOptions.SetBitmapScalingMode(visual, BitmapScalingMode.Linear);
        using (var dc = visual.RenderOpen()) MarkupSurface.Draw(dc, image, blurred, marks, w, h);
        var target = new RenderTargetBitmap(w, h, 96, 96, PixelFormats.Pbgra32);
        target.Render(visual);
        target.Freeze();
        return target;
    }

    void Copy()
    {
        try { Clipboard.SetImage(Rendered()); } catch { }
        Hub.Island.ShowToolBanner(new Banner(Ui.Paste, Ui.Green, "Copied the capture", ""), 2);
        Close();
    }

    string? Write()
    {
        try
        {
            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(Rendered()));
            var path = FileActions.UniquePath(Native.DownloadsFolder(), $"Capture {DateTime.Now:yyyy-MM-dd} at {DateTime.Now:HH.mm.ss}", ".png");
            SystemActivities.Own(path);
            using var file = File.Create(path);
            encoder.Save(file);
            return path;
        }
        catch
        {
            return null;
        }
    }

    void Save()
    {
        if (Write() is not { } path)
        {
            status.Text = "Couldn't save it";
            return;
        }
        FileActions.Reveal(path);
        Close();
    }

    void AddToTray()
    {
        if (Write() is not { } path)
        {
            status.Text = "Couldn't save it";
            return;
        }
        Hub.Tray.Add(new[] { path });
        Hub.Island.ShowToolBanner(new Banner(Ui.Download, Ui.Blue, "Added to the tray", Path.GetFileName(path)), 2.5);
        Close();
    }

    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

    void DarkTitleBar()
    {
        var hwnd = new WindowInteropHelper(this).Handle;
        var on = 1;
        DwmSetWindowAttribute(hwnd, 20, ref on, sizeof(int)); // DWMWA_USE_IMMERSIVE_DARK_MODE
        var caption = 0x00201E1E; // COLORREF (BGR) of the window
        DwmSetWindowAttribute(hwnd, 35, ref caption, sizeof(int)); // DWMWA_CAPTION_COLOR (Windows 11)
    }
}

/// <summary>The picture with its marks on it: the same drawing is shown in the window and rendered to save.</summary>
sealed class MarkupSurface : FrameworkElement
{
    readonly BitmapSource image, blurred;
    readonly Func<IEnumerable<Mark>> marks;

    public MarkupSurface(BitmapSource image, BitmapSource blurred, Func<IEnumerable<Mark>> marks)
    {
        this.image = image;
        this.blurred = blurred;
        this.marks = marks;
        RenderOptions.SetBitmapScalingMode(this, BitmapScalingMode.HighQuality);
    }

    protected override void OnRender(DrawingContext dc) => Draw(dc, image, blurred, marks(), ActualWidth, ActualHeight);

    /// <summary>Text on a picture WIDTH across, sized to it as on the Mac.</summary>
    public static double TextSize(double width) => 22 * Math.Max(0.6, width / 900);

    public static void Draw(DrawingContext dc, BitmapSource image, BitmapSource blurred, IEnumerable<Mark> marks, double width, double height)
    {
        var all = marks.ToList();
        var scale = width / 900;
        var full = new Rect(0, 0, width, height);
        dc.DrawImage(image, full);
        Rect Place(Rect r) => new(r.X * width, r.Y * height, r.Width * width, r.Height * height);
        foreach (var mark in all.Where(m => m.Tool == MarkTool.Blur))
        {
            dc.PushClip(new RectangleGeometry(Place(mark.Bounds)));
            dc.DrawImage(blurred, full);
            dc.Pop();
        }
        var line = 4 * Math.Max(0.6, scale);
        foreach (var mark in all.Where(m => m.Tool is not (MarkTool.Blur or MarkTool.Text)))
        {
            var pts = mark.Points.Select(p => new Point(p.X * width, p.Y * height)).ToList();
            if (pts.Count == 0) continue;
            var brush = Ui.Brush(mark.Color);
            switch (mark.Tool)
            {
                case MarkTool.Pen:
                case MarkTool.Highlight:
                    var highlight = mark.Tool == MarkTool.Highlight;
                    var stroke = new Pen(highlight ? Ui.Brush(Color.FromArgb(97, mark.Color.R, mark.Color.G, mark.Color.B)) : brush, highlight ? line * 5 : line)
                    {
                        StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round, LineJoin = PenLineJoin.Round,
                    };
                    var path = new StreamGeometry();
                    using (var c = path.Open())
                    {
                        c.BeginFigure(pts[0], false, false);
                        c.PolyLineTo(pts.Skip(1).ToList(), true, true);
                    }
                    dc.DrawGeometry(null, stroke, path);
                    break;
                case MarkTool.Box:
                    var box = Place(mark.Bounds);
                    dc.DrawRoundedRectangle(null, new Pen(brush, line), box, 4 * scale, 4 * scale);
                    break;
                case MarkTool.Arrow:
                    Point first = pts[0], last = pts[^1];
                    dc.DrawLine(new Pen(brush, line) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round }, first, last);
                    var angle = Math.Atan2(last.Y - first.Y, last.X - first.X);
                    var head = 18 * Math.Max(0.6, scale);
                    var tip = new StreamGeometry();
                    using (var c = tip.Open())
                    {
                        c.BeginFigure(last, true, true);
                        c.LineTo(new Point(last.X - head * Math.Cos(angle - Math.PI / 7), last.Y - head * Math.Sin(angle - Math.PI / 7)), true, false);
                        c.LineTo(new Point(last.X - head * Math.Cos(angle + Math.PI / 7), last.Y - head * Math.Sin(angle + Math.PI / 7)), true, false);
                    }
                    dc.DrawGeometry(brush, null, tip);
                    break;
            }
        }
        var size = TextSize(width);
        var face = new Typeface(Ui.Display, FontStyles.Normal, FontWeights.Bold, FontStretches.Normal);
        foreach (var mark in all.Where(m => m.Tool == MarkTool.Text && m.Points.Count > 0))
        {
            var at = new Point(mark.Points[0].X * width, mark.Points[0].Y * height - size * 0.64);
            FormattedText Text(Brush b) => new(mark.Text, CultureInfo.CurrentUICulture, FlowDirection.LeftToRight, face, size, b, 1.0);
            dc.DrawText(Text(Ui.Black(0.35)), new Point(at.X, at.Y + Math.Max(1, scale)));
            dc.DrawText(Text(Ui.Brush(mark.Color)), at);
        }
    }
}
