using System;
using System.Drawing;
using System.Windows.Forms;

namespace Isola;

/// <summary>
/// Isola's icon in the notification area: open the island, turn the Dynamic Island on or off, Settings, updates
/// (checking, and following dev builds) and Quit.
/// </summary>
sealed class TrayIcon : IDisposable
{
    readonly NotifyIcon icon;

    public TrayIcon(Action openSettings, Action quit, Action openIsland)
    {
        var menu = new ContextMenuStrip();
        menu.Items.Add($"Open the island ({IslandWindow.HotKeyText})", null, (_, _) => openIsland());
        var island = new ToolStripMenuItem("Dynamic Island");
        island.Click += (_, _) =>
        {
            Settings.Current.IslandOn = !Settings.Current.IslandOn;
            Settings.Save();
        };
        menu.Opening += (_, _) => island.Checked = Settings.Current.IslandOn;
        menu.Items.Add(island);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Settings…", null, (_, _) => openSettings());
        menu.Items.Add(new ToolStripSeparator());
        // Updates: with something newer found, the first one updates; otherwise it checks and says what it found.
        var update = new ToolStripMenuItem("Check for updates");
        update.Click += (_, _) =>
        {
            if (Updater.Newer is not null) Updater.Install();
            else Updater.Check(announce: true);
        };
        var dev = new ToolStripMenuItem("Follow dev builds");
        dev.Click += (_, _) =>
        {
            Settings.Current.DevUpdates = !Updater.Dev;
            Settings.Save();
            Updater.Check(announce: true);
        };
        menu.Opening += (_, _) =>
        {
            update.Text = Updater.Updating ? "Updating…" : Updater.Newer is { } newer ? $"Update to {newer.Label}" : "Check for updates";
            update.Enabled = !Updater.Updating;
            dev.Checked = Updater.Dev;
        };
        menu.Items.Add(update);
        menu.Items.Add(dev);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Quit Isola", null, (_, _) => quit());

        using var stream = typeof(TrayIcon).Assembly.GetManifestResourceStream("Isola.ico");
        icon = new NotifyIcon
        {
            Icon = stream is null ? SystemIcons.Application : new Icon(stream, SystemInformation.SmallIconSize),
            Text = "Isola",
            ContextMenuStrip = menu,
            Visible = true,
        };
        icon.MouseClick += (_, e) => { if (e.Button == MouseButtons.Left) openSettings(); };
    }

    public void Dispose()
    {
        icon.Visible = false;
        icon.Dispose();
    }
}
