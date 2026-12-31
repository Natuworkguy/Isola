using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;
using Windows.Security.Credentials;

namespace Isola.Services;

/// <summary>
/// Isola as one of Flash's paired devices, for the music Flash plays itself: on this PC with no window, on Flash Bot,
/// or on speakers. Flash hands Isola a six-digit code in an isola://pair link, traded once for a key kept in
/// Windows' credential locker. Isola then asks what plays, follows Flash's event stream for every change, and shows it in the island like
/// any other player. Play and pause, seek, previous and next go back to Flash.
///
/// The protocol is Flash's own (docs/NOW_PLAYING.md in Flash): music-now once, now-playing events after, and
/// music-player to drive it, each request with the key in X-Flash-Device. It also carries songs other apps on the
/// computer play (out "app"): Windows reports those itself, under their own names, so they are left out here.
/// </summary>
public sealed class FlashConnection
{
    public static readonly FlashConnection Shared = new();
    /// <summary>Flash on this PC, where it listens unless told another port.</summary>
    public const string DefaultAddress = "http://127.0.0.1:7433";
    const string PlayerId = "link:flash";
    /// <summary>What Isola says it is to Flash: a paired device, named Isola on Flash's Devices page.</summary>
    const string Agent = "FlashDevice/1.0 Isola";
    const string Resource = "Isola: Flash";
    const string User = "device key";

    public enum State { Unpaired, Off, Connecting, Connected, Unreachable, SignedOut }

    public State Status { get; private set; } = State.Unpaired;
    /// <summary>Why Flash can't be reached, while it can't.</summary>
    public string Why { get; private set; } = "";
    public bool Pairing { get; private set; }
    public string PairError { get; private set; } = "";
    public bool IsPaired => key is not null;
    /// <summary>Raised on the UI thread when the status or pairing changes.</summary>
    public event Action? Changed;

    static readonly HttpClient streaming = new() { Timeout = Timeout.InfiniteTimeSpan };
    static readonly HttpClient requests = new() { Timeout = TimeSpan.FromSeconds(15) };
    readonly Dispatcher dispatcher = Application.Current.Dispatcher;
    string? key;
    CancellationTokenSource? stream;
    /// <summary>Counts connections, so an old one that ends late changes nothing.</summary>
    int generation;
    double wait = 2;
    DispatcherTimer? retry;
    JsonElement now;
    (string Address, ImageSource? Image) art = ("", null);
    NowPlayer? player;

    public string Address =>
        string.IsNullOrWhiteSpace(Settings.Current.FlashAddress) ? DefaultAddress : Settings.Current.FlashAddress;

    /// <summary>At startup: follows Flash if paired, and again after the PC wakes.</summary>
    public void Start()
    {
        key = ReadKey();
        SystemEvents.PowerModeChanged += (_, e) =>
        {
            if (e.Mode != PowerModes.Resume) return;
            dispatcher.BeginInvoke(() =>
            {
                if (Status == State.SignedOut) return;
                wait = 2;
                Refresh();
            });
        };
        Refresh();
    }

    /// <summary>Connects or lets go, as the setting and the key say.</summary>
    public void Refresh()
    {
        retry?.Stop();
        retry = null;
        stream?.Cancel();
        stream = null;
        generation++;
        if (key is null)
        {
            if (Status != State.SignedOut) Set(State.Unpaired);
            Clear();
            return;
        }
        if (!Settings.Current.FlashMedia)
        {
            Set(State.Off);
            Clear();
            return;
        }
        _ = Follow(generation);
    }

    // MARK: Pairing

    /// <summary>An isola://pair?address=…&amp;code=… link, opened by Flash on this PC: Isola pairs itself, no typing.
    /// Only an address on this PC is taken, so a web page can't point Isola at a Flash somewhere else.</summary>
    public static bool HandlePairLink(string url)
    {
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri) || !uri.Host.Equals("pair", StringComparison.OrdinalIgnoreCase))
            return false;
        var query = Notify.Query(uri);
        var address = Normalized(query.GetValueOrDefault("address") ?? "");
        if (address is null || !Uri.TryCreate(address, UriKind.Absolute, out var at) || !at.IsLoopback) return true;
        Shared.Pair(query.GetValueOrDefault("code") ?? "", address);
        return true;
    }

    /// <summary>Trades CODE, which Flash handed over in its pair link, for a key, at ADDRESS.</summary>
    public async void Pair(string code, string typed)
    {
        var digits = new string(code.Where(char.IsDigit).ToArray());
        var address = Normalized(typed);
        PairError = digits.Length != 6 ? "That pairing link had no code in it."
            : address is null ? $"That isn't an address, like {DefaultAddress}." : "";
        if (PairError.Length > 0 || address is null)
        {
            Changed?.Invoke();
            return;
        }
        Pairing = true;
        Changed?.Invoke();
        try
        {
            var name = $"Isola on {Environment.MachineName}";
            using var request = new HttpRequestMessage(HttpMethod.Post, address + "/api/pair")
            {
                Content = new StringContent(JsonSerializer.Serialize(new Dictionary<string, string>
                {
                    ["code"] = digits, ["name"] = name.Length > 40 ? name[..40] : name,
                    // Software, not a device: listed with the apps where it pairs.
                    ["kind"] = "app",
                }), Encoding.UTF8, "application/json"),
            };
            request.Headers.TryAddWithoutValidation("User-Agent", Agent);
            using var response = await requests.SendAsync(request);
            var json = Parse(await response.Content.ReadAsStringAsync());
            if (response.StatusCode == HttpStatusCode.OK && Get(json, "key") is { Length: > 0 } given)
            {
                SaveKey(given);
                key = given;
                Settings.Current.FlashAddress = address == DefaultAddress ? "" : address;
                Settings.Save();
                Pairing = false;
                Status = State.Connecting;
                wait = 2;
                Refresh();
                Changed?.Invoke();
                return;
            }
            PairError = Get(json, "error") is { Length: > 0 } said ? said : "That didn't work. Restart Flash and it pairs Isola again.";
        }
        catch
        {
            PairError = $"Flash didn't answer at {address}. Is it running there?";
        }
        Pairing = false;
        Changed?.Invoke();
    }

    /// <summary>Forgets the key. Flash still lists Isola on its Devices page until it is removed there.</summary>
    public void Unpair()
    {
        DeleteKey();
        key = null;
        PairError = "";
        Set(State.Unpaired);
        Refresh();
    }

    /// <summary>"http://127.0.0.1:7433" from what was typed: a scheme added if missing, no path.</summary>
    public static string? Normalized(string typed)
    {
        var text = typed.Trim();
        if (text.Length == 0) text = DefaultAddress;
        if (!text.Contains("://")) text = "http://" + text;
        if (!Uri.TryCreate(text, UriKind.Absolute, out var uri)) return null;
        if (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps) return null;
        return uri.Host.Length == 0 ? null : uri.GetLeftPart(UriPartial.Authority);
    }

    // MARK: Following what plays

    async Task Follow(int gen)
    {
        var cancel = new CancellationTokenSource();
        stream = cancel;
        // Trying again after Flash went away still reads as unreachable, so Settings doesn't flicker.
        if (Status is not (State.Connected or State.Unreachable)) Set(State.Connecting);
        // Flash says something at least every 15 seconds; quiet for longer, the stream is gone.
        var heard = DateTime.UtcNow;
        var watchdog = new DispatcherTimer { Interval = TimeSpan.FromSeconds(10) };
        watchdog.Tick += (_, _) => { if ((DateTime.UtcNow - heard).TotalSeconds > 45) cancel.Cancel(); };
        watchdog.Start();
        var why = $"Flash isn't answering at {Address}.";
        try
        {
            using var request = new HttpRequestMessage(HttpMethod.Get, Address + "/api/events");
            Sign(request);
            request.Headers.TryAddWithoutValidation("Accept", "text/event-stream");
            using var response = await streaming.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, cancel.Token);
            if (gen != generation) return;
            if (response.StatusCode == HttpStatusCode.Forbidden)
            {
                // Taken off Flash's Devices page: the key is no good.
                SignedOut();
                return;
            }
            if (response.StatusCode != HttpStatusCode.OK)
            {
                why = (int)response.StatusCode == 421
                    ? $"Flash doesn't answer to {Address}. Pair again with its address."
                    : $"Flash answered {(int)response.StatusCode}.";
            }
            else
            {
                Set(State.Connected);
                wait = 2;
                // What plays now, in case it changed while Isola wasn't following.
                _ = ReadNow();
                using var body = await response.Content.ReadAsStreamAsync(cancel.Token);
                using var reader = new StreamReader(body, Encoding.UTF8);
                var data = new StringBuilder();
                var name = "";
                while (await reader.ReadLineAsync(cancel.Token) is { } line)
                {
                    heard = DateTime.UtcNow;
                    if (gen != generation) return;
                    if (line.Length == 0)
                    {
                        // One server-sent event: Flash's now-playing changes what shows; anything else is for others.
                        if ((name.Length == 0 || name == "message") && data.Length > 0) Handle(data.ToString());
                        data.Clear();
                        name = "";
                    }
                    else if (line.StartsWith("event:"))
                    {
                        name = line[6..].Trim();
                    }
                    else if (line.StartsWith("data:"))
                    {
                        if (data.Length > 0) data.Append('\n');
                        data.Append(line[5..].Trim());
                        // A stream that never ends an event is not Flash's.
                        if (data.Length > 2_000_000) break;
                    }
                }
            }
        }
        catch
        {
        }
        finally
        {
            watchdog.Stop();
        }
        if (gen == generation) Gone(why);
    }

    void Handle(string text)
    {
        if (Parse(text) is not { } json || Get(json, "type") != "now-playing") return;
        now = json.TryGetProperty("now", out var shown) && shown.ValueKind == JsonValueKind.Object ? shown.Clone() : default;
        Show();
    }

    async Task ReadNow()
    {
        var (json, _) = await Command(new Dictionary<string, object> { ["name"] = "music-now" });
        if (json is not { } answer) return;
        now = answer.TryGetProperty("now", out var shown) && shown.ValueKind == JsonValueKind.Object ? shown.Clone() : default;
        Show();
    }

    /// <summary>The stream ended: nothing shows from Flash until it is back. Looks again soon, then less often.</summary>
    void Gone(string why)
    {
        if (key is null || !Settings.Current.FlashMedia || Status == State.SignedOut) return;
        Why = why;
        Set(State.Unreachable);
        Clear();
        retry?.Stop();
        var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(wait) };
        timer.Tick += (_, _) =>
        {
            timer.Stop();
            if (retry != timer) return;
            retry = null;
            generation++;
            _ = Follow(generation);
        };
        retry = timer;
        timer.Start();
        wait = Math.Min(wait * 2, 30);
    }

    void SignedOut()
    {
        DeleteKey();
        key = null;
        stream?.Cancel();
        stream = null;
        Set(State.SignedOut);
        Clear();
    }

    void Set(State state)
    {
        Status = state;
        Changed?.Invoke();
    }

    void Clear()
    {
        now = default;
        Hub.Media?.SetLinked(PlayerId, null);
    }

    /// <summary>What Flash plays, in the island: nothing when nothing plays, or when another app plays it itself, which
    /// shows as that app's already.</summary>
    void Show()
    {
        var title = Text("title");
        if (Status != State.Connected || title.Length == 0 || Text("out") == "app")
        {
            Hub.Media?.SetLinked(PlayerId, null);
            return;
        }
        player ??= new NowPlayer(PlayerId, "Flash", null, Control);
        var duration = Flag("live") ? 0 : Math.Max(Number("duration"), 0);
        var at = Number("at");
        player.Title = title;
        player.Artist = Text("artist");
        player.IsMusic = true;
        player.IsPlaying = !Flag("paused");
        player.Duration = duration;
        player.Position = Math.Max(Number("position"), 0);
        player.PositionAt = at > 0 ? DateTime.UnixEpoch.AddSeconds(at) : DateTime.UtcNow;
        player.CanSeek = Flag("can_seek") && duration > 0;
        player.CanNext = Flag("has_next");
        player.CanPrevious = Flag("has_previous");
        // On this PC it is just Flash; anywhere else, where too ("Flash · Flash Bot").
        var place = Text("out") == "computer" ? "" : Text("where");
        // Another app's song, which Flash only sends on to a device, goes by that app's name ("Music · Kitchen").
        var name = Has("own") && !Flag("own") && Text("player") is { Length: > 0 } another ? another : "Flash";
        player.AppName = place.Length == 0 ? name : $"{name} · {place}";
        var image = Artwork();
        if (!ReferenceEquals(player.Artwork, image))
        {
            player.Artwork = image;
            player.Tint = Ui.VibrantColor(image);
        }
        Hub.Media?.SetLinked(PlayerId, player);
    }

    /// <summary>The cover, once it has been fetched: an https address only.</summary>
    ImageSource? Artwork()
    {
        var address = Text("art");
        if (!Uri.TryCreate(address, UriKind.Absolute, out var uri) || uri.Scheme != Uri.UriSchemeHttps)
        {
            art = ("", null);
            return null;
        }
        if (art.Address == address) return art.Image;
        art = (address, null);
        _ = Fetch(address, uri);
        return null;
    }

    async Task Fetch(string address, Uri uri)
    {
        try
        {
            var bytes = await requests.GetByteArrayAsync(uri);
            if (bytes.Length > 8_000_000 || art.Address != address) return;
            var image = new BitmapImage();
            image.BeginInit();
            image.CacheOption = BitmapCacheOption.OnLoad;
            image.StreamSource = new MemoryStream(bytes);
            image.EndInit();
            image.Freeze();
            art = (address, image);
            Show();
        }
        catch
        {
        }
    }

    // MARK: Driving it

    async void Control(string action, double value)
    {
        if (player is { } shown && action is "pause" or "resume")
        {
            // At once on screen; what Flash says next replaces it.
            shown.Position = shown.LivePosition;
            shown.PositionAt = DateTime.UtcNow;
            shown.IsPlaying = action == "resume";
            Hub.Media?.SetLinked(PlayerId, shown);
        }
        var body = new Dictionary<string, object> { ["name"] = "music-player", ["arg"] = action };
        if (action == "seek") body["value"] = value;
        var (json, failure) = await Command(body);
        if (json is { } answer)
            now = answer.TryGetProperty("now", out var said) && said.ValueKind == JsonValueKind.Object ? said.Clone() : default;
        else if (failure is not null)
            Hub.Island?.ShowBanner(new Banner("\uE7BA", Ui.Orange, "Flash", failure), 4);
        Show();
    }

    async Task<(JsonElement? Json, string? Failure)> Command(Dictionary<string, object> body)
    {
        if (key is null) return (null, null);
        try
        {
            using var request = new HttpRequestMessage(HttpMethod.Post, Address + "/api/command")
            {
                Content = new StringContent(JsonSerializer.Serialize(body), Encoding.UTF8, "application/json"),
            };
            Sign(request);
            using var response = await requests.SendAsync(request);
            var json = Parse(await response.Content.ReadAsStringAsync());
            if (response.StatusCode == HttpStatusCode.OK && json is not null) return (json, null);
            if (response.StatusCode == HttpStatusCode.Forbidden)
            {
                SignedOut();
                return (null, null);
            }
            return (null, Get(json, "error") is { Length: > 0 } said ? said : "Flash couldn't do that.");
        }
        catch
        {
            return (null, "Flash didn't answer.");
        }
    }

    void Sign(HttpRequestMessage request)
    {
        request.Headers.TryAddWithoutValidation("X-Flash-Device", key);
        request.Headers.TryAddWithoutValidation("User-Agent", Agent);
    }

    static JsonElement? Parse(string text)
    {
        try
        {
            using var doc = JsonDocument.Parse(text);
            return doc.RootElement.ValueKind == JsonValueKind.Object ? doc.RootElement.Clone() : null;
        }
        catch (JsonException)
        {
            return null;
        }
    }

    static string? Get(JsonElement? json, string name) =>
        json is { } j && j.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String ? value.GetString() : null;

    string Text(string name) => Get(now.ValueKind == JsonValueKind.Object ? now : null, name)?.Trim() ?? "";

    double Number(string name) =>
        now.ValueKind == JsonValueKind.Object && now.TryGetProperty(name, out var value)
        && value.ValueKind == JsonValueKind.Number && value.TryGetDouble(out var number) && double.IsFinite(number)
            ? number : 0;

    bool Has(string name) => now.ValueKind == JsonValueKind.Object && now.TryGetProperty(name, out _);

    bool Flag(string name) =>
        now.ValueKind == JsonValueKind.Object && now.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.True;

    // MARK: The key, in Windows' credential locker

    static string? ReadKey()
    {
        try
        {
            var credential = new PasswordVault().Retrieve(Resource, User);
            credential.RetrievePassword();
            return string.IsNullOrEmpty(credential.Password) ? null : credential.Password;
        }
        catch
        {
            return null;
        }
    }

    static void SaveKey(string value)
    {
        DeleteKey();
        try { new PasswordVault().Add(new PasswordCredential(Resource, User, value)); } catch { }
    }

    static void DeleteKey()
    {
        try
        {
            var vault = new PasswordVault();
            foreach (var credential in vault.FindAllByResource(Resource)) vault.Remove(credential);
        }
        catch
        {
        }
    }
}
