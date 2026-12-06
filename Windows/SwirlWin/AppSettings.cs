using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

namespace Swirl.Windows
{
    /// <summary>
    /// Settings shared by every window, kept in %APPDATA%\Swirl\settings.txt as
    /// simple key=value lines.
    /// </summary>
    internal static class AppSettings
    {
        private static readonly string Folder = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Swirl");
        private static readonly string FilePath = Path.Combine(Folder, "settings.txt");
        private static Dictionary<string, string> values;

        /// <summary>Raised after Save, so open connections can pick up changes.</summary>
        public static event Action Changed;

        private static Dictionary<string, string> Values
        {
            get
            {
                if (values != null) return values;
                values = new Dictionary<string, string>();
                try
                {
                    if (File.Exists(FilePath))
                    {
                        foreach (var line in File.ReadAllLines(FilePath, Encoding.UTF8))
                        {
                            int eq = line.IndexOf('=');
                            if (eq > 0) values[line.Substring(0, eq)] = Unescape(line.Substring(eq + 1));
                        }
                    }
                }
                catch (IOException) { }
                return values;
            }
        }

        private static string Get(string key)
        {
            string v;
            return Values.TryGetValue(key, out v) ? v : "";
        }

        private static void Set(string key, string value) => Values[key] = value ?? "";

        public static void Save()
        {
            try
            {
                Directory.CreateDirectory(Folder);
                var lines = new List<string>();
                foreach (var pair in Values) lines.Add(pair.Key + "=" + Escape(pair.Value));
                File.WriteAllLines(FilePath, lines, new UTF8Encoding(false));
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
            Changed?.Invoke();
        }

        private static string Escape(string s) => s.Replace("\\", "\\\\").Replace("\r", "\\r").Replace("\n", "\\n");

        private static string Unescape(string s)
        {
            var sb = new StringBuilder();
            for (int i = 0; i < s.Length; i++)
            {
                if (s[i] == '\\' && i + 1 < s.Length)
                {
                    char next = s[++i];
                    sb.Append(next == 'n' ? '\n' : next == 'r' ? '\r' : next);
                }
                else sb.Append(s[i]);
            }
            return sb.ToString();
        }

        public static string DefaultNick
        {
            get
            {
                var name = Environment.UserName;
                return string.IsNullOrEmpty(name) ? "Swirl User" : name;
            }
        }

        public static string Nick
        {
            get { var v = Get("nick"); return v.Length == 0 ? DefaultNick : v; }
            set { Set("nick", value); }
        }

        public static string Status
        {
            get { return Get("status"); }
            set { Set("status", value); }
        }

        /// <summary>The user's icon as a 32×32 PNG, or null.</summary>
        public static byte[] Icon
        {
            get
            {
                var v = Get("icon");
                if (v.Length == 0) return null;
                try { return Convert.FromBase64String(v); } catch (FormatException) { return null; }
            }
            set { Set("icon", value == null ? "" : Convert.ToBase64String(value)); }
        }

        public static string DefaultDownloads
        {
            get
            {
                var profile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
                return Path.Combine(profile, "Downloads");
            }
        }

        public static string DownloadsFolder
        {
            get { var v = Get("downloads"); return v.Length == 0 ? DefaultDownloads : v; }
            set { Set("downloads", value); }
        }

        public static string LastAddress
        {
            get { return Get("lastAddress"); }
            set { Set("lastAddress", value); }
        }

        public static string LastLogin
        {
            get { return Get("lastLogin"); }
            set { Set("lastLogin", value); }
        }
    }
}
