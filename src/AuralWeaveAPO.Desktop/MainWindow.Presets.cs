using System.Collections.Immutable;
using System.IO;
using System.Windows;
using AuralWeave.Core;
using Microsoft.Win32;

namespace AuralWeaveAPO.Desktop;

public partial class MainWindow
{
    private void RefreshPresetsClicked(object sender, RoutedEventArgs e) => RefreshPresets();

    private void RefreshPresets(string? preferredName = null)
    {
        try
        {
            var name = preferredName ?? (PresetCombo.SelectedItem as FilterPresetItem)?.Name;
            var items = _presets.List();
            PresetCombo.ItemsSource = items;
            PresetCombo.SelectedItem = items.FirstOrDefault(x =>
                x.Name.Equals(name, StringComparison.OrdinalIgnoreCase)) ?? items.FirstOrDefault();
        }
        catch (Exception ex) { Status("Cannot refresh presets: " + ex.Message, true); }
    }

    private string GetPresetName()
    {
        var name = PresetName.Text.Trim();
        return name.Length == 0 ? "My Filters" : name;
    }

    private FilterPresetDocument Snapshot()
    {
        if (_editing is null) throw new InvalidOperationException("Select an endpoint first.");
        return _presets.Create(GetPresetName(), _editing.Filters.Select(ConvertToCore));
    }

    private static FilterStage ConvertToCore(ApoFilterSlot slot)
    {
        var kind = slot.Kind switch
        {
            ApoStageKind.Gain => FilterKind.Gain,
            ApoStageKind.NoiseGate => FilterKind.NoiseGate,
            ApoStageKind.Equalizer => slot.EqBands switch
            {
                5 => FilterKind.Equalizer5Band,
                7 => FilterKind.Equalizer7Band,
                _ => FilterKind.Equalizer
            },
            ApoStageKind.Compressor => FilterKind.Compressor,
            ApoStageKind.Limiter => FilterKind.Limiter,
            ApoStageKind.Rnnoise => FilterKind.RnnoiseStandard,
            _ => throw new ArgumentOutOfRangeException(nameof(slot))
        };
        var parameter = slot.Kind switch
        {
            ApoStageKind.Gain => (float)slot.Gain,
            ApoStageKind.NoiseGate => (float)slot.GateThresholdDb,
            ApoStageKind.Limiter => (float)slot.LimiterCeilingDb,
            _ => 0f
        };
        var gains = slot.Kind == ApoStageKind.Equalizer && slot.EqBands > 3
            ? ImmutableArray.CreateRange(slot.EqDb.Take(slot.EqBands).Select(x => (float)x))
            : (ImmutableArray<float>?)null;
        EqualizerSettings? equalizer = slot.Kind == ApoStageKind.Equalizer && slot.EqBands == 3
            ? new EqualizerSettings((float)slot.EqDb[0], (float)slot.EqDb[1], (float)slot.EqDb[2])
            : null;
        CompressorSettings? compressor = slot.Kind == ApoStageKind.Compressor
            ? new CompressorSettings(
                (float)slot.CompressorThresholdDb, (float)slot.CompressorRatio,
                (float)slot.CompressorAttackMs, (float)slot.CompressorReleaseMs,
                (float)slot.CompressorMakeupDb)
            : null;
        return new FilterStage(Guid.NewGuid(), kind, slot.Enabled, parameter,
            equalizer, compressor, gains);
    }

    private static List<ApoFilterSlot> ConvertFromCore(FilterPresetDocument document)
    {
        var stages = FilterPresetStore.Restore(document);
        var result = new List<ApoFilterSlot>();
        foreach (var stage in stages)
        {
            var kind = stage.Kind switch
            {
                FilterKind.Gain => ApoStageKind.Gain,
                FilterKind.NoiseGate => ApoStageKind.NoiseGate,
                FilterKind.Equalizer or FilterKind.Equalizer5Band or FilterKind.Equalizer7Band =>
                    ApoStageKind.Equalizer,
                FilterKind.Compressor => ApoStageKind.Compressor,
                FilterKind.Limiter => ApoStageKind.Limiter,
                FilterKind.RnnoiseStandard => ApoStageKind.Rnnoise,
                _ => throw new InvalidOperationException(
                    $"{stage.Kind} is not yet supported by the native APO runtime. " +
                    "Import only Gain, RNNoise, Noise Gate, EQ, Compressor and Limiter.")
            };
            var slot = new ApoFilterSlot
            {
                Kind = kind, Enabled = stage.Enabled,
                Gain = kind == ApoStageKind.Gain ? stage.Parameter : 1,
                GateThresholdDb = kind == ApoStageKind.NoiseGate ? stage.Parameter : -55,
                LimiterCeilingDb = kind == ApoStageKind.Limiter ? stage.Parameter : -1,
                EqBands = stage.Kind switch
                {
                    FilterKind.Equalizer5Band => 5,
                    FilterKind.Equalizer7Band => 7,
                    _ => 3
                }
            };
            if (kind == ApoStageKind.Equalizer)
            {
                if (slot.EqBands == 3)
                {
                    var eq = stage.Equalizer ?? EqualizerSettings.Flat;
                    slot.EqDb = [(double)eq.LowDb, eq.MidDb, eq.HighDb, 0, 0, 0, 0];
                }
                else
                {
                    var bands = stage.BandGainsDb;
                    if (bands is not null)
                    {
                        for (var i = 0; i < bands.Value.Length; i++)
                            slot.EqDb[i] = bands.Value[i];
                    }
                }
            }
            if (kind == ApoStageKind.Compressor)
            {
                var c = stage.Compressor ?? CompressorSettings.Default;
                slot.CompressorThresholdDb = c.ThresholdDb;
                slot.CompressorRatio = c.Ratio;
                slot.CompressorAttackMs = c.AttackMs;
                slot.CompressorReleaseMs = c.ReleaseMs;
                slot.CompressorMakeupDb = c.MakeupDb;
            }
            result.Add(slot);
        }
        EndpointApoStore.ValidateFilters(result);
        return result;
    }

    private void SavePresetClicked(object sender, RoutedEventArgs e)
    {
        try
        {
            var preset = Snapshot();
            var path = Path.Combine(_presets.Folder, preset.Name + FilterPresetStore.Extension);
            var overwrite = File.Exists(path);
            if (overwrite && MessageBox.Show(this,
                    $"Replace existing preset '{preset.Name}'?",
                    "Save APO Filters", MessageBoxButton.YesNo, MessageBoxImage.Question)
                != MessageBoxResult.Yes) return;
            _presets.Save(preset, overwrite);
            RefreshPresets(preset.Name);
            Status($"Saved Filter preset '{preset.Name}' (no endpoint ID included).");
        }
        catch (Exception ex) { Status("Cannot save preset: " + ex.Message, true); }
    }

    private void ApplyPreset(FilterPresetDocument document)
    {
        if (_editing is null) throw new InvalidOperationException("No endpoint selected.");
        var restored = ConvertFromCore(document);
        _editing.Filters = restored;
        _collapsed.Clear();
        _dirty = true;
        PresetName.Text = document.Name;
        RefreshFilterRows();
        Status($"Loaded Filter preset '{document.Name}' for {_editing.DisplayName} only.");
    }

    private void LoadPresetClicked(object sender, RoutedEventArgs e)
    {
        if (PresetCombo.SelectedItem is not FilterPresetItem selected) return;
        try { ApplyPreset(FilterPresetStore.ReadFile(selected.FilePath)); }
        catch (Exception ex) { Status("Cannot load preset: " + ex.Message, true); }
    }

    private void ImportPresetClicked(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFileDialog
        {
            Title = "Import AuralWeave Filter Preset",
            Filter = "AuralWeave Filter Preset (*.awfilter)|*.awfilter",
            Multiselect = false, CheckFileExists = true
        };
        if (dialog.ShowDialog(this) != true) return;
        try
        {
            var preset = FilterPresetStore.ReadFile(dialog.FileName);
            var path = Path.Combine(_presets.Folder, preset.Name + FilterPresetStore.Extension);
            var overwrite = File.Exists(path);
            if (overwrite && MessageBox.Show(this,
                    $"Replace preset '{preset.Name}'?",
                    "Import Filter Preset", MessageBoxButton.YesNo,
                    MessageBoxImage.Question) != MessageBoxResult.Yes) return;
            // Validate compatibility BEFORE changing the current editor.
            ConvertFromCore(preset);
            _presets.Save(preset, overwrite);
            ApplyPreset(preset);
            RefreshPresets(preset.Name);
        }
        catch (Exception ex) { Status("Cannot import preset: " + ex.Message, true); }
    }

    private void ExportPresetClicked(object sender, RoutedEventArgs e)
    {
        try
        {
            var preset = Snapshot();
            var dialog = new SaveFileDialog
            {
                Title = "Export AuralWeave APO Filters",
                Filter = "AuralWeave Filter Preset (*.awfilter)|*.awfilter",
                DefaultExt = FilterPresetStore.Extension,
                AddExtension = true, FileName = preset.Name + FilterPresetStore.Extension
            };
            if (dialog.ShowDialog(this) != true) return;
            FilterPresetStore.WriteFile(dialog.FileName, preset, overwrite: true);
            Status($"Exported Filter preset '{preset.Name}'.");
        }
        catch (Exception ex) { Status("Cannot export preset: " + ex.Message, true); }
    }
}