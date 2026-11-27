using System.Globalization;
using QwkReader.Core.Text;

namespace QwkReader.Core.Packets;

public sealed record QwkConference(int Number, string Name);

/// <summary>CONTROL.DAT: who the BBS is, who the user is, and the conference list.</summary>
public sealed class ControlDat
{
    public string BbsName { get; private set; } = "";
    public string City { get; private set; } = "";
    public string Phone { get; private set; } = "";
    public string Sysop { get; private set; } = "";
    public string Serial { get; private set; } = "";
    public string BbsId { get; private set; } = "";
    public string PacketDate { get; private set; } = "";
    public string UserName { get; private set; } = "";
    public int TotalMessages { get; private set; }
    public List<QwkConference> Conferences { get; } = new();
    public string WelcomeFile { get; private set; } = "";
    public string NewsFile { get; private set; } = "";
    public string GoodbyeFile { get; private set; } = "";

    public static ControlDat Parse(byte[] data)
    {
        var lines = Cp437.Decode(data).Replace("\r\n", "\n").Replace('\r', '\n').Split('\n');
        string L(int i) => i < lines.Length ? lines[i].Trim().TrimEnd('\x1A') : "";

        var c = new ControlDat
        {
            BbsName = L(0), City = L(1), Phone = L(2), Sysop = L(3),
            PacketDate = L(5), UserName = L(6),
        };

        var idLine = L(4);
        int comma = idLine.IndexOf(',');
        if (comma >= 0) { c.Serial = idLine[..comma].Trim(); c.BbsId = idLine[(comma + 1)..].Trim(); }
        else c.BbsId = idLine;

        c.TotalMessages = int.TryParse(L(9), out var t) ? t : 0;

        int idx = 11;
        if (int.TryParse(L(10), out var highest))
        {
            for (int n = 0; n <= highest && idx + 1 < lines.Length; n++, idx += 2)
            {
                if (!int.TryParse(L(idx), NumberStyles.Integer, CultureInfo.InvariantCulture, out var num)) break;
                c.Conferences.Add(new QwkConference(num, L(idx + 1)));
            }
        }

        c.WelcomeFile = L(idx); c.NewsFile = L(idx + 1); c.GoodbyeFile = L(idx + 2);
        return c;
    }
}

/// <summary>DOOR.ID: which door made the packet and which control messages it accepts.</summary>
public sealed class DoorId
{
    public string Door { get; private set; } = "";
    public string Version { get; private set; } = "";
    public string System { get; private set; } = "";
    public string ControlName { get; private set; } = "";
    public HashSet<string> ControlTypes { get; } = new(StringComparer.OrdinalIgnoreCase);
    public bool MixedCase { get; private set; } = true;

    public static DoorId Parse(byte[] data)
    {
        var d = new DoorId();
        foreach (var raw in Cp437.Decode(data).Split('\n'))
        {
            var line = raw.Trim();
            int eq = line.IndexOf('=');
            if (eq < 0) continue;
            var key = line[..eq].Trim().ToUpperInvariant();
            var val = line[(eq + 1)..].Trim();
            switch (key)
            {
                case "DOOR": d.Door = val; break;
                case "VERSION": d.Version = val; break;
                case "SYSTEM": d.System = val; break;
                case "CONTROLNAME": d.ControlName = val; break;
                case "CONTROLTYPE": d.ControlTypes.Add(val); break;
                case "MIXEDCASE": d.MixedCase = val.StartsWith("Y", StringComparison.OrdinalIgnoreCase); break;
            }
        }
        return d;
    }
}

/// <summary>TOREADER.EXT (QWKE): the user's alias and per-conference flags.</summary>
public sealed class ToReaderExt
{
    public string? Alias { get; private set; }
    public Dictionary<int, string> AreaFlags { get; } = new();

    public static ToReaderExt Parse(byte[] data)
    {
        var t = new ToReaderExt();
        foreach (var raw in Cp437.Decode(data).Split('\n'))
        {
            var line = raw.Trim();
            if (line.StartsWith("ALIAS ", StringComparison.OrdinalIgnoreCase)) t.Alias = line[6..].Trim();
            else if (line.StartsWith("AREA ", StringComparison.OrdinalIgnoreCase))
            {
                var parts = line.Split(' ', StringSplitOptions.RemoveEmptyEntries);
                if (parts.Length >= 2 && int.TryParse(parts[1], out var n))
                    t.AreaFlags[n] = parts.Length >= 3 ? parts[2] : "";
            }
        }
        return t;
    }
}

/// <summary>
/// HEADERS.DAT (Synchronet): INI-style sections keyed by the hex byte offset of each
/// message header in MESSAGES.DAT, carrying full-length headers and threading IDs.
/// </summary>
public static class HeadersDat
{
    public static Dictionary<long, Dictionary<string, string>> Parse(byte[] data)
    {
        var result = new Dictionary<long, Dictionary<string, string>>();
        Dictionary<string, string>? current = null;
        foreach (var raw in System.Text.Encoding.UTF8.GetString(data).Split('\n'))
        {
            var line = raw.TrimEnd('\r');
            if (line.StartsWith('[') && line.EndsWith(']'))
            {
                current = null;
                if (long.TryParse(line[1..^1], NumberStyles.HexNumber, CultureInfo.InvariantCulture, out var off))
                    result[off] = current = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
                continue;
            }
            if (current == null) continue;
            int colon = line.IndexOf(':'), eq = line.IndexOf('=');
            int sep = colon < 0 ? eq : eq < 0 ? colon : Math.Min(colon, eq);
            if (sep <= 0) continue;
            current[line[..sep].Trim()] = line[(sep + 1)..].Trim();
        }
        return result;
    }
}
