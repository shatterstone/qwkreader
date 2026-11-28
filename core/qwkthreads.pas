{ QwkReader - an offline mail reader for BBS QWK packets
  Copyright (C) 2026 tmccomb
  SPDX-License-Identifier: GPL-3.0-or-later

  This program is free software: you can redistribute it and/or modify it under the terms of
  the GNU General Public License as published by the Free Software Foundation, either version 3
  of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY;
  see the LICENSE file for details. }

{ Orders messages into reply threads (depth-first). Uses Message-IDs (HEADERS.DAT or
  MSGID/REPLY kludges) when present, and the QWK reply-to number otherwise. Packet order
  is kept within each level. }
unit QwkThreads;

{$mode delphi}{$H+}

interface

uses SysUtils, Generics.Collections, QwkMessages;

type
  TThreadItem = record
    Msg: TQwkMessage;
    Depth: Integer;
  end;
  TThreadItems = array of TThreadItem;

function ThreadMessages(List: TList<TQwkMessage>): TThreadItems;

implementation

function ThreadMessages(List: TList<TQwkMessage>): TThreadItems;
var
  ByNumber: TDictionary<Integer, TQwkMessage>;
  ById: TDictionary<string, TQwkMessage>;
  Children: TObjectDictionary<Integer, TList<TQwkMessage>>;  // keyed by message Index
  Seen: TDictionary<Integer, Boolean>;
  Roots, Kids: TList<TQwkMessage>;
  M, Parent: TQwkMessage;
  Count: Integer;
  Items: TThreadItems;

  procedure Walk(X: TQwkMessage; Depth: Integer);
  var
    K: TList<TQwkMessage>;
    C: TQwkMessage;
  begin
    if Seen.ContainsKey(X.Index) then Exit;
    Seen.Add(X.Index, True);
    Items[Count].Msg := X;
    Items[Count].Depth := Depth;
    Inc(Count);
    if Children.TryGetValue(X.Index, K) then
      for C in K do
        if Depth < 30 then Walk(C, Depth + 1) else Walk(C, Depth);
  end;

begin
  SetLength(Items, List.Count);
  Count := 0;
  ByNumber := TDictionary<Integer, TQwkMessage>.Create;
  ById := TDictionary<string, TQwkMessage>.Create;
  Children := TObjectDictionary<Integer, TList<TQwkMessage>>.Create([doOwnsValues]);
  Seen := TDictionary<Integer, Boolean>.Create;
  Roots := TList<TQwkMessage>.Create;
  try
    for M in List do
    begin
      if not ByNumber.ContainsKey(M.Number) then ByNumber.Add(M.Number, M);
      if (M.MessageId <> '') and not ById.ContainsKey(M.MessageId) then ById.Add(M.MessageId, M);
    end;

    for M in List do
    begin
      Parent := nil;
      if (M.InReplyTo <> '') and ById.TryGetValue(M.InReplyTo, Parent) then
      else if (M.ReplyTo > 0) and ByNumber.TryGetValue(M.ReplyTo, Parent) then
      else Parent := nil;

      if (Parent = nil) or (Parent = M) then Roots.Add(M)
      else
      begin
        if not Children.TryGetValue(Parent.Index, Kids) then
        begin
          Kids := TList<TQwkMessage>.Create;
          Children.Add(Parent.Index, Kids);
        end;
        Kids.Add(M);
      end;
    end;

    for M in Roots do Walk(M, 0);
    for M in List do Walk(M, 0); // anything caught in a reply cycle
  finally
    ByNumber.Free;
    ById.Free;
    Children.Free;
    Seen.Free;
    Roots.Free;
  end;
  SetLength(Items, Count);
  Result := Items;
end;

end.
