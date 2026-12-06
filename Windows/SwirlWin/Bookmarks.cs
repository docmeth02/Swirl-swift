using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;

namespace Swirl.Windows
{
    internal sealed class Bookmark
    {
        public string Id { get; set; } = Guid.NewGuid().ToString("N");
        public string Name { get; set; } = "";
        public string Address { get; set; } = "";
        public string Login { get; set; } = "";
        /// <summary>The password encrypted with Windows' per-user data protection (DPAPI), as base64.</summary>
        internal string ProtectedPassword { get; set; } = "";

        public override string ToString() => Name;
    }

    /// <summary>
    /// Saved servers, kept in %APPDATA%\Swirl\bookmarks.txt. Passwords are encrypted
    /// with DPAPI, so only the same Windows user on the same PC can read them back.
    /// </summary>
    internal static class Bookmarks
    {
        private static readonly string FilePath = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Swirl", "bookmarks.txt");
        private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("Swirl Wired bookmarks");
        private static List<Bookmark> items;

        /// <summary>Raised whenever a bookmark is added, changed or removed.</summary>
        public static event Action Changed;

        public static IReadOnlyList<Bookmark> All
        {
            get
            {
                Load();
                return items;
            }
        }

        public static Bookmark Find(string id) => All.FirstOrDefault(b => b.Id == id);

        /// <summary>A bookmark for this address and login, if there is one.</summary>
        public static Bookmark Matching(string address, string login)
        {
            return All.FirstOrDefault(b => string.Equals(b.Address, address, StringComparison.OrdinalIgnoreCase) &&
                                           string.Equals(b.Login, login ?? "", StringComparison.Ordinal));
        }

        public static Bookmark Add(string name, string address, string login, string password)
        {
            Load();
            var b = new Bookmark { Name = name, Address = address, Login = login ?? "" };
            SetPassword(b, password);
            items.Add(b);
            Save();
            return b;
        }

        /// <summary>Saves changes to a bookmark; a null password keeps the stored one.</summary>
        public static void Update(Bookmark b, string password)
        {
            if (password != null) SetPassword(b, password);
            Save();
        }

        public static void Remove(Bookmark b)
        {
            Load();
            items.Remove(b);
            Save();
        }

        public static void Move(Bookmark b, int offset)
        {
            Load();
            int i = items.IndexOf(b);
            int j = i + offset;
            if (i < 0 || j < 0 || j >= items.Count) return;
            items.RemoveAt(i);
            items.Insert(j, b);
            Save();
        }

        public static string Password(Bookmark b)
        {
            if (string.IsNullOrEmpty(b.ProtectedPassword)) return "";
            try
            {
                var bytes = ProtectedData.Unprotect(Convert.FromBase64String(b.ProtectedPassword), Entropy, DataProtectionScope.CurrentUser);
                return Encoding.UTF8.GetString(bytes);
            }
            catch (Exception)
            {
                // Copied from another PC or Windows account: the password can't be decrypted.
                return "";
            }
        }

        private static void SetPassword(Bookmark b, string password)
        {
            if (string.IsNullOrEmpty(password))
            {
                b.ProtectedPassword = "";
                return;
            }
            var bytes = ProtectedData.Protect(Encoding.UTF8.GetBytes(password), Entropy, DataProtectionScope.CurrentUser);
            b.ProtectedPassword = Convert.ToBase64String(bytes);
        }

        private static void Load()
        {
            if (items != null) return;
            items = new List<Bookmark>();
            try
            {
                if (!File.Exists(FilePath)) return;
                foreach (var line in File.ReadAllLines(FilePath, Encoding.UTF8))
                {
                    var f = line.Split('\t');
                    if (f.Length < 5 || f[0].StartsWith("#")) continue;
                    items.Add(new Bookmark
                    {
                        Id = f[0], Name = Unescape(f[1]), Address = Unescape(f[2]), Login = Unescape(f[3]), ProtectedPassword = f[4],
                    });
                }
            }
            catch (IOException) { }
        }

        private static void Save()
        {
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(FilePath));
                var lines = new List<string> { "# Swirl bookmarks: id, name, address, login, DPAPI-encrypted password (tab separated)" };
                lines.AddRange(items.Select(b => string.Join("\t", b.Id, Escape(b.Name), Escape(b.Address), Escape(b.Login), b.ProtectedPassword)));
                File.WriteAllLines(FilePath, lines, new UTF8Encoding(false));
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
            Changed?.Invoke();
        }

        private static string Escape(string s) => (s ?? "").Replace("\\", "\\\\").Replace("\t", "\\t").Replace("\r", "").Replace("\n", " ");

        private static string Unescape(string s)
        {
            var sb = new StringBuilder();
            for (int i = 0; i < s.Length; i++)
            {
                if (s[i] == '\\' && i + 1 < s.Length)
                {
                    char next = s[++i];
                    sb.Append(next == 't' ? '\t' : next);
                }
                else sb.Append(s[i]);
            }
            return sb.ToString();
        }
    }
}
