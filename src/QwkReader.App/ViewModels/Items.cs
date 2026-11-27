using Avalonia;
using Avalonia.Media;
using CommunityToolkit.Mvvm.ComponentModel;
using QwkReader.Core.Packets;
using QwkReader.Core.Replies;

namespace QwkReader.App.ViewModels;

public enum ConferenceKind { Normal, Replies, Files }

public partial class ConferenceItem : ObservableObject
{
    public ConferenceItem(int number, string name, ConferenceKind kind)
    {
        Number = number; Name = name; Kind = kind;
    }

    public int Number { get; }
    public string Name { get; }
    public ConferenceKind Kind { get; }
    public string ToolTip => Kind == ConferenceKind.Normal ? $"Conference {Number}" : Name;
    public FontStyle Style => Kind == ConferenceKind.Normal ? FontStyle.Normal : FontStyle.Italic;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CountText))]
    private int _total;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CountText), nameof(Weight))]
    private int _unread;

    public string CountText => Kind == ConferenceKind.Normal && Unread > 0 ? $"{Unread} / {Total}" : Total.ToString();
    public FontWeight Weight => Unread > 0 ? FontWeight.Bold : FontWeight.Normal;
}

public enum ItemKind { Message, Reply, File }

public partial class MessageItem : ObservableObject
{
    public ItemKind Kind { get; private init; }
    public QwkMessage? Message { get; private init; }
    public ReplyMessage? Reply { get; private init; }
    public string? FileName { get; private init; }

    public string NumberText { get; private init; } = "";
    public string From { get; private init; } = "";
    public string To { get; private init; } = "";
    public string Subject { get; private init; } = "";
    public string DateText { get; private init; } = "";
    public Thickness Indent { get; private init; }
    public bool IsPersonal { get; private init; }
    public bool IsPrivate { get; private init; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(Weight))]
    private bool _isUnread;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(Flags))]
    private bool _isMarked;

    public FontWeight Weight => IsUnread ? FontWeight.Bold : FontWeight.Normal;

    /// <summary>✓ marked, P addressed to you, * private.</summary>
    public string Flags => (IsMarked ? "✓" : "") + (IsPersonal ? "P" : "") + (IsPrivate ? "*" : "");

    public static MessageItem ForMessage(QwkMessage m, int depth, bool unread, bool marked, bool personal) => new()
    {
        Kind = ItemKind.Message,
        Message = m,
        NumberText = m.Number.ToString(),
        From = m.From,
        To = m.To,
        Subject = m.Subject,
        DateText = m.Date?.ToString("yyyy-MM-dd HH:mm") ?? $"{m.RawDate} {m.RawTime}",
        Indent = new Thickness(depth * 14, 0, 0, 0),
        IsPersonal = personal,
        IsPrivate = m.IsPrivate,
        IsUnread = unread,
        IsMarked = marked,
    };

    public static MessageItem ForReply(ReplyMessage r, string conferenceName) => new()
    {
        Kind = ItemKind.Reply,
        Reply = r,
        NumberText = r.ReplyTo > 0 ? $"→{r.ReplyTo}" : "new",
        From = conferenceName,
        To = r.To,
        Subject = r.Subject,
        DateText = r.Created.ToString("yyyy-MM-dd HH:mm"),
        IsPrivate = r.IsPrivate,
    };

    public static MessageItem ForFile(string name, int size) => new()
    {
        Kind = ItemKind.File,
        FileName = name,
        NumberText = "",
        From = "",
        Subject = name,
        DateText = $"{size:N0} bytes",
    };
}
