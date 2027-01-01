// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * The songs that are sung next and who sings them.
 *
 * All functions can be called by any thread: phones add songs while the main thread
 * draws. Songs are kept with their file, so the queue survives a reload of the songs
 * and the end of the game.
 *}
unit UQueue;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

type
  TQueueNames = array of UTF8String;

  TQueueItem = record
    Id:      integer;    // never used twice
    Key:     UTF8String; // path of the song file
    Artist:  UTF8String;
    Title:   UTF8String;
    Seconds: integer;    // length of the song, 0: not known
    Singers: TQueueNames; // empty: whoever wants to
    Owner:   UTF8String; // the phone that added it, empty: the game
  end;
  TQueueItems = array of TQueueItem;

const
  MAX_QUEUE = 200;
  MAX_QUEUE_SINGERS = 6;
  // somebody who is not at the microphone yet
  HANDOVER_SECONDS = 45;

// the whole queue, a copy
function  QueueItems: TQueueItems;
function  QueueCount: integer;
function  QueueFirst(out Item: TQueueItem): boolean;
function  QueueCountOf(const Owner: UTF8String): integer;
// changes with every change of the queue
function  QueueVersion: integer;

// returns the place, 0 is the first. -1: the queue is full
function  QueueAdd(const Key, Artist, Title: UTF8String; Seconds: integer; const Singers: TQueueNames;
    const Owner: UTF8String): integer;
// with an owner only the own songs are removed
function  QueueRemove(Id: integer; const Owner: UTF8String = ''): boolean;
function  QueueMove(Id, Place: integer): boolean;
// the singer has another name from now on
procedure QueueRenameSinger(const OldName, NewName: UTF8String);
// removes the song because it is sung now
function  QueueTake(Id: integer; out Item: TQueueItem): boolean;

// people who have not been singing for a while come first
function  QueueFair: boolean;
procedure QueueSetFair(Value: boolean);

// the last song that was added by a phone, only once
function  QueueTakeNews(out Item: TQueueItem; out Place: integer): boolean;

// about, with the time between the songs
function  QueueMinutes: integer;
function  QueueNames(const Names: TQueueNames): UTF8String; // "A, B and C"

// file of the queue. Only the main thread
procedure QueueLoad;
procedure QueueSaveIfChanged;

implementation

uses
  Classes,
  Math,
  SysUtils,
  UIni,
  ULanguage,
  ULog,
  UPath,
  UUnicodeUtils;

const
  // after this time it is another evening, everybody starts again
  FORGET_TURNS = 10 / 24;
  HEADER = 'encore-queue 1';

type
  TTurn = record
    Name: UTF8String;
    Turn: integer; // number of the last song, the higher the more recent
  end;

var
  Lock:     TRTLCriticalSection;
  Items:    TQueueItems;
  Turns:    array of TTurn;
  LastTurn: integer = 0;
  LastTime: TDateTime = 0;
  NextId:   integer = 1;
  Version:  integer = 1;
  Saved:    integer = 1;
  Fair:     boolean = false;
  News:     TQueueItem;
  HasNews:  boolean = false;

procedure Changed;
begin
  Inc(Version);
end;

function Find(Id: integer): integer;
var
  I: integer;
begin
  for I := 0 to High(Items) do
    if Items[I].Id = Id then
      Exit(I);
  Result := -1;
end;

procedure Delete_(Index: integer);
var
  I: integer;
begin
  for I := Index to High(Items) - 1 do
    Items[I] := Items[I + 1];
  SetLength(Items, Length(Items) - 1);
end;

procedure Insert_(Index: integer; const Item: TQueueItem);
var
  I: integer;
begin
  SetLength(Items, Length(Items) + 1);
  for I := High(Items) downto Index + 1 do
    Items[I] := Items[I - 1];
  Items[Index] := Item;
end;

// when one of them is singing for the last time before this place, the higher the more recent. 0: not yet
function Recent(const Names: TQueueNames; Before: integer): integer;
var
  I, J, K: integer;
begin
  Result := 0;
  for I := 0 to High(Names) do
  begin
    for J := 0 to High(Turns) do
      if UTF8CompareText(Turns[J].Name, Names[I]) = 0 then
        Result := Max(Result, Turns[J].Turn);
    for J := 0 to Before - 1 do
      for K := 0 to High(Items[J].Singers) do
        if UTF8CompareText(Items[J].Singers[K], Names[I]) = 0 then
          Result := Max(Result, LastTurn + 1 + J);
  end;
end;

function FairPlace(const Item: TQueueItem): integer;
var
  I: integer;
begin
  if Length(Item.Singers) > 0 then
    for I := 0 to High(Items) do
      if (Length(Items[I].Singers) > 0) and (Recent(Item.Singers, I) < Recent(Items[I].Singers, I)) then
        Exit(I);
  Result := Length(Items);
end;

function QueueItems: TQueueItems;
begin
  EnterCriticalSection(Lock);
  try
    Result := Copy(Items);
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function QueueCount: integer;
begin
  EnterCriticalSection(Lock);
  Result := Length(Items);
  LeaveCriticalSection(Lock);
end;

function QueueFirst(out Item: TQueueItem): boolean;
begin
  EnterCriticalSection(Lock);
  try
    Result := Length(Items) > 0;
    if Result then
      Item := Items[0];
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function QueueCountOf(const Owner: UTF8String): integer;
var
  I: integer;
begin
  EnterCriticalSection(Lock);
  try
    Result := 0;
    for I := 0 to High(Items) do
      if Items[I].Owner = Owner then
        Inc(Result);
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function QueueVersion: integer;
begin
  EnterCriticalSection(Lock);
  Result := Version;
  LeaveCriticalSection(Lock);
end;

// the file has one song per line with tabs between the parts
function Clean(const S: UTF8String): UTF8String;
var
  I: integer;
begin
  Result := S;
  for I := 1 to Length(Result) do
    if Result[I] < ' ' then
      Result[I] := ' ';
  Result := Trim(Result);
end;

function QueueAdd(const Key, Artist, Title: UTF8String; Seconds: integer; const Singers: TQueueNames;
    const Owner: UTF8String): integer;
var
  Item: TQueueItem;
  I, J: integer;
  Name: UTF8String;
  Known: boolean;
begin
  Item.Key := Key;
  Item.Artist := Clean(Artist);
  Item.Title := Clean(Title);
  Item.Seconds := EnsureRange(Seconds, 0, 3600);
  Item.Owner := Clean(Owner);
  SetLength(Item.Singers, 0);
  for I := 0 to High(Singers) do
  begin
    Name := Clean(Singers[I]);
    Known := Name = '';
    for J := 0 to High(Item.Singers) do
      if UTF8CompareText(Item.Singers[J], Name) = 0 then
        Known := true;
    if Known or (Length(Item.Singers) >= MAX_QUEUE_SINGERS) then
      Continue;
    SetLength(Item.Singers, Length(Item.Singers) + 1);
    Item.Singers[High(Item.Singers)] := Name;
  end;

  EnterCriticalSection(Lock);
  try
    if Length(Items) >= MAX_QUEUE then
      Exit(-1);
    Item.Id := NextId;
    Inc(NextId);
    if Fair then
      Result := FairPlace(Item)
    else
      Result := Length(Items);
    Insert_(Result, Item);
    if Item.Owner <> '' then
    begin
      News := Item;
      HasNews := true;
    end;
    Changed;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

procedure QueueRenameSinger(const OldName, NewName: UTF8String);
var
  I, J, K, N: integer;
  Names: TQueueNames;
  Known: boolean;
  S: UTF8String;
begin
  EnterCriticalSection(Lock);
  try
    for I := 0 to High(Items) do
    begin
      N := 0;
      SetLength(Names, 0);
      SetLength(Names, Length(Items[I].Singers));
      for J := 0 to High(Items[I].Singers) do
      begin
        S := Items[I].Singers[J];
        if UTF8CompareText(S, OldName) = 0 then
          S := NewName;
        // both names could be in the same song
        Known := false;
        for K := 0 to N - 1 do
          Known := Known or (UTF8CompareText(Names[K], S) = 0);
        if Known then
          Continue;
        Names[N] := S;
        Inc(N);
      end;
      SetLength(Names, N);
      Items[I].Singers := Names;
    end;
    for I := 0 to High(Turns) do
      if UTF8CompareText(Turns[I].Name, OldName) = 0 then
        Turns[I].Name := NewName;
    Changed;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function QueueRemove(Id: integer; const Owner: UTF8String): boolean;
var
  I: integer;
begin
  EnterCriticalSection(Lock);
  try
    I := Find(Id);
    Result := (I >= 0) and ((Owner = '') or (Items[I].Owner = Owner));
    if Result then
    begin
      Delete_(I);
      Changed;
    end;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function QueueMove(Id, Place: integer): boolean;
var
  I: integer;
  Item: TQueueItem;
begin
  EnterCriticalSection(Lock);
  try
    I := Find(Id);
    Place := EnsureRange(Place, 0, High(Items));
    Result := (I >= 0) and (I <> Place);
    if Result then
    begin
      Item := Items[I];
      Delete_(I);
      Insert_(Place, Item);
      Changed;
    end;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function QueueTake(Id: integer; out Item: TQueueItem): boolean;
var
  I, J, Known: integer;
begin
  EnterCriticalSection(Lock);
  try
    I := Find(Id);
    Result := I >= 0;
    if not Result then
      Exit;
    Item := Items[I];
    Delete_(I);
    Inc(LastTurn);
    LastTime := Now;
    for I := 0 to High(Item.Singers) do
    begin
      Known := -1;
      for J := 0 to High(Turns) do
        if UTF8CompareText(Turns[J].Name, Item.Singers[I]) = 0 then
          Known := J;
      if Known < 0 then
      begin
        Known := Length(Turns);
        SetLength(Turns, Known + 1);
        Turns[Known].Name := Item.Singers[I];
      end;
      Turns[Known].Turn := LastTurn;
    end;
    Changed;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function QueueFair: boolean;
begin
  Result := Fair;
end;

procedure QueueSetFair(Value: boolean);
var
  Old: TQueueItems;
  I: integer;
begin
  EnterCriticalSection(Lock);
  try
    if Value = Fair then
      Exit;
    Fair := Value;
    if Fair then
    begin
      Old := Copy(Items);
      SetLength(Items, 0);
      for I := 0 to High(Old) do
        Insert_(FairPlace(Old[I]), Old[I]);
    end;
    Changed;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function QueueTakeNews(out Item: TQueueItem; out Place: integer): boolean;
begin
  EnterCriticalSection(Lock);
  try
    Result := HasNews;
    HasNews := false;
    if not Result then
      Exit;
    Item := News;
    Place := Find(News.Id);
    Result := Place >= 0;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function QueueMinutes: integer;
var
  I, Sum: integer;
begin
  EnterCriticalSection(Lock);
  try
    Sum := 0;
    for I := 0 to High(Items) do
      if Items[I].Seconds > 0 then
        Inc(Sum, Items[I].Seconds + HANDOVER_SECONDS)
      else
        Inc(Sum, 210 + HANDOVER_SECONDS);
    Result := (Sum + 30) div 60;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function QueueNames(const Names: TQueueNames): UTF8String;
var
  I: integer;
begin
  if Length(Names) = 0 then
    Exit(Language.Translate('QUEUE_ANYONE'));
  Result := Names[0];
  for I := 1 to High(Names) do
    if I = High(Names) then
      Result := Format(Language.Translate('QUEUE_AND'), [Result, Names[I]])
    else
      Result := Result + ', ' + Names[I];
end;

{ file }

function FileName: IPath;
begin
  Result := Ini.Filename.GetPath.Append('queue.txt');
end;

procedure QueueSaveIfChanged;
var
  S: UTF8String;
  I, J: integer;
  Stream: TBinaryFileStream;
begin
  EnterCriticalSection(Lock);
  try
    if Saved = Version then
      Exit;
    Saved := Version;
    S := HEADER + #9 + IntToStr(Ord(Fair)) + #10;
    for I := 0 to High(Turns) do
      S := S + 'turn' + #9 + IntToStr(Turns[I].Turn) + #9 + IntToStr(Round(LastTime * 24 * 60)) + #9 + Turns[I].Name + #10;
    for I := 0 to High(Items) do
      with Items[I] do
      begin
        S := S + 'song' + #9 + IntToStr(Seconds) + #9 + Key + #9 + Artist + #9 + Title + #9 + Owner;
        for J := 0 to High(Singers) do
          S := S + #9 + Singers[J];
        S := S + #10;
      end;
  finally
    LeaveCriticalSection(Lock);
  end;

  try
    Stream := TBinaryFileStream.Create(FileName, fmCreate);
    try
      Stream.WriteBuffer(S[1], Length(S));
    finally
      Stream.Free;
    end;
  except
    on E: Exception do // for example a write protected folder
      Log.LogError('The queue could not be saved: ' + E.Message, 'QueueSave');
  end;
end;

procedure QueueLoad;
var
  S, Line: UTF8String;
  Stream: TBinaryFileStream;
  Parts: TQueueNames;
  Item: TQueueItem;
  I, P: integer;

  function Part(Index: integer): UTF8String;
  begin
    if Index <= High(Parts) then
      Result := Parts[Index]
    else
      Result := '';
  end;

begin
  if not FileName.IsFile then
    Exit;
  try
    Stream := TBinaryFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
    try
      if Stream.Size > 1024 * 1024 then
        Exit;
      SetLength(S, Stream.Size);
      if S <> '' then
        Stream.ReadBuffer(S[1], Length(S));
    finally
      Stream.Free;
    end;
  except
    on E: Exception do
    begin
      Log.LogError('The queue could not be read: ' + E.Message, 'QueueLoad');
      Exit;
    end;
  end;

  EnterCriticalSection(Lock);
  try
    SetLength(Items, 0);
    while S <> '' do
    begin
      P := Pos(#10, S);
      if P = 0 then
        P := Length(S) + 1;
      Line := Copy(S, 1, P - 1);
      Delete(S, 1, P);
      SetLength(Parts, 0);
      repeat
        P := Pos(#9, Line);
        if P = 0 then
          P := Length(Line) + 1;
        SetLength(Parts, Length(Parts) + 1);
        Parts[High(Parts)] := Copy(Line, 1, P - 1);
        Delete(Line, 1, P);
      until Line = '';

      if Part(0) = HEADER then
        Fair := Part(1) = '1'
      else if Part(0) = 'turn' then
      begin
        LastTime := StrToInt64Def(Part(2), 0) / (24 * 60);
        if (Part(3) = '') or (Abs(Now - LastTime) > FORGET_TURNS) then
          Continue;
        SetLength(Turns, Length(Turns) + 1);
        Turns[High(Turns)].Name := Part(3);
        Turns[High(Turns)].Turn := StrToIntDef(Part(1), 0);
        LastTurn := Max(LastTurn, Turns[High(Turns)].Turn);
      end
      else if (Part(0) = 'song') and (Part(2) <> '') and (Length(Items) < MAX_QUEUE) then
      begin
        Item.Id := NextId;
        Inc(NextId);
        Item.Seconds := EnsureRange(StrToIntDef(Part(1), 0), 0, 3600);
        Item.Key := Part(2);
        Item.Artist := Part(3);
        Item.Title := Part(4);
        Item.Owner := Part(5);
        SetLength(Item.Singers, EnsureRange(Length(Parts) - 6, 0, MAX_QUEUE_SINGERS));
        for I := 0 to High(Item.Singers) do
          Item.Singers[I] := Parts[6 + I];
        Insert_(Length(Items), Item);
      end;
    end;
    Changed;
    Saved := Version;
  finally
    LeaveCriticalSection(Lock);
  end;
end;

initialization
  InitCriticalSection(Lock);
  // never freed, a phone can still be connected at the end

end.
