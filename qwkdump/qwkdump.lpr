{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ qwkdump - inspect QWK packets from the command line (test tool for the core units). }
program qwkdump;

{$mode delphi}{$H+}
{$apptype console}

uses
  {$ifdef windows} Windows, {$endif}
  SysUtils, Classes, Generics.Collections, DateUtils,
  QwkCp437, QwkText, QwkColors, QwkArchive, QwkControl, QwkMessages, QwkPacket,
  QwkThreads, QwkReplies, QwkTaglines, QwkBase;

var
  P: TQwkPacket;
  Opt: string;
  LoadMs: Int64;
  T0: TDateTime;

procedure Out(const S: string);
begin
  WriteLn(S);
end;

function Arg(I: Integer): Integer;
begin
  Result := StrToInt(ParamStr(I));
end;

function Clip(const S: string; N: Integer): string;
begin
  if Length(S) <= N then Result := S else Result := Copy(S, 1, N - 1) + '~';
end;

function ConfList(Conf: Integer): TList<TQwkMessage>;
var
  M: TQwkMessage;
begin
  Result := TList<TQwkMessage>.Create;
  for M in P.Messages do
    if M.Conference = Conf then Result.Add(M);
end;

procedure Summary;
var
  C: TControlDat;
  Counts: TDictionary<Integer, Integer>;
  Keys: TList<Integer>;
  M: TQwkMessage;
  K, N: Integer;
  W: string;
begin
  C := P.Control;
  Out(Format('Packet   : %s  (loaded in %d ms)', [P.SourcePath, LoadMs]));
  Out(Format('BBS      : %s [%s]  %s  %s', [C.BbsName, P.BbsId, C.City, C.Phone]));
  Out('Sysop    : ' + C.Sysop);
  if (P.ToReader <> nil) and (P.ToReader.Alias <> '') then
    Out('User     : ' + C.UserName + '  (alias ' + P.ToReader.Alias + ')')
  else
    Out('User     : ' + C.UserName);
  Out('Created  : ' + C.PacketDate);
  if P.Door <> nil then
    Out(Format('Door     : %s %s  control ''%s''  types: %s',
      [P.Door.Door, P.Door.Version, P.Door.ControlName, StringReplace(Trim(P.Door.ControlTypes.Text), LineEnding, ',', [rfReplaceAll])]));
  if P.SupportsQwke then Out('QWKE     : yes') else Out('QWKE     : no');
  Out(Format('Messages : %d (CONTROL.DAT says %d)  in %d conferences', [P.Messages.Count, C.TotalMessages, P.Conferences.Count]));
  Out('Extras   : ' + StringReplace(Trim(P.TextFileNames.Text), LineEnding, ', ', [rfReplaceAll]));
  for W in P.Warnings do Out('WARNING  : ' + W);
  Out('');

  Counts := TDictionary<Integer, Integer>.Create;
  Keys := TList<Integer>.Create;
  try
    for M in P.Messages do
      if Counts.TryGetValue(M.Conference, N) then Counts[M.Conference] := N + 1
      else begin Counts.Add(M.Conference, 1); Keys.Add(M.Conference); end;
    Keys.Sort;
    for K in Keys do
      Out(Format('  %5d  %-40s %6d', [K, Clip(P.ConferenceName(K), 40), Counts[K]]));
  finally
    Counts.Free;
    Keys.Free;
  end;
end;

procedure List(Conf: Integer);
var
  M: TQwkMessage;
  L: TList<TQwkMessage>;
begin
  L := ConfList(Conf);
  try
    for M in L do
      Out(Format('%7d %s %s  %-22s %-22s %s', [M.Number, M.Status, FormatDateTime('yyyy-mm-dd hh:nn', M.Date),
        Clip(M.FromName, 22), Clip(M.ToName, 22), M.Subject]));
  finally
    L.Free;
  end;
end;

procedure Thread(Conf: Integer);
var
  L: TList<TQwkMessage>;
  Item: TThreadItem;
begin
  L := ConfList(Conf);
  try
    for Item in ThreadMessages(L) do
      Out(Format('%7d %s%s  (%s)', [Item.Msg.Number, StringOfChar(' ', Item.Depth * 2), Item.Msg.Subject, Item.Msg.FromName]));
  finally
    L.Free;
  end;
end;

procedure Show(Conf, Num: Integer);
var
  M, Found: TQwkMessage;
  B: TParsedBody;
  K: TKludge;
begin
  Found := nil;
  for M in P.Messages do
    if (M.Conference = Conf) and (M.Number = Num) then begin Found := M; Break; end;
  if Found = nil then begin Out('no such message'); Halt(3); end;
  B := P.Body(Found);
  Out('From: ' + Found.FromName);
  Out('To:   ' + Found.ToName);
  Out('Subj: ' + Found.Subject);
  Out(Format('Date: %s  #%d ref %d  status ''%s''', [FormatDateTime('yyyy-mm-dd hh:nn', Found.Date), Found.Number, Found.ReplyTo, Found.Status]));
  for K in B.Kludges do Out('@' + K.Key + ': ' + Cp437ToUtf8(K.Value));
  Out(StringOfChar('-', 79));
  Out(Cp437ToUtf8(StripCodes(B.Text)));
end;

procedure Check;
var
  M: TQwkMessage;
  B: TParsedBody;
  Cells: TCellLines;
  Chars, LinesN, Kl: Int64;
  I: Integer;
begin
  T0 := Now;
  Chars := 0; LinesN := 0; Kl := 0;
  for M in P.Messages do
  begin
    B := P.Body(M);
    Cells := RenderCells(B.Text, True);
    Inc(Chars, Length(B.Text));
    Inc(LinesN, Length(Cells));
    Inc(Kl, Length(B.Kludges));
  end;
  I := MilliSecondsBetween(Now, T0);
  Out(Format('decoded %d bodies: %d chars, %d screen lines, %d kludge lines in %d ms', [P.Messages.Count, Chars, LinesN, Kl, I]));
end;

procedure Taglines(Limit: Integer);
var
  M: TQwkMessage;
  Tag: string;
  Found: Integer;
  Distinct: TDictionary<string, Boolean>;
begin
  Found := 0;
  Distinct := TDictionary<string, Boolean>.Create;
  try
    for M in P.Messages do
    begin
      Tag := FindTagline(StripCodes(P.Body(M).Text));
      if Tag = '' then Continue;
      Inc(Found);
      if not Distinct.ContainsKey(LowerCase(Tag)) then
      begin
        Distinct.Add(LowerCase(Tag), True);
        if Distinct.Count <= Limit then Out('  ' + Tag);
      end;
    end;
    Out(Format('%d of %d messages have a tagline; %d distinct', [Found, P.Messages.Count, Distinct.Count]));
  finally
    Distinct.Free;
  end;
end;

procedure ArtReport(Limit: Integer);
const
  Names: array[TMessageLayout] of string = ('text (wrapped)', 'table/framed (not wrapped)', 'ANSI art (not wrapped, black pane)');
var
  M: TQwkMessage;
  L: TMessageLayout;
  Counts: array[TMessageLayout] of Integer;
  Shown: Integer;
begin
  FillChar(Counts, SizeOf(Counts), 0);
  Shown := 0;
  for M in P.Messages do
  begin
    L := ClassifyLayout(P.Body(M).Text);
    Inc(Counts[L]);
    if (L = mlArt) and (Shown < Limit) then
    begin
      Out(Format('  art  %5d #%-6d %-22s %s', [M.Conference, M.Number, Clip(M.FromName, 22), M.Subject]));
      Inc(Shown);
    end;
  end;
  for L := Low(TMessageLayout) to High(TMessageLayout) do
    Out(Format('%7d  %s', [Counts[L], Names[L]]));
end;
procedure ImportTest(const Dir: string);
var
  B: TMessageBase;
  Reason: string;
  R: TImportResult;
  Stored: TQwkMessageList;
  Packets: TDictionary<Integer, TPacketInfo>;
  Info: TPacketInfo;
  ByKey: TDictionary<string, TQwkMessage>;
  M, S: TQwkMessage;
  Same, Diff, Missing: Integer;
  T: TDateTime;
begin
  T := Now;
  B := TMessageBase.Open(Dir, P.BbsId, Reason);
  if B = nil then begin Out('message base unavailable: ' + Reason); Halt(4); end;
  try
    Out(Format('base %s opened in %d ms (%d messages already stored)', [B.Path, MilliSecondsBetween(Now, T), B.MessageCount]));
    T := Now;
    R := B.Import(P);
    Out(Format('import #1: %d in packet, %d added, packet id %d, %d ms', [R.InPacket, R.Added, R.PacketId, MilliSecondsBetween(Now, T)]));
    T := Now;
    R := B.Import(P);
    Out(Format('import #2: %d in packet, %d added (expect 0), %d ms', [R.InPacket, R.Added, MilliSecondsBetween(Now, T)]));

    T := Now;
    Stored := B.LoadMessages;
    Out(Format('loaded %d headers in %d ms', [Stored.Count, MilliSecondsBetween(Now, T)]));
    ByKey := TDictionary<string, TQwkMessage>.Create;
    try
      for S in Stored do ByKey.AddOrSetValue(Format('%d:%d:%s:%s', [S.Conference, S.Number, S.RawDate, S.FromName]), S);
      Same := 0; Diff := 0; Missing := 0;
      T := Now;
      for M in P.Messages do
        if ByKey.TryGetValue(Format('%d:%d:%s:%s', [M.Conference, M.Number, M.RawDate, M.FromName]), S) then
        begin
          if B.LoadBody(S.DbId) = P.RawBody(M) then Inc(Same) else Inc(Diff);
        end
        else Inc(Missing);
      Out(Format('bodies: %d identical, %d different, %d not found (%d ms)', [Same, Diff, Missing, MilliSecondsBetween(Now, T)]));
    finally
      ByKey.Free;
      Stored.Free;
    end;

    Packets := B.LoadPackets;
    try
      for Info in Packets.Values do
        Out(Format('  packet %d: %s dated %s, imported %s, %d messages, %d new',
          [Info.Id, Info.FileName, Info.PacketDate, FormatDateTime('yyyy-mm-dd hh:nn', Info.ImportedAt), Info.InPacket, Info.Added]));
    finally
      Packets.Free;
    end;
    Out('meta: bbs_name=' + B.GetMeta('bbs_name') + '  reply_name=' + B.GetMeta('reply_name') + '  qwke=' + B.GetMeta('qwke'));
  finally
    B.Free;
  end;
end;

procedure RepTest(const OutPath: string);
var
  First, M: TQwkMessage;
  Replies: TReplyList;
  R: TReplyMessage;
  Files: TPacketFiles;
  Data: TBytes;
  Back: TQwkMessageList;
  Warn: TStringList;
  B: TParsedBody;
  Plain, ToS, SubjS: string;
begin
  First := nil;
  for M in P.Messages do
    if M.Conference <> 0 then begin First := M; Break; end;
  Plain := StripCodes(P.Body(First).Text);

  Replies := TReplyList.Create(True);
  Warn := TStringList.Create;
  try
    R := TReplyMessage.Create;
    R.Conference := First.Conference; R.ToName := First.FromName; R.FromName := P.UserName;
    R.Subject := ReSubject(First.Subject); R.ReplyTo := First.Number;
    R.Body := QuoteMessage(First.FromName, First.ToName, Plain) + #10'Test reply. Ünïcödé → CP437 ░▒▓'#10;
    Replies.Add(R);
    R := TReplyMessage.Create;
    R.Conference := First.Conference; R.ToName := 'A Very Long Recipient Name Over 25'; R.FromName := P.UserName;
    R.Subject := 'A subject line that is definitely longer than twenty-five'; R.IsPrivate := True; R.Body := 'Second.';
    Replies.Add(R);
    WriteRepFile(OutPath, P.BbsId, Replies, P.SupportsQwke);

    Files := ReadPacketFiles(OutPath);
    try
      Data := Files.Get(P.BbsId + '.MSG');
      Out(Format('%s: entry %s, %d bytes, block0 ''%s''', [OutPath, Files.Names[0], Length(Data), Trim(BytesToStrRange(Data, 0, 16))]));
      for ToS in Files.Warnings do Out('  zip warning: ' + ToS);
    finally
      Files.Free;
    end;

    Back := ParseMessages(Data, True, Warn);
    try
      for M in Back do
      begin
        B := ParseBody(DecodeBody(BytesToStrRange(Data, M.BodyOffset, M.BodyLength), False));
        if B.QwkeTo <> '' then ToS := Cp437ToUtf8(B.QwkeTo) else ToS := M.ToName;
        if B.QwkeSubject <> '' then SubjS := Cp437ToUtf8(B.QwkeSubject) else SubjS := M.Subject;
        Out(Format('  conf %d ''%s'' to ''%s'' subj ''%s'' ref %d blocks %d', [M.Conference, M.Status, ToS, SubjS, M.ReplyTo, M.Blocks]));
        Out('  | ' + StringReplace(Cp437ToUtf8(B.Text), #10, LineEnding + '  | ', [rfReplaceAll]));
      end;
      for ToS in Warn do Out('  warning: ' + ToS);
    finally
      Back.Free;
    end;
  finally
    Replies.Free;
    Warn.Free;
  end;
end;

begin
  // Strings are UTF-8 everywhere, as in the Lazarus GUI.
  DefaultSystemCodePage := CP_UTF8;
  {$ifdef windows} SetConsoleOutputCP(CP_UTF8); {$endif}
  if ParamCount = 0 then
  begin
    Out('qwkdump <packet.qwk | folder> [option]');
    Out('  (no option)         packet summary');
    Out('  --list <conf>       message headers in a conference');
    Out('  --thread <conf>     a conference as reply threads');
    Out('  --show <conf> <num> one message as plain text');
    Out('  --check             decode and render every body');
    Out('  --taglines [n]      find taglines, print the first n distinct');
    Out('  --rep-test <out>    write a sample .REP and read it back');
    Out('  --import <dir>      import into the message base in <dir> and verify');
    Out('  --art [n]           how messages are laid out: text / table / ANSI art');
    Halt(1);
  end;

  T0 := Now;
  try
    P := TQwkPacket.Load(ParamStr(1));
  except
    on E: Exception do begin WriteLn(StdErr, 'error: ', E.Message); Halt(2); end;
  end;
  LoadMs := MilliSecondsBetween(Now, T0);

  Opt := ParamStr(2);
  try
    if Opt = '' then Summary
    else if Opt = '--list' then List(Arg(3))
    else if Opt = '--thread' then Thread(Arg(3))
    else if Opt = '--show' then Show(Arg(3), Arg(4))
    else if Opt = '--check' then Check
    else if Opt = '--taglines' then begin if ParamCount >= 3 then Taglines(Arg(3)) else Taglines(40); end
    else if Opt = '--rep-test' then RepTest(ParamStr(3))
    else if Opt = '--import' then ImportTest(ParamStr(3))
    else if Opt = '--art' then begin if ParamCount >= 3 then ArtReport(Arg(3)) else ArtReport(15); end
    else begin WriteLn(StdErr, 'unknown option ', Opt); Halt(1); end;
  finally
    P.Free;
  end;
end.
