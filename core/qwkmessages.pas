{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ MESSAGES.DAT (or a reply packet's BBSID.MSG): 128-byte blocks. Block 0 is a banner;
  then each message is one header block followed by its body blocks. }
unit QwkMessages;

{$mode delphi}{$H+}

interface

uses SysUtils, Classes, Generics.Collections;

const
  BlockSize = 128;

type
  TQwkMessage = class
  public
    Index: Integer;          // position in the packet
    Status: Char;
    Number: Integer;
    Conference: Integer;
    RawDate, RawTime: string;
    Date: TDateTime;         // 0 if unparseable
    ToName, FromName, Subject: string;   // UTF-8
    ReplyTo: Integer;
    Blocks: Integer;
    HeaderOffset, BodyOffset, BodyLength: Integer;
    MessageId, InReplyTo: string;        // from HEADERS.DAT or MSGID/REPLY kludges
    IsUtf8: Boolean;
    // Set when the message was loaded from the message base.
    DbId: Int64;
    PacketId: Integer;
    function IsPrivate: Boolean;
  end;

  TQwkMessageList = TObjectList<TQwkMessage>;

function ParseMessages(const Data: TBytes; IsReply: Boolean; Warnings: TStrings): TQwkMessageList;
function ParseQwkDate(const D, T: string): TDateTime;
function FieldStr(const Data: TBytes; Start, Len: Integer): string;

implementation

uses QwkCp437, QwkArchive;

function TQwkMessage.IsPrivate: Boolean;
begin
  Result := Status in ['*', '+', '~', '`', '%', '^', '!', '#'];
end;

{ A space-padded ASCII number; -1 if there is none. }
function ParseNum(const Data: TBytes; Start, Len: Integer): Integer;
var
  I: Integer;
  B: Byte;
  Any: Boolean;
begin
  Result := 0;
  Any := False;
  for I := Start to Start + Len - 1 do
  begin
    B := Data[I];
    if B in [Ord('0')..Ord('9')] then
    begin
      if Result > 100000000 then Exit(-1);
      Result := Result * 10 + (B - Ord('0'));
      Any := True;
    end
    else if B in [Ord(' '), 0] then
    begin
      if Any then Break;
    end
    else
      Break;
  end;
  if not Any then Result := -1;
end;

function FieldStr(const Data: TBytes; Start, Len: Integer): string;
begin
  Result := Trim(StringReplace(BytesToStrRange(Data, Start, Len), #0, ' ', [rfReplaceAll]));
end;

function IsBlank(const Data: TBytes; Start: Integer): Boolean;
var
  I: Integer;
begin
  for I := Start to Start + BlockSize - 1 do
    if not (Data[I] in [Ord(' '), 0]) then Exit(False);
  Result := True;
end;

{ QWK dates are MM-DD-YY; some doors (Mystic) write MM/DD/YY. }
function ParseQwkDate(const D, T: string): TDateTime;
var
  P, TP: TStringArray;
  Mo, Dy, Yr, Hh, Mi: Integer;
begin
  Result := 0;
  P := StringReplace(StringReplace(D, '/', '-', [rfReplaceAll]), '.', '-', [rfReplaceAll]).Split(['-']);
  if Length(P) <> 3 then Exit;
  if not (TryStrToInt(P[0], Mo) and TryStrToInt(P[1], Dy) and TryStrToInt(P[2], Yr)) then Exit;
  if Length(P[2]) <= 2 then
    if Yr < 70 then Inc(Yr, 2000) else Inc(Yr, 1900);
  Hh := 0; Mi := 0;
  TP := T.Split([':']);
  if Length(TP) >= 2 then
  begin
    Hh := StrToIntDef(Trim(TP[0]), 0);
    Mi := StrToIntDef(Copy(Trim(TP[1]), 1, 2), 0);
  end;
  if (Hh < 0) or (Hh > 23) then Hh := 0;
  if (Mi < 0) or (Mi > 59) then Mi := 0;
  if not TryEncodeDate(Yr, Mo, Dy, Result) then Exit(0);
  Result := Result + EncodeTime(Hh, Mi, 0, 0);
end;

function ParseMessages(const Data: TBytes; IsReply: Boolean; Warnings: TStrings): TQwkMessageList;
var
  O, Blocks, Number, Conf, RefNum, Deleted, Junk: Integer;
  M: TQwkMessage;
begin
  Result := TQwkMessageList.Create(True);
  O := BlockSize;
  Deleted := 0;
  Junk := 0;
  while O + BlockSize <= Length(Data) do
  begin
    Blocks := ParseNum(Data, O + 116, 6);
    if Blocks < 1 then
    begin
      if not IsBlank(Data, O) then Inc(Junk);
      Inc(O, BlockSize);
      Continue;
    end;
    if Int64(O) + Int64(Blocks) * BlockSize > Length(Data) then
    begin
      Warnings.Add(Format('The last message (offset %d) is cut short; the packet may be truncated.', [O]));
      Blocks := (Length(Data) - O) div BlockSize;
    end;

    Number := ParseNum(Data, O + 1, 7);
    Conf := Data[O + 123] or (Data[O + 124] shl 8);
    if IsReply and (Number >= 0) then Conf := Number; // replies carry the conference in the number field
    RefNum := ParseNum(Data, O + 108, 8);

    if Data[O + 122] = $E2 then
      Inc(Deleted)
    else
    begin
      M := TQwkMessage.Create;
      M.Index := Result.Count;
      M.Status := Chr(Data[O]);
      if Number < 0 then M.Number := 0 else M.Number := Number;
      M.Conference := Conf;
      M.RawDate := FieldStr(Data, O + 8, 8);
      M.RawTime := FieldStr(Data, O + 16, 5);
      M.Date := ParseQwkDate(M.RawDate, M.RawTime);
      M.ToName := Cp437ToUtf8(FieldStr(Data, O + 21, 25));
      M.FromName := Cp437ToUtf8(FieldStr(Data, O + 46, 25));
      M.Subject := Cp437ToUtf8(FieldStr(Data, O + 71, 25));
      if RefNum < 0 then M.ReplyTo := 0 else M.ReplyTo := RefNum;
      M.Blocks := Blocks;
      M.HeaderOffset := O;
      M.BodyOffset := O + BlockSize;
      M.BodyLength := (Blocks - 1) * BlockSize;
      Result.Add(M);
    end;
    Inc(O, Blocks * BlockSize);
  end;
  if Deleted > 0 then Warnings.Add(Format('Skipped %d message(s) marked as deleted.', [Deleted]));
  if Junk > 0 then Warnings.Add(Format('Skipped %d unreadable header block(s).', [Junk]));
end;

end.
