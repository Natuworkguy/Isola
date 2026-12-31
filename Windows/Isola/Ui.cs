using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Shapes;

namespace Isola;

/// <summary>Small builders for the code-only interface, in the island's style.</summary>
static class Ui
{
    public static readonly FontFamily Text = new("Segoe UI Variable Text, Segoe UI");
    public static readonly FontFamily Display = new("Segoe UI Variable Display, Segoe UI");
    public static readonly FontFamily Icons = new("Segoe Fluent Icons, Segoe MDL2 Assets");
    public static readonly FontFamily Mono = new("Cascadia Mono, Consolas");

    public static readonly Duration Quick = new(TimeSpan.FromMilliseconds(180));

    /// <summary>Animations are turned off in Windows' settings: nothing travels or bounces, things only fade.</summary>
    public static bool Still => !SystemParameters.ClientAreaAnimation;

    // Words beside the main ones, and cards and quiet buttons on the island, the same under the pointer.
    public static double Second => SystemParameters.HighContrast ? 0.85 : 0.6;
    public static SolidColorBrush Fill => White(SystemParameters.HighContrast ? 0.2 : 0.1);
    public static SolidColorBrush FillHover => White(SystemParameters.HighContrast ? 0.3 : 0.16);

    // Segoe Fluent Icons / MDL2 code points.
    public const string Play = "", Pause = "", Previous = "", Next = "";
    public const string Volume = "", Mute = "", Brightness = "";
    public const string Charging = "", Battery = "", BatteryLow = "";
    public const string Headphones = "", Drive = "", Vpn = "", Unlock = "";
    public const string Check = "", Close = "", Bell = "", Warning = "", Info = "";
    public const string Heart = "", Star = "", Bolt = "", Sync = "", Share = "";
    public const string Package = "", Folder = "", Paste = "", Gauge = "", Media = "";
    public const string Pin = "", Pinned = "", Gear = "", Search = "", Link = "";
    public const string Color = "", Picture = "", Font = "", Download = "", Music = "";
    public const string OpenApp = "", Delete = "";
    public const string Home = "\uE80F", Clock = "\uE917", Calendar = "\uE787", Stopwatch = "\uE916", Tiles = "\uECA5";
    public const string Up = "\uE70E", Down = "\uE70D", Reset = "\uE72C", Edit = "\uE70F", Minus = "\uE738";
    public const string Back = "\uE76B";

    public static Color Rgb(byte r, byte g, byte b, byte a = 255) => System.Windows.Media.Color.FromArgb(a, r, g, b);
    public static SolidColorBrush Brush(Color c) { var b = new SolidColorBrush(c); b.Freeze(); return b; }
    public static SolidColorBrush White(double opacity) => Brush(Rgb(255, 255, 255, (byte)Math.Round(255 * opacity)));
    public static SolidColorBrush Black(double opacity) => Brush(Rgb(0, 0, 0, (byte)Math.Round(255 * opacity)));

    public static readonly Color Green = Rgb(48, 209, 88), Blue = Rgb(10, 132, 255), Orange = Rgb(255, 159, 10);
    public static readonly Color Red = Rgb(255, 69, 58), Purple = Rgb(191, 90, 242), Gray = Rgb(142, 142, 147);
    public static readonly Color Mint = Rgb(99, 230, 226), Yellow = Rgb(255, 214, 10), Teal = Rgb(64, 200, 224);

    public static TextBlock Label(string text, double size, FontWeight weight, double opacity = 1, FontFamily? family = null) => new()
    {
        Text = text,
        FontSize = size,
        FontWeight = weight,
        FontFamily = family ?? Text,
        Foreground = White(opacity),
        TextTrimming = TextTrimming.CharacterEllipsis,
        TextWrapping = TextWrapping.NoWrap,
    };

    public static TextBlock Glyph(string glyph, double size, Brush? brush = null) => new()
    {
        Text = glyph,
        FontFamily = Icons,
        FontSize = size,
        Foreground = brush ?? Brushes.White,
        HorizontalAlignment = HorizontalAlignment.Center,
        VerticalAlignment = VerticalAlignment.Center,
        TextAlignment = TextAlignment.Center,
    };

    /// <summary>A player's symbols, filled: Play, Pause, Previous or Next. The icon font only has them as outlines.</summary>
    public static FrameworkElement Transport(string which, double size)
    {
        var shape = which switch
        {
            Play => "M 6,4 L 20,12 L 6,20 Z",
            Pause => "M 6,4.5 L 9,4.5 L 9,19.5 L 6,19.5 Z M 15,4.5 L 18,4.5 L 18,19.5 L 15,19.5 Z",
            Next => "M 2.5,5.5 L 11.5,12 L 2.5,18.5 Z M 12.5,5.5 L 21.5,12 L 12.5,18.5 Z",
            _ => "M 21.5,5.5 L 12.5,12 L 21.5,18.5 Z M 11.5,5.5 L 2.5,12 L 11.5,18.5 Z",
        };
        var path = new Path
        {
            Data = Geometry.Parse(shape), Fill = Brushes.White, Stroke = Brushes.White, StrokeThickness = 1.8, StrokeLineJoin = PenLineJoin.Round,
        };
        // Drawn on a 24 by 24 grid, so each symbol keeps its place in it.
        var grid = new Canvas { Width = 24, Height = 24, Children = { path } };
        return new Viewbox { Child = grid, Width = size, Height = size, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
    }

    /// <summary>A capsule button: icon and title, translucent white, brighter under the pointer.</summary>
    public static Border Pill(string glyph, string title, Action click)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        row.Children.Add(Glyph(glyph, 11));
        row.Children.Add(new TextBlock
        {
            Text = title, FontFamily = Text, FontSize = 12, FontWeight = FontWeights.SemiBold, Foreground = Brushes.White,
            Margin = new Thickness(6, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center,
        });
        var pill = Capsule(new Border
        {
            Child = row,
            Background = Fill,
            Padding = new Thickness(12, 5, 12, 5),
            Cursor = Cursors.Hand,
        });
        Hover(pill, Fill, FillHover);
        Press(pill);
        pill.MouseLeftButtonUp += (_, e) => { e.Handled = true; click(); };
        return pill;
    }

    /// <summary>A round icon button.</summary>
    public static Border Round(string glyph, double size, Action click, double glyphSize = 11)
    {
        var b = new Border
        {
            Width = size, Height = size, CornerRadius = new CornerRadius(size / 2), Background = Fill,
            Child = Glyph(glyph, glyphSize, White(0.8)), Cursor = Cursors.Hand,
        };
        Hover(b, Fill, FillHover);
        Press(b);
        b.MouseLeftButtonUp += (_, e) => { e.Handled = true; click(); };
        return b;
    }

    /// <summary>
    /// Rounds B into a capsule: ends exactly half its height. (A radius larger than that makes WPF draw a pointed
    /// lens, not a capsule.)
    /// </summary>
    public static T Capsule<T>(T b) where T : Border
    {
        void Round() => b.CornerRadius = new CornerRadius(Math.Max(b.ActualHeight, 0) / 2);
        b.SizeChanged += (_, _) => Round();
        if (!double.IsNaN(b.Height)) b.CornerRadius = new CornerRadius(b.Height / 2);
        return b;
    }

    public static void Hover(Border b, Brush normal, Brush hover)
    {
        b.MouseEnter += (_, _) => b.Background = hover;
        b.MouseLeave += (_, _) => b.Background = normal;
    }

    /// <summary>A button gives under the click and springs back. Something big gives less.</summary>
    public static void Press(FrameworkElement b, double scale = 0.9)
    {
        var give = new ScaleTransform(1, 1);
        b.RenderTransformOrigin = new Point(0.5, 0.5);
        b.RenderTransform = give;
        void To(double to)
        {
            if (Still) return;
            var move = new DoubleAnimation(to, TimeSpan.FromMilliseconds(to < 1 ? 90 : 320))
            {
                EasingFunction = to < 1 ? new CubicEase { EasingMode = EasingMode.EaseOut } : new BackEase { Amplitude = 0.6, EasingMode = EasingMode.EaseOut },
            };
            give.BeginAnimation(ScaleTransform.ScaleXProperty, move);
            give.BeginAnimation(ScaleTransform.ScaleYProperty, move);
        }
        b.PreviewMouseLeftButtonDown += (_, _) => To(scale);
        b.PreviewMouseLeftButtonUp += (_, _) => To(1);
        b.MouseLeave += (_, _) => { if (give.ScaleX != 1) To(1); };
    }

    public static void FadeTo(UIElement e, double opacity, double ms = 200)
    {
        e.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(opacity, TimeSpan.FromMilliseconds(ms))
        {
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
        });
        e.IsHitTestVisible = opacity > 0.01;
    }

    /// <summary>
    /// The island's outline: separate top and bottom radii, with continuous corners, which start turning before a plain
    /// arc would, as far out as there is room for.
    /// </summary>
    public static Geometry Outline(double x, double y, double w, double h, double top, double bottom)
    {
        w = Math.Max(w, 1);
        h = Math.Max(h, 1);
        top = Math.Clamp(top, 0, Math.Min(w, h) / 2);
        bottom = Math.Clamp(bottom, 0, Math.Min(w / 2, top > 0 ? h / 2 : h));
        var topRoom = Math.Min(w, h) / 2;
        var bottomRoom = Math.Min(w / 2, top > 0 ? h / 2 : h);
        var g = new StreamGeometry();
        using (var c = g.Open())
        {
            var first = Extent(top, topRoom);
            c.BeginFigure(new Point(x + first, y), true, true);
            Corner(c, new Point(x + w, y), new Vector(-1, 0), new Vector(0, 1), top, topRoom);
            Corner(c, new Point(x + w, y + h), new Vector(0, -1), new Vector(-1, 0), bottom, bottomRoom);
            Corner(c, new Point(x, y + h), new Vector(1, 0), new Vector(0, -1), bottom, bottomRoom);
            Corner(c, new Point(x, y), new Vector(0, 1), new Vector(1, 0), top, topRoom);
        }
        g.Freeze();
        return g;
    }

    static double Extent(double radius, double room) => Math.Max(Math.Min(radius * 1.25, room), Math.Min(radius, room));

    static void Corner(StreamGeometryContext c, Point point, Vector from, Vector to, double radius, double room)
    {
        var extent = Extent(radius, room);
        // The handles that put the middle of the curve where an arc of this radius has it.
        var handle = Math.Max((radius * 2.343 - extent) / 3, 0);
        c.LineTo(point + from * extent, true, false);
        if (extent > 0) c.BezierTo(point + from * handle, point + to * handle, point + to * extent, true, false);
    }

    /// <summary>How the island hangs in the middle for a moment as it melts: a soft bulge under its bottom edge.</summary>
    public static Geometry Bulge(double left, double right, double y, double sag)
    {
        var middle = (left + right) / 2;
        var reach = (right - left) / 2 * 0.45;
        var g = new StreamGeometry();
        using (var c = g.Open())
        {
            c.BeginFigure(new Point(left, y - 0.5), true, true);
            c.LineTo(new Point(right, y - 0.5), false, false);
            c.BezierTo(new Point(right - reach, y), new Point(middle + reach, y + sag), new Point(middle, y + sag), false, true);
            c.BezierTo(new Point(middle - reach, y + sag), new Point(left + reach, y), new Point(left, y), false, true);
        }
        g.Freeze();
        return g;
    }

    /// <summary>The two flares where the island meets the top edge of the screen, as if poured from it.</summary>
    public static Geometry Shoulders(double x, double y, double w, double size)
    {
        var g = new StreamGeometry();
        using (var c = g.Open())
        {
            foreach (var (edge, way) in new[] { (x, -1.0), (x + w, 1.0) })
            {
                c.BeginFigure(new Point(edge - way * 0.5, y), true, true);
                c.LineTo(new Point(edge + way * size, y), false, false);
                c.BezierTo(new Point(edge + way * size * 0.4477, y), new Point(edge, y + size * 0.4477), new Point(edge, y + size), false, true);
                c.LineTo(new Point(edge - way * 0.5, y + size), false, false);
            }
        }
        g.Freeze();
        return g;
    }

    /// <summary>Artwork, or an icon on grey when there is none.</summary>
    public static Border Artwork(ImageSource? image, double size, double radius, string glyph = Music)
    {
        var border = new Border
        {
            Width = size, Height = size, CornerRadius = new CornerRadius(radius), ClipToBounds = true,
        };
        if (image is not null)
            border.Background = new ImageBrush(image) { Stretch = Stretch.UniformToFill };
        else
        {
            border.Background = Placeholder;
            border.Child = Glyph(glyph, size * 0.4, White(0.9));
        }
        return border;
    }

    public static readonly SolidColorBrush Placeholder = Brush(Rgb(58, 58, 60));

    /// <summary>The round icon at the start of a banner or a card: the tint on a little of itself.</summary>
    public static Border Disc(UIElement child, Color tint, double size = 36) => new()
    {
        Width = size, Height = size, CornerRadius = new CornerRadius(size / 2), Child = child,
        Background = Brush(Rgb(tint.R, tint.G, tint.B, 56)), VerticalAlignment = VerticalAlignment.Center,
    };

    /// <summary>How wide TEXT is in the interface's font.</summary>
    public static double Measure(string text, double size, FontWeight weight)
    {
        if (text.Length == 0) return 0;
        var label = Label(text, size, weight);
        label.TextTrimming = TextTrimming.None;
        label.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
        return Math.Ceiling(label.DesiredSize.Width);
    }

    public static DropShadowEffect Glow(Color color, double radius, double opacity) => new()
    {
        Color = color, BlurRadius = radius, ShadowDepth = 0, Opacity = opacity,
    };

    /// <summary>The average colour of an image, lifted so it reads on black: the tint for the light and equaliser.</summary>
    public static Color VibrantColor(ImageSource? image)
    {
        if (image is not System.Windows.Media.Imaging.BitmapSource bitmap) return Rgb(180, 180, 180);
        try
        {
            var small = new System.Windows.Media.Imaging.TransformedBitmap(bitmap,
                new ScaleTransform(8.0 / bitmap.PixelWidth, 8.0 / bitmap.PixelHeight));
            var converted = new System.Windows.Media.Imaging.FormatConvertedBitmap(small, PixelFormats.Bgra32, null, 0);
            int w = converted.PixelWidth, h = converted.PixelHeight;
            var pixels = new byte[w * h * 4];
            converted.CopyPixels(pixels, w * 4, 0);
            double r = 0, g = 0, b = 0;
            for (int i = 0; i < pixels.Length; i += 4) { b += pixels[i]; g += pixels[i + 1]; r += pixels[i + 2]; }
            int n = pixels.Length / 4;
            var (hue, sat, val) = ToHsv(r / n / 255, g / n / 255, b / n / 255);
            return FromHsv(hue, Math.Min(1, sat * 1.25 + 0.1), Math.Max(val, 0.65));
        }
        catch { return Rgb(180, 180, 180); }
    }

    static (double h, double s, double v) ToHsv(double r, double g, double b)
    {
        double max = Math.Max(r, Math.Max(g, b)), min = Math.Min(r, Math.Min(g, b)), d = max - min, h = 0;
        if (d > 0)
        {
            if (max == r) h = ((g - b) / d) % 6;
            else if (max == g) h = (b - r) / d + 2;
            else h = (r - g) / d + 4;
            h *= 60;
            if (h < 0) h += 360;
        }
        return (h, max == 0 ? 0 : d / max, max);
    }

    static Color FromHsv(double h, double s, double v)
    {
        double c = v * s, x = c * (1 - Math.Abs(h / 60 % 2 - 1)), m = v - c;
        var (r, g, b) = h switch
        {
            < 60 => (c, x, 0.0),
            < 120 => (x, c, 0.0),
            < 180 => (0.0, c, x),
            < 240 => (0.0, x, c),
            < 300 => (x, 0.0, c),
            _ => (c, 0.0, x),
        };
        return Rgb((byte)((r + m) * 255), (byte)((g + m) * 255), (byte)((b + m) * 255));
    }
}
