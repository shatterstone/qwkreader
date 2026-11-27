using System.Text;

namespace QwkReader.Core.Text;

/// <summary>A run of text in one color. Colors are CGA/DOS indexes 0-15.</summary>
public readonly record struct ColorSpan(string Text, byte Fore, byte Back);

/// <summary>
/// Interprets the color codes found in BBS messages: ANSI escape sequences, Synchronet
/// Ctrl-A codes, Mystic/Renegade pipe codes (|07) and PCBoard @X codes (@X1F).
/// </summary>
public static class ColorParser
{
    private static readonly byte[] AnsiToCga = { 0, 4, 2, 6, 1, 5, 3, 7 };

    public static string StripCodes(string text) =>
        string.Concat(Parse(text, useColor: false).Select(s => s.Text));

    public static List<ColorSpan> Parse(string text, bool useColor = true)
    {
        var spans = new List<ColorSpan>();
        var sb = new StringBuilder();
        int fg = 7, bg = 0;
        bool bold = false, reverse = false;
        byte curFore = 7, curBack = 0;

        void Flush()
        {
            if (sb.Length == 0) return;
            spans.Add(new ColorSpan(sb.ToString(), curFore, curBack));
            sb.Clear();
        }

        void Emit(char c)
        {
            byte f, b;
            if (!useColor) { f = 7; b = 0; }
            else if (reverse) { f = (byte)(bg & 15); b = (byte)(fg & 7); }
            else { f = (byte)((fg & 7) + (bold ? 8 : 0)); b = (byte)(bg & 15); }
            if (f == b && c != ' ' && c != '\n') f = (byte)(b == 0 ? 8 : 0); // never draw invisible text
            if (f != curFore || b != curBack) { Flush(); curFore = f; curBack = b; }
            sb.Append(c);
        }

        void Reset() { fg = 7; bg = 0; bold = false; reverse = false; }

        void ApplySgr(string pars)
        {
            if (pars.Length == 0) { Reset(); return; }
            foreach (var p in pars.Split(';'))
            {
                int v = int.TryParse(p, out var x) ? x : 0;
                switch (v)
                {
                    case 0: Reset(); break;
                    case 1: bold = true; break;
                    case 2: case 22: bold = false; break;
                    case 7: reverse = true; break;
                    case 27: reverse = false; break;
                    case >= 30 and <= 37: fg = AnsiToCga[v - 30]; break;
                    case 39: fg = 7; break;
                    case >= 40 and <= 47: bg = AnsiToCga[v - 40]; break;
                    case 49: bg = 0; break;
                    case >= 90 and <= 97: fg = AnsiToCga[v - 90]; bold = true; break;
                    case >= 100 and <= 107: bg = AnsiToCga[v - 100] + 8; break;
                }
            }
        }

        void ApplyCtrlA(char a)
        {
            switch (char.ToLowerInvariant(a))
            {
                case 'k': fg = AnsiToCga[0]; break;
                case 'r': fg = AnsiToCga[1]; break;
                case 'g': fg = AnsiToCga[2]; break;
                case 'y': fg = AnsiToCga[3]; break;
                case 'b': fg = AnsiToCga[4]; break;
                case 'm': fg = AnsiToCga[5]; break;
                case 'c': fg = AnsiToCga[6]; break;
                case 'w': fg = AnsiToCga[7]; break;
                case 'h': bold = true; break;
                case 'n': Reset(); break;
                case >= '0' and <= '7': bg = AnsiToCga[a - '0']; break;
            }
        }

        void ApplyPipe(int code)
        {
            if (code < 16) { fg = code & 7; bold = code >= 8; }
            else if (code < 24) bg = code - 16;
            else bg = code - 24;
        }

        int i = 0, n = text.Length;
        while (i < n)
        {
            char c = text[i];

            if (c == '\x1B')
            {
                if (i + 1 < n && text[i + 1] == '[')
                {
                    int j = i + 2;
                    while (j < n && (char.IsAsciiDigit(text[j]) || text[j] is ';' or '?' or '=')) j++;
                    if (j >= n) break;
                    char fin = text[j];
                    var pars = text.Substring(i + 2, j - (i + 2));
                    if (fin == 'm') ApplySgr(pars);
                    else if (fin == 'C')
                    {
                        int count = int.TryParse(pars, out var k) && k > 0 ? Math.Min(k, 255) : 1;
                        for (int s = 0; s < count; s++) Emit(' ');
                    }
                    i = j + 1;
                    continue;
                }
                i++;
                continue;
            }

            if (c == '\x01' && i + 1 < n) { ApplyCtrlA(text[i + 1]); i += 2; continue; }

            if (c == '|' && i + 2 < n && char.IsAsciiDigit(text[i + 1]) && char.IsAsciiDigit(text[i + 2]))
            {
                int code = (text[i + 1] - '0') * 10 + (text[i + 2] - '0');
                if (code < 32) { ApplyPipe(code); i += 3; continue; }
            }

            if (c == '@' && i + 3 < n && text[i + 1] == 'X' &&
                char.IsAsciiHexDigit(text[i + 2]) && char.IsAsciiHexDigit(text[i + 3]))
            {
                int b = Convert.ToInt32(text[i + 2].ToString(), 16);
                int f = Convert.ToInt32(text[i + 3].ToString(), 16);
                bg = b & 7; fg = f & 7; bold = f >= 8;
                i += 4;
                continue;
            }

            if (c == '\n' || c == '\t' || (c >= ' ' && c != '\x7F')) Emit(c);
            i++;
        }

        Flush();
        return spans;
    }
}
