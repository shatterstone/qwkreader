{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ The message base: one SQLite file per BBS (messages\BBSID.db) that keeps every message
  from every packet, so history survives from one packet to the next.

  It is a cache. Nothing else depends on it: read flags, the reply queue and taglines
  live in their own files. If a .db file is missing it is created; if it is damaged,
  or SQLite cannot be loaded, Open returns nil with a reason and the reader carries on
  with just the packet. Deleting a .db file only loses message history. }
unit QwkBase;

{$mode delphi}{$H+}

interface

uses SysUtils, Classes, Generics.Collections, sqlite3dyn, QwkControl, QwkMessages, QwkPacket;

const
  SchemaVersion = 1;

type
  EMessageBase = class(Exception);

  TPacketInfo = record
    Id: Integer;
    FileName: string;     // e.g. TTBMAIL.QWK
    PacketDate: string;   // as written in CONTROL.DAT
    ImportedAt: TDateTime;
    InPacket, Added: Integer;
  end;

  TImportResult = record
    PacketId: Integer;
    InPacket, Added: Integer;
  end;

  TMessageBase = class
  private
    FDb: psqlite3;
    FPath: string;
    procedure Check(Rc: Integer; const What: string);
    procedure Exec(const Sql: string);
    function Prepare(const Sql: string): psqlite3_stmt;
    function QueryString(const Sql: string): string;
    function QueryInt(const Sql: string): Int64;
    procedure CreateSchema;
    procedure SetMeta(const Key, Value: string);
  public
    { Opens (creating if needed) the message base for a BBS. Returns nil and sets
      Reason if it cannot be used; never raises. }
    class function Open(const Dir, BbsId: string; out Reason: string): TMessageBase;
    class function FileFor(const Dir, BbsId: string): string;
    { Lists the BBS IDs that have a message base in Dir. }
    class procedure ListBases(const Dir: string; Ids: TStrings);
    destructor Destroy; override;

    function Import(P: TQwkPacket): TImportResult;
    function LoadMessages: TQwkMessageList;
    function LoadBody(DbId: Int64): string;   // CP437, as DecodeBody returns it
    function LoadPackets: TDictionary<Integer, TPacketInfo>;
    function LoadConferences: TQwkConferenceArray;
    function GetMeta(const Key: string): string;
    function MessageCount: Integer;
    property Path: string read FPath;
  end;

{ Loads the SQLite library once. False (with a reason) if it is not available. }
function SqliteReady(out Reason: string): Boolean;

implementation

uses ctypes, zstream, QwkStorage, QwkText, QwkArchive;

var
  LibState: Integer = 0;   // 0 untried, 1 loaded, -1 failed
  LibReason: string = '';

function SqliteReady(out Reason: string): Boolean;
const
  {$if defined(windows)}
  Names: array[0..1] of string = ('sqlite3.dll', 'winsqlite3.dll');
  {$elseif defined(darwin)}
  Names: array[0..1] of string = ('libsqlite3.dylib', '/usr/lib/libsqlite3.dylib');
  {$else}
  Names: array[0..1] of string = ('libsqlite3.so.0', 'libsqlite3.so');
  {$endif}
var
  N: string;
begin
  if LibState = 0 then
  begin
    LibState := -1;
    LibReason := 'SQLite library not found (tried ' + Names[0] + ', ' + Names[1] + ').';
    for N in Names do
      if TryInitializeSqlite(UnicodeString(N)) >= 0 then
      begin
        if Assigned(sqlite3_open_v2) and Assigned(sqlite3_prepare_v2) then
        begin
          LibState := 1;
          LibReason := '';
          Break;
        end;
        ReleaseSqlite;
      end;
  end;
  Reason := LibReason;
  Result := LibState = 1;
end;

{ compression of bodies (zlib) }

function Compress(const S: string): TBytes;
var
  Dest: TBytesStream;
  Z: TCompressionStream;
begin
  Dest := TBytesStream.Create;
  try
    Z := TCompressionStream.Create(clDefault, Dest);
    try
      if S <> '' then Z.WriteBuffer(S[1], Length(S));
    finally
      Z.Free;
    end;
    Result := Copy(Dest.Bytes, 0, Dest.Size);
  finally
    Dest.Free;
  end;
end;

function Decompress(P: Pointer; Len: Integer): string;
var
  Src: TMemoryStream;
  Z: TDecompressionStream;
  Buf: array[0..65535] of Byte;
  Got, N: Integer;
begin
  Result := '';
  if Len <= 0 then Exit;
  Src := TMemoryStream.Create;
  try
    Src.WriteBuffer(P^, Len);
    Src.Position := 0;
    Z := TDecompressionStream.Create(Src);
    try
      repeat
        Got := Z.Read(Buf, SizeOf(Buf));
        if Got > 0 then
        begin
          N := Length(Result);
          SetLength(Result, N + Got);
          Move(Buf[0], Result[N + 1], Got);
        end;
      until Got <= 0;
    finally
      Z.Free;
    end;
  finally
    Src.Free;
  end;
end;

{ statement helpers }

function ColText(St: psqlite3_stmt; Col: Integer): string;
var
  P: PAnsiChar;
  N: Integer;
begin
  P := sqlite3_column_text(St, Col);
  N := sqlite3_column_bytes(St, Col);
  SetLength(Result, N);
  if N > 0 then Move(P^, Result[1], N);
end;

procedure BindText(St: psqlite3_stmt; Idx: Integer; const S: string);
begin
  if S = '' then sqlite3_bind_text(St, Idx, '', 0, sqlite3_destructor_type(SQLITE_TRANSIENT))
  else sqlite3_bind_text(St, Idx, PAnsiChar(S), Length(S), sqlite3_destructor_type(SQLITE_TRANSIENT));
end;

{ TMessageBase }

class function TMessageBase.FileFor(const Dir, BbsId: string): string;
begin
  Result := IncludeTrailingPathDelimiter(Dir) + SafeFileName(UpperCase(BbsId)) + '.db';
end;

class procedure TMessageBase.ListBases(const Dir: string; Ids: TStrings);
var
  SR: TSearchRec;
begin
  if FindFirst(IncludeTrailingPathDelimiter(Dir) + '*.db', faAnyFile, SR) = 0 then
  try
    repeat
      Ids.Add(ChangeFileExt(SR.Name, ''));
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
end;

procedure TMessageBase.Check(Rc: Integer; const What: string);
begin
  if Rc in [SQLITE_OK, SQLITE_ROW, SQLITE_DONE] then Exit;
  if FDb <> nil then
    raise EMessageBase.CreateFmt('%s: %s', [What, string(sqlite3_errmsg(FDb))])
  else
    raise EMessageBase.CreateFmt('%s: SQLite error %d', [What, Rc]);
end;

procedure TMessageBase.Exec(const Sql: string);
var
  Err: PAnsiChar;
  Msg: string;
begin
  Err := nil;
  if sqlite3_exec(FDb, PAnsiChar(Sql), nil, nil, @Err) <> SQLITE_OK then
  begin
    if Err <> nil then Msg := string(Err) else Msg := string(sqlite3_errmsg(FDb));
    if Err <> nil then sqlite3_free(Err);
    raise EMessageBase.Create(Msg);
  end;
end;

function TMessageBase.Prepare(const Sql: string): psqlite3_stmt;
begin
  Result := nil;
  Check(sqlite3_prepare_v2(FDb, PAnsiChar(Sql), -1, @Result, nil), 'prepare');
end;

function TMessageBase.QueryString(const Sql: string): string;
var
  St: psqlite3_stmt;
begin
  Result := '';
  St := Prepare(Sql);
  try
    if sqlite3_step(St) = SQLITE_ROW then Result := ColText(St, 0);
  finally
    sqlite3_finalize(St);
  end;
end;

function TMessageBase.QueryInt(const Sql: string): Int64;
var
  St: psqlite3_stmt;
begin
  Result := 0;
  St := Prepare(Sql);
  try
    if sqlite3_step(St) = SQLITE_ROW then Result := sqlite3_column_int64(St, 0);
  finally
    sqlite3_finalize(St);
  end;
end;

procedure TMessageBase.CreateSchema;
begin
  Exec('BEGIN');
  try
    Exec('CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT)');
    Exec('CREATE TABLE IF NOT EXISTS packets (' +
         ' id INTEGER PRIMARY KEY,' +
         ' file_name TEXT NOT NULL,' +           // packet file the messages came from
         ' packet_date TEXT NOT NULL,' +         // creation date from CONTROL.DAT
         ' imported_at TEXT NOT NULL,' +
         ' messages_in_packet INTEGER NOT NULL,' +
         ' messages_added INTEGER NOT NULL)');
    Exec('CREATE TABLE IF NOT EXISTS conferences (number INTEGER PRIMARY KEY, name TEXT NOT NULL)');
    Exec('CREATE TABLE IF NOT EXISTS messages (' +
         ' id INTEGER PRIMARY KEY,' +
         ' conference INTEGER NOT NULL,' +
         ' number INTEGER NOT NULL,' +
         ' status TEXT, raw_date TEXT, raw_time TEXT,' +
         ' to_name TEXT, from_name TEXT, subject TEXT,' +
         ' reply_to INTEGER, message_id TEXT, in_reply_to TEXT,' +
         ' packet_id INTEGER NOT NULL REFERENCES packets(id),' +  // first packet it arrived in
         ' body BLOB NOT NULL,' +                                 // zlib-compressed CP437 text
         ' UNIQUE (conference, number, raw_date, from_name))');
    Exec('CREATE INDEX IF NOT EXISTS messages_by_conference ON messages (conference, number)');
    Exec('PRAGMA user_version = ' + IntToStr(SchemaVersion));
    Exec('COMMIT');
  except
    Exec('ROLLBACK');
    raise;
  end;
end;

class function TMessageBase.Open(const Dir, BbsId: string; out Reason: string): TMessageBase;
var
  B: TMessageBase;
  Version: Int64;
  Health: string;
begin
  Result := nil;
  Reason := '';
  if not SqliteReady(Reason) then Exit;

  B := TMessageBase.Create;
  try
    B.FPath := FileFor(Dir, BbsId);
    ForceDirectories(Dir);
    B.Check(sqlite3_open_v2(PAnsiChar(B.FPath), @B.FDb, SQLITE_OPEN_READWRITE or SQLITE_OPEN_CREATE, nil), 'open');
    sqlite3_busy_timeout(B.FDb, 3000);

    Health := B.QueryString('PRAGMA quick_check(1)');
    if Health <> 'ok' then
    begin
      Health := Trim(StringReplace(Health, '*** in database main ***', '', []));
      if Pos(#10, Health) > 0 then Health := Copy(Health, 1, Pos(#10, Health) - 1);
      raise EMessageBase.Create('the database is damaged (' + Trim(Health) + ')');
    end;

    Version := B.QueryInt('PRAGMA user_version');
    if Version > SchemaVersion then
      raise EMessageBase.CreateFmt('it was made by a newer QwkReader (schema %d)', [Version]);
    B.CreateSchema;
    Result := B;
  except
    on E: Exception do
    begin
      Reason := E.Message;
      B.Free;
    end;
  end;
end;

destructor TMessageBase.Destroy;
begin
  if FDb <> nil then sqlite3_close(FDb);
  inherited;
end;

procedure TMessageBase.SetMeta(const Key, Value: string);
var
  St: psqlite3_stmt;
begin
  St := Prepare('INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)');
  try
    BindText(St, 1, Key);
    BindText(St, 2, Value);
    Check(sqlite3_step(St), 'meta');
  finally
    sqlite3_finalize(St);
  end;
end;

function TMessageBase.GetMeta(const Key: string): string;
var
  St: psqlite3_stmt;
begin
  Result := '';
  St := Prepare('SELECT value FROM meta WHERE key = ?');
  try
    BindText(St, 1, Key);
    if sqlite3_step(St) = SQLITE_ROW then Result := ColText(St, 0);
  finally
    sqlite3_finalize(St);
  end;
end;

function TMessageBase.Import(P: TQwkPacket): TImportResult;
var
  St, Exists: psqlite3_stmt;
  M: TQwkMessage;
  C: TQwkConference;
  FileName: string;
  Body: TBytes;
begin
  Result := Default(TImportResult);
  Result.InPacket := P.Messages.Count;
  FileName := ExtractFileName(ExcludeTrailingPathDelimiter(P.SourcePath));

  Exec('BEGIN');
  try
    // BBS details, so the base can be opened later without a packet.
    SetMeta('bbs_id', P.BbsId);
    SetMeta('bbs_name', P.Control.BbsName);
    SetMeta('user_name', P.Control.UserName);
    SetMeta('reply_name', P.UserName);
    SetMeta('door', P.DoorName);
    SetMeta('qwke', IntToStr(Ord(P.SupportsQwke)));

    St := Prepare('INSERT OR REPLACE INTO conferences (number, name) VALUES (?, ?)');
    try
      for C in P.Conferences do
        if not SameText(C.Name, 'Conference ' + IntToStr(C.Number)) then
        begin
          sqlite3_reset(St);
          sqlite3_bind_int(St, 1, C.Number);
          BindText(St, 2, C.Name);
          Check(sqlite3_step(St), 'conference');
        end;
    finally
      sqlite3_finalize(St);
    end;

    // The same packet opened again reuses its record instead of logging a new one.
    St := Prepare('SELECT id FROM packets WHERE file_name = ? AND packet_date = ?');
    try
      BindText(St, 1, FileName);
      BindText(St, 2, P.Control.PacketDate);
      if sqlite3_step(St) = SQLITE_ROW then Result.PacketId := sqlite3_column_int(St, 0);
    finally
      sqlite3_finalize(St);
    end;

    if Result.PacketId = 0 then
    begin
      St := Prepare('INSERT INTO packets (file_name, packet_date, imported_at, messages_in_packet, messages_added) ' +
                    'VALUES (?, ?, ?, ?, 0)');
      try
        BindText(St, 1, FileName);
        BindText(St, 2, P.Control.PacketDate);
        BindText(St, 3, FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
        sqlite3_bind_int(St, 4, P.Messages.Count);
        Check(sqlite3_step(St), 'packet');
      finally
        sqlite3_finalize(St);
      end;
      Result.PacketId := sqlite3_last_insert_rowid(FDb);
    end;

    Exists := Prepare('SELECT 1 FROM messages WHERE conference = ? AND number = ? AND raw_date = ? AND from_name = ?');
    St := Prepare('INSERT OR IGNORE INTO messages (conference, number, status, raw_date, raw_time, to_name, ' +
                  'from_name, subject, reply_to, message_id, in_reply_to, packet_id, body) ' +
                  'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)');
    try
      for M in P.Messages do
      begin
        // Skip messages already stored (cheaper than compressing them again).
        sqlite3_reset(Exists);
        sqlite3_bind_int(Exists, 1, M.Conference);
        sqlite3_bind_int(Exists, 2, M.Number);
        BindText(Exists, 3, M.RawDate);
        BindText(Exists, 4, M.FromName);
        if sqlite3_step(Exists) = SQLITE_ROW then Continue;

        sqlite3_reset(St);
        sqlite3_bind_int(St, 1, M.Conference);
        sqlite3_bind_int(St, 2, M.Number);
        BindText(St, 3, M.Status);
        BindText(St, 4, M.RawDate);
        BindText(St, 5, M.RawTime);
        BindText(St, 6, M.ToName);
        BindText(St, 7, M.FromName);
        BindText(St, 8, M.Subject);
        sqlite3_bind_int(St, 9, M.ReplyTo);
        BindText(St, 10, M.MessageId);
        BindText(St, 11, M.InReplyTo);
        sqlite3_bind_int(St, 12, Result.PacketId);
        Body := Compress(P.RawBody(M));
        sqlite3_bind_blob(St, 13, @Body[0], Length(Body), sqlite3_destructor_type(SQLITE_TRANSIENT));
        Check(sqlite3_step(St), 'message');
        Inc(Result.Added, sqlite3_changes(FDb));
      end;
    finally
      sqlite3_finalize(St);
      sqlite3_finalize(Exists);
    end;

    if Result.Added > 0 then
      Exec(Format('UPDATE packets SET messages_added = messages_added + %d WHERE id = %d', [Result.Added, Result.PacketId]));
    Exec('COMMIT');
  except
    Exec('ROLLBACK');
    raise;
  end;
end;

function TMessageBase.LoadMessages: TQwkMessageList;
var
  St: psqlite3_stmt;
  M: TQwkMessage;
  S: string;
begin
  Result := TQwkMessageList.Create(True);
  St := Prepare('SELECT id, conference, number, status, raw_date, raw_time, to_name, from_name, subject, ' +
                'reply_to, message_id, in_reply_to, packet_id FROM messages ORDER BY conference, id');
  try
    while sqlite3_step(St) = SQLITE_ROW do
    begin
      M := TQwkMessage.Create;
      M.Index := Result.Count;
      M.DbId := sqlite3_column_int64(St, 0);
      M.Conference := sqlite3_column_int(St, 1);
      M.Number := sqlite3_column_int(St, 2);
      S := ColText(St, 3);
      if S <> '' then M.Status := S[1] else M.Status := ' ';
      M.RawDate := ColText(St, 4);
      M.RawTime := ColText(St, 5);
      M.Date := ParseQwkDate(M.RawDate, M.RawTime);
      M.ToName := ColText(St, 6);
      M.FromName := ColText(St, 7);
      M.Subject := ColText(St, 8);
      M.ReplyTo := sqlite3_column_int(St, 9);
      M.MessageId := ColText(St, 10);
      M.InReplyTo := ColText(St, 11);
      M.PacketId := sqlite3_column_int(St, 12);
      Result.Add(M);
    end;
  finally
    sqlite3_finalize(St);
  end;
end;

function TMessageBase.LoadBody(DbId: Int64): string;
var
  St: psqlite3_stmt;
begin
  Result := '';
  St := Prepare('SELECT body FROM messages WHERE id = ?');
  try
    sqlite3_bind_int64(St, 1, DbId);
    if sqlite3_step(St) = SQLITE_ROW then
      Result := Decompress(sqlite3_column_blob(St, 0), sqlite3_column_bytes(St, 0));
  finally
    sqlite3_finalize(St);
  end;
end;

function TMessageBase.LoadPackets: TDictionary<Integer, TPacketInfo>;
var
  St: psqlite3_stmt;
  I: TPacketInfo;
  FS: TFormatSettings;
begin
  FS := DefaultFormatSettings;
  FS.DateSeparator := '-'; FS.TimeSeparator := ':'; FS.ShortDateFormat := 'yyyy-mm-dd';
  Result := TDictionary<Integer, TPacketInfo>.Create;
  St := Prepare('SELECT id, file_name, packet_date, imported_at, messages_in_packet, messages_added FROM packets');
  try
    while sqlite3_step(St) = SQLITE_ROW do
    begin
      I.Id := sqlite3_column_int(St, 0);
      I.FileName := ColText(St, 1);
      I.PacketDate := ColText(St, 2);
      I.ImportedAt := StrToDateTimeDef(ColText(St, 3), 0, FS);
      I.InPacket := sqlite3_column_int(St, 4);
      I.Added := sqlite3_column_int(St, 5);
      Result.AddOrSetValue(I.Id, I);
    end;
  finally
    sqlite3_finalize(St);
  end;
end;

function TMessageBase.LoadConferences: TQwkConferenceArray;
var
  St: psqlite3_stmt;
  C: TQwkConference;
begin
  Result := nil;
  St := Prepare('SELECT number, name FROM conferences ORDER BY number');
  try
    while sqlite3_step(St) = SQLITE_ROW do
    begin
      C.Number := sqlite3_column_int(St, 0);
      C.Name := ColText(St, 1);
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := C;
    end;
  finally
    sqlite3_finalize(St);
  end;
end;

function TMessageBase.MessageCount: Integer;
begin
  Result := QueryInt('SELECT COUNT(*) FROM messages');
end;

end.
