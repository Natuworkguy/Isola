using System;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Media.Imaging;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;
using Windows.Storage.Streams;

namespace Isola.Services;

/// <summary>
/// Reading the text in a picture, on this PC (Windows' own text recognition, in the languages set up in Windows), for
/// capturing the text in any part of the screen and for the markup window's Copy Text.
/// </summary>
static class Ocr
{
    /// <summary>The text in IMAGE, line by line, top to bottom; empty when there is none or it can't be read.</summary>
    public static async Task<string> Text(BitmapSource image)
    {
        try
        {
            var engine = OcrEngine.TryCreateFromUserProfileLanguages()
                ?? OcrEngine.TryCreateFromLanguage(new Windows.Globalization.Language("en-US"));
            if (engine is null) return "";
            // Windows reads pictures up to a size; a bigger capture is scaled down to fit.
            var limit = (double)OcrEngine.MaxImageDimension;
            var scale = Math.Min(1, limit / Math.Max(image.PixelWidth, image.PixelHeight));
            BitmapSource source = scale < 1 ? new TransformedBitmap(image, new System.Windows.Media.ScaleTransform(scale, scale)) : image;

            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(System.Windows.Media.Imaging.BitmapFrame.Create(source));
            using var png = new MemoryStream();
            encoder.Save(png);

            using var stream = new InMemoryRandomAccessStream();
            using (var writer = new DataWriter(stream.GetOutputStreamAt(0)))
            {
                writer.WriteBytes(png.ToArray());
                await writer.StoreAsync();
                await writer.FlushAsync();
                writer.DetachStream();
            }
            stream.Seek(0);
            var decoder = await Windows.Graphics.Imaging.BitmapDecoder.CreateAsync(stream);
            using var bitmap = await decoder.GetSoftwareBitmapAsync(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied);
            var result = await engine.RecognizeAsync(bitmap);
            return string.Join("\n", result.Lines.Select(l => l.Text)).Trim();
        }
        catch
        {
            return "";
        }
    }

    /// <summary>Reads IMAGE and puts its text on the clipboard, saying in the island how it went.</summary>
    public static async void CopyText(BitmapSource image)
    {
        var found = await Text(image);
        if (found.Length == 0)
        {
            Hub.Island.ShowToolBanner(new Banner(Glyph, Ui.Orange, "No text found", "There's nothing to read in it."), 2.5);
            return;
        }
        try { System.Windows.Clipboard.SetText(found); } catch { }
        var words = found.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Length;
        Hub.Island.ShowToolBanner(new Banner(Glyph, Ui.Green, "Copied the text", $"{words} word{(words == 1 ? "" : "s")}"), 2.5);
    }

    /// <summary>The text glyph, as on the Copy Text tile.</summary>
    public const string Glyph = Ui.Font;
}
