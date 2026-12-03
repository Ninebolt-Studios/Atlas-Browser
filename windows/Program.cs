using System;
using System.IO;
using System.IO.Pipes;
using System.Linq;
using System.Reflection;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Shell;
using System.Windows.Threading;

namespace Atlas
{
    static class Program
    {
        static string PipeName => "AtlasBrowser-" + Environment.UserName;

        [STAThread]
        static int Main(string[] args)
        {
            if (args.Contains("--selftest")) return SelfTest();
            var url = args.FirstOrDefault(a => a.StartsWith("http://", StringComparison.OrdinalIgnoreCase) || a.StartsWith("https://", StringComparison.OrdinalIgnoreCase));
            var action = args.Contains("--private") ? "private" : args.Contains("--new") ? "new" : null;

            // One Atlas window: opening Atlas again (or using the taskbar jump list) goes to the one that's running.
            var mutex = new Mutex(true, "Local\\" + PipeName, out var first);
            if (!first && Send(url ?? action ?? "focus")) return 0;

            Store.Load();
            var app = new Application { ShutdownMode = ShutdownMode.OnMainWindowClose };
            app.DispatcherUnhandledException += (s, e) =>
            {
                try { File.AppendAllText(Path.Combine(Store.Dir, "errors.log"), DateTime.Now + " " + e.Exception + "\n\n"); } catch { }
                e.Handled = true;
            };
            SetJumpList(app);
            var window = new MainWindow(url, action);
            Listen(window);
            var code = app.Run(window);
            GC.KeepAlive(mutex);
            return code;
        }

        /// Right-click Atlas on the taskbar: New tab / New private tab.
        static void SetJumpList(Application app)
        {
            try
            {
                var exe = Assembly.GetExecutingAssembly().Location;
                var list = new JumpList { ShowRecentCategory = false, ShowFrequentCategory = false };
                list.JumpItems.Add(new JumpTask { Title = "New tab", Arguments = "--new", ApplicationPath = exe, IconResourcePath = exe, Description = "Open a new Atlas tab" });
                list.JumpItems.Add(new JumpTask { Title = "New private tab", Arguments = "--private", ApplicationPath = exe, IconResourcePath = exe, Description = "Browse without saving history" });
                JumpList.SetJumpList(app, list);
                list.Apply();
            }
            catch { }
        }

        static bool Send(string message)
        {
            try
            {
                using (var c = new NamedPipeClientStream(".", PipeName, PipeDirection.Out))
                {
                    c.Connect(1500);
                    using (var w = new StreamWriter(c)) w.WriteLine(message);
                }
                return true;
            }
            catch { return false; }
        }

        static void Listen(MainWindow window)
        {
            Task.Run(() =>
            {
                while (true)
                {
                    try
                    {
                        using (var server = new NamedPipeServerStream(PipeName, PipeDirection.In, 1))
                        {
                            server.WaitForConnection();
                            using (var r = new StreamReader(server))
                            {
                                var line = (r.ReadLine() ?? "").Trim();
                                if (line.Length > 0 && line.Length < 4096) window.Dispatcher.BeginInvoke(new Action(() => window.HandleCommand(line)));
                            }
                        }
                    }
                    catch { Thread.Sleep(500); }
                }
            });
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
