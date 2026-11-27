using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Documents;
using Avalonia.Media;
using Avalonia.Media.Immutable;
using QwkReader.Core.Text;

namespace QwkReader.App.Controls;

/// <summary>A selectable text block that draws <see cref="ColorSpan"/>s in the 16 DOS colors.</summary>
public class AnsiTextBlock : SelectableTextBlock
{
    public static readonly StyledProperty<IReadOnlyList<ColorSpan>?> SpansProperty =
        AvaloniaProperty.Register<AnsiTextBlock, IReadOnlyList<ColorSpan>?>(nameof(Spans));

    public IReadOnlyList<ColorSpan>? Spans
    {
        get => GetValue(SpansProperty);
        set => SetValue(SpansProperty, value);
    }

    protected override Type StyleKeyOverride => typeof(SelectableTextBlock);

    public static readonly IBrush[] Palette =
    [
        Brush(0x00, 0x00, 0x00), Brush(0x00, 0x00, 0xAA), Brush(0x00, 0xAA, 0x00), Brush(0x00, 0xAA, 0xAA),
        Brush(0xAA, 0x00, 0x00), Brush(0xAA, 0x00, 0xAA), Brush(0xAA, 0x55, 0x00), Brush(0xAA, 0xAA, 0xAA),
        Brush(0x55, 0x55, 0x55), Brush(0x55, 0x55, 0xFF), Brush(0x55, 0xFF, 0x55), Brush(0x55, 0xFF, 0xFF),
        Brush(0xFF, 0x55, 0x55), Brush(0xFF, 0x55, 0xFF), Brush(0xFF, 0xFF, 0x55), Brush(0xFF, 0xFF, 0xFF),
    ];

    private static IBrush Brush(byte r, byte g, byte b) => new ImmutableSolidColorBrush(Color.FromRgb(r, g, b));

    protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs change)
    {
        base.OnPropertyChanged(change);
        if (change.Property == SpansProperty) Rebuild();
    }

    private void Rebuild()
    {
        var inlines = new InlineCollection();
        if (Spans != null)
        {
            foreach (var s in Spans)
            {
                var parts = s.Text.Split('\n');
                for (int i = 0; i < parts.Length; i++)
                {
                    if (i > 0) inlines.Add(new LineBreak());
                    if (parts[i].Length == 0) continue;
                    var run = new Run(parts[i]) { Foreground = Palette[s.Fore & 15] };
                    if (s.Back != 0) run.Background = Palette[s.Back & 15];
                    inlines.Add(run);
                }
            }
        }
        Inlines = inlines;
    }
}
