{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ CONTROL.DAT, DOOR.ID, TOREADER.EXT (QWKE) and HEADERS.DAT (Synchronet).
  Text fields are returned as UTF-8 for display. }
unit QwkControl;

{$mode delphi}{$H+}

interface

uses SysUtils, Classes, Generics.Collections;

type
  TQwkConference = record
    Number: Integer;
    Name: string;
  end;
  TQwkConferenceArray = array of TQwkConference;

  TControlDat = class
  public
    BbsName, City, Phone, Sysop, Serial, BbsId, PacketDate, UserName: string;
    TotalMessages: Integer;
    Conferences: TList<TQwkConference>;
    WelcomeFile, NewsFile, GoodbyeFile: string;
    constructor Create;
    destructor Destroy; override;
    class function Parse(const Data: string): TControlDat;
  end;

  TDoorId = class
  public
    Door, Version, System, ControlName: string;
    ControlTypes: TStringList;
    MixedCase: Boolean;
    constructor Create;
    destructor Destroy; override;
    class function Parse(const Data: string): TDoorId;
  end;

  TToReaderExt = class
  public
    Alias: string;
    class function Parse(const Data: string): TToReaderExt;
  end;

  { offset of the message header in MESSAGES.DAT -> "Key=Value" lines }
  THeadersDat = TObjectDictionary<Integer, TStringList>;

function ParseHeadersDat(const Data: string): THeadersDat;
function NormalizeLines(const S: string): TStringArray;

implementation

uses QwkCp437, QwkText;

function NormalizeLines(const S: string): TStringArray;
begin
  Result := SplitLines(StringReplace(StringReplace(S, #13#10, #10, [rfReplaceAll]), #13, #10, [rfReplaceAll]));
end;

{ TControlDat }

constructor TControlDat.Create;
begin
  Conferences := TList<TQwkConference>.Create;
end;

destructor TControlDat.Destroy;
begin
  Conferences.Free;
  inherited;
end;

class function TControlDat.Parse(const Data: string): TControlDat;
var
  Lines: TStringArray;
  Idx, N, Highest, Num, Comma: Integer;
  C: TQwkConference;
  IdLine: string;

  function L(I: Integer): string;
  begin
    if I < Length(Lines) then Result := Cp437ToUtf8(Trim(StringReplace(Lines[I], #26, '', [rfReplaceAll])))
    else Result := '';
  end;

begin
  Lines := NormalizeLines(Data);
  Result := TControlDat.Create;
  Result.BbsName := L(0);
  Result.City := L(1);
  Result.Phone := L(2);
  Result.Sysop := L(3);
  Result.PacketDate := L(5);
  Result.UserName := L(6);

  IdLine := L(4);
  Comma := Pos(',', IdLine);
  if Comma > 0 then
  begin
    Result.Serial := Trim(Copy(IdLine, 1, Comma - 1));
    Result.BbsId := Trim(Copy(IdLine, Comma + 1, MaxInt));
  end
  else
    Result.BbsId := IdLine;

  Result.TotalMessages := StrToIntDef(L(9), 0);

  Idx := 11;
  if TryStrToInt(L(10), Highest) then
  begin
    N := 0;
    while (N <= Highest) and (Idx + 1 < Length(Lines)) do
    begin
      if not TryStrToInt(L(Idx), Num) then Break;
      C.Number := Num;
      C.Name := L(Idx + 1);
      Result.Conferences.Add(C);
      Inc(Idx, 2);
      Inc(N);
    end;
  end;
  Result.WelcomeFile := L(Idx);
  Result.NewsFile := L(Idx + 1);
  Result.GoodbyeFile := L(Idx + 2);
end;

{ TDoorId }

constructor TDoorId.Create;
begin
  ControlTypes := TStringList.Create;
  MixedCase := True;
end;

destructor TDoorId.Destroy;
begin
  ControlTypes.Free;
  inherited;
end;

class function TDoorId.Parse(const Data: string): TDoorId;
var
  Line, Key, Val: string;
  Eq: Integer;
begin
  Result := TDoorId.Create;
  for Line in NormalizeLines(Data) do
  begin
    Eq := Pos('=', Line);
    if Eq = 0 then Continue;
    Key := UpperCase(Trim(Copy(Line, 1, Eq - 1)));
    Val := Cp437ToUtf8(Trim(Copy(Line, Eq + 1, MaxInt)));
    if Key = 'DOOR' then Result.Door := Val
    else if Key = 'VERSION' then Result.Version := Val
    else if Key = 'SYSTEM' then Result.System := Val
    else if Key = 'CONTROLNAME' then Result.ControlName := Val
    else if Key = 'CONTROLTYPE' then Result.ControlTypes.Add(Val)
    else if Key = 'MIXEDCASE' then Result.MixedCase := UpperCase(Copy(Val, 1, 1)) = 'Y';
  end;
end;

{ TToReaderExt }

class function TToReaderExt.Parse(const Data: string): TToReaderExt;
var
  Line: string;
begin
  Result := TToReaderExt.Create;
  for Line in NormalizeLines(Data) do
    if UpperCase(Copy(Trim(Line), 1, 6)) = 'ALIAS ' then
      Result.Alias := Cp437ToUtf8(Trim(Copy(Trim(Line), 7, MaxInt)));
end;

{ HEADERS.DAT: INI-style sections keyed by the hex byte offset of each message
  header, e.g. [80], carrying full-length headers and threading IDs. }
function ParseHeadersDat(const Data: string): THeadersDat;
var
  Line, Key: string;
  Cur: TStringList;
  Off, Colon, Eq, Sep: Integer;
begin
  Result := THeadersDat.Create([doOwnsValues]);
  Cur := nil;
  for Line in NormalizeLines(Data) do
  begin
    if (Length(Line) > 2) and (Line[1] = '[') and (Line[Length(Line)] = ']') then
    begin
      Cur := nil;
      if TryStrToInt('$' + Copy(Line, 2, Length(Line) - 2), Off) and not Result.ContainsKey(Off) then
      begin
        Cur := TStringList.Create;
        Result.Add(Off, Cur);
      end;
      Continue;
    end;
    if Cur = nil then Continue;
    Colon := Pos(':', Line);
    Eq := Pos('=', Line);
    if Colon = 0 then Sep := Eq
    else if Eq = 0 then Sep := Colon
    else if Colon < Eq then Sep := Colon
    else Sep := Eq;
    if Sep <= 1 then Continue;
    Key := Trim(Copy(Line, 1, Sep - 1));
    Cur.Add(Key + '=' + Trim(Copy(Line, Sep + 1, MaxInt)));
  end;
end;

end.
