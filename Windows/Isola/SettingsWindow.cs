using System;
using System.Collections.Generic;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;

namespace Isola;

/// <summary>
/// Isola's settings, laid out like the Mac version: General, Display and Island along a toolbar, and grouped sections of
/// rows (a label on the left, its control on the right). Every change is saved at once. The search box under the
/// toolbar finds the settings themselves, from every page, and shows them ready to change.
/// </summary>
sealed class SettingsWindow : Window
{
    static readonly Color Background_ = Ui.Rgb(30, 30, 32);
    static readonly Brush Card = Ui.White(0.05);
    static readonly Brush CardEdge = Ui.White(0.07);
    static readonly Brush Divider = Ui.White(0.07);
    static readonly Brush Secondary = Ui.White(0.55);
    static readonly Color Accent = Ui.Rgb(10, 132, 255);

    readonly Grid page = new();
    readonly StackPanel toolbar = new() { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center };
    readonly List<(Border button, TextBlock icon, TextBlock label)> tabs = new();
    StackPanel list = new();
    int current = -1;
    readonly TextBox search = new();
    /// <summary>What the search box holds, trimmed; empty shows the current page.</summary>
    string query = "";
    /// <summary>While searching: the page being looked through, and how many settings were found.</summary>
    string pageName = "";
    int found;

    public SettingsWindow()
    {
        Title = "Isola Settings";
        Width = 540;
        Height = 660;
        MinHeight = 420;
        ResizeMode = ResizeMode.CanMinimize;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        Background = Ui.Brush(Background_);
        Foreground = Brushes.White;
        FontFamily = Ui.Text;
        FontSize = 13;
        UseLayoutRounding = true;
        TextOptions.SetTextFormattingMode(this, TextFormattingMode.Display);
        using (var stream = typeof(SettingsWindow).Assembly.GetManifestResourceStream("Isola.ico"))
            if (stream is not null)
                Icon = System.Windows.Media.Imaging.BitmapFrame.Create(stream, System.Windows.Media.Imaging.BitmapCreateOptions.None,
                    System.Windows.Media.Imaging.BitmapCacheOption.OnLoad);

        var root = new DockPanel();
        var top = new StackPanel();
        top.Children.Add(toolbar);
        top.Children.Add(SearchBox());
        var bar = new Border
        {
            Child = top, Padding = new Thickness(0, 10, 0, 12), BorderBrush = Ui.White(0.08),
            BorderThickness = new Thickness(0, 0, 0, 1), Background = Ui.Brush(Ui.Rgb(36, 36, 39)),
        };
        DockPanel.SetDock(bar, Dock.Top);
        root.Children.Add(bar);
        root.Children.Add(page);
        Content = root;

        AddTab("", "General");
        AddTab("", "Display");
        AddTab("", "Island");
        AddTab("\uE90F", "Tools");
        Show(0);

        SourceInitialized += (_, _) => DarkTitleBar();
        // Ctrl+F goes to the search box, as in most apps.
        PreviewKeyDown += (_, e) =>
        {
            if (e.Key == Key.F && Keyboard.Modifiers == ModifierKeys.Control)
            {
                search.Focus();
                search.SelectAll();
                e.Handled = true;
            }
        };
    }

    // MARK: Search

    FrameworkElement SearchBox()
    {
        search.Background = Brushes.Transparent;
        search.Foreground = Brushes.White;
        search.CaretBrush = Brushes.White;
        search.BorderThickness = new Thickness(0);
        search.FontSize = 13;
        search.Padding = new Thickness(0);
        search.VerticalContentAlignment = VerticalAlignment.Center;
        search.Margin = new Thickness(30, 0, 10, 0);
        var placeholder = new TextBlock
        {
            Text = "Search settings", FontSize = 13, Foreground = Ui.White(0.4), IsHitTestVisible = false,
            VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(32, 0, 10, 0),
        };
        var icon = Ui.Glyph(Ui.Search, 12, Ui.White(0.5));
        icon.HorizontalAlignment = HorizontalAlignment.Left;
        icon.Margin = new Thickness(11, 0, 0, 0);
        icon.IsHitTestVisible = false;
        var grid = new Grid();
        grid.Children.Add(icon);
        grid.Children.Add(placeholder);
        grid.Children.Add(search);
        var box = new Border
        {
            Child = grid, Width = 320, Height = 30, Margin = new Thickness(0, 10, 0, 0), CornerRadius = new CornerRadius(8),
            Background = Ui.White(0.08), BorderBrush = Ui.White(0.1), BorderThickness = new Thickness(1),
            HorizontalAlignment = HorizontalAlignment.Center, Cursor = Cursors.IBeam,
        };
        box.MouseLeftButtonUp += (_, _) => search.Focus();
        search.GotKeyboardFocus += (_, _) => box.BorderBrush = Ui.Brush(Accent);
        search.LostKeyboardFocus += (_, _) => box.BorderBrush = Ui.White(0.1);
        search.TextChanged += (_, _) =>
        {
            placeholder.Visibility = search.Text.Length == 0 ? Visibility.Visible : Visibility.Hidden;
            var next = search.Text.Trim();
            if (next == query) return;
            query = next;
            Render();
        };
        search.PreviewKeyDown += (_, e) =>
        {
            if (e.Key != Key.Escape || search.Text.Length == 0) return;
            search.Text = "";
            e.Handled = true;
        };
        return box;
    }

    /// <summary>True when every word of the search is somewhere in TEXT.</summary>
    bool Matches(string text) =>
        query.Split(' ', StringSplitOptions.RemoveEmptyEntries).All(word => text.Contains(word, StringComparison.CurrentCultureIgnoreCase));

    /// <summary>All the words a row shows: its label, its value, its buttons.</summary>
    static string TextOf(DependencyObject element)
    {
        var words = new List<string>();
        void Walk(DependencyObject e)
        {
            switch (e)
            {
                case TextBlock t: words.Add(t.Text); break;
                case ContentControl { Content: string s }: words.Add(s); break;
            }
            foreach (var child in LogicalTreeHelper.GetChildren(e))
                if (child is DependencyObject d) Walk(d);
        }
        Walk(element);
        return string.Join(" ", words);
    }

    // MARK: Toolbar

    void AddTab(string glyph, string title)
    {
        var index = tabs.Count;
        var icon = Ui.Glyph(glyph, 20, Secondary);
        var label = new TextBlock { Text = title, FontSize = 11, Foreground = Secondary, HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 4, 0, 0) };
        var stack = new StackPanel();
        stack.Children.Add(icon);
        stack.Children.Add(label);
        var button = new Border
        {
            Child = stack, Width = 76, Padding = new Thickness(0, 6, 0, 5), Margin = new Thickness(2, 0, 2, 0),
            CornerRadius = new CornerRadius(8), Background = Brushes.Transparent, Cursor = Cursors.Hand,
        };
        button.MouseEnter += (_, _) => { if (current != index) button.Background = Ui.White(0.05); };
        button.MouseLeave += (_, _) => { if (current != index) button.Background = Brushes.Transparent; };
        button.MouseLeftButtonUp += (_, _) => Show(index);
        toolbar.Children.Add(button);
        tabs.Add((button, icon, label));
    }

    void Show(int index)
    {
        if (index == current && query.Length == 0) return;
        current = index;
        // A page picked while searching ends the search.
        if (query.Length > 0)
        {
            query = "";
            search.Text = "";
        }
        Render();
    }

    /// <summary>Lays out the current page, or, while searching, the settings that match from every page.</summary>
    void Render()
    {
        for (var i = 0; i < tabs.Count; i++)
        {
            var on = i == current && query.Length == 0;
            tabs[i].button.Background = on ? Ui.White(0.09) : Brushes.Transparent;
            tabs[i].icon.Foreground = on ? Ui.Brush(Accent) : Secondary;
            tabs[i].label.Foreground = on ? Brushes.White : Secondary;
        }
        list = new StackPanel { Margin = new Thickness(24, 6, 24, 26) };
        if (query.Length == 0)
            switch (current)
            {
                case 0: General(); break;
                case 1: Display(); break;
                case 2: Island(); break;
                default: ToolsPage(); break;
            }
        else
        {
            found = 0;
            pageName = "General";
            General();
            pageName = "Display";
            Display();
            pageName = "Island";
            Island();
            pageName = "Tools";
            ToolsPage();
            pageName = "";
            if (found == 0)
            {
                var none = Caption($"No settings match \u201c{query}\u201d.");
                none.Margin = new Thickness(4, 22, 4, 0);
                list.Children.Add(none);
            }
        }
        var scroll = new ScrollViewer { Content = list, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Opacity = 0 };
        page.Children.Clear();
        page.Children.Add(scroll);
        scroll.BeginAnimation(OpacityProperty, new DoubleAnimation(1, TimeSpan.FromMilliseconds(180)));
    }

    // MARK: Pages

    void General()
    {
        var s = Settings.Current;
        var about = (TextBlock)Caption(IslandAbout(s.IslandOn));
        Section("Features",
            Row("Dynamic Island", Switch(s.IslandOn, v => { s.IslandOn = v; about.Text = IslandAbout(v); }), Ui.Media),
            about);
        Section("Startup",
            Row("Launch at login", Switch(s.LaunchAtLogin, v => s.LaunchAtLogin = v)),
            Row("Welcome tour", Button("Show the Welcome Tour", WelcomeWindow.Open)));
        Updates();
        Section("About",
            Row("Isola", Value($"Version {Updater.VersionText}")),
            Row("Made by", Value("Natuworkguy")));
        var quit = new Border
        {
            Child = new TextBlock { Text = "Quit Isola", FontSize = 13 }, Padding = new Thickness(14, 6, 14, 6),
            CornerRadius = new CornerRadius(6), Background = Ui.White(0.1), HorizontalAlignment = HorizontalAlignment.Right,
            Margin = new Thickness(0, 18, 0, 0), Cursor = Cursors.Hand,
        };
        Ui.Hover(quit, Ui.White(0.1), Ui.White(0.16));
        quit.MouseLeftButtonUp += (_, _) => Hub.Quit();
        if (query.Length == 0 || Matches("Quit Isola"))
        {
            found++;
            list.Children.Add(quit);
        }
    }

    /// <summary>
    /// Updates: the daily check, Dev builds, and what the last check found, with Update when there's something newer.
    /// It follows the updater while it's on screen.
    /// </summary>
    void Updates()
    {
        var s = Settings.Current;
        var status = new TextBlock
        {
            FontSize = 12.5, Foreground = Secondary, TextWrapping = TextWrapping.Wrap, VerticalAlignment = VerticalAlignment.Center,
            Margin = new Thickness(0, 9, 12, 9),
        };
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        var found = new DockPanel { Margin = new Thickness(12, 0, 12, 0), MinHeight = 40 };
        DockPanel.SetDock(buttons, Dock.Right);
        found.Children.Add(buttons);
        found.Children.Add(status);
        void Paint()
        {
            status.Text = Updater.Status.Length == 0 ? $"You have Isola {Updater.VersionText}." : Updater.Status;
            buttons.Children.Clear();
            void Add(FrameworkElement b)
            {
                if (buttons.Children.Count > 0) b.Margin = new Thickness(8, 0, 0, 0);
                buttons.Children.Add(b);
            }
            if (Updater.Newer is { } newer)
            {
                Add(Button("What's New", () => Launch(newer.Page)));
                var update = (Border)Button(Updater.Updating ? "Updating\u2026" : $"Update to {newer.Label}", Updater.Install);
                update.Background = Ui.Brush(Accent);
                Ui.Hover(update, Ui.Brush(Accent), Ui.Brush(Ui.Rgb(64, 156, 255)));
                update.IsEnabled = !Updater.Updating;
                Add(update);
            }
            Add(Button("Check Now", () => Updater.Check()));
        }
        Paint();
        Action changed = () => Dispatcher.InvokeAsync(Paint);
        Updater.Changed += changed;
        found.Unloaded += (_, _) => Updater.Changed -= changed;
        Section("Updates",
            Row("Check for a new version every day", Switch(s.CheckUpdates, v => s.CheckUpdates = v)),
            Row("Follow dev builds", Switch(Updater.Dev, v => { s.DevUpdates = v; Updater.Check(); })),
            Caption("Updates come from the dev branch, where changes land before a release, instead of from releases. Dev updates are built on this PC, so they take a few minutes, and the first one installs the .NET 8 SDK if it isn't here. It's also in the tray icon's menu."),
            found);
    }

    static string IslandAbout(bool on) => on
        ? "Isola is a toolkit, and the island is one of its features. Turn it off to keep the tools, the File Tray, the Basket and the clipboard without an island at the top of the screen."
        : $"The island stays out of sight. {IslandWindow.HotKeyText}, the Ring or the tray icon still opens it, and it shows for a moment when a tool or a timer needs to tell you something. Windows keeps its own volume overlay.";

    void Display()
    {
        var s = Settings.Current;
        Section("Where",
            Row("Style", Picker(new[] { "Floating capsule", "Attached to the top edge" }, (int)s.Style, i => s.Style = (IslandStyle)i)));
        Section("Look",
            Row("Material", Picker(new[] { "Dynamic Glass", "Solid black" }, (int)s.Material, i => s.Material = (IslandMaterial)i)),
            Row("Tint with album artwork", Switch(s.TintFromArtwork, v => s.TintFromArtwork = v)),
            Caption("Both materials work in either style: glass or solid black, floating below the top edge or attached to it."));
        Section("Idle",
            Row("When idle", Picker(new[] { "Show a small pill", "Hide until the pointer arrives" }, s.HideWhenIdle ? 1 : 0, i => s.HideWhenIdle = i == 1)),
            SliderRow("Idle width", s.IdleWidth, 80, 260, 1, v => s.IdleWidth = v, v => $"{v:0} px"),
            SliderRow("Idle height", s.IdleHeight, 20, 44, 1, v => s.IdleHeight = v, v => $"{v:0} px"),
            SliderRow("Gap from the top edge", s.TopGap, 0, 12, 1, v => s.TopGap = v, v => $"{v:0} px"),
            Row("Hide during full-screen apps", Switch(s.HideInFullScreen, v => s.HideInFullScreen = v)));
    }

    void Island()
    {
        var s = Settings.Current;
        Section("Opening",
            Row("Live Activities only", Switch(s.ActivitiesOnly, v => s.ActivitiesOnly = v)),
            Caption("On, the island never opens: it shows Live Activities and banners as they happen, and nothing in between."),
            Row("Open the island by", Picker(new[] { "Hovering over it", "Clicking it", "Scrolling over it" }, (int)s.OpenWith, i => s.OpenWith = (OpenWith)i)),
            Row("Open when the pointer is", Picker(new[] { "Near the island", "On the island" }, (int)s.HoverArea, i => s.HoverArea = (HoverArea)i)),
            SliderRow("Hover delay", s.HoverDelay, 0, 0.6, 0.02, v => s.HoverDelay = v, v => $"{v:0.00}s"),
            Row("Clicking it opens it too, when it opens by hovering or scrolling", Switch(s.ClickOpens, v => s.ClickOpens = v)),
            Caption("Off, a click on the closed island goes through to whatever is under it."),
            Row("Open when dragging files toward it", Switch(s.ExpandOnFileDrag, v => s.ExpandOnFileDrag = v)),
            Row("Shake a dragged file to bring up the Basket", Switch(s.ShakeBasket, v => s.ShakeBasket = v)));
        Section("Gestures and keyboard",
            Row("Swipe down on the island to open it, up on its top edge to close it", Switch(s.Gestures, v => s.Gestures = v)),
            Caption("Swiping sideways over the music skips to the next or previous track. A mouse wheel works too."),
            Row($"Open and close the island with {IslandWindow.HotKeyText}", Switch(s.HotKey, v => s.HotKey = v)));
        Section("Tabs",
            Row("Home", Switch(s.TabHome, v => s.TabHome = v), Ui.Home),
            Row("Media", Switch(s.TabMedia, v => s.TabMedia = v), Ui.Media),
            Row("File Tray", Switch(s.TabTray, v => s.TabTray = v), Ui.Folder),
            Row("Clipboard", Switch(s.TabClipboard, v => s.TabClipboard = v), Ui.Paste),
            Row("System", Switch(s.TabSystem, v => s.TabSystem = v), Ui.Gauge),
            Row("Tools", Switch(s.TabTools, v => s.TabTools = v), "\uE90F"));
        FlashSection();
        Section("Live Activities",
            Row("Volume", Switch(s.LiveVolume, v => s.LiveVolume = v)),
            Row("Brightness", Switch(s.LiveBrightness, v => s.LiveBrightness = v)),
            Row("Charging and low battery", Switch(s.LiveCharging, v => s.LiveCharging = v)),
            Row("Headphones and controllers connecting", Switch(s.LiveHeadphones, v => s.LiveHeadphones = v)),
            Caption("Steam controllers get dedicated styling. Test haptics appears on controller banners only when the driver exposes a supported motor."),
            Row("Drives, with an Eject button", Switch(s.LiveDrives, v => s.LiveDrives = v)),
            Row("VPN connecting and disconnecting", Switch(s.LiveVpn, v => s.LiveVpn = v)),
            Caption("Brightness works on laptop screens; most external monitors do not report it."));
        var rumble = ControllerRumble.Shared;
        var test = new System.Windows.Controls.Button { Content = "Test rumble", Padding = new Thickness(10, 4, 10, 4) };
        var status = Caption(rumble.Status);
        test.Click += (_, _) => { rumble.Test(); if (status is TextBlock t) t.Text = rumble.Status; };
        var retry = new System.Windows.Controls.Button { Content = "Retry audio access" };
        retry.Click += (_, _) => rumble.Retry();
        Section("Controller rumble",
            Row("Test connected controllers", test),
            Row("Vibrate to media beats", Switch(s.RumbleMedia, v => s.RumbleMedia = v)),
            Row("Include videos and all other media", Switch(s.RumbleAllMedia, v => s.RumbleAllMedia = v)),
            Caption("Music-only mode uses known music apps and checked songs. Browser videos are excluded unless checked. Simultaneous system sounds cannot be separated."),
            Row("Skip Steam controllers resting on the puck", Switch(s.RumbleSkipDocked, v => s.RumbleSkipDocked = v)),
            Caption("Steam puck controllers use vendor HID rumble. Dock protection uses fresh controller power reports and stays silent while charging, externally powered, or unknown. Wireless puck connection alone is not docking; USB charging is also silenced."),
            SliderRow("Rumble strength", s.RumbleIntensity, 0, 1, 0.05, v => s.RumbleIntensity = v, v => $"{v:P0}"),
            status, retry,
            Caption("Analyzes local system audio bass onsets. No microphone, recording or upload. Other sounds mixed with eligible media can trigger pulses."));
        var addSong = new System.Windows.Controls.Button { Content = "Add current song to checklist" };
        var songList = new StackPanel();
        void Songs()
        {
            songList.Children.Clear();
            foreach (var song in s.RumbleSongs.ToArray())
            {
                var check = new CheckBox { Content = song.Title + " · " + song.Artist, IsChecked = song.Enabled, Foreground = Brushes.White, Margin = new Thickness(8) };
                check.Click += (_, _) => { var i = s.RumbleSongs.FindIndex(x => x.Title == song.Title && x.Artist == song.Artist); if (i >= 0) s.RumbleSongs[i] = song with { Enabled = check.IsChecked == true }; Save(); };
                songList.Children.Add(check);
            }
        }
        addSong.Click += (_, _) =>
        {
            var media = Hub.Media.Primary;
            if (media == null || string.IsNullOrEmpty(media.Title)) return;
            if (!s.RumbleSongs.Exists(x => x.Title == media.Title && x.Artist == media.Artist))
                s.RumbleSongs.Add(new RumbleSong(media.Title, media.Artist));
            Save(); Songs();
        };
        Songs();
        Section("Song checklist", addSong, songList);
        Section("More Live Activities",
            Row("Timers ring in the island, with Stop and Repeat", Switch(s.LiveTimers, v => s.LiveTimers = v)),
            Row("Alarms and timers from the Clock app", Switch(s.LiveClockApp, v => s.LiveClockApp = v)),
            Row("Camera and microphone in use, with privacy dots", Switch(s.LivePrivacy, v => s.LivePrivacy = v)),
            Row("Downloads finishing", Switch(s.LiveDownloads, v => s.LiveDownloads = v)),
            Row("Screenshots and screen recordings saved", Switch(s.LiveScreenshots, v => s.LiveScreenshots = v)),
            Row("Going offline and coming back", Switch(s.LiveNetwork, v => s.LiveNetwork = v)),
            Row("Displays connecting", Switch(s.LiveDisplays, v => s.LiveDisplays = v)),
            Row("Caps Lock", Switch(s.LiveCapsLock, v => s.LiveCapsLock = v)),
            Row("Keyboard layout changing", Switch(s.LiveKeyboard, v => s.LiveKeyboard = v)),
            Row("Running low on storage", Switch(s.LiveDiskSpace, v => s.LiveDiskSpace = v)),
            Row("Do not disturb turning on and off", Switch(s.LiveDoNotDisturb, v => s.LiveDoNotDisturb = v)),
            Caption(Services.SystemActivities.NotificationAccess == false
                ? "Windows has not let Isola read notifications, so Clock alerts stay as Windows shows them. Windows grants this to some apps only. Where it does, Isola shows the alert in the island and removes Windows' own copy; Windows offers no way to press Clock's Snooze, so the second button opens Clock."
                : "Clock alerts appear in the island and Windows' own copy is removed. Windows offers no way to press Clock's Snooze button, so the second button opens Clock. Screenshots are watched in Pictures\\Screenshots and Videos\\Captures."));
        Section("Windows volume overlay",
            Row("Hide it and show only Isola's bar", Switch(s.HideSystemOverlay, v => s.HideSystemOverlay = v)),
            Caption("Works on Windows 10. Windows 11 draws its overlay in a way apps cannot hide."));
        Section("Notifications",
            Row("Show banners from other apps and scripts", Switch(s.NotifyLinks, v => s.NotifyLinks = v)),
            Caption("Anything can show a banner in the island by opening an isola://notify link, for example:"),
            Code("start isola://notify?title=Done^&text=Build%20finished^&color=green"),
            Row("Let apps and scripts show Live Activities", Switch(s.ActivityLinks, v => s.ActivityLinks = v)),
            Caption("An isola://activity link starts a Live Activity with a checklist that updates in place, and ends it:"),
            Code("start \"\" \"isola://activity?id=build&title=Build&steps=done:Fetch|active:Compile|todo:Test\"\nstart \"\" \"isola://activity/end?id=build\""));
        Section("Clipboard",
            Row($"Keep {s.ClipboardLimit} items", Stepper(s.ClipboardLimit, 10, 200, 10, v => s.ClipboardLimit = v)),
            Caption("Copies from password managers are never recorded."));
    }

    // MARK: Building blocks

    /// <summary>The Mac's Tools page: each tool with its keys, on or off; off, its keys are left for other apps.</summary>
    void ToolsPage()
    {
        var s = Settings.Current;
        Section("The Ring",
            ToolRow("Ring of tools around the pointer", Tools.Label(Tools.Shortcut.Ring), s.ToolRing, v => s.ToolRing = v),
            Caption("Capture, copy text, dictate, pick a colour, open the tray or the clipboard, snap a window. Click one or press its number."));
        Section("Screen",
            ToolRow("Capture an area and mark it up", Tools.Label(Tools.Shortcut.Capture), s.ToolCapture, v => s.ToolCapture = v),
            ToolRow("Copy the text in an area", Tools.Label(Tools.Shortcut.CaptureText), s.ToolCaptureText, v => s.ToolCaptureText = v),
            Caption("Drag over an area or click a window. Text is read on this PC, in the languages Windows has installed."));
        Section("Dictation",
            ToolRow("Dictate anywhere (again to stop)", Tools.Label(Tools.Shortcut.Dictate), s.ToolDictate, v => s.ToolDictate = v),
            Row("Type it where I was", Switch(s.DictatePastes, v => s.DictatePastes = v)),
            Caption("What you say shows in the island as you say it, and goes on the clipboard. Windows needs Online speech recognition turned on for it."),
            Row("Speech privacy settings", Button("Open", () => Launch("ms-settings:privacy-speech"))));
        Section("Windows",
            Row("Snap windows from the keyboard", Switch(s.ToolSnap, v => s.ToolSnap = v)),
            Row("Halves", KeyCaps("Ctrl+Alt+ \u2190 \u2192 \u2191 \u2193")),
            Row("Fill the screen, centre", Keys(Tools.Label(Tools.Shortcut.Maximize), Tools.Label(Tools.Shortcut.Center))),
            Row("Quarters", KeyCaps("Ctrl+Alt+ U I J K")),
            Row("Thirds", KeyCaps("Ctrl+Alt+ D F G")));
        Section("Calls",
            ToolRow("Call timer, Mute and Leave in Zoom and Teams", Tools.Label(Tools.Shortcut.Mute), s.LiveCalls, v => s.LiveCalls = v),
            Caption("The shortcut mutes this PC's own microphone, so it works whatever the app."));
        Section("Keyboards",
            Caption("On keyboards with AltGr, Ctrl+Alt and a letter can type a character. Turn a tool off here to leave its keys free."));
    }

    /// <summary>A tool's row: what it does, its keys, and its switch, with room between them.</summary>
    static FrameworkElement ToolRow(string title, string keys, bool value, Action<bool> set)
    {
        var right = new StackPanel { Orientation = Orientation.Horizontal };
        var caps = KeyCaps(keys);
        caps.Margin = new Thickness(0, 0, 12, 0);
        right.Children.Add(caps);
        right.Children.Add(Switch(value, set));
        return Row(title, right);
    }

    /// <summary>Keys, written on a small cap.</summary>
    static FrameworkElement KeyCaps(string keys) => new Border
    {
        Child = new TextBlock { Text = keys, FontSize = 11, Foreground = Ui.White(0.85) },
        Padding = new Thickness(7, 3, 7, 3), CornerRadius = new CornerRadius(5), Background = Ui.White(0.07),
        BorderBrush = Ui.White(0.12), BorderThickness = new Thickness(1), VerticalAlignment = VerticalAlignment.Center,
    };

    static FrameworkElement Keys(params string[] keys)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        for (var i = 0; i < keys.Length; i++)
        {
            var cap = KeyCaps(keys[i]);
            if (i > 0) cap.Margin = new Thickness(8, 0, 0, 0);
            row.Children.Add(cap);
        }
        return row;
    }

    /// <summary>
    /// Flash: what Flash plays, in the island. Pairing trades the code from Flash's Devices page for a key; once paired,
    /// where it stands with Flash, and Unpair. It follows the connection while it's on screen.
    /// </summary>
    void FlashSection()
    {
        var s = Settings.Current;
        var flash = Services.FlashConnection.Shared;
        var body = new StackPanel();
        var address = Field(flash.Address, 230);
        var code = Field("", 110);
        void Pair() => flash.Pair(code.Text, address.Text);
        code.KeyDown += (_, e) => { if (e.Key == Key.Enter) Pair(); };
        void Paint()
        {
            body.Children.Clear();
            void Add(FrameworkElement e)
            {
                if (body.Children.Count > 0) body.Children.Add(new Border { Height = 1, Background = Divider, Margin = new Thickness(12, 0, 12, 0) });
                body.Children.Add(e);
            }
            if (flash.IsPaired)
            {
                code.Text = "";
                Add(Row($"Paired with Flash at {flash.Address}", Button("Unpair", flash.Unpair)));
                var line = flash.Status switch
                {
                    Services.FlashConnection.State.Off => "Turned off above.",
                    Services.FlashConnection.State.Connecting => "Connecting\u2026",
                    Services.FlashConnection.State.Connected => "Connected.",
                    Services.FlashConnection.State.Unreachable => $"{flash.Why} Trying again.",
                    _ => "",
                };
                if (line.Length > 0) Add(Caption(line));
                return;
            }
            if (flash.Status == Services.FlashConnection.State.SignedOut)
                Add(Caption("Flash took Isola off its Devices page. Pair again to show what it plays."));
            Add(Row("Flash's address", address));
            Add(Row("Code from Flash", code));
            var pair = (Border)Button(flash.Pairing ? "Pairing\u2026" : "Pair with Flash", () => { if (!flash.Pairing) Pair(); });
            pair.Background = Ui.Brush(Accent);
            Ui.Hover(pair, Ui.Brush(Accent), Ui.Brush(Ui.Rgb(64, 156, 255)));
            // Under the fields, lined up with them, never in the middle.
            pair.HorizontalAlignment = HorizontalAlignment.Left;
            pair.Margin = new Thickness(12, 10, 12, 10);
            Add(pair);
            var help = (TextBlock)Caption(flash.PairError.Length > 0 ? flash.PairError
                : "On Flash, open Devices and make a code under Isola. Leave the address as it is when Flash runs on this PC.");
            if (flash.PairError.Length > 0) help.Foreground = Ui.Brush(Ui.Orange);
            Add(help);
        }
        Paint();
        Action changed = () => Dispatcher.InvokeAsync(Paint);
        flash.Changed += changed;
        body.Unloaded += (_, _) => flash.Changed -= changed;
        Section("Flash",
            Row("Show what Flash plays", Switch(s.FlashMedia, v => { s.FlashMedia = v; flash.Refresh(); })),
            Caption("Music Flash plays itself shows in the island like any other player, with its controls: on this PC, on Flash Bot or on speakers."),
            body);
    }

    /// <summary>A text box for a settings row, in the window's look.</summary>
    static TextBox Field(string text, double width) => new()
    {
        Text = text, Width = width, FontSize = 13, Foreground = Brushes.White, CaretBrush = Brushes.White,
        Background = Ui.White(0.08), BorderBrush = Ui.White(0.14), BorderThickness = new Thickness(1),
        Padding = new Thickness(6, 3, 6, 3), VerticalContentAlignment = VerticalAlignment.Center,
    };

    /// <summary>A small rounded button, as Quit's.</summary>
    static FrameworkElement Button(string title, Action click)
    {
        var b = new Border
        {
            Child = new TextBlock { Text = title, FontSize = 12.5 }, Padding = new Thickness(12, 4, 12, 4),
            CornerRadius = new CornerRadius(6), Background = Ui.White(0.1), Cursor = Cursors.Hand,
        };
        Ui.Hover(b, Ui.White(0.1), Ui.White(0.16));
        b.MouseLeftButtonUp += (_, _) => click();
        return b;
    }

    static void Launch(string uri)
    {
        try { System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(uri) { UseShellExecute = true }); }
        catch { }
    }

    void Section(string title, params FrameworkElement[] rows)
    {
        // Searching: only the rows that match (by their own words or the section's title), under the page's name.
        if (query.Length > 0)
        {
            var section = title;
            rows = rows.Where(r => !Equals(r.Tag, CaptionTag) && Matches(TextOf(r) + " " + section)).ToArray();
            if (rows.Length == 0) return;
            found += rows.Length;
            title = $"{pageName} \u203a {title}";
        }
        list.Children.Add(new TextBlock
        {
            Text = title, FontSize = 13, FontWeight = FontWeights.SemiBold, Foreground = Ui.White(0.85),
            Margin = new Thickness(4, 18, 0, 7),
        });
        var stack = new StackPanel();
        for (var i = 0; i < rows.Length; i++)
        {
            if (i > 0) stack.Children.Add(new Border { Height = 1, Background = Divider, Margin = new Thickness(12, 0, 12, 0) });
            stack.Children.Add(rows[i]);
        }
        list.Children.Add(new Border
        {
            Child = stack, Background = Card, BorderBrush = CardEdge, BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(10),
        });
    }

    static FrameworkElement Row(string title, FrameworkElement control, string? glyph = null)
    {
        var row = new DockPanel { Margin = new Thickness(12, 0, 12, 0), MinHeight = 40, LastChildFill = false };
        control.VerticalAlignment = VerticalAlignment.Center;
        DockPanel.SetDock(control, Dock.Right);
        row.Children.Add(control);
        var label = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 9, 12, 9) };
        if (glyph is not null)
        {
            var icon = Ui.Glyph(glyph, 13, Ui.Brush(Accent));
            icon.Width = 20;
            icon.Margin = new Thickness(0, 0, 8, 0);
            label.Children.Add(icon);
        }
        label.Children.Add(new TextBlock { Text = title, FontSize = 13, VerticalAlignment = VerticalAlignment.Center, TextWrapping = TextWrapping.Wrap, MaxWidth = 300 });
        row.Children.Add(label);
        return row;
    }

    /// <summary>Marks captions and examples, which explain settings rather than being ones, so a search leaves them out.</summary>
    const string CaptionTag = "caption";

    static FrameworkElement Caption(string text) => new TextBlock
    {
        Text = text, FontSize = 11.5, Foreground = Secondary, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(12, 9, 12, 10),
        Tag = CaptionTag,
    };

    static FrameworkElement Code(string text) => new TextBox
    {
        Tag = CaptionTag,
        Text = text, IsReadOnly = true, FontFamily = Ui.Mono, FontSize = 11.5, Foreground = Ui.White(0.85),
        Background = Brushes.Transparent, BorderThickness = new Thickness(0), Margin = new Thickness(10, 0, 12, 10), TextWrapping = TextWrapping.Wrap,
    };

    static FrameworkElement Value(string text) => new TextBlock { Text = text, FontSize = 13, Foreground = Secondary };

    static void Save() => Settings.Save();

    /// <summary>A Mac switch: a capsule that slides its knob across and fills with the accent colour.</summary>
    internal static FrameworkElement Switch(bool value, Action<bool> set)
    {
        const double W = 38, H = 22, Knob = 18;
        var on = value;
        var track = new Border { Width = W, Height = H, CornerRadius = new CornerRadius(H / 2), Cursor = Cursors.Hand };
        var knob = new Border
        {
            Width = Knob, Height = Knob, CornerRadius = new CornerRadius(Knob / 2), Background = Brushes.White,
            HorizontalAlignment = HorizontalAlignment.Left, Margin = new Thickness(2, 0, 0, 0),
            Effect = new DropShadowEffect { BlurRadius = 4, ShadowDepth = 1, Opacity = 0.35, Direction = 270 },
            RenderTransform = new TranslateTransform(),
        };
        track.Child = knob;
        void Paint(bool animate)
        {
            var color = on ? Accent : Ui.Rgb(255, 255, 255, 40);
            var brush = new SolidColorBrush(((track.Background as SolidColorBrush)?.Color) ?? color);
            track.Background = brush;
            var ms = TimeSpan.FromMilliseconds(animate ? 180 : 0);
            brush.BeginAnimation(SolidColorBrush.ColorProperty, new ColorAnimation(color, ms));
            ((TranslateTransform)knob.RenderTransform).BeginAnimation(TranslateTransform.XProperty,
                new DoubleAnimation(on ? W - Knob - 4 : 0, ms) { EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } });
        }
        Paint(false);
        track.MouseLeftButtonUp += (_, _) =>
        {
            on = !on;
            Paint(true);
            set(on);
            Save();
        };
        return track;
    }

    /// <summary>A Mac pop-up button: the current choice with up-down chevrons, opening a menu that ticks the current one.</summary>
    static FrameworkElement Picker(string[] options, int selected, Action<int> set)
    {
        var text = new TextBlock { Text = options[Math.Clamp(selected, 0, options.Length - 1)], FontSize = 13, VerticalAlignment = VerticalAlignment.Center };
        var chevrons = Ui.Glyph("", 9, Ui.White(0.8));
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        row.Children.Add(text);
        var chip = new Border
        {
            Child = chevrons, Width = 16, Height = 16, CornerRadius = new CornerRadius(4), Background = Ui.Brush(Accent),
            Margin = new Thickness(10, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center,
        };
        row.Children.Add(chip);
        var button = new Border
        {
            Child = row, Padding = new Thickness(10, 3, 3, 3), CornerRadius = new CornerRadius(6), Background = Ui.White(0.1),
            BorderBrush = Ui.White(0.08), BorderThickness = new Thickness(1), Cursor = Cursors.Hand,
        };
        Ui.Hover(button, Ui.White(0.1), Ui.White(0.15));

        var menu = new StackPanel { Margin = new Thickness(5) };
        var popup = new Popup
        {
            PlacementTarget = button, Placement = PlacementMode.Bottom, StaysOpen = false, AllowsTransparency = true,
            PopupAnimation = PopupAnimation.Fade, VerticalOffset = 4,
            Child = new Border
            {
                Child = menu, Background = Ui.Brush(Ui.Rgb(44, 44, 48)), BorderBrush = Ui.White(0.12), BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(8), Margin = new Thickness(0, 0, 10, 10),
                Effect = new DropShadowEffect { BlurRadius = 18, ShadowDepth = 4, Opacity = 0.45, Direction = 270 },
            },
        };
        for (var i = 0; i < options.Length; i++)
        {
            var index = i;
            var item = new DockPanel { LastChildFill = true };
            var tick = Ui.Glyph(Ui.Check, 11);
            tick.Width = 18;
            item.Children.Add(tick);
            item.Children.Add(new TextBlock { Text = options[i], FontSize = 13, Margin = new Thickness(4, 0, 12, 0), VerticalAlignment = VerticalAlignment.Center });
            var entry = new Border { Child = item, Padding = new Thickness(6, 4, 6, 4), CornerRadius = new CornerRadius(5), Background = Brushes.Transparent, Cursor = Cursors.Hand, MinWidth = 160 };
            Ui.Hover(entry, Brushes.Transparent, Ui.Brush(Accent));
            entry.MouseLeftButtonUp += (_, _) =>
            {
                popup.IsOpen = false;
                selected = index;
                text.Text = options[index];
                set(index);
                Save();
            };
            menu.Children.Add(entry);
        }
        button.MouseLeftButtonUp += (_, _) =>
        {
            for (var i = 0; i < menu.Children.Count; i++)
                ((TextBlock)((DockPanel)((Border)menu.Children[i]).Child).Children[0]).Opacity = i == selected ? 1 : 0;
            popup.IsOpen = true;
        };
        return button;
    }

    /// <summary>A row with a thin Mac slider between the label and its value.</summary>
    static FrameworkElement SliderRow(string title, double value, double min, double max, double step, Action<double> set, Func<double, string> format)
    {
        var grid = new Grid { Margin = new Thickness(12, 0, 12, 0), MinHeight = 40 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(56) });
        grid.Children.Add(new TextBlock { Text = title, FontSize = 13, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 14, 0) });

        var readout = new TextBlock { Text = format(value), FontSize = 12, Foreground = Secondary, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
        readout.Typography.NumeralAlignment = FontNumeralAlignment.Tabular;
        Grid.SetColumn(readout, 2);
        grid.Children.Add(readout);

        var track = new Grid { Height = 22, Background = Brushes.Transparent, VerticalAlignment = VerticalAlignment.Center, Cursor = Cursors.Hand };
        var rail = new Border { Height = 4, CornerRadius = new CornerRadius(2), Background = Ui.White(0.15), VerticalAlignment = VerticalAlignment.Center };
        var fill = new Border { Height = 4, CornerRadius = new CornerRadius(2), Background = Ui.Brush(Accent), HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center };
        var knob = new Border
        {
            Width = 18, Height = 18, CornerRadius = new CornerRadius(9), Background = Brushes.White, HorizontalAlignment = HorizontalAlignment.Left,
            Effect = new DropShadowEffect { BlurRadius = 4, ShadowDepth = 1, Opacity = 0.4, Direction = 270 },
        };
        track.Children.Add(rail);
        track.Children.Add(fill);
        track.Children.Add(knob);
        Grid.SetColumn(track, 1);
        grid.Children.Add(track);

        void Layout()
        {
            var f = (value - min) / (max - min);
            var usable = Math.Max(track.ActualWidth - 18, 0);
            knob.Margin = new Thickness(usable * f, 0, 0, 0);
            fill.Width = usable * f + 9;
        }
        void Drag(double x)
        {
            var usable = Math.Max(track.ActualWidth - 18, 1);
            var v = min + Math.Clamp((x - 9) / usable, 0, 1) * (max - min);
            v = Math.Round(v / step) * step;
            if (Math.Abs(v - value) < step / 2) return;
            value = Math.Clamp(v, min, max);
            readout.Text = format(value);
            Layout();
            set(value);
        }
        track.SizeChanged += (_, _) => Layout();
        track.MouseLeftButtonDown += (_, e) => { track.CaptureMouse(); Drag(e.GetPosition(track).X); };
        track.MouseMove += (_, e) => { if (track.IsMouseCaptured) Drag(e.GetPosition(track).X); };
        track.MouseLeftButtonUp += (_, _) => { if (track.IsMouseCaptured) { track.ReleaseMouseCapture(); Save(); } };
        return grid;
    }

    /// <summary>A Mac stepper: minus and plus joined in one rounded pill.</summary>
    static FrameworkElement Stepper(int value, int min, int max, int step, Action<int> set)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        var host = new Border
        {
            Child = row, CornerRadius = new CornerRadius(6), Background = Ui.White(0.1), BorderBrush = Ui.White(0.08),
            BorderThickness = new Thickness(1), ClipToBounds = true,
        };
        Border Button(string glyph, int delta)
        {
            var b = new Border { Child = Ui.Glyph(glyph, 10), Width = 28, Height = 24, Background = Brushes.Transparent, Cursor = Cursors.Hand };
            Ui.Hover(b, Brushes.Transparent, Ui.White(0.1));
            b.MouseLeftButtonUp += (_, _) =>
            {
                var next = Math.Clamp(value + delta, min, max);
                if (next == value) return;
                value = next;
                set(value);
                Save();
                // The row's label shows the count: refresh this page.
                if (host.Tag is Action refresh) refresh();
            };
            return b;
        }
        row.Children.Add(Button("", -step));
        row.Children.Add(new Border { Width = 1, Background = Ui.White(0.12) });
        row.Children.Add(Button("", step));
        host.Loaded += (_, _) =>
        {
            // Find the row's label and keep it in step with the value.
            if (host.Parent is DockPanel dock)
                foreach (var child in dock.Children)
                    if (child is StackPanel sp && sp.Children.Count > 0 && sp.Children[^1] is TextBlock label)
                        host.Tag = (Action)(() => label.Text = $"Keep {value} items");
        };
        return host;
    }

    // MARK: Window chrome

    [DllImport("dwmapi.dll")]
    static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

    /// <summary>A dark title bar, in the window's own colour on Windows 11.</summary>
    void DarkTitleBar()
    {
        var hwnd = new WindowInteropHelper(this).Handle;
        var on = 1;
        DwmSetWindowAttribute(hwnd, 20, ref on, sizeof(int)); // DWMWA_USE_IMMERSIVE_DARK_MODE
        var caption = 0x00272424; // COLORREF (BGR) of the toolbar
        DwmSetWindowAttribute(hwnd, 35, ref caption, sizeof(int)); // DWMWA_CAPTION_COLOR (Windows 11)
    }
}
