using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using Isola.Services;

namespace Isola.Views;

/// <summary>
/// The Tools tab, as on the Mac: Isola's tools as tiles, each with its keys. Using one closes the island first, so it
/// isn't in the way (or in the picture), then does it.
/// </summary>
sealed class ToolsView : ITabView
{
    readonly Action collapse;
    readonly UniformGrid grid = new() { Columns = 4, Margin = new Thickness(-5), VerticalAlignment = VerticalAlignment.Center };

    public FrameworkElement Root => grid;

    public ToolsView(Action collapse)
    {
        this.collapse = collapse;
        var purple = Ui.Rgb(166, 115, 255);
        Add("Capture", "", null, Ui.Rgb(89, 166, 255), Tools.Shortcut.Capture, () => Close(Capture.Markup));
        Add("Copy Text", Ui.Font, null, Ui.Rgb(77, 217, 204), Tools.Shortcut.CaptureText, () => Close(Capture.Text));
        Add("Dictate", "", null, Ui.Rgb(255, 102, 153), Tools.Shortcut.Dictate, () => Close(Dictation.Shared.Toggle));
        Add("Pick Colour", Ui.Color, null, Ui.Rgb(255, 179, 64), null, () => Close(Tools.PickColour));
        Add("Left Half", null, c => Tools.ScreenIcon(16, 0, 0.5, Ui.Brush(c)), purple, Tools.Shortcut.SnapLeft, () => Close(() => WindowSnap.Snap(WindowSnap.Spot.Left)));
        Add("Right Half", null, c => Tools.ScreenIcon(16, 0.5, 0.5, Ui.Brush(c)), purple, Tools.Shortcut.SnapRight, () => Close(() => WindowSnap.Snap(WindowSnap.Spot.Right)));
        Add("Fill Screen", null, c => Tools.ScreenIcon(16, 0, 1, Ui.Brush(c)), purple, Tools.Shortcut.Maximize, () => Close(() => WindowSnap.Snap(WindowSnap.Spot.Maximize)));
        Add("Mute Mic", Ui.Mute, null, Ui.Rgb(255, 115, 102), Tools.Shortcut.Mute, CallControls.Shared.ToggleMute);
    }

    public void Shown() { }
    public void Hidden() { }

    /// <summary>Closes the island, then does THEN once it has gone.</summary>
    void Close(Action then)
    {
        collapse();
        Tools.After(0.35, then);
    }

    void Add(string title, string? glyph, Func<Color, FrameworkElement>? icon, Color color, Tools.Shortcut? keys, Action perform)
    {
        var mark = icon?.Invoke(color) ?? Ui.Glyph(glyph ?? "", 14, Ui.Brush(color));
        mark.HorizontalAlignment = HorizontalAlignment.Center;
        mark.VerticalAlignment = VerticalAlignment.Center;
        var disc = new Border { Width = 32, Height = 32, CornerRadius = new CornerRadius(16), Background = Ui.Fill, Child = mark };

        var words = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(10, 0, 0, 0) };
        words.Children.Add(Ui.Label(title, 12, FontWeights.SemiBold));
        var caption = Ui.Label(keys is { } k ? Tools.Label(k) : "Click", 11, FontWeights.Normal, Ui.Second);
        words.Children.Add(caption);

        var row = new DockPanel { LastChildFill = true };
        DockPanel.SetDock(disc, Dock.Left);
        row.Children.Add(disc);
        row.Children.Add(words);

        var tile = new Border
        {
            Height = 56, CornerRadius = new CornerRadius(16), Background = Ui.Fill, Padding = new Thickness(10, 0, 10, 0),
            Margin = new Thickness(5), Child = row, Cursor = Cursors.Hand,
        };
        Ui.Hover(tile, Ui.Fill, Ui.FillHover);
        Ui.Press(tile, 0.97);
        tile.MouseLeftButtonUp += (_, e) =>
        {
            e.Handled = true;
            perform();
        };
        grid.Children.Add(tile);
    }
}
