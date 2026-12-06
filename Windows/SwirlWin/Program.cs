using System;
using System.Collections.Generic;
using System.Windows.Forms;

namespace Swirl.Windows
{
    internal static class Program
    {
        [STAThread]
        private static void Main()
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new SwirlContext());
        }
    }

    /// <summary>Keeps the app running while any connection window is open.</summary>
    internal sealed class SwirlContext : ApplicationContext
    {
        public static SwirlContext Current { get; private set; }
        private readonly List<MainForm> windows = new List<MainForm>();

        public SwirlContext()
        {
            Current = this;
            NewWindow();
        }

        public void NewWindow()
        {
            var form = new MainForm();
            windows.Add(form);
            form.FormClosed += (s, e) =>
            {
                windows.Remove(form);
                if (windows.Count == 0) ExitThread();
            };
            form.Show();
        }
    }
}
