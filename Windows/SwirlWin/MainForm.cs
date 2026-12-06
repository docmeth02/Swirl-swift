using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Media;
using System.Windows.Forms;
using Swirl.Core;

namespace Swirl.Windows
{
    /// <summary>One window = one connection: the connect screen, then the server's tabs.</summary>
    internal sealed class MainForm : Form
    {
        public WiredSession Session { get; }

        private readonly ConnectPanel connectPanel;
        private readonly TabControl tabs;
        private readonly TabPage chatPage, messagesPage, newsPage, filesPage, transfersPage, accountsPage;
        private readonly ChatPanel publicChat;
        private readonly MessagesPanel messages;
        private readonly FilesPanel files;
        private readonly TransfersPanel transfers;
        private readonly Dictionary<uint, TabPage> privatePages = new Dictionary<uint, TabPage>();
        private readonly ToolStripStatusLabel statusLabel;
        private readonly ToolStripMenuItem disconnectItem;
        private readonly PictureBox bannerBox;
        private bool wasConnected;

        public MainForm()
        {
            Text = "Swirl";
            Font = SystemFonts.MessageBoxFont;
            ClientSize = new Size(Dpi.S(980), Dpi.S(640));
            MinimumSize = new Size(Dpi.S(720), Dpi.S(460));
            StartPosition = FormStartPosition.WindowsDefaultLocation;
            Icon = SystemIcons.Application;

            Session = new WiredSession(AppSettings.Nick, AppSettings.Status, AppSettings.Icon, AppSettings.DownloadsFolder, Post);

            // Menu
            var menu = new MenuStrip();
            var fileMenu = new ToolStripMenuItem("&File");
            fileMenu.DropDownItems.Add(new ToolStripMenuItem("&New Connection", null, (s, e) => SwirlContext.Current.NewWindow(), Keys.Control | Keys.N));
            disconnectItem = new ToolStripMenuItem("&Disconnect", null, (s, e) => Session.Disconnect(), Keys.Control | Keys.D) { Enabled = false };
            fileMenu.DropDownItems.Add(disconnectItem);
            fileMenu.DropDownItems.Add(new ToolStripSeparator());
            fileMenu.DropDownItems.Add(new ToolStripMenuItem("&Settings…", null, (s, e) => ShowSettings(), Keys.Control | Keys.Oemcomma));
            fileMenu.DropDownItems.Add(new ToolStripSeparator());
            fileMenu.DropDownItems.Add(new ToolStripMenuItem("&Close Window", null, (s, e) => Close(), Keys.Control | Keys.W));
            var helpMenu = new ToolStripMenuItem("&Help");
            helpMenu.DropDownItems.Add(new ToolStripMenuItem("&About Swirl", null, (s, e) => ShowAbout()));
            menu.Items.Add(fileMenu);
            menu.Items.Add(helpMenu);
            MainMenuStrip = menu;

            // Status bar
            var status = new StatusStrip();
            statusLabel = new ToolStripStatusLabel("Not connected") { Spring = true, TextAlign = ContentAlignment.MiddleLeft };
            status.Items.Add(statusLabel);

            // Tabs
            tabs = new TabControl { Dock = DockStyle.Fill, Padding = new Point(Dpi.S(12), Dpi.S(4)) };
            publicChat = new ChatPanel(this, Wired.PublicChat) { Dock = DockStyle.Fill };
            messages = new MessagesPanel(this) { Dock = DockStyle.Fill };
            files = new FilesPanel(this) { Dock = DockStyle.Fill };
            transfers = new TransfersPanel(this) { Dock = DockStyle.Fill };
            chatPage = Page("Chat", publicChat);
            messagesPage = Page("Messages", messages);
            newsPage = Page("News", new NewsPanel(this) { Dock = DockStyle.Fill });
            filesPage = Page("Files", files);
            transfersPage = Page("Transfers", transfers);
            accountsPage = Page("Accounts", new AccountsPanel(this) { Dock = DockStyle.Fill });
            tabs.TabPages.AddRange(new[] { chatPage, messagesPage, newsPage, filesPage, transfersPage });
            tabs.SelectedIndexChanged += (s, e) => TabSelected();

            bannerBox = new PictureBox { Dock = DockStyle.Top, Height = 0, SizeMode = PictureBoxSizeMode.Zoom, Visible = false };

            connectPanel = new ConnectPanel(this) { Dock = DockStyle.Fill };

            Controls.Add(tabs);
            Controls.Add(bannerBox);
            Controls.Add(connectPanel);
            Controls.Add(status);
            Controls.Add(menu);
            ShowConnected(false);

            Session.StatusChanged += OnStatusChanged;
            Session.RoomsChanged += SyncRooms;
            Session.ConversationsChanged += UpdateTabTitles;
            Session.TransfersChanged += UpdateTabTitles;
            Session.TransferChanged += t => UpdateTabTitles();
            Session.Notification += n => BeginInvoke((Action)(() => ShowNotification(n)));
            AppSettings.Changed += ApplySettings;
            FormClosed += (s, e) =>
            {
                AppSettings.Changed -= ApplySettings;
                Session.Disconnect();
            };
        }

        private static TabPage Page(string title, Control content)
        {
            var page = new TabPage(title) { UseVisualStyleBackColor = true };
            page.Controls.Add(content);
            return page;
        }

        /// <summary>Session callbacks hop onto the UI thread through here.</summary>
        private void Post(Action action)
        {
            if (IsDisposed || !IsHandleCreated) return;
            try { BeginInvoke(action); }
            catch (InvalidOperationException) { }
        }

        private void ShowConnected(bool connected)
        {
            SuspendLayout();
            connectPanel.Visible = !connected;
            tabs.Visible = connected;
            disconnectItem.Enabled = connected;
            if (!connected) bannerBox.Visible = false;
            ResumeLayout();
        }

        private void OnStatusChanged()
        {
            bool connected = Session.Status == ConnectionStatus.Connected;
            if (connected != wasConnected)
            {
                wasConnected = connected;
                ShowConnected(connected);
                if (connected)
                {
                    tabs.SelectedTab = chatPage;
                    files.Reset();
                    publicChat.FocusInput();
                }
                else
                {
                    connectPanel.Reset();
                    foreach (var page in privatePages.Values.ToList()) { tabs.TabPages.Remove(page); page.Dispose(); }
                    privatePages.Clear();
                }
            }
            connectPanel.UpdateStatus();

            var info = Session.ServerInfo;
            Text = connected && info != null ? info.Name + " — Swirl" : "Swirl";
            statusLabel.Text = connected
                ? (info?.Description ?? "") + "   •   " + Session.Users.Count + " user" + (Session.Users.Count == 1 ? "" : "s") + " online   •   " + Session.Host
                : "Not connected";

            if (connected && Session.Banner != null && !bannerBox.Visible)
            {
                try
                {
                    var image = Image.FromStream(new MemoryStream(Session.Banner));
                    bannerBox.Image = image;
                    bannerBox.Height = Math.Min(Dpi.S(80), image.Height);
                    bannerBox.Visible = true;
                }
                catch (ArgumentException) { }
            }

            bool admin = Session.Privileges.Has(PrivilegeKey.EditAccounts);
            if (connected && admin && !tabs.TabPages.Contains(accountsPage)) tabs.TabPages.Add(accountsPage);
            if ((!connected || !admin) && tabs.TabPages.Contains(accountsPage)) tabs.TabPages.Remove(accountsPage);
            UpdateTabTitles();
        }

        /// <summary>Adds and removes tabs for private chats.</summary>
        private void SyncRooms()
        {
            var rooms = Session.PrivateRooms.ToList();
            foreach (var room in rooms)
            {
                if (privatePages.ContainsKey(room.Id)) continue;
                var panel = new ChatPanel(this, room.Id) { Dock = DockStyle.Fill };
                var page = Page("Private Chat", panel);
                privatePages[room.Id] = page;
                tabs.TabPages.Insert(1 + privatePages.Count - 1, page);
            }
            foreach (var id in privatePages.Keys.ToList())
            {
                if (rooms.Any(r => r.Id == id)) continue;
                var page = privatePages[id];
                privatePages.Remove(id);
                tabs.TabPages.Remove(page);
                page.Dispose();
            }
            UpdateTabTitles();
        }

        private static string WithCount(string title, int count) => count > 0 ? title + " (" + count + ")" : title;

        private void UpdateTabTitles()
        {
            var publicRoom = Session.PublicRoom;
            Retitle(chatPage, WithCount("Chat", publicRoom?.Unread ?? 0));
            Retitle(messagesPage, WithCount("Messages", Session.Conversations.Sum(c => c.Unread)));
            Retitle(transfersPage, WithCount("Transfers", Session.Transfers.Count(t => t.IsActive)));
            foreach (var pair in privatePages)
            {
                ChatRoom room;
                if (!Session.Rooms.TryGetValue(pair.Key, out room)) continue;
                var others = room.Users.Where(u => u.Id != Session.MyId).Select(u => u.Nick).ToList();
                Retitle(pair.Value, WithCount(others.Count > 0 ? string.Join(", ", others) : "Private Chat", room.Unread));
            }
        }

        private static void Retitle(TabPage page, string title)
        {
            if (page.Text != title) page.Text = title;
        }

        private void TabSelected()
        {
            var page = tabs.SelectedTab;
            Session.ActiveRoom = null;
            Session.ActiveConversation = null;
            if (page == chatPage)
            {
                Session.ActiveRoom = Wired.PublicChat;
                Session.MarkRoomRead(Wired.PublicChat);
                publicChat.FocusInput();
            }
            else if (page == messagesPage)
            {
                messages.Activated();
            }
            else
            {
                foreach (var pair in privatePages)
                {
                    if (pair.Value != page) continue;
                    Session.ActiveRoom = pair.Key;
                    Session.MarkRoomRead(pair.Key);
                    ((ChatPanel)page.Controls[0]).FocusInput();
                }
            }
            UpdateTabTitles();
        }

        // MARK: Actions used by the panels

        public void OpenConversation(uint userId)
        {
            Session.OpenConversation(userId);
            tabs.SelectedTab = messagesPage;
            messages.Select(userId);
        }

        public void ShowUserInfo(uint userId)
        {
            // Show the dialog after the session has finished handling the reply.
            Session.GetInfo(userId, info => BeginInvoke((Action)(() =>
            {
                using (var form = new UserInfoForm(this, info)) form.ShowDialog(this);
            })));
        }

        public void ShowTransfers() => tabs.SelectedTab = transfersPage;

        public void SelectRoom(uint id)
        {
            if (id == Wired.PublicChat) tabs.SelectedTab = chatPage;
            else
            {
                TabPage page;
                if (privatePages.TryGetValue(id, out page)) tabs.SelectedTab = page;
            }
        }

        public bool IsShowingConversation(uint userId)
        {
            return ContainsFocus && tabs.SelectedTab == messagesPage && messages.SelectedUser == userId;
        }

        private void ShowNotification(SessionNotification n)
        {
            if (IsDisposed) return;
            switch (n.Kind)
            {
                case NotificationKind.PrivateMessage:
                    if (!IsShowingConversation(n.UserId))
                    {
                        SystemSounds.Asterisk.Play();
                        if (!ContainsFocus) NativeMethods.Flash(this);
                    }
                    break;
                case NotificationKind.Broadcast:
                    NativeMethods.Flash(this);
                    MessageBox.Show(this, n.Text, "Broadcast from " + n.Nick, MessageBoxButtons.OK, MessageBoxIcon.Information);
                    break;
                case NotificationKind.Invitation:
                    {
                        NativeMethods.Flash(this);
                        var answer = MessageBox.Show(this, n.Nick + " invited you to a private chat. Join it?", "Private Chat Invitation",
                                                     MessageBoxButtons.YesNo, MessageBoxIcon.Question);
                        if (Session.Status != ConnectionStatus.Connected) break;
                        if (answer == DialogResult.Yes)
                        {
                            Session.Accept(n.Invitation);
                            SelectRoom(n.Invitation.Chat);
                        }
                        else Session.Decline(n.Invitation);
                        break;
                    }
                case NotificationKind.Error:
                    MessageBox.Show(this, n.Text, "Server Error", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    break;
                case NotificationKind.Kicked:
                    MessageBox.Show(this, "By " + n.Nick + (string.IsNullOrEmpty(n.Text) ? "." : ": " + n.Text),
                                    n.Banned ? "You were banned" : "You were kicked", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    break;
                case NotificationKind.Disconnected:
                    MessageBox.Show(this, string.IsNullOrEmpty(n.Text) ? "The server closed the connection." : n.Text,
                                    "Disconnected", MessageBoxButtons.OK, MessageBoxIcon.Information);
                    break;
            }
        }

        private void ShowSettings()
        {
            using (var form = new SettingsForm()) form.ShowDialog(this);
        }

        /// <summary>Settings edits apply to open connections straight away.</summary>
        private void ApplySettings()
        {
            Session.DownloadsFolder = AppSettings.DownloadsFolder;
            if (AppSettings.Nick != Session.Nick) Session.SetNick(AppSettings.Nick);
            if (AppSettings.Status != Session.StatusText) Session.SetStatus(AppSettings.Status);
            var icon = AppSettings.Icon;
            bool same = (icon == null && Session.Image == null) ||
                        (icon != null && Session.Image != null && icon.SequenceEqual(Session.Image));
            if (!same) Session.SetImage(icon);
        }

        private void ShowAbout()
        {
            var info = Session.ServerInfo;
            var text = "Swirl for Windows 1.0\nA Wired 1.1 client.\n\n" + WiredSession.ClientVersion;
            if (Session.Status == ConnectionStatus.Connected && info != null)
                text += "\n\nConnected to " + info.Name + "\n" + info.AppVersion + "\nProtocol " + info.ProtocolVersion +
                        "\n" + info.FilesCount + " files, " + Format.Bytes(info.FilesSize) +
                        "\nUp since " + Format.Date(info.StartTime);
            MessageBox.Show(this, text, "About Swirl", MessageBoxButtons.OK, MessageBoxIcon.Information);
        }
    }

    /// <summary>The address/login form shown until connected.</summary>
    internal sealed class ConnectPanel : UserControl
    {
        private readonly MainForm owner;
        private readonly TextBox address, login, password;
        private readonly Button connect, cancel;
        private readonly Label message;

        public ConnectPanel(MainForm owner)
        {
            this.owner = owner;
            var title = new Label
            {
                Text = "Connect to a Wired Server",
                Font = new Font(SystemFonts.MessageBoxFont.FontFamily, 14f, FontStyle.Bold),
                AutoSize = true,
                Anchor = AnchorStyles.None,
                Margin = new Padding(0, 0, 0, Dpi.S(14)),
            };
            address = new TextBox { Width = Dpi.S(260), Text = AppSettings.LastAddress };
            login = new TextBox { Width = Dpi.S(260), Text = AppSettings.LastLogin };
            password = new TextBox { Width = Dpi.S(260), UseSystemPasswordChar = true };
            connect = new Button { Text = "Connect", AutoSize = true, Anchor = AnchorStyles.Right };
            cancel = new Button { Text = "Cancel", AutoSize = true, Anchor = AnchorStyles.Right, Visible = false };
            message = new Label
            {
                AutoSize = true, ForeColor = Color.Firebrick, MaximumSize = new Size(Dpi.S(380), 0),
                Anchor = AnchorStyles.None, Margin = new Padding(0, Dpi.S(10), 0, 0),
            };
            var hint = new Label
            {
                Text = "Add \":port\" to the address if the server doesn't use port 2000.\nLeave login empty to sign in as guest.",
                AutoSize = true, ForeColor = SystemColors.GrayText, Anchor = AnchorStyles.None,
                Margin = new Padding(0, Dpi.S(16), 0, 0), TextAlign = ContentAlignment.MiddleCenter,
            };

            var grid = new TableLayoutPanel { AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, ColumnCount = 2, Anchor = AnchorStyles.None };
            grid.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            grid.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            grid.Controls.Add(Caption("Address:"), 0, 0);
            grid.Controls.Add(address, 1, 0);
            grid.Controls.Add(Caption("Login:"), 0, 1);
            grid.Controls.Add(login, 1, 1);
            grid.Controls.Add(Caption("Password:"), 0, 2);
            grid.Controls.Add(password, 1, 2);
            var buttons = new FlowLayoutPanel
            {
                AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, FlowDirection = FlowDirection.RightToLeft,
                WrapContents = false, Anchor = AnchorStyles.Right, Margin = new Padding(0, Dpi.S(8), 0, 0),
            };
            buttons.Controls.Add(connect);
            buttons.Controls.Add(cancel);
            grid.Controls.Add(buttons, 1, 3);

            var stack = new TableLayoutPanel { AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, ColumnCount = 1 };
            stack.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            stack.Controls.Add(title);
            stack.Controls.Add(grid);
            stack.Controls.Add(message);
            stack.Controls.Add(hint);
            Controls.Add(stack);

            // Keep the form block centred in the window.
            EventHandler center = (s, e) =>
            {
                stack.Location = new Point(Math.Max(0, (ClientSize.Width - stack.Width) / 2),
                                           Math.Max(0, (ClientSize.Height - stack.Height) / 2 - Dpi.S(20)));
            };
            Resize += center;
            stack.SizeChanged += center;

            connect.Click += (s, e) => Connect();
            cancel.Click += (s, e) => { owner.Session.Disconnect(); Reset(); };
            foreach (var box in new[] { address, login, password })
            {
                box.KeyDown += (s, e) =>
                {
                    if (e.KeyCode == Keys.Enter) { e.SuppressKeyPress = true; Connect(); }
                };
            }
            VisibleChanged += (s, e) => { if (Visible) BeginInvoke((Action)(() => (address.Text.Length == 0 ? address : password).Focus())); };
        }

        private static Label Caption(string text)
        {
            return new Label { Text = text, AutoSize = true, Anchor = AnchorStyles.Right, Margin = new Padding(0, Dpi.S(6), Dpi.S(6), 0) };
        }

        private void Connect()
        {
            var addr = address.Text.Trim();
            if (addr.Length == 0 || owner.Session.Status == ConnectionStatus.Connecting) return;
            AppSettings.LastAddress = addr;
            AppSettings.LastLogin = login.Text.Trim();
            AppSettings.Save();
            SetBusy(true);
            message.Text = "Connecting to " + addr + "…";
            message.ForeColor = SystemColors.GrayText;
            owner.Session.Connect(addr, login.Text.Trim(), password.Text, (ok, error) => SetBusy(false));
        }

        private void SetBusy(bool busy)
        {
            address.Enabled = login.Enabled = password.Enabled = connect.Enabled = !busy;
            cancel.Visible = busy;
        }

        public void Reset()
        {
            SetBusy(false);
            UpdateStatus();
        }

        public void UpdateStatus()
        {
            var s = owner.Session;
            if (s.Status == ConnectionStatus.Failed)
            {
                message.Text = s.FailureMessage;
                message.ForeColor = Color.Firebrick;
            }
            else if (s.Status == ConnectionStatus.Disconnected)
            {
                message.Text = "";
            }
        }
    }
}
