{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ THeaderBar: column headings for a TListView, drawn by QwkReader itself so they follow
  the light/dark theme on every platform. The list view's own header is hidden.
  Drag the divider at the right edge of a heading to resize that column. }
unit HeaderBar;

{$mode delphi}{$H+}

interface

uses Classes, SysUtils, Controls, Graphics, ComCtrls, Forms;

type
  THeaderBar = class(TCustomControl)
  private
    FList: TListView;
    FDragCol: Integer;       // column being resized, -1 if none
    FDragStartX, FDragStartW: Integer;
    FOnResized: TNotifyEvent;
    FScrollX: Integer;       // the list's horizontal scroll position, so headings stay aligned
    function DividerAt(X: Integer): Integer;
    function ListScrollX: Integer;
    procedure AppIdle(Sender: TObject; var Done: Boolean);
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent; AList: TListView); reintroduce;
    destructor Destroy; override;
    { Column widths as "w1,w2,..." and back, for saving in settings. }
    function WidthsText: string;
    procedure SetWidthsText(const S: string);
    { Fires when a drag-resize finishes. }
    property OnResized: TNotifyEvent read FOnResized write FOnResized;
  end;

implementation

uses LCLIntf, LCLType, AppTheme;

const
  GrabZone = 4;     // pixels either side of a divider that start a resize
  MinWidth = 24;

constructor THeaderBar.Create(AOwner: TComponent; AList: TListView);
begin
  inherited Create(AOwner);
  FList := AList;
  FDragCol := -1;
  Height := 24;
  Align := alTop;
  ControlStyle := ControlStyle + [csOpaque];
  FList.ShowColumnHeaders := False;
  Application.AddOnIdleHandler(AppIdle);
end;

destructor THeaderBar.Destroy;
begin
  Application.RemoveOnIdleHandler(AppIdle);
  inherited;
end;

function THeaderBar.ListScrollX: Integer;
begin
  if FList.HandleAllocated then Result := GetScrollPos(FList.Handle, SB_HORZ) else Result := 0;
end;

{ The list has no scroll event, so check after each burst of messages. }
procedure THeaderBar.AppIdle(Sender: TObject; var Done: Boolean);
begin
  if ListScrollX <> FScrollX then
  begin
    FScrollX := ListScrollX;
    Invalidate;
  end;
end;

function THeaderBar.DividerAt(X: Integer): Integer;
var
  I, Edge: Integer;
begin
  Result := -1;
  Edge := -FScrollX;
  for I := 0 to FList.Columns.Count - 1 do
  begin
    Inc(Edge, FList.Columns[I].Width);
    if Abs(X - Edge) <= GrabZone then Exit(I);
  end;
end;

procedure THeaderBar.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if Button <> mbLeft then Exit;
  FDragCol := DividerAt(X);
  if FDragCol >= 0 then
  begin
    FDragStartX := X;
    FDragStartW := FList.Columns[FDragCol].Width;
    MouseCapture := True;
  end;
end;

procedure THeaderBar.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  W: Integer;
begin
  inherited;
  if FDragCol >= 0 then
  begin
    W := FDragStartW + (X - FDragStartX);
    if W < MinWidth then W := MinWidth;
    if FList.Columns[FDragCol].Width <> W then
    begin
      FList.Columns[FDragCol].Width := W;
      Invalidate;
    end;
  end
  else if DividerAt(X) >= 0 then
    Cursor := crHSplit
  else
    Cursor := crDefault;
end;

procedure THeaderBar.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if FDragCol < 0 then Exit;
  FDragCol := -1;
  MouseCapture := False;
  if Assigned(FOnResized) then FOnResized(Self);
end;

function THeaderBar.WidthsText: string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to FList.Columns.Count - 1 do
  begin
    if I > 0 then Result := Result + ',';
    Result := Result + IntToStr(FList.Columns[I].Width);
  end;
end;

procedure THeaderBar.SetWidthsText(const S: string);
var
  Parts: TStringArray;
  I, W: Integer;
begin
  if S = '' then Exit;
  Parts := S.Split([',']);
  if Length(Parts) <> FList.Columns.Count then Exit; // columns changed since it was saved
  for I := 0 to High(Parts) do
    if TryStrToInt(Trim(Parts[I]), W) and (W >= MinWidth) and (W < 4000) then
      FList.Columns[I].Width := W;
  Invalidate;
end;

procedure THeaderBar.Paint;
var
  I, X: Integer;
  R: TRect;
  TS: TTextStyle;
  Back, Fore, Line: TColor;
begin
  if DarkActive then
  begin
    Back := ThemeSurface; Fore := ThemeText; Line := ThemeBorder;
  end
  else
  begin
    Back := clBtnFace; Fore := clBtnText; Line := clBtnShadow;
  end;

  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := Back;
  Canvas.FillRect(ClientRect);
  Canvas.Pen.Color := Line;
  Canvas.Line(0, Height - 1, Width, Height - 1);

  Canvas.Font.Assign(Font);
  Canvas.Font.Color := Fore;
  TS := Canvas.TextStyle;
  TS.Layout := tlCenter;
  TS.SingleLine := True;
  TS.EndEllipsis := True;
  TS.Opaque := False;

  X := -FScrollX;
  for I := 0 to FList.Columns.Count - 1 do
  begin
    R := Rect(X, 0, X + FList.Columns[I].Width, Height - 1);
    Canvas.Pen.Color := Line;
    Canvas.Line(R.Right - 1, 4, R.Right - 1, Height - 5);
    Inc(R.Left, 6);
    Dec(R.Right, 6);
    Canvas.TextRect(R, R.Left, R.Top, FList.Columns[I].Caption, TS);
    Inc(X, FList.Columns[I].Width);
  end;
end;

end.
