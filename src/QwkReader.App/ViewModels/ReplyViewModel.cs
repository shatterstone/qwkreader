using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using QwkReader.Core.Replies;

namespace QwkReader.App.ViewModels;

public sealed record ConferenceOption(int Number, string Name)
{
    public override string ToString() => $"{Number}: {Name}";
}

public partial class ReplyViewModel : ObservableObject
{
    private const int QwkFieldLength = 25;
    private readonly bool _qwke;
    private readonly Func<string?>? _tagline;
    private readonly Guid _id;
    private readonly DateTime? _created;
    private readonly int _replyTo;

    public ReplyViewModel(IReadOnlyList<ConferenceOption> conferences, int conference, string to, string subject,
                          bool isPrivate, int replyTo, string body, bool qwke, Func<string?>? tagline,
                          ReplyMessage? existing = null)
    {
        Conferences = conferences;
        _selectedConference = conferences.FirstOrDefault(c => c.Number == conference) ?? conferences.FirstOrDefault();
        _to = to;
        _subject = subject;
        _isPrivate = isPrivate;
        _body = body;
        _replyTo = replyTo;
        _qwke = qwke;
        _tagline = tagline;
        _id = existing?.Id ?? Guid.NewGuid();
        _created = existing?.Created;
        WindowTitle = existing != null ? "Edit Reply" : replyTo > 0 ? $"Reply to #{replyTo}" : "New Message";
    }

    public IReadOnlyList<ConferenceOption> Conferences { get; }
    public string WindowTitle { get; }
    public bool HasTaglines => _tagline != null;

    /// <summary>Where the cursor starts in the editor (above an auto-added tagline).</summary>
    public int InitialCaret { get; init; } = -1;

    [ObservableProperty] private ConferenceOption? _selectedConference;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(Warning))]
    private string _to;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(Warning))]
    private string _subject;

    [ObservableProperty] private bool _isPrivate;
    [ObservableProperty] private string _body;
    [ObservableProperty] private string _error = "";

    public string Warning =>
        !_qwke && (To.Length > QwkFieldLength || Subject.Length > QwkFieldLength)
            ? $"This BBS may not accept long headers: To and Subject will be cut to {QwkFieldLength} characters."
            : "";

    [RelayCommand]
    private void AddTagline()
    {
        if (_tagline?.Invoke() is not { } t) return;
        // Pressing it again swaps the tagline rather than stacking another one.
        var lines = Body.TrimEnd().Split('\n').ToList();
        if (lines.Count > 0 && lines[^1].TrimStart().StartsWith("... "))
        {
            lines[^1] = "... " + t;
            Body = string.Join('\n', lines) + "\n";
        }
        else Body = Body.TrimEnd() + "\n\n... " + t + "\n";
    }

    public string? Validate()
    {
        if (SelectedConference == null) return "Choose a conference.";
        if (string.IsNullOrWhiteSpace(To)) return "Enter who the message is to.";
        if (string.IsNullOrWhiteSpace(Body)) return "The message is empty.";
        return null;
    }

    public ReplyMessage ToReply(string from)
    {
        string Fit(string s) => _qwke || s.Length <= QwkFieldLength ? s.Trim() : s.Trim()[..QwkFieldLength];
        return new ReplyMessage
        {
            Id = _id,
            Conference = SelectedConference!.Number,
            To = Fit(To),
            From = from,
            Subject = Fit(Subject),
            IsPrivate = IsPrivate,
            ReplyTo = _replyTo,
            Created = _created ?? DateTime.Now,
            Body = Quoter.HardWrap(Body),
        };
    }
}
