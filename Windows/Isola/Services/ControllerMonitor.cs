using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows.Media;
using System.Windows.Threading;
using Windows.Gaming.Input;
using Windows.System.Power;

namespace Isola.Services;

/// <summary>Observes native and Steam Input gamepads without consuming game input.</summary>
sealed class ControllerMonitor
{
    readonly Action<Banner, double> show;
    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromSeconds(2) };
    readonly Dictionary<string, RawGameController> connected = new();
    readonly HashSet<string> low = new();
    bool seeded;

    public ControllerMonitor(Action<Banner, double> show) => this.show = show;

    public void Start()
    {
        Poll();
        timer.Tick += (_, _) => Poll();
        timer.Start();
    }

    void Poll()
    {
        try
        {
            var current = RawGameController.RawGameControllers.ToArray();
            var ids = new HashSet<string>();
            foreach (var controller in current)
            {
                var id = controller.NonRoamableId;
                ids.Add(id);
                if (!connected.ContainsKey(id) && seeded)
                    Announce(controller, "Connected · Ready to play", Ui.Blue);
                connected[id] = controller;
                var battery = controller.TryGetBatteryReport();
                if (battery.RemainingCapacityInMilliwattHours is int remaining &&
                    battery.FullChargeCapacityInMilliwattHours is int full && full > 0)
                {
                    var fraction = (double)remaining / full;
                    if (fraction > 0.2 || battery.Status == BatteryStatus.Charging)
                        low.Remove(id);
                    else if (fraction <= 0.15 && seeded && Settings.Current.LiveHeadphones && low.Add(id))
                        Announce(controller, $"Battery low · {Math.Clamp((int)(fraction * 100), 0, 100)}%", Ui.Orange);
                }
            }
            foreach (var id in connected.Keys.Where(id => !ids.Contains(id)).ToArray())
            {
                Announce(connected[id], "Disconnected", Ui.Gray);
                connected.Remove(id);
                low.Remove(id);
            }
            seeded = true;
        }
        catch (Exception e) when (e is System.Runtime.InteropServices.COMException || e is NotSupportedException)
        {
            // A missing/unavailable device API must not interrupt the island.
        }
    }

    void Announce(RawGameController controller, string subtitle, Color tint)
    {
        if (!Settings.Current.LiveHeadphones) return;
        var name = string.IsNullOrWhiteSpace(controller.DisplayName) ? "Game controller" : controller.DisplayName;
        var steam = controller.HardwareVendorId == 0x28de || name.Contains("Steam Controller", StringComparison.OrdinalIgnoreCase);
        if (steam && name.Contains("Puck", StringComparison.OrdinalIgnoreCase)) name = "Steam Controller";
        var motor = controller.SimpleHapticsControllers.FirstOrDefault(h => h.SupportedFeedback.Count > 0);
        BannerAction? action = null;
        if (steam && subtitle != "Disconnected" && motor is not null)
            action = new BannerAction("Test haptics", "\uE767", () => ControllerRumble.Shared.Test());
        show(new Banner("\uE7FC", steam ? Ui.Blue : tint, name, subtitle, action)
            { Controller = true, SteamController = steam }, 5);
    }
}
