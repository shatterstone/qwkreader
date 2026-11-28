{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ Replies: the reply model, initials-style quoting, and building BBSID.REP. }
unit QwkReplies;

{$mode delphi}{$H+}

interface

uses SysUtils, Classes, Generics.Collections;

type
  TReplyMessage = class
  public
    Id: string;
    Conference: Integer;
    ToName, FromName, Subject: string;  // UTF-8
    IsPrivate: Boolean;
    ReplyTo: Integer;                  // number of the message replied to, 0 for new
    Created: TDateTime;
    Body: string;                      // UTF-8, #10 line breaks
    constructor Create;
    function Clone: TReplyMessage;
  end;

  TReplyList = TObjectList<TReplyMessage>;

{ BBSID.MSG contents: QWK 128-byte blocks. With QWKE, To/From/Subject longer than
  25 characters also go in the body as "To: ..." lines. }
function BuildReplyMsg(const BbsId: string; Replies: TReplyList; Qwke: Boolean): string;
procedure WriteRepFile(const Path, BbsId: string; Replies: TReplyList; Qwke: Boolean);

function Initials(const Name: string): string;
function ReSubject(const Subject: string): string;
{ Quotes a message for a reply. PlainBody is CP437 without color codes; From/To are
  UTF-8. Returns UTF-8 editor text. }
function QuoteMessage(const FromName, ToName, PlainBody: string; Width: Integer = 79): string;
{ Hard-wraps long lines on word boundaries; quoted lines are left alone. UTF-8 in and out. }
function HardWrap(const Text: string; Width: Integer = 79): string;
function IsQuotedLine(const L: string): Boolean;
function WrapLine(const Line: string; Width: Integer): TStringArray;

implementation

uses QwkCp437, QwkText, QwkArchive;

const
  FieldLen = 25;
  BlockSizeConst = 128;

{ TReplyMessage }

constructor TReplyMessage.Create;
var
  G: TGUID;
begin
  CreateGUID(G);
  Id := Copy(GUIDToString(G), 2, 36);
  ToName := 'All';
  Created := Now;
end;

function TReplyMessage.Clone: TReplyMessage;
begin
  Result := TReplyMessage.Create;
  Result.Id := Id;
  Result.Conference := Conference;
  Result.ToName := ToName;
  Result.FromName := FromName;
  Result.Subject := Subject;
  Result.IsPrivate := IsPrivate;
  Result.ReplyTo := ReplyTo;
  Result.Created := Created;
  Result.Body := Body;
end;

{ REP }

procedure Put(var H: string; Offset, Len: Integer; const Value: string);
var
  N: Integer;
begin
  N := Length(Value);
  if N > Len then N := Len;
  if N > 0 then Move(Value[1], H[Offset + 1], N);
end;

function PadBlock(const S: string): string;
var
  Len: Integer;
begin
  Len := ((Length(S) + BlockSizeConst - 1) div BlockSizeConst) * BlockSizeConst;
  if Len < BlockSizeConst then Len := BlockSizeConst;
  Result := S + StringOfChar(' ', Len - Length(S));
end;

function BuildReplyMsg(const BbsId: string; Replies: TReplyList; Qwke: Boolean): string;
var
  R: TReplyMessage;
  Text, Body, H, Line: string;
  Lines: TStringArray;
  SB: TStringList;
  Blocks: Integer;
begin
  SB := TStringList.Create;
  try
    SB.Add(PadBlock(UpperCase(BbsId)));
    for R in Replies do
    begin
      Text := '';
      if Qwke then
      begin
        if Length(R.ToName) > FieldLen then Text := Text + 'To: ' + R.ToName + #10;
        if Length(R.FromName) > FieldLen then Text := Text + 'From: ' + R.FromName + #10;
        if Length(R.Subject) > FieldLen then Text := Text + 'Subject: ' + R.Subject + #10;
      end;
      Text := Utf8ToCp437(Text + TrimRight(StringReplace(StringReplace(R.Body, #13#10, #10, [rfReplaceAll]), #13, #10, [rfReplaceAll])));

      Body := '';
      Lines := SplitLines(Text);
      for Line in Lines do Body := Body + TrimRight(Line) + #$E3;
      Body := PadBlock(Body);
      Blocks := Length(Body) div BlockSizeConst + 1;

      H := StringOfChar(' ', BlockSizeConst);
      if R.IsPrivate then H[1] := '*';
      Put(H, 1, 7, IntToStr(R.Conference));
      Put(H, 8, 8, FormatDateTime('mm"-"dd"-"yy', R.Created));
      Put(H, 16, 5, FormatDateTime('hh":"nn', R.Created));
      Put(H, 21, FieldLen, Utf8ToCp437(R.ToName));
      Put(H, 46, FieldLen, Utf8ToCp437(R.FromName));
      Put(H, 71, FieldLen, Utf8ToCp437(R.Subject));
      if R.ReplyTo > 0 then Put(H, 108, 8, IntToStr(R.ReplyTo));
      Put(H, 116, 6, IntToStr(Blocks));
      H[123] := #$E1;
      H[124] := Chr(R.Conference and $FF);
      H[125] := Chr((R.Conference shr 8) and $FF);
      H[126] := #0;
      H[127] := #0;
      H[128] := ' ';
      SB.Add(H + Body);
    end;
    Result := '';
    for Line in SB do Result := Result + Line;
  finally
    SB.Free;
  end;
end;

procedure WriteRepFile(const Path, BbsId: string; Replies: TReplyList; Qwke: Boolean);
begin
  WriteSingleFileZip(Path, UpperCase(BbsId) + '.MSG', BuildReplyMsg(BbsId, Replies, Qwke));
end;

{ Quoting }

function Initials(const Name: string): string;
var
  Words: TStringArray;
  W: string;
  Valid: array of string;
begin
  Valid := nil;
  for W in Trim(Name).Split([' '], TStringSplitOptions.ExcludeEmpty) do
    if W[1] in ['A'..'Z', 'a'..'z', '0'..'9'] then
    begin
      SetLength(Valid, Length(Valid) + 1);
      Valid[High(Valid)] := W;
    end;
  Words := Valid;
  if Length(Words) = 0 then Exit('');
  if Length(Words) = 1 then
  begin
    if Length(Words[0]) >= 2 then Result := UpCase(Words[0][1]) + LowerCase(Words[0][2])
    else Result := UpperCase(Words[0]);
  end
  else
    Result := UpCase(Words[0][1]) + UpCase(Words[High(Words)][1]);
end;

function ReSubject(const Subject: string): string;
begin
  if UpperCase(Copy(Subject, 1, 3)) = 'RE:' then Result := Subject else Result := 'Re: ' + Subject;
end;

// Matches  ^\s{0,2}[A-Za-z0-9_-]{0,4}>   (up to 2 spaces, up to 4 initials, then '>')
function IsQuotedLine(const L: string): Boolean;
var
  I, N: Integer;
begin
  I := 1;
  N := 0;
  while (I <= Length(L)) and (L[I] = ' ') and (N < 2) do begin Inc(I); Inc(N); end;
  N := 0;
  while (I <= Length(L)) and (L[I] in ['A'..'Z', 'a'..'z', '0'..'9', '_', '-']) and (N < 4) do begin Inc(I); Inc(N); end;
  Result := (I <= Length(L)) and (L[I] = '>');
end;

function WrapLine(const Line: string; Width: Integer): TStringArray;
var
  S: string;
  Cut, I: Integer;
begin
  Result := nil;
  if Width < 20 then Width := 20;
  S := Line;
  while Length(S) > Width do
  begin
    Cut := 0;
    for I := Width + 1 downto 2 do
      if S[I] = ' ' then begin Cut := I; Break; end;
    if Cut = 0 then Cut := Width + 1;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := TrimRight(Copy(S, 1, Cut - 1));
    S := TrimLeft(Copy(S, Cut, MaxInt));
  end;
  if S <> '' then
  begin
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := S;
  end;
end;

function IsTrailer(const L: string): Boolean;
begin
  Result := StartsWith(L, '--- ') or (L = '---') or StartsWith(L, ' * Origin:') or StartsWith(L, ' '#$FE' ');
end;

function QuoteMessage(const FromName, ToName, PlainBody: string; Width: Integer): string;
var
  Prefix, Carry, L, Text: string;
  Lines, Pieces: TStringArray;
  Last, I, K: Integer;
  Out_: TStringList;

  procedure FlushCarry;
  var
    P: string;
  begin
    if Carry = '' then Exit;
    for P in WrapLine(Carry, Width - Length(Prefix)) do Out_.Add(Prefix + P);
    Carry := '';
  end;

begin
  Prefix := ' ' + Utf8ToCp437(Initials(FromName)) + '> ';
  Out_ := TStringList.Create;
  try
    Out_.Add(Utf8ToCp437('-=> ' + FromName + ' wrote to ' + ToName + ' <=-'));
    Out_.Add('');

    Lines := SplitLines(PlainBody);
    Last := High(Lines);
    // Leave out tear lines, origins and trailing blank lines.
    while (Last >= 0) and ((Trim(Lines[Last]) = '') or IsTrailer(Lines[Last])) do Dec(Last);

    // Words pushed past the margin flow into the next line of the same paragraph.
    Carry := '';
    for I := 0 to Last do
    begin
      L := TrimRight(Lines[I]);
      if L = '' then begin FlushCarry; Out_.Add(''); Continue; end;
      if IsQuotedLine(L) then begin FlushCarry; Out_.Add(L); Continue; end;
      if Carry <> '' then Text := Carry + ' ' + TrimLeft(L) else Text := L;
      Carry := '';
      Pieces := WrapLine(Text, Width - Length(Prefix));
      for K := 0 to High(Pieces) - 1 do Out_.Add(Prefix + Pieces[K]);
      if Length(Pieces) > 1 then Carry := Pieces[High(Pieces)]
      else if Length(Pieces) = 1 then Out_.Add(Prefix + Pieces[0]);
    end;
    FlushCarry;

    Result := '';
    for L in Out_ do Result := Result + L + #10;
    Result := Cp437ToUtf8(Result);
  finally
    Out_.Free;
  end;
end;

function HardWrap(const Text: string; Width: Integer): string;
var
  Line, P: string;
  Out_: string;
begin
  Out_ := '';
  for Line in SplitLines(Utf8ToCp437(StringReplace(Text, #13#10, #10, [rfReplaceAll]))) do
  begin
    if (Length(TrimRight(Line)) <= Width) or IsQuotedLine(Line) then
      Out_ := Out_ + TrimRight(Line) + #10
    else
      for P in WrapLine(TrimRight(Line), Width) do Out_ := Out_ + P + #10;
  end;
  while (Out_ <> '') and (Out_[Length(Out_)] = #10) do SetLength(Out_, Length(Out_) - 1);
  Result := Cp437ToUtf8(Out_);
end;

end.
