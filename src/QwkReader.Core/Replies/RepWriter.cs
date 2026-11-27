using System.Buffers.Binary;
using System.Globalization;
using System.IO.Compression;
using System.Text;
using QwkReader.Core.Text;

namespace QwkReader.Core.Replies;

/// <summary>Builds BBSID.REP: a ZIP holding BBSID.MSG in QWK 128-byte block format.</summary>
public static class RepWriter
{
    private const int Block = 128;
    private const int FieldLen = 25;

    public static byte[] BuildMsg(string bbsId, IEnumerable<ReplyMessage> replies, bool qwke)
    {
        var ms = new MemoryStream();
        ms.Write(Pad(Cp437.Encode(bbsId.ToUpperInvariant()), Block));

        foreach (var r in replies)
        {
            var text = new StringBuilder();
            if (qwke)
            {
                if (r.To.Length > FieldLen) text.Append("To: ").Append(r.To).Append('\n');
                if (r.From.Length > FieldLen) text.Append("From: ").Append(r.From).Append('\n');
                if (r.Subject.Length > FieldLen) text.Append("Subject: ").Append(r.Subject).Append('\n');
            }
            text.Append(r.Body.Replace("\r\n", "\n").Replace('\r', '\n').TrimEnd('\n', ' '));

            var body = new List<byte>();
            foreach (var line in text.ToString().Split('\n'))
            {
                body.AddRange(Cp437.Encode(line.TrimEnd()));
                body.Add(0xE3);
            }
            var bodyBytes = Pad(body.ToArray(), Block);
            int blocks = bodyBytes.Length / Block + 1;

            var h = new byte[Block];
            Array.Fill(h, (byte)' ');
            h[0] = r.IsPrivate ? (byte)'*' : (byte)' ';
            Put(h, 1, 7, r.Conference.ToString(CultureInfo.InvariantCulture));
            Put(h, 8, 8, r.Created.ToString("MM-dd-yy", CultureInfo.InvariantCulture));
            Put(h, 16, 5, r.Created.ToString("HH:mm", CultureInfo.InvariantCulture));
            Put(h, 21, FieldLen, r.To);
            Put(h, 46, FieldLen, r.From);
            Put(h, 71, FieldLen, r.Subject);
            if (r.ReplyTo > 0) Put(h, 108, 8, r.ReplyTo.ToString(CultureInfo.InvariantCulture));
            Put(h, 116, 6, blocks.ToString(CultureInfo.InvariantCulture));
            h[122] = 0xE1;
            BinaryPrimitives.WriteUInt16LittleEndian(h.AsSpan(123), (ushort)r.Conference);
            h[125] = 0; h[126] = 0;
            h[127] = (byte)' ';

            ms.Write(h);
            ms.Write(bodyBytes);
        }
        return ms.ToArray();
    }

    /// <summary>Writes the .REP archive, replacing any existing file only once the new one is complete.</summary>
    public static void WriteRep(string path, string bbsId, IEnumerable<ReplyMessage> replies, bool qwke)
    {
        var msg = BuildMsg(bbsId, replies, qwke);
        var tmp = path + ".tmp";
        using (var fs = File.Create(tmp))
        using (var zip = new ZipArchive(fs, ZipArchiveMode.Create))
        {
            var entry = zip.CreateEntry(bbsId.ToUpperInvariant() + ".MSG", CompressionLevel.Optimal);
            using var es = entry.Open();
            es.Write(msg);
        }
        File.Move(tmp, path, overwrite: true);
    }

    private static void Put(byte[] h, int offset, int len, string value)
    {
        var b = Cp437.Encode(value);
        Array.Copy(b, 0, h, offset, Math.Min(b.Length, len));
    }

    private static byte[] Pad(byte[] data, int size)
    {
        int len = Math.Max(size, (data.Length + size - 1) / size * size);
        var r = new byte[len];
        Array.Fill(r, (byte)' ');
        data.CopyTo(r, 0);
        return r;
    }
}
