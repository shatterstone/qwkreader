{ QwkReader main window: conferences | message list / header / message view.
  Built in code (no .lfm) so the whole UI is readable in one place. }
unit MainForm;

{$mode delphi}{$H+}

interface

uses
  Classes, SysUtils, Generics.Collections, Forms, Controls, Graphics, StdCtrls, ExtCtrls, ComCtrls, Menus,
  Dialogs, LCLType, Clipbrd,
  QwkControl, QwkMessages, QwkPacket, QwkReplies, QwkStorage, QwkTaglines, AppConfig, AnsiView, ReplyForm;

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
    FPacket: TQwkPacket;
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

    ConfList, MsgList: TListView;
    View: TAnsiView;
    Status: TStatusBar;
    LbFrom, LbTo, LbSubject, LbDate, LbInfo: TLabel;
    MiThreaded, MiColors, MiKludges, MiEmpty, MiAutoCollect, MiAutoAppend: TMenuItem;

    procedure BuildUi;
    procedure BuildMenu;
    function AddItem(Parent: TMenuItem; const Caption: string; Handler: TNotifyEvent;
      Key: Word = 0; Shift: TShiftState = []): TMenuItem;

    procedure LoadPacket(const Path: string);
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
    procedure CollectTaglinesFrom(P: TQwkPacket);
    procedure OpenPending(Data: PtrInt);

    // events
    procedure FillConf(Item: TListItem; E: TConfEntry);
    procedure FillMsg(Item: TListItem; R: TRow);
    procedure ConfSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
    procedure MsgSelect(Sender: TObject; Item: TListItem; Selected: Boolean);
    procedure ListCustomDraw(Sender: TCustomListView; Item: TListItem; State: TCustomDrawState; var DefaultDraw: Boolean);
    procedure ListCustomDrawSub(Sender: TCustomListView; Item: TListItem; SubItem: Integer; State: TCustomDrawState; var DefaultDraw: Boolean);
    procedure MsgDblClick(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormShow(Sender: TObject);

    // commands
    procedure CmdOpen(Sender: TObject);
    procedure CmdOpenFolder(Sender: TObject);
    procedure CmdExport(Sender: TObject);
    procedure CmdExit(Sender: TObject);
    procedure CmdCopy(Sender: TObject);
    procedure CmdReply(Sender: TObject);
    procedure CmdNew(Sender: TObject);
    procedure CmdNextUnread(Sender: TObject);
    procedure CmdMarkUnread(Sender: TObject);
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

uses LCLIntf, QwkCp437, QwkText, QwkColors, QwkThreads;

const
  AppTitle = 'QwkReader';

{ ---------------------------------------------------------------- setup }

constructor TMainForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  FSettings := TAppSettings.Create;
  FSettings.Load;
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
  if ParamCount > 0 then FPendingOpen := ParamStr(1);
  SetStatus('Open a QWK packet with File > Open Packet (Ctrl+O).');
end;

destructor TMainForm.Destroy;
begin
  FRows.Free;
  FConfs.Free;
  FByConf.Free;
  FState.Free;
  FReplies.Free;
  FTaglines.Free;
  FPacket.Free;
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
  Top: TMenuItem;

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
    Result := TLabel.Create(Self);
    Result.Parent := Header;
    Result.Left := 80;
    Result.Top := Y;
    if Bold then Result.Font.Style := [fsBold];
  end;

begin
  Status := TStatusBar.Create(Self);
  Status.Parent := Self;
  Status.SimplePanel := True;

  ConfList := TListView.Create(Self);
  ConfList.Parent := Self;
  ConfList.Align := alLeft;
  ConfList.Width := 290;
  ConfList.ViewStyle := vsReport;
  ConfList.ReadOnly := True;
  ConfList.RowSelect := True;
  ConfList.HideSelection := False;
  AddCol(ConfList, 'Conference', 180);
  AddCol(ConfList, 'Unread / Total', 95);
  ConfList.OnSelectItem := ConfSelect;
  ConfList.OnCustomDrawItem := ListCustomDraw;
  ConfList.OnCustomDrawSubItem := ListCustomDrawSub;

  Split := TSplitter.Create(Self);
  Split.Parent := Self;
  Split.Align := alLeft;
  Split.Left := ConfList.Width + 1;

  Right := TPanel.Create(Self);
  Right.Parent := Self;
  Right.Align := alClient;
  Right.BevelOuter := bvNone;

  MsgList := TListView.Create(Self);
  MsgList.Parent := Right;
  MsgList.Align := alTop;
  MsgList.Height := 320;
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
  MsgList.OnDblClick := MsgDblClick;
  MsgList.OnCustomDrawItem := ListCustomDraw;
  MsgList.OnCustomDrawSubItem := ListCustomDrawSub;

  Split := TSplitter.Create(Self);
  Split.Parent := Right;
  Split.Align := alTop;
  Split.Top := MsgList.Height + 1;

  Header := TPanel.Create(Self);
  Header.Parent := Right;
  Header.Align := alTop;
  Header.Top := MsgList.Height + 10;
  Header.Height := 92;
  Header.BevelOuter := bvNone;
  LbFrom := HeaderLabel('From', 8, True);
  LbTo := HeaderLabel('To', 26, False);
  LbSubject := HeaderLabel('Subject', 44, True);
  LbInfo := HeaderLabel('', 66, False);
  LbInfo.Font.Color := clGrayText;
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
  if FPendingOpen <> '' then Application.QueueAsyncCall(OpenPending, 0);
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

procedure TMainForm.SetStatus(const S: string);
begin
  Status.SimpleText := S;
end;

{ ---------------------------------------------------------------- packet loading }

procedure TMainForm.LoadPacket(const Path: string);
var
  P: TQwkPacket;
  M: TQwkMessage;
  L: TList<TQwkMessage>;
  I, Unread, Normal: Integer;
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

    if FState <> nil then FState.Save;
    FreeAndNil(FState);
    FreeAndNil(FReplies);
    FRows.Clear;
    FCurRow := -1;
    MsgList.Items.Clear;
    FPacket.Free;
    FPacket := P;

    FState := TReadState.Open(StateDir, P.BbsId);
    FReplies := TReplyStore.Open(ReplyDir, P.BbsId);
    FByConf.Clear;
    for M in P.Messages do
    begin
      if not FByConf.TryGetValue(M.Conference, L) then
      begin
        L := TList<TQwkMessage>.Create;
        FByConf.Add(M.Conference, L);
      end;
      L.Add(M);
    end;

    if DirectoryExists(Path) then FSettings.LastDirectory := ExtractFileDir(ExcludeTrailingPathDelimiter(Path))
    else FSettings.LastDirectory := ExtractFileDir(Path);
    FSettings.Save;

    Caption := Format('%s - %s [%s]', [AppTitle, P.Control.BbsName, P.BbsId]);
    FCurConf := nil;
    RebuildConferences;

    Unread := 0; Normal := 0;
    for I := 0 to FConfs.Count - 1 do
      if FConfs[I].Kind = ckNormal then begin Inc(Unread, FConfs[I].Unread); Inc(Normal); end;
    SetStatus(Format('%d messages (%d unread) in %d conferences  |  user %s  |  %s',
      [P.Messages.Count, Unread, Normal, P.UserName, P.DoorName]));

    for I := 0 to FConfs.Count - 1 do
      if (FConfs[I].Kind = ckNormal) and (FConfs[I].Unread > 0) then begin SelectConf(I); Break; end;
    if FCurConf = nil then
      for I := 0 to FConfs.Count - 1 do
        if FConfs[I].Kind = ckNormal then begin SelectConf(I); Break; end;
  finally
    Screen.Cursor := crDefault;
  end;

  if P.Warnings.Count > 0 then
    MessageDlg('Packet opened with warnings', P.Warnings.Text, mtWarning, [mbOK], 0);
  if FSettings.AutoCollect then CollectTaglinesFrom(P);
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
  if FPacket = nil then begin ConfList.Items.Clear; Exit; end;

  E := TConfEntry.Create;
  E.Kind := ckReplies; E.Number := -1; E.Name := 'Reply Queue'; E.Total := FReplies.Items.Count;
  FConfs.Add(E);
  if FPacket.TextFileNames.Count > 0 then
  begin
    E := TConfEntry.Create;
    E.Kind := ckFiles; E.Number := -2; E.Name := 'Packet Files'; E.Total := FPacket.TextFileNames.Count;
    FConfs.Add(E);
  end;

  for C in FPacket.Conferences do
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
  Result := (FPacket <> nil) and
            (SameText(M.ToName, FPacket.Control.UserName) or SameText(M.ToName, FPacket.UserName));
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
  if (FCurConf <> nil) and (FPacket <> nil) then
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
  if ConfList.Items.Count > Index then ConfList.Items[Index].MakeVisible(False);
end;

procedure TMainForm.SelectRow(Index: Integer);
begin
  if (Index < 0) or (Index >= FRows.Count) then Exit;
  if MsgList.ItemIndex <> Index then MsgList.ItemIndex := Index; // fires MsgSelect
  if FCurRow <> Index then ShowRow(Index, True);
  MsgList.Items[Index].MakeVisible(False);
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
begin
  FCurRow := Index;
  R := CurrentRow;
  if (R = nil) or (FPacket = nil) then begin ClearView; Exit; end;
  FCurRow := Index;

  case R.Kind of
    rkMessage:
      begin
        M := R.Msg;
        B := FPacket.Body(M);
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
        View.SetLines(Lines);

        LbFrom.Caption := M.FromName;
        LbTo.Caption := M.ToName;
        LbSubject.Caption := M.Subject;
        if M.Date <> 0 then LbDate.Caption := FormatDateTime('ddd, d mmm yyyy  hh:nn', M.Date)
        else LbDate.Caption := M.RawDate + ' ' + M.RawTime;
        Info := Format('#%d in %s', [M.Number, FPacket.ConferenceName(M.Conference)]);
        if M.ReplyTo > 0 then Info := Info + Format('  |  reply to #%d', [M.ReplyTo]);
        if M.IsPrivate then Info := Info + '  |  private';
        LbInfo.Caption := Info;

        if MarkRead and R.Unread then
        begin
          R.Unread := False;
          FState.SetRead(M, True);
          if (FCurConf <> nil) and (FCurConf.Kind = ckNormal) then Dec(FCurConf.Unread);
          RefreshRow(Index);
        end;
      end;
    rkReply:
      begin
        View.SetLines(RenderCells(Utf8ToCp437(R.Reply.Body), False));
        LbFrom.Caption := R.Reply.FromName;
        LbTo.Caption := R.Reply.ToName;
        LbSubject.Caption := R.Reply.Subject;
        LbDate.Caption := FormatDateTime('ddd, d mmm yyyy  hh:nn', R.Reply.Created);
        Info := 'Queued for ' + FPacket.ConferenceName(R.Reply.Conference);
        if R.Reply.ReplyTo > 0 then Info := Info + Format('  |  reply to #%d', [R.Reply.ReplyTo]);
        if R.Reply.IsPrivate then Info := Info + '  |  private';
        LbInfo.Caption := Info + '  |  not sent until you export a .REP';
      end;
    rkFile:
      begin
        View.SetLines(RenderCells(DecodeBody(FPacket.TextFile(R.FileName), False), FSettings.UseColors));
        LbFrom.Caption := ''; LbTo.Caption := ''; LbDate.Caption := '';
        LbSubject.Caption := R.FileName;
        LbInfo.Caption := 'File included in the packet';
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
        Item.SubItems.Add(FPacket.ConferenceName(R.Reply.Conference));
        Item.SubItems.Add(R.Reply.ToName);
        Item.SubItems.Add(R.Reply.Subject);
        Item.SubItems.Add(FormatDateTime('yyyy-mm-dd hh:nn', R.Reply.Created));
      end;
    rkFile:
      begin
        Item.Caption := '';
        Item.SubItems.Add('');
        Item.SubItems.Add('');
        Item.SubItems.Add('');
        Item.SubItems.Add(R.FileName);
        Item.SubItems.Add('');
      end;
  end;
end;

function RowIsBold(Form: TMainForm; Sender: TCustomListView; Index: Integer): Boolean;
begin
  Result := False;
  if Sender = Form.ConfList then
    Result := (Index >= 0) and (Index < Form.FConfs.Count) and (Form.FConfs[Index].Unread > 0)
  else if Sender = Form.MsgList then
    Result := (Index >= 0) and (Index < Form.FRows.Count) and Form.FRows[Index].Unread;
end;

procedure TMainForm.ListCustomDraw(Sender: TCustomListView; Item: TListItem; State: TCustomDrawState;
  var DefaultDraw: Boolean);
begin
  if RowIsBold(Self, Sender, Item.Index) then Sender.Canvas.Font.Style := [fsBold]
  else Sender.Canvas.Font.Style := [];
  if (Sender = ConfList) and (Item.Index < FConfs.Count) and (FConfs[Item.Index].Kind <> ckNormal) then
    Sender.Canvas.Font.Style := Sender.Canvas.Font.Style + [fsItalic];
  DefaultDraw := True;
end;

procedure TMainForm.ListCustomDrawSub(Sender: TCustomListView; Item: TListItem; SubItem: Integer;
  State: TCustomDrawState; var DefaultDraw: Boolean);
begin
  ListCustomDraw(Sender, Item, State, DefaultDraw);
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
  if FPacket = nil then Exit;
  if FReplies.Items.Count = 0 then
  begin
    MessageDlg('Export replies', 'There are no queued replies for this BBS.', mtInformation, [mbOK], 0);
    Exit;
  end;
  D := TSaveDialog.Create(Self);
  try
    D.Title := 'Save reply packet';
    D.FileName := FPacket.BbsId + '.REP';
    D.DefaultExt := 'REP';
    D.Filter := 'QWK reply packet|*.rep;*.REP';
    D.Options := D.Options + [ofOverwritePrompt];
    if FSettings.ReplyDirectory <> '' then D.InitialDir := FSettings.ReplyDirectory
    else D.InitialDir := FSettings.LastDirectory;
    if not D.Execute then Exit;
    try
      WriteRepFile(D.FileName, FPacket.BbsId, FReplies.Items, FPacket.SupportsQwke);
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
  if FPacket = nil then Exit;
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
  FState.SetRead(R.Msg, False);
  if (FCurConf <> nil) and (FCurConf.Kind = ckNormal) then Inc(FCurConf.Unread);
  RefreshRow(FCurRow);
end;

procedure TMainForm.CmdToggleMark(Sender: TObject);
var
  R: TRow;
begin
  R := CurrentRow;
  if (R = nil) or (R.Kind <> rkMessage) then Exit;
  R.Marked := not R.Marked;
  FState.SetMarked(R.Msg, R.Marked);
  RefreshRow(FCurRow);
end;

function TMainForm.ConfArray: TQwkConferenceArray;
var
  I: Integer;
begin
  SetLength(Result, FPacket.Conferences.Count);
  for I := 0 to FPacket.Conferences.Count - 1 do Result[I] := FPacket.Conferences[I];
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
    FPacket.SupportsQwke, TagFunc);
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
    R.FromName := FPacket.UserName;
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
  if (FPacket = nil) or (R = nil) or (R.Kind <> rkMessage) then Exit;
  M := R.Msg;
  EditReply(Format('Reply to #%d', [M.Number]), M.Conference, M.FromName, ReSubject(M.Subject), M.IsPrivate,
    M.Number, QuoteMessage(M.FromName, M.ToName, StripCodes(FPacket.Body(M).Text)) + #10, nil);
end;

procedure TMainForm.CmdNew(Sender: TObject);
var
  Conf: Integer;
begin
  if FPacket = nil then Exit;
  if (FCurConf <> nil) and (FCurConf.Kind = ckNormal) then Conf := FCurConf.Number
  else if FPacket.Conferences.Count > 0 then Conf := FPacket.Conferences[0].Number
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
  if (FPacket = nil) or (R = nil) or (R.Kind <> rkMessage) then Exit;
  Found := FindTagline(StripCodes(FPacket.Body(R.Msg).Text));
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

procedure TMainForm.CollectTaglinesFrom(P: TQwkPacket);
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
    for M in P.Messages do
    begin
      T := FindTagline(StripCodes(P.Body(M).Text));
      if T <> '' then Found.Add(T);
    end;
    Added := Taglines.AddMany(Found);
    SetStatus(Format('Found %d taglines in %s; %d new. %d in %s',
      [Found.Count, P.BbsId, Added, Taglines.Count, Taglines.Path]));
  finally
    Found.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TMainForm.CmdCollectTaglines(Sender: TObject);
begin
  if FPacket <> nil then CollectTaglinesFrom(FPacket);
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

  if FPacket = nil then Exit;
  R := CurrentRow;
  if (R <> nil) and (R.Kind = rkMessage) then Keep := R.Msg else Keep := nil;
  if Sender = MiThreaded then LoadRows(Keep)
  else if Sender = MiEmpty then begin RebuildConferences; LoadRows(Keep); end
  else if (Sender = MiColors) or (Sender = MiKludges) then
    if FCurRow >= 0 then ShowRow(FCurRow, False);
end;

procedure TMainForm.CmdAbout(Sender: TObject);
begin
  MessageDlg('About QwkReader', 'QwkReader 0.2 - an offline mail reader for BBS QWK packets.'#10 +
    'Written in Free Pascal with Lazarus.'#10#10'Settings, read flags, queued replies and taglines:'#10 + AppRoot,
    mtInformation, [mbOK], 0);
end;

end.
