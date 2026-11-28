{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ A loaded QWK packet. MESSAGES.DAT stays in memory; bodies are decoded on demand. }
unit QwkPacket;

{$mode delphi}{$H+}

interface

uses SysUtils, Classes, Generics.Collections, QwkArchive, QwkControl, QwkMessages, QwkText;

type
  TQwkPacket = class
  private
    FMessagesDat: TBytes;
    procedure ApplyHeaders(M: TQwkMessage; H: TStringList);
    procedure ApplyLeadingLines(M: TQwkMessage);
    function FileOrder(const Name: string): Integer;
  public
    SourcePath: string;
    Control: TControlDat;
    Door: TDoorId;              // nil if no DOOR.ID
    ToReader: TToReaderExt;     // nil if no TOREADER.EXT
    Conferences: TList<TQwkConference>;
    Messages: TQwkMessageList;
    Warnings: TStringList;
    TextFileNames: TStringList; // bulletins, news, file lists...
    TextFiles: TDictionary<string, TBytes>;
    BbsId: string;
    constructor Load(const Path: string);
    destructor Destroy; override;
    function SupportsQwke: Boolean;
    { The name replies are sent from: the QWKE alias if there is one. }
    function UserName: string;
    function DoorName: string;
    { Decoded body including kludges and color codes (CP437). }
    function RawBody(M: TQwkMessage): string;
    function Body(M: TQwkMessage): TParsedBody;
    function ConferenceName(Number: Integer): string;
    function TextFile(const Name: string): string;
    { A readable name for a packet file: Welcome screen, News, New files, Bulletin 1... }
    function FileLabel(const Name: string): string;
  end;

implementation

uses QwkCp437;

function CompareFiles(List: TStringList; A, B: Integer): Integer; forward;

function IsCoreFile(const Name: string): Boolean;
var
  U: string;
begin
  U := UpperCase(Name);
  Result := (U = 'CONTROL.DAT') or (U = 'MESSAGES.DAT') or (U = 'DOOR.ID') or (U = 'HEADERS.DAT') or
            (U = 'TOREADER.EXT') or (U = 'VOTING.DAT') or (ExtractFileExt(U) = '.NDX');
end;

function LooksLikeText(const D: TBytes): Boolean;
var
  I, N: Integer;
begin
  N := Length(D);
  if N > 4096 then N := 4096;
  for I := 0 to N - 1 do
    if D[I] = 0 then Exit(False);
  Result := Length(D) > 0;
end;

constructor TQwkPacket.Load(const Path: string);
var
  Files: TPacketFiles;
  B: TBytes;
  Headers: THeadersDat;
  H: TStringList;
  M: TQwkMessage;
  Known: TList<Integer>;
  C: TQwkConference;
  N, I: Integer;
  Extra: TList<Integer>;
  Name: string;
begin
  SourcePath := Path;
  Warnings := TStringList.Create;
  Conferences := TList<TQwkConference>.Create;
  TextFileNames := TStringList.Create;
  TextFiles := TDictionary<string, TBytes>.Create;

  Files := ReadPacketFiles(Path);
  try
    Warnings.AddStrings(Files.Warnings);

    B := Files.Get('CONTROL.DAT');
    if B = nil then raise EInOutError.Create('CONTROL.DAT is missing, so this does not look like a QWK packet.');
    Control := TControlDat.Parse(BytesToStr(B));

    FMessagesDat := Files.Get('MESSAGES.DAT');
    if FMessagesDat = nil then raise EInOutError.Create('MESSAGES.DAT is missing from the packet.');

    B := Files.Get('DOOR.ID');
    if B <> nil then Door := TDoorId.Parse(BytesToStr(B));
    B := Files.Get('TOREADER.EXT');
    if B <> nil then ToReader := TToReaderExt.Parse(BytesToStr(B));

    if Control.BbsId <> '' then BbsId := UpperCase(Control.BbsId)
    else BbsId := UpperCase(ChangeFileExt(ExtractFileName(ExcludeTrailingPathDelimiter(Path)), ''));

    Messages := ParseMessages(FMessagesDat, False, Warnings);

    B := Files.Get('HEADERS.DAT');
    if B <> nil then Headers := ParseHeadersDat(BytesToStr(B)) else Headers := nil;
    try
      for M in Messages do
        if (Headers <> nil) and Headers.TryGetValue(M.HeaderOffset, H) then ApplyHeaders(M, H)
        else ApplyLeadingLines(M);
    finally
      Headers.Free;
    end;

    // Conference list from CONTROL.DAT, plus any conference messages use but it forgot.
    Known := TList<Integer>.Create;
    Extra := TList<Integer>.Create;
    try
      for C in Control.Conferences do
        if not Known.Contains(C.Number) then
        begin
          Known.Add(C.Number);
          Conferences.Add(C);
        end;
      for M in Messages do
        if not Known.Contains(M.Conference) and not Extra.Contains(M.Conference) then Extra.Add(M.Conference);
      Extra.Sort;
      for N in Extra do
      begin
        C.Number := N;
        C.Name := 'Conference ' + IntToStr(N);
        Conferences.Add(C);
      end;
    finally
      Known.Free;
      Extra.Free;
    end;

    for I := 0 to Files.Names.Count - 1 do
    begin
      Name := Files.Names[I];
      if IsCoreFile(Name) then Continue;
      B := Files.Get(Name);
      // NEWFILES.DAT is kept even when empty, so 'no new files' can be shown.
      if LooksLikeText(B) or SameText(Name, 'NEWFILES.DAT') then
      begin
        TextFileNames.Add(Name);
        TextFiles.Add(UpperCase(Name), B);
      end;
    end;
    for I := 0 to TextFileNames.Count - 1 do
      TextFileNames.Objects[I] := TObject(PtrInt(FileOrder(TextFileNames[I])));
    TextFileNames.CustomSort(CompareFiles);
  finally
    Files.Free;
  end;
end;

destructor TQwkPacket.Destroy;
begin
  Control.Free;
  Door.Free;
  ToReader.Free;
  Conferences.Free;
  Messages.Free;
  Warnings.Free;
  TextFileNames.Free;
  TextFiles.Free;
  inherited;
end;

procedure TQwkPacket.ApplyHeaders(M: TQwkMessage; H: TStringList);
var
  V: string;
begin
  V := H.Values['To'];      if V <> '' then M.ToName := SmartToUtf8(V);
  V := H.Values['From'];    if V <> '' then M.FromName := SmartToUtf8(V);
  V := H.Values['Subject']; if V <> '' then M.Subject := SmartToUtf8(V);
  M.MessageId := H.Values['Message-ID'];
  M.InReplyTo := H.Values['In-Reply-To'];
  V := LowerCase(H.Values['Utf8']);
  M.IsUtf8 := (V <> '') and ((V[1] = 't') or (V = '1'));
end;

procedure TQwkPacket.ApplyLeadingLines(M: TQwkMessage);
var
  Len, LastNl: Integer;
  Head: string;
  P: TParsedBody;
  K: TKludge;
begin
  // Only the first few lines matter (QWKE headers, leading MSGID/REPLY kludges).
  if M.BodyLength = 0 then Exit;
  if not (FMessagesDat[M.BodyOffset] in [Ord('T'), Ord('F'), Ord('S'), Ord('@'), 1]) then Exit;
  Len := M.BodyLength;
  if Len > 640 then Len := 640;
  Head := DecodeBody(BytesToStrRange(FMessagesDat, M.BodyOffset, Len), M.IsUtf8);
  if Len < M.BodyLength then
  begin
    LastNl := LastDelimiter(#10, Head);
    if LastNl > 0 then SetLength(Head, LastNl - 1); // drop a line cut in half
  end;
  P := ParseBody(Head);
  if P.QwkeTo <> '' then M.ToName := Cp437ToUtf8(P.QwkeTo);
  if P.QwkeFrom <> '' then M.FromName := Cp437ToUtf8(P.QwkeFrom);
  if P.QwkeSubject <> '' then M.Subject := Cp437ToUtf8(P.QwkeSubject);
  for K in P.Kludges do
    if (K.Key = 'MSGID') and (M.MessageId = '') then M.MessageId := Trim(K.Value)
    else if (K.Key = 'REPLY') and (M.InReplyTo = '') then M.InReplyTo := Trim(K.Value);
end;

function TQwkPacket.FileOrder(const Name: string): Integer;
var
  U: string;
begin
  U := UpperCase(Name);
  if SameText(Name, Control.WelcomeFile) then Result := 0
  else if SameText(Name, Control.NewsFile) then Result := 1
  else if Copy(U, 1, 4) = 'BLT-' then Result := 2
  else if U = 'NEWFILES.DAT' then Result := 3
  else if SameText(Name, Control.GoodbyeFile) then Result := 9
  else Result := 5;
end;

function CompareFiles(List: TStringList; A, B: Integer): Integer;
begin
  Result := PtrInt(List.Objects[A]) - PtrInt(List.Objects[B]);
  if Result = 0 then Result := CompareText(List[A], List[B]);
end;

function TQwkPacket.FileLabel(const Name: string): string;
var
  U: string;
begin
  U := UpperCase(Name);
  if SameText(Name, Control.WelcomeFile) then Result := 'Welcome screen'
  else if SameText(Name, Control.NewsFile) then Result := 'News'
  else if SameText(Name, Control.GoodbyeFile) then Result := 'Goodbye screen'
  else if U = 'NEWFILES.DAT' then Result := 'New files'
  else if Copy(U, 1, 4) = 'BLT-' then Result := 'Bulletin ' + Copy(Name, LastDelimiter('.', Name) + 1, MaxInt)
  else if U = 'SESSION.TXT' then Result := 'Session log'
  else Result := Name;
end;
function TQwkPacket.SupportsQwke: Boolean;
begin
  Result := (ToReader <> nil) or
            ((Door <> nil) and ((Pos('SYNCHRONET', UpperCase(Door.Door)) > 0) or (Pos('MYSTIC', UpperCase(Door.Door)) > 0)));
end;

function TQwkPacket.UserName: string;
begin
  if (ToReader <> nil) and (ToReader.Alias <> '') then Result := ToReader.Alias
  else Result := Control.UserName;
end;

function TQwkPacket.DoorName: string;
begin
  if Door <> nil then Result := Door.Door else Result := 'unknown door';
end;

function TQwkPacket.RawBody(M: TQwkMessage): string;
begin
  Result := DecodeBody(BytesToStrRange(FMessagesDat, M.BodyOffset, M.BodyLength), M.IsUtf8);
end;

function TQwkPacket.Body(M: TQwkMessage): TParsedBody;
begin
  Result := ParseBody(RawBody(M));
end;

function TQwkPacket.ConferenceName(Number: Integer): string;
var
  C: TQwkConference;
begin
  for C in Conferences do
    if C.Number = Number then Exit(C.Name);
  Result := 'Conference ' + IntToStr(Number);
end;

function TQwkPacket.TextFile(const Name: string): string;
var
  B: TBytes;
begin
  if TextFiles.TryGetValue(UpperCase(Name), B) then Result := BytesToStr(B) else Result := '';
end;

end.
