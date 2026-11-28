{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ QWK message body decoding (line endings) and kludge / QWKE header extraction.
  Bodies stay as CP437 bytes; see QwkCp437. }
unit QwkText;

{$mode delphi}{$H+}

interface

uses SysUtils;

type
  TKludge = record
    Key, Value: string;
  end;

  TParsedBody = record
    Text: string;              // visible body, CP437, #10 line breaks
    Kludges: array of TKludge;
    QwkeTo, QwkeFrom, QwkeSubject: string;  // CP437; empty if absent
  end;

{ QWK separates lines with $E3 (pi in CP437); some doors also use CR, LF or CR/LF,
  sometimes mixed with $E3. Pairs such as CR+LF, CR+$E3 and $E3+LF count as one break.
  Returns CP437 text with #10 line breaks. UTF-8 bodies are converted to CP437. }
function DecodeBody(const Raw: string; Utf8: Boolean): string;
function SplitLines(const S: string): TStringArray;
function ParseBody(const Text: string): TParsedBody;
function JoinLines(const Lines: array of string): string;
function StartsWith(const S, Prefix: string): Boolean; inline;

implementation

uses QwkCp437;

function StartsWith(const S, Prefix: string): Boolean;
begin
  if Prefix = '' then Exit(True);
  Result := (Length(S) >= Length(Prefix)) and (CompareByte(S[1], Prefix[1], Length(Prefix)) = 0);
end;

function IsUtf8Lead3(const S: string; I: Integer): Boolean;
begin
  Result := (I + 2 <= Length(S)) and ((Ord(S[I + 1]) and $C0) = $80) and ((Ord(S[I + 2]) and $C0) = $80);
end;

function DecodeBody(const Raw: string; Utf8: Boolean): string;
var
  I, N, Last, Prev: Integer;
  B: Byte;
  NewLine: Boolean;
begin
  Last := Length(Raw);
  while (Last > 0) and (Raw[Last] in [' ', #0]) do Dec(Last);

  SetLength(Result, Last);
  N := 0;
  Prev := 0; // 0 none, 1 CR, 2 E3
  for I := 1 to Last do
  begin
    B := Ord(Raw[I]);
    NewLine := False;
    if B = $0D then
    begin
      NewLine := True; Prev := 1;
    end
    else if B = $0A then
    begin
      NewLine := Prev = 0; Prev := 0;
      if not NewLine then Continue;
    end
    else if (B = $E3) and not (Utf8 and IsUtf8Lead3(Raw, I)) then
    begin
      if Prev = 1 then begin Prev := 2; Continue; end;
      NewLine := True; Prev := 2;
    end
    else if B = 0 then
    begin
      Prev := 0; Continue;
    end
    else
      Prev := 0;

    Inc(N);
    if NewLine then Result[N] := #10 else Result[N] := Raw[I];
  end;
  SetLength(Result, N);
  while (Length(Result) > 0) and (Result[Length(Result)] in [#10, ' ']) do
    SetLength(Result, Length(Result) - 1);
  if Utf8 then Result := Utf8ToCp437(Result);
end;

function SplitLines(const S: string): TStringArray;
var
  I, Start, Count: Integer;
begin
  Count := 1;
  for I := 1 to Length(S) do if S[I] = #10 then Inc(Count);
  SetLength(Result, Count);
  Count := 0;
  Start := 1;
  for I := 1 to Length(S) + 1 do
    if (I > Length(S)) or (S[I] = #10) then
    begin
      Result[Count] := Copy(S, Start, I - Start);
      Inc(Count);
      Start := I + 1;
    end;
end;

function TryHeader(const Line, Key: string; out Value: string): Boolean;
begin
  Result := False;
  if not StartsWith(Line, Key) then Exit;
  Value := Trim(Copy(Line, Length(Key) + 1, MaxInt));
  Result := Value <> '';
end;

{ Matches  <Lead>KEY: value  (KEY = [A-Z][A-Z0-9-]+ or "Via").
  For Ctrl-A kludges a space may stand in for the colon. }
function MatchKludge(const Line: string; Lead: Char; ColonRequired: Boolean; out Key, Value: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  if (Length(Line) < 3) or (Line[1] <> Lead) then Exit;
  I := 2;
  if StartsWith(Copy(Line, 2, 3), 'Via') then
    I := 5
  else
  begin
    if not (Line[2] in ['A'..'Z']) then Exit;
    while (I <= Length(Line)) and (Line[I] in ['A'..'Z', '0'..'9', '-']) do Inc(I);
    if I - 2 < 2 then Exit;
  end;
  Key := Copy(Line, 2, I - 2);
  if I > Length(Line) then Exit;
  if Line[I] = ':' then
  begin
    Inc(I);
    if (I <= Length(Line)) and (Line[I] = ' ') then Inc(I);
  end
  else if (Line[I] = ' ') and not ColonRequired then
    Inc(I)
  else
    Exit;
  Value := Copy(Line, I, MaxInt);
  Result := True;
end;

function IsKnownKludge(const Key: string): Boolean;
const
  Known: array[0..15] of string = ('MSGID', 'REPLY', 'PID', 'TID', 'TZ', 'TZUTC', 'CHRS', 'CHARSET',
    'INTL', 'FMPT', 'TOPT', 'PATH', 'Via', 'FLAGS', 'REPLYADDR', 'REPLYTO');
var
  K: string;
begin
  for K in Known do if K = Key then Exit(True);
  Result := False;
end;

function ParseBody(const Text: string): TParsedBody;
var
  Lines: TStringArray;
  I, J, N, LastBody: Integer;
  V, K, Line: string;
  Body: array of string;

  procedure AddKludge(const AKey, AValue: string);
  begin
    SetLength(Result.Kludges, Length(Result.Kludges) + 1);
    Result.Kludges[High(Result.Kludges)].Key := AKey;
    Result.Kludges[High(Result.Kludges)].Value := AValue;
  end;

begin
  Result := Default(TParsedBody);
  Lines := SplitLines(Text);
  I := 0;

  // QWKE: long To/From/Subject values sit at the very top of the body.
  while (I < Length(Lines)) and (I < 3) do
  begin
    if TryHeader(Lines[I], 'To:', V) and (Result.QwkeTo = '') then Result.QwkeTo := V
    else if TryHeader(Lines[I], 'From:', V) and (Result.QwkeFrom = '') then Result.QwkeFrom := V
    else if TryHeader(Lines[I], 'Subject:', V) and (Result.QwkeSubject = '') then Result.QwkeSubject := V
    else Break;
    Inc(I);
  end;

  // Mystic (and others) write kludges as plain "@MSGID: ..." lines at the top.
  while (I < Length(Lines)) and MatchKludge(Lines[I], '@', True, K, V) do
  begin
    AddKludge(K, V);
    Inc(I);
  end;

  SetLength(Body, Length(Lines));
  N := 0;
  for J := I to High(Lines) do
  begin
    Line := Lines[J];
    if MatchKludge(Line, #1, False, K, V) then AddKludge(K, V)
    else if MatchKludge(Line, '@', True, K, V) and IsKnownKludge(K) then AddKludge(K, V)
    else if StartsWith(Line, 'SEEN-BY:') then AddKludge('SEEN-BY', Trim(Copy(Line, 9, MaxInt)))
    else
    begin
      Body[N] := Line;
      Inc(N);
    end;
  end;

  LastBody := N - 1;
  while (LastBody >= 0) and (Trim(Body[LastBody]) = '') do Dec(LastBody);
  SetLength(Body, LastBody + 1);
  Result.Text := TrimRight(JoinLines(Body));
end;

function JoinLines(const Lines: array of string): string;
var
  I, Len, P: Integer;
begin
  Len := 0;
  for I := 0 to High(Lines) do Inc(Len, Length(Lines[I]) + 1);
  if Len = 0 then Exit('');
  SetLength(Result, Len - 1);
  P := 1;
  for I := 0 to High(Lines) do
  begin
    if I > 0 then begin Result[P] := #10; Inc(P); end;
    if Lines[I] <> '' then Move(Lines[I][1], Result[P], Length(Lines[I]));
    Inc(P, Length(Lines[I]));
  end;
end;

end.
