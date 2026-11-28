using System.Security;
using System.Text.Json;
using Microsoft.Win32;

namespace AuralWeaveAPO.Desktop;

internal enum ApoStageKind
{
    Gain,
    NoiseGate,
    Equalizer,
    Compressor,
    Limiter,
    Rnnoise
}

internal sealed class ApoFilterSlot
{
    public ApoStageKind Kind { get; set; }
    public bool Enabled { get; set; } = true;
    public double Gain { get; set; } = 1.0;
    public double GateThresholdDb { get; set; } = -55;
    public int EqBands { get; set; } = 3;
    public double[] EqDb { get; set; } = new double[7];
    public double CompressorThresholdDb { get; set; } = -18;
    public double CompressorRatio { get; set; } = 3;
    public double CompressorAttackMs { get; set; } = 10;
    public double CompressorReleaseMs { get; set; } = 150;
    public double CompressorMakeupDb { get; set; }
    public double LimiterCeilingDb { get; set; } = -1;
    public Guid SlotId { get; set; } = Guid.NewGuid();
    public string Label => Kind switch
    {
        ApoStageKind.NoiseGate => "Noise Gate",
        ApoStageKind.Equalizer => $"EQ ({EqBands} Band)",
        ApoStageKind.Rnnoise => "RNNoise Standard",
        _ => Kind.ToString()
    };
}

internal sealed class ApoEndpointEntry
{
    public string DeviceId { get; set; } = "";
    public string DisplayName { get; set; } = "";
    public string Direction { get; set; } = "";
    public bool Enabled { get; set; }
    public List<ApoFilterSlot> Filters { get; set; } = [];
}

/// <summary>
/// Independent per-device settings. Writes ONLY SOFTWARE\AuralWeaveAPO\Endpoints,
/// never OEM drivers, MMDevices\FxProperties, audio services or security policy.
/// Requires UAC admin elevation once at GUI launch.
/// </summary>
internal static class EndpointApoStore
{
    private const string Root = @"SOFTWARE\AuralWeaveAPO\Endpoints";
    private static readonly JsonSerializerOptions Json = new()
    {
        WriteIndented = false,
        PropertyNameCaseInsensitive = false
    };

    public static List<ApoEndpointEntry> Load()
    {
        var list = new List<ApoEndpointEntry>();
        using var root = Registry.LocalMachine.OpenSubKey(Root);
        if (root is null) return list;
        foreach (var subName in root.GetSubKeyNames())
        {
            if (!Guid.TryParse(subName, out _)) continue;
            using var sub = root.OpenSubKey(subName);
            if (sub is null) continue;
            var id = sub.GetValue("EndpointId") as string;
            if (id is null || !TryEndpointGuid(id, out var guid) ||
                !guid.Equals(subName, StringComparison.OrdinalIgnoreCase))
                continue;
            var model = new ApoEndpointEntry
            {
                DeviceId = id,
                DisplayName = sub.GetValue("DisplayName") as string ?? id,
                Direction = sub.GetValue("Direction") as string ??
                    (id.Contains("{0.0.1.00000000}", StringComparison.OrdinalIgnoreCase)
                        ? "Capture" : "Render"),
                Enabled = sub.GetValue("Enabled") is int value && value == 1
            };
            var serialized = sub.GetValue("FilterChainJson") as string;
            if (!string.IsNullOrWhiteSpace(serialized))
            {
                try
                {
                    var filters = JsonSerializer.Deserialize<List<ApoFilterSlot>>(serialized, Json) ?? [];
                    ValidateFilters(filters);
                    model.Filters = filters;
                }
                catch (Exception ex) when (ex is JsonException or ArgumentException)
                {
                    // Broken data must not load unknown plugins or alter the device.
                    model.Enabled = false;
                    model.Filters = [];
                }
            }
            list.Add(model);
        }
        return list.OrderBy(x => x.Direction).ThenBy(x => x.DisplayName,
            StringComparer.CurrentCultureIgnoreCase).ToList();
    }

    public static void Save(ApoEndpointEntry entry)
    {
        if (!TryEndpointGuid(entry.DeviceId, out var guid))
            throw new ArgumentException("Invalid Windows MMDevice endpoint ID.");
        if (entry.Direction is not ("Capture" or "Render"))
            throw new ArgumentException("Only capture/render endpoints are supported.");
        ValidateFilters(entry.Filters);
        var serialized = JsonSerializer.Serialize(entry.Filters, Json);
        using var root = Registry.LocalMachine.CreateSubKey(Root, true)
            ?? throw new SecurityException("Cannot create APO endpoints registry key.");
        using var existing = root.OpenSubKey(guid, true);
        if (existing is not null)
        {
            var owner = existing.GetValue("EndpointId") as string;
            if (!string.IsNullOrEmpty(owner) &&
                !owner.Equals(entry.DeviceId, StringComparison.OrdinalIgnoreCase))
                throw new SecurityException("Different endpoint owns the same settings key.");
        }
        using var key = root.CreateSubKey(guid, true)
            ?? throw new SecurityException("Cannot open APO endpoint settings.");
        // Keep OFF during all updates. Only set Enabled to its desired value
        // after filter settings have been successfully committed.
        key.SetValue("Enabled", 0, RegistryValueKind.DWord);
        key.SetValue("EndpointId", entry.DeviceId, RegistryValueKind.String);
        key.SetValue("DisplayName", entry.DisplayName, RegistryValueKind.String);
        key.SetValue("Direction", entry.Direction, RegistryValueKind.String);
        key.SetValue("FilterChainJson", serialized, RegistryValueKind.String);
        WriteNativeConfiguration(key, entry.Filters);
        key.SetValue("Enabled", entry.Enabled ? 1 : 0, RegistryValueKind.DWord);
        key.Flush();
    }

    public static void Remove(ApoEndpointEntry entry)
    {
        if (!TryEndpointGuid(entry.DeviceId, out var guid))
            throw new ArgumentException("Invalid endpoint GUID.");
        using var root = Registry.LocalMachine.OpenSubKey(Root, writable: true);
        if (root is null) return;
        using (var key = root.OpenSubKey(guid, writable: true))
        {
            if (key is null) return;
            var storedId = key.GetValue("EndpointId") as string;
            if (!string.Equals(storedId, entry.DeviceId, StringComparison.OrdinalIgnoreCase))
                throw new SecurityException("Refusing to remove a different endpoint's data.");
            key.SetValue("Enabled", 0, RegistryValueKind.DWord);
        }
        root.DeleteSubKeyTree(guid, throwOnMissingSubKey: false);
        root.Flush();
    }

    public static void ValidateFilters(IReadOnlyList<ApoFilterSlot> filters)
    {
        if (filters.Count > 64) throw new ArgumentException("At most 64 native APO stages.");
        foreach (var slot in filters)
        {
            if (!Enum.IsDefined(slot.Kind))
                throw new ArgumentException("Unsupported native APO filter type.");
            if (!double.IsFinite(slot.Gain) || slot.Gain is < 0 or > 4 ||
                !double.IsFinite(slot.GateThresholdDb) || slot.GateThresholdDb is < -80 or > 0 ||
                slot.EqBands is not (3 or 5 or 7) || slot.EqDb is null ||
                slot.EqDb.Length != 7 || slot.EqDb.Any(x => !double.IsFinite(x) || x is < -12 or > 12) ||
                !double.IsFinite(slot.CompressorThresholdDb) || slot.CompressorThresholdDb is < -60 or > 0 ||
                !double.IsFinite(slot.CompressorRatio) || slot.CompressorRatio is < 1 or > 20 ||
                !double.IsFinite(slot.CompressorAttackMs) || slot.CompressorAttackMs is < 1 or > 100 ||
                !double.IsFinite(slot.CompressorReleaseMs) || slot.CompressorReleaseMs is < 10 or > 1000 ||
                !double.IsFinite(slot.CompressorMakeupDb) || slot.CompressorMakeupDb is < 0 or > 24 ||
                !double.IsFinite(slot.LimiterCeilingDb) || slot.LimiterCeilingDb is < -24 or > 0)
                throw new ArgumentOutOfRangeException(nameof(filters), "APO stage parameter out of range.");
        }
    }

    private static void WriteNativeConfiguration(RegistryKey key, IReadOnlyList<ApoFilterSlot> filters)
    {
        // V2: native graph accepts up to 64 separately configured filter
        // instances, including repeat instances of the same kind. Reordering
        // filters in the UI now changes actual DSP processing order.
        void Dword(string name, int value) => key.SetValue(name, value, RegistryValueKind.DWord);
        static int Quantize(double value) => (int)Math.Round(value, MidpointRounding.AwayFromZero);

        // Write the schema version LAST. A newly initialized APO never reads
        // partially written stage settings while this operation is in progress.
        Dword("StageSchemaVersion", 0);
        for (var i = 0; i < filters.Count; i++)
        {
            var slot = filters[i];
            string Prefix(string suffix) => $"Stage{i}{suffix}";
            Dword(Prefix("Kind"), (int)slot.Kind);
            Dword(Prefix("Enabled"), slot.Enabled ? 1 : 0);
            Dword(Prefix("GainPercent"), Quantize(slot.Gain * 100));
            Dword(Prefix("GateThresholdDb"), Quantize(-slot.GateThresholdDb));
            Dword(Prefix("EqBands"), slot.EqBands);
            for (var band = 0; band < 7; band++)
                Dword(Prefix($"EqBand{band + 1}Offset"), Quantize(slot.EqDb[band] + 12));
            Dword(Prefix("CompressorThresholdDb"), Quantize(-slot.CompressorThresholdDb));
            Dword(Prefix("CompressorRatioX10"), Quantize(slot.CompressorRatio * 10));
            Dword(Prefix("CompressorAttackMs"), Quantize(slot.CompressorAttackMs));
            Dword(Prefix("CompressorReleaseMs"), Quantize(slot.CompressorReleaseMs));
            Dword(Prefix("CompressorMakeupDb"), Quantize(slot.CompressorMakeupDb));
            Dword(Prefix("LimiterCeilingDb"), Quantize(-slot.LimiterCeilingDb));
        }
        // Old slot keys past the new count are not processed, but clean them
        // up so they do not confuse manual endpoint diagnosis.
        foreach (var name in key.GetValueNames())
        {
            if (!name.StartsWith("Stage", StringComparison.OrdinalIgnoreCase) ||
                !char.IsAsciiDigit(name.Length > 5 ? name[5] : ' ')) continue;
            var end = 5;
            while (end < name.Length && char.IsAsciiDigit(name[end])) end++;
            if (int.TryParse(name.AsSpan(5, end - 5), out var index) &&
                index >= filters.Count && index < 64)
                key.DeleteValue(name, throwOnMissingValue: false);
        }
        Dword("StageCount", filters.Count);
        Dword("StageSchemaVersion", 2);
    }

    public static bool TryEndpointGuid(string deviceId, out string guid)
    {
        guid = "";
        if (string.IsNullOrWhiteSpace(deviceId) ||
            !deviceId.StartsWith(@"SWD\MMDEVAPI\{0.0.", StringComparison.OrdinalIgnoreCase))
            return false;
        var index = deviceId.LastIndexOf('{');
        if (index < 0 || !Guid.TryParse(deviceId[index..], out var id)) return false;
        guid = id.ToString("B").ToUpperInvariant();
        return true;
    }
}