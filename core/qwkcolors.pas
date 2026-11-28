{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ Interprets the color codes found in BBS messages - ANSI escape sequences, Synchronet
  Ctrl-A codes, Mystic/Renegade pipe codes (|07) and PCBoard @X codes (@X1F) - and lays
  the text out as a grid of character cells, as a terminal would. Colors are the 16
  DOS/CGA indexes. }
unit QwkColors;

{$mode delphi}{$H+}

interface

uses SysUtils;

type
  TCell = packed record
    Ch: Char;   // CP437
    Fg, Bg: Byte;
  end;
  TCellLine = array of TCell;
  TCellLines = array of TCellLine;

function RenderCells(const Text: string; UseColor: Boolean): TCellLines;
{ Removes color codes; returns plain CP437 text with #10 line breaks. }
function StripCodes(const Text: string): string;
{ Appends a line of plain text in one color (used for kludge lines). }
procedure AddPlainLine(var Lines: TCellLines; const S: string; Fg: Byte);
type
  { How a message should be laid out:
    mlText  - ordinary text: wrapped to the pane, follows the light/dark theme;
    mlTable - framed or tabular (box-drawing lines): not wrapped, follows the theme;
    mlArt   - ANSI art or a drawn screen (cursor positioning, background colors,
              solid/shade blocks): not wrapped, always on a black background. }
  TMessageLayout = (mlText, mlTable, mlArt);

{ Classifies a message (CP437, may contain color codes) by its layout. }
function ClassifyLayout(const Text: string): TMessageLayout;

implementation

const
  AnsiToCga: array[0..7] of Byte = (0, 4, 2, 6, 1, 5, 3, 7);

type
  TRenderer = record
    Lines: TCellLines;
    LineCount: Integer;
    Cur: TCellLine;
    CurLen: Integer;
    Fg, Bg: Integer;
    Bold, Reverse, UseColor: Boolean;
    procedure Init(AUseColor: Boolean);
    procedure Reset;
    procedure Emit(C: Char);
    procedure NewLine;
    function Finish: TCellLines;
    procedure ApplySgr(const Pars: string);
    procedure ApplyCtrlA(A: Char);
    procedure ApplyPipe(Code: Integer);
  end;

procedure TRenderer.Init(AUseColor: Boolean);
begin
  UseColor := AUseColor;
  SetLength(Lines, 64);
  LineCount := 0;
  SetLength(Cur, 100);
  CurLen := 0;
  Reset;
end;

procedure TRenderer.Reset;
begin
  Fg := 7; Bg := 0; Bold := False; Reverse := False;
end;

procedure TRenderer.Emit(C: Char);
var
  F, B: Byte;
begin
  if not UseColor then begin F := 7; B := 0; end
  else if Reverse then begin F := Bg and 15; B := Fg and 7; end
  else begin F := (Fg and 7) + Ord(Bold) * 8; B := Bg and 15; end;
  if (F = B) and (C <> ' ') then
    if B = 0 then F := 8 else F := 0; // never draw invisible text
  if CurLen >= Length(Cur) then SetLength(Cur, Length(Cur) * 2);
  Cur[CurLen].Ch := C;
  Cur[CurLen].Fg := F;
  Cur[CurLen].Bg := B;
  Inc(CurLen);
end;

procedure TRenderer.NewLine;
begin
  if LineCount >= Length(Lines) then SetLength(Lines, Length(Lines) * 2);
  Lines[LineCount] := Copy(Cur, 0, CurLen);
  Inc(LineCount);
  CurLen := 0;
end;

function TRenderer.Finish: TCellLines;
begin
  NewLine;
  SetLength(Lines, LineCount);
  Result := Lines;
end;

procedure TRenderer.ApplySgr(const Pars: string);
var
  Parts: TStringArray;
  P: string;
  V: Integer;
begin
  if Pars = '' then begin Reset; Exit; end;
  Parts := Pars.Split([';']);
  for P in Parts do
  begin
    V := StrToIntDef(P, 0);
    case V of
      0: Reset;
      1: Bold := True;
      2, 22: Bold := False;
      7: Reverse := True;
      27: Reverse := False;
      30..37: Fg := AnsiToCga[V - 30];
      39: Fg := 7;
      40..47: Bg := AnsiToCga[V - 40];
      49: Bg := 0;
      90..97: begin Fg := AnsiToCga[V - 90]; Bold := True; end;
      100..107: Bg := AnsiToCga[V - 100] + 8;
    end;
  end;
end;

procedure TRenderer.ApplyCtrlA(A: Char);
begin
  if A in ['A'..'Z'] then A := Chr(Ord(A) + 32);
  case A of
    'k': Fg := AnsiToCga[0];
    'r': Fg := AnsiToCga[1];
    'g': Fg := AnsiToCga[2];
    'y': Fg := AnsiToCga[3];
    'b': Fg := AnsiToCga[4];
    'm': Fg := AnsiToCga[5];
    'c': Fg := AnsiToCga[6];
    'w': Fg := AnsiToCga[7];
    'h': Bold := True;
    'n': Reset;
    '0'..'7': Bg := AnsiToCga[Ord(A) - Ord('0')];
  end;
end;

procedure TRenderer.ApplyPipe(Code: Integer);
begin
  if Code < 16 then begin Fg := Code and 7; Bold := Code >= 8; end
  else if Code < 24 then Bg := Code - 16
  else Bg := Code - 24;
end;

function HexVal(C: Char): Integer;
begin
  case C of
    '0'..'9': Result := Ord(C) - Ord('0');
    'A'..'F': Result := Ord(C) - Ord('A') + 10;
    'a'..'f': Result := Ord(C) - Ord('a') + 10;
  else
    Result := -1;
  end;
end;

function RenderCells(const Text: string; UseColor: Boolean): TCellLines;
var
  R: TRenderer;
  I, J, N, K, Count, Code, HB, HF: Integer;
  C, Fin: Char;
  Pars: string;
begin
  R := Default(TRenderer);
  R.Init(UseColor);
  N := Length(Text);
  I := 1;
  while I <= N do
  begin
    C := Text[I];

    if C = #27 then
    begin
      if (I < N) and (Text[I + 1] = '[') then
      begin
        J := I + 2;
        while (J <= N) and (Text[J] in ['0'..'9', ';', '?', '=']) do Inc(J);
        if J > N then Break;
        Fin := Text[J];
        Pars := Copy(Text, I + 2, J - (I + 2));
        if Fin = 'm' then R.ApplySgr(Pars)
        else if Fin = 'C' then
        begin
          Count := StrToIntDef(Pars, 1);
          if Count < 1 then Count := 1;
          if Count > 255 then Count := 255;
          for K := 1 to Count do R.Emit(' ');
        end;
        I := J + 1;
        Continue;
      end;
      Inc(I);
      Continue;
    end;

    if (C = #1) and (I < N) then
    begin
      R.ApplyCtrlA(Text[I + 1]);
      Inc(I, 2);
      Continue;
    end;

    if (C = '|') and (I + 2 <= N) and (Text[I + 1] in ['0'..'9']) and (Text[I + 2] in ['0'..'9']) then
    begin
      Code := (Ord(Text[I + 1]) - 48) * 10 + (Ord(Text[I + 2]) - 48);
      if Code < 32 then
      begin
        R.ApplyPipe(Code);
        Inc(I, 3);
        Continue;
      end;
    end;

    if (C = '@') and (I + 3 <= N) and (Text[I + 1] = 'X') then
    begin
      HB := HexVal(Text[I + 2]);
      HF := HexVal(Text[I + 3]);
      if (HB >= 0) and (HF >= 0) then
      begin
        R.Bg := HB and 7; R.Fg := HF and 7; R.Bold := HF >= 8;
        Inc(I, 4);
        Continue;
      end;
    end;

    if C = #10 then R.NewLine
    else if C = #9 then
      repeat R.Emit(' ') until R.CurLen mod 8 = 0
    else if (C >= ' ') and (C <> #127) then R.Emit(C);
    Inc(I);
  end;
  Result := R.Finish;
end;

function StripCodes(const Text: string): string;
var
  Lines: TCellLines;
  I, J, Len, P: Integer;
begin
  Lines := RenderCells(Text, False);
  Len := 0;
  for I := 0 to High(Lines) do Inc(Len, Length(Lines[I]) + 1);
  SetLength(Result, Len - 1);
  P := 0;
  for I := 0 to High(Lines) do
  begin
    if I > 0 then begin Inc(P); Result[P] := #10; end;
    for J := 0 to High(Lines[I]) do
    begin
      Inc(P);
      Result[P] := Lines[I][J].Ch;
    end;
  end;
end;

function ClassifyLayout(const Text: string): TMessageLayout;
const
  Threshold = 20;  // this many box or block characters decides it
var
  I, J, N, Boxes, Blocks, V: Integer;
  C: Char;
  P: string;
  Parts: TStringArray;
begin
  Boxes := 0;
  Blocks := 0;
  N := Length(Text);
  I := 1;
  while I <= N do
  begin
    C := Text[I];
    if (C = #27) and (I < N) and (Text[I + 1] = '[') then
    begin
      J := I + 2;
      while (J <= N) and (Text[J] in ['0'..'9', ';', '?', '=']) do Inc(J);
      if J > N then Break;
      case Text[J] of
        'H', 'f', 'A', 'B', 'D', 'J', 's', 'u': Exit(mlArt);   // cursor moves, screen clears
        'm':
          begin
            Parts := Copy(Text, I + 2, J - I - 2).Split([';']);
            for P in Parts do
            begin
              V := StrToIntDef(P, 0);
              if (V in [41..47]) or (V in [101..107]) then Exit(mlArt); // non-black background
            end;
          end;
      end;
      I := J + 1;
      Continue;
    end;
    // Synchronet Ctrl-A background (1-7) and Mystic/Renegade pipe background (|17-|23).
    if (C = #1) and (I < N) and (Text[I + 1] in ['1'..'7']) then Exit(mlArt);
    if (C = '|') and (I + 2 <= N) and (Text[I + 1] in ['1', '2']) and (Text[I + 2] in ['0'..'9']) then
    begin
      V := (Ord(Text[I + 1]) - 48) * 10 + (Ord(Text[I + 2]) - 48);
      if V in [17..23] then Exit(mlArt);
    end;
    case Ord(C) of
      $B0..$B2, $DB..$DF:                       // shades and solid blocks: drawing
        begin
          Inc(Blocks);
          if Blocks >= Threshold then Exit(mlArt);
        end;
      $B3..$DA:                                 // box-drawing lines: tables and frames
        Inc(Boxes);
    end;
    Inc(I);
  end;
  if Boxes >= Threshold then Result := mlTable else Result := mlText;
end;
procedure AddPlainLine(var Lines: TCellLines; const S: string; Fg: Byte);
var
  L: TCellLine;
  I: Integer;
begin
  SetLength(L, Length(S));
  for I := 1 to Length(S) do
  begin
    L[I - 1].Ch := S[I];
    L[I - 1].Fg := Fg;
    L[I - 1].Bg := 0;
  end;
  SetLength(Lines, Length(Lines) + 1);
  Lines[High(Lines)] := L;
end;

end.
