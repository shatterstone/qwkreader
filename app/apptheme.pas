{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ Light / dark theme for the whole app, or follow the system setting.

  LCL has no dark mode on Windows, so this does what Notepad++ and other Win32 apps do:
  - colors for panels, labels and edit boxes;
  - Windows' own dark control themes for list views, headers, scrollbars and buttons;
  - a dark title bar (DWM), dark popup menus (uxtheme), and a hand-painted menu bar.
  On Linux and macOS only the colors are applied; System follows the desktop theme. }
unit AppTheme;

{$mode delphi}{$H+}
{$PACKRECORDS C}

interface

uses
  Classes, SysUtils, Types, Controls, Forms, Graphics, StdCtrls, ExtCtrls, ComCtrls;

type
  TThemeMode = (tmSystem, tmLight, tmDark);

const
  { TLabel.Tag values: which labels keep a special color. }
  TagSubtle = 1;   // secondary text (field names, info lines)
  TagKeepColor = 2;// warning / error labels

var
  { Colors in use; read by custom-drawn controls. }
  ThemeWindow, ThemeSurface, ThemeListBack, ThemeText, ThemeSubtle, ThemeBorder: TColor;
  ThemeSelBack, ThemeSelText: TColor;  // selected list rows, whether or not the list has focus

function ThemeModeName(M: TThemeMode): string;
function ThemeModeFromName(const S: string): TThemeMode;
function SystemPrefersDark: Boolean;
{ Sets the app-wide mode. Returns True if dark is now in effect. }
function SetThemeMode(M: TThemeMode): Boolean;
function DarkActive: Boolean;
{ Colors one window and everything in it. Call once its handle exists (e.g. in OnShow). }
procedure ApplyTheme(Form: TCustomForm);
{ For the main window: paints the menu bar dark and reports system theme changes. }
procedure InstallMainWindowHooks(Form: TCustomForm; OnSystemThemeChanged: TNotifyEvent);

implementation

uses
  {$ifdef windows} Windows, Registry, {$endif} LCLType, LCLProc, Menus, AnsiView;

var
  GMode: TThemeMode = tmSystem;
  GDark: Boolean = False;

function ThemeModeName(M: TThemeMode): string;
const
  Names: array[TThemeMode] of string = ('system', 'light', 'dark');
begin
  Result := Names[M];
end;

function ThemeModeFromName(const S: string): TThemeMode;
begin
  if SameText(S, 'light') then Result := tmLight
  else if SameText(S, 'dark') then Result := tmDark
  else Result := tmSystem;
end;

function SystemPrefersDark: Boolean;
{$ifdef windows}
var
  R: TRegistry;
begin
  Result := False;
  R := TRegistry.Create(KEY_READ);
  try
    R.RootKey := HKEY_CURRENT_USER;
    if R.OpenKeyReadOnly('Software\Microsoft\Windows\CurrentVersion\Themes\Personalize') and
       R.ValueExists('AppsUseLightTheme') then
      Result := R.ReadInteger('AppsUseLightTheme') = 0;
  finally
    R.Free;
  end;
end;
{$else}
begin
  Result := False; // the widgetset follows the desktop theme by itself
end;
{$endif}

function DarkActive: Boolean;
begin
  Result := GDark;
end;

procedure SetColors(Dark: Boolean);
begin
  if Dark then
  begin
    ThemeWindow := RGBToColor(32, 32, 32);
    ThemeSurface := RGBToColor(43, 43, 43);
    ThemeListBack := RGBToColor(25, 25, 25);
    ThemeText := RGBToColor(228, 228, 228);
    ThemeSubtle := RGBToColor(150, 150, 150);
    ThemeBorder := RGBToColor(60, 60, 60);
    ThemeSelBack := RGBToColor(38, 79, 120);
    ThemeSelText := clWhite;
  end
  else
  begin
    ThemeWindow := clBtnFace;
    ThemeSurface := clBtnFace;
    ThemeListBack := clWindow;
    ThemeText := clWindowText;
    ThemeSubtle := clGrayText;
    ThemeBorder := clBtnShadow;
    ThemeSelBack := clHighlight;
    ThemeSelText := clHighlightText;
  end;
end;

{ ------------------------------------------------------------ Windows plumbing }
{$ifdef windows}
type
  TSetWindowTheme = function(h: HWND; SubApp, SubIdList: PWideChar): HRESULT; stdcall;
  TSetPreferredAppMode = function(Mode: Integer): Integer; stdcall;
  TAllowDarkModeForWindow = function(h: HWND; Allow: BOOL): BOOL; stdcall;
  TFlushMenuThemes = procedure; stdcall;
  TDwmSetWindowAttribute = function(h: HWND; Attr: DWORD; Value: Pointer; Size: DWORD): HRESULT; stdcall;

var
  UxTheme, DwmApi: HMODULE;
  pSetWindowTheme: TSetWindowTheme;
  pSetPreferredAppMode: TSetPreferredAppMode;
  pAllowDarkModeForWindow: TAllowDarkModeForWindow;
  pFlushMenuThemes: TFlushMenuThemes;
  pDwmSetWindowAttribute: TDwmSetWindowAttribute;
  ApisLoaded: Boolean = False;

procedure LoadApis;
begin
  if ApisLoaded then Exit;
  ApisLoaded := True;
  UxTheme := LoadLibrary('uxtheme.dll');
  if UxTheme <> 0 then
  begin
    pSetWindowTheme := TSetWindowTheme(GetProcAddress(UxTheme, 'SetWindowTheme'));
    // Undocumented, by ordinal (Windows 10 1903 and later, including 11).
    pAllowDarkModeForWindow := TAllowDarkModeForWindow(GetProcAddress(UxTheme, PAnsiChar(PtrUInt(133))));
    pSetPreferredAppMode := TSetPreferredAppMode(GetProcAddress(UxTheme, PAnsiChar(PtrUInt(135))));
    pFlushMenuThemes := TFlushMenuThemes(GetProcAddress(UxTheme, PAnsiChar(PtrUInt(136))));
  end;
  DwmApi := LoadLibrary('dwmapi.dll');
  if DwmApi <> 0 then
    pDwmSetWindowAttribute := TDwmSetWindowAttribute(GetProcAddress(DwmApi, 'DwmSetWindowAttribute'));
end;

procedure ThemeHwnd(H: HWND; Dark: Boolean; const DarkName, LightName: UnicodeString);
begin
  if H = 0 then Exit;
  if Assigned(pAllowDarkModeForWindow) then pAllowDarkModeForWindow(H, Dark);
  if Assigned(pSetWindowTheme) then
    if Dark then pSetWindowTheme(H, PWideChar(DarkName), nil)
    else if LightName <> '' then pSetWindowTheme(H, PWideChar(LightName), nil)
    else pSetWindowTheme(H, nil, nil);
end;

procedure DarkTitleBar(H: HWND; Dark: Boolean);
var
  V: BOOL;
begin
  if (H = 0) or not Assigned(pDwmSetWindowAttribute) then Exit;
  V := Dark;
  if pDwmSetWindowAttribute(H, 20, @V, SizeOf(V)) <> S_OK then  // DWMWA_USE_IMMERSIVE_DARK_MODE
    pDwmSetWindowAttribute(H, 19, @V, SizeOf(V));                // same, before Windows 10 20H1
  SetWindowPos(H, 0, 0, 0, 0, 0, SWP_FRAMECHANGED or SWP_NOMOVE or SWP_NOSIZE or SWP_NOZORDER or SWP_NOACTIVATE);
end;


{ --- menu bar background --- }
type
  TMenuInfoRec = record
    cbSize, fMask, dwStyle, cyMax: DWORD;
    hbrBack: HBRUSH;
    dwContextHelpID: DWORD;
    dwMenuData: ULONG_PTR;
  end;

function SetMenuInfo(m: HMENU; const mi: TMenuInfoRec): BOOL; stdcall; external 'user32.dll';

var
  GMenuBrush: HBRUSH = 0;

procedure ThemeMenuBackground(H: HWND; Dark: Boolean);
var
  Mi: TMenuInfoRec;
begin
  if GetMenu(H) = 0 then Exit;
  if GMenuBrush <> 0 then begin DeleteObject(GMenuBrush); GMenuBrush := 0; end;
  if Dark then GMenuBrush := CreateSolidBrush(ColorToRGB(ThemeSurface));
  FillChar(Mi, SizeOf(Mi), 0);
  Mi.cbSize := SizeOf(Mi);
  Mi.fMask := $00000002 or $80000000; // MIM_BACKGROUND, MIM_APPLYTOSUBMENUS (dropdowns too)
  Mi.hbrBack := GMenuBrush;
  SetMenuInfo(GetMenu(H), Mi);
end;

{ LCL owner-draws every menu item; with an OnDrawItem handler it lets us draw them.
  Only the top-level (menu bar) items get one, and only while dark. }
type
  TMenuPainter = class
    procedure DrawBarItem(Sender: TObject; ACanvas: TCanvas; ARect: TRect; AState: TOwnerDrawState);
    procedure DrawSeparator(Sender: TObject; ACanvas: TCanvas; ARect: TRect; AState: TOwnerDrawState);
    procedure DrawPopupItem(Sender: TObject; ACanvas: TCanvas; ARect: TRect; AState: TOwnerDrawState);
  end;

var
  GPainter: TMenuPainter = nil;

procedure TMenuPainter.DrawBarItem(Sender: TObject; ACanvas: TCanvas; ARect: TRect; AState: TOwnerDrawState);
var
  Back, Fore: TColor;
  TS: TTextStyle;
  S: string;
begin
  Back := ThemeSurface;
  Fore := ThemeText;
  if (odSelected in AState) or (odHotLight in AState) then Back := RGBToColor(65, 65, 65);
  if (odDisabled in AState) or (odGrayed in AState) or (odInactive in AState) then Fore := ThemeSubtle;
  ACanvas.Brush.Style := bsSolid;
  ACanvas.Brush.Color := Back;
  ACanvas.FillRect(ARect);
  ACanvas.Font.Assign(Screen.MenuFont);
  ACanvas.Font.Color := Fore;
  ACanvas.Brush.Style := bsClear;
  S := TMenuItem(Sender).Caption;
  if odNoAccel in AState then S := StripHotkey(S);
  TS := ACanvas.TextStyle;
  TS.Alignment := taCenter;
  TS.Layout := tlCenter;
  TS.SingleLine := True;
  TS.ShowPrefix := True;
  TS.Opaque := False;
  ACanvas.TextRect(ARect, ARect.Left, ARect.Top, S, TS);
end;

{ Dropdown separators: the dark menu theme draws them as a solid light bar. }
procedure TMenuPainter.DrawSeparator(Sender: TObject; ACanvas: TCanvas; ARect: TRect; AState: TOwnerDrawState);
var
  Y: Integer;
begin
  ACanvas.Brush.Style := bsSolid;
  ACanvas.Brush.Color := ThemeSurface;
  ACanvas.FillRect(ARect);
  Y := (ARect.Top + ARect.Bottom) div 2;
  ACanvas.Pen.Color := ThemeBorder;
  ACanvas.Line(ARect.Left + 4, Y, ARect.Right - 4, Y);
end;

{ Dropdown items. Windows' own dark menus depend on theme handles LCL opens early,
  so they are unreliable; drawing them here always works. }
procedure TMenuPainter.DrawPopupItem(Sender: TObject; ACanvas: TCanvas; ARect: TRect; AState: TOwnerDrawState);
var
  Item: TMenuItem;
  Back, Fore: TColor;
  TS: TTextStyle;
  R: TRect;
  S: string;
  Gutter: Integer;
begin
  Item := TMenuItem(Sender);
  Back := ThemeSurface;
  Fore := ThemeText;
  if odSelected in AState then Back := RGBToColor(65, 65, 65);
  if (odDisabled in AState) or (odGrayed in AState) or not Item.Enabled then Fore := ThemeSubtle;

  ACanvas.Brush.Style := bsSolid;
  ACanvas.Brush.Color := Back;
  ACanvas.FillRect(ARect);
  ACanvas.Font.Assign(Screen.MenuFont);
  ACanvas.Font.Color := Fore;
  ACanvas.Brush.Style := bsClear;

  TS := ACanvas.TextStyle;
  TS.Layout := tlCenter;
  TS.SingleLine := True;
  TS.Opaque := False;
  Gutter := ARect.Bottom - ARect.Top;
  if Gutter < 22 then Gutter := 22;

  if Item.Checked then
  begin
    if Item.RadioItem then S := #$E2#$97#$8F else S := #$E2#$9C#$93; // black circle / check mark
    TS.Alignment := taCenter;
    TS.ShowPrefix := False;
    R := Types.Rect(ARect.Left, ARect.Top, ARect.Left + Gutter, ARect.Bottom);
    ACanvas.TextRect(R, R.Left, R.Top, S, TS);
  end;

  S := Item.Caption;
  if odNoAccel in AState then S := StripHotkey(S);
  TS.Alignment := taLeftJustify;
  TS.ShowPrefix := True;
  R := ARect;
  R.Left := ARect.Left + Gutter + 4;
  R.Right := ARect.Right - 20;
  ACanvas.TextRect(R, R.Left, R.Top, S, TS);

  if Item.ShortCut <> 0 then
  begin
    TS.Alignment := taRightJustify;
    TS.ShowPrefix := False;
    R := ARect;
    R.Right := ARect.Right - 22;
    ACanvas.TextRect(R, R.Left, R.Top, ShortCutToText(Item.ShortCut), TS);
  end;
end;

procedure ThemeMenuItems(Item: TMenuItem; TopLevel: Boolean);
var
  I: Integer;
begin
  for I := 0 to Item.Count - 1 do
  begin
    if TopLevel then
    begin
      if GDark then Item[I].OnDrawItem := GPainter.DrawBarItem else Item[I].OnDrawItem := nil;
    end
    else if not GDark then
      Item[I].OnDrawItem := nil
    else if Item[I].IsLine then
      Item[I].OnDrawItem := GPainter.DrawSeparator
    else
      Item[I].OnDrawItem := GPainter.DrawPopupItem;
    ThemeMenuItems(Item[I], False);
  end;
end;

{ --- dark menu bar: the undocumented "UAH" messages Windows sends to draw it --- }
const
  WM_UAHDRAWMENU = $0091;
  WM_UAHDRAWMENUITEM = $0092;
  OBJID_MENU = LONG($FFFFFFFD);
  ODS_HOTLIGHT_ = $0040;
  ODS_INACTIVE_ = $0080;
  ODS_NOACCEL_ = $0100;

type
  TUAHMenu = record
    hmenu: HMENU;
    hdc: HDC;
    dwFlags: DWORD;
  end;
  PUAHMenu = ^TUAHMenu;
  TUAHMenuItem = record
    iPosition: Integer;
    umim: array[0..7] of DWORD;   // UAHMENUITEMMETRICS (union)
    umpm: array[0..4] of DWORD;   // UAHMENUPOPUPMETRICS
  end;
  TUAHDrawMenuItem = record
    dis: TDrawItemStruct;
    um: TUAHMenu;
    umi: TUAHMenuItem;
  end;
  PUAHDrawMenuItem = ^TUAHDrawMenuItem;
  TMenuBarInfoRec = record
    cbSize: DWORD;
    rcBar: TRect;
    hMenu: HMENU;
    hwndMenu: HWND;
    Flags: DWORD;
  end;

function GetMenuBarInfo(h: HWND; idObject, idItem: LONG; var mbi: TMenuBarInfoRec): BOOL; stdcall; external 'user32.dll';

var
  GMainHwnd: HWND = 0;
  GOldProc: WNDPROC = nil;
  GOnSystemChange: TNotifyEvent = nil;

function Rgb(C: TColor): COLORREF;
begin
  Result := ColorToRGB(C);
end;

procedure PaintMenuBar(H: HWND; DC: HDC);
var
  Mbi: TMenuBarInfoRec;
  Rw, R: TRect;
  Br: HBRUSH;
begin
  FillChar(Mbi, SizeOf(Mbi), 0);
  Mbi.cbSize := SizeOf(Mbi);
  if not GetMenuBarInfo(H, OBJID_MENU, 0, Mbi) then Exit;
  GetWindowRect(H, Rw);
  R := Mbi.rcBar;
  OffsetRect(R, -Rw.Left, -Rw.Top);
  Br := CreateSolidBrush(Rgb(ThemeSurface));
  FillRect(DC, R, Br);
  DeleteObject(Br);
end;

procedure PaintMenuItem(P: PUAHDrawMenuItem);
var
  Info: TMenuItemInfoW;
  Buf: array[0..255] of WideChar;
  Br: HBRUSH;
  Back, Fore: TColor;
  Flags: UINT;
begin
  FillChar(Info, SizeOf(Info), 0);
  Info.cbSize := SizeOf(Info);
  Info.fMask := MIIM_STRING;
  Info.dwTypeData := @Buf[0];
  Info.cch := Length(Buf) - 1;
  GetMenuItemInfoW(P^.um.hmenu, P^.umi.iPosition, True, @Info);

  Back := ThemeSurface;
  Fore := ThemeText;
  if (P^.dis.itemState and (ODS_HOTLIGHT_ or ODS_SELECTED)) <> 0 then Back := RGBToColor(65, 65, 65);
  if (P^.dis.itemState and (ODS_INACTIVE_ or ODS_GRAYED or ODS_DISABLED)) <> 0 then Fore := ThemeSubtle;

  Br := CreateSolidBrush(Rgb(Back));
  FillRect(P^.dis._hDC, P^.dis.rcItem, Br);
  DeleteObject(Br);
  SetBkMode(P^.dis._hDC, TRANSPARENT);
  SetTextColor(P^.dis._hDC, Rgb(Fore));
  Flags := DT_CENTER or DT_SINGLELINE or DT_VCENTER;
  if (P^.dis.itemState and ODS_NOACCEL_) <> 0 then Flags := Flags or DT_HIDEPREFIX;
  DrawTextW(P^.dis._hDC, @Buf[0], -1, P^.dis.rcItem, Flags);
end;

{ Windows draws a 1-pixel light line between the menu bar and the client area. }
procedure PaintMenuLine(H: HWND);
var
  Rc, Rw: TRect;
  DC: HDC;
  Br: HBRUSH;
begin
  GetClientRect(H, Rc);
  MapWindowPoints(H, 0, Rc, 2);
  GetWindowRect(H, Rw);
  OffsetRect(Rc, -Rw.Left, -Rw.Top);
  Rc.Bottom := Rc.Top;
  Rc.Top := Rc.Top - 1;
  DC := GetWindowDC(H);
  Br := CreateSolidBrush(Rgb(ThemeSurface));
  FillRect(DC, Rc, Br);
  DeleteObject(Br);
  ReleaseDC(H, DC);
end;

type
  TThemeNotifier = class
    procedure Fire(Data: PtrInt);
  end;

procedure TThemeNotifier.Fire(Data: PtrInt);
begin
  if Assigned(GOnSystemChange) then GOnSystemChange(nil);
end;

var
  GNotifier: TThemeNotifier = nil;

function MainWndProc(H: HWND; Msg: UINT; WP: WPARAM; LP: LPARAM): LRESULT; stdcall;
begin
  if GDark then
    case Msg of
      WM_UAHDRAWMENU:
        begin
          PaintMenuBar(H, PUAHMenu(LP)^.hdc);
          Exit(1);
        end;
      WM_UAHDRAWMENUITEM:
        begin
          PaintMenuItem(PUAHDrawMenuItem(LP));
          Exit(1);
        end;
      WM_NCPAINT, WM_NCACTIVATE:
        begin
          Result := CallWindowProcW(GOldProc, H, Msg, WP, LP);
          PaintMenuLine(H);
          Exit;
        end;
    end;
  if (Msg = WM_SETTINGCHANGE) and (LP <> 0) and (UnicodeString(PWideChar(LP)) = 'ImmersiveColorSet') then
  begin
    if GNotifier = nil then GNotifier := TThemeNotifier.Create;
    Application.QueueAsyncCall(GNotifier.Fire, 0);
  end;
  Result := CallWindowProcW(GOldProc, H, Msg, WP, LP);
end;
{$endif}

function SetThemeMode(M: TThemeMode): Boolean;
begin
  GMode := M;
  GDark := (M = tmDark) or ((M = tmSystem) and SystemPrefersDark);
  {$ifndef windows}
  if M = tmSystem then GDark := False; // leave the widgetset's own theme alone
  {$endif}
  SetColors(GDark);
  {$ifdef windows}
  LoadApis;
  if Assigned(pSetPreferredAppMode) then
    pSetPreferredAppMode(1); // AllowDark: lets single controls go dark; menus are drawn by TMenuPainter
  if Assigned(pFlushMenuThemes) then pFlushMenuThemes();
  {$endif}
  Result := GDark;
end;

procedure InstallMainWindowHooks(Form: TCustomForm; OnSystemThemeChanged: TNotifyEvent);
begin
  {$ifdef windows}
  GOnSystemChange := OnSystemThemeChanged;
  if (GMainHwnd = 0) and Form.HandleAllocated then
  begin
    GMainHwnd := Form.Handle;
    GOldProc := WNDPROC(SetWindowLongPtrW(GMainHwnd, GWLP_WNDPROC, LONG_PTR(@MainWndProc)));
  end;
  {$endif}
end;

procedure ApplyToControl(C: TControl);
var
  I: Integer;
  W: TWinControl;
  Dark: Boolean;
begin
  Dark := GDark;

  if C is TLabel then
  begin
    if C.Tag = TagKeepColor then Exit;
    if C.Tag = TagSubtle then TLabel(C).Font.Color := ThemeSubtle
    else if Dark then TLabel(C).Font.Color := ThemeText
    else TLabel(C).Font.Color := clDefault;
    Exit;
  end;

  if C is TSplitter then
  begin
    if Dark then TSplitter(C).Color := ThemeBorder else TSplitter(C).Color := clDefault;
    Exit;
  end;

  if not (C is TWinControl) then Exit;
  W := TWinControl(C);

  if C is TAnsiView then
    // the message pane is always black; just theme its scrollbars
  else if (C is TCustomListView) or (C is TCustomListBox) then
  begin
    if Dark then begin W.Color := ThemeListBack; W.Font.Color := ThemeText; end
    else begin W.Color := clWindow; W.Font.Color := clWindowText; end;
  end
  else if (C is TCustomEdit) or (C is TCustomComboBox) then
  begin
    if Dark then begin W.Color := ThemeListBack; W.Font.Color := ThemeText; end
    else begin W.Color := clWindow; W.Font.Color := clDefault; end;
  end
  else if (C is TCustomPanel) or (C is TCustomForm) then
  begin
    if Dark then begin W.Color := ThemeWindow; W.Font.Color := ThemeText; end
    else begin W.Color := clDefault; W.Font.Color := clDefault; end;
  end;

  {$ifdef windows}
  if W.HandleAllocated then
  begin
    if C is TCustomListView then
    begin
      ThemeHwnd(W.Handle, Dark, 'DarkMode_Explorer', 'Explorer');
      // Transparent text background, so the selection highlight shows through behind the text.
      SendMessage(W.Handle, $1026 {LVM_SETTEXTBKCOLOR}, 0, LPARAM($FFFFFFFF {CLR_NONE}));
      SendMessage(W.Handle, $1024 {LVM_SETTEXTCOLOR}, 0, LPARAM(ColorToRGB(W.Font.Color)));

    end
    else if C is TCustomComboBox then ThemeHwnd(W.Handle, Dark, 'DarkMode_CFD', '')
    else if (C is TCustomButton) or (C is TScrollBar) or (C is TCustomListBox) or (C is TCustomMemo) or
            (C is TCustomCheckBox) then
      ThemeHwnd(W.Handle, Dark, 'DarkMode_Explorer', '');
    InvalidateRect(W.Handle, nil, True);
  end;
  {$endif}

  for I := 0 to W.ControlCount - 1 do ApplyToControl(W.Controls[I]);
  W.Invalidate;
end;

procedure ApplyTheme(Form: TCustomForm);
begin
  ApplyToControl(Form);
  {$ifdef windows}
  if Form.HandleAllocated then
  begin
    DarkTitleBar(Form.Handle, GDark);
    if Form.Menu <> nil then
    begin
      if GPainter = nil then GPainter := TMenuPainter.Create;
      ThemeMenuItems(Form.Menu.Items, True);
      ThemeMenuBackground(Form.Handle, GDark);
      DrawMenuBar(Form.Handle);
    end;
  end;
  {$endif}
  Form.Invalidate;
end;

initialization
  SetColors(False);
end.
