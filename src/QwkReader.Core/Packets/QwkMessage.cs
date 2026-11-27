namespace QwkReader.Core.Packets;

public sealed class QwkMessage
{
    /// <summary>Position in the packet (0-based), i.e. the order the BBS sent it.</summary>
    public int Index { get; init; }
    public char Status { get; init; } = ' ';
    public int Number { get; init; }
    public int Conference { get; set; }
    public string RawDate { get; init; } = "";
    public string RawTime { get; init; } = "";
    public DateTime? Date { get; init; }
    public string To { get; set; } = "";
    public string From { get; set; } = "";
    public string Subject { get; set; } = "";
    /// <summary>The message number this replies to (0 if none).</summary>
    public int ReplyTo { get; init; }
    public int Blocks { get; init; }
    public int HeaderOffset { get; init; }
    public int BodyOffset { get; init; }
    public int BodyLength { get; init; }

    // From HEADERS.DAT when present.
    public string? MessageId { get; set; }
    public string? InReplyTo { get; set; }
    public bool IsUtf8 { get; set; }

    public bool IsPrivate => Status is '*' or '+' or '~' or '`' or '%' or '^' or '!' or '#';

    public override string ToString() => $"#{Number} [{Conference}] {From} -> {To}: {Subject}";
}
