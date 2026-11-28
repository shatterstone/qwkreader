{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ Reads the files out of a QWK packet: a ZIP archive, or a folder someone already
  extracted. Damaged ZIPs are recovered by walking the local file headers. }
unit QwkArchive;

{$mode delphi}{$H+}

interface

uses SysUtils, Classes, Generics.Collections;

type
  TArchiveKind = (akUnknown, akZip, akArj, akLzh, akRar, akArc, akSevenZip, akZoo);

  EUnsupportedArchive = class(Exception)
  public
    Kind: TArchiveKind;
  end;

  { The files inside a packet, looked up by name without regard to case. }
  TPacketFiles = class
  private
    FData: TDictionary<string, TBytes>;
    FNames: TStringList;
  public
    Warnings: TStringList;
    constructor Create;
    destructor Destroy; override;
    function Add(const Name: string; const Data: TBytes): Boolean;
    function Has(const Name: string): Boolean;
    function Get(const Name: string): TBytes;
    procedure Clear;
    property Names: TStringList read FNames;
  end;

function ReadPacketFiles(const Path: string): TPacketFiles;
function DetectArchive(const D: TBytes): TArchiveKind;
function ArchiveKindName(K: TArchiveKind): string;
function BytesToStr(const B: TBytes): string;
function BytesToStrRange(const B: TBytes; Start, Len: Integer): string;
{ Writes a ZIP holding one file (deflated). Replaces Path only once the new file is complete. }
procedure WriteSingleFileZip(const Path, EntryName: string; const Data: string);

implementation

uses zstream, crc;

const
  MaxFileSize = 512 * 1024 * 1024;
  SigLocal = $04034B50;
  SigCentral = $02014B50;
  SigEnd = $06054B50;

{ TPacketFiles }

constructor TPacketFiles.Create;
begin
  FData := TDictionary<string, TBytes>.Create;
  FNames := TStringList.Create;
  Warnings := TStringList.Create;
end;

destructor TPacketFiles.Destroy;
begin
  FData.Free;
  FNames.Free;
  Warnings.Free;
  inherited;
end;

function TPacketFiles.Add(const Name: string; const Data: TBytes): Boolean;
var
  Key: string;
begin
  Key := UpperCase(Name);
  Result := not FData.ContainsKey(Key);
  if Result then
  begin
    FData.Add(Key, Data);
    FNames.Add(Name);
  end;
end;

function TPacketFiles.Has(const Name: string): Boolean;
begin
  Result := FData.ContainsKey(UpperCase(Name));
end;

function TPacketFiles.Get(const Name: string): TBytes;
begin
  if not FData.TryGetValue(UpperCase(Name), Result) then Result := nil;
end;

procedure TPacketFiles.Clear;
begin
  FData.Clear;
  FNames.Clear;
end;

{ helpers }

function BytesToStr(const B: TBytes): string;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then Move(B[0], Result[1], Length(B));
end;

function BytesToStrRange(const B: TBytes; Start, Len: Integer): string;
begin
  if Start + Len > Length(B) then Len := Length(B) - Start;
  if Len < 0 then Len := 0;
  SetLength(Result, Len);
  if Len > 0 then Move(B[Start], Result[1], Len);
end;

function U16(const D: TBytes; P: Integer): Cardinal; inline;
begin
  Result := D[P] or (D[P + 1] shl 8);
end;

function U32(const D: TBytes; P: Integer): Cardinal; inline;
begin
  Result := D[P] or (D[P + 1] shl 8) or (D[P + 2] shl 16) or (Cardinal(D[P + 3]) shl 24);
end;

function ReadFileBytes(const Path: string): TBytes;
var
  F: TFileStream;
begin
  F := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, F.Size);
    if F.Size > 0 then F.ReadBuffer(Result[0], F.Size);
  finally
    F.Free;
  end;
end;

function ArchiveKindName(K: TArchiveKind): string;
const
  Names: array[TArchiveKind] of string = ('unknown', 'ZIP', 'ARJ', 'LZH', 'RAR', 'ARC', '7-Zip', 'ZOO');
begin
  Result := Names[K];
end;

function DetectArchive(const D: TBytes): TArchiveKind;
var
  L: Integer;
begin
  L := Length(D);
  if (L >= 4) and (D[0] = Ord('P')) and (D[1] = Ord('K')) and (D[2] in [3, 5, 7]) then Exit(akZip);
  if (L >= 2) and (D[0] = $60) and (D[1] = $EA) then Exit(akArj);
  if (L >= 7) and (D[2] = Ord('-')) and (D[3] = Ord('l')) and (D[6] = Ord('-')) then Exit(akLzh);
  if (L >= 4) and (D[0] = Ord('R')) and (D[1] = Ord('a')) and (D[2] = Ord('r')) and (D[3] = Ord('!')) then Exit(akRar);
  if (L >= 4) and (D[0] = Ord('7')) and (D[1] = Ord('z')) and (D[2] = $BC) and (D[3] = $AF) then Exit(akSevenZip);
  if (L >= 4) and (D[0] = Ord('Z')) and (D[1] = Ord('O')) and (D[2] = Ord('O')) and (D[3] = Ord(' ')) then Exit(akZoo);
  if (L >= 2) and (D[0] = $1A) and (D[1] in [1..19]) then Exit(akArc);
  Result := akUnknown;
end;

{ Inflates raw deflate data. USize < 0 means the size is unknown. }
function Inflate(const D: TBytes; Start, CSize: Integer; USize: Int64): TBytes;
var
  Src: TMemoryStream;
  Z: TDecompressionStream;
  Got, Total: Integer;
begin
  Src := TMemoryStream.Create;
  try
    if CSize > 0 then Src.WriteBuffer(D[Start], CSize);
    Src.Position := 0;
    Z := TDecompressionStream.Create(Src, True); // True = raw deflate, no zlib header
    try
      if USize >= 0 then
      begin
        SetLength(Result, USize);
        Total := 0;
        while Total < USize do
        begin
          Got := Z.Read(Result[Total], USize - Total);
          if Got <= 0 then Break;
          Inc(Total, Got);
        end;
        if Total <> USize then raise EStreamError.Create('Compressed data ended early.');
      end
      else
      begin
        SetLength(Result, 65536);
        Total := 0;
        repeat
          if Total = Length(Result) then SetLength(Result, Total * 2);
          Got := Z.Read(Result[Total], Length(Result) - Total);
          if Got > 0 then Inc(Total, Got);
        until Got <= 0;
        SetLength(Result, Total);
      end;
    finally
      Z.Free;
    end;
  finally
    Src.Free;
  end;
end;

function ExtractData(const D: TBytes; DataStart: Integer; Method: Cardinal; CSize, USize: Int64): TBytes;
begin
  if DataStart + CSize > Length(D) then raise EStreamError.Create('Entry runs past the end of the archive.');
  case Method of
    0: begin
         SetLength(Result, CSize);
         if CSize > 0 then Move(D[DataStart], Result[0], CSize);
       end;
    8: Result := Inflate(D, DataStart, CSize, USize);
  else
    raise EStreamError.CreateFmt('Compression method %d is not supported.', [Method]);
  end;
end;

function BaseName(const S: string): string;
var
  I: Integer;
begin
  Result := S;
  for I := Length(S) downto 1 do
    if S[I] in ['/', '\'] then Exit(Copy(S, I + 1, MaxInt));
end;

{ Normal path: End of Central Directory -> central directory -> local headers. }
procedure ReadZip(const D: TBytes; Files: TPacketFiles);
var
  EndPos, I, Count, P, NLen, XLen, CLen, LocalOff, DataStart: Integer;
  Method: Cardinal;
  CSize, USize: Int64;
  Name: string;
begin
  EndPos := -1;
  I := Length(D) - 22;
  while (I >= 0) and (I >= Length(D) - 65557) do
  begin
    if U32(D, I) = SigEnd then begin EndPos := I; Break; end;
    Dec(I);
  end;
  if EndPos < 0 then raise EStreamError.Create('The ZIP end-of-directory record is missing.');

  Count := U16(D, EndPos + 10);
  P := U32(D, EndPos + 16);
  for I := 1 to Count do
  begin
    if (P + 46 > Length(D)) or (U32(D, P) <> SigCentral) then
      raise EStreamError.Create('The ZIP central directory is corrupt.');
    Method := U16(D, P + 10);
    CSize := U32(D, P + 20);
    USize := U32(D, P + 24);
    NLen := U16(D, P + 28);
    XLen := U16(D, P + 30);
    CLen := U16(D, P + 32);
    LocalOff := U32(D, P + 42);
    Name := BaseName(BytesToStrRange(D, P + 46, NLen));
    Inc(P, 46 + NLen + XLen + CLen);

    if Name = '' then Continue; // directory entry
    if USize > MaxFileSize then begin Files.Warnings.Add('Skipped ' + Name + ': too large.'); Continue; end;
    if (LocalOff + 30 > Length(D)) or (U32(D, LocalOff) <> SigLocal) then
      raise EStreamError.Create('A local file header is corrupt.');
    DataStart := LocalOff + 30 + Integer(U16(D, LocalOff + 26)) + Integer(U16(D, LocalOff + 28));
    Files.Add(Name, ExtractData(D, DataStart, Method, CSize, USize));
  end;
end;

{ Recovery path: find every local file header signature and extract what we can. }
procedure ScanLocalHeaders(const D: TBytes; Files: TPacketFiles);
var
  O, NLen, XLen, DataStart, Next: Integer;
  Flags, Method: Cardinal;
  CSize, USize: Int64;
  SizeUnknown: Boolean;
  Name: string;
  Data: TBytes;
begin
  O := 0;
  while O <= Length(D) - 30 do
  begin
    if (D[O] <> $50) or (U32(D, O) <> SigLocal) then begin Inc(O); Continue; end;
    Next := O + 4;
    Flags := U16(D, O + 6);
    Method := U16(D, O + 8);
    CSize := U32(D, O + 18);
    USize := U32(D, O + 22);
    NLen := U16(D, O + 26);
    XLen := U16(D, O + 28);
    DataStart := O + 30 + NLen + XLen;
    SizeUnknown := ((Flags and 8) <> 0) and (CSize = 0);
    if (NLen > 0) and (DataStart <= Length(D)) and (Method in [0, 8]) and not (SizeUnknown and (Method = 0)) then
    begin
      Name := BaseName(BytesToStrRange(D, O + 30, NLen));
      try
        if SizeUnknown then
          Data := Inflate(D, DataStart, Length(D) - DataStart, -1)
        else
          Data := ExtractData(D, DataStart, Method, CSize, USize);
        if (Name <> '') and not Files.Add(Name, Data) then
          Files.Warnings.Add(Format('A second copy of %s at offset %d was ignored.', [Name, O]));
        if not SizeUnknown then Next := DataStart + CSize;
      except
        on Exception do ; // not a real header, or damaged data: keep scanning
      end;
    end;
    if Next > O then O := Next else Inc(O);
  end;
end;

function ReadDirectory(const Dir: string): TPacketFiles;
var
  SR: TSearchRec;
begin
  Result := TPacketFiles.Create;
  if FindFirst(IncludeTrailingPathDelimiter(Dir) + '*', faAnyFile and not faDirectory, SR) = 0 then
  try
    repeat
      if (SR.Attr and faDirectory) <> 0 then Continue;
      if SR.Size > MaxFileSize then Result.Warnings.Add('Skipped ' + SR.Name + ': too large.')
      else Result.Add(SR.Name, ReadFileBytes(IncludeTrailingPathDelimiter(Dir) + SR.Name));
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
end;

function ReadPacketFiles(const Path: string): TPacketFiles;
var
  D: TBytes;
  Kind: TArchiveKind;
  E: EUnsupportedArchive;
  Name: string;
begin
  if DirectoryExists(Path) then Exit(ReadDirectory(Path));

  D := ReadFileBytes(Path);
  Name := ExtractFileName(Path);
  Kind := DetectArchive(D);
  if Kind <> akZip then
  begin
    if Kind = akUnknown then
      E := EUnsupportedArchive.Create(Name + ' is not a ZIP archive and its format is not recognised.')
    else
      E := EUnsupportedArchive.Create(Name + ' is an ' + ArchiveKindName(Kind) + ' archive. QwkReader reads ZIP ' +
        'packets directly; extract this one to a folder and use File > Open Extracted Folder.');
    E.Kind := Kind;
    raise E;
  end;

  Result := TPacketFiles.Create;
  try
    try
      ReadZip(D, Result);
    except
      on Ex: Exception do
      begin
        // Damaged central directory (bad transfer, a packet written over an older one, ...)
        Result.Clear;
        Result.Warnings.Add('The ZIP directory in ' + Name + ' is damaged (' + Ex.Message.TrimRight(['.']) +
          '). Files were recovered by scanning the archive; some content may be from an older packet.');
        ScanLocalHeaders(D, Result);
        if Result.Names.Count = 0 then
          raise EStreamError.Create(Name + ': the ZIP archive is damaged and no files could be recovered.');
      end;
    end;
  except
    Result.Free;
    raise;
  end;
end;

{ ZIP writer }

procedure W16(S: TStream; V: Cardinal);
var
  B: array[0..1] of Byte;
begin
  B[0] := V and $FF; B[1] := (V shr 8) and $FF;
  S.WriteBuffer(B, 2);
end;

procedure W32(S: TStream; V: Cardinal);
var
  B: array[0..3] of Byte;
begin
  B[0] := V and $FF; B[1] := (V shr 8) and $FF; B[2] := (V shr 16) and $FF; B[3] := (V shr 24) and $FF;
  S.WriteBuffer(B, 4);
end;

function DosDateTime(T: TDateTime): Cardinal;
var
  Y, Mo, D, H, Mi, S, Ms: Word;
begin
  DecodeDate(T, Y, Mo, D);
  DecodeTime(T, H, Mi, S, Ms);
  Result := ((Cardinal(Y - 1980) shl 25) or (Cardinal(Mo) shl 21) or (Cardinal(D) shl 16) or
             (Cardinal(H) shl 11) or (Cardinal(Mi) shl 5) or (S div 2));
end;

procedure WriteSingleFileZip(const Path, EntryName: string; const Data: string);
var
  Packed_: TMemoryStream;
  Z: TCompressionStream;
  Out_: TFileStream;
  Crc32Val, Stamp, CentralStart: Cardinal;
  Tmp: string;
begin
  Crc32Val := crc32(0, nil, 0);
  if Data <> '' then Crc32Val := crc32(Crc32Val, PByte(@Data[1]), Length(Data));
  Stamp := DosDateTime(Now);

  Packed_ := TMemoryStream.Create;
  try
    Z := TCompressionStream.Create(clMax, Packed_, True); // raw deflate
    try
      if Data <> '' then Z.WriteBuffer(Data[1], Length(Data));
    finally
      Z.Free;
    end;

    Tmp := Path + '.tmp';
    Out_ := TFileStream.Create(Tmp, fmCreate);
    try
      // local header
      W32(Out_, SigLocal); W16(Out_, 20); W16(Out_, 0); W16(Out_, 8);
      W32(Out_, Stamp); W32(Out_, Crc32Val); W32(Out_, Packed_.Size); W32(Out_, Length(Data));
      W16(Out_, Length(EntryName)); W16(Out_, 0);
      Out_.WriteBuffer(EntryName[1], Length(EntryName));
      Out_.CopyFrom(Packed_, 0);
      // central directory
      CentralStart := Out_.Position;
      W32(Out_, SigCentral); W16(Out_, 20); W16(Out_, 20); W16(Out_, 0); W16(Out_, 8);
      W32(Out_, Stamp); W32(Out_, Crc32Val); W32(Out_, Packed_.Size); W32(Out_, Length(Data));
      W16(Out_, Length(EntryName)); W16(Out_, 0); W16(Out_, 0); W16(Out_, 0); W16(Out_, 0);
      W32(Out_, 0); W32(Out_, 0);
      Out_.WriteBuffer(EntryName[1], Length(EntryName));
      // end of central directory
      W32(Out_, SigEnd); W16(Out_, 0); W16(Out_, 0); W16(Out_, 1); W16(Out_, 1);
      W32(Out_, Cardinal(Out_.Position - 12) - CentralStart); // central directory size
      W32(Out_, CentralStart); W16(Out_, 0);
    finally
      Out_.Free;
    end;
  finally
    Packed_.Free;
  end;
  if FileExists(Path) then DeleteFile(Path);
  if not RenameFile(Tmp, Path) then raise EInOutError.Create('Could not write ' + Path);
end;

end.
