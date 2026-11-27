using Avalonia;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Markup.Xaml;
using QwkReader.App.ViewModels;
using QwkReader.App.Views;

namespace QwkReader.App;

public partial class App : Application
{
    public override void Initialize() => AvaloniaXamlLoader.Load(this);

    public override void OnFrameworkInitializationCompleted()
    {
        if (ApplicationLifetime is IClassicDesktopStyleApplicationLifetime desktop)
        {
            var window = new MainWindow();
            var vm = new MainViewModel(window);
            window.DataContext = vm;
            desktop.MainWindow = window;

            if (desktop.Args is { Length: > 0 } args)
                window.Opened += async (_, _) => await vm.LoadPacketAsync(args[0]);
        }
        base.OnFrameworkInitializationCompleted();
    }
}
