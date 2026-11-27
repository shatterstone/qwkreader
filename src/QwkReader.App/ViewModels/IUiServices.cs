namespace QwkReader.App.ViewModels;

/// <summary>Things the view model needs from the window: dialogs and pickers.</summary>
public interface IUiServices
{
    Task<string?> PickPacketFileAsync(string? startDir);
    Task<string?> PickFolderAsync(string? startDir);
    Task<string?> PickTextFileAsync(string title, string? startDir);
    Task<string?> PickRepSaveAsync(string suggestedName, string? startDir);
    Task<bool> EditReplyAsync(ReplyViewModel vm);
    Task ShowMessageAsync(string title, string message);
    Task<bool> ConfirmAsync(string title, string message);
    /// <summary>Asks for one line of text; null if cancelled.</summary>
    Task<string?> PromptAsync(string title, string message, string initial);
    Task OpenWithSystemAsync(string path);
    void CloseApp();
}
