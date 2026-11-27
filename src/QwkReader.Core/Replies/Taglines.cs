using System.Text;
using System.Text.RegularExpressions;
using QwkReader.Core.Text;

namespace QwkReader.Core.Replies;

/// <summary>Finds the tagline at the end of a message.</summary>
public static partial class TaglineExtractor
{
    // "... Old programmers never die"   /   ".. text"
    [GeneratedRegex(@"^\s{0,3}\.{2,4}\s+(?<t>\S.*)$")]
    private static partial Regex DotsTagline();

    // " ■ SLMR 2.1a ■ text"  /  " þ OLX 2.1 TD þ text"  /  " * RM 1.3 * text"
    [GeneratedRegex(@"^\s{0,3}(?<m>[■þ*])\s+(?<reader>[^■þ*]{1,30}?)\s+\k<m>\s+(?<t>\S.*)$")]
    private static partial Regex ReaderTagline();

    [GeneratedRegex(@"^\s{0,2}[A-Za-z0-9_\-]{0,4}>")]
    private static partial Regex Quoted();

    private static readonly string[] NotTaglines =
        ["Synchronet", "Origin:", "Mystic", "Renegade", "WWIV", "Wildcat", "PCBoard", "BBBS", "Enigma", "telnet", "http://", "https://", "Continue reading"];

    /// <param name="plainBody">Body text with color codes and kludges removed.</param>
    public static string? Find(string plainBody)
    {
        var lines = plainBody.Split('\n');
        int end = lines.Length - 1;

        // Skip blank lines, tear lines, origins and BBS signature lines at the bottom.
        while (end >= 0 && IsTrailer(lines[end])) end--;

        // A tagline sits in the last few lines of the message itself.
        for (int i = end; i >= Math.Max(0, end - 4); i--)
        {
            var line = lines[i].TrimEnd();
            if (line.Length == 0 || Quoted().IsMatch(line)) continue;

            var m = DotsTagline().Match(line);
            if (!m.Success) m = ReaderTagline().Match(line);
            if (!m.Success) continue;

            // A long tagline can wrap onto the next line.
            var text = m.Groups["t"].Value.TrimEnd();
            if (i < end && lines[i + 1].Trim() is { Length: > 0 } next && !Quoted().IsMatch(lines[i + 1]) &&
                !DotsTagline().IsMatch(next) && text.Length + next.Length < 160)
                text += " " + next;

            if (Clean(text) is { } tag) return tag;
        }
        return null;
    }

    /// <summary>Tidies a tagline and rejects things that aren't one.</summary>
    public static string? Clean(string text)
    {
        var t = Regex.Replace(text.Trim(), @"\s{2,}", " ").Trim();
        if (t.Length is < 4 or > 160) return null;
        if (t.All(c => c is '.' or ' ' or '-' or '_' or '=')) return null;
        if (NotTaglines.Any(n => t.Contains(n, StringComparison.OrdinalIgnoreCase))) return null;
        return t;
    }

    private static bool IsTrailer(string raw)
    {
        var l = raw.Trim();
        return l.Length == 0 || l == "---" || l.StartsWith("--- ") || l.StartsWith("___ ") ||
               l.StartsWith("* Origin:") || l.StartsWith("SEEN-BY") ||
               ((l.StartsWith('■') || l.StartsWith('þ')) && l.Contains("Synchronet", StringComparison.OrdinalIgnoreCase)) ||
               l.StartsWith('(') && l.EndsWith(')') && !l.Contains(' ');
    }
}

/// <summary>A plain-text taglines file, one per line, with duplicate detection.</summary>
public sealed class TaglineStore
{
    private readonly List<string> _lines;
    private readonly HashSet<string> _keys;
    private readonly Random _random = new();

    public string Path { get; }
    public int Count => _lines.Count;
    public IReadOnlyList<string> All => _lines;

    private TaglineStore(string path, List<string> lines)
    {
        Path = path;
        _lines = lines;
        _keys = new HashSet<string>(lines.Select(Key));
    }

    public static TaglineStore Open(string path)
    {
        var lines = new List<string>();
        if (File.Exists(path))
        {
            var bytes = File.ReadAllBytes(path);
            string text;
            try { text = new UTF8Encoding(false, throwOnInvalidBytes: true).GetString(bytes); }
            catch (DecoderFallbackException) { text = Cp437.Decode(bytes); } // old DOS tagline files
            lines.AddRange(text.Replace("\r\n", "\n").Split('\n')
                               .Select(l => l.Trim().TrimEnd('\x1A'))
                               .Where(l => l.Length > 0));
        }
        return new TaglineStore(path, lines);
    }

    private static string Key(string s) =>
        Regex.Replace(s.Trim().TrimEnd('.', '!', '?', ' ').ToLowerInvariant(), @"\s+", " ");

    public bool Contains(string tagline) => _keys.Contains(Key(tagline));

    /// <summary>Adds new taglines and appends them to the file. Returns how many were new.</summary>
    public int Add(IEnumerable<string> taglines)
    {
        var added = new List<string>();
        foreach (var t in taglines)
        {
            var clean = t.Trim();
            if (clean.Length == 0 || !_keys.Add(Key(clean))) continue;
            _lines.Add(clean);
            added.Add(clean);
        }
        if (added.Count > 0)
        {
            Directory.CreateDirectory(System.IO.Path.GetDirectoryName(Path)!);
            var needsNewline = File.Exists(Path) && new FileInfo(Path).Length > 0 && !EndsWithNewline(Path);
            File.AppendAllText(Path, (needsNewline ? Environment.NewLine : "") +
                                     string.Join(Environment.NewLine, added) + Environment.NewLine);
        }
        return added.Count;
    }

    public bool Add(string tagline) => Add([tagline]) == 1;

    public string? Random() => _lines.Count == 0 ? null : _lines[_random.Next(_lines.Count)];

    private static bool EndsWithNewline(string path)
    {
        using var fs = File.OpenRead(path);
        fs.Seek(-1, SeekOrigin.End);
        return fs.ReadByte() == '\n';
    }
}
