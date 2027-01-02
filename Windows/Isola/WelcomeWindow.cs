using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;
using System.Windows.Data;
using System.Windows.Automation;
using System.Windows.Shapes;
using System.Windows.Threading;
using Microsoft.Win32;

namespace Isola;

/// <summary>
/// The welcome tour, as on the Mac, the first time Isola starts (and from Settings, General): what the island does,
/// the shortcut worth knowing on big keys that go down as you press them, how the island opens, four things to try,
/// the privacy switches dictation needs, and starting at login. Uses the island’s native black cards and outline.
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

    static readonly string[] PageTitles = { "Welcome", "Shortcut", "Opening", "Tools", "Privacy", "Finish" };

    int step = -1;
    bool triedShortcut;
    readonly Grid pageHost = new() { Margin = new Thickness(48, 16, 48, 16) };
    readonly TextBlock pageTitle = Ui.Label("Welcome", 12, FontWeights.Medium, Ui.Second);
    readonly StackPanel dots = new() { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
    readonly TextBlock counter = new() { FontSize = 12, FontWeight = FontWeights.Medium, Foreground = Ui.White(Ui.Second), VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(14, 0, 0, 0) };
    readonly Button back = new();
    readonly TextBlock continueText = new() { FontSize = 14, FontWeight = FontWeights.SemiBold, Foreground = Brushes.Black, VerticalAlignment = VerticalAlignment.Center };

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
        var column = new DockPanel();
        var header = Header();
        DockPanel.SetDock(header, Dock.Top);
        column.Children.Add(header);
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
        PreviewKeyDown += (_, e) => { if (e.Key == Key.Escape) { e.Handled = true; Close(); } };
        Closed += (_, _) =>
        {
            IslandWindow.HotKeyPressed -= ShortcutWorked;
            poll.Stop();
            privacyTimer.Stop();
            Settings.Current.Onboarded = true;
            Settings.Save();
            shown = null;
        };
        Go(0);
    }

    // MARK: The header and bar

    FrameworkElement Header()
    {
        var row = new DockPanel { LastChildFill = true, Margin = new Thickness(0, 0, 0, 16) };
        var logo = new StackPanel { Orientation = Orientation.Horizontal };
        logo.Children.Add(new Image { Source = Icon, Width = 28, Height = 28, Margin = new Thickness(0, 0, 10, 0) });
        var brand = Ui.Label("Isola", 15, FontWeights.SemiBold);
        brand.VerticalAlignment = VerticalAlignment.Center;
        logo.Children.Add(brand);
        DockPanel.SetDock(logo, Dock.Left);
        row.Children.Add(logo);
        pageTitle.VerticalAlignment = VerticalAlignment.Center;
        pageTitle.HorizontalAlignment = HorizontalAlignment.Right;
        row.Children.Add(pageTitle);
        return new Border { Child = row, BorderBrush = Ui.Fill, BorderThickness = new Thickness(0, 0, 0, 1),
            Margin = new Thickness(48, 42, 48, 0) };
    }

    FrameworkElement Bar()
    {
        var bar = new DockPanel { Margin = new Thickness(0, 20, 0, 20), LastChildFill = false };
        var left = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        left.Children.Add(dots);
        left.Children.Add(counter);
        DockPanel.SetDock(left, Dock.Left);
        bar.Children.Add(left);

        var pill = Pill(continueText, Advance);
        pill.IsDefault = true;
        DockPanel.SetDock(pill, Dock.Right);
        bar.Children.Add(pill);
        back.Content = Ui.Label("Back", 13, FontWeights.SemiBold, Ui.Second);
        back.Height = 38;
        back.Padding = new Thickness(14, 0, 14, 0);
        back.Background = Brushes.Transparent;
        back.BorderBrush = Brushes.Transparent;
        back.BorderThickness = new Thickness(1);
        back.Template = ButtonTemplate(19);
        back.Cursor = Cursors.Hand;
        back.Margin = new Thickness(0, 0, 12, 0);
        back.Click += (_, _) => { if (step > 0) Go(step - 1); };
        DockPanel.SetDock(back, Dock.Right);
        bar.Children.Add(back);
        return new Border { Child = bar, BorderBrush = Ui.Fill, BorderThickness = new Thickness(0, 1, 0, 0),
            Margin = new Thickness(48, 0, 48, 0) };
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
                Width = i == step ? 24 : 7, Height = 4, CornerRadius = new CornerRadius(2),
                Background = Ui.White(i == step ? 1 : 0.2), Margin = new Thickness(i == 0 ? 0 : 5, 0, 0, 0),
            });
        counter.Text = $"{step + 1} of {Steps}";
        pageTitle.Text = PageTitles[step];
        back.Visibility = step > 0 ? Visibility.Visible : Visibility.Collapsed;
        continueText.Text = step == Steps - 1 ? "Start using Isola" : "Continue";
    }

    // MARK: Moving between pages

    void Go(int to)
    {
        if (to < 0 || to >= Steps || to == step) return;
        step = to;
        UpdateBar();

        poll.Stop();
        privacyTimer.Stop();
        privacyRefresh.Clear();
        pageHost.Children.Clear(); // Previous pages cannot be clicked while the new one arrives.
        FrameworkElement page = step switch
        {
            0 => Welcome(),
            1 => Shortcut(),
            2 => Opening(),
            3 => TryThese(),
            4 => Privacy(),
            _ => Finish(),
        };
        page.VerticalAlignment = VerticalAlignment.Center;
        page.HorizontalAlignment = HorizontalAlignment.Stretch;
        pageHost.Children.Add(page);
        if (!Ui.Still)
            page.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(220)));
        if (step == 1) poll.Start();
        if (step == 4) privacyTimer.Start();
    }

    // MARK: Pages

    FrameworkElement Welcome()
    {
        var grid = new Grid();
        grid.ColumnDefinitions.Add(new ColumnDefinition());
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(378) });
        var left = new StackPanel { Margin = new Thickness(0, 0, 32, 0), VerticalAlignment = VerticalAlignment.Center };
        left.Children.Add(Headline("Your PC,\nwithin reach.", 37));
        var text = Body("Music, files, your clipboard and little things happening on your PC. A set of tools at the top of your screen.", 15, Ui.Second);
        text.Margin = new Thickness(0, 16, 0, 0);
        left.Children.Add(text);
        var toolkit = Body("One island. A whole toolkit.", 13, Ui.Second);
        toolkit.Margin = new Thickness(0, 22, 0, 0);
        left.Children.Add(toolkit);
        grid.Children.Add(left);
        var preview = new IslandDemo();
        Grid.SetColumn(preview, 1);
        grid.Children.Add(preview);
        return grid;
    }

    FrameworkElement Shortcut()
    {
        var grid = new Grid();
        grid.ColumnDefinitions.Add(new ColumnDefinition());
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(378) });
        var words = new StackPanel { Margin = new Thickness(0, 0, 30, 0), VerticalAlignment = VerticalAlignment.Center };
        shortcutTitle = new TextBlock { Text = triedShortcut ? "That's it." : "Open it from anywhere.", FontSize = 37,
            FontWeight = FontWeights.SemiBold, FontFamily = Ui.Display, TextWrapping = TextWrapping.Wrap };
        words.Children.Add(shortcutTitle);
        shortcutText = Body(ShortcutText(), 15, Ui.Second);
        shortcutText.Margin = new Thickness(0, 12, 0, 0);
        words.Children.Add(shortcutText);
        grid.Children.Add(words);
        var tile = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        var keys = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center };
        keyControl = new BigKey("", "Ctrl", 94);
        keyAlt = new BigKey("", "Alt", 94) { Margin = new Thickness(10, 0, 0, 0) };
        keyA = new BigKey("A", "", 76) { Margin = new Thickness(10, 0, 0, 0) };
        keys.Children.Add(keyControl);
        keys.Children.Add(keyAlt);
        keys.Children.Add(keyA);
        tile.Children.Add(keys);
        var status = new TextBlock { Text = "Waiting for the shortcut", FontSize = 13, Foreground = Ui.White(Ui.Second),
            HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 22, 0, 0) };
        check = status;
        tile.Children.Add(status);
        var surface = Surface(tile, 24, new Thickness(18), 284);
        Grid.SetColumn(surface, 1);
        grid.Children.Add(surface);
        if (triedShortcut) ShowDone();
        return grid;
    }

    string ShortcutText() => triedShortcut
        ? "The island opened. Press the same keys to put it away."
        : "Ctrl, Alt and A open the island from any app, without reaching for the mouse. Try it now.";

    void ShortcutWorked()
    {
        if (step != 1 || triedShortcut) return;
        triedShortcut = true;
        if (shortcutTitle is not null) shortcutTitle.Text = "That's it.";
        if (shortcutText is not null) shortcutText.Text = ShortcutText();
        ShowDone();
    }

    void ShowDone()
    {
        foreach (var key in new[] { keyControl, keyAlt, keyA }) key?.SetDone(true);
        if (check is TextBlock status)
        {
            status.Text = "Shortcut recognized";
            status.Foreground = Ui.Brush(Ui.Green);
        }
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
        stack.Children.Add(Headline("How should it open?", 37));
        var lead = Body("Choose how the island opens when you reach the top of the screen.", 15, Ui.Second);
        lead.Margin = new Thickness(0, 10, 0, 0);
        stack.Children.Add(lead);
        var cards = new Grid { Margin = new Thickness(0, 22, 0, 0), Width = 764 };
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
            cards.Children.Add(card);
        }
        stack.Children.Add(cards);
        var note = Body("You can change this any time in Settings → Island.", 12, Ui.Second);
        note.Margin = new Thickness(0, 22, 0, 0);
        stack.Children.Add(note);
        return stack;
    }

    FrameworkElement TryThese()
    {
        var stack = new StackPanel();
        stack.Children.Add(Headline("A few things to try.", 37));
        var lead = Body("The island is also a shortcut to Isola’s tools.", 15, Ui.Second);
        lead.Margin = new Thickness(0, 8, 0, 0);
        stack.Children.Add(lead);
        var grid = new Grid { Margin = new Thickness(0, 16, 0, 0), Width = 764 };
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
            var tile = Tip(new[] { Ui.Folder, Ui.Tiles, Ui.Picture, Ui.Package }[i], tips[i].title, tips[i].text, tips[i].keys);
            var column = i % 2;
            tile.Margin = new Thickness(column == 0 ? 0 : 6, i < 2 ? 0 : 6, column == 0 ? 6 : 0, i < 2 ? 6 : 0);
            Grid.SetColumn(tile, column);
            Grid.SetRow(tile, i / 2);
            grid.Children.Add(tile);
        }
        stack.Children.Add(grid);
        return stack;
    }

    FrameworkElement Tip(string glyph, string title, string text, string? keys)
    {
        var stack = new StackPanel();
        var top = new DockPanel { LastChildFill = false, Margin = new Thickness(0, 0, 0, 8) };
        var icon = Ui.Glyph(glyph, 17);
        DockPanel.SetDock(icon, Dock.Left);
        top.Children.Add(icon);
        if (keys is not null)
        {
            var caps = KeyCaps(keys);
            caps.VerticalAlignment = VerticalAlignment.Top;
            DockPanel.SetDock(caps, Dock.Right);
            top.Children.Add(caps);
        }
        stack.Children.Add(top);
        stack.Children.Add(new TextBlock { Text = title, FontSize = 14, FontWeight = FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 6) });
        stack.Children.Add(Body(text, 12, Ui.Second));
        return Surface(stack, 18, new Thickness(14), minHeight: 118);
    }

    FrameworkElement Privacy()
    {
        var stack = new StackPanel();
        stack.Children.Add(Headline("Only what you need.", 37));
        var lead = Body("These permissions are optional. Dictation uses Windows’ online speech service; other tools do not need them.", 14, 0.65);
        lead.Margin = new Thickness(0, 6, 0, 0);
        stack.Children.Add(lead);
        var rows = new StackPanel { Margin = new Thickness(0, 22, 0, 0), Width = 764 };
        var mic = Permission("", "Microphone", "Lets Isola hear you while you dictate, and nothing else.", MicrophoneAllowed, "ms-settings:privacy-microphone");
        var speech = Permission("", "Online speech recognition", "Windows' own switch for dictation in apps, in Privacy and security, Speech.", SpeechAllowed, "ms-settings:privacy-speech");
        speech.Margin = new Thickness(0, 10, 0, 0);
        rows.Children.Add(mic);
        rows.Children.Add(speech);
        stack.Children.Add(rows);
        var note = Body("Allow opens Windows Settings at the right switch. Capturing the screen and reading its text need no permission, and the text is read on this PC.", 12, Ui.Second, 764);
        note.Margin = new Thickness(0, 22, 0, 0);
        stack.Children.Add(note);
        return stack;
    }

    FrameworkElement Permission(string glyph, string title, string text, Func<bool> granted, string settings)
    {
        var row = new DockPanel { LastChildFill = true };
        var icon = new Border { Width = 36, Height = 36, CornerRadius = new CornerRadius(18), Background = Ui.Fill, Child = Ui.Glyph(glyph, 18), Margin = new Thickness(0, 0, 14, 0) };
        DockPanel.SetDock(icon, Dock.Left);
        row.Children.Add(icon);

        var allowed = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        allowed.Children.Add(Ui.Glyph(Ui.Check, 12, Ui.Brush(Ui.Green)));
        allowed.Children.Add(new TextBlock { Text = "Allowed", FontSize = 12, FontWeight = FontWeights.SemiBold, Foreground = Ui.Brush(Ui.Green), Margin = new Thickness(6, 0, 0, 0) });
        var allow = Pill(new TextBlock { Text = "Allow", FontSize = 12, FontWeight = FontWeights.SemiBold, Foreground = Brushes.Black, VerticalAlignment = VerticalAlignment.Center },
            () => Launch(settings), small: true);
        AutomationProperties.SetName(allow, "Allow " + title);
        var right = new Grid { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(14, 0, 0, 0) };
        right.Children.Add(allowed);
        right.Children.Add(allow);
        DockPanel.SetDock(right, Dock.Right);
        row.Children.Add(right);

        var words = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        words.Children.Add(new TextBlock { Text = title, FontSize = 15, FontWeight = FontWeights.SemiBold });
        var detail = Body(text, 12, Ui.Second);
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
        }
        Refresh();
        privacyRefresh.Add(Refresh);
        return Surface(row, 16, new Thickness(14));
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
        var grid = new Grid();
        grid.ColumnDefinitions.Add(new ColumnDefinition());
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(378) });
        var stack = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 30, 0) };
        var check = Ui.Glyph(Ui.Check, 32, Ui.Brush(Ui.Green));
        check.HorizontalAlignment = HorizontalAlignment.Left;
        check.Margin = new Thickness(0, 0, 0, 18);
        stack.Children.Add(check);
        stack.Children.Add(Headline("You're set.", 37));
        var text = Body("Change anything in Settings: the gear in the island, or Isola's icon by the clock.", 15, Ui.Second);
        text.Margin = new Thickness(0, 12, 0, 0);
        stack.Children.Add(text);
        grid.Children.Add(stack);

        var options = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        options.Children.Add(Ui.Label("Make it yours", 15, FontWeights.SemiBold));
        var row = new DockPanel { LastChildFill = true };
        var toggle = SettingsWindow.Switch(Settings.Current.LaunchAtLogin, v => Settings.Current.LaunchAtLogin = v);
        toggle.Margin = new Thickness(10, 0, 0, 0);
        DockPanel.SetDock(toggle, Dock.Right);
        row.Children.Add(toggle);
        var label = new TextBlock { Text = "Open Isola when I log in", FontSize = 13, FontWeight = FontWeights.Medium,
            VerticalAlignment = VerticalAlignment.Center, TextWrapping = TextWrapping.Wrap };
        row.Children.Add(label);
        var card = Surface(row, 16, new Thickness(14));
        card.Margin = new Thickness(0, 12, 0, 0);
        options.Children.Add(card);
        Grid.SetColumn(options, 1);
        grid.Children.Add(options);
        return grid;
    }

    // MARK: Pieces

    /// <summary>Semibold display type, in the island's typography.</summary>
    static TextBlock Headline(string text, double size) => new()
    {
        Text = text, FontFamily = Ui.Display, FontSize = size, FontWeight = FontWeights.SemiBold,
        Foreground = Brushes.White, TextWrapping = TextWrapping.Wrap,
    };

    static TextBlock Body(string text, double size, double opacity, double maxWidth = double.PositiveInfinity) => new()
    {
        Text = text, FontSize = size, FontWeight = size >= 14 ? FontWeights.Medium : FontWeights.Normal, Foreground = Ui.White(opacity),
        TextWrapping = TextWrapping.Wrap, MaxWidth = maxWidth, LineHeight = size * 1.4, HorizontalAlignment = HorizontalAlignment.Left,
    };

    static Border Surface(UIElement child, double radius, Thickness padding, double minHeight = 0) => new()
    {
        Child = child, CornerRadius = new CornerRadius(radius), Padding = padding, MinHeight = minHeight,
        Background = Ui.Fill, BorderBrush = Ui.White(SystemParameters.HighContrast ? 0.35 : 0.1),
        BorderThickness = new Thickness(1),
    };

    static Border KeyCaps(string keys) => new()
    {
        Child = new TextBlock { Text = keys, FontSize = 11, FontWeight = FontWeights.Medium, Foreground = Brushes.White },
        Padding = new Thickness(7, 3, 7, 3), CornerRadius = new CornerRadius(5), Background = Ui.White(0.1),
        BorderBrush = Ui.White(0.16), BorderThickness = new Thickness(1),
    };

    // Native buttons keep keyboard navigation and automation instead of relying on mouse-up alone.
    static ControlTemplate ButtonTemplate(double radius)
    {
        var surface = new FrameworkElementFactory(typeof(Border), "Surface");
        surface.SetValue(Border.CornerRadiusProperty, new CornerRadius(radius));
        var parent = new RelativeSource(RelativeSourceMode.TemplatedParent);
        surface.SetBinding(Border.BackgroundProperty, new Binding("Background") { RelativeSource = parent });
        surface.SetBinding(Border.BorderBrushProperty, new Binding("BorderBrush") { RelativeSource = parent });
        surface.SetBinding(Border.BorderThicknessProperty, new Binding("BorderThickness") { RelativeSource = parent });
        surface.SetBinding(Border.PaddingProperty, new Binding("Padding") { RelativeSource = parent });
        var presenter = new FrameworkElementFactory(typeof(ContentPresenter));
        presenter.SetValue(ContentPresenter.HorizontalAlignmentProperty, HorizontalAlignment.Stretch);
        presenter.SetValue(ContentPresenter.VerticalAlignmentProperty, VerticalAlignment.Center);
        presenter.SetValue(ContentPresenter.RecognizesAccessKeyProperty, true);
        surface.AppendChild(presenter);
        var template = new ControlTemplate(typeof(Button)) { VisualTree = surface };
        var focus = new Trigger { Property = UIElement.IsKeyboardFocusedProperty, Value = true };
        focus.Setters.Add(new Setter(Border.BorderBrushProperty, Ui.Brush(Ui.Blue), "Surface"));
        focus.Setters.Add(new Setter(Border.BorderThicknessProperty, new Thickness(2), "Surface"));
        template.Triggers.Add(focus);
        return template;
    }

    static Button Pill(TextBlock text, Action click, bool small = false)
    {
        var button = new Button
        {
            Content = text, Height = small ? 30 : 38, Background = Brushes.White,
            Padding = new Thickness(small ? 14 : 22, 0, small ? 14 : 22, 0),
            BorderThickness = new Thickness(1), BorderBrush = Brushes.White,
            Cursor = Cursors.Hand, VerticalAlignment = VerticalAlignment.Center,
            Template = ButtonTemplate(small ? 15 : 19),
        };
        button.Click += (_, _) => click();
        button.MouseEnter += (_, _) => button.Background = Ui.White(0.85);
        button.MouseLeave += (_, _) => button.Background = Brushes.White;
        Ui.Press(button, 0.97);
        return button;
    }

    static void Launch(string uri)
    {
        try { System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(uri) { UseShellExecute = true }); }
        catch { }
    }

    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

    /// <summary>A quiet keycap which follows the actual keyboard, without a glow.</summary>
    sealed class BigKey : Grid
    {
        readonly Border face;
        readonly TranslateTransform sink = new();
        bool held, done;

        public BigKey(string symbol, string label, double width)
        {
            Width = width;
            Height = 80;
            AutomationProperties.SetName(this, label.Length > 0 ? label : symbol);
            Children.Add(new Border { Height = 76, VerticalAlignment = VerticalAlignment.Bottom,
                CornerRadius = new CornerRadius(16), Background = Ui.Brush(Ui.Rgb(15, 15, 15)) });
            var inside = new Grid();
            if (symbol.Length > 0)
                inside.Children.Add(new TextBlock { Text = symbol, FontSize = 27, FontWeight = FontWeights.Medium,
                    Foreground = Brushes.White, HorizontalAlignment = HorizontalAlignment.Right,
                    VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 10, 12, 0) });
            if (label.Length > 0)
                inside.Children.Add(new TextBlock { Text = label, FontSize = 15, FontWeight = FontWeights.Medium,
                    Foreground = Ui.White(Ui.Second), HorizontalAlignment = HorizontalAlignment.Left,
                    VerticalAlignment = VerticalAlignment.Bottom, Margin = new Thickness(10, 0, 0, 10) });
            face = new Border { Height = 76, VerticalAlignment = VerticalAlignment.Top, CornerRadius = new CornerRadius(16),
                Background = Ui.Fill, BorderBrush = Ui.White(0.18), BorderThickness = new Thickness(1), Child = inside,
                RenderTransform = sink };
            Children.Add(face);
        }

        public void SetHeld(bool now)
        {
            if (now == held) return;
            held = now;
            face.Background = held ? Ui.FillHover : Ui.Fill;
            face.BorderBrush = done ? Ui.Brush(Ui.Green) : Ui.White(held ? 0.35 : 0.18);
            var offset = held && !Ui.Still ? 4 : 0;
            if (Ui.Still) sink.Y = offset;
            else sink.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(offset, TimeSpan.FromMilliseconds(held ? 90 : 180))
            { EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } });
        }

        public void SetDone(bool now)
        {
            done = now;
            face.BorderBrush = now ? Ui.Brush(Ui.Green) : Ui.White(held ? 0.35 : 0.18);
        }
    }

    /// <summary>A live, local illustration of the island with synthetic example content. No media access.</summary>
    sealed class IslandDemo : Grid
    {
        readonly Grid desktop = new() { Background = Ui.Brush(Ui.Rgb(58, 58, 58)), ClipToBounds = true };
        readonly Grid island = new() { VerticalAlignment = VerticalAlignment.Top, HorizontalAlignment = HorizontalAlignment.Center };
        readonly Grid open = new() { Width = 244, VerticalAlignment = VerticalAlignment.Top };
        readonly Grid closed = new() { Width = 130, VerticalAlignment = VerticalAlignment.Top };
        readonly TextBlock hint = Ui.Label("Click to close", 12, FontWeights.Medium, Ui.Second);
        readonly Button click = new();
        bool expanded = true;

        public IslandDemo()
        {
            Height = 284;
            var content = new DockPanel();
            var caption = new DockPanel { Margin = new Thickness(0, 12, 0, 0) };
            caption.Children.Add(Ui.Label("Island preview", 12, FontWeights.SemiBold));
            hint.HorizontalAlignment = HorizontalAlignment.Right;
            caption.Children.Add(hint);
            DockPanel.SetDock(caption, Dock.Bottom);
            content.Children.Add(caption);
            click.Content = desktop;
            click.Padding = new Thickness(0);
            click.Template = ButtonTemplate(16);
            click.Background = Brushes.Transparent;
            click.BorderBrush = Brushes.Transparent;
            click.BorderThickness = new Thickness(1);
            click.Cursor = Cursors.Hand;
            click.Click += (_, _) => { expanded = !expanded; Show(true); };
            content.Children.Add(click);
            Children.Add(Surface(content, 24, new Thickness(12), 284));
            desktop.SizeChanged += (_, _) => desktop.Clip = new RectangleGeometry(new Rect(0, 0, desktop.ActualWidth, desktop.ActualHeight), 16, 16);

            var strip = new DockPanel { Height = 22, VerticalAlignment = VerticalAlignment.Top,
                Background = Ui.Fill, LastChildFill = false };
            var start = Ui.Label("Desktop", 10, FontWeights.Medium);
            start.Margin = new Thickness(12, 0, 0, 0);
            start.VerticalAlignment = VerticalAlignment.Center;
            DockPanel.SetDock(start, Dock.Left);
            strip.Children.Add(start);
            var clock = Ui.Label("9:41", 10, FontWeights.Medium);
            clock.Margin = new Thickness(0, 0, 12, 0);
            clock.VerticalAlignment = VerticalAlignment.Center;
            DockPanel.SetDock(clock, Dock.Right);
            strip.Children.Add(clock);
            desktop.Children.Add(strip);
            desktop.Children.Add(island);
            island.Background = Brushes.Black;
            island.Margin = new Thickness(0, 4, 0, 0);
            island.SizeChanged += (_, _) =>
            {
                var radius = expanded ? 26 : island.ActualHeight / 2;
                island.Clip = Ui.Outline(0, 0, island.ActualWidth, island.ActualHeight, radius, radius);
            };

            var music = new StackPanel { Margin = new Thickness(10, 10, 10, 10) };
            var tabs = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Center };
            foreach (var glyph in new[] { Ui.Home, Ui.Media, Ui.Folder, Ui.Gear })
            {
                var chip = new Border { Child = Ui.Glyph(glyph, 11), Margin = new Thickness(5, 0, 5, 0),
                    Padding = new Thickness(7, 5, 7, 5), CornerRadius = new CornerRadius(9),
                    Background = glyph == Ui.Media ? Ui.FillHover : Brushes.Transparent };
                tabs.Children.Add(chip);
            }
            music.Children.Add(new Border { CornerRadius = new CornerRadius(15), Background = Ui.Fill, Child = tabs,
                HorizontalAlignment = HorizontalAlignment.Center });
            var info = new DockPanel { Margin = new Thickness(0, 10, 0, 0) };
            var art = Artwork(46);
            art.Margin = new Thickness(0, 0, 10, 0);
            DockPanel.SetDock(art, Dock.Left);
            info.Children.Add(art);
            var labels = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            labels.Children.Add(Ui.Label("Now Playing", 12, FontWeights.SemiBold));
            labels.Children.Add(Ui.Label("Example track", 10, FontWeights.Normal, Ui.Second));
            info.Children.Add(labels);
            music.Children.Add(info);
            var progress = new Grid { Height = 3, Margin = new Thickness(0, 10, 0, 0) };
            progress.Children.Add(new Border { CornerRadius = new CornerRadius(1.5), Background = Ui.FillHover });
            progress.Children.Add(new Border { HorizontalAlignment = HorizontalAlignment.Left, Width = 78, CornerRadius = new CornerRadius(1.5), Background = Brushes.White });
            music.Children.Add(progress);
            var transport = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 8, 0, 0) };
            foreach (var glyph in new[] { Ui.Previous, Ui.Pause, Ui.Next })
            {
                var icon = Ui.Transport(glyph, glyph == Ui.Pause ? 19 : 15);
                icon.Margin = new Thickness(12, 0, 12, 0);
                transport.Children.Add(icon);
            }
            music.Children.Add(transport);
            open.Children.Add(music);
            var smallMusic = Artwork(18);
            smallMusic.HorizontalAlignment = HorizontalAlignment.Left;
            smallMusic.VerticalAlignment = VerticalAlignment.Center;
            smallMusic.Margin = new Thickness(8, 0, 0, 0);
            closed.Height = 26;
            closed.Children.Add(smallMusic);
            var bars = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right,
                VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 10, 0) };
            foreach (var h in new[] { 5, 10, 7 })
                bars.Children.Add(new Border { Width = 2, Height = h, Background = Ui.Brush(Ui.Green),
                    CornerRadius = new CornerRadius(1), Margin = new Thickness(1), VerticalAlignment = VerticalAlignment.Center });
            closed.Children.Add(bars);
            island.Children.Add(open);
            island.Children.Add(closed);
            Show(false);
        }

        static Border Artwork(double size) => new()
        {
            Width = size, Height = size, CornerRadius = new CornerRadius(size < 20 ? 5 : 8),
            Background = Ui.Brush(Ui.Rgb(97, 135, 115)), Child = Ui.Glyph(Ui.Music, size * 0.43),
        };

        void Show(bool animate)
        {
            hint.Text = expanded ? "Click to close" : "Click to open";
            AutomationProperties.SetName(click, expanded ? "Close the example island" : "Open the example island");
            var width = expanded ? 272 : 130;
            var height = expanded ? 158 : 26;
            open.Visibility = expanded ? Visibility.Visible : Visibility.Collapsed;
            closed.Visibility = expanded ? Visibility.Collapsed : Visibility.Visible;
            if (!animate || Ui.Still)
            {
                island.BeginAnimation(WidthProperty, null);
                island.BeginAnimation(HeightProperty, null);
                island.Width = width; island.Height = height;
                island.Clip = Ui.Outline(0, 0, width, height, expanded ? 26 : 13, expanded ? 26 : 13);
                return;
            }
            var time = TimeSpan.FromMilliseconds(350);
            var ease = new CubicEase { EasingMode = EasingMode.EaseOut };
            island.BeginAnimation(WidthProperty, new DoubleAnimation(island.ActualWidth, width, time) { EasingFunction = ease });
            island.BeginAnimation(HeightProperty, new DoubleAnimation(island.ActualHeight, height, time) { EasingFunction = ease });
        }
    }

    /// <summary>A choice shown with the real island outline, a visible check, and native keyboard activation.</summary>
    sealed class WayCard : Button
    {
        public OpenWith Way { get; }
        public event Action? Chosen;
        readonly Grid screen;
        readonly Grid miniature = new() { Background = Brushes.Black, VerticalAlignment = VerticalAlignment.Top,
            HorizontalAlignment = HorizontalAlignment.Center };
        readonly TextBlock selectedMark = Ui.Glyph(Ui.Check, 12);
        bool selected;

        public WayCard(OpenWith way, bool chosen)
        {
            Way = way;
            Cursor = Cursors.Hand;
            Padding = new Thickness(12);
            BorderThickness = new Thickness(1.5);
            Template = ButtonTemplate(18);
            var stack = new StackPanel();
            screen = new Grid { Height = 86, Background = Ui.Brush(Ui.Rgb(58, 58, 58)), ClipToBounds = true };
            screen.SizeChanged += (_, _) => screen.Clip = new RectangleGeometry(new Rect(0, 0, screen.ActualWidth, screen.ActualHeight), 12, 12);
            miniature.Margin = new Thickness(0, 4, 0, 0);
            screen.Children.Add(miniature);
            var pointer = new Canvas { Width = 20, Height = 24, HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Top, IsHitTestVisible = false };
            pointer.Children.Add(new System.Windows.Shapes.Path
            {
                Data = Geometry.Parse("M0,0 L0,17 L4.5,13 L7.5,20 L10.5,18.7 L7.6,12 L13,12 Z"),
                Fill = Brushes.White, Stroke = Brushes.Black, StrokeThickness = 1, StrokeLineJoin = PenLineJoin.Round,
            });
            pointer.RenderTransform = new TranslateTransform(20, 46);
            if (way == OpenWith.Scroll)
            {
                var down = Ui.Glyph(Ui.Down, 9, Ui.White(0.8));
                Canvas.SetLeft(down, 14);
                Canvas.SetTop(down, -2);
                pointer.Children.Add(down);
            }
            screen.Children.Add(pointer);
            stack.Children.Add(screen);
            var words = new DockPanel { Margin = new Thickness(0, 12, 0, 4) };
            DockPanel.SetDock(selectedMark, Dock.Right);
            words.Children.Add(selectedMark);
            words.Children.Add(Ui.Label(Title(way), 14, FontWeights.SemiBold));
            stack.Children.Add(words);
            stack.Children.Add(new TextBlock { Text = Detail(way), FontSize = 12, Foreground = Ui.White(Ui.Second), TextWrapping = TextWrapping.Wrap });
            Content = stack;
            Click += (_, _) => Chosen?.Invoke();
            MouseEnter += (_, _) => UpdatePreview();
            MouseLeave += (_, _) => UpdatePreview();
            SetChosen(chosen);
        }

        void UpdatePreview()
        {
            var open = selected || IsMouseOver;
            var w = open ? 116 : 64;
            var h = open ? 40 : 16;
            miniature.Width = w;
            miniature.Height = h;
            miniature.Clip = Ui.Outline(0, 0, w, h, open ? 16 : 8, open ? 16 : 8);
        }

        public void SetChosen(bool on)
        {
            selected = on;
            BorderBrush = on ? Brushes.White : Ui.White(SystemParameters.HighContrast ? 0.35 : 0.1);
            Background = on ? Ui.FillHover : Ui.Fill;
            selectedMark.Opacity = on ? 1 : 0;
            AutomationProperties.SetName(this, Title(Way) + (on ? ", selected" : ""));
            UpdatePreview();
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
