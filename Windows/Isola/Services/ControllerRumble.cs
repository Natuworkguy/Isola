using System;
using System.Linq;
using System.Windows.Threading;
using NAudio.Wave;
using NAudio.CoreAudioApi;
using Windows.Gaming.Input;
using Windows.System.Power;

namespace Isola;

public sealed record RumbleSong(string Title, string Artist, bool Enabled = true);

/// Local system-output onset detection; no microphone or audio files.
sealed class ControllerRumble
{
    public static ControllerRumble Shared { get; } = new();
    public string Status { get; private set; } = "Media rumble is off";
    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(250) };
    WasapiLoopbackCapture? capture;
    MMDevice? outputDevice;
    DateTime nextOutputCheck = DateTime.MinValue;
    bool allowed, failed;
    double bass, energy, average, previous;
    double leftEnergy, rightEnergy;
    int frames, windows;
    double elapsed, lastBeat = -10;
    DateTime lastPulse = DateTime.MinValue;
    DateTime testUntil = DateTime.MinValue, testStatusUntil = DateTime.MinValue;
    readonly SteamControllerRumble steam = new();
    public event Action? VibrationChanged;
    (string Id, string Title, string Artist)? vibratingTrack;
    public bool IsMuted(Isola.Services.NowPlayer p) => mutedTrack == (p.Id, p.Title, p.Artist);
    (string Id, string Title, string Artist)? mutedTrack;

    public void MuteCurrentSong()
    {
        if (Hub.Media.Primary is not { } media) return;
        var key = (media.Id, media.Title, media.Artist);
        if (mutedTrack == key)
        {
            mutedTrack = null;
            vibratingTrack = key;
            Tick();
            VibrationChanged?.Invoke();
            return;
        }
        mutedTrack = key;
        allowed = false;
        steam.StopMotors();
        foreach (var c in RawGameController.RawGameControllers)
            try { foreach (var motor in c.SimpleHapticsControllers) motor.StopFeedback(); }
            catch (Exception) { }
        ClearIndicator();
    }

    static bool IsMusicSource(string id) =>
        new[] { "Spotify", "ZuneMusic", "AppleMusic", "TIDAL", "Deezer", "YouTubeMusic", "youtube-music" }
            .Any(name => id.Contains(name, StringComparison.OrdinalIgnoreCase));

    public bool IsVibrating(Isola.Services.NowPlayer p) =>
        p.IsPlaying && vibratingTrack == (p.Id, p.Title, p.Artist);

    void ClearIndicator()
    {
        vibratingTrack = null;
        VibrationChanged?.Invoke();
    }

    public void Start()
    {
        steam.Start();
        timer.Tick += (_, _) => Tick();
        timer.Start();
    }

    bool Eligible(RawGameController c)
    {
        bool isSteam = c.HardwareVendorId == 0x28de ||
            c.DisplayName.Contains("Steam", StringComparison.OrdinalIgnoreCase);
        if (isSteam && steam.ConnectedCount > 0) return false;
        if (!isSteam || !Settings.Current.RumbleSkipDocked) return true;
        // Native APIs have no physical dock-contact bit. Unknown must stay silent.
        return c.TryGetBatteryReport().Status == BatteryStatus.Discharging;
    }

    public void Test()
    {
        if (DateTime.UtcNow < testUntil) return;
        int sent = Pulse(1, 180, isTest: true);
        if (sent > 0) testUntil = DateTime.UtcNow.AddMilliseconds(200);
        Status = sent > 0 ? "Rumble test sent to connected controller" : steam.Diagnostic;
        testStatusUntil = DateTime.UtcNow.AddSeconds(4);
    }

    public void Retry() { failed = false; Tick(); }

    int Pulse(double strength, int milliseconds, bool isTest = false, double? rightStrength = null)
    {
        if (!isTest && (DateTime.UtcNow - lastPulse).TotalMilliseconds < 200) return 0;
        if (Settings.Current.RumbleIntensity * Math.Max(strength, rightStrength ?? strength) <= 0) return 0;
        lastPulse = DateTime.UtcNow;
        int count = steam.Pulse(Math.Clamp(Settings.Current.RumbleIntensity, 0, 1) * strength,
            milliseconds, Settings.Current.RumbleSkipDocked,
            Math.Clamp(Settings.Current.RumbleIntensity, 0, 1) * (rightStrength ?? strength));
        foreach (var c in RawGameController.RawGameControllers)
        {
            try
            {
                if (!Eligible(c)) continue;
                foreach (var motor in c.SimpleHapticsControllers)
                {
                    if (motor.SupportedFeedback.Count == 0) continue;
                    motor.SendHapticFeedbackForDuration(motor.SupportedFeedback[0],
                        Math.Clamp(Settings.Current.RumbleIntensity, 0, 1) * Math.Max(strength, rightStrength ?? strength),
                        TimeSpan.FromMilliseconds(milliseconds));
                    count++;
                }
            }
            catch (Exception e) when (e is System.Runtime.InteropServices.COMException || e is NotSupportedException) { }
        }
        if (count > 0 && !isTest && Hub.Media.Primary is { } media)
        {
            vibratingTrack = (media.Id, media.Title, media.Artist);
            VibrationChanged?.Invoke(); // Keep visible between beats for this playing song.
        }
        return count;
    }

    void Tick()
    {
        var s = Settings.Current;
        var media = Hub.Media.Primary;
        var key = media is null ? ((string, string, string)?)null : (media.Id, media.Title, media.Artist);
        if (mutedTrack != key) mutedTrack = null;
        if (vibratingTrack != key) ClearIndicator();
        allowed = s.RumbleMedia && media?.IsPlaying == true && mutedTrack != key &&
            (s.RumbleAllMedia || media.IsMusic || IsMusicSource(media.Id) ||
             s.RumbleSongs.Any(x => x.Enabled && x.Title == media.Title && x.Artist == media.Artist));
        if (!allowed)
        {
            StopCapture();
            if (DateTime.UtcNow >= testUntil) steam.StopMotors();
            if (!s.RumbleMedia) failed = false;
            if (DateTime.UtcNow >= testStatusUntil)
                Status = s.RumbleMedia ? "Waiting for eligible media" : "Media rumble is off";
            return;
        }
        if (capture != null && DateTime.UtcNow >= nextOutputCheck)
        {
            nextOutputCheck = DateTime.UtcNow.AddSeconds(1);
            try
            {
                using var devices = new MMDeviceEnumerator();
                using var current = devices.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
                if (current.ID != outputDevice?.ID) { StopCapture(); failed = false; }
            }
            catch { StopCapture(); failed = true; Status = "Audio output unavailable; use Retry audio access"; }
        }
        if (capture != null || failed) return;
        try
        {
            bass = energy = average = previous = elapsed = leftEnergy = rightEnergy = 0;
            frames = windows = 0; lastBeat = -10;
            using var devices = new MMDeviceEnumerator();
            outputDevice = devices.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
            var next = new WasapiLoopbackCapture(outputDevice);
            nextOutputCheck = DateTime.UtcNow.AddSeconds(1);
            capture = next;
            next.DataAvailable += (_, e) =>
            {
                var format = next.WaveFormat;
                // WASAPI loopback uses IEEE float, including WAVEFORMATEXTENSIBLE.
                bool floats = format.Encoding == WaveFormatEncoding.IeeeFloat ||
                    (format is WaveFormatExtensible ext &&
                     ext.SubFormat == new Guid("00000003-0000-0010-8000-00aa00389b71"));
                if (!floats || format.BitsPerSample != 32) return;
                double? beat = null;
                double leftBeat = 0, rightBeat = 0;
                int step = format.Channels * 4;
                for (int i = 0; i + step <= e.BytesRecorded; i += step)
                {
                    double l = BitConverter.ToSingle(e.Buffer, i);
                    double r = format.Channels > 1 ? BitConverter.ToSingle(e.Buffer, i + 4) : l;
                    if (!double.IsFinite(l) || !double.IsFinite(r)) continue;
                    leftEnergy += l * l; rightEnergy += r * r;
                    double sample = 0;
                    for (int ch = 0; ch < format.Channels; ch++) sample += BitConverter.ToSingle(e.Buffer, i + ch * 4);
                    sample /= format.Channels;
                    if (!double.IsFinite(sample)) continue;
                    bass += (1 - Math.Exp(-2 * Math.PI * 180 / format.SampleRate)) * (sample - bass);
                    energy += bass * bass; frames++; elapsed += 1.0 / format.SampleRate;
                    if (frames < format.SampleRate * 0.02) continue;
                    double value = Math.Sqrt(energy / frames), threshold = Math.Max(0.006, average * 1.55);
                    windows++;
                    if (windows > 12 && value > threshold && value > previous * 1.12 && elapsed - lastBeat >= 0.24)
                    {
                        lastBeat = elapsed; beat = Math.Clamp(value / threshold / 3, 0.15, 1);
                        double peak = Math.Max(Math.Sqrt(leftEnergy), Math.Sqrt(rightEnergy));
                        leftBeat = peak > 0 ? beat.Value * Math.Sqrt(leftEnergy) / peak : 0;
                        rightBeat = peak > 0 ? beat.Value * Math.Sqrt(rightEnergy) / peak : 0;
                    }
                    average = average * 0.96 + value * 0.04; previous = value; frames = 0; energy = leftEnergy = rightEnergy = 0;
                }
                if (beat != null)
                    timer.Dispatcher.BeginInvoke(() => { if (capture == next && allowed) Pulse(leftBeat, 80, rightStrength: rightBeat); });
            };
            next.RecordingStopped += (_, e) => timer.Dispatcher.BeginInvoke(() =>
            {
                if (capture != next) return;
                failed = true; StopCapture();
                Status = "Audio capture stopped; use Retry audio access";
            });
            next.StartRecording();
            Status = "Listening for beats locally";
        }
        catch (Exception e)
        {
            failed = true; StopCapture(); Status = "Audio unavailable: " + e.Message;
        }
    }

    void StopCapture()
    {
        ClearIndicator();
        var old = capture; capture = null;
        var device = outputDevice; outputDevice = null;
        try { old?.StopRecording(); }
        finally { old?.Dispose(); device?.Dispose(); }
    }

    public void Stop() { allowed = false; timer.Stop(); StopCapture(); steam.Dispose(); }
}
