using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using HidSharp;

namespace Isola;

/// <summary>
/// Shared vendor HID access for Triton controllers and Proteus/Nereid puck slots.
/// SDL's Triton protocol: output 0x80, 10 bytes, LE speeds; 35 ms resends.
/// Never changes controller mappings or takes exclusive ownership.
/// </summary>
sealed class SteamControllerRumble : IDisposable
{
    sealed class Endpoint
    {
        public readonly HidStream Stream;
        public readonly object Gate = new();
        public DateTime LastInput = DateTime.MinValue, BatteryAt = DateTime.MinValue, Until;
        public byte? Charge;
        public ushort Speed, RightSpeed;
        public bool Protected = true;
        public volatile bool Failed;
        public Endpoint(HidStream stream) => Stream = stream;
        public bool Connected => !Failed && (DateTime.UtcNow - LastInput).TotalSeconds < 2;
        public bool Eligible(bool skipDocked) => Connected &&
            (!skipDocked || (Charge == 1 && (DateTime.UtcNow - BatteryAt).TotalSeconds < 15));
    }

    readonly object gate = new();
    readonly Dictionary<string, Endpoint> endpoints = new();
    CancellationTokenSource? cancellation;
    volatile string? lastError;

    Endpoint[] Snapshot() { lock (gate) return endpoints.Values.ToArray(); }
    public int ConnectedCount => Snapshot().Count(e => { lock (e.Gate) return e.Connected; });
    public int EligibleCount(bool skipDocked) => Snapshot().Count(e => { lock (e.Gate) return e.Eligible(skipDocked); });
    public string Diagnostic
    {
        get
        {
            var error = lastError;
            if (error != null) return error;
            if (ConnectedCount == 0) return "Steam puck found · waiting for a powered-on controller";
            return "Steam controller is charging, externally powered, or awaiting a fresh power report";
        }
    }

    public void Start()
    {
        if (cancellation != null) return;
        cancellation = new CancellationTokenSource();
        var token = cancellation.Token;
        _ = Task.Run(async () =>
        {
            var scanAt = DateTime.MinValue;
            try
            {
                while (!token.IsCancellationRequested)
                {
                    if (DateTime.UtcNow >= scanAt) { Scan(token); scanAt = DateTime.UtcNow.AddSeconds(2); }
                    foreach (var e in Snapshot())
                    {
                        lock (e.Gate)
                        {
                            if (e.Speed == 0 && e.RightSpeed == 0) continue;
                            if (DateTime.UtcNow >= e.Until || !e.Eligible(e.Protected)) Stop(e);
                            else if (!Send(e, e.Speed)) Stop(e);
                        }
                    }
                    await Task.Delay(35, token).ConfigureAwait(false);
                }
            }
            catch (OperationCanceledException) { }
            finally
            {
                foreach (var e in Snapshot()) { lock (e.Gate) { Stop(e); e.Failed = true; e.Stream.Dispose(); } }
                lock (gate) endpoints.Clear();
            }
        }, token);
    }

    void Scan(CancellationToken token)
    {
        try
        {
            var devices = DeviceList.Local.GetHidDevices(0x28de)
                .Where(d => d.ProductID is 0x1302 or 0x1303 or 0x1304 or 0x1305).ToArray();
            var paths = devices.Select(d => d.DevicePath).ToHashSet();
            Endpoint[] removed;
            lock (gate)
            {
                var gone = endpoints.Keys.Where(p => !paths.Contains(p) || endpoints[p].Failed).ToArray();
                removed = gone.Select(p => endpoints[p]).ToArray();
                foreach (var path in gone) endpoints.Remove(path);
            }
            // Never hold the inventory lock while taking an endpoint lock or doing I/O.
            foreach (var old in removed)
                lock (old.Gate) { Stop(old); old.Failed = true; old.Stream.Dispose(); }
            foreach (var d in devices)
            {
                if (token.IsCancellationRequested) break;
                lock (gate) if (endpoints.ContainsKey(d.DevicePath)) continue;
                try
                {
                    if (!d.GetReportDescriptor().OutputReports.Any(r => r.ReportID == 0x80 && r.Length == 10)) continue;
                    if (!d.TryOpen(out HidStream stream)) continue;
                    stream.ReadTimeout = 250;
                    stream.WriteTimeout = 100;
                    var e = new Endpoint(stream);
                    lock (gate) endpoints[d.DevicePath] = e;
                    _ = Task.Run(() => Read(e, d.GetMaxInputReportLength(), token), token);
                }
                catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException || ex is NotSupportedException)
                { lastError = "Steam HID unavailable: " + ex.Message; }
            }
        }
        catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException || ex is NotSupportedException)
        { lastError = "Steam HID scan failed: " + ex.Message; }
    }

    void Read(Endpoint e, int size, CancellationToken token)
    {
        var bytes = new byte[Math.Max(64, size)];
        while (!token.IsCancellationRequested)
        {
            try
            {
                int count = e.Stream.Read(bytes);
                if (count < 2) continue;
                lock (e.Gate)
                {
                    if (e.Failed) return;
                    switch (bytes[0])
                    {
                        case 0x42 or 0x45 or 0x47 when count >= 16: e.LastInput = DateTime.UtcNow; break;
                        case 0x43 when count >= 15:
                            e.Charge = bytes[1]; e.BatteryAt = DateTime.UtcNow;
                            if (e.Protected && e.Charge != 1) Stop(e);
                            break;
                        case 0x79 or 0x46 when bytes[1] == 1:
                            Stop(e); e.LastInput = e.BatteryAt = DateTime.MinValue; e.Charge = null;
                            break;
                    }
                }
            }
            catch (TimeoutException) { }
            catch (Exception ex) when (ex is IOException || ex is ObjectDisposedException)
            { lock (e.Gate) { e.Failed = true; e.Speed = 0; } return; }
        }
    }

    public int Pulse(double intensity, int milliseconds, bool skipDocked, double? rightIntensity = null)
    {
        double right = rightIntensity ?? intensity;
        if (!double.IsFinite(intensity) || !double.IsFinite(right) || Math.Max(intensity, right) <= 0) return 0;
        int sent = 0;
        foreach (var e in Snapshot())
        {
            lock (e.Gate)
            {
                if (!e.Eligible(skipDocked)) continue;
                e.Protected = skipDocked;
                e.Speed = (ushort)(Math.Clamp(intensity, 0, 1) * ushort.MaxValue);
                e.RightSpeed = (ushort)(Math.Clamp(right, 0, 1) * ushort.MaxValue);
                e.Until = DateTime.UtcNow.AddMilliseconds(Math.Clamp(milliseconds, 0, 300));
                if (Send(e, e.Speed)) sent++; else e.Speed = e.RightSpeed = 0;
            }
        }
        return sent;
    }

    internal static byte[] Packet(ushort speed, ushort? rightSpeed = null) => new byte[]
        { 0x80, 0, 0, 0, (byte)speed, (byte)(speed >> 8), 0, (byte)(rightSpeed ?? speed), (byte)((rightSpeed ?? speed) >> 8), 0 };

    bool Send(Endpoint e, ushort speed)
    {
        try { e.Stream.Write(Packet(speed, e.RightSpeed)); lastError = null; return true; }
        catch (Exception ex) when (ex is IOException || ex is TimeoutException || ex is ObjectDisposedException)
        {
            // Hardware watchdog stops a lost output stream without relying on our zero packet.
            e.Failed = true;
            lastError = "Steam rumble write failed: " + ex.Message;
            return false;
        }
    }

    void Stop(Endpoint e) { if (e.Speed == 0 && e.RightSpeed == 0) return; e.Speed = e.RightSpeed = 0; Send(e, 0); }
    public void StopMotors() { foreach (var e in Snapshot()) lock (e.Gate) Stop(e); }
    public void Dispose() { StopMotors(); cancellation?.Cancel(); }
}
