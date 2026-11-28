{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ CP437 (IBM PC) <-> UTF-8 conversion.

  Convention used throughout QwkReader: message text is kept as CP437 bytes in plain
  `string` variables (one byte per character), and only converted to UTF-8 at the edges,
  for display and for the editor. All strings share one declared type, so FPC never
  inserts implicit code page conversions. }
unit QwkCp437;

{$mode delphi}{$H+}

interface

uses SysUtils;

function Cp437CharToUtf8(B: Byte): string; inline;
function Cp437ToUtf8(const S: string): string;
function Utf8ToCp437(const S: string): string;
function IsValidUtf8(const S: string): Boolean;
{ Decodes header text that may be UTF-8 (Synchronet) or CP437 (everyone else). }
function SmartToUtf8(const S: string): string;
function CodePointToUtf8(CP: Cardinal): string;

implementation

const
  HighTable: array[128..255] of Word = (
    $00C7, $00FC, $00E9, $00E2, $00E4, $00E0, $00E5, $00E7, $00EA, $00EB, $00E8, $00EF, $00EE, $00EC, $00C4, $00C5,
    $00C9, $00E6, $00C6, $00F4, $00F6, $00F2, $00FB, $00F9, $00FF, $00D6, $00DC, $00A2, $00A3, $00A5, $20A7, $0192,
    $00E1, $00ED, $00F3, $00FA, $00F1, $00D1, $00AA, $00BA, $00BF, $2310, $00AC, $00BD, $00BC, $00A1, $00AB, $00BB,
    $2591, $2592, $2593, $2502, $2524, $2561, $2562, $2556, $2555, $2563, $2551, $2557, $255D, $255C, $255B, $2510,
    $2514, $2534, $252C, $251C, $2500, $253C, $255E, $255F, $255A, $2554, $2569, $2566, $2560, $2550, $256C, $2567,
    $2568, $2564, $2565, $2559, $2558, $2552, $2553, $256B, $256A, $2518, $250C, $2588, $2584, $258C, $2590, $2580,
    $03B1, $00DF, $0393, $03C0, $03A3, $03C3, $00B5, $03C4, $03A6, $0398, $03A9, $03B4, $221E, $03C6, $03B5, $2229,
    $2261, $00B1, $2265, $2264, $2320, $2321, $00F7, $2248, $00B0, $2219, $00B7, $221A, $207F, $00B2, $25A0, $00A0);

var
  Utf8Of: array[0..255] of string;

function CodePointToUtf8(CP: Cardinal): string;
begin
  if CP < $80 then
    Result := Chr(CP)
  else if CP < $800 then
    Result := Chr($C0 or (CP shr 6)) + Chr($80 or (CP and $3F))
  else if CP < $10000 then
    Result := Chr($E0 or (CP shr 12)) + Chr($80 or ((CP shr 6) and $3F)) + Chr($80 or (CP and $3F))
  else
    Result := Chr($F0 or (CP shr 18)) + Chr($80 or ((CP shr 12) and $3F)) +
              Chr($80 or ((CP shr 6) and $3F)) + Chr($80 or (CP and $3F));
end;

function Cp437CharToUtf8(B: Byte): string;
begin
  Result := Utf8Of[B];
end;

function Cp437ToUtf8(const S: string): string;
var
  I, N, Len: Integer;
  B: Byte;
begin
  Len := 0;
  for I := 1 to Length(S) do
    Inc(Len, Length(Utf8Of[Ord(S[I])]));
  SetLength(Result, Len);
  N := 0;
  for I := 1 to Length(S) do
  begin
    B := Ord(S[I]);
    if B < 128 then
    begin
      Inc(N);
      Result[N] := S[I];
    end
    else
    begin
      Move(Utf8Of[B][1], Result[N + 1], Length(Utf8Of[B]));
      Inc(N, Length(Utf8Of[B]));
    end;
  end;
end;

{ Reads one code point at S[I], advancing I. Invalid bytes come back as $FFFD. }
function NextCodePoint(const S: string; var I: Integer): Cardinal;
var
  B: Byte;
  Need, K: Integer;
begin
  B := Ord(S[I]);
  Inc(I);
  if B < $80 then Exit(B);
  if (B and $E0) = $C0 then begin Result := B and $1F; Need := 1; end
  else if (B and $F0) = $E0 then begin Result := B and $0F; Need := 2; end
  else if (B and $F8) = $F0 then begin Result := B and $07; Need := 3; end
  else Exit($FFFD);
  for K := 1 to Need do
  begin
    if (I > Length(S)) or ((Ord(S[I]) and $C0) <> $80) then Exit($FFFD);
    Result := (Result shl 6) or (Ord(S[I]) and $3F);
    Inc(I);
  end;
end;

function UnicodeToCp437(CP: Cardinal): Char;
var
  B: Integer;
begin
  if CP < 128 then Exit(Chr(CP));
  for B := 128 to 255 do
    if HighTable[B] = CP then Exit(Chr(B));
  case CP of
    $2018, $2019: Result := '''';
    $201C, $201D: Result := '"';
    $2013, $2014: Result := '-';
    $2022: Result := #$F9;
    $00A0: Result := ' ';
  else
    Result := '?';
  end;
end;

function Utf8ToCp437(const S: string): string;
var
  I, N: Integer;
  CP: Cardinal;
begin
  SetLength(Result, Length(S) + 8);
  N := 0;
  I := 1;
  while I <= Length(S) do
  begin
    CP := NextCodePoint(S, I);
    if CP = $2026 then
    begin
      if N + 3 > Length(Result) then SetLength(Result, Length(Result) + 16);
      Result[N + 1] := '.'; Result[N + 2] := '.'; Result[N + 3] := '.';
      Inc(N, 3);
      Continue;
    end;
    if N + 1 > Length(Result) then SetLength(Result, Length(Result) + 16);
    Inc(N);
    Result[N] := UnicodeToCp437(CP);
  end;
  SetLength(Result, N);
end;

function IsValidUtf8(const S: string): Boolean;
var
  I, Need, K: Integer;
  B: Byte;
begin
  I := 1;
  while I <= Length(S) do
  begin
    B := Ord(S[I]);
    if B < $80 then Need := 0
    else if (B and $E0) = $C0 then Need := 1
    else if (B and $F0) = $E0 then Need := 2
    else if (B and $F8) = $F0 then Need := 3
    else Exit(False);
    for K := 1 to Need do
      if (I + K > Length(S)) or ((Ord(S[I + K]) and $C0) <> $80) then Exit(False);
    Inc(I, Need + 1);
  end;
  Result := True;
end;

function SmartToUtf8(const S: string): string;
var
  I: Integer;
  HasHigh: Boolean;
begin
  HasHigh := False;
  for I := 1 to Length(S) do
    if Ord(S[I]) >= $80 then begin HasHigh := True; Break; end;
  if HasHigh and IsValidUtf8(S) then Result := S else Result := Cp437ToUtf8(S);
end;

procedure InitTables;
var
  B: Integer;
begin
  for B := 0 to 127 do Utf8Of[B] := Chr(B);
  for B := 128 to 255 do Utf8Of[B] := CodePointToUtf8(HighTable[B]);
end;

initialization
  InitTables;
end.
