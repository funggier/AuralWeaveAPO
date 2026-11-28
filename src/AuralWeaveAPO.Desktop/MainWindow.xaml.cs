using System.Collections.Immutable;
using System.ComponentModel;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shell;
using AuralWeave.Core;
using Microsoft.Win32;

namespace AuralWeaveAPO.Desktop;

public partial class MainWindow : Window
{
    private sealed record FilterOption(ApoStageKind Kind, string Label)
    {
        public override string ToString() => Label;
    }

    private static readonly FilterOption[] FilterOptions =
    [
        new(ApoStageKind.Gain, "Gain"),
        new(ApoStageKind.NoiseGate, "Noise Gate"),
        new(ApoStageKind.Equalizer, "Equalizer (3 / 5 / 7 Band)"),
        new(ApoStageKind.Compressor, "Compressor"),
        new(ApoStageKind.Limiter, "Limiter"),
        new(ApoStageKind.Rnnoise, "RNNoise Standard (10 ms)")
    ];

    private readonly FilterPresetStore _presets = new(
        Path.Combine(AppContext.BaseDirectory, "presets", "filters"));
    private readonly List<ApoEndpointEntry> _selected = [];
    private readonly HashSet<Guid> _collapsed = [];
    private readonly WindowWorkAreaMaximizer _workAreaMaximizer;
    private List<EndpointDevice> _available = [];
    private ApoEndpointEntry? _editing;
    private bool _loadingSkin = true;
    private bool _updatingFilters;
    private bool _dirty;
    private SystemTrayIcon? _systemTrayIcon;
    private bool _exitRequested;
    private bool _exitSaveFailed;

    public MainWindow()
    {
        InitializeComponent();
        _workAreaMaximizer = new WindowWorkAreaMaximizer(this);
        var skin = SkinManager.Load();
        SkinManager.Apply(skin, save: false);
        SkinCombo.SelectedIndex = skin == SkinManager.GraphiteSkin ? 1 : 0;
        _loadingSkin = false;
        StateChanged += (_, _) =>
        {
            MaximizeButton.Content = WindowState == WindowState.Maximized ? "❐" : "□";
            if (WindowState == WindowState.Minimized && _systemTrayIcon is not null)
                HideToTray();
        };
        ReloadAll();
        RefreshPresets();
    }

    internal bool TrayIconVisible => _systemTrayIcon?.Visible == true;

    internal void AttachTrayIcon()
    {
        _systemTrayIcon ??= new SystemTrayIcon(this);
    }

    internal void HideToTray()
    {
        if (_systemTrayIcon is not null)
            Hide();
    }

    internal void RestoreFromTray()
    {
        if (WindowState == WindowState.Minimized)
            WindowState = WindowState.Normal;
        Show();
        Activate();
    }

    internal void AllowWindowsSessionEnding() => _exitRequested = true;

    internal void RequestExitFromTray()
    {
        _exitRequested = true;
        _exitSaveFailed = false;
        Close();
        if (_exitSaveFailed)
        {
            _exitRequested = false;
            RestoreFromTray();
        }
    }

    private void TitleBarMouseLeftButtonDown(object sender, MouseButtonEventArgs e)
    {
        if (e.ChangedButton != MouseButton.Left) return;
        if (e.ClickCount == 2) { ToggleMaximize(); return; }
        try { DragMove(); } catch (InvalidOperationException) { }
    }
    private void TitleBarMouseRightButtonUp(object sender, MouseButtonEventArgs e) =>
        SystemCommands.ShowSystemMenu(this, PointToScreen(e.GetPosition(this)));
    private void MinimizeClicked(object sender, RoutedEventArgs e) =>
        WindowState = WindowState.Minimized;
    private void MaximizeClicked(object sender, RoutedEventArgs e) => ToggleMaximize();
    private void CloseClicked(object sender, RoutedEventArgs e) => Close();
    private void ToggleMaximize() =>
        WindowState = WindowState == WindowState.Maximized
            ? WindowState.Normal : WindowState.Maximized;

    private void SkinChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_loadingSkin) return;
        try
        {
            SkinManager.Apply(SkinCombo.SelectedIndex == 1
                ? SkinManager.GraphiteSkin : SkinManager.DefaultSkin, save: true);
        }
        catch (Exception ex) { Status("Cannot change skin: " + ex.Message, true); }
    }

    private void RefreshClicked(object sender, RoutedEventArgs e)
    {
        try
        {
            if (_editing is not null) SaveEditing();
            ReloadAll();
            Status("Device list refreshed. Saved endpoint Filters remain separate.");
        }
        catch (Exception ex) { Status("Refresh failed: " + ex.Message, true); }
    }

    private void ReloadAll()
    {
        _available = EndpointCatalog.Enumerate();
        _selected.Clear();
        _selected.AddRange(EndpointApoStore.Load());
        foreach (var item in _selected)
        {
            var live = _available.FirstOrDefault(x =>
                x.Id.Equals(item.DeviceId, StringComparison.OrdinalIgnoreCase));
            if (live is not null) item.DisplayName = live.Name;
        }
        RefreshEndpointRows();
    }

    private void RefreshEndpointRows()
    {
        var current = (EndpointChoice.SelectedItem as EndpointDevice)?.Id;
        var used = _selected.Select(x => x.DeviceId)
            .ToHashSet(StringComparer.OrdinalIgnoreCase);
        var choices = _available.Where(x => x.Active && !used.Contains(x.Id)).ToList();
        EndpointChoice.ItemsSource = choices;
        EndpointChoice.SelectedItem = choices.FirstOrDefault(x =>
            x.Id.Equals(current, StringComparison.OrdinalIgnoreCase)) ?? choices.FirstOrDefault();

        AvailableDeviceCount.Text = $"{choices.Count} available endpoints · {_available.Count} detected";
        SelectedDeviceCount.Text = $"{_selected.Count} endpoints";
        EndpointRows.Children.Clear();
        EmptyEndpoints.Visibility = _selected.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        foreach (var endpoint in _selected)
        {
            var liveDevice = _available.FirstOrDefault(x =>
                x.Id.Equals(endpoint.DeviceId, StringComparison.OrdinalIgnoreCase));
            var container = new Border
            {
                CornerRadius = new CornerRadius(8),
                Padding = new Thickness(13, 11, 13, 11),
                BorderThickness = new Thickness(1),
                Margin = new Thickness(0, 0, 0, 9)
            };
            container.SetResourceReference(Border.BackgroundProperty, "SubtleBackground");
            container.SetResourceReference(Border.BorderBrushProperty, "PanelStroke");

            var grid = new Grid();
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var heading = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            heading.Children.Add(new TextBlock
            {
                Text = endpoint.DisplayName,
                FontWeight = FontWeights.SemiBold,
                TextTrimming = TextTrimming.CharacterEllipsis,
                MaxWidth = 420
            });
            heading.Children.Add(Muted($"{endpoint.Direction} · {endpoint.Filters.Count} filters · " +
                (liveDevice is null ? "Device unavailable" : liveDevice.Active ? "Connected" : "Disconnected"),
                margin: new Thickness(0, 4, 0, 0)));
            grid.Children.Add(heading);

            var check = new CheckBox
            {
                Content = "Enable AuralWeave APO",
                IsChecked = endpoint.Enabled,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(12, 0, 12, 0),
                ToolTip = "Saved preference only until the Windows APO is associated with this endpoint"
            };
            Grid.SetColumn(check, 1);
            grid.Children.Add(check);
            check.Checked += (_, _) => SetEnabled(endpoint, true);
            check.Unchecked += (_, _) => SetEnabled(endpoint, false);

            var edit = new Button
            {
                Content = "Edit", MinWidth = 72,
                ToolTip = "Edit Filters for this endpoint only",
                Margin = new Thickness(4, 0, 4, 0)
            };
            edit.Click += (_, _) => EditEndpoint(endpoint);
            Grid.SetColumn(edit, 2);
            grid.Children.Add(edit);

            var remove = new Button
            {
                Content = "Remove", MinWidth = 84,
                ToolTip = "Remove this endpoint from the AuralWeave APO list",
                Margin = new Thickness(4, 0, 0, 0)
            };
            remove.Click += (_, _) => RemoveEndpoint(endpoint);
            Grid.SetColumn(remove, 3);
            grid.Children.Add(remove);
            container.Child = grid;
            EndpointRows.Children.Add(container);
        }
    }

    private void AddEndpointClicked(object sender, RoutedEventArgs e)
    {
        if (EndpointChoice.SelectedItem is not EndpointDevice chosen) return;
        try
        {
            var added = new ApoEndpointEntry
            {
                DeviceId = chosen.Id, DisplayName = chosen.Name,
                Direction = chosen.Direction,
                // Explicit Add registers a preference. User separately checks Enable.
                Enabled = false, Filters = []
            };
            EndpointApoStore.Save(added);
            _selected.Add(added);
            RefreshEndpointRows();
            Status($"Added {chosen.Name}. Enable it or click Edit to configure its Filters.");
        }
        catch (Exception ex) { Status("Cannot add endpoint: " + ex.Message, true); }
    }

    private void SetEnabled(ApoEndpointEntry endpoint, bool enabled)
    {
        if (endpoint.Enabled == enabled) return;
        var before = endpoint.Enabled;
        try
        {
            endpoint.Enabled = enabled;
            EndpointApoStore.Save(endpoint);
            Status($"{endpoint.DisplayName}: preference {(enabled ? "ON" : "OFF")}. " +
                   "Windows APO attachment is still required.");
        }
        catch (Exception ex)
        {
            endpoint.Enabled = before;
            RefreshEndpointRows();
            Status("Cannot change endpoint preference: " + ex.Message, true);
        }
    }

    private void RemoveEndpoint(ApoEndpointEntry endpoint)
    {
        if (MessageBox.Show(this,
                $"Remove {endpoint.DisplayName} from the AuralWeaveAPO list?\n" +
                "Its Filter settings and enable preference will be deleted. " +
                "The original Windows device/driver will not be removed.",
                "Remove Audio Endpoint APO", MessageBoxButton.YesNo,
                MessageBoxImage.Question) != MessageBoxResult.Yes) return;
        try
        {
            EndpointApoStore.Remove(endpoint);
            _selected.Remove(endpoint);
            RefreshEndpointRows();
            Status($"Removed {endpoint.DisplayName}. Windows audio device is unchanged.");
        }
        catch (Exception ex) { Status("Cannot remove endpoint: " + ex.Message, true); }
    }

    private void EditEndpoint(ApoEndpointEntry endpoint)
    {
        try
        {
            if (_editing is not null) SaveEditing();
            // Reload from registry, so different endpoints never share mutable
            // Filter slots or cached configurations in memory.
            var restored = EndpointApoStore.Load().Single(x =>
                x.DeviceId.Equals(endpoint.DeviceId, StringComparison.OrdinalIgnoreCase));
            // Legacy preference records may lack a stored device name.
            // Use the current Core Audio device catalog when available.
            restored.DisplayName = endpoint.DisplayName;
            _editing = restored;
            _collapsed.Clear();
            _dirty = false;
            EditingDeviceName.Text = restored.DisplayName;
            var detected = _available.FirstOrDefault(x =>
                x.Id.Equals(restored.DeviceId, StringComparison.OrdinalIgnoreCase));
            EditingDeviceInfo.Text =
                $"{restored.Direction} · {restored.DeviceId}\n" +
                (detected is null ? "Device currently unavailable" :
                    EndpointCatalog.GetAssociationStatus(detected)) +
                " · Settings are device-specific";
            RefreshFilterRows();
            EndpointPage.Visibility = Visibility.Collapsed;
            EditorPage.Visibility = Visibility.Visible;
            Status($"Editing {restored.DisplayName}. Back saves and returns to Audio Endpoint APO.");
        }
        catch (Exception ex) { Status("Cannot edit this device: " + ex.Message, true); }
    }

    private void BackClicked(object sender, RoutedEventArgs e)
    {
        try
        {
            SaveEditing();
            _editing = null;
            EditorPage.Visibility = Visibility.Collapsed;
            EndpointPage.Visibility = Visibility.Visible;
            RefreshEndpointRows();
            Status("Returned to Audio Endpoint APO. This endpoint's Filters were saved.");
        }
        catch (Exception ex)
        {
            Status("Cannot go back until Filters are saved: " + ex.Message, true);
        }
    }

    private void SaveFiltersClicked(object sender, RoutedEventArgs e)
    {
        try { SaveEditing(); Status("Filters saved for this endpoint only."); }
        catch (Exception ex) { Status("Cannot save Filters: " + ex.Message, true); }
    }

    private void SaveEditing()
    {
        if (_editing is null) return;
        EndpointApoStore.ValidateFilters(_editing.Filters);
        if (_dirty)
        {
            EndpointApoStore.Save(_editing);
            _dirty = false;
        }
        var i = _selected.FindIndex(x => x.DeviceId.Equals(
            _editing.DeviceId, StringComparison.OrdinalIgnoreCase));
        if (i >= 0) _selected[i] = _editing;
    }

    private void RefreshFilterChoice()
    {
        if (_editing is null) return;
        var previous = (FilterChoice.SelectedItem as FilterOption)?.Kind;
        var choices = _editing.Filters.Count < 64
            ? FilterOptions.ToList() : new List<FilterOption>();
        FilterChoice.ItemsSource = choices;
        FilterChoice.SelectedItem = choices.FirstOrDefault(x => x.Kind == previous) ??
                                    choices.FirstOrDefault();
        AddFilterButton.IsEnabled = choices.Count != 0;
    }

    private void AddFilterClicked(object sender, RoutedEventArgs e)
    {
        if (_editing is null || FilterChoice.SelectedItem is not FilterOption chosen) return;
        if (_editing.Filters.Count >= 64) return;
        _editing.Filters.Add(new ApoFilterSlot { Kind = chosen.Kind, Enabled = true });
        _dirty = true;
        RefreshFilterRows();
    }

    private void MoveFilter(Guid id, int step)
    {
        if (_editing is null) return;
        var index = _editing.Filters.FindIndex(x => x.SlotId == id);
        var next = index + step;
        if (index < 0 || next < 0 || next >= _editing.Filters.Count) return;
        (_editing.Filters[index], _editing.Filters[next]) =
            (_editing.Filters[next], _editing.Filters[index]);
        _dirty = true;
        RefreshFilterRows();
    }

    private void CollapseAllClicked(object sender, RoutedEventArgs e)
    {
        if (_editing is null) return;
        var allCollapsed = _editing.Filters.Count != 0 &&
                           _editing.Filters.All(x => _collapsed.Contains(x.SlotId));
        _collapsed.Clear();
        if (!allCollapsed)
            foreach (var slot in _editing.Filters) _collapsed.Add(slot.SlotId);
        RefreshFilterRows();
    }

    private void RefreshFilterRows()
    {
        if (_updatingFilters || _editing is null) return;
        _updatingFilters = true;
        try
        {
            FilterRows.Children.Clear();
            FilterCount.Text = _editing.Filters.Count == 0
                ? "· direct path" : $"· {_editing.Filters.Count} slots";
            foreach (var (slot, index) in _editing.Filters.Select((value, i) => (value, i)).ToArray())
            {
                var outer = new Border
                {
                    CornerRadius = new CornerRadius(8),
                    Padding = new Thickness(13),
                    BorderThickness = new Thickness(1),
                    Margin = new Thickness(0, 0, 0, 9)
                };
                outer.SetResourceReference(Border.BackgroundProperty, "SubtleBackground");
                outer.SetResourceReference(Border.BorderBrushProperty, "PanelStroke");
                var content = new StackPanel();
                var top = new Grid();
                top.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(36) });
                top.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                top.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                top.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                top.Children.Add(new TextBlock
                {
                    Text = $"{index + 1:00}", VerticalAlignment = VerticalAlignment.Center,
                    FontWeight = FontWeights.SemiBold
                });
                var name = new TextBlock
                {
                    Text = slot.Label, FontWeight = FontWeights.SemiBold,
                    VerticalAlignment = VerticalAlignment.Center
                };
                Grid.SetColumn(name, 1); top.Children.Add(name);
                var check = new CheckBox
                {
                    Content = "On", IsChecked = slot.Enabled,
                    Margin = new Thickness(0, 0, 14, 0),
                    VerticalAlignment = VerticalAlignment.Center
                };
                check.Checked += (_, _) => { slot.Enabled = true; _dirty = true; };
                check.Unchecked += (_, _) => { slot.Enabled = false; _dirty = true; };
                Grid.SetColumn(check, 2); top.Children.Add(check);

                var actions = new StackPanel { Orientation = Orientation.Horizontal };
                actions.Children.Add(ActionButton("↑", "Move filter up", index > 0,
                    () => MoveFilter(slot.SlotId, -1)));
                actions.Children.Add(ActionButton("↓", "Move filter down",
                    index < _editing.Filters.Count - 1, () => MoveFilter(slot.SlotId, 1)));
                actions.Children.Add(ActionButton(_collapsed.Contains(slot.SlotId) ? "⌄" : "⌃",
                    "Expand or collapse filter settings", true, () =>
                    {
                        if (!_collapsed.Add(slot.SlotId)) _collapsed.Remove(slot.SlotId);
                        RefreshFilterRows();
                    }));
                actions.Children.Add(ActionButton("−", "Remove filter", true, () =>
                {
                    _editing.Filters.RemoveAll(x => x.SlotId == slot.SlotId);
                    _collapsed.Remove(slot.SlotId);
                    _dirty = true;
                    RefreshFilterRows();
                }));
                Grid.SetColumn(actions, 3); top.Children.Add(actions);
                content.Children.Add(top);

                if (!_collapsed.Contains(slot.SlotId))
                {
                    var settings = new StackPanel { Margin = new Thickness(0, 11, 0, 0) };
                    settings.SetBinding(IsEnabledProperty,
                        new System.Windows.Data.Binding(nameof(CheckBox.IsChecked)) { Source = check });
                    BuildFilterSettings(settings, slot);
                    content.Children.Add(settings);
                }
                outer.Child = content;
                FilterRows.Children.Add(outer);
            }
            RefreshFilterChoice();
        }
        finally { _updatingFilters = false; }
    }

    private void BuildFilterSettings(Panel panel, ApoFilterSlot slot)
    {
        void Slider(string label, double value, double min, double max, double step,
                    string unit, Action<double> update) =>
            panel.Children.Add(MakeSlider(label, value, min, max, step, unit, changed =>
            {
                update(changed);
                _dirty = true;
            }));

        switch (slot.Kind)
        {
            case ApoStageKind.Gain:
                Slider("Gain", slot.Gain, 0, 4, 0.01, "x",
                    value => slot.Gain = value);
                break;
            case ApoStageKind.NoiseGate:
                Slider("Threshold", slot.GateThresholdDb, -80, 0, 1, "dBFS",
                    value => slot.GateThresholdDb = value);
                break;
            case ApoStageKind.Equalizer:
            {
                var label = new TextBlock { Text = "Number of bands",
                    Margin = new Thickness(8, 9, 8, 8) };
                panel.Children.Add(label);
                var bands = new ComboBox { Width = 180, HorizontalAlignment = HorizontalAlignment.Left,
                    Margin = new Thickness(8, 0, 8, 7), ItemsSource = new[] { 3, 5, 7 },
                    SelectedItem = slot.EqBands };
                bands.SelectionChanged += (_, _) =>
                {
                    if (bands.SelectedItem is not int count || count == slot.EqBands) return;
                    slot.EqBands = count;
                    _dirty = true;
                    RefreshFilterRows();
                };
                panel.Children.Add(bands);
                string[] names = slot.EqBands switch
                {
                    3 => ["Low shelf · 160 Hz", "Mid · 1 kHz", "High shelf · 3.5 kHz"],
                    5 => ["Low shelf · 100 Hz", "300 Hz", "1 kHz", "3 kHz", "High shelf · 8 kHz"],
                    _ => ["Low shelf · 80 Hz", "160 Hz", "400 Hz", "1 kHz", "2.5 kHz", "5 kHz", "High shelf · 10 kHz"]
                };
                for (var i = 0; i < names.Length; i++)
                {
                    var bandIndex = i;
                    Slider(names[i], slot.EqDb[i], -12, 12, 1, "dB",
                        value => slot.EqDb[bandIndex] = value);
                }
                break;
            }
            case ApoStageKind.Compressor:
                Slider("Threshold", slot.CompressorThresholdDb, -60, 0, 1, "dBFS",
                    value => slot.CompressorThresholdDb = value);
                Slider("Ratio", slot.CompressorRatio, 1, 20, 0.1, ":1",
                    value => slot.CompressorRatio = value);
                Slider("Attack", slot.CompressorAttackMs, 1, 100, 1, "ms",
                    value => slot.CompressorAttackMs = value);
                Slider("Release", slot.CompressorReleaseMs, 10, 1000, 1, "ms",
                    value => slot.CompressorReleaseMs = value);
                Slider("Makeup gain", slot.CompressorMakeupDb, 0, 24, 1, "dB",
                    value => slot.CompressorMakeupDb = value);
                break;
            case ApoStageKind.Limiter:
                Slider("Ceiling", slot.LimiterCeilingDb, -24, 0, 1, "dBFS",
                    value => slot.LimiterCeilingDb = value);
                break;
            case ApoStageKind.Rnnoise:
                panel.Children.Add(Muted(
                    "Original AuralWeave RNNoise v0.1.1 · ~10 ms frame latency. " +
                    "Runs in-process for mono/stereo capture or render streams. " +
                    "For more than two channels it bypasses this stage.",
                    new Thickness(8, 5, 8, 4)));
                break;
        }
    }

    private static Button ActionButton(string text, string tooltip, bool enabled, Action action)
    {
        var button = new Button { Content = text, ToolTip = tooltip,
            Width = 33, MinHeight = 32, Padding = new Thickness(0), IsEnabled = enabled };
        button.Click += (_, _) => action();
        return button;
    }

    private static Grid MakeSlider(string label, double value, double min, double max,
                                   double step, string unit, Action<double> onChange)
    {
        var row = new Grid { Margin = new Thickness(8, 7, 8, 4) };
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(174) });
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(95) });
        row.Children.Add(new TextBlock { Text = label, VerticalAlignment = VerticalAlignment.Center });
        var slider = new Slider { Minimum = min, Maximum = max, Value = value,
            SmallChange = step, LargeChange = step * 10, TickFrequency = step,
            IsSnapToTickEnabled = true, ToolTip = label,
            VerticalAlignment = VerticalAlignment.Center };
        Grid.SetColumn(slider, 1); row.Children.Add(slider);
        string Format(double x) => unit == ":1" ? $"{x:0.#}:1" : $"{x:0.##} {unit}";
        var number = new TextBlock { Text = Format(value),
            VerticalAlignment = VerticalAlignment.Center,
            TextAlignment = TextAlignment.Right };
        Grid.SetColumn(number, 2); row.Children.Add(number);
        slider.ValueChanged += (_, e) =>
        {
            number.Text = Format(e.NewValue);
            onChange(e.NewValue);
        };
        slider.PreviewMouseWheel += (_, e) =>
        {
            e.Handled = true;
            slider.SetCurrentValue(Slider.ValueProperty,
                Math.Clamp(slider.Value + Math.Sign(e.Delta) * step, min, max));
        };
        return row;
    }

    private static TextBlock Muted(string text, Thickness margin) =>
        new() { Text = text, Margin = margin, TextWrapping = TextWrapping.Wrap };

    private void Status(string message, bool error = false)
    {
        StatusLabel.Text = message;
        StatusLabel.SetResourceReference(TextBlock.ForegroundProperty,
            error ? "ErrorText" : "Accent");
    }

    protected override void OnClosing(CancelEventArgs e)
    {
        try { SaveEditing(); }
        catch (Exception ex)
        {
            e.Cancel = true;
            _exitSaveFailed = true;
            MessageBox.Show(this, "Cannot save endpoint Filter settings:\n" + ex.Message,
                "AuralWeaveAPO", MessageBoxButton.OK, MessageBoxImage.Error);
        }
        if (!e.Cancel && _systemTrayIcon is not null && !_exitRequested)
        {
            // Closing with X keeps the settings process accessible in the tray.
            // Explicit "Exit AuralWeaveAPO" in its context menu truly exits.
            e.Cancel = true;
            HideToTray();
        }
        base.OnClosing(e);
    }

    protected override void OnClosed(EventArgs e)
    {
        var hadTray = _systemTrayIcon is not null;
        _systemTrayIcon?.Dispose();
        _systemTrayIcon = null;
        base.OnClosed(e);
        if (hadTray)
            Application.Current.Shutdown();
    }

    internal void NavigationSelfTest(ApoEndpointEntry first, ApoEndpointEntry second)
    {
        EditEndpoint(first);
        if (_editing?.DeviceId != first.DeviceId ||
            EditorPage.Visibility != Visibility.Visible ||
            EndpointPage.Visibility != Visibility.Collapsed)
            throw new InvalidOperationException("Edit did not open the correct endpoint.");
        _editing.Filters.Add(new ApoFilterSlot {
            Kind = ApoStageKind.NoiseGate, GateThresholdDb = -42
        });
        _dirty = true;
        BackClicked(this, new RoutedEventArgs());
        if (_editing is not null || EndpointPage.Visibility != Visibility.Visible ||
            EditorPage.Visibility != Visibility.Collapsed)
            throw new InvalidOperationException("Back did not return to Audio Endpoint APO.");
        EditEndpoint(second);
        if (_editing?.DeviceId != second.DeviceId ||
            _editing.Filters.Any(x => x.Kind == ApoStageKind.NoiseGate))
            throw new InvalidOperationException("Editing the first endpoint leaked into the second.");
        BackClicked(this, new RoutedEventArgs());
        var results = EndpointApoStore.Load();
        var savedFirst = results.Single(x => x.DeviceId == first.DeviceId);
        var savedSecond = results.Single(x => x.DeviceId == second.DeviceId);
        if (savedFirst.Filters.All(x => x.Kind != ApoStageKind.NoiseGate) ||
            savedSecond.Filters.Any(x => x.Kind == ApoStageKind.NoiseGate))
            throw new InvalidOperationException("Back failed to save isolated endpoint Filters.");
    }

    // Preset handlers are kept in a separate partial class.
}