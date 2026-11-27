using QwkReader.Core.Text;

namespace QwkReader.Core.Packets;

/// <summary>A loaded QWK packet. MESSAGES.DAT stays in memory; bodies are decoded on demand.</summary>
public sealed class QwkPacket
{
    private static readonly HashSet<string> CoreFiles = new(StringComparer.OrdinalIgnoreCase)
        { "CONTROL.DAT", "MESSAGES.DAT", "DOOR.ID", "HEADERS.DAT", "TOREADER.EXT", "VOTING.DAT" };

    private readonly byte[] _messages;

    public string SourcePath { get; }
    public ControlDat Control { get; }
    public DoorId? Door { get; }
    public ToReaderExt? ToReader { get; }
    public IReadOnlyList<QwkConference> Conferences { get; }
    public IReadOnlyList<QwkMessage> Messages { get; }
    public IReadOnlyList<string> Warnings { get; }
    /// <summary>Bulletins, news, new-file lists and other readable extras.</summary>
    public IReadOnlyDictionary<string, byte[]> TextFiles { get; }
    public string BbsId { get; }

    /// <summary>Whether the BBS understands QWKE long To/From/Subject lines in replies.</summary>
    public bool SupportsQwke =>
        ToReader != null ||
        (Door?.Door ?? "").Contains("Synchronet", StringComparison.OrdinalIgnoreCase) ||
        (Door?.Door ?? "").Contains("Mystic", StringComparison.OrdinalIgnoreCase);

    /// <summary>The name replies should be sent from.</summary>
    public string UserName => ToReader?.Alias is { Length: > 0 } a ? a : Control.UserName;

    public static QwkPacket Load(string path) => new(path, PacketArchive.Read(path));

    private QwkPacket(string path, PacketFiles files)
    {
        SourcePath = path;
        var warnings = new List<string>(files.Warnings);

        var control = files.Get("CONTROL.DAT")
            ?? throw new InvalidDataException("CONTROL.DAT is missing, so this does not look like a QWK packet.");
        _messages = files.Get("MESSAGES.DAT")
            ?? throw new InvalidDataException("MESSAGES.DAT is missing from the packet.");

        Control = ControlDat.Parse(control);
        if (files.Get("DOOR.ID") is { } door) Door = DoorId.Parse(door);
        if (files.Get("TOREADER.EXT") is { } tr) ToReader = ToReaderExt.Parse(tr);

        BbsId = Control.BbsId.Length > 0
            ? Control.BbsId.ToUpperInvariant()
            : Path.GetFileNameWithoutExtension(path).ToUpperInvariant();

        var messages = MessageParser.Parse(_messages, isReply: false, warnings);

        var headers = files.Get("HEADERS.DAT") is { } hd ? HeadersDat.Parse(hd) : null;
        foreach (var m in messages)
        {
            if (headers != null && headers.TryGetValue(m.HeaderOffset, out var h)) ApplyHeaders(m, h);
            else ApplyQwkeLines(m);
        }
        Messages = messages;

        // Conference list from CONTROL.DAT, plus any conference messages use but it forgot.
        var confs = Control.Conferences.GroupBy(c => c.Number).Select(g => g.First()).ToList();
        var known = confs.Select(c => c.Number).ToHashSet();
        foreach (var n in messages.Select(m => m.Conference).Distinct().Where(n => !known.Contains(n)).Order())
            confs.Add(new QwkConference(n, $"Conference {n}"));
        Conferences = confs;

        TextFiles = files.Files
            .Where(f => !CoreFiles.Contains(f.Key) && !f.Key.EndsWith(".NDX", StringComparison.OrdinalIgnoreCase) && LooksLikeText(f.Value))
            .ToDictionary(f => f.Key, f => f.Value, StringComparer.OrdinalIgnoreCase);

        Warnings = warnings;
    }

    public byte[] GetRawBodyBytes(QwkMessage m) => _messages.AsSpan(m.BodyOffset, m.BodyLength).ToArray();

    /// <summary>The decoded body, including kludges and color codes.</summary>
    public string GetRawBody(QwkMessage m) => BodyText.Decode(_messages.AsSpan(m.BodyOffset, m.BodyLength), m.IsUtf8);

    public ParsedBody GetBody(QwkMessage m) => BodyParser.Parse(GetRawBody(m));

    public string ConferenceName(int number) =>
        Conferences.FirstOrDefault(c => c.Number == number)?.Name ?? $"Conference {number}";

    private static void ApplyHeaders(QwkMessage m, Dictionary<string, string> h)
    {
        if (h.TryGetValue("To", out var to) && to.Length > 0) m.To = to;
        if (h.TryGetValue("From", out var from) && from.Length > 0) m.From = from;
        if (h.TryGetValue("Subject", out var subj) && subj.Length > 0) m.Subject = subj;
        if (h.TryGetValue("Message-ID", out var id)) m.MessageId = id;
        if (h.TryGetValue("In-Reply-To", out var irt)) m.InReplyTo = irt;
        if (h.TryGetValue("Utf8", out var u)) m.IsUtf8 = u.StartsWith("t", StringComparison.OrdinalIgnoreCase) || u == "1";
    }

    private void ApplyQwkeLines(QwkMessage m)
    {
        // Only the first few lines matter (QWKE headers, leading MSGID/REPLY kludges);
        // decode a short prefix instead of the whole body.
        if (m.BodyLength == 0) return;
        byte first = _messages[m.BodyOffset];
        if (first is not ((byte)'T' or (byte)'F' or (byte)'S' or (byte)'@' or 0x01)) return;

        int len = Math.Min(m.BodyLength, 640);
        var head = BodyText.Decode(_messages.AsSpan(m.BodyOffset, len), m.IsUtf8);
        int lastNl = head.LastIndexOf('\n');
        if (len < m.BodyLength && lastNl > 0) head = head[..lastNl]; // drop a line cut in half
        var p = BodyParser.Parse(head);
        if (p.To != null) m.To = p.To;
        if (p.From != null) m.From = p.From;
        if (p.Subject != null) m.Subject = p.Subject;
        foreach (var (key, value) in p.Kludges)
        {
            if (key == "MSGID" && m.MessageId == null) m.MessageId = value.Trim();
            else if (key == "REPLY" && m.InReplyTo == null) m.InReplyTo = value.Trim();
        }
    }

    private static bool LooksLikeText(byte[] data)
    {
        int n = Math.Min(data.Length, 4096);
        for (int i = 0; i < n; i++) if (data[i] == 0) return false;
        return data.Length > 0;
    }
}
