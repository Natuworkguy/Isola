using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using Isola.Services;

namespace Isola.Views;

/// <summary>
/// The Tools tab, as on the Mac: Isola's tools as tiles, each with its keys. Using one closes the island first, so it
/// isn't in the way (or in the picture), then does it.
/// </summary>
sealed class ToolsView : ITabView
{
    readonly Action collapse;
    readonly UniformGrid grid = new() { Columns = 4, VerticalAlignment = VerticalAlignment.Center };

    public FrameworkElement Root => grid;

    public ToolsView(Action collapse)
    {
        this.collapse = collapse;
        var purple = (Ui.Rgb(166, 115, 255), Ui.Rgb(115, 64, 217));
        Add("Capture", "", null, (Ui.Rgb(89, 166, 255), Ui.Rgb(38, 102, 242)), Tools.Shortcut.Capture, () => Close(Capture.Markup));
        Add("Copy Text", Ui.Font, null, (Ui.Rgb(77, 217, 204), Ui.Rgb(26, 140, 153)), Tools.Shortcut.CaptureText, () => Close(Capture.Text));
        Add("Dictate", "", null, (Ui.Rgb(255, 102, 153), Ui.Rgb(217, 51, 115)), Tools.Shortcut.Dictate, () => Close(Dictation.Shared.Toggle));
        Add("Pick Colour", Ui.Color, null, (Ui.Rgb(255, 179, 64), Ui.Rgb(242, 115, 26)), null, () => Close(Tools.PickColour));
        Add("Left Half", null, () => Tools.ScreenIcon(16, 0, 0.5), purple, Tools.Shortcut.SnapLeft, () => Close(() => WindowSnap.Snap(WindowSnap.Spot.Left)));
        Add("Right Half", null, () => Tools.ScreenIcon(16, 0.5, 0.5), purple, Tools.Shortcut.SnapRight, () => Close(() => WindowSnap.Snap(WindowSnap.Spot.Right)));
        Add("Fill Screen", null, () => Tools.ScreenIcon(16, 0, 1), purple, Tools.Shortcut.Maximize, () => Close(() => WindowSnap.Snap(WindowSnap.Spot.Maximize)));
        Add("Mute Mic", Ui.Mute, null, (Ui.Rgb(255, 115, 102), Ui.Rgb(217, 51, 51)), Tools.Shortcut.Mute, CallControls.Shared.ToggleMute);
    }

    public void Shown() { }
    public void Hidden() { }

    /// <summary>Closes the island, then does THEN once it has gone.</summary>
    void Close(Action then)
    {
        collapse();
        Tools.After(0.35, then);
    }

    void Add(string title, string? glyph, Func<FrameworkElement>? icon, (Color top, Color bottom) colors, Tools.Shortcut? keys, Action perform)
    {
        var square = new Border
        {
            Width = 30, Height = 30, CornerRadius = new CornerRadius(9),
            Background = new LinearGradientBrush(colors.top, colors.bottom, 90),
            Effect = new DropShadowEffect { Color = colors.bottom, BlurRadius = 4, ShadowDepth = 1, Direction = 270, Opacity = 0.45 },
        };
        var mark = icon?.Invoke() ?? Ui.Glyph(glyph ?? "", 14);
        mark.HorizontalAlignment = HorizontalAlignment.Center;
        mark.VerticalAlignment = VerticalAlignment.Center;
        square.Child = mark;

        var words = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(9, 0, 0, 0) };
        words.Children.Add(Ui.Label(title, 11.5, FontWeights.SemiBold));
        var caption = Ui.Label(keys is { } k ? Tools.Label(k) : "Click", 9.5, FontWeights.Medium, 0.45);
        caption.Margin = new Thickness(0, 2, 0, 0);
        words.Children.Add(caption);

        var row = new DockPanel { LastChildFill = true };
        DockPanel.SetDock(square, Dock.Left);
        row.Children.Add(square);
        row.Children.Add(words);

        var scale = new ScaleTransform(1, 1);
        var tile = new Border
        {
            Height = 46, CornerRadius = new CornerRadius(13), Background = Ui.White(0.06), Padding = new Thickness(9, 0, 9, 0),
            Margin = new Thickness(4), Child = row, Cursor = Cursors.Hand, RenderTransform = scale,
            RenderTransformOrigin = new Point(0.5, 0.5),
        };
        var shadow = (DropShadowEffect)square.Effect;
        tile.MouseEnter += (_, _) => Hover(true);
        tile.MouseLeave += (_, _) => Hover(false);
        tile.MouseLeftButtonUp += (_, e) =>
        {
            e.Handled = true;
            perform();
        };
        grid.Children.Add(tile);

        void Hover(bool inside)
        {
            tile.Background = Ui.White(inside ? 0.13 : 0.06);
            var to = inside ? 1.03 : 1;
            var ms = TimeSpan.FromMilliseconds(150);
            var ease = new CubicEase { EasingMode = EasingMode.EaseOut };
            scale.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(to, ms) { EasingFunction = ease });
            scale.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(to, ms) { EasingFunction = ease });
            shadow.BeginAnimation(DropShadowEffect.BlurRadiusProperty, new DoubleAnimation(inside ? 10 : 4, ms));
        }
    }
}
