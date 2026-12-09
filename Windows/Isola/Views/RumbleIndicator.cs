using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using Isola.Services;

namespace Isola.Views;

/// Successful song-triggered output only, not the settings test.
sealed class RumbleIndicator : Border
{
    public RumbleIndicator(NowPlayer player)
    {
        Width = 32;
        Height = 16;
        Margin = new Thickness(5, 0, 0, 0);
        ToolTip = "Stop rumble until the song changes";
        Focusable = true;
        Cursor = System.Windows.Input.Cursors.Hand;
        System.Windows.Automation.AutomationProperties.SetName(this, "Controller rumbling to this song");
        var lines = new System.Windows.Shapes.Path
        {
            Data = Geometry.Parse("M 7,5 L 11,3 L 21,3 L 25,5 L 27,13 Q 27,17 23,14 L 20,11 L 12,11 L 9,14 Q 5,17 5,13 Z M 10,6 L 10,10 M 8,8 L 12,8 M 21,7 L 21,8 M 23,9 L 23,10 M 2,5 Q -1,8 2,12 M 30,5 Q 33,8 30,12"),
            Stroke = Brushes.MediumAquamarine,
            StrokeThickness = 1.7,
            Stretch = Stretch.Uniform
        };
        Child = lines;
        var slash = new System.Windows.Shapes.Path
        {
            Data = Geometry.Parse("M 2,1 L 30,15"), Stroke = Brushes.Gray,
            StrokeThickness = 2, Stretch = Stretch.Fill
        };
        var icon = new Grid();
        Child = null;
        icon.Children.Add(lines);
        icon.Children.Add(slash);
        Child = icon;
        void Update()
        {
            bool muted = ControllerRumble.Shared.IsMuted(player);
            Visibility = muted || ControllerRumble.Shared.IsVibrating(player)
                ? Visibility.Visible : Visibility.Collapsed;
            lines.Stroke = muted ? Brushes.Gray : Brushes.MediumAquamarine;
            slash.Visibility = muted ? Visibility.Visible : Visibility.Collapsed;
            ToolTip = muted ? "Click to resume rumble for this song" : "Stop rumble until the song changes";
        }
        void Mute()
        {
            ControllerRumble.Shared.MuteCurrentSong();
        }
        MouseLeftButtonDown += (_, e) => { Mute(); e.Handled = true; };
        KeyDown += (_, e) => { if (e.Key is System.Windows.Input.Key.Space or System.Windows.Input.Key.Enter) { Mute(); e.Handled = true; } };
        Loaded += (_, _) => { ControllerRumble.Shared.VibrationChanged += Update; Update(); };
        Unloaded += (_, _) => ControllerRumble.Shared.VibrationChanged -= Update;
        Update();
    }
}
