using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using Isola.Services;

namespace Isola.Views;

/// <summary>The closed island while something plays: the artwork on the left, an equaliser on the right.</summary>
sealed class CollapsedView : Grid
{
    /// <summary>The room at each end of the closed island for what it shows.</summary>
    public const double Ear = 46, ArtSize = 20;
    readonly Border art = new() { Width = ArtSize, Height = ArtSize, CornerRadius = new CornerRadius(5.5), ClipToBounds = true };
    readonly Equalizer equalizer = new();

    /// <summary>The cover, hidden while it is on its way to the player or back.</summary>
    public FrameworkElement Art => art;

    public CollapsedView()
    {
        ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(Ear) });
        ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(Ear) });
        art.HorizontalAlignment = HorizontalAlignment.Center;
        art.VerticalAlignment = VerticalAlignment.Center;
        Children.Add(art);
        SetColumn(equalizer, 2);
        Children.Add(equalizer);
    }

    /// <summary>ON: whether this is what the island shows now. DOTS: leave room for the privacy dots at the end.</summary>
    public void Show(NowPlayer? player, bool on, bool dots)
    {
        if (on) equalizer.Margin = new Thickness(0, 0, dots ? 8 : 0, 0);
        if (player is not null)
        {
            art.Background = player.Artwork is null ? Ui.Placeholder : new ImageBrush(player.Artwork) { Stretch = Stretch.UniformToFill };
            equalizer.Tint = player.Tint;
        }
        equalizer.Playing = on && player?.IsPlaying == true;
    }
}

/// <summary>
/// Five thin bars that dance while music plays, none in step with another, and settle into a row of dots when it stops.
/// </summary>
sealed class Equalizer : StackPanel
{
    const double Tall = 14, Thin = 2.5;
    static readonly (double[] Heights, double Seconds)[] dances =
    {
        (new[] { 0.35, 0.8, 0.5, 0.95, 0.4, 0.65, 0.35 }, 1.9), (new[] { 0.7, 0.4, 1, 0.55, 0.85, 0.45, 0.7 }, 1.6),
        (new[] { 1, 0.6, 0.85, 0.4, 1, 0.7, 1 }, 2.1), (new[] { 0.5, 0.95, 0.45, 0.8, 0.35, 0.9, 0.5 }, 1.75),
        (new[] { 0.4, 0.65, 0.3, 0.75, 0.5, 0.35, 0.4 }, 2.0),
    };
    readonly Rectangle[] bars = new Rectangle[dances.Length];
    Color tint;
    bool playing;

    public Equalizer()
    {
        Orientation = Orientation.Horizontal;
        HorizontalAlignment = HorizontalAlignment.Center;
        VerticalAlignment = VerticalAlignment.Center;
        for (var i = 0; i < bars.Length; i++)
        {
            bars[i] = new Rectangle
            {
                Width = Thin, Height = Thin, RadiusX = Thin / 2, RadiusY = Thin / 2, VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(i == 0 ? 0 : 1.75, 0, 0, 0),
            };
            Children.Add(bars[i]);
        }
        Height = Tall;
    }

    public Color Tint
    {
        set
        {
            if (value == tint) return;
            tint = value;
            foreach (var bar in bars) bar.Fill = Ui.Brush(tint);
        }
    }

    public bool Playing
    {
        set
        {
            if (value == playing) return;
            playing = value;
            for (var i = 0; i < bars.Length; i++)
            {
                var (heights, seconds) = dances[i];
                AnimationTimeline move;
                if (playing && !Ui.Still)
                {
                    var dance = new DoubleAnimationUsingKeyFrames { Duration = TimeSpan.FromSeconds(seconds), RepeatBehavior = RepeatBehavior.Forever };
                    var ease = new SineEase { EasingMode = EasingMode.EaseInOut };
                    for (var k = 0; k < heights.Length; k++)
                        dance.KeyFrames.Add(new EasingDoubleKeyFrame(heights[k] * Tall, KeyTime.FromPercent(k / (heights.Length - 1.0)), ease));
                    move = dance;
                    Timeline.SetDesiredFrameRate(move, 30);
                }
                else move = new DoubleAnimation(playing ? heights[0] * Tall : Thin, TimeSpan.FromMilliseconds(250));
                bars[i].BeginAnimation(HeightProperty, move);
            }
        }
    }
}

/// <summary>Volume or brightness: what it is, and how much.</summary>
sealed class HudView : Grid
{
    readonly TextBlock icon = Ui.Glyph(Ui.Volume, 14);
    readonly Border track = new() { Height = 6, CornerRadius = new CornerRadius(3), Background = Ui.White(0.22) };
    readonly Border fill = new() { Height = 6, CornerRadius = new CornerRadius(3), HorizontalAlignment = HorizontalAlignment.Left, Background = Brushes.White };
    double level;

    public HudView()
    {
        Margin = new Thickness(14, 0, 14, 0);
        ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(20) });
        ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        Children.Add(icon);
        var bar = new Grid { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(10, 0, 0, 0) };
        bar.Children.Add(track);
        bar.Children.Add(fill);
        bar.SizeChanged += (_, _) => Layout();
        SetColumn(bar, 1);
        Children.Add(bar);
    }

    public void Show(HudKind kind, double value, bool muted)
    {
        level = muted ? 0 : Math.Clamp(value, 0, 1);
        icon.Text = kind == HudKind.Brightness ? Ui.Brightness : level == 0 ? Ui.Mute : Ui.Volume;
        System.Windows.Automation.AutomationProperties.SetName(this,
            $"{(kind == HudKind.Brightness ? "Brightness" : "Volume")}: {(muted ? "muted" : $"{Math.Round(level * 100)} percent")}");
        Layout();
    }

    void Layout()
    {
        if (fill.Parent is FrameworkElement bar) fill.Width = level < 0.001 ? 0 : Math.Max(bar.ActualWidth * level, 6);
    }
}

/// <summary>
/// A banner. News that fits in a few words, with nothing to press, is one line in the closed island, which only widens
/// for it: "Charging" on the left, "82%" on the right. The rest is a card: a round icon, a title and a line under it, and
/// up to two buttons at the end. A ringing banner (a timer or alarm going off) shakes its bell until it is answered.
/// </summary>
sealed class BannerView : Grid
{
    const double StatusMargin = 12, StatusIcon = 20, StatusGap = 7, DetailGap = 12;
    public const double CardMargin = 14, CardIcon = 36, CardHeight = 64;

    static bool Plain(Banner b) => b.Action is null && b.SecondAction is null && !b.Ringing && !b.Controller;

    /// <summary>How wide the closed island grows for a banner of a few words, or null for one that needs a card.</summary>
    public static double? StatusWidth(Banner b)
    {
        if (!Plain(b)) return null;
        double left = Ui.Measure(b.Title, 13, FontWeights.SemiBold), right = Ui.Measure(b.Subtitle, 13, FontWeights.SemiBold);
        if (left > 170 || right > 130) return null;
        return Math.Max(StatusMargin + StatusIcon + StatusGap + left + (right > 0 ? DetailGap + right : 0) + StatusMargin, 200);
    }

    /// <summary>How wide a card is: as wide as its words and buttons, within reason.</summary>
    public static double CardWidth(Banner b)
    {
        var words = Math.Max(Ui.Measure(b.Title, 14, FontWeights.SemiBold), Ui.Measure(b.Subtitle, 12, FontWeights.Normal));
        double buttons = 0;
        foreach (var action in new[] { b.Action, b.SecondAction })
            if (action is not null) buttons += b.Ringing ? 44 : Ui.Measure(action.Title, 12, FontWeights.SemiBold) + 36;
        return Math.Clamp(CardMargin * 2 + CardIcon + 12 + words + 8 + (buttons > 0 ? buttons + 12 : 0), 280, 460);
    }

    public void Show(Banner banner, Action dismiss)
    {
        Children.Clear();
        // Keep the outer island-sized view centered. Its inner row uses
        // natural widths, so minimum banner widths do not create an empty
        // star column and push short messages toward the left edge.
        HorizontalAlignment = HorizontalAlignment.Center;
        var row = new Grid { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        for (var i = 0; i < 3; i++)
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        Children.Add(row);
        if (StatusWidth(banner) is { } width) Status(row, banner, width);
        else Card(row, banner, dismiss);
    }

    void Status(Grid row, Banner banner, double width)
    {
        Width = width;
        row.Margin = new Thickness(StatusMargin, 0, StatusMargin, 0);
        var icon = Ui.Glyph(banner.Glyph, 14, Ui.Brush(banner.Tint));
        icon.Width = StatusIcon;
        icon.Margin = new Thickness(0, 0, StatusGap, 0);
        row.Children.Add(icon);
        var title = Ui.Label(banner.Title, 13, FontWeights.SemiBold);
        title.VerticalAlignment = VerticalAlignment.Center;
        SetColumn(title, 1);
        row.Children.Add(title);
        if (banner.Subtitle.Length == 0) return;
        // A figure is the news, so it gets the colour; words only add to it.
        var figure = Ui.Label(banner.Subtitle, 13, FontWeights.SemiBold, Ui.Second);
        if (char.IsDigit(banner.Subtitle[0])) figure.Foreground = Ui.Brush(banner.Tint);
        figure.VerticalAlignment = VerticalAlignment.Center;
        figure.Margin = new Thickness(DetailGap, 0, 0, 0);
        figure.Typography.NumeralAlignment = FontNumeralAlignment.Tabular;
        SetColumn(figure, 2);
        row.Children.Add(figure);
    }

    void Card(Grid row, Banner banner, Action dismiss)
    {
        Width = CardWidth(banner);
        row.Margin = new Thickness(CardMargin, 0, CardMargin, 0);
        var face = new Grid();
        face.Children.Add(Ui.Glyph(banner.Glyph, banner.SteamController ? 22 : 16, Ui.Brush(banner.Tint)));
        if (banner.SteamController)
            foreach (var left in new[] { true, false })
                face.Children.Add(new Ellipse { Width = 7, Height = 7, Stroke = Ui.Brush(banner.Tint),
                    StrokeThickness = 1, HorizontalAlignment = left ? HorizontalAlignment.Left : HorizontalAlignment.Right,
                    VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(6, 0, 6, 0) });
        var disc = Ui.Disc(face, banner.Tint, CardIcon);
        disc.Margin = new Thickness(0, 0, 12, 0);
        if (banner.Controller && !Ui.Still) FloatController(disc);
        else if (banner.Ringing && !Ui.Still) Shake(disc);
        row.Children.Add(disc);

        var buttons = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        if (banner.SecondAction is { } second) buttons.Children.Add(Button(banner, second, false, dismiss));
        if (banner.Action is { } action) buttons.Children.Add(Button(banner, action, true, dismiss));
        buttons.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));

        // Bound the text, not the controls. Long labels still truncate before
        // the fixed buttons on the widest possible card.
        var text = new StackPanel {
            VerticalAlignment = VerticalAlignment.Center,
            MaxWidth = Math.Max(0, Width - CardMargin * 2 - CardIcon - 12 - buttons.DesiredSize.Width)
        };
        text.Children.Add(Ui.Label(banner.Title, 14, FontWeights.SemiBold));
        if (banner.Subtitle.Length > 0) text.Children.Add(Ui.Label(banner.Subtitle, 12, FontWeights.Normal, Ui.Second));
        SetColumn(text, 1);
        row.Children.Add(text);
        if (buttons.Children.Count > 0)
        {
            SetColumn(buttons, 2);
            row.Children.Add(buttons);
        }
    }

    /// <summary>
    /// Something ringing wants an answer at once: two round buttons, big enough to hit without aiming. Otherwise a word.
    /// </summary>
    static Border Button(Banner banner, BannerAction action, bool primary, Action dismiss)
    {
        Border button;
        if (banner.Ringing)
        {
            button = Ui.Disc(Ui.Glyph(action.Glyph, 14, primary ? Brushes.White : Ui.Brush(banner.Tint)), banner.Tint, CardIcon);
            if (primary) button.Background = Ui.Brush(Ui.Red);
        }
        else
        {
            var normal = primary ? Brushes.White : Ui.FillHover;
            button = Ui.Capsule(new Border
            {
                Child = new TextBlock
                {
                    Text = action.Title, FontFamily = Ui.Text, FontSize = 12, FontWeight = FontWeights.SemiBold,
                    Foreground = primary ? Brushes.Black : Brushes.White, VerticalAlignment = VerticalAlignment.Center,
                },
                Background = normal, Height = 28, Padding = new Thickness(14, 0, 14, 0), VerticalAlignment = VerticalAlignment.Center,
            });
            Ui.Hover(button, normal, primary ? Ui.White(0.88) : Ui.White(0.24));
        }
        button.Margin = new Thickness(8, 0, 0, 0);
        button.Cursor = Cursors.Hand;
        button.ToolTip = action.Title;
        System.Windows.Automation.AutomationProperties.SetName(button, action.Title);
        Ui.Press(button);
        button.MouseLeftButtonUp += (_, e) => { e.Handled = true; action.Perform(); dismiss(); };
        return button;
    }

    static void FloatController(Border dot)
    {
        var turn = new RotateTransform();
        var lift = new TranslateTransform();
        var group = new TransformGroup();
        group.Children.Add(turn);
        group.Children.Add(lift);
        dot.RenderTransformOrigin = new Point(0.5, 0.5);
        dot.RenderTransform = group;
        var rock = new DoubleAnimation(-8, 8, TimeSpan.FromSeconds(0.8))
            { AutoReverse = true, RepeatBehavior = RepeatBehavior.Forever };
        var hover = new DoubleAnimation(-2, 2, TimeSpan.FromSeconds(0.8))
            { AutoReverse = true, RepeatBehavior = RepeatBehavior.Forever };
        Timeline.SetDesiredFrameRate(rock, 30);
        Timeline.SetDesiredFrameRate(hover, 30);
        turn.BeginAnimation(RotateTransform.AngleProperty, rock);
        lift.BeginAnimation(TranslateTransform.YProperty, hover);
        dot.Unloaded += (_, _) =>
        {
            turn.BeginAnimation(RotateTransform.AngleProperty, null);
            lift.BeginAnimation(TranslateTransform.YProperty, null);
        };
    }

    /// <summary>Two quick shakes, then a pause, like a bell.</summary>
    static void Shake(Border bell)
    {
        var turn = new RotateTransform(0, CardIcon / 2, CardIcon / 2);
        bell.RenderTransform = turn;
        var shake = new DoubleAnimationUsingKeyFrames { Duration = TimeSpan.FromSeconds(1.2), RepeatBehavior = RepeatBehavior.Forever };
        double[] angles = { 0, 16, -14, 12, -9, 6, -3, 0 };
        for (var i = 0; i < angles.Length; i++)
            shake.KeyFrames.Add(new EasingDoubleKeyFrame(angles[i], KeyTime.FromTimeSpan(TimeSpan.FromSeconds(i * 0.07))));
        Timeline.SetDesiredFrameRate(shake, 30);
        turn.BeginAnimation(RotateTransform.AngleProperty, shake);
    }
}
