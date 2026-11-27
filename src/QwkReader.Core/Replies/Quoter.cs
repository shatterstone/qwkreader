using System.Text;
using System.Text.RegularExpressions;

namespace QwkReader.Core.Replies;

/// <summary>Initials-style quoting (" BR> text"), as used by Blue Wave, SLMR and MultiMail.</summary>
public static partial class Quoter
{
    [GeneratedRegex(@"^\s{0,2}[A-Za-z0-9_\-]{0,4}>")]
    private static partial Regex AlreadyQuoted();

    public static string Initials(string name)
    {
        var words = name.Split(' ', StringSplitOptions.RemoveEmptyEntries)
                        .Where(w => char.IsLetterOrDigit(w[0])).ToArray();
        if (words.Length == 0) return "";
        if (words.Length == 1)
        {
            var w = words[0];
            return w.Length >= 2 ? $"{char.ToUpperInvariant(w[0])}{char.ToLowerInvariant(w[1])}" : w.ToUpperInvariant();
        }
        return $"{char.ToUpperInvariant(words[0][0])}{char.ToUpperInvariant(words[^1][0])}";
    }

    public static string ReSubject(string subject) =>
        subject.StartsWith("Re:", StringComparison.OrdinalIgnoreCase) ? subject : "Re: " + subject;

    /// <param name="plainBody">Message text with color codes and kludges already removed.</param>
    public static string Quote(string from, string to, string plainBody, int width = 79)
    {
        var ini = Initials(from);
        var prefix = $" {ini}> ";
        var sb = new StringBuilder();
        sb.Append($"-=> {from} wrote to {to} <=-\n\n");

        var lines = plainBody.Split('\n').ToList();
        // Leave out tear lines, origins and trailing blank lines.
        while (lines.Count > 0 && (lines[^1].Trim().Length == 0 || IsTrailer(lines[^1]))) lines.RemoveAt(lines.Count - 1);

        // Words pushed past the margin flow into the next line of the same paragraph,
        // so quoting doesn't leave a trail of one-word lines.
        string carry = "";
        void FlushCarry()
        {
            if (carry.Length == 0) return;
            foreach (var w in Wrap(carry, width - prefix.Length)) sb.Append(prefix).Append(w).Append('\n');
            carry = "";
        }

        foreach (var line in lines)
        {
            var l = line.TrimEnd();
            if (l.Length == 0) { FlushCarry(); sb.Append('\n'); continue; }
            if (AlreadyQuoted().IsMatch(l)) { FlushCarry(); sb.Append(l).Append('\n'); continue; }

            var text = carry.Length > 0 ? carry + " " + l.TrimStart() : l;
            carry = "";
            var pieces = Wrap(text, width - prefix.Length).ToList();
            for (int i = 0; i < pieces.Count - 1; i++) sb.Append(prefix).Append(pieces[i]).Append('\n');
            if (pieces.Count > 1) carry = pieces[^1];
            else sb.Append(prefix).Append(pieces[0]).Append('\n');
        }
        FlushCarry();
        return sb.ToString();
    }

    /// <summary>Hard-wraps long lines on word boundaries; quoted lines are left alone.</summary>
    public static string HardWrap(string text, int width = 79)
    {
        var sb = new StringBuilder();
        foreach (var raw in text.Replace("\r\n", "\n").Split('\n'))
        {
            var line = raw.TrimEnd();
            if (line.Length <= width || AlreadyQuoted().IsMatch(line)) { sb.Append(line).Append('\n'); continue; }
            foreach (var w in Wrap(line, width)) sb.Append(w).Append('\n');
        }
        return sb.ToString().TrimEnd('\n');
    }

    public static IEnumerable<string> Wrap(string line, int width)
    {
        width = Math.Max(width, 20);
        while (line.Length > width)
        {
            int cut = line.LastIndexOf(' ', width);
            if (cut <= 0) cut = width;
            yield return line[..cut].TrimEnd();
            line = line[cut..].TrimStart();
        }
        if (line.Length > 0) yield return line;
    }

    private static bool IsTrailer(string l) =>
        l.StartsWith("--- ") || l == "---" || l.StartsWith(" * Origin:") || l.StartsWith(" þ ") || l.StartsWith(" ■ ");
}
