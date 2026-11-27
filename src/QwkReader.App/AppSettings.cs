using System.Text.Json;

namespace QwkReader.App;

public static class AppPaths
{
    /// <summary>Set QWKREADER_HOME to keep settings, read flags and queued replies somewhere else.</summary>
    public static string Root =>
        Environment.GetEnvironmentVariable("QWKREADER_HOME") is { Length: > 0 } home
            ? home
            : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "QwkReader");

    public static string StateDir => Path.Combine(Root, "state");
    public static string ReplyDir => Path.Combine(Root, "replies");
}

public sealed class AppSettings
{
    public string? LastDirectory { get; set; }
    public string? ReplyDirectory { get; set; }
    /// <summary>Null means the default file in the settings folder.</summary>
    public string? TaglinesFile { get; set; }
    public bool AutoCollectTaglines { get; set; }
    public bool AutoAppendTagline { get; set; }

    public string TaglinesPath => TaglinesFile is { Length: > 0 } f ? f : Path.Combine(AppPaths.Root, "taglines.txt");
    public bool Threaded { get; set; } = true;
    public bool UseColors { get; set; } = true;
    public bool ShowEmptyConferences { get; set; }

    private static string FilePath => Path.Combine(AppPaths.Root, "settings.json");

    public static AppSettings Load()
    {
        try
        {
            if (File.Exists(FilePath))
                return JsonSerializer.Deserialize<AppSettings>(File.ReadAllText(FilePath)) ?? new();
        }
        catch (Exception ex) when (ex is JsonException or IOException) { }
        return new AppSettings();
    }

    public void Save()
    {
        try
        {
            Directory.CreateDirectory(AppPaths.Root);
            File.WriteAllText(FilePath, JsonSerializer.Serialize(this, new JsonSerializerOptions { WriteIndented = true }));
        }
        catch (IOException) { }
    }
}
