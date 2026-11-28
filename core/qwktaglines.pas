{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ Finding taglines in messages, and a plain-text taglines file (one per line). }
unit QwkTaglines;

{$mode delphi}{$H+}

interface

uses SysUtils, Classes, Generics.Collections;

type
  TTaglineStore = class
  private
    FPath: string;
    FLines: TStringList;
    FKeys: TDictionary<string, Boolean>;
    class function Key(const S: string): string; static;
  public
    constructor Open(const APath: string);
    destructor Destroy; override;
    function Count: Integer;
    function Contains(const Tagline: string): Boolean;
    { Adds new taglines (UTF-8) and appends them to the file. Returns how many were new. }
    function AddMany(Taglines: TStrings): Integer;
    function Add(const Tagline: string): Boolean;
    function RandomTagline: string;
    property Path: string read FPath;
  end;

{ Finds the tagline at the end of a message. PlainBody is CP437 without color codes.
  Returns UTF-8, or '' if there is none. }
function FindTagline(const PlainBody: string): string;
{ Tidies a tagline (CP437) and rejects things that aren't one; '' if rejected. }
function CleanTagline(const Text: string): string;

implementation

uses QwkCp437, QwkText, QwkReplies;

const
  Marker = #$FE; // the CP437 block that SLMR/OLX put around the reader name

function CollapseSpaces(const S: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(S) do
    if not ((S[I] = ' ') and (Result <> '') and (Result[Length(Result)] = ' ')) then
      Result := Result + S[I];
  Result := Trim(Result);
end;

function CleanTagline(const Text: string): string;
const
  NotTaglines: array[0..12] of string = ('SYNCHRONET', 'ORIGIN:', 'MYSTIC', 'RENEGADE', 'WWIV', 'WILDCAT',
    'PCBOARD', 'BBBS', 'ENIGMA', 'TELNET', 'HTTP://', 'HTTPS://', 'CONTINUE READING');
var
  T, U, N: string;
  I: Integer;
  OnlyPunct: Boolean;
begin
  Result := '';
  T := CollapseSpaces(Text);
  if (Length(T) < 4) or (Length(T) > 160) then Exit;
  OnlyPunct := True;
  for I := 1 to Length(T) do
    if not (T[I] in ['.', ' ', '-', '_', '=']) then begin OnlyPunct := False; Break; end;
  if OnlyPunct then Exit;
  U := UpperCase(T);
  for N in NotTaglines do
    if Pos(N, U) > 0 then Exit;
  Result := T;
end;

function LeadingSpaces(const S: string): Integer;
begin
  Result := 0;
  while (Result < Length(S)) and (S[Result + 1] = ' ') do Inc(Result);
end;

{ "... text" or ".. text" (up to 3 leading spaces). Returns the text or ''. }
function MatchDots(const Line: string): string;
var
  I, Dots: Integer;
begin
  Result := '';
  I := LeadingSpaces(Line);
  if I > 3 then Exit;
  Inc(I);
  Dots := 0;
  while (I <= Length(Line)) and (Line[I] = '.') do begin Inc(I); Inc(Dots); end;
  if (Dots < 2) or (Dots > 4) or (I > Length(Line)) or (Line[I] <> ' ') then Exit;
  Result := Trim(Copy(Line, I, MaxInt));
end;

{ " [M] SLMR 2.1a [M] text" where [M] is the CP437 block or '*'. }
function MatchReader(const Line: string): string;
var
  I, J: Integer;
  M: Char;
begin
  Result := '';
  I := LeadingSpaces(Line);
  if I > 3 then Exit;
  Inc(I);
  if (I > Length(Line)) or not (Line[I] in [Marker, '*']) then Exit;
  M := Line[I];
  if (I + 1 > Length(Line)) or (Line[I + 1] <> ' ') then Exit;
  J := I + 2;
  while (J <= Length(Line)) and (Line[J] <> M) do Inc(J);
  if (J > Length(Line)) or (J - I - 2 < 1) or (J - I - 2 > 32) then Exit;
  if (J + 1 > Length(Line)) or (Line[J + 1] <> ' ') then Exit;
  Result := Trim(Copy(Line, J + 1, MaxInt));
end;

function IsTrailerLine(const Raw: string): Boolean;
var
  L: string;
begin
  L := Trim(Raw);
  Result := (L = '') or (L = '---') or StartsWith(L, '--- ') or StartsWith(L, '___ ') or
            StartsWith(L, '* Origin:') or StartsWith(L, 'SEEN-BY') or
            ((L[1] = Marker) and (Pos('SYNCHRONET', UpperCase(L)) > 0)) or
            ((L[1] = '(') and (L[Length(L)] = ')') and (Pos(' ', L) = 0));
end;

function FindTagline(const PlainBody: string): string;
var
  Lines: TStringArray;
  Last, I, Stop: Integer;
  Line, Tag, Next: string;
begin
  Result := '';
  Lines := SplitLines(PlainBody);
  Last := High(Lines);
  // Skip blank lines, tear lines, origins and BBS signature lines at the bottom.
  while (Last >= 0) and IsTrailerLine(Lines[Last]) do Dec(Last);

  Stop := Last - 4;
  if Stop < 0 then Stop := 0;
  for I := Last downto Stop do
  begin
    Line := TrimRight(Lines[I]);
    if (Line = '') or IsQuotedLine(Line) then Continue;
    Tag := MatchDots(Line);
    if Tag = '' then Tag := MatchReader(Line);
    if Tag = '' then Continue;

    // A long tagline can wrap onto the next line.
    if I < Last then
    begin
      Next := Trim(Lines[I + 1]);
      if (Next <> '') and not IsQuotedLine(Lines[I + 1]) and (MatchDots(Next) = '') and
         (Length(Tag) + Length(Next) < 160) then
        Tag := Tag + ' ' + Next;
    end;

    Tag := CleanTagline(Tag);
    if Tag <> '' then Exit(Cp437ToUtf8(Tag));
  end;
end;

{ TTaglineStore }

class function TTaglineStore.Key(const S: string): string;
var
  T: string;
begin
  T := LowerCase(Trim(S));
  while (T <> '') and (T[Length(T)] in ['.', '!', '?', ' ']) do SetLength(T, Length(T) - 1);
  Result := CollapseSpaces(T);
end;

constructor TTaglineStore.Open(const APath: string);
var
  F: TFileStream;
  Raw, Line: string;
begin
  FPath := APath;
  FLines := TStringList.Create;
  FKeys := TDictionary<string, Boolean>.Create;
  if FileExists(APath) then
  begin
    F := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      SetLength(Raw, F.Size);
      if F.Size > 0 then F.ReadBuffer(Raw[1], F.Size);
    finally
      F.Free;
    end;
    if StartsWith(Raw, #$EF#$BB#$BF) then Delete(Raw, 1, 3);
    if not IsValidUtf8(Raw) then Raw := Cp437ToUtf8(Raw); // old DOS tagline files
    Raw := StringReplace(StringReplace(Raw, #13#10, #10, [rfReplaceAll]), #26, '', [rfReplaceAll]);
    for Line in SplitLines(Raw) do
      if (Trim(Line) <> '') and not FKeys.ContainsKey(Key(Line)) then
      begin
        FKeys.Add(Key(Line), True);
        FLines.Add(Trim(Line));
      end;
  end;
end;

destructor TTaglineStore.Destroy;
begin
  FLines.Free;
  FKeys.Free;
  inherited;
end;

function TTaglineStore.Count: Integer;
begin
  Result := FLines.Count;
end;

function TTaglineStore.Contains(const Tagline: string): Boolean;
begin
  Result := FKeys.ContainsKey(Key(Tagline));
end;

function TTaglineStore.AddMany(Taglines: TStrings): Integer;
var
  T, K, Text: string;
  F: TFileStream;
  NeedsNewline: Boolean;
  Last: Byte;
begin
  Text := '';
  Result := 0;
  for T in Taglines do
  begin
    K := Key(T);
    if (Trim(T) = '') or FKeys.ContainsKey(K) then Continue;
    FKeys.Add(K, True);
    FLines.Add(Trim(T));
    Text := Text + Trim(T) + LineEnding;
    Inc(Result);
  end;
  if Result = 0 then Exit;

  ForceDirectories(ExtractFileDir(FPath));
  if FileExists(FPath) then
    F := TFileStream.Create(FPath, fmOpenReadWrite or fmShareDenyWrite)
  else
    F := TFileStream.Create(FPath, fmCreate);
  try
    NeedsNewline := False;
    if F.Size > 0 then
    begin
      F.Position := F.Size - 1;
      F.ReadBuffer(Last, 1);
      NeedsNewline := Last <> 10;
    end;
    F.Position := F.Size;
    if NeedsNewline then Text := LineEnding + Text;
    F.WriteBuffer(Text[1], Length(Text));
  finally
    F.Free;
  end;
end;

function TTaglineStore.Add(const Tagline: string): Boolean;
var
  L: TStringList;
begin
  L := TStringList.Create;
  try
    L.Add(Tagline);
    Result := AddMany(L) = 1;
  finally
    L.Free;
  end;
end;

function TTaglineStore.RandomTagline: string;
begin
  if FLines.Count = 0 then Result := '' else Result := FLines[Random(FLines.Count)];
end;

initialization
  Randomize;
end.
