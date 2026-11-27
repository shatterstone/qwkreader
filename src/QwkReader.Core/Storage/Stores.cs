using System.Text.Json;
using QwkReader.Core.Packets;
using QwkReader.Core.Replies;

namespace QwkReader.Core.Storage;

internal static class JsonFile
{
    private static readonly JsonSerializerOptions Options = new() { WriteIndented = true };

    public static T? Load<T>(string path) where T : class
    {
        try { return File.Exists(path) ? JsonSerializer.Deserialize<T>(File.ReadAllText(path)) : null; }
        catch (JsonException) { return null; }
    }

    public static void Save<T>(string path, T value)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var tmp = path + ".tmp";
        File.WriteAllText(tmp, JsonSerializer.Serialize(value, Options));
        File.Move(tmp, path, overwrite: true);
    }

    public static string SafeName(string s)
    {
        var bad = Path.GetInvalidFileNameChars();
        var name = new string(s.Select(c => bad.Contains(c) ? '_' : c).ToArray());
        return name.Length == 0 ? "UNKNOWN" : name;
    }
}

/// <summary>Per-BBS read and marked flags, kept across packets.</summary>
public sealed class ReadStateStore
{
    private sealed class Model
    {
        public List<string> Read { get; set; } = new();
        public List<string> Marked { get; set; } = new();
    }

    private readonly string _path;
    private readonly HashSet<string> _read;
    private readonly HashSet<string> _marked;
    private bool _dirty;

    private ReadStateStore(string path, Model m)
    {
        _path = path;
        _read = new HashSet<string>(m.Read);
        _marked = new HashSet<string>(m.Marked);
    }

    public static ReadStateStore Open(string dir, string bbsId)
    {
        var path = Path.Combine(dir, JsonFile.SafeName(bbsId) + ".json");
        return new ReadStateStore(path, JsonFile.Load<Model>(path) ?? new Model());
    }

    private static string Key(QwkMessage m) => $"{m.Conference}:{m.Number}:{m.RawDate}";

    public bool IsRead(QwkMessage m) => _read.Contains(Key(m));
    public bool IsMarked(QwkMessage m) => _marked.Contains(Key(m));

    public void SetRead(QwkMessage m, bool value) => _dirty |= value ? _read.Add(Key(m)) : _read.Remove(Key(m));
    public void SetMarked(QwkMessage m, bool value) => _dirty |= value ? _marked.Add(Key(m)) : _marked.Remove(Key(m));

    public void Save()
    {
        if (!_dirty) return;
        JsonFile.Save(_path, new Model { Read = _read.ToList(), Marked = _marked.ToList() });
        _dirty = false;
    }
}

/// <summary>Replies written but not yet uploaded, per BBS. Saved on every change.</summary>
public sealed class ReplyStore
{
    private readonly string _path;
    public List<ReplyMessage> Items { get; }

    private ReplyStore(string path, List<ReplyMessage> items) { _path = path; Items = items; }

    public static ReplyStore Open(string dir, string bbsId)
    {
        var path = Path.Combine(dir, JsonFile.SafeName(bbsId) + ".json");
        return new ReplyStore(path, JsonFile.Load<List<ReplyMessage>>(path) ?? new());
    }

    public void AddOrUpdate(ReplyMessage r)
    {
        int i = Items.FindIndex(x => x.Id == r.Id);
        if (i >= 0) Items[i] = r; else Items.Add(r);
        Save();
    }

    public void Remove(Guid id) { Items.RemoveAll(x => x.Id == id); Save(); }
    public void Clear() { Items.Clear(); Save(); }
    private void Save() => JsonFile.Save(_path, Items);
}
