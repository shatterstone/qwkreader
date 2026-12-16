{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ QwkReader main window: conferences | message list / header / message view.
  Built in code (no .lfm) so the whole UI is readable in one place. }
unit MainForm;

{$mode delphi}{$H+}

interface

uses
  Classes, SysUtils, Generics.Collections, Forms, Controls, Graphics, StdCtrls, ExtCtrls, ComCtrls, Menus,
  Dialogs, LCLType, Clipbrd,
  QwkControl, QwkMessages, QwkPacket, QwkReplies, QwkStorage, QwkTaglines, QwkBase, QwkText, QwkColors,
  AppConfig, AnsiView, ReplyForm, AppTheme, HeaderBar;

type
  TConfKind = (ckNormal, ckReplies, ckFiles);

  TConfEntry = class
    Kind: TConfKind;
    Number: Integer;
    Name: string;
    Total, Unread: Integer;
  end;

  TRowKind = (rkMessage, rkReply, rkFile);

  TRow = class
    Kind: TRowKind;
    Msg: TQwkMessage;
    Reply: TReplyMessage;
    FileName: string;
    Depth: Integer;
    Unread, Marked, Personal: Boolean;
  end;

  TMainForm = class(TForm)
  private
    FSettings: TAppSettings;
    FPacket: TQwkPacket;          // the open packet, or nil when viewing saved messages only
    FBase: TMessageBase;          // nil if the message base is unavailable
    FPackets: TDictionary<Integer, TPacketInfo>;
    FMessages: TQwkMessageList;   // what is shown: the message base, or the packet's own list
    FOwnsMessages: Boolean;
    FHistoryNote: string;
    // The BBS being read, from the packet or from the message base.
    FBbsId, FBbsName, FControlUser, FReplyName, FDoor: string;
    FQwke: Boolean;
    FConfNames: TQwkConferenceArray;
    FState: TReadState;
    FReplies: TReplyStore;
    FTaglines: TTaglineStore;
    FByConf: TObjectDictionary<Integer, TList<TQwkMessage>>;
    FConfs: TObjectList<TConfEntry>;
    FRows: TObjectList<TRow>;
    FCurConf: TConfEntry;
    FCurRow: Integer;
    FPendingOpen: string;
    FLoadingList: Boolean;  // ignore selection events while lists are refilled
    FSaveTimer: TTimer;     // saves read flags shortly after they change

    ConfList, MsgList: TListView;
    ConfMenu: TPopupMenu;   // right-click menu of the conference list
    MiConfRead, MiAllRead: TMenuItem;
    View: TAnsiView;
    LeftPanel, MsgPanel: TPanel;
    ConfHeader, MsgHeader: THeaderBar;
    Status: TPanel;   // a panel rather than TStatusBar so it can be colored
    MiThemeSystem, MiThemeLight, MiThemeDark: TMenuItem;
    MiWrapAuto, MiWrapOn, MiWrapOff, MiPaneTheme, MiPaneBlack: TMenuItem;
    LbFrom, LbTo, LbSubject, LbDate, LbInfo: TLabel;
    MiThreaded, MiColors, MiKludges, MiEmpty, MiAutoCollect, MiAutoAppend: TMenuItem;

    procedure SaveTimerFired(Sender: TObject);
    procedure StateChanged;
    procedure CmdTheme(Sender: TObject);
    procedure CmdWrap(Sender: TObject);
    procedure CmdPane(Sender: TObject);
    procedure UpdateViewMenus;
    procedure ConfigureView(Layout: TMessageLayout);
    procedure ColumnsResized(Sender: TObject);
    procedure SystemThemeChanged(Sender: TObject);
    procedure DialogShow(Sender: TObject);
    procedure UpdateThemeMenu;
    procedure BuildUi;
    procedure BuildMenu;
    function AddItem(Parent: TMenuItem; const Caption: string; Handler: TNotifyEvent;
      Key: Word = 0; Shift: TShiftState = []): TMenuItem;

    procedure LoadPacket(const Path: string);
    procedure OpenSaved(const BbsId: string);
    procedure ResetData;
    function OpenBase(const BbsId: string; out Reason: string): Boolean;
    procedure StartReading;
    function HasData: Boolean;
    function ConfName(Number: Integer): string;
    function BodyOf(M: TQwkMessage): TParsedBody;
    procedure CollectTaglinesFrom(List: TQwkMessageList; const What: string);
    procedure RebuildConferences;
    procedure LoadRows(KeepMsg: TQwkMessage = nil; const KeepReplyId: string = '');
    procedure SelectConf(Index: Integer);
    procedure SelectRow(Index: Integer);
    procedure ShowRow(Index: Integer; MarkRead: Boolean);
    procedure ClearView;
    procedure RefreshRow(Index: Integer);
    procedure SetStatus(const S: string);
    function CurrentRow: TRow;
    function Taglines: TTaglineStore;
    function RandomTagline: string;
    function IsPersonal(M: TQwkMessage): Boolean;
    function ConfArray: TQwkConferenceArray;
    procedure EditReply(const Title: string; Conference: Integer; const ToName, Subject: string;
      IsPrivate: Boolean; ReplyTo: Integer; const Body: string; Existing: TReplyMessage);
    procedure OpenPending(Data: PtrInt);

    // events
    procedure FillConf(Item: TListItem; E: TConfEntry);
    procedure FillMsg(Item: TListItem; R: TRow);
    procedure UpdateCaption;
    procedure DrawRow(Sender: TCustomListView; Item: TListItem; State: TCustomDrawState; var DefaultDraw: Boolean);
    procedure DrawCell(Sender: TCustomListView; Item: TListItem; SubItem: Integer; State: TCustomDrawState; var DefaultDraw: Boolean);
    procedure EnsureVisible(LV: TListView; Index: Integer);
    procedure ConfSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
    procedure ConfContextPopup(Sender: TObject; MousePos: TPoint; var Handled: Boolean);
    procedure ConfMenuPopup(Sender: TObject);
    procedure MsgSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
    procedure MsgDblClick(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormShow(Sender: TObject);

    // commands
    procedure CmdOpen(Sender: TObject);
    procedure CmdOpenFolder(Sender: TObject);
    procedure CmdOpenSaved(Sender: TObject);
    procedure CmdExport(Sender: TObject);
    procedure CmdExit(Sender: TObject);
    procedure CmdCopy(Sender: TObject);
    procedure CmdReply(Sender: TObject);
    procedure CmdNew(Sender: TObject);
    procedure CmdNextUnread(Sender: TObject);
    procedure CmdMarkUnread(Sender: TObject);
    procedure CmdMarkConfRead(Sender: TObject);
    procedure CmdMarkAllRead(Sender: TObject);
    procedure MarkConfRead(E: TConfEntry);
    procedure RefreshAfterMarkRead;
    procedure CmdToggleMark(Sender: TObject);
    procedure CmdEditReply(Sender: TObject);
    procedure CmdDeleteReply(Sender: TObject);
    procedure CmdGrabTagline(Sender: TObject);
    procedure CmdCollectTaglines(Sender: TObject);
    procedure CmdOpenTaglines(Sender: TObject);
    procedure CmdChooseTaglines(Sender: TObject);
    procedure CmdToggleOption(Sender: TObject);
    procedure CmdAbout(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  Main: TMainForm;

implementation

uses Types, LCLIntf, QwkCp437, QwkThreads;

const
  AppTitle = 'QwkReader';

{ ---------------------------------------------------------------- setup }

constructor TMainForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  FSettings := TAppSettings.Create;
  FSettings.Load;
  SetThemeMode(ThemeModeFromName(FSettings.Theme));
  FByConf := TObjectDictionary<Integer, TList<TQwkMessage>>.Create([doOwnsValues]);
  FConfs := TObjectList<TConfEntry>.Create(True);
  FRows := TObjectList<TRow>.Create(True);
  FCurRow := -1;
  Caption := AppTitle;
  Width := 1320;
  Height := 860;
  Position := poScreenCenter;
  KeyPreview := True;
  OnKeyDown := FormKeyDown;
  OnClose := FormClose;
  OnShow := FormShow;
  BuildMenu;
  BuildUi;
  FSaveTimer := TTimer.Create(Self);
  FSaveTimer.Enabled := False;
  FSaveTimer.Interval := 2000;
  FSaveTimer.OnTimer := SaveTimerFired;
  if ParamCount > 0 then FPendingOpen := ParamStr(1);
  SetStatus('Open a QWK packet with File > Open Packet (Ctrl+O).');
end;

destructor TMainForm.Destroy;
begin
  ResetData;
  FRows.Free;
  FConfs.Free;
  FByConf.Free;
  FTaglines.Free;
  FSettings.Free;
  inherited;
end;

function TMainForm.AddItem(Parent: TMenuItem; const Caption: string; Handler: TNotifyEvent;
  Key: Word; Shift: TShiftState): TMenuItem;
begin
  Result := TMenuItem.Create(Self);
  Result.Caption := Caption;
  Result.OnClick := Handler;
  if Key <> 0 then Result.ShortCut := ShortCut(Key, Shift);
  Parent.Add(Result);
end;

procedure TMainForm.BuildMenu;
var
  M: TMainMenu;
  Top, Sub2: TMenuItem;

  function Sub(const Caption: string): TMenuItem;
  begin
    Result := TMenuItem.Create(Self);
    Result.Caption := Caption;
    M.Items.Add(Result);
  end;

  function Check(Parent: TMenuItem; const Caption: string; Value: Boolean): TMenuItem;
  begin
    Result := AddItem(Parent, Caption, CmdToggleOption);
    Result.AutoCheck := True;
    Result.Checked := Value;
  end;

begin
  M := TMainMenu.Create(Self);
  Menu := M;

  Top := Sub('&File');
  AddItem(Top, '&Open Packet...', CmdOpen, VK_O, [ssCtrl]);
  AddItem(Top, 'Open Extracted &Folder...', CmdOpenFolder);
  AddItem(Top, 'Open &Saved Messages...', CmdOpenSaved, VK_S, [ssCtrl]);
  AddItem(Top, '-', nil);
  AddItem(Top, '&Export Replies (.REP)...', CmdExport, VK_E, [ssCtrl]);
  AddItem(Top, '-', nil);
  AddItem(Top, 'E&xit', CmdExit);

  Top := Sub('&Message');
  AddItem(Top, '&Reply', CmdReply, VK_R);
  AddItem(Top, '&Enter New Message', CmdNew, VK_E);
  AddItem(Top, '-', nil);
  AddItem(Top, '&Next Unread', CmdNextUnread, VK_N);
  AddItem(Top, 'Mark &Unread', CmdMarkUnread, VK_U);
  AddItem(Top, 'Mark Conference &Read', CmdMarkConfRead, VK_R, [ssCtrl]);
  AddItem(Top, 'Mark &All Conferences Read', CmdMarkAllRead, VK_R, [ssCtrl, ssShift]);
  AddItem(Top, 'Toggle &Mark', CmdToggleMark, VK_M);
  AddItem(Top, '&Copy Message Text', CmdCopy, VK_C, [ssCtrl]);
  AddItem(Top, '-', nil);
  AddItem(Top, 'Edit Queued Reply', CmdEditReply);
  AddItem(Top, 'Delete Queued Reply', CmdDeleteReply, VK_DELETE);

  Top := Sub('&Taglines');
  AddItem(Top, '&Grab Tagline from Message...', CmdGrabTagline, VK_T);
  AddItem(Top, '&Collect All from This Packet', CmdCollectTaglines);
  AddItem(Top, '-', nil);
  MiAutoCollect := Check(Top, 'Collect &Automatically When Opening Packets', FSettings.AutoCollect);
  MiAutoAppend := Check(Top, 'Add a &Random Tagline to New Replies', FSettings.AutoAppend);
  AddItem(Top, '-', nil);
  AddItem(Top, '&Open Taglines File', CmdOpenTaglines);
  AddItem(Top, 'C&hoose Taglines File...', CmdChooseTaglines);

  Top := Sub('&View');
  MiThreaded := Check(Top, '&Threaded', FSettings.Threaded);
  MiColors := Check(Top, '&Colors', FSettings.UseColors);
  MiKludges := Check(Top, 'Show &Kludge Lines', FSettings.ShowKludges);
  MiEmpty := Check(Top, 'Show &Empty Conferences', FSettings.ShowEmptyConfs);
  AddItem(Top, '-', nil);
  Sub2 := AddItem(Top, 'T&heme', nil);
  MiThemeSystem := AddItem(Sub2, 'Use &System Setting', CmdTheme);
  MiThemeLight := AddItem(Sub2, '&Light', CmdTheme);
  MiThemeDark := AddItem(Sub2, '&Dark', CmdTheme);
  MiThemeSystem.RadioItem := True; MiThemeSystem.GroupIndex := 1;
  MiThemeLight.RadioItem := True;  MiThemeLight.GroupIndex := 1;
  MiThemeDark.RadioItem := True;   MiThemeDark.GroupIndex := 1;
  Sub2 := AddItem(Top, '&Word Wrap', nil);
  MiWrapAuto := AddItem(Sub2, '&Automatic (not for tables or ANSI art)', CmdWrap);
  MiWrapOn := AddItem(Sub2, '&On', CmdWrap);
  MiWrapOff := AddItem(Sub2, 'O&ff', CmdWrap);
  Sub2 := AddItem(Top, '&Message Pane', nil);
  MiPaneTheme := AddItem(Sub2, '&Follow Theme (ANSI art stays black)', CmdPane);
  MiPaneBlack := AddItem(Sub2, 'Always &Black', CmdPane);
  MiWrapAuto.RadioItem := True; MiWrapAuto.GroupIndex := 2;
  MiWrapOn.RadioItem := True;   MiWrapOn.GroupIndex := 2;
  MiWrapOff.RadioItem := True;  MiWrapOff.GroupIndex := 2;
  MiPaneTheme.RadioItem := True; MiPaneTheme.GroupIndex := 3;
  MiPaneBlack.RadioItem := True; MiPaneBlack.GroupIndex := 3;
  UpdateViewMenus;
  UpdateThemeMenu;

  Top := Sub('&Help');
  AddItem(Top, '&About QwkReader', CmdAbout);
end;

procedure TMainForm.BuildUi;
var
  Right, Header: TPanel;
  Split: TSplitter;
  Col: TListColumn;

  procedure AddCol(LV: TListView; const Caption: string; W: Integer; AutoSize: Boolean = False);
  begin
    Col := LV.Columns.Add;
    Col.Caption := Caption;
    Col.Width := W;
    Col.AutoSize := AutoSize;
  end;

  function HeaderLabel(const Title: string; Y: Integer; Bold: Boolean): TLabel;
  var
    T: TLabel;
  begin
    T := TLabel.Create(Self);
    T.Parent := Header;
    T.Caption := Title;
    T.Left := 12;
    T.Top := Y;
    T.Font.Color := clGrayText;
    T.Tag := TagSubtle;
    Result := TLabel.Create(Self);
    Result.Parent := Header;
    Result.Left := 80;
    Result.Top := Y;
    if Bold then Result.Font.Style := [fsBold];
  end;

begin
  Status := TPanel.Create(Self);
  Status.Parent := Self;
  Status.Align := alBottom;
  Status.Height := 24;
  Status.BevelOuter := bvNone;
  Status.Alignment := taLeftJustify;
  Status.BorderSpacing.Left := 8;

  LeftPanel := TPanel.Create(Self);
  LeftPanel.Parent := Self;
  LeftPanel.Align := alLeft;
  LeftPanel.Width := 290;
  LeftPanel.BevelOuter := bvNone;

  ConfList := TListView.Create(Self);
  ConfList.Parent := LeftPanel;
  ConfList.Align := alClient;
  ConfList.ViewStyle := vsReport;
  ConfList.ReadOnly := True;
  ConfList.RowSelect := True;
  ConfList.HideSelection := False;
  AddCol(ConfList, 'Conference', 180);
  AddCol(ConfList, 'Unread / Total', 95);
  ConfList.OnSelectItem := ConfSelect;
  ConfMenu := TPopupMenu.Create(Self);
  ConfMenu.OnPopup := ConfMenuPopup;
  MiConfRead := AddItem(ConfMenu.Items, 'Mark Conference &Read', CmdMarkConfRead);
  MiAllRead := AddItem(ConfMenu.Items, 'Mark &All Conferences Read', CmdMarkAllRead);
  ConfList.PopupMenu := ConfMenu;
  ConfList.OnContextPopup := ConfContextPopup;
  ConfList.OnCustomDrawItem := DrawRow;
  {$ifndef windows} ConfList.OnCustomDrawSubItem := DrawCell; {$endif} // GTK draws each cell separately
  ConfHeader := THeaderBar.Create(Self, ConfList);
  ConfHeader.Parent := LeftPanel;
  ConfHeader.SetWidthsText(FSettings.ConfColumns);
  ConfHeader.OnResized := ColumnsResized;

  Split := TSplitter.Create(Self);
  Split.Parent := Self;
  Split.Align := alLeft;
  Split.Left := LeftPanel.Width + 1;

  Right := TPanel.Create(Self);
  Right.Parent := Self;
  Right.Align := alClient;
  Right.BevelOuter := bvNone;

  MsgPanel := TPanel.Create(Self);
  MsgPanel.Parent := Right;
  MsgPanel.Align := alTop;
  MsgPanel.Height := 320;
  MsgPanel.BevelOuter := bvNone;

  MsgList := TListView.Create(Self);
  MsgList.Parent := MsgPanel;
  MsgList.Align := alClient;
  MsgList.ViewStyle := vsReport;
  MsgList.ReadOnly := True;
  MsgList.RowSelect := True;
  MsgList.HideSelection := False;
  AddCol(MsgList, '', 44);
  AddCol(MsgList, '#', 70);
  AddCol(MsgList, 'From', 170);
  AddCol(MsgList, 'To', 170);
  AddCol(MsgList, 'Subject', 420);
  AddCol(MsgList, 'Date', 130);
  MsgList.OnSelectItem := MsgSelect;
  MsgList.OnCustomDrawItem := DrawRow;
  {$ifndef windows} MsgList.OnCustomDrawSubItem := DrawCell; {$endif}
  MsgList.OnDblClick := MsgDblClick;
  MsgHeader := THeaderBar.Create(Self, MsgList);
  MsgHeader.Parent := MsgPanel;
  MsgHeader.SetWidthsText(FSettings.MsgColumns);
  MsgHeader.OnResized := ColumnsResized;

  Split := TSplitter.Create(Self);
  Split.Parent := Right;
  Split.Align := alTop;
  Split.Top := MsgPanel.Height + 1;

  Header := TPanel.Create(Self);
  Header.Parent := Right;
  Header.Align := alTop;
  Header.Top := MsgPanel.Height + 10;
  Header.Height := 92;
  Header.BevelOuter := bvNone;
  LbFrom := HeaderLabel('From', 8, True);
  LbTo := HeaderLabel('To', 26, False);
  LbSubject := HeaderLabel('Subject', 44, True);
  LbInfo := HeaderLabel('', 66, False);
  LbInfo.Font.Color := clGrayText;
  LbInfo.Tag := TagSubtle;
  LbDate := TLabel.Create(Self);
  LbDate.Parent := Header;
  LbDate.Anchors := [akTop, akRight];
  LbDate.Alignment := taRightJustify;
  LbDate.AutoSize := False;
  LbDate.Width := 260;
  LbDate.Left := Header.ClientWidth - LbDate.Width - 12;
  LbDate.Top := 8;

  View := TAnsiView.Create(Self);
  View.Parent := Right;
  View.Align := alClient;
end;

procedure TMainForm.FormShow(Sender: TObject);
begin
  InstallMainWindowHooks(Self, SystemThemeChanged);
  ApplyTheme(Self);
  if FPendingOpen <> '' then Application.QueueAsyncCall(OpenPending, 0);
end;

{ ---------------------------------------------------------------- theme }

procedure TMainForm.UpdateThemeMenu;
var
  M: TThemeMode;
begin
  M := ThemeModeFromName(FSettings.Theme);
  MiThemeSystem.Checked := M = tmSystem;
  MiThemeLight.Checked := M = tmLight;
  MiThemeDark.Checked := M = tmDark;
end;

procedure TMainForm.CmdTheme(Sender: TObject);
var
  M: TThemeMode;
begin
  if Sender = MiThemeLight then M := tmLight
  else if Sender = MiThemeDark then M := tmDark
  else M := tmSystem;
  FSettings.Theme := ThemeModeName(M);
  FSettings.Save;
  UpdateThemeMenu;
  SetThemeMode(M);
  ApplyTheme(Self);
  if FCurRow >= 0 then ShowRow(FCurRow, False) else ClearView; // the message pane follows the theme
end;

{ Windows' light/dark setting changed; only matters when following the system. }
procedure TMainForm.SystemThemeChanged(Sender: TObject);
begin
  if ThemeModeFromName(FSettings.Theme) <> tmSystem then Exit;
  SetThemeMode(tmSystem);
  ApplyTheme(Self);
  if FCurRow >= 0 then ShowRow(FCurRow, False) else ClearView;
end;

procedure TMainForm.UpdateViewMenus;
begin
  MiWrapOn.Checked := FSettings.WordWrapMode = 'on';
  MiWrapOff.Checked := FSettings.WordWrapMode = 'off';
  MiWrapAuto.Checked := not (MiWrapOn.Checked or MiWrapOff.Checked);
  MiPaneBlack.Checked := FSettings.PaneStyle = 'black';
  MiPaneTheme.Checked := not MiPaneBlack.Checked;
end;

procedure TMainForm.CmdWrap(Sender: TObject);
begin
  if Sender = MiWrapOn then FSettings.WordWrapMode := 'on'
  else if Sender = MiWrapOff then FSettings.WordWrapMode := 'off'
  else FSettings.WordWrapMode := 'auto';
  FSettings.Save;
  UpdateViewMenus;
  if FCurRow >= 0 then ShowRow(FCurRow, False);
end;

procedure TMainForm.CmdPane(Sender: TObject);
begin
  if Sender = MiPaneBlack then FSettings.PaneStyle := 'black' else FSettings.PaneStyle := 'theme';
  FSettings.Save;
  UpdateViewMenus;
  if FCurRow >= 0 then ShowRow(FCurRow, False);
end;

{ Word wrap and pane color for the message about to be shown. ANSI art is never
  wrapped and always on black; tables are not wrapped but follow the theme. }
procedure TMainForm.ConfigureView(Layout: TMessageLayout);
begin
  View.LightPane := (FSettings.PaneStyle <> 'black') and not DarkActive and (Layout <> mlArt);
  if FSettings.WordWrapMode = 'on' then View.WordWrap := True
  else if FSettings.WordWrapMode = 'off' then View.WordWrap := False
  else View.WordWrap := Layout = mlText;
end;

procedure TMainForm.ColumnsResized(Sender: TObject);
begin
  FSettings.ConfColumns := ConfHeader.WidthsText;
  FSettings.MsgColumns := MsgHeader.WidthsText;
  FSettings.Save;
end;

procedure TMainForm.DialogShow(Sender: TObject);
begin
  ApplyTheme(TCustomForm(Sender));
end;

procedure TMainForm.OpenPending(Data: PtrInt);
var
  P: string;
begin
  P := FPendingOpen;
  FPendingOpen := '';
  if P <> '' then LoadPacket(P);
end;

procedure TMainForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  if FState <> nil then FState.Save;
  FSettings.Save;
end;

procedure TMainForm.StateChanged;
begin
  FSaveTimer.Enabled := False; // restart the countdown
  FSaveTimer.Enabled := True;
end;

procedure TMainForm.SaveTimerFired(Sender: TObject);
begin
  FSaveTimer.Enabled := False;
  if FState <> nil then
  try
    FState.Save;
  except
    on E: Exception do SetStatus('Could not save read flags: ' + E.Message);
  end;
end;

procedure TMainForm.SetStatus(const S: string);
begin
  Status.Caption := S;
end;

{ ---------------------------------------------------------------- packet loading }

function TMainForm.HasData: Boolean;
begin
  Result := FMessages <> nil;
end;

{ Closes whatever is open. }
procedure TMainForm.ResetData;
begin
  if FState <> nil then FState.Save;
  FreeAndNil(FState);
  FreeAndNil(FReplies);
  FRows.Clear;
  FCurRow := -1;
  if MsgList <> nil then MsgList.Items.Clear;
  FCurConf := nil;
  FByConf.Clear;                    // holds references into FMessages: clear first
  if FOwnsMessages then FMessages.Free;
  FMessages := nil;
  FOwnsMessages := False;
  FreeAndNil(FPackets);
  FreeAndNil(FBase);
  FreeAndNil(FPacket);
  FConfNames := nil;
  FHistoryNote := '';
end;

{ Opens the message base for a BBS. If the file is damaged, offers to move it aside
  and start a new one. Never raises: on failure the reader works without history. }
function TMainForm.OpenBase(const BbsId: string; out Reason: string): Boolean;
var
  Path, Aside, Dummy: string;
begin
  FBase := TMessageBase.Open(MessageDir, BbsId, Reason);
  Path := TMessageBase.FileFor(MessageDir, BbsId);
  if (FBase = nil) and FileExists(Path) and SqliteReady(Dummy) then
  begin
    Screen.Cursor := crDefault;
    if MessageDlg('Saved messages unavailable',
         Format('The saved-message file for %s could not be used:'#10'%s'#10#10'%s'#10#10 +
                'Move it aside and start a new one? Messages in the packet you are opening will be saved again; ' +
                'older history stays in the moved file.', [BbsId, Reason, Path]),
         mtWarning, [mbYes, mbNo], 0) = mrYes then
    begin
      Aside := Path + '.damaged-' + FormatDateTime('yyyymmdd-hhnnss', Now);
      if RenameFile(Path, Aside) then
      begin
        if FileExists(Path + '-journal') then RenameFile(Path + '-journal', Aside + '-journal');
        FBase := TMessageBase.Open(MessageDir, BbsId, Reason);
      end
      else
        Reason := 'could not move ' + Path + ' aside';
    end;
    Screen.Cursor := crHourGlass;
  end;
  Result := FBase <> nil;
end;

procedure TMainForm.LoadPacket(const Path: string);
var
  P: TQwkPacket;
  Reason: string;
  R: TImportResult;
  Extra: TList<Integer>;
  C: TQwkConference;
  Known: TDictionary<Integer, Boolean>;
  BaseConfs: TQwkConferenceArray;
  N: Integer;
begin
  Screen.Cursor := crHourGlass;
  try
    try
      P := TQwkPacket.Load(Path);
    except
      on E: Exception do
      begin
        Screen.Cursor := crDefault;
        SetStatus('Could not open the packet.');
        MessageDlg('Could not open packet', E.Message, mtError, [mbOK], 0);
        Exit;
      end;
    end;

    ResetData;
    FPacket := P;
    FBbsId := P.BbsId;
    FBbsName := P.Control.BbsName;
    FControlUser := P.Control.UserName;
    FReplyName := P.UserName;
    FDoor := P.DoorName;
    FQwke := P.SupportsQwke;
    SetLength(FConfNames, P.Conferences.Count);
    for N := 0 to P.Conferences.Count - 1 do FConfNames[N] := P.Conferences[N];

    // Save the packet into the message base and read from there, so older messages show too.
    if OpenBase(P.BbsId, Reason) then
    begin
      try
        SetStatus('Saving messages...');
        Application.ProcessMessages;
        R := FBase.Import(P);
        FMessages := FBase.LoadMessages;
        FOwnsMessages := True;
        FPackets := FBase.LoadPackets;
        FHistoryNote := Format('%d new saved; %d messages from %d packet(s) in history',
          [R.Added, FMessages.Count, FPackets.Count]);

        // Conferences only seen in older packets go after the packet's own list.
        BaseConfs := FBase.LoadConferences;
        Known := TDictionary<Integer, Boolean>.Create;
        Extra := TList<Integer>.Create;
        try
          for C in FConfNames do Known.AddOrSetValue(C.Number, True);
          for C in BaseConfs do
            if not Known.ContainsKey(C.Number) then
            begin
              SetLength(FConfNames, Length(FConfNames) + 1);
              FConfNames[High(FConfNames)] := C;
              Known.Add(C.Number, True);
            end;
        finally
          Known.Free;
          Extra.Free;
        end;
      except
        on E: Exception do
        begin
          // Anything going wrong with the base: carry on with the packet alone.
          if FOwnsMessages then FreeAndNil(FMessages);
          FOwnsMessages := False;
          FreeAndNil(FPackets);
          FreeAndNil(FBase);
          Reason := E.Message;
        end;
      end;
    end;
    if FMessages = nil then
    begin
      FMessages := P.Messages;
      FOwnsMessages := False;
      FHistoryNote := 'history off: ' + Reason;
    end;

    if DirectoryExists(Path) then FSettings.LastDirectory := ExtractFileDir(ExcludeTrailingPathDelimiter(Path))
    else FSettings.LastDirectory := ExtractFileDir(Path);
    FSettings.Save;
    StartReading;
  finally
    Screen.Cursor := crDefault;
  end;

  if P.Warnings.Count > 0 then
    MessageDlg('Packet opened with warnings', P.Warnings.Text, mtWarning, [mbOK], 0);
  if FSettings.AutoCollect then CollectTaglinesFrom(P.Messages, P.BbsId);
end;

{ Reads a BBS's saved messages without a packet. }
procedure TMainForm.OpenSaved(const BbsId: string);
var
  Reason: string;
  M: TQwkMessage;
  Known: TDictionary<Integer, Boolean>;
  C: TQwkConference;
begin
  Screen.Cursor := crHourGlass;
  try
    ResetData;
    if not OpenBase(BbsId, Reason) then
    begin
      Screen.Cursor := crDefault;
      Caption := AppTitle;
      RebuildConferences;
      ClearView;
      SetStatus('Could not open saved messages.');
      MessageDlg('Saved messages', 'The saved messages for ' + BbsId + ' could not be opened:'#10 + Reason,
        mtError, [mbOK], 0);
      Exit;
    end;
    try
      FMessages := FBase.LoadMessages;
      FOwnsMessages := True;
      FPackets := FBase.LoadPackets;
    except
      on E: Exception do
      begin
        ResetData;
        Screen.Cursor := crDefault;
        RebuildConferences;
        ClearView;
        MessageDlg('Saved messages', 'The saved messages for ' + BbsId + ' could not be read:'#10 + E.Message,
          mtError, [mbOK], 0);
        Exit;
      end;
    end;

    FBbsId := UpperCase(BbsId);
    FBbsName := FBase.GetMeta('bbs_name');
    if FBbsName = '' then FBbsName := FBbsId;
    FControlUser := FBase.GetMeta('user_name');
    FReplyName := FBase.GetMeta('reply_name');
    FDoor := FBase.GetMeta('door');
    FQwke := FBase.GetMeta('qwke') = '1';
    FConfNames := FBase.LoadConferences;
    Known := TDictionary<Integer, Boolean>.Create;
    try
      for C in FConfNames do Known.AddOrSetValue(C.Number, True);
      for M in FMessages do
        if not Known.ContainsKey(M.Conference) then
        begin
          Known.Add(M.Conference, True);
          C.Number := M.Conference;
          C.Name := 'Conference ' + IntToStr(M.Conference);
          SetLength(FConfNames, Length(FConfNames) + 1);
          FConfNames[High(FConfNames)] := C;
        end;
    finally
      Known.Free;
    end;
    FHistoryNote := Format('saved messages only (no packet open): %d messages from %d packet(s)',
      [FMessages.Count, FPackets.Count]);
    StartReading;
  finally
    Screen.Cursor := crDefault;
  end;
end;

{ Shared by LoadPacket and OpenSaved once FMessages and the BBS details are set. }
procedure TMainForm.StartReading;
var
  M: TQwkMessage;
  L: TList<TQwkMessage>;
  I, Unread, Normal: Integer;
begin
  FState := TReadState.Open(StateDir, FBbsId);
  FReplies := TReplyStore.Open(ReplyDir, FBbsId);
  for M in FMessages do
  begin
    if not FByConf.TryGetValue(M.Conference, L) then
    begin
      L := TList<TQwkMessage>.Create;
      FByConf.Add(M.Conference, L);
    end;
    L.Add(M);
  end;

  UpdateCaption;
  FCurConf := nil;
  RebuildConferences;

  Unread := 0; Normal := 0;
  for I := 0 to FConfs.Count - 1 do
    if FConfs[I].Kind = ckNormal then begin Inc(Unread, FConfs[I].Unread); Inc(Normal); end;
  SetStatus(Format('%d messages (%d unread) in %d conferences  |  user %s  |  %s  |  %s',
    [FMessages.Count, Unread, Normal, FReplyName, FDoor, FHistoryNote]));

  for I := 0 to FConfs.Count - 1 do
    if (FConfs[I].Kind = ckNormal) and (FConfs[I].Unread > 0) then begin SelectConf(I); Break; end;
  if FCurConf = nil then
    for I := 0 to FConfs.Count - 1 do
      if FConfs[I].Kind = ckNormal then begin SelectConf(I); Break; end;
  if FCurConf = nil then ClearView;
end;

function TMainForm.ConfName(Number: Integer): string;
var
  C: TQwkConference;
begin
  for C in FConfNames do
    if C.Number = Number then Exit(C.Name);
  Result := 'Conference ' + IntToStr(Number);
end;

{ A message body, from the message base or the packet. A read error shows in the
  message pane instead of stopping the program. }
function TMainForm.BodyOf(M: TQwkMessage): TParsedBody;
begin
  try
    if (M.DbId > 0) and (FBase <> nil) then Result := ParseBody(FBase.LoadBody(M.DbId))
    else if FPacket <> nil then Result := FPacket.Body(M)
    else Result := Default(TParsedBody);
  except
    on E: Exception do
    begin
      Result := Default(TParsedBody);
      Result.Text := '[This message could not be read from the saved-message file: ' + E.Message + ']'#10#10 +
                     '[If this keeps happening, delete ' + TMessageBase.FileFor(MessageDir, FBbsId) +
                     ' and reopen the packet.]';
    end;
  end;
end;

procedure TMainForm.RebuildConferences;
var
  E: TConfEntry;
  C: TQwkConference;
  L: TList<TQwkMessage>;
  M: TQwkMessage;
  OldKind: TConfKind;
  OldNumber, I: Integer;
  HadOld: Boolean;
begin
  HadOld := FCurConf <> nil;
  OldKind := ckNormal; OldNumber := 0;
  if HadOld then begin OldKind := FCurConf.Kind; OldNumber := FCurConf.Number; end;
  FCurConf := nil;
  FConfs.Clear;
  if not HasData then begin ConfList.Items.Clear; Exit; end;

  E := TConfEntry.Create;
  E.Kind := ckReplies; E.Number := -1; E.Name := 'Reply Queue'; E.Total := FReplies.Items.Count;
  FConfs.Add(E);
  if (FPacket <> nil) and (FPacket.TextFileNames.Count > 0) then
  begin
    E := TConfEntry.Create;
    E.Kind := ckFiles; E.Number := -2; E.Name := 'Bulletins & Files'; E.Total := FPacket.TextFileNames.Count;
    FConfs.Add(E);
  end;

  for C in FConfNames do
  begin
    if not FByConf.TryGetValue(C.Number, L) then L := nil;
    if (L = nil) and not FSettings.ShowEmptyConfs then Continue;
    E := TConfEntry.Create;
    E.Kind := ckNormal;
    E.Number := C.Number;
    E.Name := C.Name;
    if L <> nil then
    begin
      E.Total := L.Count;
      for M in L do if not FState.IsRead(M) then Inc(E.Unread);
    end;
    FConfs.Add(E);
  end;

  FLoadingList := True;
  ConfList.Items.BeginUpdate;
  try
    ConfList.Items.Clear;
    for I := 0 to FConfs.Count - 1 do FillConf(ConfList.Items.Add, FConfs[I]);
  finally
    ConfList.Items.EndUpdate;
    FLoadingList := False;
  end;
  if HadOld then
    for I := 0 to FConfs.Count - 1 do
      if (FConfs[I].Kind = OldKind) and (FConfs[I].Number = OldNumber) then
      begin
        FCurConf := FConfs[I];
        ConfList.ItemIndex := I;
        Break;
      end;
end;

function TMainForm.IsPersonal(M: TQwkMessage): Boolean;
begin
  Result := HasData and
            (SameText(M.ToName, FControlUser) or SameText(M.ToName, FReplyName));
end;

procedure TMainForm.LoadRows(KeepMsg: TQwkMessage; const KeepReplyId: string);
var
  L: TList<TQwkMessage>;
  Items: TThreadItems;
  I, Sel: Integer;
  R: TRow;
  Rep: TReplyMessage;
  M: TQwkMessage;
begin
  FRows.Clear;
  FCurRow := -1;
  UpdateCaption;
  if (FCurConf <> nil) and HasData then
    case FCurConf.Kind of
      ckReplies:
        for Rep in FReplies.Items do
        begin
          R := TRow.Create; R.Kind := rkReply; R.Reply := Rep;
          FRows.Add(R);
        end;
      ckFiles:
        for I := 0 to FPacket.TextFileNames.Count - 1 do
        begin
          R := TRow.Create; R.Kind := rkFile; R.FileName := FPacket.TextFileNames[I];
          FRows.Add(R);
        end;
      ckNormal:
        if FByConf.TryGetValue(FCurConf.Number, L) then
        begin
          if FSettings.Threaded then Items := ThreadMessages(L)
          else
          begin
            SetLength(Items, L.Count);
            for I := 0 to L.Count - 1 do begin Items[I].Msg := L[I]; Items[I].Depth := 0; end;
          end;
          for I := 0 to High(Items) do
          begin
            M := Items[I].Msg;
            R := TRow.Create; R.Kind := rkMessage; R.Msg := M; R.Depth := Items[I].Depth;
            R.Unread := not FState.IsRead(M);
            R.Marked := FState.IsMarked(M);
            R.Personal := IsPersonal(M);
            FRows.Add(R);
          end;
        end;
    end;

  FLoadingList := True;
  MsgList.Items.BeginUpdate;
  try
    MsgList.Items.Clear;
    for I := 0 to FRows.Count - 1 do FillMsg(MsgList.Items.Add, FRows[I]);
  finally
    MsgList.Items.EndUpdate;
    FLoadingList := False;
  end;

  Sel := -1;
  for I := 0 to FRows.Count - 1 do
    if ((KeepMsg <> nil) and (FRows[I].Msg = KeepMsg)) or
       ((KeepReplyId <> '') and (FRows[I].Reply <> nil) and (FRows[I].Reply.Id = KeepReplyId)) then
    begin Sel := I; Break; end;
  if Sel < 0 then
    for I := 0 to FRows.Count - 1 do
      if FRows[I].Unread then begin Sel := I; Break; end;
  if (Sel < 0) and (FRows.Count > 0) then Sel := 0;
  if Sel >= 0 then SelectRow(Sel) else ClearView;
end;

procedure TMainForm.SelectConf(Index: Integer);
begin
  if (Index < 0) or (Index >= FConfs.Count) then Exit;
  if ConfList.ItemIndex <> Index then ConfList.ItemIndex := Index; // fires ConfSelect
  if FCurConf <> FConfs[Index] then
  begin
    if FState <> nil then FState.Save;
    FCurConf := FConfs[Index];
    LoadRows;
  end;
  if ConfList.Items.Count > Index then EnsureVisible(ConfList, Index);
end;

procedure TMainForm.SelectRow(Index: Integer);
begin
  if (Index < 0) or (Index >= FRows.Count) then Exit;
  if MsgList.ItemIndex <> Index then MsgList.ItemIndex := Index; // fires MsgSelect
  if FCurRow <> Index then ShowRow(Index, True);
  EnsureVisible(MsgList, Index);
end;

{ Rewrites the text of one message row and of the current conference's counts. }
procedure TMainForm.RefreshRow(Index: Integer);
var
  CI: Integer;
begin
  if (Index >= 0) and (Index < MsgList.Items.Count) and (Index < FRows.Count) then
    FillMsg(MsgList.Items[Index], FRows[Index]);
  CI := FConfs.IndexOf(FCurConf);
  if (CI >= 0) and (CI < ConfList.Items.Count) then FillConf(ConfList.Items[CI], FConfs[CI]);
end;

function TMainForm.CurrentRow: TRow;
begin
  if (FCurRow >= 0) and (FCurRow < FRows.Count) then Result := FRows[FCurRow] else Result := nil;
end;

procedure TMainForm.ClearView;
var
  Empty: TCellLines;
begin
  FCurRow := -1;
  Empty := nil;
  ConfigureView(mlText);
  View.SetLines(Empty);
  LbFrom.Caption := ''; LbTo.Caption := ''; LbSubject.Caption := ''; LbDate.Caption := ''; LbInfo.Caption := '';
end;

procedure TMainForm.ShowRow(Index: Integer; MarkRead: Boolean);
var
  R: TRow;
  M: TQwkMessage;
  B: TParsedBody;
  Lines, BodyLines: TCellLines;
  K: TKludge;
  I: Integer;
  Info: string;
  PI: TPacketInfo;
begin
  FCurRow := Index;
  R := CurrentRow;
  if (R = nil) or not HasData then begin ClearView; Exit; end;
  FCurRow := Index;

  case R.Kind of
    rkMessage:
      begin
        M := R.Msg;
        B := BodyOf(M);
        Lines := nil;
        if FSettings.ShowKludges and (Length(B.Kludges) > 0) then
        begin
          for K in B.Kludges do AddPlainLine(Lines, '@' + K.Key + ': ' + K.Value, 8);
          AddPlainLine(Lines, '', 7);
        end;
        BodyLines := RenderCells(B.Text, FSettings.UseColors);
        for I := 0 to High(BodyLines) do
        begin
          SetLength(Lines, Length(Lines) + 1);
          Lines[High(Lines)] := BodyLines[I];
        end;
        ConfigureView(ClassifyLayout(B.Text));
        View.SetLines(Lines);

        LbFrom.Caption := M.FromName;
        LbTo.Caption := M.ToName;
        LbSubject.Caption := M.Subject;
        if M.Date <> 0 then LbDate.Caption := FormatDateTime('ddd, d mmm yyyy  hh:nn', M.Date)
        else LbDate.Caption := M.RawDate + ' ' + M.RawTime;
        Info := Format('#%d in %s', [M.Number, ConfName(M.Conference)]);
        if M.ReplyTo > 0 then Info := Info + Format('  |  reply to #%d', [M.ReplyTo]);
        if M.IsPrivate then Info := Info + '  |  private';
        if (FPackets <> nil) and FPackets.TryGetValue(M.PacketId, PI) then
          Info := Info + Format('  |  from %s, packet of %s', [PI.FileName, PI.PacketDate]);
        LbInfo.Caption := Info;

        if MarkRead and R.Unread then
        begin
          R.Unread := False;
          FState.SetRead(M, True); StateChanged;
          if (FCurConf <> nil) and (FCurConf.Kind = ckNormal) then Dec(FCurConf.Unread);
          RefreshRow(Index);
        end;
      end;
    rkReply:
      begin
        ConfigureView(mlText);
        View.SetLines(RenderCells(Utf8ToCp437(R.Reply.Body), False));
        LbFrom.Caption := R.Reply.FromName;
        LbTo.Caption := R.Reply.ToName;
        LbSubject.Caption := R.Reply.Subject;
        LbDate.Caption := FormatDateTime('ddd, d mmm yyyy  hh:nn', R.Reply.Created);
        Info := 'Queued for ' + ConfName(R.Reply.Conference);
        if R.Reply.ReplyTo > 0 then Info := Info + Format('  |  reply to #%d', [R.Reply.ReplyTo]);
        if R.Reply.IsPrivate then Info := Info + '  |  private';
        LbInfo.Caption := Info + '  |  not sent until you export a .REP';
      end;
    rkFile:
      begin
        Info := DecodeBody(FPacket.TextFile(R.FileName), False);
        if Trim(Info) = '' then
          if SameText(R.FileName, 'NEWFILES.DAT') then Info := 'No new files were listed in this packet.'
          else Info := '(This file is empty.)';
        ConfigureView(ClassifyLayout(Info));
        View.SetLines(RenderCells(Info, FSettings.UseColors));
        LbFrom.Caption := ''; LbTo.Caption := ''; LbDate.Caption := '';
        LbSubject.Caption := FPacket.FileLabel(R.FileName);
        LbInfo.Caption := R.FileName + ', included in the packet';
      end;
  end;
end;

{ ---------------------------------------------------------------- list views }

procedure TMainForm.FillConf(Item: TListItem; E: TConfEntry);
begin
  Item.Caption := E.Name;
  Item.SubItems.Clear;
  if (E.Kind = ckNormal) and (E.Unread > 0) then Item.SubItems.Add(Format('%d / %d', [E.Unread, E.Total]))
  else Item.SubItems.Add(IntToStr(E.Total));
end;

procedure TMainForm.FillMsg(Item: TListItem; R: TRow);
var
  Flags: string;
begin
  Item.SubItems.Clear;
  case R.Kind of
    rkMessage:
      begin
        Flags := '';
        if R.Unread then Flags := Flags + #$E2#$97#$8F; // black circle = unread
        if R.Marked then Flags := Flags + #$E2#$9C#$93; // check mark
        if R.Personal then Flags := Flags + 'P';
        if R.Msg.IsPrivate then Flags := Flags + '*';
        Item.Caption := Flags;
        Item.SubItems.Add(IntToStr(R.Msg.Number));
        Item.SubItems.Add(R.Msg.FromName);
        Item.SubItems.Add(R.Msg.ToName);
        Item.SubItems.Add(StringOfChar(' ', R.Depth * 3) + R.Msg.Subject);
        if R.Msg.Date <> 0 then Item.SubItems.Add(FormatDateTime('yyyy-mm-dd hh:nn', R.Msg.Date))
        else Item.SubItems.Add(R.Msg.RawDate + ' ' + R.Msg.RawTime);
      end;
    rkReply:
      begin
        if R.Reply.IsPrivate then Item.Caption := '*' else Item.Caption := '';
        if R.Reply.ReplyTo > 0 then Item.SubItems.Add('>' + IntToStr(R.Reply.ReplyTo)) else Item.SubItems.Add('new');
        Item.SubItems.Add(ConfName(R.Reply.Conference));
        Item.SubItems.Add(R.Reply.ToName);
        Item.SubItems.Add(R.Reply.Subject);
        Item.SubItems.Add(FormatDateTime('yyyy-mm-dd hh:nn', R.Reply.Created));
      end;
    rkFile:
      begin
        Item.Caption := '';
        Item.SubItems.Add('');
        Item.SubItems.Add(R.FileName);
        Item.SubItems.Add('');
        Item.SubItems.Add(FPacket.FileLabel(R.FileName));
        Item.SubItems.Add('');
      end;
  end;
end;

{ Title bar: BBS and the conference being read, so it is always clear where you are. }
procedure TMainForm.UpdateCaption;
begin
  if not HasData then Caption := AppTitle
  else if FCurConf <> nil then Caption := Format('%s - %s  |  %s [%s]', [AppTitle, FCurConf.Name, FBbsName, FBbsId])
  else Caption := Format('%s - %s [%s]', [AppTitle, FBbsName, FBbsId]);
end;

{ Both lists draw their own rows: the selected row keeps a solid highlight when
  another pane has focus (Windows fades it to near-invisible), and unread rows are bold.
  Windows asks for whole rows (DrawRow); GTK asks for each cell (DrawRow for the
  first, DrawCell for the rest), so the painting is shared by PaintCells. }
procedure PaintCells(Form: TMainForm; LV: TListView; Item: TListItem; R: TRect; FirstCol, LastCol: Integer);
var
  I, X: Integer;
  CR: TRect;
  S: string;
  TS: TTextStyle;
  Bold, Italic: Boolean;
begin
  Bold := False;
  Italic := False;
  if (LV = Form.ConfList) and (Item.Index < Form.FConfs.Count) then
  begin
    Bold := Form.FConfs[Item.Index].Unread > 0;
    Italic := Form.FConfs[Item.Index].Kind <> ckNormal;
  end
  else if (LV = Form.MsgList) and (Item.Index < Form.FRows.Count) then
    Bold := Form.FRows[Item.Index].Unread;

  LV.Canvas.Font.Assign(LV.Font);
  LV.Canvas.Brush.Style := bsSolid;
  if Item.Selected then
  begin
    LV.Canvas.Brush.Color := ThemeSelBack;
    LV.Canvas.Font.Color := ThemeSelText;
  end
  else
  begin
    LV.Canvas.Brush.Color := ThemeListBack;
    LV.Canvas.Font.Color := ThemeText;
  end;
  LV.Canvas.FillRect(R);
  LV.Canvas.Font.Style := [];
  if Bold then LV.Canvas.Font.Style := LV.Canvas.Font.Style + [fsBold];
  if Italic then LV.Canvas.Font.Style := LV.Canvas.Font.Style + [fsItalic];

  TS := LV.Canvas.TextStyle;
  TS.Layout := tlCenter;
  TS.SingleLine := True;
  TS.EndEllipsis := True;
  TS.Opaque := False;
  TS.ShowPrefix := False;
  LV.Canvas.Brush.Style := bsClear;

  X := R.Left;
  for I := FirstCol to LastCol do
  begin
    CR := Types.Rect(X, R.Top, X + LV.Columns[I].Width, R.Bottom);
    if I = 0 then S := Item.Caption
    else if I - 1 < Item.SubItems.Count then S := Item.SubItems[I - 1]
    else S := '';
    Inc(CR.Left, 6);
    Dec(CR.Right, 4);
    if CR.Right > CR.Left then LV.Canvas.TextRect(CR, CR.Left, CR.Top, S, TS);
    Inc(X, LV.Columns[I].Width);
  end;
end;

procedure TMainForm.DrawRow(Sender: TCustomListView; Item: TListItem; State: TCustomDrawState;
  var DefaultDraw: Boolean);
var
  LV: TListView;
  R: TRect;
  I, W: Integer;
begin
  LV := TListView(Sender);
  R := Item.DisplayRect(drBounds);
  {$ifdef windows}
  W := 0;
  for I := 0 to LV.Columns.Count - 1 do Inc(W, LV.Columns[I].Width);
  if R.Right < R.Left + W then R.Right := R.Left + W;
  PaintCells(Self, LV, Item, R, 0, LV.Columns.Count - 1);
  {$else}
  // GTK: this call is for the first cell only; DrawCell does the rest.
  R.Right := R.Left + LV.Columns[0].Width;
  PaintCells(Self, LV, Item, R, 0, 0);
  {$endif}
  DefaultDraw := False;
end;

procedure TMainForm.DrawCell(Sender: TCustomListView; Item: TListItem; SubItem: Integer;
  State: TCustomDrawState; var DefaultDraw: Boolean);
var
  LV: TListView;
  R: TRect;
  I: Integer;
begin
  LV := TListView(Sender);
  if (SubItem < 1) or (SubItem >= LV.Columns.Count) then Exit;
  R := Item.DisplayRect(drBounds);
  for I := 0 to SubItem - 1 do Inc(R.Left, LV.Columns[I].Width);
  R.Right := R.Left + LV.Columns[SubItem].Width;
  PaintCells(Self, LV, Item, R, SubItem, SubItem);
  DefaultDraw := False;
end;

{ Scrolls a row into view only if it is off-screen (GTK's MakeVisible always
  scrolls the row to the top, hiding the entries above it). }
procedure TMainForm.EnsureVisible(LV: TListView; Index: Integer);
var
  Top: TListItem;
  Rows: Integer;
begin
  if (Index < 0) or (Index >= LV.Items.Count) then Exit;
  Rows := LV.VisibleRowCount;
  if Rows <= 0 then Rows := 10; // GTK reports 0 before the list is first painted
  Top := LV.TopItem;
  if (Top <> nil) and (Index >= Top.Index) and (Index < Top.Index + Rows) then Exit;
  // On the first page: show the list from the top rather than scrolling the row up.
  if Index < Rows - 1 then LV.Items[0].MakeVisible(False)
  else LV.Items[Index].MakeVisible(False);
end;

{ A right-click selects the conference under the mouse first, so the menu acts on it. }
procedure TMainForm.ConfContextPopup(Sender: TObject; MousePos: TPoint; var Handled: Boolean);
var
  Item: TListItem;
begin
  if (MousePos.X < 0) and (MousePos.Y < 0) then Exit; // opened from the keyboard: keep the selection
  Item := ConfList.GetItemAt(MousePos.X, MousePos.Y);
  if Item <> nil then SelectConf(Item.Index);
end;

procedure TMainForm.ConfMenuPopup(Sender: TObject);
var
  E: TConfEntry;
  Any: Boolean;
begin
  Any := False;
  if HasData then
    for E in FConfs do
      if (E.Kind = ckNormal) and (E.Unread > 0) then begin Any := True; Break; end;
  MiConfRead.Enabled := HasData and (FCurConf <> nil) and (FCurConf.Kind = ckNormal) and (FCurConf.Unread > 0);
  MiAllRead.Enabled := Any;
end;

procedure TMainForm.ConfSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
begin
  if FLoadingList or not Selected or (Item = nil) then Exit;
  if (Item.Index >= 0) and (Item.Index < FConfs.Count) and (FConfs[Item.Index] <> FCurConf) then
  begin
    if FState <> nil then FState.Save;
    FCurConf := FConfs[Item.Index];
    LoadRows;
  end;
end;

procedure TMainForm.MsgSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
begin
  if FLoadingList or not Selected or (Item = nil) then Exit;
  if (Item.Index <> FCurRow) and (Item.Index < FRows.Count) then ShowRow(Item.Index, True);
end;

procedure TMainForm.MsgDblClick(Sender: TObject);
var
  R: TRow;
begin
  R := CurrentRow;
  if R = nil then Exit;
  if R.Kind = rkReply then CmdEditReply(nil)
  else if R.Kind = rkMessage then CmdReply(nil);
end;

procedure TMainForm.FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  // Space pages through the message, then moves on to the next unread one.
  if (Key = VK_SPACE) and (Shift = []) and not (ActiveControl is TCustomEdit) then
  begin
    if not View.PageDown then CmdNextUnread(nil);
    Key := 0;
  end;
end;

{ ---------------------------------------------------------------- commands }

procedure TMainForm.CmdOpen(Sender: TObject);
var
  D: TOpenDialog;
begin
  D := TOpenDialog.Create(Self);
  try
    D.Title := 'Open QWK packet';
    D.Filter := 'QWK packets|*.qwk;*.QWK;*.qw?;*.QW?;*.zip;*.ZIP|All files|*.*';
    D.InitialDir := FSettings.LastDirectory;
    if D.Execute then LoadPacket(D.FileName);
  finally
    D.Free;
  end;
end;

procedure TMainForm.CmdOpenFolder(Sender: TObject);
var
  D: TSelectDirectoryDialog;
begin
  D := TSelectDirectoryDialog.Create(Self);
  try
    D.Title := 'Open a folder containing an extracted QWK packet';
    D.InitialDir := FSettings.LastDirectory;
    if D.Execute then LoadPacket(D.FileName);
  finally
    D.Free;
  end;
end;

procedure TMainForm.CmdExport(Sender: TObject);
var
  D: TSaveDialog;
  N: Integer;
begin
  if not HasData then Exit;
  if FReplies.Items.Count = 0 then
  begin
    MessageDlg('Export replies', 'There are no queued replies for this BBS.', mtInformation, [mbOK], 0);
    Exit;
  end;
  D := TSaveDialog.Create(Self);
  try
    D.Title := 'Save reply packet';
    D.FileName := FBbsId + '.REP';
    D.DefaultExt := 'REP';
    D.Filter := 'QWK reply packet|*.rep;*.REP';
    D.Options := D.Options + [ofOverwritePrompt];
    if FSettings.ReplyDirectory <> '' then D.InitialDir := FSettings.ReplyDirectory
    else D.InitialDir := FSettings.LastDirectory;
    if not D.Execute then Exit;
    try
      WriteRepFile(D.FileName, FBbsId, FReplies.Items, FQwke);
    except
      on E: Exception do
      begin
        MessageDlg('Export failed', E.Message, mtError, [mbOK], 0);
        Exit;
      end;
    end;
    FSettings.ReplyDirectory := ExtractFileDir(D.FileName);
    FSettings.Save;
    N := FReplies.Items.Count;
    SetStatus(Format('Wrote %d replies to %s.', [N, D.FileName]));
    if MessageDlg('Replies exported', Format('Wrote %d replies to'#10'%s'#10#10 +
       'Upload it to the BBS. Clear the reply queue now?', [N, D.FileName]), mtConfirmation, [mbYes, mbNo], 0) = mrYes then
    begin
      FReplies.Clear;
      RebuildConferences;
      if (FCurConf <> nil) and (FCurConf.Kind = ckReplies) then LoadRows;
    end;
  finally
    D.Free;
  end;
end;

procedure TMainForm.CmdExit(Sender: TObject);
begin
  Close;
end;

procedure TMainForm.CmdCopy(Sender: TObject);
begin
  if ActiveControl is TCustomEdit then Exit;
  Clipboard.AsText := View.PlainText;
  SetStatus('Message text copied to the clipboard.');
end;

procedure TMainForm.CmdNextUnread(Sender: TObject);
var
  I, Start, CI, K: Integer;
begin
  if not HasData then Exit;
  Start := FCurRow + 1;
  for I := Start to FRows.Count - 1 do
    if FRows[I].Unread then begin SelectRow(I); Exit; end;
  CI := FConfs.IndexOf(FCurConf);
  for K := 1 to FConfs.Count do
  begin
    I := (CI + K) mod FConfs.Count;
    if (FConfs[I].Kind = ckNormal) and (FConfs[I].Unread > 0) then begin SelectConf(I); Exit; end;
  end;
  SetStatus('No more unread messages.');
end;

procedure TMainForm.CmdMarkUnread(Sender: TObject);
var
  R: TRow;
begin
  R := CurrentRow;
  if (R = nil) or (R.Kind <> rkMessage) or R.Unread then Exit;
  R.Unread := True;
  FState.SetRead(R.Msg, False); StateChanged;
  if (FCurConf <> nil) and (FCurConf.Kind = ckNormal) then Inc(FCurConf.Unread);
  RefreshRow(FCurRow);
end;

{ Marks every message in one conference read. The caller refreshes the lists. }
procedure TMainForm.MarkConfRead(E: TConfEntry);
var
  L: TList<TQwkMessage>;
  M: TQwkMessage;
begin
  if (E.Kind <> ckNormal) or (E.Unread = 0) then Exit;
  if FByConf.TryGetValue(E.Number, L) then
    for M in L do FState.SetRead(M, True);
  E.Unread := 0;
end;

{ Clears the unread flag on the shown rows and redraws both lists' counts. }
procedure TMainForm.RefreshAfterMarkRead;
var
  I: Integer;
begin
  StateChanged;
  MsgList.Items.BeginUpdate;
  try
    for I := 0 to FRows.Count - 1 do
      if (FRows[I].Kind = rkMessage) and FRows[I].Unread and FState.IsRead(FRows[I].Msg) then
      begin
        FRows[I].Unread := False;
        if I < MsgList.Items.Count then FillMsg(MsgList.Items[I], FRows[I]);
      end;
  finally
    MsgList.Items.EndUpdate;
  end;
  ConfList.Items.BeginUpdate;
  try
    for I := 0 to FConfs.Count - 1 do
      if I < ConfList.Items.Count then FillConf(ConfList.Items[I], FConfs[I]);
  finally
    ConfList.Items.EndUpdate;
  end;
end;

procedure TMainForm.CmdMarkConfRead(Sender: TObject);
var
  N: Integer;
begin
  if not HasData or (FCurConf = nil) or (FCurConf.Kind <> ckNormal) then
  begin
    SetStatus('Select a conference first.');
    Exit;
  end;
  N := FCurConf.Unread;
  if N = 0 then
  begin
    SetStatus('There are no unread messages in ' + FCurConf.Name + '.');
    Exit;
  end;
  if MessageDlg('Mark conference read', Format('Mark all %d unread messages in %s as read?', [N, FCurConf.Name]),
       mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  MarkConfRead(FCurConf);
  RefreshAfterMarkRead;
  SetStatus(Format('Marked %d messages in %s as read.', [N, FCurConf.Name]));
end;

procedure TMainForm.CmdMarkAllRead(Sender: TObject);
var
  E: TConfEntry;
  N, Confs: Integer;
begin
  if not HasData then Exit;
  N := 0; Confs := 0;
  for E in FConfs do
    if (E.Kind = ckNormal) and (E.Unread > 0) then begin Inc(N, E.Unread); Inc(Confs); end;
  if N = 0 then
  begin
    SetStatus('There are no unread messages.');
    Exit;
  end;
  if MessageDlg('Mark all read', Format('Mark all %d unread messages in %d conferences as read?', [N, Confs]),
       mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  for E in FConfs do MarkConfRead(E);
  RefreshAfterMarkRead;
  SetStatus(Format('Marked %d messages in %d conferences as read.', [N, Confs]));
end;

procedure TMainForm.CmdToggleMark(Sender: TObject);
var
  R: TRow;
begin
  R := CurrentRow;
  if (R = nil) or (R.Kind <> rkMessage) then Exit;
  R.Marked := not R.Marked;
  FState.SetMarked(R.Msg, R.Marked); StateChanged;
  RefreshRow(FCurRow);
end;

function TMainForm.ConfArray: TQwkConferenceArray;
begin
  Result := Copy(FConfNames);
end;

function TMainForm.Taglines: TTaglineStore;
begin
  if FTaglines = nil then FTaglines := TTaglineStore.Open(FSettings.TaglinesPath);
  Result := FTaglines;
end;

function TMainForm.RandomTagline: string;
begin
  Result := Taglines.RandomTagline;
end;

procedure TMainForm.EditReply(const Title: string; Conference: Integer; const ToName, Subject: string;
  IsPrivate: Boolean; ReplyTo: Integer; const Body: string; Existing: TReplyMessage);
var
  F: TReplyForm;
  Text: string;
  Caret: Integer;
  TagFunc: TTaglineFunc;
  R: TReplyMessage;
begin
  Text := Body;
  Caret := -1;
  if (Existing = nil) and FSettings.AutoAppend and (Taglines.Count > 0) then
  begin
    Caret := Length(Text);
    Text := Text + #10#10'... ' + RandomTagline + #10;
  end;
  if Taglines.Count > 0 then TagFunc := RandomTagline else TagFunc := nil;

  F := TReplyForm.CreateEditor(Self, Title, ConfArray, Conference, ToName, Subject, IsPrivate, Text, Caret,
    FQwke, TagFunc);
  try
    if F.ShowModal <> mrOk then Exit;
    R := TReplyMessage.Create;
    if Existing <> nil then
    begin
      R.Id := Existing.Id;
      R.Created := Existing.Created;
    end;
    R.Conference := F.Conference;
    R.ToName := F.ToName;
    R.FromName := FReplyName;
    R.Subject := F.Subject;
    R.IsPrivate := F.IsPrivate;
    R.ReplyTo := ReplyTo;
    R.Body := HardWrap(F.Body);
    FReplies.AddOrUpdate(R);
    RebuildConferences;
    if (FCurConf <> nil) and (FCurConf.Kind = ckReplies) then LoadRows(nil, R.Id);
    SetStatus(Format('Reply queued (%d waiting). Use File > Export Replies to make the .REP packet.', [FReplies.Items.Count]));
  finally
    F.Free;
  end;
end;

procedure TMainForm.CmdReply(Sender: TObject);
var
  R: TRow;
  M: TQwkMessage;
begin
  R := CurrentRow;
  if not HasData or (R = nil) or (R.Kind <> rkMessage) then Exit;
  M := R.Msg;
  EditReply(Format('Reply to #%d', [M.Number]), M.Conference, M.FromName, ReSubject(M.Subject), M.IsPrivate,
    M.Number, QuoteMessage(M.FromName, M.ToName, StripCodes(BodyOf(M).Text)) + #10, nil);
end;

procedure TMainForm.CmdNew(Sender: TObject);
var
  Conf: Integer;
begin
  if not HasData then Exit;
  if (FCurConf <> nil) and (FCurConf.Kind = ckNormal) then Conf := FCurConf.Number
  else if Length(FConfNames) > 0 then Conf := FConfNames[0].Number
  else Conf := 0;
  EditReply('New Message', Conf, 'All', '', False, 0, '', nil);
end;

procedure TMainForm.CmdEditReply(Sender: TObject);
var
  R: TRow;
begin
  R := CurrentRow;
  if (R = nil) or (R.Kind <> rkReply) then Exit;
  EditReply('Edit Reply', R.Reply.Conference, R.Reply.ToName, R.Reply.Subject, R.Reply.IsPrivate,
    R.Reply.ReplyTo, R.Reply.Body, R.Reply);
end;

procedure TMainForm.CmdDeleteReply(Sender: TObject);
var
  R: TRow;
begin
  R := CurrentRow;
  if (R = nil) or (R.Kind <> rkReply) then Exit;
  if MessageDlg('Delete reply', Format('Delete the queued reply "%s" to %s?', [R.Reply.Subject, R.Reply.ToName]),
     mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  FReplies.Remove(R.Reply.Id);
  RebuildConferences;
  LoadRows;
end;

procedure TMainForm.CmdGrabTagline(Sender: TObject);
var
  R: TRow;
  Found, Prompt, Text: string;
begin
  R := CurrentRow;
  if not HasData or (R = nil) or (R.Kind <> rkMessage) then Exit;
  Found := FindTagline(StripCodes(BodyOf(R.Msg).Text));
  if Found = '' then Prompt := 'No tagline was found in this message. Type or paste one to save it:'
  else if Taglines.Contains(Found) then Prompt := 'This tagline is already in your file. Edit it to save a variant:'
  else Prompt := 'Save this tagline? You can edit it first.';
  Text := Found;
  if not InputQuery('Grab tagline', Prompt, Text) then Exit;
  Text := Trim(Text);
  if Text = '' then Exit;
  if Taglines.Add(Text) then
    SetStatus(Format('Saved tagline. %d in %s', [Taglines.Count, Taglines.Path]))
  else
    SetStatus('That tagline is already in your file.');
end;

procedure TMainForm.CollectTaglinesFrom(List: TQwkMessageList; const What: string);
var
  M: TQwkMessage;
  Found: TStringList;
  T: string;
  Added: Integer;
begin
  Screen.Cursor := crHourGlass;
  Found := TStringList.Create;
  try
    SetStatus('Collecting taglines...');
    Application.ProcessMessages;
    for M in List do
    begin
      T := FindTagline(StripCodes(BodyOf(M).Text));
      if T <> '' then Found.Add(T);
    end;
    Added := Taglines.AddMany(Found);
    SetStatus(Format('Found %d taglines in %s; %d new. %d in %s',
      [Found.Count, What, Added, Taglines.Count, Taglines.Path]));
  finally
    Found.Free;
    Screen.Cursor := crDefault;
  end;
end;

{ Collects from everything being shown: the whole message history when it is available. }
procedure TMainForm.CmdCollectTaglines(Sender: TObject);
begin
  if not HasData then Exit;
  if FBase <> nil then CollectTaglinesFrom(FMessages, FBbsId + ' (all saved messages)')
  else CollectTaglinesFrom(FMessages, FBbsId);
end;

{ Lets the user pick one of the BBSes that have saved messages. }
procedure TMainForm.CmdOpenSaved(Sender: TObject);
var
  Ids: TStringList;
  F: TForm;
  LB: TListBox;
  Ok, Cancel: TButton;
  Bottom: TPanel;
begin
  Ids := TStringList.Create;
  try
    TMessageBase.ListBases(MessageDir, Ids);
    Ids.Sort;
    if Ids.Count = 0 then
    begin
      MessageDlg('Saved messages', 'No messages have been saved yet. Open a packet first; its messages are ' +
        'saved automatically.'#10#10'Saved messages are kept in:'#10 + MessageDir, mtInformation, [mbOK], 0);
      Exit;
    end;

    F := TForm.CreateNew(Self);
    try
      F.Caption := 'Open saved messages';
      F.Width := 360;
      F.Height := 360;
      F.Position := poOwnerFormCenter;
      Bottom := TPanel.Create(F);
      Bottom.Parent := F;
      Bottom.Align := alBottom;
      Bottom.Height := 46;
      Bottom.BevelOuter := bvNone;
      Cancel := TButton.Create(F);
      Cancel.Parent := Bottom;
      Cancel.Caption := 'Cancel';
      Cancel.ModalResult := mrCancel;
      Cancel.Cancel := True;
      Cancel.SetBounds(Bottom.ClientWidth - 100, 10, 88, 28);
      Cancel.Anchors := [akTop, akRight];
      Ok := TButton.Create(F);
      Ok.Parent := Bottom;
      Ok.Caption := 'Open';
      Ok.ModalResult := mrOk;
      Ok.Default := True;
      Ok.SetBounds(Bottom.ClientWidth - 196, 10, 88, 28);
      Ok.Anchors := [akTop, akRight];
      LB := TListBox.Create(F);
      LB.Parent := F;
      LB.Align := alClient;
      LB.BorderSpacing.Around := 10;
      LB.Items.Assign(Ids);
      LB.ItemIndex := Ids.IndexOf(FBbsId);
      if LB.ItemIndex < 0 then LB.ItemIndex := 0;
      F.OnShow := DialogShow;
      if (F.ShowModal = mrOk) and (LB.ItemIndex >= 0) then OpenSaved(LB.Items[LB.ItemIndex]);
    finally
      F.Free;
    end;
  finally
    Ids.Free;
  end;
end;

procedure TMainForm.CmdOpenTaglines(Sender: TObject);
var
  Path: string;
begin
  Path := FSettings.TaglinesPath;
  if not FileExists(Path) then
  begin
    ForceDirectories(ExtractFileDir(Path));
    WriteTextFile(Path, '');
  end;
  if not OpenDocument(Path) then
    MessageDlg('Could not open file', 'No program is set up to open:'#10 + Path, mtError, [mbOK], 0);
end;

procedure TMainForm.CmdChooseTaglines(Sender: TObject);
var
  D: TOpenDialog;
begin
  D := TOpenDialog.Create(Self);
  try
    D.Title := 'Choose a taglines file (one per line)';
    D.InitialDir := ExtractFileDir(FSettings.TaglinesPath);
    if not D.Execute then Exit;
    FSettings.TaglinesFile := D.FileName;
    FSettings.Save;
    FreeAndNil(FTaglines);
    SetStatus(Format('Taglines file: %s (%d taglines)', [D.FileName, Taglines.Count]));
  finally
    D.Free;
  end;
end;

procedure TMainForm.CmdToggleOption(Sender: TObject);
var
  Keep: TQwkMessage;
  R: TRow;
begin
  FSettings.Threaded := MiThreaded.Checked;
  FSettings.UseColors := MiColors.Checked;
  FSettings.ShowKludges := MiKludges.Checked;
  FSettings.ShowEmptyConfs := MiEmpty.Checked;
  FSettings.AutoCollect := MiAutoCollect.Checked;
  FSettings.AutoAppend := MiAutoAppend.Checked;
  FSettings.Save;

  if not HasData then Exit;
  R := CurrentRow;
  if (R <> nil) and (R.Kind = rkMessage) then Keep := R.Msg else Keep := nil;
  if Sender = MiThreaded then LoadRows(Keep)
  else if Sender = MiEmpty then begin RebuildConferences; LoadRows(Keep); end
  else if (Sender = MiColors) or (Sender = MiKludges) then
    if FCurRow >= 0 then ShowRow(FCurRow, False);
end;

procedure TMainForm.CmdAbout(Sender: TObject);
var
  Where: string;
begin
  if IsPortable then Where := 'Portable mode: everything is kept next to the program, in'
  else Where := 'Settings, read flags, replies, taglines and saved messages are kept in';
  MessageDlg('About QwkReader', 'QwkReader ' + AppVersion + ' - an offline mail reader for BBS QWK packets.'#10 +
    'Written in Free Pascal with Lazarus.'#10#10 +
    'Copyright (C) 2026 tmccomb. Free software under the GNU General Public License,'#10 +
    'version 3 or later. It comes with ABSOLUTELY NO WARRANTY.'#10#10 + Where + #10 + AppRoot,
    mtInformation, [mbOK], 0);
end;

end.
