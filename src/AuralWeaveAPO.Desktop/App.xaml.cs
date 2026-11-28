using System.IO;
using System.Windows;
using System.Windows.Threading;

namespace AuralWeaveAPO.Desktop;

public partial class App : Application
{
    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        if (e.Args.Length == 2 && e.Args[0] == "--self-test")
        {
            int code;
            string result;
            try
            {
                result = EndpointStoreSelfTests.Run();
                code = 0;
            }
            catch (Exception ex)
            {
                result = "FAIL: " + ex;
                code = 1;
            }
            try
            {
                File.WriteAllText(Path.GetFullPath(e.Args[1]), result);
            }
            catch (Exception ex)
            {
                MessageBox.Show("Cannot save self-test report: " + ex.Message,
                    "AuralWeaveAPO", MessageBoxButton.OK, MessageBoxImage.Error);
                code = 2;
            }
            Shutdown(code);
            return;
        }
        try
        {
            var window = new MainWindow();
            MainWindow = window;
            window.Show();
            window.AttachTrayIcon();
            ShutdownMode = ShutdownMode.OnExplicitShutdown;
            // Never hide to tray when Windows is logging off or shutting down.
            SessionEnding += (_, _) => window.AllowWindowsSessionEnding();

            if (e.Args.Length == 2 && e.Args[0] == "--tray-self-test")
            {
                Dispatcher.BeginInvoke(new Action(() =>
                {
                    string report;
                    try { report = SystemTraySelfTests.Run(window); }
                    catch (Exception ex) { report = "FAIL: " + ex; }

                    try { File.WriteAllText(Path.GetFullPath(e.Args[1]), report); }
                    catch (Exception ex)
                    {
                        MessageBox.Show("Tray self-test report failed: " + ex.Message,
                            "AuralWeaveAPO", MessageBoxButton.OK, MessageBoxImage.Error);
                    }
                    window.RequestExitFromTray();
                }), DispatcherPriority.ApplicationIdle);
            }
        }
        catch (Exception ex)
        {
            MessageBox.Show("Cannot start AuralWeaveAPO:\n" + ex.Message,
                "AuralWeaveAPO", MessageBoxButton.OK, MessageBoxImage.Error);
            Shutdown(1);
        }
    }
}