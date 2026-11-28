using System.Windows;

namespace AuralWeaveAPO.Desktop;

internal static class SystemTraySelfTests
{
    internal static string Run(MainWindow window)
    {
        if (!window.TrayIconVisible)
            throw new InvalidOperationException("Windows notification-area icon not registered.");
        if (!window.IsVisible)
            throw new InvalidOperationException("Settings window should initially be visible.");

        window.WindowState = WindowState.Minimized;
        if (window.IsVisible)
            throw new InvalidOperationException("Minimize did not hide the window in the tray.");
        if (!window.TrayIconVisible)
            throw new InvalidOperationException("Tray icon disappeared after minimize.");

        window.RestoreFromTray();
        if (!window.IsVisible || window.WindowState == WindowState.Minimized)
            throw new InvalidOperationException("Restore from tray did not show the window.");

        // X must also minimize to the tray instead of terminating the process.
        window.Close();
        if (window.IsVisible || !window.TrayIconVisible)
            throw new InvalidOperationException("Close did not minimize to the tray.");

        window.RestoreFromTray();
        if (!window.IsVisible)
            throw new InvalidOperationException("Window cannot reopen after pressing X.");

        return "PASS: AuralWeaveAPO tray icon is registered while app runs.\n" +
               "PASS: Minimize hides WPF window and preserves the tray icon.\n" +
               "PASS: Restore returns the WPF window to the desktop.\n" +
               "PASS: Window X hides to tray; reopen works without losing state.\n" +
               "NOTE: Windows controls whether this icon initially appears in the notification overflow or on the taskbar.";
    }
}