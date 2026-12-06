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

        /// <summary>Opens a new connection window, optionally connecting to a bookmark.</summary>
        public void NewWindow(Bookmark bookmark = null)
        {
            var form = new MainForm();
            if (bookmark != null) form.Shown += (s, e) => form.OpenBookmark(bookmark);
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
