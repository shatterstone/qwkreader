{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

program qwkreader;

{$mode delphi}{$H+}

uses
  {$ifdef unix} cthreads, {$endif}
  Interfaces, // LCL widgetset
  Forms, MainForm;

{$R *.res}

begin
  RequireDerivedFormResource := False;
  Application.Title := 'QwkReader';
  Application.Scaled := True;
  Application.Initialize;
  Application.CreateForm(TMainForm, Main);
  Application.Run;
end.
