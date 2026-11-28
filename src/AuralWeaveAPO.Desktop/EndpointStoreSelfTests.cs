using Microsoft.Win32;

namespace AuralWeaveAPO.Desktop;

internal static class EndpointStoreSelfTests
{
    public static string Run()
    {
        var catalog = EndpointCatalog.Enumerate();
        Require(catalog.Count > 0, "No Windows MMDevice endpoints enumerated.");

        var guidA = Guid.NewGuid().ToString("B").ToUpperInvariant();
        var guidB = Guid.NewGuid().ToString("B").ToUpperInvariant();
        var a = new ApoEndpointEntry
        {
            DeviceId = @"SWD\MMDEVAPI\{0.0.1.00000000}." + guidA,
            DisplayName = "AuralWeaveAPO Synthetic Test A", Direction = "Capture",
            Enabled = true,
            Filters =
            [
                new ApoFilterSlot { Kind = ApoStageKind.Compressor,
                    CompressorThresholdDb = -24, CompressorRatio = 4.5 },
                new ApoFilterSlot { Kind = ApoStageKind.Gain, Gain = 1.75 }
            ]
        };
        var b = new ApoEndpointEntry
        {
            DeviceId = @"SWD\MMDEVAPI\{0.0.0.00000000}." + guidB,
            DisplayName = "AuralWeaveAPO Synthetic Test B", Direction = "Render",
            Enabled = false,
            Filters =
            [
                new ApoFilterSlot { Kind = ApoStageKind.Equalizer,
                    EqBands = 5, EqDb = [3, -2, 0, 1, 4, 0, 0] },
                new ApoFilterSlot { Kind = ApoStageKind.Limiter, LimiterCeilingDb = -8 }
            ]
        };
        var registryRoot = @"SOFTWARE\AuralWeaveAPO\Endpoints";
        try
        {
            EndpointApoStore.Save(a);
            EndpointApoStore.Save(b);
            var loaded = EndpointApoStore.Load();
            var ra = loaded.Single(x => x.DeviceId == a.DeviceId);
            var rb = loaded.Single(x => x.DeviceId == b.DeviceId);
            Require(ra.Enabled && !rb.Enabled, "Enable preferences were mixed.");
            Require(ra.Filters.Count == 2 &&
                ra.Filters[0].Kind == ApoStageKind.Compressor &&
                ra.Filters[1].Kind == ApoStageKind.Gain &&
                Math.Abs(ra.Filters[1].Gain - 1.75) < 0.00001,
                "Capture stages/order did not round-trip.");
            Require(rb.Filters.Count == 2 &&
                rb.Filters[0].Kind == ApoStageKind.Equalizer &&
                rb.Filters[0].EqBands == 5 &&
                rb.Filters[0].EqDb[1] == -2 &&
                rb.Filters[1].LimiterCeilingDb == -8,
                "Render stages leaked or failed to round-trip.");

            using (var keyA = Registry.LocalMachine.OpenSubKey(registryRoot + @"\" + guidA))
            using (var keyB = Registry.LocalMachine.OpenSubKey(registryRoot + @"\" + guidB))
            {
                Require(keyA is not null && keyB is not null, "Registry keys missing.");
                Require((int)keyA!.GetValue("Stage0Kind", -1)! == 3 &&
                        (int)keyA!.GetValue("Stage1Kind", -1)! == 0 &&
                        (int)keyB!.GetValue("Stage0Kind", -1)! == 2,
                        "Native DSP order differs between endpoints.");
                Require((int)keyA!.GetValue("GainPercent", -1)! == 175 &&
                        (int)keyB!.GetValue("LimiterCeilingDb", -1)! == 8,
                        "Native DSP parameters were not saved per endpoint.");
            }

            // Exercise the actual WPF Edit -> Back -> Edit another endpoint
            // navigation, not only the registry model.
            var window = new MainWindow();
            try { window.NavigationSelfTest(ra, rb); }
            finally { window.Close(); }

            ra.Filters[1].Gain = 0.6;
            EndpointApoStore.Save(ra);
            loaded = EndpointApoStore.Load();
            rb = loaded.Single(x => x.DeviceId == b.DeviceId);
            Require(rb.Filters[0].EqBands == 5 && rb.Filters[1].LimiterCeilingDb == -8,
                "Editing Capture altered Render settings.");
            EndpointApoStore.Remove(ra);
            loaded = EndpointApoStore.Load();
            Require(loaded.All(x => x.DeviceId != a.DeviceId) &&
                    loaded.Any(x => x.DeviceId == b.DeviceId),
                    "Removing one endpoint changed another.");
            return "PASS: Windows endpoints enumerated: " + catalog.Count +
                   "\nPASS: Separate Capture/Render settings, Enable, filter stages and parameters." +
                   "\nPASS: Native stage order and numeric values independently stored." +
                   "\nPASS: WPF Edit -> Back -> Edit another endpoint saves separate Filters.\nPASS: Add/Remove persist per endpoint without cross-device changes." +
                   "\nNOTE: Synthetic registry identities only; original Windows audio device FxProperties untouched.";
        }
        finally
        {
            try { EndpointApoStore.Remove(a); } catch { }
            try { EndpointApoStore.Remove(b); } catch { }
        }
    }

    private static void Require(bool result, string message)
    {
        if (!result) throw new InvalidOperationException(message);
    }
}