using System.Buffers.Binary;
using QwkReader.Core.Text;

namespace QwkReader.Core.Packets;

/// <summary>
/// Reads MESSAGES.DAT (or a reply packet's BBSID.MSG): 128-byte blocks, block 0 is a
/// banner, then each message is one header block followed by its body blocks.
/// </summary>
public static class MessageParser
{
    public const int BlockSize = 128;

    public static List<QwkMessage> Parse(byte[] data, bool isReply, ICollection<string> warnings)
    {
        var list = new List<QwkMessage>();
        int o = BlockSize, deleted = 0, junk = 0;

        while (o + BlockSize <= data.Length)
        {
            var h = data.AsSpan(o, BlockSize);
            int blocks = ParseInt(h.Slice(116, 6));
            if (blocks < 1)
            {
                if (!IsBlank(h)) junk++;
                o += BlockSize;
                continue;
            }
            if (o + (long)blocks * BlockSize > data.Length)
            {
                warnings.Add($"The last message (offset {o}) is cut short; the packet may be truncated.");
                blocks = (data.Length - o) / BlockSize;
            }

            int number = ParseInt(h.Slice(1, 7));
            int conf = BinaryPrimitives.ReadUInt16LittleEndian(h.Slice(123, 2));
            if (isReply && number >= 0) conf = number; // replies carry the conference in the number field

            var rawDate = Field(h.Slice(8, 8));
            var rawTime = Field(h.Slice(16, 5));
            int replyTo = ParseInt(h.Slice(108, 8));

            var msg = new QwkMessage
            {
                Index = list.Count,
                Status = (char)h[0],
                Number = Math.Max(number, 0),
                Conference = conf,
                RawDate = rawDate,
                RawTime = rawTime,
                Date = ParseDate(rawDate, rawTime),
                To = Field(h.Slice(21, 25)),
                From = Field(h.Slice(46, 25)),
                Subject = Field(h.Slice(71, 25)),
                ReplyTo = Math.Max(replyTo, 0),
                Blocks = blocks,
                HeaderOffset = o,
                BodyOffset = o + BlockSize,
                BodyLength = (blocks - 1) * BlockSize,
            };

            if (h[122] == 0xE2) deleted++;
            else list.Add(msg);

            o += blocks * BlockSize;
        }

        if (deleted > 0) warnings.Add($"Skipped {deleted} message(s) marked as deleted.");
        if (junk > 0) warnings.Add($"Skipped {junk} unreadable header block(s).");
        return list;
    }

    private static string Field(ReadOnlySpan<byte> s) => Cp437.Decode(s).Trim(' ', '\0');

    private static bool IsBlank(ReadOnlySpan<byte> s)
    {
        foreach (var b in s) if (b != ' ' && b != 0) return false;
        return true;
    }

    /// <summary>Parses a space-padded ASCII number; returns -1 if there is none.</summary>
    internal static int ParseInt(ReadOnlySpan<byte> s)
    {
        int v = 0;
        bool any = false;
        foreach (var b in s)
        {
            if (b >= '0' && b <= '9')
            {
                if (v > 100_000_000) return -1;
                v = v * 10 + (b - '0');
                any = true;
            }
            else if (b == ' ' || b == 0) { if (any) break; }
            else return any ? v : -1;
        }
        return any ? v : -1;
    }

    /// <summary>QWK dates are MM-DD-YY; some doors (Mystic) write MM/DD/YY.</summary>
    public static DateTime? ParseDate(string date, string time)
    {
        var p = date.Split('-', '/', '.');
        if (p.Length != 3 || !int.TryParse(p[0], out var mon) || !int.TryParse(p[1], out var day) ||
            !int.TryParse(p[2], out var yr)) return null;
        if (p[2].Length <= 2) yr += yr < 70 ? 2000 : 1900;

        int hh = 0, mm = 0;
        var t = time.Split(':');
        if (t.Length >= 2) { int.TryParse(t[0], out hh); int.TryParse(t[1], out mm); }

        if (mon is < 1 or > 12 || day < 1 || day > DateTime.DaysInMonth(Math.Clamp(yr, 1, 9999), mon)) return null;
        if (hh is < 0 or > 23) hh = 0;
        if (mm is < 0 or > 59) mm = 0;
        return new DateTime(yr, mon, day, hh, mm, 0);
    }
}
