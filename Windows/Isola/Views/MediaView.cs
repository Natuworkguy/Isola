using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;
using Isola.Services;

namespace Isola.Views;

/// <summary>
/// The Media tab: one big player, or a card for each app when several are playing. Clicking a card grows it into the
/// big player, with a back button to the list.
/// </summary>
sealed class MediaView : ITabView
{
    readonly MediaService media;
    readonly Grid root = new();
    readonly DispatcherTimer clock = new() { Interval = TimeSpan.FromMilliseconds(500) };
    string layoutKey = "";
    Action? tick;
    /// <summary>The player grown out of the list, and where its card was, as a fraction of the tab.</summary>
    string? focusedId;
    Point focusedFrom = new(0.5, 0.5);

    enum Move { None, Grow, Back }

    public FrameworkElement Root => root;

    /// <summary>The big player's cover, when that is what shows: the one in the closed island grows into it.</summary>
    public FrameworkElement? Cover { get; private set; }

    public MediaView(MediaService media)
    {
        this.media = media;
        media.Changed += () => Rebuild(false);
        clock.Tick += (_, _) => tick?.Invoke();
        Rebuild(true);
    }

    public void Shown() { Rebuild(true); clock.Start(); }
    public void Hidden() => clock.Stop();

    void Rebuild(bool force, Move move = Move.None)
    {
        var players = media.Players;
        // Back to the list once the grown player stops, or is the only one left.
        if (focusedId is not null && (players.Count < 2 || players.All(p => p.Id != focusedId)))
        {
            focusedId = null;
            if (move == Move.None && root.Children.Count > 0) move = Move.Back;
        }
        // Rebuild only when what is shown changes; positions update on the clock.
        var key = focusedId + "\n" + string.Join("\n", players.Select(p => $"{p.Id}|{p.Title}|{p.Artist}|{p.IsPlaying}|{p.Artwork?.GetHashCode()}"));
        if (!force && key == layoutKey) return;
        layoutKey = key;
        tick = null;
        Cover = null;
        if (Ui.Still) move = Move.None;
        FrameworkElement next =
            players.Count == 0 ? Empty()
            : players.Count == 1 ? Hero(players[0], 176)
            : focusedId is not null ? Focused(players.First(p => p.Id == focusedId), players.Count)
            : Stack();
        Present(next, move);
        tick?.Invoke();
    }

    /// <summary>
    /// Puts NEXT in place of what is shown. Growing, it swells out of the card that was clicked as the list sinks back;
    /// going back, it shrinks into that card's place as the list comes forward again.
    /// </summary>
    void Present(FrameworkElement next, Move move)
    {
        var old = root.Children.OfType<FrameworkElement>().ToList();
        root.Children.Add(next);
        if (move == Move.None || old.Count == 0)
        {
            foreach (var o in old) root.Children.Remove(o);
            return;
        }
        var growing = move == Move.Grow;
        var spring = new BackEase { Amplitude = 0.18, EasingMode = EasingMode.EaseOut };
        var ease = new CubicEase { EasingMode = EasingMode.EaseOut };
        foreach (var o in old)
        {
            o.IsHitTestVisible = false;
            o.RenderTransformOrigin = growing ? new Point(0.5, 0.5) : focusedFrom;
            var shrink = new ScaleTransform(1, 1);
            o.RenderTransform = shrink;
            var ms = TimeSpan.FromMilliseconds(growing ? 260 : 300);
            shrink.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(growing ? 0.94 : 0.6, ms) { EasingFunction = ease });
            shrink.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(growing ? 0.94 : 0.4, ms) { EasingFunction = ease });
            var fade = new DoubleAnimation(0, TimeSpan.FromMilliseconds(growing ? 200 : 240));
            fade.Completed += (_, _) => root.Children.Remove(o);
            o.BeginAnimation(UIElement.OpacityProperty, fade);
        }
        next.RenderTransformOrigin = growing ? focusedFrom : new Point(0.5, 0.5);
        var grow = new ScaleTransform(growing ? 0.55 : 0.94, growing ? 0.35 : 0.94);
        next.RenderTransform = grow;
        var length = TimeSpan.FromMilliseconds(growing ? 480 : 400);
        grow.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(1, length) { EasingFunction = spring });
        grow.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(1, length) { EasingFunction = spring });
        next.Opacity = 0;
        next.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(1, TimeSpan.FromMilliseconds(260))
        {
            BeginTime = TimeSpan.FromMilliseconds(growing ? 60 : 80),
        });
    }

    /// <summary>Grows the player on CARD out of the list.</summary>
    void Open(NowPlayer p, FrameworkElement card)
    {
        if (root.ActualWidth > 0 && root.ActualHeight > 0)
        {
            var middle = card.TranslatePoint(new Point(card.ActualWidth / 2, card.ActualHeight / 2), root);
            focusedFrom = new Point(Math.Clamp(middle.X / root.ActualWidth, 0, 1), Math.Clamp(middle.Y / root.ActualHeight, 0, 1));
        }
        focusedId = p.Id;
        Rebuild(true, Move.Grow);
    }

    void Close()
    {
        if (focusedId is null) return;
        focusedId = null;
        Rebuild(true, Move.Back);
    }

    /// <summary>A player grown out of the list: the big player, under a back button that slides in from the left.</summary>
    FrameworkElement Focused(NowPlayer p, int count)
    {
        var grid = new Grid();
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

        var label = new StackPanel { Orientation = Orientation.Horizontal };
        label.Children.Add(Ui.Glyph(Ui.Back, 10, Ui.White(0.85)));
        var all = Ui.Label($"All {count}", 12, FontWeights.SemiBold, 0.85);
        all.Margin = new Thickness(6, 0, 0, 0);
        label.Children.Add(all);
        var back = Ui.Capsule(new Border
        {
            Child = label, Background = Ui.White(0.1), Padding = new Thickness(10, 5, 12, 5), Cursor = Cursors.Hand,
            HorizontalAlignment = HorizontalAlignment.Left, Margin = new Thickness(0, 0, 0, 10), ToolTip = "Back to all players",
        });
        Ui.Hover(back, Ui.White(0.1), Ui.White(0.17));
        back.MouseLeftButtonUp += (_, e) => { e.Handled = true; Close(); };
        var slide = new TranslateTransform(-24, 0);
        back.RenderTransform = slide;
        back.Opacity = 0;
        var arrive = TimeSpan.FromMilliseconds(180);
        slide.BeginAnimation(TranslateTransform.XProperty, new DoubleAnimation(0, TimeSpan.FromMilliseconds(420))
        {
            BeginTime = arrive, EasingFunction = new BackEase { Amplitude = 0.3, EasingMode = EasingMode.EaseOut },
        });
        back.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(1, TimeSpan.FromMilliseconds(260)) { BeginTime = arrive });
        grid.Children.Add(back);

        var hero = Hero(p, 150);
        Grid.SetRow(hero, 1);
        grid.Children.Add(hero);
        return grid;
    }

    static FrameworkElement Empty()
    {
        var stack = new StackPanel { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        stack.Children.Add(Ui.Glyph(Ui.Music, 28, Ui.White(0.8)));
        var title = Ui.Label("Nothing playing", 15, FontWeights.SemiBold, 0.85);
        title.HorizontalAlignment = HorizontalAlignment.Center;
        title.Margin = new Thickness(0, 8, 0, 2);
        stack.Children.Add(title);
        var detail = Ui.Label("Play music or a video in any app.", 12, FontWeights.Normal, 0.5);
        detail.HorizontalAlignment = HorizontalAlignment.Center;
        stack.Children.Add(detail);
        return stack;
    }

    FrameworkElement Hero(NowPlayer p, double artSize)
    {
        var row = new Grid { Height = artSize, VerticalAlignment = VerticalAlignment.Center };
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

        var art = Ui.Artwork(p.Artwork, artSize, 20);
        Cover = art;
        art.VerticalAlignment = VerticalAlignment.Center;
        art.Margin = new Thickness(0, 0, 20, 0);
        art.RenderTransformOrigin = new Point(0.5, 0.5);
        art.RenderTransform = new ScaleTransform(p.IsPlaying ? 1 : 0.94, p.IsPlaying ? 1 : 0.94);
        row.Children.Add(art);

        var col = new DockPanel { LastChildFill = false, Margin = new Thickness(0, 2, 0, 2) };
        Grid.SetColumn(col, 1);
        row.Children.Add(col);

        var top = new StackPanel();
        var sourceRow = new StackPanel { Orientation = Orientation.Horizontal };
        sourceRow.Children.Add(Source(p));
        sourceRow.Children.Add(new RumbleIndicator(p));
        sourceRow.Margin = new Thickness(0, 0, 0, 6);
        top.Children.Add(sourceRow);
        top.Children.Add(Ui.Label(p.Title.Length > 0 ? p.Title : p.AppName, 20, FontWeights.SemiBold));
        if (p.Artist.Length > 0) top.Children.Add(Ui.Label(p.Artist, 14, FontWeights.Normal, Ui.Second));
        DockPanel.SetDock(top, Dock.Top);
        col.Children.Add(top);

        var bottom = new StackPanel();
        DockPanel.SetDock(bottom, Dock.Bottom);
        col.Children.Add(bottom);

        var scrub = new Scrubber(p);
        bottom.Children.Add(scrub);
        var times = new Grid { Margin = new Thickness(0, 2, 0, 0) };
        var now = Ui.Label("0:00", 11, FontWeights.Medium, Ui.Second);
        var left = Ui.Label("-0:00", 11, FontWeights.Medium, Ui.Second);
        left.HorizontalAlignment = HorizontalAlignment.Right;
        now.Typography.NumeralAlignment = left.Typography.NumeralAlignment = FontNumeralAlignment.Tabular;
        times.Children.Add(now);
        times.Children.Add(left);
        bottom.Children.Add(times);
        bottom.Children.Add(Controls(p, 26));

        tick = () =>
        {
            scrub.Update();
            now.Text = Format(scrub.DisplayPosition);
            left.Text = "-" + Format(Math.Max(p.Duration - scrub.DisplayPosition, 0));
        };
        return row;
    }

    FrameworkElement Stack()
    {
        var list = new StackPanel();
        Action? ticks = null;
        foreach (var p in media.Players)
        {
            var (card, update) = Card(p);
            list.Children.Add(card);
            ticks += update;
        }
        tick = ticks;
        return new ScrollViewer
        {
            Content = list,
            VerticalScrollBarVisibility = ScrollBarVisibility.Hidden,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
            PanningMode = PanningMode.VerticalOnly,
        };
    }

    (FrameworkElement, Action) Card(NowPlayer p)
    {
        var grid = new Grid();
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        var art = Ui.Artwork(p.Artwork, 52, 12);
        art.Margin = new Thickness(0, 0, 14, 0);
        grid.Children.Add(art);

        var text = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        Grid.SetColumn(text, 1);
        var source = new StackPanel { Orientation = Orientation.Horizontal };
        if (p.AppIcon is not null) source.Children.Add(new Image { Source = p.AppIcon, Width = 11, Height = 11, Margin = new Thickness(0, 0, 5, 0) });
        source.Children.Add(Ui.Label(p.AppName, 10, FontWeights.SemiBold, Ui.Second));
        source.Children.Add(new RumbleIndicator(p));
        text.Children.Add(source);
        text.Children.Add(Ui.Label(p.Title.Length > 0 ? p.Title : p.AppName, 14, FontWeights.SemiBold));
        if (p.Artist.Length > 0) text.Children.Add(Ui.Label(p.Artist, 12, FontWeights.Medium, Ui.Second));
        grid.Children.Add(text);

        var controls = Controls(p, 19);
        controls.Margin = new Thickness(8, 0, 0, 0);
        controls.VerticalAlignment = VerticalAlignment.Center;
        Grid.SetColumn(controls, 2);
        grid.Children.Add(controls);

        var progress = new Border { Height = 2, CornerRadius = new CornerRadius(1), Background = new SolidColorBrush(p.Tint), HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Bottom };
        var shell = new Grid();
        var card = new Border
        {
            Child = grid,
            Padding = new Thickness(10),
            CornerRadius = new CornerRadius(20),
            Background = Ui.Fill,
            Margin = new Thickness(0, 0, 0, 8),
            ClipToBounds = true,
        };
        Ui.Hover(card, Ui.Fill, Ui.FillHover);
        // The buttons handle their own clicks; anywhere else on the card grows it.
        card.Cursor = Cursors.Hand;
        card.ToolTip = "Show this player";
        card.MouseLeftButtonUp += (_, e) => { e.Handled = true; Open(p, card); };
        shell.Children.Add(card);
        shell.Children.Add(progress);
        progress.Margin = new Thickness(12, 0, 12, 9);

        void Update()
        {
            var width = Math.Max(card.ActualWidth - 24, 0);
            progress.Width = p.Duration > 0 ? width * Math.Clamp(p.LivePosition / p.Duration, 0, 1) : 0;
        }
        return (shell, Update);
    }

    /// <summary>
    /// Back, play or pause, and on. Each has a disc that shows under the pointer, and the first one's symbol, not its disc,
    /// lines up with what is above.
    /// </summary>
    internal static StackPanel Controls(NowPlayer p, double size, bool centered = false)
    {
        var row = new StackPanel {
            Orientation = Orientation.Horizontal,
            HorizontalAlignment = centered ? HorizontalAlignment.Center : HorizontalAlignment.Stretch,
            Margin = new Thickness(centered ? 0 : -size * 0.3, 4, 0, 0),
        };
        row.Children.Add(Available(Control(Ui.Previous, "Previous", size * 0.95, size * 1.4, p.Previous), p.CanPrevious));
        var play = Control(p.IsPlaying ? Ui.Pause : Ui.Play, p.IsPlaying ? "Pause" : "Play", size * 1.2, size * 1.4, p.TogglePlayPause);
        play.Margin = new Thickness(size * 0.3, 0, size * 0.3, 0);
        row.Children.Add(play);
        row.Children.Add(Available(Control(Ui.Next, "Next", size * 0.95, size * 1.4, p.Next), p.CanNext));
        return row;
    }

    /// <summary>A control the player can't take (no next song, say): dimmed and not clickable.</summary>
    internal static T Available<T>(T control, bool can) where T : UIElement
    {
        if (!can)
        {
            control.IsEnabled = false;
            control.Opacity = 0.35;
        }
        return control;
    }

    static Border Control(string glyph, string label, double size, double reach, Action action)
    {
        var b = new Border
        {
            Width = reach, Height = reach, CornerRadius = new CornerRadius(reach / 2), Background = Brushes.Transparent,
            Cursor = Cursors.Hand, Child = Ui.Transport(glyph, size), ToolTip = label,
        };
        System.Windows.Automation.AutomationProperties.SetName(b, label);
        Ui.Hover(b, Brushes.Transparent, Ui.Fill);
        Ui.Press(b);
        b.MouseLeftButtonUp += (_, e) => { e.Handled = true; action(); };
        return b;
    }

    /// <summary>The app it comes from, quietly.</summary>
    static FrameworkElement Source(NowPlayer p)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        if (p.AppIcon is not null) row.Children.Add(new Image { Source = p.AppIcon, Width = 15, Height = 15, Margin = new Thickness(0, 0, 5, 0) });
        var name = Ui.Label(p.AppName, 12, FontWeights.Medium, Ui.Second);
        name.VerticalAlignment = VerticalAlignment.Center;
        row.Children.Add(name);
        return row;
    }

    static string Format(double seconds)
    {
        var s = (int)Math.Max(seconds, 0);
        return $"{s / 60}:{s % 60:00}";
    }

    /// <summary>A progress bar you can drag to seek, thicker while dragging.</summary>
    sealed class Scrubber : Grid
    {
        readonly NowPlayer player;
        readonly Border track = new() { CornerRadius = new CornerRadius(3), Background = Ui.White(0.18), Height = 6 };
        readonly Border fill = new() { CornerRadius = new CornerRadius(3), Background = Brushes.White, Height = 6, HorizontalAlignment = HorizontalAlignment.Left };
        double? dragging;

        public double DisplayPosition => dragging is { } f ? f * player.Duration : player.LivePosition;

        public Scrubber(NowPlayer player)
        {
            this.player = player;
            Height = 16;
            Background = Brushes.Transparent;
            Cursor = player.CanSeek ? Cursors.Hand : Cursors.Arrow;
            Children.Add(track);
            Children.Add(fill);
            SizeChanged += (_, _) => Update();
            MouseLeftButtonDown += (_, e) =>
            {
                if (!player.CanSeek || player.Duration <= 0) return;
                CaptureMouse();
                Drag(e.GetPosition(this).X);
                e.Handled = true;
            };
            MouseMove += (_, e) => { if (dragging is not null) Drag(e.GetPosition(this).X); };
            MouseLeftButtonUp += (_, e) =>
            {
                if (dragging is not { } f) return;
                ReleaseMouseCapture();
                player.Seek(f * player.Duration);
                dragging = null;
                Thick(false);
                Update();
            };
        }

        void Thick(bool on)
        {
            foreach (var bar in new[] { track, fill })
            {
                bar.CornerRadius = new CornerRadius(on ? 5 : 3);
                bar.BeginAnimation(HeightProperty, new DoubleAnimation(on ? 10 : 6, TimeSpan.FromMilliseconds(160)) { EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } });
            }
        }

        void Drag(double x)
        {
            dragging = Math.Clamp(x / Math.Max(ActualWidth, 1), 0, 1);
            Thick(true);
            Update();
        }

        public void Update()
        {
            var f = player.Duration > 0 ? Math.Clamp(DisplayPosition / player.Duration, 0, 1) : 0;
            fill.Width = Math.Max(ActualWidth * f, 0);
        }
    }
}
