using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using System.Windows.Threading;
using Microsoft.Win32;

namespace Isola;

/// <summary>
/// The welcome tour, as on the Mac, the first time Isola starts (and from Settings, General): what the island does,
/// the shortcut worth knowing on big keys that go down as you press them, how the island opens, four things to try,
/// the privacy switches dictation needs, and starting at login. Always dark: the film and the type are made for it.
/// </summary>
sealed class WelcomeWindow : Window
{
    const int Steps = 6;
    static WelcomeWindow? shown;

    public static void Open()
    {
        if (shown is not null)
        {
            shown.Activate();
            return;
        }
        shown = new WelcomeWindow();
        shown.Show();
        shown.Activate();
    }

    /// <summary>The picture behind each page after the first, the same as the Mac's.</summary>
    static readonly Dictionary<int, string> pictures = new()
    {
        [1] = "Tour-Shortcut.jpg", [2] = "Tour-Opening.jpg", [3] = "Tour-Try.jpg", [4] = "Tour-Perms.jpg", [5] = "Tour-Finish.jpg",
    };

    static readonly IEasingFunction PageEase = new CubicBezier(0.32, 0.72, 0, 1);
    static readonly IEasingFunction RevealEase = new CubicBezier(0.22, 1, 0.36, 1);
    static readonly FontFamily Heavy = new("Segoe UI");

    int step = -1;
    bool forward = true;
    bool triedShortcut;
    readonly MediaElement film = new()
    {
        LoadedBehavior = MediaState.Manual, UnloadedBehavior = MediaState.Manual, IsMuted = true, Stretch = Stretch.UniformToFill,
    };
    readonly Grid pictureLayer = new() { ClipToBounds = true };
    readonly Border leftShade = new() { IsHitTestVisible = false, Opacity = 0 };
    readonly GradientStop bottomShade = new(Color.FromArgb(191, 0, 0, 0), 1);
    readonly Grid pageHost = new() { Margin = new Thickness(56, 48, 56, 0) };
    FrameworkElement? page;
    readonly StackPanel dots = new() { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
    readonly TextBlock counter = new() { FontFamily = Ui.Mono, FontSize = 11, FontWeight = FontWeights.Medium, Foreground = Ui.White(0.5), VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(16, 0, 0, 0) };
    readonly TextBlock back = new() { Text = "Back", FontSize = 13, FontWeight = FontWeights.SemiBold, Foreground = Ui.White(0.7), VerticalAlignment = VerticalAlignment.Center, Padding = new Thickness(10, 6, 10, 6), Cursor = Cursors.Hand, Background = Brushes.Transparent, Margin = new Thickness(0, 0, 16, 0) };
    readonly TextBlock continueText = new() { FontSize = 14, FontWeight = FontWeights.Bold, Foreground = Brushes.Black, VerticalAlignment = VerticalAlignment.Center };

    // The shortcut page's keys, following the real ones.
    readonly DispatcherTimer poll = new(DispatcherPriority.Render) { Interval = TimeSpan.FromMilliseconds(1000.0 / 60) };
    BigKey? keyControl, keyAlt, keyA;
    TextBlock? shortcutTitle, shortcutText;
    FrameworkElement? check;

    // The privacy page's switches, looked at again every second and a half.
    readonly DispatcherTimer privacyTimer = new() { Interval = TimeSpan.FromSeconds(1.5) };
    readonly List<Action> privacyRefresh = new();

    WelcomeWindow()
    {
        Title = "Welcome to Isola";
        Width = 860;
        Height = 580;
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.NoResize;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        Background = Brushes.Black;
        Foreground = Brushes.White;
        FontFamily = Ui.Text;
        UseLayoutRounding = true;
        using (var stream = typeof(WelcomeWindow).Assembly.GetManifestResourceStream("Isola.ico"))
            if (stream is not null)
                Icon = BitmapFrame.Create(stream, BitmapCreateOptions.None, BitmapCacheOption.OnLoad);

        var root = new Grid();
        // The film, on the first page only, gone (not frozen) behind the others.
        if (FilmPath() is { } path)
        {
            film.Source = new Uri(path);
            film.MediaEnded += (_, _) =>
            {
                film.Position = TimeSpan.Zero;
                film.Play();
            };
            film.MediaFailed += (_, _) => film.Visibility = Visibility.Collapsed;
            root.Children.Add(film);
        }
        root.Children.Add(pictureLayer);
        // Darker to the left and at the bottom, where the words are.
        leftShade.Background = new LinearGradientBrush(
            new GradientStopCollection { new(Color.FromArgb(140, 0, 0, 0), 0), new(Color.FromArgb(31, 0, 0, 0), 1) },
            new Point(0, 0.5), new Point(0.7, 0.5));
        root.Children.Add(leftShade);
        root.Children.Add(new Border
        {
            IsHitTestVisible = false,
            Background = new LinearGradientBrush(new GradientStopCollection { new(Colors.Transparent, 0.5), bottomShade }, 90),
        });

        var column = new DockPanel();
        var bar = Bar();
        DockPanel.SetDock(bar, Dock.Bottom);
        column.Children.Add(bar);
        column.Children.Add(pageHost);
        root.Children.Add(column);

        // Moved by its top edge, as a title bar; closed with the button in its corner.
        var grip = new Border { Height = 44, VerticalAlignment = VerticalAlignment.Top, Background = Brushes.Transparent };
        grip.MouseLeftButtonDown += (_, e) => { if (e.ButtonState == MouseButtonState.Pressed) DragMove(); };
        root.Children.Add(grip);
        var close = Ui.Round(Ui.Close, 28, Close, 10);
        close.HorizontalAlignment = HorizontalAlignment.Right;
        close.VerticalAlignment = VerticalAlignment.Top;
        close.Margin = new Thickness(0, 14, 14, 0);
        close.ToolTip = "Close";
        root.Children.Add(close);
        Content = root;

        poll.Tick += (_, _) => PollKeys();
        privacyTimer.Tick += (_, _) => { foreach (var refresh in privacyRefresh) refresh(); };
        IslandWindow.HotKeyPressed += ShortcutWorked;
        SourceInitialized += (_, _) =>
        {
            // Rounded corners on Windows 11, as its own windows have.
            var corner = 2;
            DwmSetWindowAttribute(new WindowInteropHelper(this).Handle, 33, ref corner, sizeof(int));
        };
        KeyDown += (_, e) => { if (e.Key == Key.Enter) Advance(); };
        Loaded += (_, _) => { if (step == 0) film.Play(); };
        Closed += (_, _) =>
        {
            IslandWindow.HotKeyPressed -= ShortcutWorked;
            poll.Stop();
            privacyTimer.Stop();
            film.Stop();
            film.Close();
            Settings.Current.Onboarded = true;
            Settings.Save();
            shown = null;
        };
        Go(0);
    }

    // MARK: The bar

    FrameworkElement Bar()
    {
        var bar = new DockPanel { Margin = new Thickness(56, 22, 56, 30), LastChildFill = false };
        var left = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        left.Children.Add(dots);
        left.Children.Add(counter);
        DockPanel.SetDock(left, Dock.Left);
        bar.Children.Add(left);

        var pill = Pill(continueText, Advance);
        DockPanel.SetDock(pill, Dock.Right);
        bar.Children.Add(pill);
        back.MouseLeftButtonUp += (_, _) => { if (step > 0) Go(step - 1); };
        DockPanel.SetDock(back, Dock.Right);
        bar.Children.Add(back);
        return bar;
    }

    void Advance()
    {
        if (step == Steps - 1) Close();
        else Go(step + 1);
    }

    void UpdateBar()
    {
        dots.Children.Clear();
        for (var i = 0; i < Steps; i++)
            dots.Children.Add(new Border
            {
                Width = i == step ? 28 : 8, Height = 4, CornerRadius = new CornerRadius(2),
                Background = Ui.White(i <= step ? 0.95 : 0.22), Margin = new Thickness(i == 0 ? 0 : 6, 0, 0, 0),
            });
        counter.Text = $"{step + 1:00} / {Steps:00}";
        back.Visibility = step > 0 ? Visibility.Visible : Visibility.Collapsed;
        continueText.Text = step == Steps - 1 ? "Start using Isola" : "Continue";
    }

    // MARK: Moving between pages

    void Go(int to)
    {
        if (to == step) return;
        forward = to > step;
        var from = step;
        step = to;
        UpdateBar();

        // The film plays on the first page only.
        if (film.Source is not null)
        {
            if (step == 0) film.Play();
            film.BeginAnimation(OpacityProperty, new DoubleAnimation(step == 0 ? 1 : 0, TimeSpan.FromSeconds(0.6)) { EasingFunction = new SineEase() });
            if (step != 0) Tools.After(0.6, () => { if (step != 0) film.Pause(); });
        }
        ShowPicture(from);
        leftShade.BeginAnimation(OpacityProperty, new DoubleAnimation(pictures.ContainsKey(step) ? 1 : 0, TimeSpan.FromSeconds(0.6)));
        bottomShade.BeginAnimation(GradientStop.ColorProperty, new ColorAnimation(Color.FromArgb((byte)(step == 0 ? 191 : 140), 0, 0, 0), TimeSpan.FromSeconds(0.6)));

        // The old page goes one way, out of focus; the new one comes in from the other.
        if (page is { } old)
        {
            Slide(old, 0, forward ? -60 : 60, 1, 0, 0, 14);
            Tools.After(0.7, () => pageHost.Children.Remove(old));
        }
        poll.Stop();
        privacyTimer.Stop();
        privacyRefresh.Clear();
        page = step switch
        {
            0 => Welcome(),
            1 => Shortcut(),
            2 => Opening(),
            3 => TryThese(),
            4 => Privacy(),
            _ => Finish(),
        };
        page.VerticalAlignment = VerticalAlignment.Bottom;
        page.HorizontalAlignment = HorizontalAlignment.Left;
        pageHost.Children.Add(page);
        Slide(page, forward ? 60 : -60, 0, 0, 1, 14, 0);
        if (step == 1) poll.Start();
        if (step == 4) privacyTimer.Start();
    }

    static void Slide(FrameworkElement e, double fromX, double toX, double fromOpacity, double toOpacity, double fromBlur, double toBlur)
    {
        var move = new TranslateTransform(fromX, 0);
        e.RenderTransform = move;
        var blur = new BlurEffect { Radius = fromBlur };
        e.Effect = blur;
        var time = TimeSpan.FromSeconds(0.7);
        move.BeginAnimation(TranslateTransform.XProperty, new DoubleAnimation(fromX, toX, time) { EasingFunction = PageEase });
        e.BeginAnimation(OpacityProperty, new DoubleAnimation(fromOpacity, toOpacity, time) { EasingFunction = PageEase });
        var focus = new DoubleAnimation(fromBlur, toBlur, time) { EasingFunction = PageEase };
        // Sharp again once it has arrived, so the text isn't drawn through a blur.
        if (toBlur == 0) focus.Completed += (_, _) => { if (e.Effect == blur) e.Effect = null; };
        blur.BeginAnimation(BlurEffect.RadiusProperty, focus);
    }

    /// <summary>
    /// The new page's picture fades in on top of the old, which stays whole until it is nearly covered, so nothing
    /// behind shows through, forward or back. Each drifts a little closer while it is shown.
    /// </summary>
    void ShowPicture(int from)
    {
        var old = new List<UIElement>();
        foreach (UIElement child in pictureLayer.Children) old.Add(child);
        if (pictures.TryGetValue(step, out var name) && LoadPicture(name) is { } source)
        {
            var scale = new ScaleTransform(1, 1);
            var image = new Image { Source = source, Stretch = Stretch.UniformToFill, RenderTransform = scale, RenderTransformOrigin = new Point(0.5, 0.5), Opacity = 0 };
            pictureLayer.Children.Add(image);
            image.BeginAnimation(OpacityProperty, new DoubleAnimation(1, TimeSpan.FromSeconds(0.6)) { EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut } });
            var drift = new DoubleAnimation(1.045, TimeSpan.FromSeconds(14)) { EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut } };
            scale.BeginAnimation(ScaleTransform.ScaleXProperty, drift);
            scale.BeginAnimation(ScaleTransform.ScaleYProperty, drift);
        }
        foreach (var child in old)
        {
            var fade = new DoubleAnimation(0, TimeSpan.FromSeconds(0.35)) { BeginTime = TimeSpan.FromSeconds(0.5) };
            fade.Completed += (_, _) => pictureLayer.Children.Remove(child);
            child.BeginAnimation(OpacityProperty, fade);
        }
    }

    static BitmapSource? LoadPicture(string name)
    {
        using var stream = typeof(WelcomeWindow).Assembly.GetManifestResourceStream(name);
        if (stream is null) return null;
        var image = new BitmapImage();
        image.BeginInit();
        image.CacheOption = BitmapCacheOption.OnLoad;
        image.StreamSource = stream;
        image.EndInit();
        image.Freeze();
        return image;
    }

    /// <summary>The film, written out next to Isola's settings the first time, since a film plays from a file.</summary>
    static string? FilmPath()
    {
        try
        {
            using var stream = typeof(WelcomeWindow).Assembly.GetManifestResourceStream("Welcome.mp4");
            if (stream is null) return null;
            var folder = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Isola");
            Directory.CreateDirectory(folder);
            var path = System.IO.Path.Combine(folder, "Welcome.mp4");
            if (!File.Exists(path) || new FileInfo(path).Length != stream.Length)
            {
                using var file = File.Create(path);
                stream.CopyTo(file);
            }
            return path;
        }
        catch { return null; }
    }

    // MARK: Pages

    FrameworkElement Welcome()
    {
        var stack = new StackPanel();
        stack.Children.Add(Eyebrow("Welcome to Isola", 0.05));
        stack.Children.Add(Reveal(Headline("Your desktop,", 76), 0.12));
        var alive = Headline("but alive.", 76);
        ((TextBlock)((Viewbox)alive).Child).Foreground = new LinearGradientBrush(
            new GradientStopCollection { new(Color.FromRgb(255, 158, 107), 0), new(Color.FromRgb(255, 97, 158), 0.5), new(Color.FromRgb(158, 128, 255), 1) },
            new Point(0, 0.5), new Point(1, 0.5));
        stack.Children.Add(Reveal(alive, 0.22));
        var text = Body("Music, files, your clipboard and what your PC is doing, at the top of the screen, with a set of tools a few keys away. Point at the top of the screen to open it.", 15, 0.72, 440);
        text.Margin = new Thickness(0, 18, 0, 0);
        stack.Children.Add(Reveal(text, 0.34));
        return stack;
    }

    /// <summary>The one shortcut worth learning, on big keys, and a moment to try it. The keys go down as you press them.</summary>
    FrameworkElement Shortcut()
    {
        var stack = new StackPanel();
        stack.Children.Add(Eyebrow("From anywhere", 0.05));
        var headline = Headline(triedShortcut ? "That's it." : "Press it once.", 58);
        shortcutTitle = (TextBlock)((Viewbox)headline).Child;
        stack.Children.Add(Reveal(headline, 0.1));
        shortcutText = Body(ShortcutText(), 14, 0.7, 480);
        shortcutText.Margin = new Thickness(0, 8, 0, 0);
        stack.Children.Add(Reveal(shortcutText, 0.16));

        var keys = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 30, 0, 0) };
        keyControl = new BigKey("", "Ctrl", 118);
        keyAlt = new BigKey("", "Alt", 118) { Margin = new Thickness(14, 0, 0, 0) };
        keyA = new BigKey("A", "", 92) { Margin = new Thickness(14, 0, 0, 0) };
        keys.Children.Add(keyControl);
        keys.Children.Add(keyAlt);
        keys.Children.Add(keyA);
        var tick = new Border
        {
            Width = 34, Height = 34, CornerRadius = new CornerRadius(17), Background = Ui.Brush(Ui.Green),
            Child = Ui.Glyph(Ui.Check, 16), Margin = new Thickness(22, 0, 0, 6), VerticalAlignment = VerticalAlignment.Center,
            RenderTransform = new ScaleTransform(0.4, 0.4), RenderTransformOrigin = new Point(0.5, 0.5), Opacity = 0,
        };
        check = tick;
        keys.Children.Add(tick);
        if (triedShortcut) ShowDone(false);
        stack.Children.Add(Reveal(keys, 0.24));
        return stack;
    }

    string ShortcutText() => triedShortcut
        ? "The island opened. Press the same keys to put it away, from any app."
        : "Ctrl, Alt and A open the island from any app, without reaching for the mouse. Try it now.";

    void ShortcutWorked()
    {
        if (step != 1 || triedShortcut) return;
        triedShortcut = true;
        if (shortcutTitle is not null) shortcutTitle.Text = "That's it.";
        if (shortcutText is not null) shortcutText.Text = ShortcutText();
        ShowDone(true);
    }

    void ShowDone(bool animate)
    {
        foreach (var key in new[] { keyControl, keyAlt, keyA }) key?.SetDone(true, animate);
        if (check is null) return;
        var ms = TimeSpan.FromMilliseconds(animate ? 450 : 0);
        var spring = new BackEase { Amplitude = 0.5, EasingMode = EasingMode.EaseOut };
        var scale = (ScaleTransform)check.RenderTransform;
        scale.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(1, ms) { EasingFunction = spring });
        scale.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(1, ms) { EasingFunction = spring });
        check.BeginAnimation(OpacityProperty, new DoubleAnimation(1, ms));
    }

    /// <summary>Which of Ctrl, Alt and A are down, about 60 times a second while the shortcut page shows.</summary>
    void PollKeys()
    {
        var control = Native.IsDown(Native.VK_CONTROL);
        var alt = Native.IsDown(Native.VK_MENU);
        var a = Native.IsDown(0x41);
        keyControl?.SetHeld(control);
        keyAlt?.SetHeld(alt);
        keyA?.SetHeld(a);
        // With the island's shortcut turned off, all three down together still counts as trying it.
        if (control && alt && a && !Settings.Current.HotKey) ShortcutWorked();
    }

    FrameworkElement Opening()
    {
        var stack = new StackPanel();
        stack.Children.Add(Eyebrow("Your way", 0.05));
        stack.Children.Add(Reveal(Headline("How should it open?", 52), 0.1));
        var cards = new Grid { Margin = new Thickness(0, 22, 0, 0), Width = 748 };
        var ways = new[] { OpenWith.Hover, OpenWith.Click, OpenWith.Scroll };
        var made = new List<WayCard>();
        for (var i = 0; i < ways.Length; i++)
        {
            cards.ColumnDefinitions.Add(new ColumnDefinition());
            var way = ways[i];
            var card = new WayCard(way, Settings.Current.OpenWith == way)
            {
                Margin = new Thickness(i == 0 ? 0 : 6, 0, i == ways.Length - 1 ? 0 : 6, 0),
            };
            card.Chosen += () =>
            {
                Settings.Current.OpenWith = way;
                Settings.Save();
                foreach (var c in made) c.SetChosen(c.Way == way);
            };
            made.Add(card);
            Grid.SetColumn(card, i);
            cards.Children.Add(Reveal(card, 0.18 + i * 0.07));
        }
        stack.Children.Add(cards);
        var note = Body("Change it whenever you like, in Settings, Island.", 11.5, 0.45);
        note.Margin = new Thickness(0, 22, 0, 0);
        stack.Children.Add(Reveal(note, 0.4));
        return stack;
    }

    FrameworkElement TryThese()
    {
        var stack = new StackPanel();
        stack.Children.Add(Eyebrow("Four things to try", 0.05));
        stack.Children.Add(Reveal(Headline("Try these first.", 52), 0.1));
        var grid = new Grid { Margin = new Thickness(0, 16, 0, 0), Width = 748 };
        grid.ColumnDefinitions.Add(new ColumnDefinition());
        grid.ColumnDefinitions.Add(new ColumnDefinition());
        grid.RowDefinitions.Add(new RowDefinition());
        grid.RowDefinitions.Add(new RowDefinition());
        var tips = new (string title, string text, string? keys)[]
        {
            ("Drag a file to the top of the screen", "It drops into the File Tray. Shake it as you drag for the Basket.", null),
            ("The Ring of tools", "Capture, copy text, dictate, pick a colour, snap a window.", Tools.Label(Tools.Shortcut.Ring)),
            ("Capture and mark up", "Arrows, boxes, blur and text, then copy it or keep it.", Tools.Label(Tools.Shortcut.Capture)),
            ("Snap a window", "Halves with the arrows, quarters with U I J K, thirds with D F G.", Tools.Label(Tools.Shortcut.SnapLeft)),
        };
        for (var i = 0; i < tips.Length; i++)
        {
            var tile = Tip(i + 1, tips[i].title, tips[i].text, tips[i].keys);
            var column = i % 2;
            tile.Margin = new Thickness(column == 0 ? 0 : 6, i < 2 ? 0 : 6, column == 0 ? 6 : 0, i < 2 ? 6 : 0);
            Grid.SetColumn(tile, column);
            Grid.SetRow(tile, i / 2);
            grid.Children.Add(Reveal(tile, 0.16 + (i + 1) * 0.06));
        }
        stack.Children.Add(grid);
        return stack;
    }

    FrameworkElement Tip(int n, string title, string text, string? keys)
    {
        var stack = new StackPanel();
        var top = new DockPanel { LastChildFill = false, Margin = new Thickness(0, 0, 0, 8) };
        var number = new TextBlock { Text = $"{n:00}", FontFamily = Heavy, FontSize = 30, FontWeight = FontWeights.Black, Foreground = Ui.White(0.9) };
        DockPanel.SetDock(number, Dock.Left);
        top.Children.Add(number);
        if (keys is not null)
        {
            var caps = KeyCaps(keys);
            caps.VerticalAlignment = VerticalAlignment.Top;
            caps.Margin = new Thickness(12, 6, 0, 0);
            DockPanel.SetDock(caps, Dock.Right);
            top.Children.Add(caps);
        }
        stack.Children.Add(top);
        stack.Children.Add(new TextBlock { Text = title, FontSize = 14, FontWeight = FontWeights.Bold, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 8) });
        stack.Children.Add(Body(text, 12, 0.62));
        return Glass(stack, 18, new Thickness(16), minHeight: 128);
    }

    FrameworkElement Privacy()
    {
        var stack = new StackPanel();
        stack.Children.Add(Eyebrow("Privacy", 0.05));
        stack.Children.Add(Reveal(Headline("Two switches.", 52), 0.1));
        var lead = Body("Only dictation needs them. Windows turns what you say into text with its online speech service.", 14, 0.65);
        lead.Margin = new Thickness(0, 6, 0, 0);
        stack.Children.Add(Reveal(lead, 0.16));
        var rows = new StackPanel { Margin = new Thickness(0, 22, 0, 0), Width = 748 };
        var mic = Permission("", "Microphone", "Lets Isola hear you while you dictate, and nothing else.", MicrophoneAllowed, "ms-settings:privacy-microphone");
        var speech = Permission("", "Online speech recognition", "Windows' own switch for dictation in apps, in Privacy and security, Speech.", SpeechAllowed, "ms-settings:privacy-speech");
        speech.Margin = new Thickness(0, 10, 0, 0);
        rows.Children.Add(Reveal(mic, 0.24));
        rows.Children.Add(Reveal(speech, 0.32));
        stack.Children.Add(rows);
        var note = Body("Allow opens Windows Settings at the right switch. Capturing the screen and reading its text need no permission, and the text is read on this PC.", 11.5, 0.45, 748);
        note.Margin = new Thickness(0, 22, 0, 0);
        stack.Children.Add(Reveal(note, 0.4));
        return stack;
    }

    FrameworkElement Permission(string glyph, string title, string text, Func<bool> granted, string settings)
    {
        var row = new DockPanel { LastChildFill = true };
        var icon = new Border { Width = 42, Height = 42, CornerRadius = new CornerRadius(21), Background = Ui.White(0.12), Child = Ui.Glyph(glyph, 18), Margin = new Thickness(0, 0, 14, 0) };
        DockPanel.SetDock(icon, Dock.Left);
        row.Children.Add(icon);

        var allowed = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        allowed.Children.Add(Ui.Glyph(Ui.Check, 12, Ui.Brush(Ui.Green)));
        allowed.Children.Add(new TextBlock { Text = "Allowed", FontSize = 12, FontWeight = FontWeights.SemiBold, Foreground = Ui.Brush(Ui.Green), Margin = new Thickness(6, 0, 0, 0) });
        var allow = Pill(new TextBlock { Text = "Allow", FontSize = 12, FontWeight = FontWeights.Bold, Foreground = Brushes.Black, VerticalAlignment = VerticalAlignment.Center },
            () => Launch(settings), small: true);
        var right = new Grid { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(14, 0, 0, 0) };
        right.Children.Add(allowed);
        right.Children.Add(allow);
        DockPanel.SetDock(right, Dock.Right);
        row.Children.Add(right);

        var words = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        words.Children.Add(new TextBlock { Text = title, FontSize = 15, FontWeight = FontWeights.Bold });
        var detail = Body(text, 12, 0.62);
        detail.Margin = new Thickness(0, 2, 0, 0);
        words.Children.Add(detail);
        row.Children.Add(words);

        bool? was = null;
        void Refresh()
        {
            var on = granted();
            if (on == was) return;
            was = on;
            allowed.Visibility = on ? Visibility.Visible : Visibility.Collapsed;
            allow.Visibility = on ? Visibility.Collapsed : Visibility.Visible;
            if (on) Pop(allowed);
        }
        Refresh();
        privacyRefresh.Add(Refresh);
        return Glass(row, 16, new Thickness(14));
    }

    static void Pop(FrameworkElement e)
    {
        var scale = new ScaleTransform(0.6, 0.6);
        e.RenderTransform = scale;
        e.RenderTransformOrigin = new Point(0.5, 0.5);
        var spring = new BackEase { Amplitude = 0.4, EasingMode = EasingMode.EaseOut };
        scale.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(1, TimeSpan.FromMilliseconds(400)) { EasingFunction = spring });
        scale.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(1, TimeSpan.FromMilliseconds(400)) { EasingFunction = spring });
        e.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(250)));
    }

    /// <summary>Microphone access for desktop apps, in Windows' privacy settings: on unless turned off.</summary>
    static bool MicrophoneAllowed()
    {
        const string store = @"Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone";
        try
        {
            using var all = Registry.CurrentUser.OpenSubKey(store);
            using var desktop = Registry.CurrentUser.OpenSubKey(store + @"\NonPackaged");
            return !"Deny".Equals(all?.GetValue("Value") as string, StringComparison.OrdinalIgnoreCase)
                && !"Deny".Equals(desktop?.GetValue("Value") as string, StringComparison.OrdinalIgnoreCase);
        }
        catch { return true; }
    }

    /// <summary>Online speech recognition, which dictation in apps needs.</summary>
    static bool SpeechAllowed()
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy");
            return key?.GetValue("HasAccepted") is int accepted && accepted == 1;
        }
        catch { return false; }
    }

    FrameworkElement Finish()
    {
        var stack = new StackPanel();
        stack.Children.Add(Eyebrow("All done", 0.05));
        var set = Headline("You're set.", 92);
        ((TextBlock)((Viewbox)set).Child).Foreground = new LinearGradientBrush(Colors.White, Color.FromRgb(255, 191, 158), 90);
        stack.Children.Add(Reveal(set, 0.12));
        var text = Body("Change anything in Settings: the gear in the island, or Isola's icon by the clock.", 15, 0.7, 460);
        text.Margin = new Thickness(0, 14, 0, 0);
        stack.Children.Add(Reveal(text, 0.24));

        var row = new DockPanel { LastChildFill = false, Width = 320 };
        var label = new TextBlock { Text = "Open Isola when I log in", FontSize = 13, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center };
        DockPanel.SetDock(label, Dock.Left);
        row.Children.Add(label);
        var toggle = SettingsWindow.Switch(Settings.Current.LaunchAtLogin, v => Settings.Current.LaunchAtLogin = v);
        toggle.Margin = new Thickness(16, 0, 0, 0);
        DockPanel.SetDock(toggle, Dock.Right);
        row.Children.Add(toggle);
        var glass = Glass(row, 14, new Thickness(16, 12, 16, 12));
        glass.HorizontalAlignment = HorizontalAlignment.Left;
        glass.Margin = new Thickness(0, 26, 0, 0);
        stack.Children.Add(Reveal(glass, 0.34));
        return stack;
    }

    // MARK: Pieces

    /// <summary>Heavy display type, as large as fits.</summary>
    static FrameworkElement Headline(string text, double size) => new Viewbox
    {
        StretchDirection = StretchDirection.DownOnly, MaxWidth = 748, HorizontalAlignment = HorizontalAlignment.Left,
        Child = new TextBlock
        {
            Text = text, FontFamily = Heavy, FontSize = size, FontWeight = FontWeights.Black, Foreground = Brushes.White,
            Effect = new DropShadowEffect { Color = Colors.Black, Opacity = 0.18, BlurRadius = 40, ShadowDepth = 8, Direction = 270 },
        },
    };

    static TextBlock Body(string text, double size, double opacity, double maxWidth = double.PositiveInfinity) => new()
    {
        Text = text, FontSize = size, FontWeight = size >= 14 ? FontWeights.Medium : FontWeights.Normal, Foreground = Ui.White(opacity),
        TextWrapping = TextWrapping.Wrap, MaxWidth = maxWidth, LineHeight = size * 1.4, HorizontalAlignment = HorizontalAlignment.Left,
    };

    /// <summary>The small label over a headline: a short line, then spaced capitals set in mono.</summary>
    static FrameworkElement Eyebrow(string text, double delay)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 10), Opacity = 0.8 };
        row.Children.Add(new Border { Width = 18, Height = 2, CornerRadius = new CornerRadius(1), Background = Brushes.White, VerticalAlignment = VerticalAlignment.Center });
        row.Children.Add(new TextBlock
        {
            Text = string.Join(" ", text.ToUpperInvariant().ToCharArray()), FontFamily = Ui.Mono, FontSize = 11,
            FontWeight = FontWeights.SemiBold, Margin = new Thickness(8, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center,
        });
        return Reveal(row, delay);
    }

    /// <summary>Comes in once, a beat after the page: up a little, out of a blur, into focus.</summary>
    static FrameworkElement Reveal(FrameworkElement content, double delay)
    {
        var host = new Border { Child = content, Opacity = 0, HorizontalAlignment = content.HorizontalAlignment };
        var move = new TranslateTransform(0, 18);
        host.RenderTransform = move;
        var blur = new BlurEffect { Radius = 10 };
        host.Effect = blur;
        var begin = TimeSpan.FromSeconds(delay);
        var time = TimeSpan.FromSeconds(0.9);
        host.BeginAnimation(OpacityProperty, new DoubleAnimation(1, time) { BeginTime = begin, EasingFunction = RevealEase });
        move.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(0, time) { BeginTime = begin, EasingFunction = RevealEase });
        var focus = new DoubleAnimation(0, time) { BeginTime = begin, EasingFunction = RevealEase };
        focus.Completed += (_, _) => host.Effect = null;
        blur.BeginAnimation(BlurEffect.RadiusProperty, focus);
        return host;
    }

    /// <summary>Frosted glass with a hairline edge, lighter at the top as if lit from above.</summary>
    static Border Glass(UIElement child, double radius, Thickness padding, double minHeight = 0) => new()
    {
        Child = child, CornerRadius = new CornerRadius(radius), Padding = padding, MinHeight = minHeight,
        Background = new LinearGradientBrush(Color.FromArgb(150, 52, 52, 58), Color.FromArgb(130, 30, 30, 34), 90),
        BorderBrush = new LinearGradientBrush(Color.FromArgb(90, 255, 255, 255), Color.FromArgb(15, 255, 255, 255), 90),
        BorderThickness = new Thickness(0.8),
    };

    static Border KeyCaps(string keys) => new()
    {
        Child = new TextBlock { Text = keys, FontSize = 11, FontWeight = FontWeights.Medium, Foreground = Brushes.White },
        Padding = new Thickness(7, 3, 7, 3), CornerRadius = new CornerRadius(5), Background = Ui.White(0.1),
        BorderBrush = Ui.White(0.16), BorderThickness = new Thickness(1),
    };

    /// <summary>White capsule, black type: the one thing on the page to press. It gives a little under the pointer.</summary>
    static Border Pill(TextBlock text, Action click, bool small = false)
    {
        var scale = new ScaleTransform(1, 1);
        var glow = new DropShadowEffect { Color = Colors.White, ShadowDepth = 0, BlurRadius = 16, Opacity = 0 };
        var pill = new Border
        {
            Child = text, Height = small ? 30 : 40, CornerRadius = new CornerRadius(small ? 15 : 20), Background = Brushes.White,
            Padding = new Thickness(small ? 16 : 24, 0, small ? 16 : 24, 0), Cursor = Cursors.Hand, Effect = glow,
            RenderTransform = scale, RenderTransformOrigin = new Point(0.5, 0.5), VerticalAlignment = VerticalAlignment.Center,
        };
        void To(double size, double ms)
        {
            var ease = new BackEase { Amplitude = 0.3, EasingMode = EasingMode.EaseOut };
            scale.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(size, TimeSpan.FromMilliseconds(ms)) { EasingFunction = ease });
            scale.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(size, TimeSpan.FromMilliseconds(ms)) { EasingFunction = ease });
        }
        pill.MouseEnter += (_, _) => { To(1.03, 250); glow.BeginAnimation(DropShadowEffect.OpacityProperty, new DoubleAnimation(0.35, TimeSpan.FromMilliseconds(250))); };
        pill.MouseLeave += (_, _) => { To(1, 250); glow.BeginAnimation(DropShadowEffect.OpacityProperty, new DoubleAnimation(0, TimeSpan.FromMilliseconds(250))); };
        pill.MouseLeftButtonDown += (_, e) => { e.Handled = true; To(0.95, 100); };
        pill.MouseLeftButtonUp += (_, e) =>
        {
            e.Handled = true;
            To(pill.IsMouseOver ? 1.03 : 1, 300);
            click();
        };
        return pill;
    }

    static void Launch(string uri)
    {
        try { System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(uri) { UseShellExecute = true }); }
        catch { }
    }

    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

    /// <summary>A big keyboard key, lit from above, that sinks when pressed and glows green once the shortcut worked.</summary>
    sealed class BigKey : Grid
    {
        readonly Border face;
        readonly TranslateTransform sink = new();
        readonly DropShadowEffect glow = new() { ShadowDepth = 0, BlurRadius = 36, Opacity = 0 };
        readonly GradientStop top = new(Color.FromRgb(71, 71, 71), 0), bottom = new(Color.FromRgb(43, 43, 43), 1);
        bool held, done;

        public BigKey(string symbol, string label, double width)
        {
            Width = width;
            Height = 98;
            Children.Add(new Border { Height = 92, VerticalAlignment = VerticalAlignment.Bottom, CornerRadius = new CornerRadius(18), Background = Ui.Brush(Color.FromRgb(15, 15, 15)) });
            var inside = new Grid();
            if (symbol.Length > 0)
                inside.Children.Add(new TextBlock
                {
                    Text = symbol, FontSize = 30, FontWeight = FontWeights.SemiBold, Foreground = Brushes.White,
                    HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 10, 16, 0),
                });
            if (label.Length > 0)
                inside.Children.Add(new TextBlock
                {
                    Text = label, FontSize = 20, FontWeight = FontWeights.SemiBold, Foreground = Ui.White(0.85),
                    HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Bottom, Margin = new Thickness(14, 0, 0, 12),
                });
            face = new Border
            {
                Height = 92, VerticalAlignment = VerticalAlignment.Top, CornerRadius = new CornerRadius(18),
                Background = new LinearGradientBrush(new GradientStopCollection { top, bottom }, 90),
                BorderBrush = Ui.White(0.22), BorderThickness = new Thickness(1), Child = inside,
                RenderTransform = sink, Effect = glow,
            };
            Children.Add(face);
        }

        public void SetHeld(bool now)
        {
            if (now == held) return;
            held = now;
            // Down quickly; back up with a little bounce.
            IEasingFunction ease = now ? new CubicEase { EasingMode = EasingMode.EaseOut } : new ElasticEase { Oscillations = 1, Springiness = 6, EasingMode = EasingMode.EaseOut };
            sink.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(now ? 5 : 0, TimeSpan.FromMilliseconds(now ? 90 : 420)) { EasingFunction = ease });
            var ms = TimeSpan.FromMilliseconds(120);
            top.BeginAnimation(GradientStop.ColorProperty, new ColorAnimation(now ? Color.FromRgb(56, 56, 56) : Color.FromRgb(71, 71, 71), ms));
            bottom.BeginAnimation(GradientStop.ColorProperty, new ColorAnimation(now ? Color.FromRgb(33, 33, 33) : Color.FromRgb(43, 43, 43), ms));
            face.BorderBrush = Ui.White(now ? 0.4 : 0.22);
            Glow(true);
        }

        public void SetDone(bool now, bool animate)
        {
            done = now;
            Glow(animate);
        }

        void Glow(bool animate)
        {
            glow.Color = done ? Ui.Green : Colors.White;
            var to = done ? 0.35 : held ? 0.18 : 0;
            glow.BeginAnimation(DropShadowEffect.OpacityProperty, new DoubleAnimation(to, TimeSpan.FromMilliseconds(animate ? 300 : 0)));
        }
    }

    /// <summary>One way to open the island, as a card with a small moving picture of it.</summary>
    sealed class WayCard : Border
    {
        public OpenWith Way { get; }
        public event Action? Chosen;
        readonly ScaleTransform scale = new(1, 1);

        public WayCard(OpenWith way, bool chosen)
        {
            Way = way;
            Cursor = Cursors.Hand;
            CornerRadius = new CornerRadius(18);
            Padding = new Thickness(12);
            Background = new LinearGradientBrush(Color.FromArgb(150, 52, 52, 58), Color.FromArgb(130, 30, 30, 34), 90);
            BorderThickness = new Thickness(2);
            RenderTransform = scale;
            RenderTransformOrigin = new Point(0.5, 0.5);

            // The picture: the island at the top of a small screen, and the pointer doing what opens it.
            var picture = new Grid { Height = 96, ClipToBounds = true };
            picture.Children.Add(new Border { CornerRadius = new CornerRadius(12), Background = Ui.White(0.06) });
            var island = new Border
            {
                Width = 64, Height = 16, CornerRadius = new CornerRadius(8), Background = Brushes.Black, BorderBrush = Ui.White(0.18),
                BorderThickness = new Thickness(0.5), VerticalAlignment = VerticalAlignment.Top, HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 8, 0, 0),
            };
            picture.Children.Add(island);
            var pointer = new Canvas { Width = 20, Height = 24, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Top, IsHitTestVisible = false };
            pointer.Children.Add(new System.Windows.Shapes.Path
            {
                Data = Geometry.Parse("M0,0 L0,17 L4.5,13 L7.5,20 L10.5,18.7 L7.6,12 L13,12 Z"), Fill = Brushes.White, Stroke = Brushes.Black,
                StrokeThickness = 1, StrokeLineJoin = PenLineJoin.Round,
            });
            if (way == OpenWith.Scroll)
            {
                var down = Ui.Glyph(Ui.Down, 9, Ui.White(0.8));
                Canvas.SetLeft(down, 14);
                Canvas.SetTop(down, -2);
                pointer.Children.Add(down);
            }
            var ring = new Ellipse { Width = 14, Height = 14, Stroke = Ui.White(0.8), StrokeThickness = 1.5, Opacity = 0 };
            Canvas.SetLeft(ring, -7);
            Canvas.SetTop(ring, -7);
            if (way == OpenWith.Click) pointer.Children.Insert(0, ring);
            var move = new TranslateTransform(34, 62);
            pointer.RenderTransform = move;
            picture.Children.Add(pointer);

            var words = new StackPanel { Margin = new Thickness(0, 12, 0, 0) };
            words.Children.Add(new TextBlock { Text = Title(way), FontSize = 15, FontWeight = FontWeights.Bold });
            words.Children.Add(new TextBlock { Text = Detail(way), FontSize = 11.5, Foreground = Ui.White(0.6), Margin = new Thickness(0, 2, 0, 0), TextWrapping = TextWrapping.Wrap });
            var stack = new StackPanel();
            stack.Children.Add(picture);
            stack.Children.Add(words);
            Child = stack;

            // Over and over: the pointer goes up to the island, and it grows.
            var phase = TimeSpan.FromSeconds(1.4);
            var ease = new SineEase { EasingMode = EasingMode.EaseInOut };
            DoubleAnimation Loop(double to) => new(to, phase) { EasingFunction = ease, AutoReverse = true, RepeatBehavior = RepeatBehavior.Forever, BeginTime = TimeSpan.FromSeconds(0.4) };
            island.BeginAnimation(WidthProperty, Loop(120));
            island.BeginAnimation(HeightProperty, Loop(40));
            island.SizeChanged += (_, _) => island.CornerRadius = new CornerRadius(island.ActualHeight / 2);
            move.BeginAnimation(TranslateTransform.XProperty, Loop(6));
            move.BeginAnimation(TranslateTransform.YProperty, Loop(26));
            if (way == OpenWith.Click)
            {
                var pulse = new DoubleAnimationUsingKeyFrames { RepeatBehavior = RepeatBehavior.Forever, Duration = TimeSpan.FromSeconds(2.8), BeginTime = TimeSpan.FromSeconds(0.4) };
                pulse.KeyFrames.Add(new LinearDoubleKeyFrame(0, KeyTime.FromTimeSpan(TimeSpan.FromSeconds(1.2))));
                pulse.KeyFrames.Add(new LinearDoubleKeyFrame(1, KeyTime.FromTimeSpan(TimeSpan.FromSeconds(1.35))));
                pulse.KeyFrames.Add(new LinearDoubleKeyFrame(0, KeyTime.FromTimeSpan(TimeSpan.FromSeconds(1.7))));
                ring.BeginAnimation(OpacityProperty, pulse);
            }

            MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                Chosen?.Invoke();
            };
            SetChosen(chosen, false);
        }

        public void SetChosen(bool on, bool animate = true)
        {
            BorderBrush = on ? Brushes.White : Ui.White(0.08);
            var spring = new BackEase { Amplitude = 0.3, EasingMode = EasingMode.EaseOut };
            var ms = TimeSpan.FromMilliseconds(animate ? 350 : 0);
            scale.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(on ? 1.02 : 1, ms) { EasingFunction = spring });
            scale.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(on ? 1.02 : 1, ms) { EasingFunction = spring });
        }

        static string Title(OpenWith way) => way switch
        {
            OpenWith.Hover => "Point at it",
            OpenWith.Click => "Click it",
            _ => "Scroll on it",
        };

        static string Detail(OpenWith way) => way switch
        {
            OpenWith.Hover => "Opens as the pointer arrives.",
            OpenWith.Click => "Opens only when you click.",
            _ => "Scroll down on it to open.",
        };
    }
}

/// <summary>A CSS-style cubic Bézier timing curve, as the Mac's animations use.</summary>
sealed class CubicBezier : IEasingFunction
{
    readonly double x1, y1, x2, y2;

    public CubicBezier(double x1, double y1, double x2, double y2) => (this.x1, this.y1, this.x2, this.y2) = (x1, y1, x2, y2);

    static double At(double t, double a, double b) => 3 * a * t * (1 - t) * (1 - t) + 3 * b * t * t * (1 - t) + t * t * t;
    static double Slope(double t, double a, double b) => 3 * a * (1 - t) * (1 - t) + 6 * (b - a) * t * (1 - t) + 3 * (1 - b) * t * t;

    public double Ease(double time)
    {
        if (time <= 0) return 0;
        if (time >= 1) return 1;
        // Find the curve's t for this point in time, then its progress there.
        var t = time;
        for (var i = 0; i < 8; i++)
        {
            var error = At(t, x1, x2) - time;
            if (Math.Abs(error) < 1e-5) break;
            var slope = Slope(t, x1, x2);
            if (Math.Abs(slope) < 1e-6) break;
            t -= error / slope;
        }
        if (t < 0 || t > 1 || Math.Abs(At(t, x1, x2) - time) > 1e-3)
        {
            // Bisection, where Newton's method wandered off.
            double low = 0, high = 1;
            t = time;
            for (var i = 0; i < 30; i++)
            {
                var x = At(t, x1, x2);
                if (Math.Abs(x - time) < 1e-6) break;
                if (x < time) low = t; else high = t;
                t = (low + high) / 2;
            }
        }
        return At(t, y1, y2);
    }
}
