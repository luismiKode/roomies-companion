// SPDX-License-Identifier: GPL-3.0-or-later
// Writes to the Kode over the connection the Claude app already has open. It doesn't search, pair or read anything they say to each other.
using System.Diagnostics;
using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.GenericAttributeProfile;
using Windows.Devices.Enumeration;
using Windows.Storage.Streams;

namespace Roomies;

internal sealed class Radio : IDisposable
{
    private static readonly Guid Service = new("6E400001-B5A3-F393-E0A9-E50E24DCCA9E"), Rx = new("6E400002-B5A3-F393-E0A9-E50E24DCCA9E");
    private BluetoothLEDevice? kode; private GattDeviceService? service; private GattCharacteristic? rx; private GattSession? session;
    private readonly Dictionary<int, string> titles = [], infos = [];      // what the Kode already knows of each character
    private byte[] breakdown = [], last = []; private long tLast;
    public string State { get; private set; } = "Starting";

    public async Task Tell(List<(int C, Chat Chat)> all, List<(string, string)> talks, int tokens, Usage? plan, Dictionary<string, int> models)
    {
        try
        {
            if (!ClaudeOpen()) { Drop(); State = "Open the Claude app"; return; }      // so that it's never this program that keeps the Kode
            if (rx == null && !await Find()) return;
            if (kode!.ConnectionStatus != BluetoothConnectionStatus.Connected) { Drop(); State = "Waiting for your Kode"; return; }
            var room = Math.Max(20, session!.MaxPduSize - 3); var q = Messages.Fit(all);
            foreach (var (c, chat) in q) if (titles.GetValueOrDefault(c) != chat.Title) { if (!await Write(Messages.Text(c, "w", chat.Title, 60, room))) return; titles[c] = chat.Title; }
            foreach (var (c, chat) in q) if (infos.GetValueOrDefault(c) != chat.Info) { if (!await Write(Messages.Text(c, "i", chat.Info, 130, room))) return; infos[c] = chat.Info; }
            var b = Messages.Breakdown(plan, models);
            if (!b.AsSpan().SequenceEqual(breakdown)) { if (!await Write(b)) return; breakdown = b; }
            var m = Messages.Who(q, talks, tokens);
            if (!m.AsSpan().SequenceEqual(last) || Environment.TickCount64 - tLast >= 5000) { if (!await Write(m)) return; last = m; tLast = Environment.TickCount64; }
            State = "Connected to your Kode";
        }
        catch (Exception x) { Drop(); State = "Trying again: " + x.Message; }      // Windows answers with all kinds of errors when the radio is off or the Kode leaves
    }

    private async Task<bool> Find()
    {
        var a = await BluetoothAdapter.GetDefaultAsync();
        if (a == null) { State = "This PC has no Bluetooth"; return false; }
        if (await a.GetRadioAsync() is { State: not Windows.Devices.Radios.RadioState.On }) { State = "Bluetooth is off"; return false; }
        State = "Waiting for your Kode";
        foreach (var d in await DeviceInformation.FindAllAsync(BluetoothLEDevice.GetDeviceSelectorFromConnectionStatus(BluetoothConnectionStatus.Connected)))
        {
            if (!d.Name.StartsWith("Claude Kode", StringComparison.Ordinal)) continue;
            kode = await BluetoothLEDevice.FromIdAsync(d.Id);
            if (kode == null) continue;
            var s = await kode.GetGattServicesForUuidAsync(Service);
            service = s.Services.FirstOrDefault();
            if (service == null || await service.OpenAsync(GattSharingMode.SharedReadAndWrite) is not (GattOpenStatus.Success or GattOpenStatus.AlreadyOpened)) { State = "Claude isn't sharing the Kode"; Drop(); continue; }
            rx = (await service.GetCharacteristicsForUuidAsync(Rx)).Characteristics.FirstOrDefault();
            session = service.Session;
            if (rx != null) return true;
            Drop();
        }
        return false;
    }

    private async Task<bool> Write(byte[] d)
    {
        using var w = new DataWriter(); w.WriteBytes(d);
        var r = await rx!.WriteValueWithResultAsync(w.DetachBuffer(), GattWriteOption.WriteWithResponse);
        if (r.Status == GattCommunicationStatus.Success) return true;
        Drop(); State = $"Trying again: {r.Status}"; return false;      // not encrypted yet, or it's leaving
    }

    /// <summary>The desktop app, not the `claude` of a terminal.</summary>
    private static bool ClaudeOpen()
    {
        var yes = false;
        foreach (var p in Process.GetProcessesByName("claude"))
            using (p)
            {
                if (yes) continue;
                try { yes = p.MainModule?.FileName is { } f && (f.Contains(@"\AnthropicClaude\", StringComparison.OrdinalIgnoreCase) || f.Contains(@"\WindowsApps\Claude", StringComparison.OrdinalIgnoreCase)); }
                catch (Exception x) when (x is System.ComponentModel.Win32Exception or InvalidOperationException) { }
            }
        return yes;
    }

    private void Drop()
    {
        rx = null; session = null; service?.Dispose(); service = null; kode?.Dispose(); kode = null;
        titles.Clear(); infos.Clear(); breakdown = []; last = [];
    }
    public void Dispose() => Drop();
}
