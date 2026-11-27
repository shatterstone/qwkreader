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
