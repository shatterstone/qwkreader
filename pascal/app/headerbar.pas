{ THeaderBar: column headings for a TListView, drawn by QwkReader itself so they follow
  the light/dark theme on every platform. The list view's own header is hidden. }
unit HeaderBar;

{$mode delphi}{$H+}

interface

uses Classes, SysUtils, Controls, Graphics, ComCtrls;

type
  THeaderBar = class(TCustomControl)
  private
    FList: TListView;
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent; AList: TListView); reintroduce;
  end;

implementation

uses AppTheme;

constructor THeaderBar.Create(AOwner: TComponent; AList: TListView);
begin
  inherited Create(AOwner);
  FList := AList;
  Height := 24;
  Align := alTop;
  ControlStyle := ControlStyle + [csOpaque];
  FList.ShowColumnHeaders := False;
end;

procedure THeaderBar.Paint;
var
  I, X: Integer;
  R: TRect;
  TS: TTextStyle;
  Back, Fore, Line: TColor;
begin
  if DarkActive then
  begin
    Back := ThemeSurface; Fore := ThemeText; Line := ThemeBorder;
  end
  else
  begin
    Back := clBtnFace; Fore := clBtnText; Line := clBtnShadow;
  end;

  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := Back;
  Canvas.FillRect(ClientRect);
  Canvas.Pen.Color := Line;
  Canvas.Line(0, Height - 1, Width, Height - 1);

  Canvas.Font.Assign(Font);
  Canvas.Font.Color := Fore;
  TS := Canvas.TextStyle;
  TS.Layout := tlCenter;
  TS.SingleLine := True;
  TS.EndEllipsis := True;
  TS.Opaque := False;

  X := 0;
  for I := 0 to FList.Columns.Count - 1 do
  begin
    R := Rect(X, 0, X + FList.Columns[I].Width, Height - 1);
    Canvas.Pen.Color := Line;
    Canvas.Line(R.Right - 1, 4, R.Right - 1, Height - 5);
    Inc(R.Left, 6);
    Dec(R.Right, 6);
    Canvas.TextRect(R, R.Left, R.Top, FList.Columns[I].Caption, TS);
    Inc(X, FList.Columns[I].Width);
  end;
end;

end.
