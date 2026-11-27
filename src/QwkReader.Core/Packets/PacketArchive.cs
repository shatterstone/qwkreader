using System.Buffers.Binary;
using System.IO.Compression;
using QwkReader.Core.Text;

namespace QwkReader.Core.Packets;

public enum ArchiveKind { Unknown, Zip, Arj, Lzh, Rar, Arc, SevenZip, Zoo }

public sealed class UnsupportedArchiveException(ArchiveKind kind, string name)
    : Exception(kind == ArchiveKind.Unknown
        ? $"{name} is not a ZIP archive and its format is not recognised."
        : $"{name} is a {kind.ToString().ToUpperInvariant()} archive. QwkReader reads ZIP packets directly; " +
          "extract this one to a folder and use File → Open Folder.")
{
    public ArchiveKind Kind { get; } = kind;
}

/// <summary>The files inside a packet, keyed by name without case.</summary>
public sealed class PacketFiles
{
    public Dictionary<string, byte[]> Files { get; } = new(StringComparer.OrdinalIgnoreCase);
    public List<string> Warnings { get; } = new();
    public byte[]? Get(string name) => Files.TryGetValue(name, out var b) ? b : null;
}

public static class PacketArchive
{
    private const long MaxFileSize = 512L * 1024 * 1024;

    public static PacketFiles Read(string path)
    {
        if (Directory.Exists(path)) return ReadDirectory(path);
        return ReadBytes(File.ReadAllBytes(path), Path.GetFileName(path));
    }

    public static PacketFiles ReadDirectory(string dir)
    {
        var result = new PacketFiles();
        foreach (var f in Directory.EnumerateFiles(dir))
        {
            var info = new FileInfo(f);
            if (info.Length > MaxFileSize) { result.Warnings.Add($"Skipped {info.Name}: too large."); continue; }
            result.Files[info.Name] = File.ReadAllBytes(f);
        }
        return result;
    }

    public static PacketFiles ReadBytes(byte[] data, string displayName)
    {
        var kind = Detect(data);
        if (kind != ArchiveKind.Zip) throw new UnsupportedArchiveException(kind, displayName);

        var result = new PacketFiles();
        try
        {
            ReadZip(data, result);
        }
        catch (Exception ex) when (ex is InvalidDataException or IOException or ArgumentException)
        {
            // Damaged central directory (bad transfers, a packet written over an older one, ...).
            // Fall back to walking the local file headers, as PKUNZIP -& style recovery does.
            result.Files.Clear();
            result.Warnings.Add($"The ZIP directory in {displayName} is damaged ({ex.Message.TrimEnd('.')}). " +
                                "Files were recovered by scanning the archive; some content may be from an older packet.");
            ScanLocalHeaders(data, result);
            if (result.Files.Count == 0)
                throw new InvalidDataException($"{displayName}: the ZIP archive is damaged and no files could be recovered.", ex);
        }
        return result;
    }

    public static ArchiveKind Detect(ReadOnlySpan<byte> d)
    {
        if (d.Length >= 4 && d[0] == 'P' && d[1] == 'K' && d[2] is 3 or 5 or 7) return ArchiveKind.Zip;
        if (d.Length >= 2 && d[0] == 0x60 && d[1] == 0xEA) return ArchiveKind.Arj;
        if (d.Length >= 7 && d[2] == '-' && d[3] == 'l' && d[6] == '-') return ArchiveKind.Lzh;
        if (d.Length >= 4 && d[0] == 'R' && d[1] == 'a' && d[2] == 'r' && d[3] == '!') return ArchiveKind.Rar;
        if (d.Length >= 4 && d[0] == '7' && d[1] == 'z' && d[2] == 0xBC && d[3] == 0xAF) return ArchiveKind.SevenZip;
        if (d.Length >= 4 && d[0] == 'Z' && d[1] == 'O' && d[2] == 'O' && d[3] == ' ') return ArchiveKind.Zoo;
        if (d.Length >= 2 && d[0] == 0x1A && d[1] is > 0 and < 20) return ArchiveKind.Arc;
        return ArchiveKind.Unknown;
    }

    private static void ReadZip(byte[] data, PacketFiles result)
    {
        using var zip = new ZipArchive(new MemoryStream(data, writable: false), ZipArchiveMode.Read);
        foreach (var e in zip.Entries)
        {
            if (string.IsNullOrEmpty(e.Name)) continue; // directory entry
            if (e.Length > MaxFileSize) { result.Warnings.Add($"Skipped {e.Name}: too large."); continue; }
            using var s = e.Open();
            using var ms = new MemoryStream((int)e.Length);
            s.CopyTo(ms);
            result.Files.TryAdd(e.Name, ms.ToArray());
        }
    }

    private static ReadOnlySpan<byte> LocalSig => [0x50, 0x4B, 0x03, 0x04];

    private static void ScanLocalHeaders(byte[] data, PacketFiles result)
    {
        int pos = 0;
        while (pos <= data.Length - 30)
        {
            int rel = data.AsSpan(pos).IndexOf(LocalSig);
            if (rel < 0) break;
            int o = pos + rel;
            if (TryReadLocal(data, o, out var name, out var content, out int next))
            {
                if (name.Length > 0 && !result.Files.TryAdd(name, content))
                    result.Warnings.Add($"A second copy of {name} at offset {o} was ignored.");
                pos = Math.Max(next, o + 4);
            }
            else pos = o + 4;
        }
    }

    private static bool TryReadLocal(byte[] d, int o, out string name, out byte[] content, out int next)
    {
        name = ""; content = []; next = o + 4;
        if (o + 30 > d.Length) return false;
        var h = d.AsSpan(o);
        ushort flags = BinaryPrimitives.ReadUInt16LittleEndian(h[6..]);
        ushort method = BinaryPrimitives.ReadUInt16LittleEndian(h[8..]);
        uint csize = BinaryPrimitives.ReadUInt32LittleEndian(h[18..]);
        ushort nlen = BinaryPrimitives.ReadUInt16LittleEndian(h[26..]);
        ushort xlen = BinaryPrimitives.ReadUInt16LittleEndian(h[28..]);
        int start = o + 30 + nlen + xlen;
        if (start > d.Length || nlen == 0) return false;

        name = Path.GetFileName(Cp437.Decode(h.Slice(30, nlen)).Replace('\\', '/'));
        bool sizeUnknown = (flags & 0x08) != 0 && csize == 0;
        if (!sizeUnknown && start + (long)csize > d.Length) return false;

        try
        {
            if (method == 0)
            {
                if (sizeUnknown) return false;
                content = d.AsSpan(start, (int)csize).ToArray();
                next = start + (int)csize;
                return true;
            }
            if (method == 8)
            {
                int avail = sizeUnknown ? d.Length - start : (int)csize;
                using var input = new MemoryStream(d, start, avail, writable: false);
                using var inflate = new DeflateStream(input, CompressionMode.Decompress);
                using var output = new MemoryStream();
                inflate.CopyTo(output);
                content = output.ToArray();
                next = sizeUnknown ? start : start + (int)csize;
                return true;
            }
        }
        catch (InvalidDataException) { }
        return false;
    }
}
