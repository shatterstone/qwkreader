{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ The reply / new message editor. Built in code (no .lfm). }
unit ReplyForm;

{$mode delphi}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Graphics, Dialogs, QwkControl;

type
  TTaglineFunc = function: string of object;

  TReplyForm = class(TForm)
  private
    FConfNumbers: array of Integer;
    FQwke: Boolean;
    FTagline: TTaglineFunc;
    CbConf: TComboBox;
    EdTo, EdSubject: TEdit;
    CkPrivate: TCheckBox;
    LbWarning, LbError, LbPrivate: TLabel;
    Memo: TMemo;
    BtnTagline, BtnSave, BtnCancel: TButton;
    FCaret: Integer;
    procedure FieldChanged(Sender: TObject);
    procedure TaglineClick(Sender: TObject);
    procedure DoCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure DoShow(Sender: TObject);
    procedure PrivateLabelClick(Sender: TObject);
    function GetConference: Integer;
    function GetBody: string;
  public
    constructor CreateEditor(AOwner: TComponent; const Title: string;
      ConfList: TQwkConferenceArray; Conference: Integer; const ToName, Subject: string; IsPrivate: Boolean;
      const Body: string; Caret: Integer; Qwke: Boolean; Tagline: TTaglineFunc);
    property Conference: Integer read GetConference;
    property Body: string read GetBody;
    function ToName: string;
    function Subject: string;
    function IsPrivate: Boolean;
  end;

implementation

uses LazUTF8, AnsiView, AppTheme;

const
  QwkFieldLength = 25;

function AddLabeled(Parent: TWinControl; const Caption: string; Top: Integer; Ctl: TControl): TLabel;
begin
  Result := TLabel.Create(Parent);
  Result.Parent := Parent;
  Result.Caption := Caption;
  Result.Left := 12;
  Result.Top := Top + 4;
  Ctl.Parent := Parent;
  Ctl.Left := 100;
  Ctl.Top := Top;
  Ctl.Width := Parent.ClientWidth - 112;
  Ctl.Anchors := [akLeft, akTop, akRight];
end;

constructor TReplyForm.CreateEditor(AOwner: TComponent; const Title: string;
  ConfList: TQwkConferenceArray; Conference: Integer; const ToName, Subject: string; IsPrivate: Boolean;
  const Body: string; Caret: Integer; Qwke: Boolean; Tagline: TTaglineFunc);
var
  Top: TPanel;
  Bottom: TPanel;
  I: Integer;
begin
  inherited CreateNew(AOwner);
  Caption := Title;
  Width := 900;
  Height := 720;
  Position := poOwnerFormCenter;
  FQwke := Qwke;
  FTagline := Tagline;
  FCaret := Caret;

  Top := TPanel.Create(Self);
  Top.Parent := Self;
  Top.Align := alTop;
  Top.Height := 150;
  Top.BevelOuter := bvNone;

  CbConf := TComboBox.Create(Self);
  CbConf.Style := csDropDownList;
  AddLabeled(Top, 'Conference', 10, CbConf);
  SetLength(FConfNumbers, Length(ConfList));
  for I := 0 to High(ConfList) do
  begin
    FConfNumbers[I] := ConfList[I].Number;
    CbConf.Items.Add(IntToStr(ConfList[I].Number) + ': ' + ConfList[I].Name);
    if ConfList[I].Number = Conference then CbConf.ItemIndex := I;
  end;
  if (CbConf.ItemIndex < 0) and (CbConf.Items.Count > 0) then CbConf.ItemIndex := 0;

  EdTo := TEdit.Create(Self);
  AddLabeled(Top, 'To', 44, EdTo);
  EdTo.Text := ToName;
  EdTo.OnChange := FieldChanged;

  EdSubject := TEdit.Create(Self);
  AddLabeled(Top, 'Subject', 78, EdSubject);
  EdSubject.Text := Subject;
  EdSubject.OnChange := FieldChanged;

  // The caption is a separate label: Windows draws checkbox text black even on a dark theme.
  CkPrivate := TCheckBox.Create(Self);
  CkPrivate.Parent := Top;
  CkPrivate.Caption := '';
  CkPrivate.Left := 100;
  CkPrivate.Top := 114;
  CkPrivate.Width := 20;
  CkPrivate.Checked := IsPrivate;
  LbPrivate := TLabel.Create(Self);
  LbPrivate.Parent := Top;
  LbPrivate.Caption := 'Private';
  LbPrivate.Left := 122;
  LbPrivate.Top := 116;
  LbPrivate.FocusControl := CkPrivate;
  LbPrivate.OnClick := PrivateLabelClick;

  LbWarning := TLabel.Create(Self);
  LbWarning.Parent := Top;
  LbWarning.Left := 190;
  LbWarning.Top := 116;
  LbWarning.Font.Color := $0030A0E0;
  LbWarning.Tag := TagKeepColor;

  Bottom := TPanel.Create(Self);
  Bottom.Parent := Self;
  Bottom.Align := alBottom;
  Bottom.Height := 48;
  Bottom.BevelOuter := bvNone;

  BtnCancel := TButton.Create(Self);
  BtnCancel.Parent := Bottom;
  BtnCancel.Caption := 'Cancel';
  BtnCancel.Width := 90;
  BtnCancel.Anchors := [akTop, akRight];
  BtnCancel.Left := Bottom.ClientWidth - BtnCancel.Width - 12;
  BtnCancel.Top := 10;
  BtnCancel.ModalResult := mrCancel;
  BtnCancel.Cancel := True;

  BtnSave := TButton.Create(Self);
  BtnSave.Parent := Bottom;
  BtnSave.Caption := 'Save to Reply Queue';
  BtnSave.Width := 160;
  BtnSave.Anchors := [akTop, akRight];
  BtnSave.Left := BtnCancel.Left - BtnSave.Width - 8;
  BtnSave.Top := 10;
  BtnSave.ModalResult := mrOk;

  BtnTagline := TButton.Create(Self);
  BtnTagline.Parent := Bottom;
  BtnTagline.Caption := 'Add Tagline';
  BtnTagline.Width := 110;
  BtnTagline.Anchors := [akTop, akRight];
  BtnTagline.Left := BtnSave.Left - BtnTagline.Width - 8;
  BtnTagline.Top := 10;
  BtnTagline.OnClick := TaglineClick;
  BtnTagline.Visible := Assigned(FTagline);

  LbError := TLabel.Create(Self);
  LbError.Parent := Bottom;
  LbError.Left := 12;
  LbError.Top := 16;
  LbError.Font.Color := $006060FF;
  LbError.Tag := TagKeepColor;

  Memo := TMemo.Create(Self);
  Memo.Parent := Self;
  Memo.Align := alClient;
  Memo.BorderSpacing.Around := 10;
  Memo.ScrollBars := ssAutoVertical;
  Memo.WordWrap := True;
  Memo.WantTabs := False;
  PickMonoFont(Memo.Font);
  Memo.Lines.Text := Body;

  OnCloseQuery := DoCloseQuery;
  OnShow := DoShow;
  FieldChanged(nil);
end;

procedure TReplyForm.PrivateLabelClick(Sender: TObject);
begin
  CkPrivate.Checked := not CkPrivate.Checked;
end;

procedure TReplyForm.DoShow(Sender: TObject);
var
  Len: Integer;
begin
  ApplyTheme(Self);
  Memo.SetFocus;
  Len := UTF8Length(Memo.Text);
  if (FCaret >= 0) then Memo.SelStart := UTF8Length(Copy(Memo.Text, 1, FCaret))
  else Memo.SelStart := Len;
end;

procedure TReplyForm.FieldChanged(Sender: TObject);
begin
  if not FQwke and ((UTF8Length(EdTo.Text) > QwkFieldLength) or (UTF8Length(EdSubject.Text) > QwkFieldLength)) then
    LbWarning.Caption := 'This BBS may not accept long headers: To and Subject will be cut to 25 characters.'
  else
    LbWarning.Caption := '';
end;

procedure TReplyForm.TaglineClick(Sender: TObject);
var
  T: string;
  Lines: TStringList;
begin
  T := FTagline();
  if T = '' then Exit;
  Lines := TStringList.Create;
  try
    Lines.Text := TrimRight(Memo.Text);
    // Pressing it again swaps the tagline rather than stacking another one.
    if (Lines.Count > 0) and (Copy(TrimLeft(Lines[Lines.Count - 1]), 1, 4) = '... ') then
      Lines[Lines.Count - 1] := '... ' + T
    else
    begin
      Lines.Add('');
      Lines.Add('... ' + T);
    end;
    Memo.Lines.Text := Lines.Text;
  finally
    Lines.Free;
  end;
end;

procedure TReplyForm.DoCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  if ModalResult <> mrOk then Exit;
  if CbConf.ItemIndex < 0 then LbError.Caption := 'Choose a conference.'
  else if Trim(EdTo.Text) = '' then LbError.Caption := 'Enter who the message is to.'
  else if Trim(Memo.Text) = '' then LbError.Caption := 'The message is empty.'
  else Exit;
  CanClose := False;
end;

function TReplyForm.GetConference: Integer;
begin
  Result := FConfNumbers[CbConf.ItemIndex];
end;

function TReplyForm.GetBody: string;
begin
  Result := StringReplace(Memo.Text, #13#10, #10, [rfReplaceAll]);
end;

function Fit(const S: string; Qwke: Boolean): string;
begin
  Result := Trim(S);
  if not Qwke and (UTF8Length(Result) > QwkFieldLength) then Result := UTF8Copy(Result, 1, QwkFieldLength);
end;

function TReplyForm.ToName: string;
begin
  Result := Fit(EdTo.Text, FQwke);
end;

function TReplyForm.Subject: string;
begin
  Result := Fit(EdSubject.Text, FQwke);
end;

function TReplyForm.IsPrivate: Boolean;
begin
  Result := CkPrivate.Checked;
end;

end.
