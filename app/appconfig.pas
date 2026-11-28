{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ Where QwkReader keeps its files, and the user's settings (settings.ini). }
unit AppConfig;

{$mode delphi}{$H+}

interface

uses SysUtils, IniFiles;

type
  TAppSettings = class
  public
    LastDirectory, ReplyDirectory, TaglinesFile: string;
    Theme: string;  // system, light or dark
    PaneStyle: string;     // message pane: theme (white in light mode) or black
    WordWrapMode: string;  // auto (wrap text, not tables or ANSI art), on, off
    ConfColumns, MsgColumns: string;  // column widths, "w1,w2,..."
    Threaded, UseColors, ShowEmptyConfs, ShowKludges, AutoCollect, AutoAppend: Boolean;
    procedure Load;
    procedure Save;
    { The taglines file: the chosen one, or taglines.txt in the settings folder. }
    function TaglinesPath: string;
  end;

const
  { The one place the version number lives; the release scripts read it from here. }
  AppVersion = '0.2.1';

{ Where settings, read flags, replies, taglines and saved messages live:
  1. the QWKREADER_HOME environment variable, if set;
  2. the program's own folder, if a settings.ini is there ("portable mode",
     e.g. on a USB stick);
  3. otherwise %APPDATA%\QwkReader (Windows) or ~/.config/QwkReader (Linux). }
function AppRoot: string;
function IsPortable: Boolean;
function StateDir: string;
function ReplyDir: string;
{ One SQLite file per BBS. Safe to delete: only message history is lost. }
function MessageDir: string;

implementation

function MessageDir: string;
begin
  Result := AppRoot + 'messages';
end;

function ExeDir: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ExpandFileName(ParamStr(0))));
end;

function IsPortable: Boolean;
begin
  Result := (GetEnvironmentVariable('QWKREADER_HOME') = '') and FileExists(ExeDir + 'settings.ini');
end;

function AppRoot: string;
begin
  Result := GetEnvironmentVariable('QWKREADER_HOME');
  if (Result = '') and IsPortable then Result := ExeDir;
  if Result = '' then
    {$ifdef windows}
    Result := IncludeTrailingPathDelimiter(GetEnvironmentVariable('APPDATA')) + 'QwkReader';
    {$else}
    Result := ExcludeTrailingPathDelimiter(GetAppConfigDir(False));
    {$endif}
  Result := IncludeTrailingPathDelimiter(Result);
end;

function StateDir: string;
begin
  Result := AppRoot + 'state';
end;

function ReplyDir: string;
begin
  Result := AppRoot + 'replies';
end;

function IniPath: string;
begin
  Result := AppRoot + 'settings.ini';
end;

procedure TAppSettings.Load;
var
  Ini: TIniFile;
begin
  Ini := TIniFile.Create(IniPath);
  try
    LastDirectory := Ini.ReadString('Paths', 'LastDirectory', '');
    ReplyDirectory := Ini.ReadString('Paths', 'ReplyDirectory', '');
    TaglinesFile := Ini.ReadString('Paths', 'TaglinesFile', '');
    Threaded := Ini.ReadBool('View', 'Threaded', True);
    UseColors := Ini.ReadBool('View', 'Colors', True);
    ShowEmptyConfs := Ini.ReadBool('View', 'ShowEmptyConferences', False);
    ShowKludges := Ini.ReadBool('View', 'ShowKludges', False);
    Theme := Ini.ReadString('View', 'Theme', 'system');
    PaneStyle := Ini.ReadString('View', 'MessagePane', 'theme');
    WordWrapMode := Ini.ReadString('View', 'WordWrap', 'auto');
    ConfColumns := Ini.ReadString('Columns', 'Conferences', '');
    MsgColumns := Ini.ReadString('Columns', 'Messages', '');
    AutoCollect := Ini.ReadBool('Taglines', 'CollectAutomatically', False);
    AutoAppend := Ini.ReadBool('Taglines', 'AddToNewReplies', False);
  finally
    Ini.Free;
  end;
end;

procedure TAppSettings.Save;
var
  Ini: TIniFile;
begin
  ForceDirectories(AppRoot);
  Ini := TIniFile.Create(IniPath);
  try
    Ini.WriteString('Paths', 'LastDirectory', LastDirectory);
    Ini.WriteString('Paths', 'ReplyDirectory', ReplyDirectory);
    Ini.WriteString('Paths', 'TaglinesFile', TaglinesFile);
    Ini.WriteBool('View', 'Threaded', Threaded);
    Ini.WriteBool('View', 'Colors', UseColors);
    Ini.WriteBool('View', 'ShowEmptyConferences', ShowEmptyConfs);
    Ini.WriteBool('View', 'ShowKludges', ShowKludges);
    Ini.WriteString('View', 'Theme', Theme);
    Ini.WriteString('View', 'MessagePane', PaneStyle);
    Ini.WriteString('View', 'WordWrap', WordWrapMode);
    Ini.WriteString('Columns', 'Conferences', ConfColumns);
    Ini.WriteString('Columns', 'Messages', MsgColumns);
    Ini.WriteBool('Taglines', 'CollectAutomatically', AutoCollect);
    Ini.WriteBool('Taglines', 'AddToNewReplies', AutoAppend);
    Ini.UpdateFile;
  finally
    Ini.Free;
  end;
end;

function TAppSettings.TaglinesPath: string;
begin
  if TaglinesFile <> '' then Result := TaglinesFile else Result := AppRoot + 'taglines.txt';
end;

end.
