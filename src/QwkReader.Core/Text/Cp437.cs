using System.Text;

namespace QwkReader.Core.Text;

/// <summary>IBM PC code page 437, the character set nearly every BBS packet uses.</summary>
public static class Cp437
{
    // 0x80-0xFF, sixteen per row.
    private const string High =
        "ÇüéâäàåçêëèïîìÄÅ" +
        "ÉæÆôöòûùÿÖÜ¢£¥₧ƒ" +
        "áíóúñÑªº¿⌐¬½¼¡«»" +
        "░▒▓│┤╡╢╖╕╣║╗╝╜╛┐" +
        "└┴┬├─┼╞╟╚╔╩╦╠═╬╧" +
        "╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀" +
        "αßΓπΣσµτΦΘΩδ∞φε∩" +
        "≡±≥≤⌠⌡÷≈°∙·√ⁿ²■ ";

    private static readonly char[] Map = new char[256];
    private static readonly Dictionary<char, byte> Reverse = new();

    static Cp437()
    {
        if (High.Length != 128) throw new InvalidOperationException("CP437 table is malformed.");
        for (int i = 0; i < 128; i++) Map[i] = (char)i;
        for (int i = 128; i < 256; i++) Map[i] = High[i - 128];
        for (int i = 0; i < 256; i++) Reverse.TryAdd(Map[i], (byte)i);

        // Common Unicode punctuation with no CP437 equivalent.
        Reverse.TryAdd('‘', (byte)'\''); Reverse.TryAdd('’', (byte)'\'');
        Reverse.TryAdd('“', (byte)'"');  Reverse.TryAdd('”', (byte)'"');
        Reverse.TryAdd('–', (byte)'-');  Reverse.TryAdd('—', (byte)'-');
        Reverse.TryAdd('•', 0xF9);       Reverse.TryAdd('µ', 0xE6);
    }

    public static char ToChar(byte b) => Map[b];

    public static string Decode(ReadOnlySpan<byte> bytes)
    {
        var sb = new StringBuilder(bytes.Length);
        foreach (var b in bytes) sb.Append(Map[b]);
        return sb.ToString();
    }

    public static byte[] Encode(string text)
    {
        var bytes = new List<byte>(text.Length);
        foreach (var c in text)
        {
            if (c == '…') { bytes.Add((byte)'.'); bytes.Add((byte)'.'); bytes.Add((byte)'.'); continue; }
            bytes.Add(Reverse.TryGetValue(c, out var b) ? b : (byte)'?');
        }
        return bytes.ToArray();
    }
}
