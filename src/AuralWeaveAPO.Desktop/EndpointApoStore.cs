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
    Limiter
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
        if (filters.Count > 5) throw new ArgumentException("At most five native APO stages.");
        var unique = new HashSet<ApoStageKind>();
        foreach (var slot in filters)
        {
            if (!Enum.IsDefined(slot.Kind) || !unique.Add(slot.Kind))
                throw new ArgumentException("APO currently supports one stage of each type.");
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
        var gain = filters.FirstOrDefault(x => x.Kind == ApoStageKind.Gain);
        var gate = filters.FirstOrDefault(x => x.Kind == ApoStageKind.NoiseGate);
        var eq = filters.FirstOrDefault(x => x.Kind == ApoStageKind.Equalizer);
        var compressor = filters.FirstOrDefault(x => x.Kind == ApoStageKind.Compressor);
        var limiter = filters.FirstOrDefault(x => x.Kind == ApoStageKind.Limiter);

        void Dword(string name, int value) => key.SetValue(name, value, RegistryValueKind.DWord);
        static int Quantize(double value) => (int)Math.Round(value, MidpointRounding.AwayFromZero);

        Dword("GainPercent", gain?.Enabled == true ? Quantize(gain.Gain * 100) : 100);
        Dword("GateEnabled", gate?.Enabled == true ? 1 : 0);
        Dword("GateThresholdDb", Quantize(-(gate?.GateThresholdDb ?? -55)));
        Dword("EqEnabled", eq?.Enabled == true ? 1 : 0);
        Dword("EqBands", eq?.EqBands ?? 3);
        for (var i = 0; i < 7; i++)
            Dword($"EqBand{i + 1}Offset", Quantize((eq?.EqDb[i] ?? 0) + 12));
        Dword("CompressorEnabled", compressor?.Enabled == true ? 1 : 0);
        Dword("CompressorThresholdDb", Quantize(-(compressor?.CompressorThresholdDb ?? -18)));
        Dword("CompressorRatioX10", Quantize((compressor?.CompressorRatio ?? 3) * 10));
        Dword("CompressorAttackMs", Quantize(compressor?.CompressorAttackMs ?? 10));
        Dword("CompressorReleaseMs", Quantize(compressor?.CompressorReleaseMs ?? 150));
        Dword("CompressorMakeupDb", Quantize(compressor?.CompressorMakeupDb ?? 0));
        Dword("LimiterEnabled", limiter?.Enabled == true ? 1 : 0);
        Dword("LimiterCeilingDb", Quantize(-(limiter?.LimiterCeilingDb ?? -1)));

        // Explicit order of up to five unique stages. Fill missing stages with
        // the remaining disabled/default stages; DSP uses five stages only.
        var allKinds = Enum.GetValues<ApoStageKind>();
        var order = filters.Select(x => x.Kind)
            .Concat(allKinds.Where(kind => filters.All(x => x.Kind != kind))).ToArray();
        for (var i = 0; i < order.Length; i++)
            Dword($"Stage{i}Kind", (int)order[i]);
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