using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using System.Windows.Threading;
using Isola.Services;

namespace Isola.Views;

/// <summary>
/// The closed island's ears for a Live Activity: its icon (or live bars while it listens) on the left, and on the right
/// a countdown, a count up, a progress ring, a short label or a pulsing dot.
/// </summary>
sealed class CompactActivityView : Grid
{
    readonly TextBlock glyph = Ui.Glyph(Ui.Clock, 14);
    readonly Grid left = new();
    readonly Grid right = new();
    readonly DispatcherTimer clock = new() { Interval = TimeSpan.FromSeconds(1) };
    LiveActivity? activity;
    TextBlock? counter;

    public CompactActivityView()
    {
        ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(CollapsedView.Ear) });
        ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(CollapsedView.Ear) });
        left.Children.Add(glyph);
        Children.Add(left);
        SetColumn(right, 2);
        Children.Add(right);
        clock.Tick += (_, _) => Count();
    }

    public void Show(LiveActivity? next, bool dots)
    {
        right.Margin = new Thickness(0, 0, dots ? 8 : 0, 0);
        if (next == activity) return;
        activity = next;
        right.Children.Clear();
        left.Children.Clear();
        left.Children.Add(glyph);
        counter = null;
        clock.Stop();
        if (next is null)
        {
            glyph.Text = "";
            return;
        }
        glyph.Text = next.Glyph;
        glyph.Foreground = Ui.Brush(next.Tint);
        if (next.Mic is MicUse.Listening or MicUse.Talking)
        {
            left.Children.Clear();
            var bars = ListeningBars(next.Tint, next.Mic == MicUse.Talking, 14);
            left.Children.Add(bars);
        }
        if (next.Progress is { } progress && next.EndsAt is null)
        {
            right.Children.Add(Ring(progress, next.Tint, 15, 2.5));
        }
        else if (next.EndsAt is not null || next.Since is not null)
        {
            counter = Counter(next.Tint, 12);
            right.Children.Add(counter);
            Count();
            clock.Start();
        }
        else if (next.Trailing.Length > 0)
        {
            var label = Counter(next.Tint, 12);
            label.Text = next.Trailing;
            right.Children.Add(label);
        }
        else right.Children.Add(PulsingDot(next.Tint));
    }

    void Count()
    {
        if (counter is not null && activity is not null) counter.Text = Time(activity);
    }

    /// <summary>What an activity says at its end: the time left or gone by, or its short label.</summary>
    public static string Time(LiveActivity a)
    {
        var now = DateTime.UtcNow;
        if (a.EndsAt is { } end) return Countdown.Format(TimeSpan.FromSeconds(Math.Max((end - now).TotalSeconds, 0)));
        return a.Since is { } since ? Countdown.Format(TimeSpan.FromSeconds(Math.Max((now - since).TotalSeconds, 0))) : a.Trailing;
    }

    public static TextBlock Counter(Color tint, double size)
    {
        var label = Ui.Label("", size, FontWeights.SemiBold);
        label.Foreground = Ui.Brush(tint);
        label.HorizontalAlignment = HorizontalAlignment.Center;
        label.VerticalAlignment = VerticalAlignment.Center;
        label.Typography.NumeralAlignment = FontNumeralAlignment.Tabular;
        return label;
    }

    public static FrameworkElement PulsingDot(Color tint)
    {
        var dot = new Ellipse
        {
            Width = 7, Height = 7, Fill = Ui.Brush(tint),
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
        };
        if (Ui.Still) return dot;
        var pulse = new DoubleAnimation(1, 0.45, TimeSpan.FromSeconds(0.9)) { AutoReverse = true, RepeatBehavior = RepeatBehavior.Forever };
        Timeline.SetDesiredFrameRate(pulse, 30);
        dot.BeginAnimation(OpacityProperty, pulse);
        return dot;
    }

    /// <summary>Bars like a voice, tallest in the middle: lively while you talk, barely stirring while it waits for you.</summary>
    public static FrameworkElement ListeningBars(Color tint, bool talking, double height)
    {
        var panel = new StackPanel
        {
            Orientation = Orientation.Horizontal, Height = height,
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
        };
        double[] shape = { 0.55, 0.8, 1, 0.8, 0.55 };
        // Each bar at its own pace, so together they move like speech rather than a metronome.
        double[] pace = { 0.31, 0.24, 0.2, 0.27, 0.35 };
        for (var i = 0; i < shape.Length; i++)
        {
            var scale = new ScaleTransform(1, talking ? 0.5 : 0.3);
            panel.Children.Add(new Rectangle
            {
                Width = 2.5, Height = height * shape[i], RadiusX = 1.25, RadiusY = 1.25, Fill = Ui.Brush(tint),
                Margin = new Thickness(i == 0 ? 0 : 2, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center,
                RenderTransformOrigin = new Point(0.5, 0.5), RenderTransform = scale,
            });
            if (Ui.Still) continue;
            var move = talking
                ? new DoubleAnimation(0.3, 1, TimeSpan.FromSeconds(pace[i]))
                : new DoubleAnimation(0.25, 0.4, TimeSpan.FromSeconds(1.1 + i * 0.13));
            move.AutoReverse = true;
            move.RepeatBehavior = RepeatBehavior.Forever;
            move.EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut };
            Timeline.SetDesiredFrameRate(move, 30);
            scale.BeginAnimation(ScaleTransform.ScaleYProperty, move);
        }
        return panel;
    }

    public static FrameworkElement Ring(double value, Color tint, double size, double line)
    {
        var grid = new Grid { Width = size, Height = size, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        grid.Children.Add(new Ellipse { Stroke = Ui.Brush(Ui.Rgb(tint.R, tint.G, tint.B, 70)), StrokeThickness = line });
        value = Math.Clamp(value, 0.001, 0.9999);
        double r = (size - line) / 2, c = size / 2, angle = value * 2 * Math.PI;
        var figure = new PathFigure { StartPoint = new Point(c, c - r) };
        figure.Segments.Add(new ArcSegment(new Point(c + r * Math.Sin(angle), c - r * Math.Cos(angle)), new Size(r, r), 0, value > 0.5, SweepDirection.Clockwise, true));
        grid.Children.Add(new Path
        {
            Data = new PathGeometry(new[] { figure }), Stroke = Ui.Brush(tint), StrokeThickness = line,
            StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round,
        });
        return grid;
    }
}

/// <summary>Green for the camera, orange for the microphone, as on iPhone, at the far right of the closed island.</summary>
sealed class PrivacyDotsView : StackPanel
{
    public PrivacyDotsView()
    {
        VerticalAlignment = VerticalAlignment.Center;
        HorizontalAlignment = HorizontalAlignment.Right;
        Margin = new Thickness(0, 0, 8, 0);
        IsHitTestVisible = false;
    }

    public void Show(IReadOnlyCollection<Privacy> on)
    {
        Children.Clear();
        foreach (var p in on.OrderBy(p => p))
        {
            var color = p == Privacy.Camera ? Ui.Green : Ui.Orange;
            Children.Add(new Ellipse { Width = 5, Height = 5, Fill = Ui.Brush(color), Margin = new Thickness(0, 1.5, 0, 1.5) });
        }
    }
}

/// <summary>
/// An activity grown into a card: its round icon, title and subtitle on top with its time or label at the end, then its
/// conversation as it goes, its steps as a checklist that updates in place, or its progress.
/// </summary>
sealed class ActivityCardView : Grid
{
    public const double Width_ = 380;
    const double Gap = 12, RowHeight = 22;

    /// <summary>At most four steps: the latest finished ones, the current one and the next.</summary>
    public static IReadOnlyList<ActivityStep> VisibleSteps(IReadOnlyList<ActivityStep> steps)
    {
        if (steps.Count <= 4) return steps;
        var anchor = -1;
        for (var i = 0; i < steps.Count; i++)
            if (steps[i].State is StepState.Active or StepState.Failed) { anchor = i; break; }
        if (anchor < 0)
            for (var i = steps.Count - 1; i >= 0; i--)
                if (steps[i].State == StepState.Done) { anchor = i; break; }
        anchor = Math.Max(anchor, 0);
        var end = Math.Min(steps.Count, Math.Max(anchor + 2, 4));
        return steps.Skip(end - 4).Take(4).ToList();
    }

    /// <summary>The latest three lines of a conversation.</summary>
    public static IReadOnlyList<DialogueLine> VisibleLines(IReadOnlyList<DialogueLine> lines) =>
        lines.Skip(Math.Max(0, lines.Count - 3)).ToList();

    /// <summary>One line of text, or two for a long one: the card fits about 42 characters a line beside the speaker.</summary>
    public static double LineHeight(DialogueLine line) => line.Text.Length > 42 ? 32 : 18;

    /// <summary>The header alone is as tall as a banner; the conversation, steps or progress go below it.</summary>
    public static double HeightFor(LiveActivity a)
    {
        const double header = BannerView.CardHeight;
        if (a.Lines.Count > 0) return header + VisibleLines(a.Lines).Sum(LineHeight) + (VisibleLines(a.Lines).Count - 1) * 6 + 18;
        if (a.Steps.Count > 0) return header + VisibleSteps(a.Steps).Count * RowHeight + 14;
        return a.Progress is null ? header : header + 6 + 16;
    }

    readonly TextBlock counter = CompactActivityView.Counter(Colors.White, 17);
    readonly DispatcherTimer clock = new() { Interval = TimeSpan.FromSeconds(1) };
    LiveActivity? shown;

    public ActivityCardView()
    {
        // Laid out at the size it ends up, and the island's shape uncovers it.
        Width = Width_;
        HorizontalAlignment = HorizontalAlignment.Center;
        VerticalAlignment = VerticalAlignment.Top;
        clock.Tick += (_, _) =>
        {
            if (Opacity < 0.01) clock.Stop();
            else if (shown is not null) counter.Text = CompactActivityView.Time(shown);
        };
    }

    public void Show(LiveActivity a)
    {
        if (a == shown && Children.Count > 0) { Start(a); return; }
        shown = a;
        Children.Clear();
        var stack = new StackPanel { Margin = new Thickness(BannerView.CardMargin, 0, BannerView.CardMargin, 0) };

        var header = new DockPanel { Height = BannerView.CardHeight };
        var icon = Ui.Disc(a.Mic is MicUse.Listening or MicUse.Talking
            ? CompactActivityView.ListeningBars(a.Tint, a.Mic == MicUse.Talking, 16)
            : Ui.Glyph(a.Glyph, 16, Ui.Brush(a.Tint)), a.Tint, BannerView.CardIcon);
        icon.Margin = new Thickness(0, 0, Gap, 0);
        DockPanel.SetDock(icon, Dock.Left);
        header.Children.Add(icon);
        if (a.EndsAt is not null || a.Since is not null || a.Trailing.Length > 0)
        {
            counter.Foreground = Ui.Brush(a.Tint);
            counter.Margin = new Thickness(Gap, 0, 6, 0);
            counter.Text = CompactActivityView.Time(a);
            DockPanel.SetDock(counter, Dock.Right);
            header.Children.Add(counter);
        }
        var titles = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        titles.Children.Add(Ui.Label(a.Title, 14, FontWeights.SemiBold));
        if (a.Subtitle.Length > 0) titles.Children.Add(Ui.Label(a.Subtitle, 12, FontWeights.Normal, Ui.Second));
        header.Children.Add(titles);
        stack.Children.Add(header);

        if (a.Lines.Count > 0)
        {
            // The conversation: each line its speaker, then what they said, the activity's own speaker (the one its
            // title names) in its colour, and the newest line brightest.
            var talk = new StackPanel { Margin = new Thickness(6, 0, 0, 0) };
            var lines = VisibleLines(a.Lines);
            for (var i = 0; i < lines.Count; i++)
            {
                var line = lines[i];
                var own = string.Equals(line.Speaker, a.Title, StringComparison.OrdinalIgnoreCase);
                var row = new DockPanel { Margin = new Thickness(0, i == 0 ? 0 : 6, 0, 0), Height = LineHeight(line) };
                var who = Ui.Label(line.Speaker, 12, FontWeights.SemiBold, Ui.Second);
                if (own) who.Foreground = Ui.Brush(a.Tint);
                who.Width = 48;
                who.Margin = new Thickness(0, 0, Gap, 0);
                DockPanel.SetDock(who, Dock.Left);
                row.Children.Add(who);
                var words = Ui.Label(line.Text, 12.5, FontWeights.Normal, i == lines.Count - 1 ? 1 : Ui.Second);
                words.TextWrapping = TextWrapping.Wrap;
                words.LineHeight = 16;
                words.LineStackingStrategy = LineStackingStrategy.BlockLineHeight;
                row.Children.Add(words);
                talk.Children.Add(row);
            }
            stack.Children.Add(talk);
        }
        else if (a.Steps.Count > 0)
        {
            foreach (var step in VisibleSteps(a.Steps))
            {
                var row = new DockPanel { Height = RowHeight };
                var mark = StepIcon(step.State, a.Tint);
                mark.Width = BannerView.CardIcon;
                mark.Margin = new Thickness(0, 0, Gap, 0);
                DockPanel.SetDock(mark, Dock.Left);
                row.Children.Add(mark);
                var active = step.State == StepState.Active;
                var text = Ui.Label(MiddleTruncate(step.Text, 46), 13, active ? FontWeights.SemiBold : FontWeights.Normal, active ? 1 : Ui.Second);
                text.VerticalAlignment = VerticalAlignment.Center;
                row.Children.Add(text);
                stack.Children.Add(row);
            }
        }
        else if (a.Progress is { } progress)
        {
            var bar = new Grid { Height = 6, Margin = new Thickness(6, 0, 6, 0) };
            bar.Children.Add(new Border { Background = Ui.White(0.18), CornerRadius = new CornerRadius(3) });
            var fill = new Border { Background = Ui.Brush(a.Tint), CornerRadius = new CornerRadius(3), HorizontalAlignment = HorizontalAlignment.Left };
            bar.SizeChanged += (_, _) => fill.Width = Math.Max(bar.ActualWidth * Math.Clamp(progress, 0, 1), progress > 0 ? 6 : 0);
            bar.Children.Add(fill);
            stack.Children.Add(bar);
        }
        Children.Add(stack);
        Start(a);
    }

    void Start(LiveActivity a)
    {
        if (a.EndsAt is not null || a.Since is not null) clock.Start(); else clock.Stop();
    }

    // A tick or a cross in a filled circle, a dot in a ring for the one going on, and an empty ring for what is to come.
    static FrameworkElement StepIcon(StepState state, Color tint)
    {
        var mark = new Grid { Height = 14, VerticalAlignment = VerticalAlignment.Center };
        var full = state is StepState.Done or StepState.Failed;
        var color = state switch
        {
            StepState.Failed => Ui.Brush(Ui.Red),
            StepState.Pending => Ui.White(0.3),
            _ => Ui.Brush(tint),
        };
        mark.Children.Add(new Ellipse { Width = 14, Height = 14, Fill = full ? color : null, Stroke = color, StrokeThickness = 1.5 });
        if (state == StepState.Active) mark.Children.Add(new Ellipse { Width = 7, Height = 7, Fill = color });
        if (full) mark.Children.Add(Ui.Glyph(state == StepState.Done ? Ui.Check : Ui.Close, 8, Brushes.Black));
        return mark;
    }

    /// <summary>Keeps both ends of a long line, like "Searched for...form padding".</summary>
    public static string MiddleTruncate(string text, int max)
    {
        if (text.Length <= max) return text;
        var keep = max - 3;
        return text[..(keep / 2)] + "..." + text[^(keep - keep / 2)..];
    }
}

/// <summary>
/// The second thing going on, in a drop of its own beside the island: a song while a timer runs, or the other way round.
/// A click shows its card, or the player.
/// </summary>
sealed class BubbleView : Border
{
    readonly Border art = new();
    object? item;

    public BubbleView()
    {
        Background = Brushes.Black;
        BorderBrush = Ui.White(SystemParameters.HighContrast ? 0.55 : 0.12);
        BorderThickness = new Thickness(1);
        Cursor = System.Windows.Input.Cursors.Hand;
    }

    /// <summary>Shows MEDIA's cover, or ACTIVITY's time, label, progress or icon, in a circle SIZE across or a capsule for words.</summary>
    public void Show(NowPlayer? media, LiveActivity? activity, double size)
    {
        Height = MinWidth = size;
        CornerRadius = new CornerRadius(size / 2);
        object? next = media is not null ? (media.Id, media.Artwork) : activity;
        if (Equals(next, item))
        {
            Tick();
            return;
        }
        item = next;
        System.Windows.Automation.AutomationProperties.SetName(this, media is not null ? $"Now playing: {media.Title}" : activity?.Title ?? "");
        if (media is not null)
        {
            var across = size - 10;
            art.Width = art.Height = across;
            art.CornerRadius = new CornerRadius(across / 2);
            art.Background = media.Artwork is null ? Ui.Placeholder : new ImageBrush(media.Artwork) { Stretch = Stretch.UniformToFill };
            Child = art;
        }
        else if (activity is not null)
        {
            var end = CompactActivityView.Time(activity);
            if (activity.Progress is null && end.Length > 0)
            {
                var label = CompactActivityView.Counter(activity.Tint, 12);
                label.Text = end;
                label.Margin = new Thickness(8, 0, 8, 0);
                Child = label;
            }
            else
            {
                var face = new Grid();
                face.Children.Add(Ui.Glyph(activity.Glyph, 13, Ui.Brush(activity.Tint)));
                if (activity.Progress is { } done) face.Children.Add(CompactActivityView.Ring(done, activity.Tint, size - 6, 2));
                Child = face;
            }
        }
    }

    /// <summary>Counts on, for an activity with a time.</summary>
    public void Tick()
    {
        if (item is LiveActivity { Progress: null } a && Child is TextBlock label) label.Text = CompactActivityView.Time(a);
    }
}
