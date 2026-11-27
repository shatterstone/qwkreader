using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using QwkReader.Core.Packets;
using QwkReader.Core.Replies;
using QwkReader.Core.Storage;
using QwkReader.Core.Text;

namespace QwkReader.App.ViewModels;

public partial class MainViewModel : ObservableObject
{
    private readonly IUiServices _ui;
    private readonly AppSettings _settings;

    private QwkPacket? _packet;
    private ReadStateStore? _state;
    private ReplyStore? _replies;
    private Dictionary<int, List<QwkMessage>> _byConference = new();
    private readonly Dictionary<int, ConferenceItem> _conferenceItems = new();
    private ConferenceItem? _repliesItem;
    private TaglineStore? _taglineStore;

    private TaglineStore Taglines => _taglineStore ??= TaglineStore.Open(_settings.TaglinesPath);

    public MainViewModel(IUiServices ui)
    {
        _ui = ui;
        _settings = AppSettings.Load();
        _threaded = _settings.Threaded;
        _useColors = _settings.UseColors;
        _showEmptyConferences = _settings.ShowEmptyConferences;
        _autoCollectTaglines = _settings.AutoCollectTaglines;
        _autoAppendTagline = _settings.AutoAppendTagline;
    }

    public ObservableCollection<ConferenceItem> Conferences { get; } = new();

    [ObservableProperty] private ObservableCollection<MessageItem> _messages = new();
    [ObservableProperty] private ConferenceItem? _selectedConference;
    [ObservableProperty] private MessageItem? _selectedMessage;
    [ObservableProperty] private string _title = "QwkReader";
    [ObservableProperty] private string _status = "Open a QWK packet with File → Open Packet (Ctrl+O).";
    [ObservableProperty] private IReadOnlyList<ColorSpan>? _bodySpans;
    [ObservableProperty] private string _headerFrom = "";
    [ObservableProperty] private string _headerTo = "";
    [ObservableProperty] private string _headerSubject = "";
    [ObservableProperty] private string _headerDate = "";
    [ObservableProperty] private string _headerInfo = "";
    [ObservableProperty] private bool _threaded;
    [ObservableProperty] private bool _useColors;
    [ObservableProperty] private bool _showEmptyConferences;
    [ObservableProperty] private bool _showKludges;
    [ObservableProperty] private bool _autoCollectTaglines;
    [ObservableProperty] private bool _autoAppendTagline;

    partial void OnAutoCollectTaglinesChanged(bool value) { _settings.AutoCollectTaglines = value; _settings.Save(); }
    partial void OnAutoAppendTaglineChanged(bool value) { _settings.AutoAppendTagline = value; _settings.Save(); }

    [ObservableProperty]
    [NotifyCanExecuteChangedFor(nameof(ReplyCommand), nameof(NewMessageCommand), nameof(ExportRepliesCommand))]
    private bool _hasPacket;

    public bool HasReplySelected => SelectedMessage?.Kind == ItemKind.Reply;
    public bool HasMessageSelected => SelectedMessage?.Kind == ItemKind.Message;

    // ---------------------------------------------------------------- loading

    public async Task LoadPacketAsync(string path)
    {
        Status = $"Loading {Path.GetFileName(path)}…";
        try
        {
            var packet = await Task.Run(() => QwkPacket.Load(path));
            SetPacket(packet, path);
            if (packet.Warnings.Count > 0)
                await _ui.ShowMessageAsync("Packet opened with warnings", string.Join("\n\n", packet.Warnings));
        }
        catch (UnsupportedArchiveException ex)
        {
            Status = "Could not open the packet.";
            await _ui.ShowMessageAsync("Unsupported archive", ex.Message);
        }
        catch (Exception ex) when (ex is IOException or InvalidDataException or UnauthorizedAccessException)
        {
            Status = "Could not open the packet.";
            await _ui.ShowMessageAsync("Could not open packet", ex.Message);
        }
    }

    private void SetPacket(QwkPacket packet, string path)
    {
        _state?.Save();
        _packet = packet;
        _state = ReadStateStore.Open(AppPaths.StateDir, packet.BbsId);
        _replies = ReplyStore.Open(AppPaths.ReplyDir, packet.BbsId);
        _byConference = packet.Messages.GroupBy(m => m.Conference).ToDictionary(g => g.Key, g => g.ToList());
        HasPacket = true;

        _settings.LastDirectory = Directory.Exists(path) ? Path.GetDirectoryName(path.TrimEnd('\\', '/')) : Path.GetDirectoryName(path);
        _settings.Save();

        var c = packet.Control;
        Title = $"QwkReader — {c.BbsName} [{packet.BbsId}]";
        RebuildConferences();

        int unread = _conferenceItems.Values.Sum(i => i.Unread);
        Status = $"{packet.Messages.Count:N0} messages ({unread:N0} unread) in {_conferenceItems.Count} conferences · " +
                 $"user {packet.UserName} · {packet.Door?.Door ?? "unknown door"}";

        SelectedConference = Conferences.FirstOrDefault(i => i.Kind == ConferenceKind.Normal && i.Unread > 0)
                             ?? Conferences.FirstOrDefault(i => i.Kind == ConferenceKind.Normal);

        if (AutoCollectTaglines) _ = CollectTaglinesFrom(packet);
    }

    private void RebuildConferences()
    {
        var selected = SelectedConference;
        Conferences.Clear();
        _conferenceItems.Clear();
        if (_packet == null) return;

        _repliesItem = new ConferenceItem(-1, "Reply Queue", ConferenceKind.Replies) { Total = _replies!.Items.Count };
        Conferences.Add(_repliesItem);
        if (_packet.TextFiles.Count > 0)
            Conferences.Add(new ConferenceItem(-2, "Packet Files", ConferenceKind.Files) { Total = _packet.TextFiles.Count });

        foreach (var conf in _packet.Conferences)
        {
            _byConference.TryGetValue(conf.Number, out var list);
            int total = list?.Count ?? 0;
            if (total == 0 && !ShowEmptyConferences) continue;
            var item = new ConferenceItem(conf.Number, conf.Name, ConferenceKind.Normal)
            {
                Total = total,
                Unread = list?.Count(m => !_state!.IsRead(m)) ?? 0,
            };
            Conferences.Add(item);
            _conferenceItems[conf.Number] = item;
        }

        if (selected != null)
            SelectedConference = Conferences.FirstOrDefault(i => i.Kind == selected.Kind && i.Number == selected.Number);
    }

    private void LoadMessageList(object? keep = null)
    {
        var conf = SelectedConference;
        var items = new List<MessageItem>();
        if (conf != null && _packet != null)
        {
            switch (conf.Kind)
            {
                case ConferenceKind.Replies:
                    items.AddRange(_replies!.Items.Select(r => MessageItem.ForReply(r, _packet.ConferenceName(r.Conference))));
                    break;
                case ConferenceKind.Files:
                    items.AddRange(_packet.TextFiles.OrderBy(f => f.Key).Select(f => MessageItem.ForFile(f.Key, f.Value.Length)));
                    break;
                default:
                    if (_byConference.TryGetValue(conf.Number, out var list))
                    {
                        var ordered = Threaded ? MessageThreader.Thread(list) : list.Select(m => (m, 0)).ToList();
                        foreach (var (m, depth) in ordered)
                            items.Add(MessageItem.ForMessage(m, depth, !_state!.IsRead(m), _state.IsMarked(m), IsPersonal(m)));
                    }
                    break;
            }
        }

        Messages = new ObservableCollection<MessageItem>(items);
        SelectedMessage =
            (keep != null ? items.FirstOrDefault(i => ReferenceEquals(i.Message, keep) || ReferenceEquals(i.Reply, keep)) : null)
            ?? items.FirstOrDefault(i => i.IsUnread)
            ?? items.FirstOrDefault();
    }

    private bool IsPersonal(QwkMessage m) =>
        _packet != null &&
        (m.To.Equals(_packet.Control.UserName, StringComparison.OrdinalIgnoreCase) ||
         m.To.Equals(_packet.UserName, StringComparison.OrdinalIgnoreCase));

    // ---------------------------------------------------------------- display

    partial void OnSelectedConferenceChanged(ConferenceItem? value)
    {
        _state?.Save();
        LoadMessageList();
    }

    partial void OnSelectedMessageChanged(MessageItem? value)
    {
        OnPropertyChanged(nameof(HasReplySelected));
        OnPropertyChanged(nameof(HasMessageSelected));
        ReplyCommand.NotifyCanExecuteChanged();
        EditReplyCommand.NotifyCanExecuteChanged();
        DeleteReplyCommand.NotifyCanExecuteChanged();
        ShowItem(value, markRead: true);
    }

    partial void OnThreadedChanged(bool value)
    {
        _settings.Threaded = value; _settings.Save();
        LoadMessageList((object?)SelectedMessage?.Message ?? SelectedMessage?.Reply);
    }

    partial void OnUseColorsChanged(bool value)
    {
        _settings.UseColors = value; _settings.Save();
        ShowItem(SelectedMessage, markRead: false);
    }

    partial void OnShowKludgesChanged(bool value) => ShowItem(SelectedMessage, markRead: false);

    partial void OnShowEmptyConferencesChanged(bool value)
    {
        _settings.ShowEmptyConferences = value; _settings.Save();
        RebuildConferences();
    }

    private void ShowItem(MessageItem? item, bool markRead)
    {
        if (item == null || _packet == null)
        {
            BodySpans = null;
            HeaderFrom = HeaderTo = HeaderSubject = HeaderDate = HeaderInfo = "";
            return;
        }

        switch (item.Kind)
        {
            case ItemKind.Message:
            {
                var m = item.Message!;
                var body = _packet.GetBody(m);
                var spans = new List<ColorSpan>();
                if (ShowKludges && body.Kludges.Count > 0)
                {
                    foreach (var k in body.Kludges) spans.Add(new ColorSpan($"@{k.Key}: {k.Value}\n", 8, 0));
                    spans.Add(new ColorSpan("\n", 7, 0));
                }
                spans.AddRange(ColorParser.Parse(body.Text, UseColors));
                BodySpans = spans;

                HeaderFrom = m.From;
                HeaderTo = m.To;
                HeaderSubject = m.Subject;
                HeaderDate = m.Date?.ToString("ddd, d MMM yyyy  HH:mm") ?? $"{m.RawDate} {m.RawTime}";
                HeaderInfo = $"#{m.Number} in {_packet.ConferenceName(m.Conference)}" +
                             (m.ReplyTo > 0 ? $"  ·  reply to #{m.ReplyTo}" : "") +
                             (m.IsPrivate ? "  ·  private" : "");

                if (markRead && item.IsUnread)
                {
                    item.IsUnread = false;
                    _state!.SetRead(m, true);
                    if (_conferenceItems.TryGetValue(m.Conference, out var ci)) ci.Unread--;
                }
                break;
            }
            case ItemKind.Reply:
            {
                var r = item.Reply!;
                BodySpans = ColorParser.Parse(r.Body, useColor: false);
                HeaderFrom = r.From;
                HeaderTo = r.To;
                HeaderSubject = r.Subject;
                HeaderDate = r.Created.ToString("ddd, d MMM yyyy  HH:mm");
                HeaderInfo = $"Queued for {_packet.ConferenceName(r.Conference)}" +
                             (r.ReplyTo > 0 ? $"  ·  reply to #{r.ReplyTo}" : "") + (r.IsPrivate ? "  ·  private" : "") +
                             "  ·  not sent until you export a .REP";
                break;
            }
            case ItemKind.File:
            {
                BodySpans = ColorParser.Parse(BodyText.Decode(_packet.TextFiles[item.FileName!]), UseColors);
                HeaderFrom = HeaderTo = HeaderDate = "";
                HeaderSubject = item.FileName!;
                HeaderInfo = "File included in the packet";
                break;
            }
        }
    }

    // ---------------------------------------------------------------- commands

    [RelayCommand]
    private async Task OpenPacket()
    {
        var path = await _ui.PickPacketFileAsync(_settings.LastDirectory);
        if (path != null) await LoadPacketAsync(path);
    }

    [RelayCommand]
    private async Task OpenFolder()
    {
        var path = await _ui.PickFolderAsync(_settings.LastDirectory);
        if (path != null) await LoadPacketAsync(path);
    }

    [RelayCommand]
    private void NextUnread()
    {
        if (_packet == null) return;
        int start = SelectedMessage == null ? 0 : Messages.IndexOf(SelectedMessage) + 1;
        for (int i = start; i < Messages.Count; i++)
            if (Messages[i].IsUnread) { SelectedMessage = Messages[i]; return; }

        int ci = SelectedConference == null ? -1 : Conferences.IndexOf(SelectedConference);
        for (int k = 1; k <= Conferences.Count; k++)
        {
            var c = Conferences[((ci + k) % Conferences.Count + Conferences.Count) % Conferences.Count];
            if (c.Kind == ConferenceKind.Normal && c.Unread > 0) { SelectedConference = c; return; }
        }
        Status = "No more unread messages.";
    }

    [RelayCommand]
    private void MarkUnread()
    {
        if (SelectedMessage is not { Kind: ItemKind.Message, IsUnread: false } item) return;
        item.IsUnread = true;
        _state!.SetRead(item.Message!, false);
        if (_conferenceItems.TryGetValue(item.Message!.Conference, out var ci)) ci.Unread++;
    }

    [RelayCommand]
    private void ToggleMark()
    {
        if (SelectedMessage is not { Kind: ItemKind.Message } item) return;
        item.IsMarked = !item.IsMarked;
        _state!.SetMarked(item.Message!, item.IsMarked);
    }

    private bool CanReply() => HasPacket && SelectedMessage?.Kind == ItemKind.Message;

    [RelayCommand(CanExecute = nameof(CanReply))]
    private async Task Reply()
    {
        if (_packet == null || SelectedMessage?.Message is not { } m) return;
        var plain = ColorParser.StripCodes(_packet.GetBody(m).Text);
        var (body, caret) = StarterBody(Quoter.Quote(m.From, m.To, plain) + "\n");
        var vm = new ReplyViewModel(ConferenceOptions(), m.Conference,
            to: m.From, subject: Quoter.ReSubject(m.Subject), isPrivate: m.IsPrivate, replyTo: m.Number,
            body: body, qwke: _packet.SupportsQwke, tagline: TaglineProvider()) { InitialCaret = caret };
        await EditAndQueue(vm);
    }

    [RelayCommand(CanExecute = nameof(HasPacket))]
    private async Task NewMessage()
    {
        if (_packet == null) return;
        int conf = SelectedConference is { Kind: ConferenceKind.Normal } c ? c.Number
                 : _packet.Conferences.FirstOrDefault()?.Number ?? 0;
        var (body, caret) = StarterBody("");
        var vm = new ReplyViewModel(ConferenceOptions(), conf, to: "All", subject: "", isPrivate: false, replyTo: 0,
            body: body, qwke: _packet.SupportsQwke, tagline: TaglineProvider()) { InitialCaret = caret };
        await EditAndQueue(vm);
    }

    [RelayCommand(CanExecute = nameof(HasReplySelected))]
    private async Task EditReply()
    {
        if (_packet == null || SelectedMessage?.Reply is not { } r) return;
        var vm = new ReplyViewModel(ConferenceOptions(), r.Conference, r.To, r.Subject, r.IsPrivate, r.ReplyTo,
            r.Body, _packet.SupportsQwke, TaglineProvider(), existing: r);
        await EditAndQueue(vm);
    }

    [RelayCommand(CanExecute = nameof(HasReplySelected))]
    private async Task DeleteReply()
    {
        if (SelectedMessage?.Reply is not { } r) return;
        if (!await _ui.ConfirmAsync("Delete reply", $"Delete the queued reply \"{r.Subject}\" to {r.To}?")) return;
        _replies!.Remove(r.Id);
        RefreshReplies();
    }

    private async Task EditAndQueue(ReplyViewModel vm)
    {
        if (!await _ui.EditReplyAsync(vm)) return;
        var reply = vm.ToReply(_packet!.UserName);
        _replies!.AddOrUpdate(reply);
        RefreshReplies(reply);
        Status = $"Reply queued ({_replies.Items.Count} waiting). Use File → Export Replies to make the .REP packet.";
    }

    private void RefreshReplies(ReplyMessage? select = null)
    {
        if (_repliesItem != null) _repliesItem.Total = _replies!.Items.Count;
        if (SelectedConference?.Kind == ConferenceKind.Replies) LoadMessageList(select);
    }

    [RelayCommand(CanExecute = nameof(HasPacket))]
    private async Task ExportReplies()
    {
        if (_packet == null || _replies == null) return;
        if (_replies.Items.Count == 0)
        {
            await _ui.ShowMessageAsync("Export replies", "There are no queued replies for this BBS.");
            return;
        }

        var startDir = _settings.ReplyDirectory ?? _settings.LastDirectory;
        var path = await _ui.PickRepSaveAsync($"{_packet.BbsId}.REP", startDir);
        if (path == null) return;

        try
        {
            RepWriter.WriteRep(path, _packet.BbsId, _replies.Items, _packet.SupportsQwke);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            await _ui.ShowMessageAsync("Export failed", ex.Message);
            return;
        }

        _settings.ReplyDirectory = Path.GetDirectoryName(path);
        _settings.Save();
        int n = _replies.Items.Count;
        Status = $"Wrote {n} repl{(n == 1 ? "y" : "ies")} to {path}.";
        if (await _ui.ConfirmAsync("Replies exported",
                $"Wrote {n} repl{(n == 1 ? "y" : "ies")} to\n{path}\n\nUpload it to the BBS. Clear the reply queue now?"))
        {
            _replies.Clear();
            RefreshReplies();
        }
    }

    // ---------------------------------------------------------------- taglines

    [RelayCommand]
    private async Task ChooseTaglines()
    {
        var path = await _ui.PickTextFileAsync("Choose a taglines file (one per line)", Path.GetDirectoryName(_settings.TaglinesPath));
        if (path == null) return;
        _settings.TaglinesFile = path;
        _settings.Save();
        _taglineStore = null;
        Status = $"Taglines file: {path} ({Taglines.Count:N0} taglines)";
    }

    [RelayCommand]
    private async Task GrabTagline()
    {
        if (_packet == null || SelectedMessage?.Message is not { } m) return;
        var found = TaglineExtractor.Find(ColorParser.StripCodes(_packet.GetBody(m).Text));
        var message = found == null
            ? "No tagline was found in this message. Type or paste one to save it:"
            : Taglines.Contains(found)
                ? "This tagline is already in your file. Edit it to save a variant:"
                : "Save this tagline? You can edit it first.";

        var text = await _ui.PromptAsync("Grab tagline", message, found ?? "");
        if (string.IsNullOrWhiteSpace(text)) return;
        Status = Taglines.Add(text.Trim())
            ? $"Saved tagline. {Taglines.Count:N0} in {_settings.TaglinesPath}"
            : "That tagline is already in your file.";
    }

    [RelayCommand]
    private async Task CollectTaglines()
    {
        if (_packet != null) await CollectTaglinesFrom(_packet);
    }

    private async Task CollectTaglinesFrom(QwkPacket packet)
    {
        Status = "Collecting taglines…";
        var found = await Task.Run(() => packet.Messages
            .Select(m => TaglineExtractor.Find(ColorParser.StripCodes(packet.GetBody(m).Text)))
            .OfType<string>()
            .ToList());
        int added = Taglines.Add(found);
        Status = $"Found {found.Count:N0} taglines in {packet.BbsId}; {added:N0} new. " +
                 $"{Taglines.Count:N0} in {_settings.TaglinesPath}";
    }

    [RelayCommand]
    private async Task OpenTaglinesFile()
    {
        var path = _settings.TaglinesPath;
        if (!File.Exists(path))
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            File.WriteAllText(path, "");
        }
        await _ui.OpenWithSystemAsync(path);
    }

    /// <summary>The starting editor text, plus a random tagline when that option is on.</summary>
    private (string Body, int Caret) StarterBody(string text)
    {
        if (!AutoAppendTagline || Taglines.Random() is not { } tag) return (text, -1);
        int caret = text.Length;
        return (text + "\n\n... " + tag + "\n", caret);
    }

    [RelayCommand]
    private void Exit() => _ui.CloseApp();

    public void Shutdown()
    {
        _state?.Save();
        _settings.Save();
    }

    private List<ConferenceOption> ConferenceOptions() =>
        _packet!.Conferences.Select(c => new ConferenceOption(c.Number, c.Name)).ToList();

    private Func<string?>? TaglineProvider() => Taglines.Count == 0 ? null : () => Taglines.Random();
}
