{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ Per-BBS state kept between packets: read/marked flags and the reply queue.
  Plain text files, so they are easy to inspect or back up. }
unit QwkStorage;

{$mode delphi}{$H+}

interface

uses SysUtils, Classes, Generics.Collections, QwkMessages, QwkReplies;

type
  { state\BBSID.txt : one line per flag, "R conf:num:date" or "M conf:num:date" }
  TReadState = class
  private
    FPath: string;
    FRead, FMarked: TDictionary<string, Boolean>;
    FDirty: Boolean;
    class function Key(M: TQwkMessage): string; static;
  public
    constructor Open(const Dir, BbsId: string);
    destructor Destroy; override;
    function IsRead(M: TQwkMessage): Boolean;
    function IsMarked(M: TQwkMessage): Boolean;
    procedure SetRead(M: TQwkMessage; Value: Boolean);
    procedure SetMarked(M: TQwkMessage; Value: Boolean);
    procedure Save;
  end;

  { replies\BBSID\<id>.txt : "Key: value" header lines, a blank line, then the body. }
  TReplyStore = class
  private
    FDir: string;
    procedure SaveOne(R: TReplyMessage);
  public
    Items: TReplyList;
    constructor Open(const Dir, BbsId: string);
    destructor Destroy; override;
    { Takes ownership of R, replacing any reply with the same Id. }
    procedure AddOrUpdate(R: TReplyMessage);
    procedure Remove(const Id: string);
    procedure Clear;
  end;

function SafeFileName(const S: string): string;
function ReadTextFile(const Path: string): string;
procedure WriteTextFile(const Path, Text: string);

implementation

uses Generics.Defaults, QwkText;

function SafeFileName(const S: string): string;
var
  I: Integer;
begin
  Result := S;
  for I := 1 to Length(Result) do
    if Result[I] in ['\', '/', ':', '*', '?', '"', '<', '>', '|', #0..#31] then Result[I] := '_';
  if Result = '' then Result := 'UNKNOWN';
end;

function ReadTextFile(const Path: string): string;
var
  F: TFileStream;
begin
  F := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, F.Size);
    if F.Size > 0 then F.ReadBuffer(Result[1], F.Size);
  finally
    F.Free;
  end;
end;

procedure WriteTextFile(const Path, Text: string);
var
  F: TFileStream;
  Tmp: string;
begin
  ForceDirectories(ExtractFileDir(Path));
  Tmp := Path + '.tmp';
  F := TFileStream.Create(Tmp, fmCreate);
  try
    if Text <> '' then F.WriteBuffer(Text[1], Length(Text));
  finally
    F.Free;
  end;
  if FileExists(Path) then DeleteFile(Path);
  RenameFile(Tmp, Path);
end;

{ TReadState }

class function TReadState.Key(M: TQwkMessage): string;
begin
  Result := IntToStr(M.Conference) + ':' + IntToStr(M.Number) + ':' + M.RawDate;
end;

constructor TReadState.Open(const Dir, BbsId: string);
var
  Line: string;
begin
  FRead := TDictionary<string, Boolean>.Create;
  FMarked := TDictionary<string, Boolean>.Create;
  FPath := IncludeTrailingPathDelimiter(Dir) + SafeFileName(BbsId) + '.txt';
  if FileExists(FPath) then
    for Line in SplitLines(StringReplace(ReadTextFile(FPath), #13, '', [rfReplaceAll])) do
      if StartsWith(Line, 'R ') then FRead.AddOrSetValue(Copy(Line, 3, MaxInt), True)
      else if StartsWith(Line, 'M ') then FMarked.AddOrSetValue(Copy(Line, 3, MaxInt), True);
end;

destructor TReadState.Destroy;
begin
  FRead.Free;
  FMarked.Free;
  inherited;
end;

function TReadState.IsRead(M: TQwkMessage): Boolean;
begin
  Result := FRead.ContainsKey(Key(M));
end;

function TReadState.IsMarked(M: TQwkMessage): Boolean;
begin
  Result := FMarked.ContainsKey(Key(M));
end;

procedure TReadState.SetRead(M: TQwkMessage; Value: Boolean);
begin
  if Value = IsRead(M) then Exit;
  if Value then FRead.Add(Key(M), True) else FRead.Remove(Key(M));
  FDirty := True;
end;

procedure TReadState.SetMarked(M: TQwkMessage; Value: Boolean);
begin
  if Value = IsMarked(M) then Exit;
  if Value then FMarked.Add(Key(M), True) else FMarked.Remove(Key(M));
  FDirty := True;
end;

procedure TReadState.Save;
var
  SB: TStringList;
  K: string;
begin
  if not FDirty then Exit;
  SB := TStringList.Create;
  try
    SB.LineBreak := #10;
    for K in FRead.Keys do SB.Add('R ' + K);
    for K in FMarked.Keys do SB.Add('M ' + K);
    WriteTextFile(FPath, SB.Text);
  finally
    SB.Free;
  end;
  FDirty := False;
end;

{ TReplyStore }

function SortByCreated(constref A, B: TReplyMessage): Integer;
begin
  if A.Created < B.Created then Result := -1
  else if A.Created > B.Created then Result := 1
  else Result := 0;
end;

constructor TReplyStore.Open(const Dir, BbsId: string);
var
  SR: TSearchRec;
  Text, Line, K, V: string;
  Lines: TStringArray;
  I, Colon: Integer;
  R: TReplyMessage;
  FS: TFormatSettings;
begin
  Items := TReplyList.Create(True);
  FDir := IncludeTrailingPathDelimiter(IncludeTrailingPathDelimiter(Dir) + SafeFileName(BbsId));
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  if FindFirst(FDir + '*.txt', faAnyFile, SR) = 0 then
  try
    repeat
      Text := StringReplace(ReadTextFile(FDir + SR.Name), #13#10, #10, [rfReplaceAll]);
      Lines := SplitLines(Text);
      R := TReplyMessage.Create;
      I := 0;
      while (I < Length(Lines)) and (Lines[I] <> '') do
      begin
        Line := Lines[I];
        Colon := Pos(':', Line);
        if Colon > 0 then
        begin
          K := Copy(Line, 1, Colon - 1);
          V := Trim(Copy(Line, Colon + 1, MaxInt));
          if K = 'Id' then R.Id := V
          else if K = 'Conference' then R.Conference := StrToIntDef(V, 0)
          else if K = 'To' then R.ToName := V
          else if K = 'From' then R.FromName := V
          else if K = 'Subject' then R.Subject := V
          else if K = 'Private' then R.IsPrivate := V = '1'
          else if K = 'ReplyTo' then R.ReplyTo := StrToIntDef(V, 0)
          else if K = 'Created' then R.Created := StrToFloatDef(V, Now, FS);
        end;
        Inc(I);
      end;
      R.Body := JoinLines(Copy(Lines, I + 1, MaxInt));
      Items.Add(R);
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
  Items.Sort(TComparer<TReplyMessage>.Construct(SortByCreated));
end;

destructor TReplyStore.Destroy;
begin
  Items.Free;
  inherited;
end;

procedure TReplyStore.SaveOne(R: TReplyMessage);
var
  Text: string;
  FS: TFormatSettings;
begin
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  Text := 'Id: ' + R.Id + #10 +
          'Conference: ' + IntToStr(R.Conference) + #10 +
          'To: ' + R.ToName + #10 +
          'From: ' + R.FromName + #10 +
          'Subject: ' + R.Subject + #10 +
          'Private: ' + IntToStr(Ord(R.IsPrivate)) + #10 +
          'ReplyTo: ' + IntToStr(R.ReplyTo) + #10 +
          'Created: ' + FloatToStr(R.Created, FS) + #10 +
          #10 + R.Body;
  WriteTextFile(FDir + SafeFileName(R.Id) + '.txt', Text);
end;

procedure TReplyStore.AddOrUpdate(R: TReplyMessage);
var
  I: Integer;
begin
  for I := 0 to Items.Count - 1 do
    if Items[I].Id = R.Id then
    begin
      Items[I] := R; // owned list frees the old one
      SaveOne(R);
      Exit;
    end;
  Items.Add(R);
  SaveOne(R);
end;

procedure TReplyStore.Remove(const Id: string);
var
  I: Integer;
begin
  for I := Items.Count - 1 downto 0 do
    if Items[I].Id = Id then
    begin
      DeleteFile(FDir + SafeFileName(Id) + '.txt');
      Items.Delete(I);
    end;
end;

procedure TReplyStore.Clear;
begin
  while Items.Count > 0 do Remove(Items[0].Id);
end;

end.
