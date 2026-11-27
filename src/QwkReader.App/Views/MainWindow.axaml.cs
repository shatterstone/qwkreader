using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Platform.Storage;
using QwkReader.App.ViewModels;

namespace QwkReader.App.Views;

public partial class MainWindow : Window, IUiServices
{
    public MainWindow()
    {
        InitializeComponent();
        Closing += (_, _) => (DataContext as MainViewModel)?.Shutdown();
    }

    private void OnMessageDoubleTapped(object? sender, TappedEventArgs e)
    {
        if (DataContext is not MainViewModel vm) return;
        if (vm.HasReplySelected) vm.EditReplyCommand.Execute(null);
        else if (vm.HasMessageSelected) vm.ReplyCommand.Execute(null);
    }

    private async Task<IStorageFolder?> Folder(string? dir) =>
        dir != null && Directory.Exists(dir) ? await StorageProvider.TryGetFolderFromPathAsync(dir) : null;

    public async Task<string?> PickPacketFileAsync(string? startDir)
    {
        var files = await StorageProvider.OpenFilePickerAsync(new FilePickerOpenOptions
        {
            Title = "Open QWK packet",
            AllowMultiple = false,
            SuggestedStartLocation = await Folder(startDir),
            FileTypeFilter =
            [
                new FilePickerFileType("QWK packets") { Patterns = ["*.qwk", "*.QWK", "*.qw?", "*.QW?", "*.zip", "*.ZIP"] },
                FilePickerFileTypes.All,
            ],
        });
        return files.Count > 0 ? files[0].TryGetLocalPath() : null;
    }

    public async Task<string?> PickFolderAsync(string? startDir)
    {
        var folders = await StorageProvider.OpenFolderPickerAsync(new FolderPickerOpenOptions
        {
            Title = "Open a folder containing an extracted QWK packet",
            AllowMultiple = false,
            SuggestedStartLocation = await Folder(startDir),
        });
        return folders.Count > 0 ? folders[0].TryGetLocalPath() : null;
    }

    public async Task<string?> PickTextFileAsync(string title, string? startDir)
    {
        var files = await StorageProvider.OpenFilePickerAsync(new FilePickerOpenOptions
        {
            Title = title,
            AllowMultiple = false,
            SuggestedStartLocation = await Folder(startDir),
        });
        return files.Count > 0 ? files[0].TryGetLocalPath() : null;
    }

    public async Task<string?> PickRepSaveAsync(string suggestedName, string? startDir)
    {
        var file = await StorageProvider.SaveFilePickerAsync(new FilePickerSaveOptions
        {
            Title = "Save reply packet",
            SuggestedFileName = suggestedName,
            DefaultExtension = "REP",
            SuggestedStartLocation = await Folder(startDir),
            FileTypeChoices = [new FilePickerFileType("QWK reply packet") { Patterns = ["*.rep", "*.REP"] }],
        });
        return file?.TryGetLocalPath();
    }

    public Task<bool> EditReplyAsync(ReplyViewModel vm) =>
        new ReplyWindow { DataContext = vm }.ShowDialog<bool>(this);

    public Task ShowMessageAsync(string title, string message) => Dialogs.Show(this, title, message, confirm: false);

    public Task<bool> ConfirmAsync(string title, string message) => Dialogs.Show(this, title, message, confirm: true);

    public Task<string?> PromptAsync(string title, string message, string initial) =>
        Dialogs.Prompt(this, title, message, initial);

    public async Task OpenWithSystemAsync(string path)
    {
        if (!await Launcher.LaunchFileInfoAsync(new FileInfo(path)))
            await ShowMessageAsync("Could not open file", $"No program is set up to open:\n{path}");
    }

    public void CloseApp() => Close();
}
