using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Threading;

namespace Atlas
{
    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            if (args.Contains("--selftest")) return SelfTest();
            Store.Load();
            var app = new Application { ShutdownMode = ShutdownMode.OnMainWindowClose };
            app.DispatcherUnhandledException += (s, e) =>
            {
                try { File.AppendAllText(Path.Combine(Store.Dir, "errors.log"), DateTime.Now + " " + e.Exception + "\n\n"); } catch { }
                e.Handled = true;
            };
            var url = args.FirstOrDefault(a => a.StartsWith("http://", StringComparison.OrdinalIgnoreCase) || a.StartsWith("https://", StringComparison.OrdinalIgnoreCase));
            return app.Run(new MainWindow(url));
        }

        /// Used by the build: checks the encryption and that the whole window (with setup) builds and lays out.
        static int SelfTest()
        {
            var log = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "selftest.log");
            try
            {
                var bad = Vault.SelfTest();
                if (bad != null) { File.WriteAllText(log, "crypto check failed: " + bad); return 2; }
                Store.Load();
                Store.S = new Settings();
                var app = new Application();
                var w = new MainWindow(null) { ShowActivated = false };
                w.Show();
                w.UpdateLayout();
                w.Dispatcher.Invoke(() => { }, DispatcherPriority.ApplicationIdle);
                w.Close();
                File.WriteAllText(log, "ok");
                return 0;
            }
            catch (Exception e) { File.WriteAllText(log, e.ToString()); return 1; }
        }
    }
}
