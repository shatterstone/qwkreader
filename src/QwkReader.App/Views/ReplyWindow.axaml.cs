using Avalonia.Controls;
using Avalonia.Interactivity;
using QwkReader.App.ViewModels;

namespace QwkReader.App.Views;

public partial class ReplyWindow : Window
{
    public ReplyWindow()
    {
        InitializeComponent();
        Opened += (_, _) =>
        {
            BodyBox.Focus();
            int len = BodyBox.Text?.Length ?? 0;
            int caret = (DataContext as ReplyViewModel)?.InitialCaret ?? -1;
            BodyBox.CaretIndex = caret >= 0 && caret <= len ? caret : len;
        };
    }

    private void OnSave(object? sender, RoutedEventArgs e)
    {
        if (DataContext is not ReplyViewModel vm) return;
        if (vm.Validate() is { } error) { vm.Error = error; return; }
        Close(true);
    }

    private void OnCancel(object? sender, RoutedEventArgs e) => Close(false);
}
