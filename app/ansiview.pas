{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ TAnsiView: draws a message as a fixed grid of CP437 character cells in the 16 DOS
  colors, like a terminal. Block and shade characters are painted as solid rectangles
  so ANSI art has no gaps between cells. Optionally wraps long lines to the pane width,
  and can draw on a white background with darker versions of the pale DOS colors. }
unit AnsiView;

{$mode delphi}{$H+}

interface

uses
  Classes, SysUtils, Types, Controls, Graphics, StdCtrls, Forms, LCLType, QwkColors;

type
  TAnsiView = class(TCustomControl)
  private
    FSource: TCellLines;   // the message as given
    FLines: TCellLines;    // what is shown: FSource, or FSource wrapped to the pane
    FWordWrap, FLightPane: Boolean;
    FWrapCols: Integer;
    FTop, FLeft: Integer;
    FCellW, FCellH: Integer;
    FMaxCols: Integer;
    FVBar, FHBar: TScrollBar;
    FUpdatingBars: Boolean;
    procedure BarChanged(Sender: TObject);
    procedure Measure;
    procedure UpdateBars;
    function AreaWidth: Integer;
    function AreaHeight: Integer;
    procedure DrawCell(X, Y: Integer; const C: TCell);
    function WrapWidth: Integer;
    procedure Reflow;
    function FgColor(const C: TCell): TColor;
    function BgColor(const C: TCell): TColor;
    function PaneColor: TColor;
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure FontChanged(Sender: TObject); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetLines(const Lines: TCellLines);
    { Word wrap and white background, set before SetLines (or call SetLines again). }
    property WordWrap: Boolean read FWordWrap write FWordWrap;
    property LightPane: Boolean read FLightPane write FLightPane;
    procedure ScrollTo(Row: Integer);
    function VisibleRows: Integer;
    { Scrolls one page; returns False if already at the bottom. }
    function PageDown: Boolean;
    { The whole message as UTF-8 text, for the clipboard. }
    function PlainText: string;
  end;

const
  DosPalette: array[0..15] of TColor = (
    $000000, $AA0000, $00AA00, $AAAA00, $0000AA, $AA00AA, $0055AA, $AAAAAA,
    $555555, $FF5555, $55FF55, $FFFF55, $5555FF, $FF55FF, $55FFFF, $FFFFFF);
  { Note: TColor is $BBGGRR, so blue is $AA0000. }

  { Text colors on a white pane: the dark DOS colors as they are, the pale ones darkened
    (light gray and white become near-black, yellow dark gold, light cyan teal, ...). }
  LightPalette: array[0..15] of TColor = (
    $000000, $AA0000, $008000, $808000, $0000AA, $AA00AA, $0055AA, $262626,
    $707070, $D05020, $1E821E, $8C8000, $1E1EC8, $AA1EAA, $006E96, $000000);

{ Picks the first installed monospace font from a list (a real VGA font if present). }
procedure PickMonoFont(F: TFont);

implementation

uses QwkCp437;

const
  Pad = 8;

procedure PickMonoFont(F: TFont);
const
  Candidates: array[0..7] of string = ('Px437 IBM VGA 8x16', 'Px437 IBM VGA8', 'Cascadia Mono', 'Consolas',
    'DejaVu Sans Mono', 'Menlo', 'Liberation Mono', 'Courier New');
var
  N: string;
begin
  for N in Candidates do
    if Screen.Fonts.IndexOf(N) >= 0 then
    begin
      F.Name := N;
      if Pos('Px437', N) = 1 then F.Height := -16 else F.Size := 12;
      Exit;
    end;
  F.Name := 'Courier New';
  F.Size := 12;
end;

constructor TAnsiView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  TabStop := True;
  Color := clBlack;
  PickMonoFont(Font);

  FVBar := TScrollBar.Create(Self);
  FVBar.Kind := sbVertical;
  FVBar.Align := alRight;
  FVBar.Parent := Self;
  FVBar.OnChange := BarChanged;
  FVBar.TabStop := False;

  FHBar := TScrollBar.Create(Self);
  FHBar.Kind := sbHorizontal;
  FHBar.Align := alBottom;
  FHBar.Parent := Self;
  FHBar.OnChange := BarChanged;
  FHBar.TabStop := False;
  Measure;
end;

procedure TAnsiView.Measure;
var
  B: TBitmap;
begin
  B := TBitmap.Create;
  try
    B.Canvas.Font.Assign(Font);
    FCellW := B.Canvas.TextWidth('M');
    FCellH := B.Canvas.TextHeight('Mg');
  finally
    B.Free;
  end;
  if FCellW < 4 then FCellW := 8;
  if FCellH < 8 then FCellH := 16;
end;

procedure TAnsiView.FontChanged(Sender: TObject);
begin
  inherited;
  if FVBar = nil then Exit; // still being constructed
  Measure;
  UpdateBars;
  Invalidate;
end;

function TAnsiView.AreaWidth: Integer;
begin
  Result := ClientWidth;
  if FVBar.Visible then Dec(Result, FVBar.Width);
end;

function TAnsiView.AreaHeight: Integer;
begin
  Result := ClientHeight;
  if FHBar.Visible then Dec(Result, FHBar.Height);
end;

function TAnsiView.VisibleRows: Integer;
begin
  Result := (AreaHeight - Pad) div FCellH;
  if Result < 1 then Result := 1;
end;

procedure TAnsiView.UpdateBars;
var
  Cols: Integer;
begin
  if FUpdatingBars or (FVBar = nil) or (FHBar = nil) then Exit;
  FUpdatingBars := True;
  try
    FVBar.Visible := Length(FLines) > (ClientHeight - Pad) div FCellH;
    Cols := (AreaWidth - 2 * Pad) div FCellW;
    FHBar.Visible := FMaxCols > Cols;
    Cols := (AreaWidth - 2 * Pad) div FCellW;

    if FVBar.Visible then
    begin
      FVBar.Max := Length(FLines) - 1;
      FVBar.PageSize := VisibleRows;
      FVBar.LargeChange := VisibleRows - 1;
      if FTop > Length(FLines) - VisibleRows then FTop := Length(FLines) - VisibleRows;
      if FTop < 0 then FTop := 0;
      FVBar.Position := FTop;
    end
    else
      FTop := 0;

    if FHBar.Visible then
    begin
      FHBar.Max := FMaxCols;
      FHBar.PageSize := Cols;
      FHBar.LargeChange := Cols div 2;
      if FLeft > FMaxCols - Cols then FLeft := FMaxCols - Cols;
      if FLeft < 0 then FLeft := 0;
      FHBar.Position := FLeft;
    end
    else
      FLeft := 0;
  finally
    FUpdatingBars := False;
  end;
end;

procedure TAnsiView.SetLines(const Lines: TCellLines);
begin
  FSource := Lines;
  Reflow;
  FTop := 0;
  FLeft := 0;
  UpdateBars;
  Invalidate;
end;

{ Columns available for text, always leaving room for the vertical scrollbar so that
  wrapping does not change when the scrollbar appears. }
function TAnsiView.WrapWidth: Integer;
begin
  Result := (ClientWidth - FVBar.Width - 2 * Pad) div FCellW;
end;

{ Builds FLines from FSource: unchanged, or with long lines broken at the last space
  that fits (or mid-word if there is none). Colors stay with their characters. }
procedure TAnsiView.Reflow;
var
  I, Start, Cut, K, Cols, N: Integer;
  Line: TCellLine;
  Lines: TCellLines;

  procedure Add(const L: TCellLine);
  begin
    if N >= Length(Lines) then SetLength(Lines, N * 2 + 16);
    Lines[N] := L;
    Inc(N);
  end;

begin
  Cols := WrapWidth;
  FWrapCols := Cols;
  if not FWordWrap or (Cols < 20) then
    FLines := FSource
  else
  begin
    Lines := nil;
    N := 0;
    for I := 0 to High(FSource) do
    begin
      Line := FSource[I];
      if Length(Line) <= Cols then begin Add(Line); Continue; end;
      Start := 0;
      while Length(Line) - Start > Cols do
      begin
        Cut := -1;
        for K := Start + Cols downto Start + 1 do
          if Line[K].Ch = ' ' then begin Cut := K; Break; end;
        if Cut < 0 then Cut := Start + Cols;            // one long word: break it
        Add(Copy(Line, Start, Cut - Start));
        Start := Cut;
        while (Start < Length(Line)) and (Line[Start].Ch = ' ') do Inc(Start); // no leading spaces
      end;
      if Start < Length(Line) then Add(Copy(Line, Start, Length(Line) - Start));
    end;
    SetLength(Lines, N);
    FLines := Lines;
  end;
  FMaxCols := 0;
  for I := 0 to High(FLines) do
    if Length(FLines[I]) > FMaxCols then FMaxCols := Length(FLines[I]);
end;

function TAnsiView.PaneColor: TColor;
begin
  if FLightPane then Result := $FFFFFF else Result := clBlack;
end;

function TAnsiView.FgColor(const C: TCell): TColor;
begin
  if FLightPane and (C.Bg = 0) then Result := LightPalette[C.Fg and 15]
  else Result := DosPalette[C.Fg and 15];
end;

function TAnsiView.BgColor(const C: TCell): TColor;
begin
  if C.Bg = 0 then Result := PaneColor else Result := DosPalette[C.Bg and 15];
end;

procedure TAnsiView.ScrollTo(Row: Integer);
begin
  if Row > Length(FLines) - VisibleRows then Row := Length(FLines) - VisibleRows;
  if Row < 0 then Row := 0;
  if Row = FTop then Exit;
  FTop := Row;
  UpdateBars;
  Invalidate;
end;

function TAnsiView.PageDown: Boolean;
begin
  Result := FTop + VisibleRows < Length(FLines);
  if Result then ScrollTo(FTop + VisibleRows - 1);
end;

procedure TAnsiView.BarChanged(Sender: TObject);
begin
  if FUpdatingBars then Exit;
  FTop := FVBar.Position;
  FLeft := FHBar.Position;
  Invalidate;
end;

procedure TAnsiView.Resize;
begin
  inherited;
  if (FVBar <> nil) and FWordWrap and (WrapWidth <> FWrapCols) then Reflow;
  UpdateBars;
  Invalidate;
end;

function Blend(A, B: TColor; Percent: Integer): TColor;
var
  R, G, Bl: Integer;
begin
  R := ((A and $FF) * Percent + (B and $FF) * (100 - Percent)) div 100;
  G := (((A shr 8) and $FF) * Percent + ((B shr 8) and $FF) * (100 - Percent)) div 100;
  Bl := (((A shr 16) and $FF) * Percent + ((B shr 16) and $FF) * (100 - Percent)) div 100;
  Result := R or (G shl 8) or (Bl shl 16);
end;

procedure TAnsiView.DrawCell(X, Y: Integer; const C: TCell);
var
  Fg, Bg: TColor;
  W, H: Integer;
begin
  Fg := FgColor(C);
  Bg := BgColor(C);
  W := FCellW;
  H := FCellH;
  Canvas.Brush.Style := bsSolid;
  case Ord(C.Ch) of
    $DB: begin Canvas.Brush.Color := Fg; Canvas.FillRect(X, Y, X + W, Y + H); Exit; end;           // full block
    $DC: begin Canvas.Brush.Color := Bg; Canvas.FillRect(X, Y, X + W, Y + H div 2);                 // lower half
               Canvas.Brush.Color := Fg; Canvas.FillRect(X, Y + H div 2, X + W, Y + H); Exit; end;
    $DF: begin Canvas.Brush.Color := Fg; Canvas.FillRect(X, Y, X + W, Y + H div 2);                 // upper half
               Canvas.Brush.Color := Bg; Canvas.FillRect(X, Y + H div 2, X + W, Y + H); Exit; end;
    $DD: begin Canvas.Brush.Color := Fg; Canvas.FillRect(X, Y, X + W div 2, Y + H);                 // left half
               Canvas.Brush.Color := Bg; Canvas.FillRect(X + W div 2, Y, X + W, Y + H); Exit; end;
    $DE: begin Canvas.Brush.Color := Bg; Canvas.FillRect(X, Y, X + W div 2, Y + H);                 // right half
               Canvas.Brush.Color := Fg; Canvas.FillRect(X + W div 2, Y, X + W, Y + H); Exit; end;
    $B0: begin Canvas.Brush.Color := Blend(Fg, Bg, 25); Canvas.FillRect(X, Y, X + W, Y + H); Exit; end;  // shades
    $B1: begin Canvas.Brush.Color := Blend(Fg, Bg, 50); Canvas.FillRect(X, Y, X + W, Y + H); Exit; end;
    $B2: begin Canvas.Brush.Color := Blend(Fg, Bg, 75); Canvas.FillRect(X, Y, X + W, Y + H); Exit; end;
  end;
  if C.Bg <> 0 then
  begin
    Canvas.Brush.Color := Bg;
    Canvas.FillRect(X, Y, X + W, Y + H);
  end;
  if C.Ch <> ' ' then
  begin
    Canvas.Brush.Style := bsClear;
    Canvas.Font.Color := Fg;
    Canvas.TextOut(X, Y, Cp437CharToUtf8(Ord(C.Ch)));
  end;
end;

procedure TAnsiView.Paint;
var
  R, Col, LineNo, Rows, Cols, X, Y, Start, I: Integer;
  Line: TCellLine;
  Run: string;
  RunFg, RunBg: Byte;
begin
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := PaneColor;
  Canvas.FillRect(0, 0, AreaWidth, AreaHeight);
  Canvas.Font.Assign(Font);

  Rows := VisibleRows + 1;
  Cols := (AreaWidth - Pad) div FCellW + 1;
  for R := 0 to Rows - 1 do
  begin
    LineNo := FTop + R;
    if LineNo > High(FLines) then Break;
    Line := FLines[LineNo];
    Y := Pad div 2 + R * FCellH;
    Col := FLeft;
    while (Col < Length(Line)) and (Col - FLeft < Cols) do
    begin
      X := Pad + (Col - FLeft) * FCellW;
      // Plain ASCII on the pane background is drawn in runs; everything else cell by cell.
      if (Ord(Line[Col].Ch) < 128) and (Line[Col].Bg = 0) then
      begin
        Start := Col;
        RunFg := Line[Col].Fg;
        RunBg := Line[Col].Bg;
        Run := '';
        while (Col < Length(Line)) and (Col - FLeft < Cols) and (Ord(Line[Col].Ch) < 128) and
              (Line[Col].Fg = RunFg) and (Line[Col].Bg = RunBg) do
        begin
          Run := Run + Line[Col].Ch;
          Inc(Col);
        end;
        if Trim(Run) <> '' then
        begin
          Canvas.Brush.Style := bsClear;
          Canvas.Font.Color := FgColor(Line[Start]);
          // draw char by char if the font is not exactly monospaced at this size
          if Canvas.TextWidth(Run) = Length(Run) * FCellW then
            Canvas.TextOut(X, Y, Run)
          else
            for I := 1 to Length(Run) do
              if Run[I] <> ' ' then Canvas.TextOut(Pad + (Start + I - 1 - FLeft) * FCellW, Y, Run[I]);
        end;
      end
      else
      begin
        DrawCell(X, Y, Line[Col]);
        Inc(Col);
      end;
    end;
  end;
end;

function TAnsiView.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  ScrollTo(FTop - (WheelDelta div 120) * 3);
  Result := True;
end;

procedure TAnsiView.KeyDown(var Key: Word; Shift: TShiftState);
begin
  case Key of
    VK_UP: ScrollTo(FTop - 1);
    VK_DOWN: ScrollTo(FTop + 1);
    VK_PRIOR: ScrollTo(FTop - VisibleRows + 1);
    VK_NEXT: ScrollTo(FTop + VisibleRows - 1);
    VK_HOME: ScrollTo(0);
    VK_END: ScrollTo(Length(FLines));
    VK_LEFT: begin FLeft := FLeft - 8; UpdateBars; Invalidate; end;
    VK_RIGHT: begin FLeft := FLeft + 8; UpdateBars; Invalidate; end;
  else
    inherited KeyDown(Key, Shift);
    Exit;
  end;
  Key := 0;
end;

procedure TAnsiView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if CanFocus then SetFocus;
end;

function TAnsiView.PlainText: string;
var
  I, J: Integer;
  S: string;
begin
  Result := '';
  for I := 0 to High(FSource) do  // the original lines, not the wrapped ones
  begin
    S := '';
    for J := 0 to High(FSource[I]) do S := S + FSource[I][J].Ch;
    Result := Result + Cp437ToUtf8(TrimRight(S)) + LineEnding;
  end;
end;

end.
