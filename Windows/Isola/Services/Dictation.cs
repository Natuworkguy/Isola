using System;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Threading;
using Windows.Media.SpeechRecognition;

namespace Isola.Services;

/// <summary>
/// Dictation from anywhere (Ctrl+Alt+Shift+D, again to stop), as on the Mac: what you say shows in the island as you
/// say it, goes on the clipboard, and is typed where you were, unless that's turned off. Windows' own speech
/// recognition hears it, so "Online speech recognition" has to be on in Windows' privacy settings.
/// </summary>
sealed class Dictation
{
    public static Dictation Shared { get; } = new();
    public const string ActivityId = "isola.dictation";
    const string Keys = "Ctrl+Alt+Shift+D";
    static readonly System.Windows.Media.Color Pink = Ui.Rgb(255, 55, 95);

    SpeechRecognizer? recognizer;
    /// <summary>What was heard and settled, and what is being heard now (it may still change).</summary>
    string settled = "", hearing = "";
    DateTime startedAt;
    readonly DispatcherTimer limit = new() { Interval = TimeSpan.FromSeconds(60) };
    bool starting, stopping;

    public bool Listening { get; private set; }

    Dictation()
    {
        // A minute at most, as on the Mac.
        limit.Tick += (_, _) => Toggle();
    }

    string Heard => (settled + " " + hearing).Trim();

    public void Toggle()
    {
        if (starting || stopping) return;
        if (Listening) _ = Stop(); else _ = Start();
    }

    async Task Start()
    {
        starting = true;
        try
        {
            var made = new SpeechRecognizer();
            made.ContinuousRecognitionSession.AutoStopSilenceTimeout = TimeSpan.FromSeconds(60);
            var compiled = await made.CompileConstraintsAsync();
            if (compiled.Status != SpeechRecognitionResultStatus.Success)
            {
                made.Dispose();
                Banner("Dictation isn't available", "Windows couldn't start speech recognition");
                return;
            }
            made.HypothesisGenerated += (_, e) => OnUi(() =>
            {
                hearing = e.Hypothesis.Text;
                Show();
            });
            made.ContinuousRecognitionSession.ResultGenerated += (_, e) => OnUi(() =>
            {
                if (e.Result.Confidence != SpeechRecognitionConfidence.Rejected && e.Result.Text.Length > 0)
                    settled = (settled + " " + e.Result.Text).Trim();
                hearing = "";
                Show();
            });
            made.ContinuousRecognitionSession.Completed += (_, _) => OnUi(Finish);
            recognizer = made;
            settled = hearing = "";
            startedAt = DateTime.UtcNow;
            await made.ContinuousRecognitionSession.StartAsync();
            Listening = true;
            limit.Start();
            Show();
        }
        catch (Exception e) when ((uint)e.HResult == 0x80045509)
        {
            // Speech recognition is off in Windows' privacy settings.
            Drop();
            Banner("Isola can't hear you yet", "Turn on online speech recognition in Windows' privacy settings",
                new BannerAction("Open Settings", Ui.Gear, () => OpenSettings("ms-settings:privacy-speech")));
        }
        catch (Exception e) when ((uint)e.HResult == 0x80070005)
        {
            Drop();
            Banner("Isola can't use the microphone", "Let desktop apps use it in Windows' privacy settings",
                new BannerAction("Open Settings", Ui.Gear, () => OpenSettings("ms-settings:privacy-microphone")));
        }
        catch (Exception e)
        {
            Drop();
            Banner("Couldn't start listening", e.Message);
        }
        finally
        {
            starting = false;
        }
    }

    void Show()
    {
        if (!Listening) return;
        var heard = Heard;
        var activity = new LiveActivity(ActivityId, "", Pink, heard.Length == 0 ? "Listening…" : "Dictating")
        {
            Subtitle = $"{Keys} again to stop",
            Since = startedAt,
            Mic = heard.Length == 0 ? MicUse.Listening : MicUse.Talking,
            Priority = 4,
            Lines = heard.Length == 0 ? Array.Empty<DialogueLine>() : new[] { new DialogueLine("You", heard) },
        };
        Activities.Set(activity, peek: true);
    }

    /// <summary>Stops listening; what was heard so far is used once the last of it is recognised.</summary>
    async Task Stop()
    {
        if (!Listening || recognizer is null) return;
        stopping = true;
        limit.Stop();
        try { await recognizer.ContinuousRecognitionSession.StopAsync(); } catch { }
        stopping = false;
        Finish();
    }

    async void Finish()
    {
        if (!Listening) return;
        Listening = false;
        limit.Stop();
        Drop();
        Activities.End(ActivityId);
        var text = Heard;
        if (text.Length == 0) return;
        try { Clipboard.SetText(text); } catch { }
        if (!Settings.Current.DictatePastes)
        {
            Banner("Copied what you said", text, tint: Ui.Green, glyph: "");
            return;
        }
        // The keys that stopped it may still be held: Ctrl+V would turn into something else.
        for (var i = 0; i < 30 && (Native.IsDown(Native.VK_SHIFT) || Native.IsDown(Native.VK_MENU) || Native.IsDown(Native.VK_CONTROL)); i++)
            await Task.Delay(50);
        Native.Chord(Native.VK_CONTROL, 0x56 /* V */);
    }

    void Drop()
    {
        try { recognizer?.Dispose(); } catch { }
        recognizer = null;
    }

    static void OpenSettings(string page)
    {
        try { System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(page) { UseShellExecute = true }); } catch { }
    }

    static void OnUi(Action action) => Application.Current?.Dispatcher.BeginInvoke(action);

    static void Banner(string title, string subtitle, BannerAction? action = null, System.Windows.Media.Color? tint = null, string? glyph = null) =>
        Hub.Island.ShowToolBanner(new Banner(glyph ?? "", tint ?? Ui.Orange, title, subtitle, action), action is null ? 3.5 : 6);
}
