using System.Drawing;
using System.Windows;
using WinForms = System.Windows.Forms;

namespace AuralWeaveAPO.Desktop;

/// <summary>
/// Windows notification-area icon owned by the desktop settings process.
/// It does not host DSP; Windows Audio Engine runs an installed APO independently.
/// </summary>
internal sealed class SystemTrayIcon : IDisposable
{
    private readonly MainWindow _window;
    private readonly WinForms.NotifyIcon _notifyIcon;
    private readonly WinForms.ContextMenuStrip _contextMenu;
    private readonly Icon _icon;
    private bool _disposed;

    internal bool Visible => !_disposed && _notifyIcon.Visible;

    internal SystemTrayIcon(MainWindow window)
    {
        _window = window;
        _icon = Icon.ExtractAssociatedIcon(Environment.ProcessPath ??
                    throw new InvalidOperationException("Process executable not available."))
                ?? throw new InvalidOperationException("AuralWeaveAPO icon not found.");
        _contextMenu = new WinForms.ContextMenuStrip();

        var open = new WinForms.ToolStripMenuItem("Open AuralWeaveAPO");
        open.Click += (_, _) => OnUiThread(_window.RestoreFromTray);
        var hide = new WinForms.ToolStripMenuItem("Minimize to tray");
        hide.Click += (_, _) => OnUiThread(_window.HideToTray);
        var exit = new WinForms.ToolStripMenuItem("Exit AuralWeaveAPO");
        exit.Click += (_, _) => OnUiThread(_window.RequestExitFromTray);

        _contextMenu.Items.Add(open);
        _contextMenu.Items.Add(hide);
        _contextMenu.Items.Add(new WinForms.ToolStripSeparator());
        _contextMenu.Items.Add(exit);

        _notifyIcon = new WinForms.NotifyIcon
        {
            Icon = _icon,
            Text = "AuralWeaveAPO - Audio Endpoint settings",
            ContextMenuStrip = _contextMenu
        };
        _notifyIcon.MouseDoubleClick += (_, e) =>
        {
            if (e.Button == WinForms.MouseButtons.Left)
                OnUiThread(_window.RestoreFromTray);
        };
        _notifyIcon.Visible = true;
    }

    private void OnUiThread(Action action)
    {
        if (_disposed || _window.Dispatcher.HasShutdownStarted) return;
        if (_window.Dispatcher.CheckAccess())
            action();
        else
            _window.Dispatcher.BeginInvoke(action);
    }

    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;
        // Hide before disposing, so Explorer does not retain a stale icon.
        _notifyIcon.Visible = false;
        _notifyIcon.Dispose();
        _contextMenu.Dispose();
        _icon.Dispose();
    }
}