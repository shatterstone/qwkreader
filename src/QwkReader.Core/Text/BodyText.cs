using System.Text;
using System.Text.RegularExpressions;

namespace QwkReader.Core.Text;

/// <summary>Turns raw QWK body bytes into text with '\n' line endings.</summary>
public static class BodyText
{
    /// <summary>
    /// QWK separates lines with 0xE3 (π in CP437), but some doors also use CR, LF or
    /// CR/LF, sometimes mixed with 0xE3. Pairs such as CR+LF, CR+0xE3 and 0xE3+LF count as one break.
    /// </summary>
    public static string Decode(ReadOnlySpan<byte> raw, bool utf8 = false)
    {
        int end = raw.Length;
        while (end > 0 && (raw[end - 1] == (byte)' ' || raw[end - 1] == 0)) end--;
        raw = raw[..end];

        var bytes = new List<byte>(raw.Length);
        var sb = utf8 ? null : new StringBuilder(raw.Length);
        int prev = 0; // 0 none, 1 CR, 2 E3

        for (int i = 0; i < raw.Length; i++)
        {
            byte b = raw[i];
            bool newline = false;
            if (b == 0x0D) { newline = true; prev = 1; }
            else if (b == 0x0A) { newline = prev == 0; prev = 0; if (!newline) continue; }
            else if (b == 0xE3 && !(utf8 && IsUtf8Lead3(raw, i)))
            {
                if (prev == 1) { prev = 2; continue; }
                newline = true; prev = 2;
            }
            else if (b == 0) { prev = 0; continue; }
            else prev = 0;

            if (utf8) bytes.Add(newline ? (byte)'\n' : b);
            else sb!.Append(newline ? '\n' : Cp437.ToChar(b));
        }

        var text = utf8 ? Encoding.UTF8.GetString(bytes.ToArray()) : sb!.ToString();
        return text.TrimEnd('\n', ' ');
    }

    private static bool IsUtf8Lead3(ReadOnlySpan<byte> s, int i) =>
        i + 2 < s.Length && (s[i + 1] & 0xC0) == 0x80 && (s[i + 2] & 0xC0) == 0x80;
}

public sealed class ParsedBody
{
    public string Text { get; set; } = "";
    public List<KeyValuePair<string, string>> Kludges { get; } = new();
    public string? To { get; set; }
    public string? From { get; set; }
    public string? Subject { get; set; }
}

/// <summary>Splits a decoded body into QWKE header lines, FidoNet-style kludges and visible text.</summary>
public static partial class BodyParser
{
    [GeneratedRegex(@"^\x01(?<k>[A-Z][A-Z0-9\-]+|Via)(?::\s?|\s)(?<v>.*)$")]
    private static partial Regex CtrlKludge();

    [GeneratedRegex(@"^@(?<k>[A-Z][A-Z0-9\-]+|Via):\s?(?<v>.*)$")]
    private static partial Regex AtKludge();

    private static readonly HashSet<string> KnownKludges = new(StringComparer.Ordinal)
        { "MSGID", "REPLY", "PID", "TID", "TZ", "TZUTC", "CHRS", "CHARSET", "INTL", "FMPT", "TOPT", "PATH", "Via", "FLAGS", "REPLYADDR", "REPLYTO" };

    public static ParsedBody Parse(string text)
    {
        var lines = text.Split('\n');
        var result = new ParsedBody();
        int i = 0;

        // QWKE: long To/From/Subject values sit at the very top of the body.
        while (i < lines.Length && i < 3)
        {
            var l = lines[i];
            if (TryHeader(l, "To:", out var v) && result.To == null) result.To = v;
            else if (TryHeader(l, "From:", out v) && result.From == null) result.From = v;
            else if (TryHeader(l, "Subject:", out v) && result.Subject == null) result.Subject = v;
            else break;
            i++;
        }

        // Mystic (and some others) write kludges as plain "@MSGID: ..." lines at the top.
        for (; i < lines.Length; i++)
        {
            var m = AtKludge().Match(lines[i]);
            if (!m.Success) break;
            result.Kludges.Add(new(m.Groups["k"].Value, m.Groups["v"].Value));
        }

        var body = new StringBuilder(text.Length);
        for (; i < lines.Length; i++)
        {
            var l = lines[i];
            var m = CtrlKludge().Match(l);
            if (!m.Success)
            {
                var at = AtKludge().Match(l);
                if (at.Success && KnownKludges.Contains(at.Groups["k"].Value)) m = at;
            }
            if (m.Success) { result.Kludges.Add(new(m.Groups["k"].Value, m.Groups["v"].Value)); continue; }
            if (l.StartsWith("SEEN-BY:", StringComparison.Ordinal)) { result.Kludges.Add(new("SEEN-BY", l[8..].Trim())); continue; }
            body.Append(l).Append('\n');
        }

        result.Text = body.ToString().TrimEnd('\n', ' ');
        return result;
    }

    private static bool TryHeader(string line, string key, out string value)
    {
        value = "";
        if (!line.StartsWith(key, StringComparison.Ordinal)) return false;
        value = line[key.Length..].Trim();
        return value.Length > 0;
    }
}
