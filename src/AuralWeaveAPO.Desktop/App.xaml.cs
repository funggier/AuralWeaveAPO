using System.IO;
using System.Windows;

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
        try { new MainWindow().Show(); }
        catch (Exception ex)
        {
            MessageBox.Show("Cannot start AuralWeaveAPO:\n" + ex.Message,
                "AuralWeaveAPO", MessageBoxButton.OK, MessageBoxImage.Error);
            Shutdown(1);
        }
    }
}