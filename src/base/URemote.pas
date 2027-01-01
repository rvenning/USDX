// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * Small web server for the phones of the guests: they search the songs and add them
 * to the queue (UQueue). Every connection has its own thread, the game is never
 * waited for and never has to wait.
 *
 * What protects it:
 *  - it is off until somebody switches it on
 *  - only devices that know the code (part of the QR code) get an answer. The code is sent
 *    as a header, so other web pages that are open on the phone cannot do anything here
 *  - only the page itself and the functions below exist, no file can be requested by name
 *  - everything that is sent is limited: size, time, number of connections, songs per phone
 *  - only phones that know the PIN of the host can change what others have added
 *}
unit URemote;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UQueue;

type
  TRemoteSong = record
    Key:     UTF8String;
    Artist:  UTF8String;
    Title:   UTF8String;
    Cover:   UTF8String; // file, empty: no cover
    Genre:   UTF8String;
    Year:    integer;
    Seconds: integer;
    Stars:   integer;
    Duet:    boolean;
  end;
  TRemoteSongs = array of TRemoteSong;

  // what the phones see besides the queue
  TRemoteState = record
    Title, Artist: UTF8String;  // of the song that is sung or comes next
    Singers:   TQueueNames;
    Singing:   boolean;
    NextIn:    integer;         // seconds until the next song starts, -1: waits, -2: another screen
    People:    TQueueNames;     // the singers the game knows
    Limit:     integer;         // singers per song
    Allowed:   boolean;         // the queue can be used
    Board:     boolean;         // there is a leaderboard
    Finale:    integer;         // 1: the places are revealed right now, 2: all of them are shown
    CanFinish: boolean;         // the finale can be started
  end;

  TRemoteCommand = (rcNone, rcStart, rcWait, rcSkip, rcFinale);

const
  REMOTE_PORT = 4747;
  MAX_SONGS_PER_PHONE = 20;

{ Main thread. Address: '' for all networks }

// returns false if no port could be opened
function  RemoteStart(const Address: UTF8String; Port: integer; const Page: RawByteString;
    const Code, Pin: UTF8String): boolean;
procedure RemoteStop;
function  RemoteActive: boolean;
function  RemotePort: integer;
procedure RemoteSetCode(const Code, Pin: UTF8String); // everybody has to connect again
procedure RemoteSetSongs(const Songs: TRemoteSongs);
procedure RemoteSetState(const State: TRemoteState);
procedure RemoteSetBoard(const Json_: UTF8String);
function  RemoteTakeCommand: TRemoteCommand;
// phones that asked within the last seconds
function  RemotePhones: integer;

function  JsonText(const S: UTF8String): UTF8String; // with quotes

// address of this computer in the home network, empty: no network
function  LocalAddress: UTF8String;
// from the random numbers of the system
function  RandomText(Count: integer; const Letters: UTF8String): UTF8String;

implementation

uses
  {$IFDEF MSWINDOWS}
  Windows,
  WinSock2,
  {$ELSE}
  BaseUnix,
  {$ENDIF}
  Classes,
  Math,
  MD5,
  Sockets,
  SysUtils,
  UCommon,
  UCoverCache,
  ULog,
  USingers,
  UUnicodeUtils;

type
  // not the one of UUnicodeUtils, which is converted
  RawByteString = System.RawByteString;

const
  MAX_CONNECTIONS = 160; // a phone uses up to 6 for the covers
  MAX_HEAD = 8 * 1024;
  MAX_BODY = 4 * 1024;
  RECEIVE_TIME = 5000;  // ms without any data
  REQUEST_TIME = 10000; // ms for a whole request
  MAX_HOSTS = 20;
  MAX_PIN_ERRORS = 5;   // per minute
  MAX_THUMBNAILS = 3000;
  THUMBNAIL_SIZE = 112;
  PHONE_TIME = 10000;
  MAX_PHONES = 200;

type
  TServedSong = record
    Id:   string[12];
    Song: TRemoteSong;
    Thumbnail: RawByteString;
    HasThumbnail: boolean;
  end;

  TRequest = record
    Method: RawByteString;
    Target: RawByteString; // without the part after the question mark
    Query:  RawByteString;
    Code:   RawByteString;
    Phone:  RawByteString;
    Body:   RawByteString;
  end;

  TAnswer = record
    Status: RawByteString;
    Kind:   RawByteString;
    Extra:  RawByteString; // more header lines
    Body:   RawByteString;
  end;

  TSeen = record
    Phone: RawByteString;
    Time:  cardinal;
  end;

  THandle_ = {$IFDEF MSWINDOWS}TSocket{$ELSE}cint{$ENDIF};

var
  Lock:        TRTLCriticalSection; // everything below
  PictureLock: TRTLCriticalSection; // one cover at a time
  Active:      boolean = false;
  Session:     integer = 0; // the accept thread of an older start has to end
  Listener:    THandle_;
  ListenPort:  integer = 0;
  Connections: integer = 0;
  Page:        RawByteString;
  JoinCode:    RawByteString;
  HostPin:     RawByteString;
  Hosts:       array of RawByteString;
  PinErrors:   integer = 0;
  PinTime:     cardinal = 0;
  Songs:       array of TServedSong; // sorted by Id
  SongsText:   UTF8String;
  SongsVersion: integer = 0;
  Thumbnails:  integer = 0;
  BoardText:   UTF8String = '{}';
  BoardVersion: integer = 0;
  State:       TRemoteState;
  Command:     TRemoteCommand = rcNone;
  Seen:        array of TSeen;

function Ticks: cardinal;
begin
  Result := cardinal(GetTickCount64 and $FFFFFFFF);
end;

{ random numbers }

{$IFDEF MSWINDOWS}
function SystemRandom(Buffer: Pointer; Size: ULONG): ByteBool; stdcall; external 'advapi32.dll' name 'SystemFunction036';
{$ENDIF}

function RandomText(Count: integer; const Letters: UTF8String): UTF8String;
var
  Bytes: array of byte;
  I: integer;
  {$IFNDEF MSWINDOWS}
  F: cint;
  {$ENDIF}
  Ok: boolean;
begin
  SetLength(Bytes, Count * 2);
  {$IFDEF MSWINDOWS}
  Ok := SystemRandom(@Bytes[0], Length(Bytes));
  {$ELSE}
  Ok := false;
  F := FpOpen('/dev/urandom', O_RDONLY);
  if F >= 0 then
  begin
    Ok := FpRead(F, Bytes[0], Length(Bytes)) = Length(Bytes);
    FpClose(F);
  end;
  {$ENDIF}
  if not Ok then
    raise Exception.Create('No random numbers');
  SetLength(Result, Count);
  for I := 0 to Count - 1 do
    Result[I + 1] := Letters[1 + (Bytes[I * 2] * 256 + Bytes[I * 2 + 1]) mod Length(Letters)];
end;

{ text }

function Quote(const S: UTF8String): UTF8String;
const
  HEX: array[0..15] of AnsiChar = '0123456789abcdef';
var
  I: integer;
begin
  Result := '"';
  for I := 1 to Length(S) do
    case S[I] of
      '"', '\': Result := Result + '\' + S[I];
      #0..#31:  Result := Result + '\u00' + HEX[Ord(S[I]) shr 4] + HEX[Ord(S[I]) and 15];
    else
      Result := Result + S[I];
    end;
  Result := Result + '"';
end;

function JsonText(const S: UTF8String): UTF8String;
begin
  Result := Quote(S);
end;

function Num(Value: integer): UTF8String;
begin
  Result := IntToStr(Value);
end;

function Bool(Value: boolean): UTF8String;
begin
  if Value then
    Result := 'true'
  else
    Result := 'false';
end;

function NameList(const Names: TQueueNames): UTF8String;
var
  I: integer;
begin
  Result := '[';
  for I := 0 to High(Names) do
  begin
    if I > 0 then
      Result := Result + ',';
    Result := Result + Quote(Names[I]);
  end;
  Result := Result + ']';
end;

function HexValue(C: AnsiChar): integer;
begin
  case C of
    '0'..'9': Result := Ord(C) - Ord('0');
    'a'..'f': Result := Ord(C) - Ord('a') + 10;
    'A'..'F': Result := Ord(C) - Ord('A') + 10;
  else
    Result := -1;
  end;
end;

function Decode(const S: RawByteString): UTF8String;
var
  I, N: integer;
  Raw: RawByteString;
begin
  SetLength(Raw, Length(S));
  N := 0;
  I := 1;
  while I <= Length(S) do
  begin
    Inc(N);
    if (S[I] = '%') and (I + 2 <= Length(S)) and (HexValue(S[I + 1]) >= 0) and (HexValue(S[I + 2]) >= 0) then
    begin
      Raw[N] := AnsiChar(HexValue(S[I + 1]) * 16 + HexValue(S[I + 2]));
      Inc(I, 2);
    end
    else if S[I] = '+' then
      Raw[N] := ' '
    else
      Raw[N] := S[I];
    Inc(I);
  end;
  SetLength(Raw, N);
  Result := '';
  if not IsUTF8String(Raw) then
    Exit;
  SetLength(Result, N);
  if N > 0 then
    Move(Raw[1], Result[1], N);
end;

// value number Index with this name in "a=1&b=2"
function Value(const Form, Name: RawByteString; Index: integer = 0): UTF8String;
var
  Start, Stop: integer;
begin
  Result := '';
  Start := 1;
  while Start <= Length(Form) do
  begin
    Stop := Start;
    while (Stop <= Length(Form)) and (Form[Stop] <> '&') do
      Inc(Stop);
    if Copy(Form, Start, Length(Name) + 1) = Name + '=' then
    begin
      if Index = 0 then
        Exit(Decode(Copy(Form, Start + Length(Name) + 1, Stop - Start - Length(Name) - 1)));
      Dec(Index);
    end;
    Start := Stop + 1;
  end;
end;

// takes as long for a wrong text as for the right one
function Same(const A, B: RawByteString): boolean;
var
  I, D: integer;
begin
  D := Length(A) xor Length(B);
  for I := 1 to Min(Length(A), Length(B)) do
    D := D or (Ord(A[I]) xor Ord(B[I]));
  Result := (D = 0) and (A <> '');
end;

{ answers }

function Answer(const Status, Kind, Body: RawByteString): TAnswer;
begin
  Result.Status := Status;
  Result.Kind := Kind;
  Result.Extra := 'Cache-Control: no-store'#13#10;
  Result.Body := Body;
end;

function Json(const Body: UTF8String): TAnswer;
begin
  Result := Answer('200 OK', 'application/json', Body);
end;

// the page translates the reason
function Refuse(const Status, Reason: RawByteString): TAnswer;
begin
  Result := Answer(Status, 'application/json', '{"error":"' + Reason + '"}');
end;

// the lock has to be held
function IsHost(const Phone: RawByteString): boolean;
var
  I: integer;
begin
  Result := false;
  for I := 0 to High(Hosts) do
    if Same(Hosts[I], Phone) then
      Result := true;
end;

// the lock has to be held
function SongIndex(const Id: RawByteString): integer;
var
  Low_, High_, Middle: integer;
begin
  Low_ := 0;
  High_ := High(Songs);
  while Low_ <= High_ do
  begin
    Middle := (Low_ + High_) div 2;
    if Songs[Middle].Id = Id then
      Exit(Middle)
    else if Songs[Middle].Id < Id then
      Low_ := Middle + 1
    else
      High_ := Middle - 1;
  end;
  Result := -1;
end;

function SongId(const Key: UTF8String): RawByteString;
begin
  Result := Copy(MD5Print(MD5String(Key)), 1, 12);
end;

function AnswerState(const Phone: RawByteString): TAnswer;
var
  Items: TQueueItems;
  I, Known: integer;
  S, T: UTF8String;
begin
  Items := QueueItems;
  EnterCriticalSection(Lock);
  try
    Known := -1;
    for I := 0 to High(Seen) do
      if Seen[I].Phone = Phone then
        Known := I;
    if (Known < 0) and (Length(Seen) < MAX_PHONES) then
    begin
      Known := Length(Seen);
      SetLength(Seen, Known + 1);
      Seen[Known].Phone := Phone;
    end;
    if Known >= 0 then
      Seen[Known].Time := Ticks;

    with State do
      S := '{"songs":' + Num(SongsVersion) + ',"host":' + Bool(IsHost(Phone)) + ',"fair":' + Bool(QueueFair) +
          ',"allowed":' + Bool(Allowed) + ',"limit":' + Num(Limit) + ',"minutes":' + Num(QueueMinutes) +
          ',"board":' + Num(IfThen(Board, BoardVersion)) + ',"finale":' + Num(Finale) + ',"canFinish":' + Bool(CanFinish) +
          ',"singing":' + Bool(Singing) + ',"nextIn":' + Num(NextIn) +
          ',"now":{"title":' + Quote(Title) + ',"artist":' + Quote(Artist) + ',"singers":' + NameList(Singers) + '}' +
          ',"people":' + NameList(People) + ',"queue":[';
  finally
    LeaveCriticalSection(Lock);
  end;
  for I := 0 to High(Items) do
  begin
    T := '{"id":' + Num(Items[I].Id) + ',"song":"' + SongId(Items[I].Key) + '","title":' + Quote(Items[I].Title) +
        ',"artist":' + Quote(Items[I].Artist) + ',"seconds":' + Num(Items[I].Seconds) +
        ',"mine":' + Bool(Items[I].Owner = Phone) + ',"singers":' + NameList(Items[I].Singers) + '}';
    if I > 0 then
      S := S + ',';
    S := S + T;
  end;
  Result := Json(S + ']}');
end;

function AnswerCover(const Id: RawByteString): TAnswer;
var
  Index: integer;
  FileName: UTF8String;
  Picture: RawByteString;
  Ready: boolean;

  function Look: boolean;
  begin
    EnterCriticalSection(Lock);
    try
      Index := SongIndex(Id);
      Result := Index >= 0;
      if not Result then
        Exit;
      FileName := Songs[Index].Song.Cover;
      Ready := Songs[Index].HasThumbnail;
      Picture := Songs[Index].Thumbnail;
    finally
      LeaveCriticalSection(Lock);
    end;
  end;

begin
  if not Look or (FileName = '') then
    Exit(Refuse('404 Not Found', 'cover'));
  if not Ready then
  begin
    // a phone asks for many covers at once, the game needs the processor too
    EnterCriticalSection(PictureLock);
    try
      if Look and not Ready then
      begin
        Picture := '';
        try
          Picture := CoverThumbnail(FileName, THUMBNAIL_SIZE);
        except
          // a broken picture, the song is shown without
        end;
        EnterCriticalSection(Lock);
        try
          Index := SongIndex(Id);
          if (Index >= 0) and (Thumbnails < MAX_THUMBNAILS) then
          begin
            Songs[Index].Thumbnail := Picture;
            Songs[Index].HasThumbnail := true;
            Inc(Thumbnails);
          end;
        finally
          LeaveCriticalSection(Lock);
        end;
      end;
    finally
      LeaveCriticalSection(PictureLock);
    end;
  end;
  if Picture = '' then
    Exit(Refuse('404 Not Found', 'cover'));
  Result := Answer('200 OK', 'image/jpeg', Picture);
  Result.Extra := 'Cache-Control: private, max-age=86400'#13#10;
end;

function Add(const Request: TRequest): TAnswer;
var
  Index, Place, I, Limit: integer;
  Song: TRemoteSong;
  Names: TQueueNames;
  Name: UTF8String;
  Host, Allowed: boolean;
begin
  EnterCriticalSection(Lock);
  try
    Index := SongIndex(Value(Request.Body, 'song'));
    if Index >= 0 then
      Song := Songs[Index].Song;
    Limit := State.Limit;
    Allowed := State.Allowed;
    Host := IsHost(Request.Phone);
  finally
    LeaveCriticalSection(Lock);
  end;
  if not Allowed then
    Exit(Refuse('409 Conflict', 'party'));
  if Index < 0 then
    Exit(Refuse('404 Not Found', 'song'));
  SetLength(Names, 0);
  for I := 0 to MAX_QUEUE_SINGERS do
  begin
    Name := Trim(Value(Request.Body, 'singer', I));
    if Name = '' then
      Break;
    if (LengthUTF8(Name) > MAX_SINGER_NAME) or IsPlaceholderName(Name) then
      Exit(Refuse('400 Bad Request', 'name'));
    SetLength(Names, Length(Names) + 1);
    Names[High(Names)] := Name;
  end;
  if Length(Names) > Limit then
    Exit(Refuse('409 Conflict', 'limit'));
  if not Host and (QueueCountOf(Request.Phone) >= MAX_SONGS_PER_PHONE) then
    Exit(Refuse('409 Conflict', 'many'));
  Place := QueueAdd(Song.Key, Song.Artist, Song.Title, Song.Seconds, Names, Request.Phone);
  if Place < 0 then
    Exit(Refuse('409 Conflict', 'full'));
  Result := Json('{"place":' + Num(Place + 1) + '}');
end;

function BecomeHost(const Request: TRequest): TAnswer;
begin
  EnterCriticalSection(Lock);
  try
    if Ticks - PinTime > 60000 then
    begin
      PinTime := Ticks;
      PinErrors := 0;
    end;
    if PinErrors >= MAX_PIN_ERRORS then
      Exit(Refuse('429 Too Many Requests', 'pinwait'));
    if not Same(Value(Request.Body, 'pin'), HostPin) then
    begin
      Inc(PinErrors);
      Exit(Refuse('403 Forbidden', 'pin'));
    end;
    if not IsHost(Request.Phone) then
    begin
      if Length(Hosts) >= MAX_HOSTS then
        Exit(Refuse('409 Conflict', 'pin'));
      SetLength(Hosts, Length(Hosts) + 1);
      Hosts[High(Hosts)] := Request.Phone;
    end;
    Result := Json('{}');
  finally
    LeaveCriticalSection(Lock);
  end;
end;

function IsPhoneId(const S: RawByteString): boolean;
var
  I: integer;
begin
  Result := (Length(S) >= 16) and (Length(S) <= 64);
  for I := 1 to Length(S) do
    if not (S[I] in ['0'..'9', 'a'..'f']) then
      Result := false;
end;

function Handle(const Request: TRequest): TAnswer;
var
  Right, Host: boolean;
  Id: integer;

  procedure Order(Value: TRemoteCommand);
  begin
    EnterCriticalSection(Lock);
    Command := Value;
    LeaveCriticalSection(Lock);
  end;

begin
  if Request.Method = 'GET' then
  begin
    if Request.Target = '/' then
      Exit(Answer('200 OK', 'text/html; charset=utf-8', Page));
  end
  else if Request.Method <> 'POST' then
    Exit(Refuse('405 Method Not Allowed', 'request'));

  // only the cover has it in the address, a picture cannot send a header
  EnterCriticalSection(Lock);
  Right := Active and (Same(Request.Code, JoinCode) or
      ((Request.Method = 'GET') and (Request.Target = '/cover') and Same(Value(Request.Query, 'k'), JoinCode)));
  Host := IsHost(Request.Phone);
  LeaveCriticalSection(Lock);
  if not Right then
  begin
    Sleep(300); // nobody can try all codes
    Exit(Refuse('403 Forbidden', 'code'));
  end;

  if Request.Method = 'GET' then
  begin
    if Request.Target = '/cover' then
      Exit(AnswerCover(Value(Request.Query, 'id')));
    if Request.Target = '/api/songs' then
    begin
      EnterCriticalSection(Lock);
      Result := Json(SongsText);
      LeaveCriticalSection(Lock);
      Exit;
    end;
  end;
  if not IsPhoneId(Request.Phone) then
    Exit(Refuse('400 Bad Request', 'request'));
  if Request.Method = 'GET' then
  begin
    if Request.Target = '/api/state' then
      Exit(AnswerState(Request.Phone));
    if Request.Target = '/api/board' then
    begin
      EnterCriticalSection(Lock);
      if State.Board then
        Result := Json('{"version":' + Num(BoardVersion) + ',"board":' + BoardText + '}')
      else
        Result := Refuse('404 Not Found', 'request');
      LeaveCriticalSection(Lock);
      Exit;
    end;
    Exit(Refuse('404 Not Found', 'request'));
  end;

  Id := StrToIntDef(Value(Request.Body, 'id'), -1);
  if Request.Target = '/api/add' then
    Exit(Add(Request));
  if Request.Target = '/api/host' then
    Exit(BecomeHost(Request));
  if Request.Target = '/api/remove' then
  begin
    if Host then
      Host := QueueRemove(Id)
    else
      Host := QueueRemove(Id, Request.Phone);
    if Host then
      Exit(Json('{}'));
    Exit(Refuse('404 Not Found', 'gone'));
  end;

  if not Host then
    Exit(Refuse('403 Forbidden', 'host'));
  Result := Json('{}');
  if Request.Target = '/api/move' then
    QueueMove(Id, StrToIntDef(Value(Request.Body, 'place'), 1) - 1)
  else if Request.Target = '/api/fair' then
    QueueSetFair(Value(Request.Body, 'on') = '1')
  else if Request.Target = '/api/start' then
    Order(rcStart)
  else if Request.Target = '/api/wait' then
    Order(rcWait)
  else if Request.Target = '/api/skip' then
    Order(rcSkip)
  else if Request.Target = '/api/finale' then
    Order(rcFinale)
  else
    Result := Refuse('404 Not Found', 'request');
end;

{ connections }

procedure SendAll(Socket: THandle_; const S: RawByteString);
var
  Sent, N: integer;
begin
  Sent := 0;
  while Sent < Length(S) do
  begin
    N := fpSend(Socket, @S[Sent + 1], Min(Length(S) - Sent, 64 * 1024), {$IFDEF LINUX}MSG_NOSIGNAL{$ELSE}0{$ENDIF});
    if N <= 0 then
      Exit;
    Inc(Sent, N);
  end;
end;

// Problem: what to answer if the request cannot be used
function Receive(Socket: THandle_; out Request: TRequest; out Problem: TAnswer): boolean;
var
  Data, Head, Line, Name: RawByteString;
  Buffer: array[0..2047] of AnsiChar;
  Start: cardinal;
  N, P, BodyLength: integer;

  function More: boolean;
  begin
    N := fpRecv(Socket, @Buffer[0], SizeOf(Buffer), 0);
    Result := (N > 0) and (Ticks - Start < REQUEST_TIME);
    if Result then
    begin
      SetLength(Head, N);
      Move(Buffer[0], Head[1], N);
      Data := Data + Head;
    end;
  end;

  function NextLine: RawByteString;
  begin
    P := Pos(#13#10, Head);
    if P = 0 then
      P := Length(Head) + 1;
    Result := Copy(Head, 1, P - 1);
    Delete(Head, 1, P + 1);
  end;

begin
  Result := false;
  Problem := Refuse('400 Bad Request', 'request');
  Start := Ticks;
  Data := '';
  repeat
    if not More then
    begin
      Problem.Status := '';
      Exit;
    end;
    P := Pos(#13#10#13#10, Data);
  until (P > 0) or (Length(Data) > MAX_HEAD);
  if (P = 0) or (P > MAX_HEAD) then
  begin
    Problem := Refuse('431 Request Header Fields Too Large', 'request');
    Exit;
  end;
  Request.Body := Copy(Data, P + 4);
  Data := Copy(Data, 1, P - 1);
  Head := Data;

  Line := NextLine;
  P := Pos(' ', Line);
  Request.Method := Copy(Line, 1, P - 1);
  Delete(Line, 1, P);
  P := Pos(' HTTP/1.', Line);
  if (Request.Method = '') or (P = 0) then
    Exit;
  Request.Target := Copy(Line, 1, P - 1);
  Request.Query := '';
  P := Pos('?', Request.Target);
  if P > 0 then
  begin
    Request.Query := Copy(Request.Target, P + 1);
    SetLength(Request.Target, P - 1);
  end;

  Request.Code := '';
  Request.Phone := '';
  BodyLength := 0;
  while Head <> '' do
  begin
    Line := NextLine;
    P := Pos(':', Line);
    Name := LowerCase(Copy(Line, 1, P - 1));
    Line := Trim(Copy(Line, P + 1));
    if Name = 'x-code' then
      Request.Code := Line
    else if Name = 'x-phone' then
      Request.Phone := Line
    else if Name = 'content-length' then
      BodyLength := StrToIntDef(Line, -1)
    else if Name = 'transfer-encoding' then
      Exit;
  end;
  if BodyLength < 0 then
    Exit;
  if BodyLength > MAX_BODY then
  begin
    Problem := Refuse('413 Content Too Large', 'request');
    Exit;
  end;
  Data := Request.Body;
  while Length(Data) < BodyLength do
    if not More then
    begin
      Problem.Status := '';
      Exit;
    end;
  Request.Body := Copy(Data, 1, BodyLength);
  Result := true;
end;

function ConnectionMain(Data: Pointer): PtrInt;
var
  Socket: THandle_;
  Request: TRequest;
  Reply: TAnswer;
  Rest: array[0..255] of byte;
  Rounds: integer;
begin
  Result := 0;
  Socket := THandle_(PtrUInt(Data));
  try
    try
      // as for the covers: the JPEG decoder of macOS needs it
      DisableFloatingPointExceptions;
      if Receive(Socket, Request, Reply) then
        Reply := Handle(Request);
      if Reply.Status <> '' then
      begin
        SendAll(Socket, 'HTTP/1.1 ' + Reply.Status + #13#10 +
            'Content-Type: ' + Reply.Kind + #13#10 +
            'Content-Length: ' + Num(Length(Reply.Body)) + #13#10 + Reply.Extra +
            'Connection: close'#13#10 +
            'X-Content-Type-Options: nosniff'#13#10 +
            'X-Frame-Options: DENY'#13#10 +
            'Referrer-Policy: no-referrer'#13#10 +
            'Content-Security-Policy: default-src ''none''; style-src ''unsafe-inline''; script-src ''unsafe-inline''; ' +
            'img-src ''self'' data:; connect-src ''self''; base-uri ''none''; form-action ''none'''#13#10#13#10);
        SendAll(Socket, Reply.Body);
        // closing with unread data would cut off the answer
        fpShutdown(Socket, 1);
        Rounds := 0;
        while (Rounds < 64) and (fpRecv(Socket, @Rest[0], SizeOf(Rest), 0) > 0) do
          Inc(Rounds);
      end;
    except
      // whatever somebody sends, the game goes on
    end;
  finally
    CloseSocket(Socket);
    InterlockedDecrement(Connections);
  end;
end;

procedure SetTimes(Socket: THandle_);
var
  {$IFDEF MSWINDOWS}
  Time: DWORD;
  {$ELSE}
  Time: TTimeVal;
  {$ENDIF}
  {$IFDEF DARWIN}
  One: cint;
  {$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  Time := RECEIVE_TIME;
  {$ELSE}
  Time.tv_sec := RECEIVE_TIME div 1000;
  Time.tv_usec := 0;
  {$ENDIF}
  fpSetSockOpt(Socket, SOL_SOCKET, SO_RCVTIMEO, @Time, SizeOf(Time));
  fpSetSockOpt(Socket, SOL_SOCKET, SO_SNDTIMEO, @Time, SizeOf(Time));
  {$IFDEF DARWIN}
  // a phone that is gone must not end the game with a signal
  One := 1;
  fpSetSockOpt(Socket, SOL_SOCKET, $1022 {SO_NOSIGPIPE}, @One, SizeOf(One));
  {$ENDIF}
end;

function AcceptMain(Data: Pointer): PtrInt;
var
  Own: integer;
  Server, Socket: THandle_;
  Running: boolean;
begin
  Result := 0;
  Own := PtrInt(Data);
  EnterCriticalSection(Lock);
  Server := Listener;
  LeaveCriticalSection(Lock);
  repeat
    Socket := fpAccept(Server, nil, nil);
    EnterCriticalSection(Lock);
    Running := Active and (Session = Own);
    LeaveCriticalSection(Lock);
    if Socket = THandle_(-1) then
    begin
      if Running then
        Sleep(50);
      Continue;
    end;
    if not Running or (InterlockedIncrement(Connections) > MAX_CONNECTIONS) then
    begin
      if Running then
        InterlockedDecrement(Connections);
      CloseSocket(Socket);
      Continue;
    end;
    SetTimes(Socket);
    if BeginThread(ConnectionMain, Pointer(PtrUInt(Socket))) = TThreadID(0) then
    begin
      InterlockedDecrement(Connections);
      CloseSocket(Socket);
    end;
  until not Running;
  CloseSocket(Server);
end;

{ Main thread }

function RemoteStart(const Address: UTF8String; Port: integer; const Page: RawByteString;
    const Code, Pin: UTF8String): boolean;
var
  Addr: TInetSockAddr;
  Try_: integer;
  Socket: THandle_;
  {$IFNDEF MSWINDOWS}
  One: cint;
  {$ENDIF}
begin
  if Active then
    Exit(true);
  Result := false;
  Socket := fpSocket(AF_INET, SOCK_STREAM, 0);
  if Socket = THandle_(-1) then
    Exit;
  {$IFNDEF MSWINDOWS}
  // otherwise the port cannot be used again for a minute. On Windows it means something else
  One := 1;
  fpSetSockOpt(Socket, SOL_SOCKET, SO_REUSEADDR, @One, SizeOf(One));
  {$ENDIF}
  FillChar(Addr, SizeOf(Addr), 0);
  Addr.sin_family := AF_INET;
  if Address = '' then
    Addr.sin_addr.s_addr := 0
  else
    Addr.sin_addr := StrToNetAddr(Address);
  for Try_ := 0 to 9 do
  begin
    Addr.sin_port := htons(Port + Try_);
    Result := fpBind(Socket, @Addr, SizeOf(Addr)) = 0;
    if Result then
    begin
      ListenPort := Port + Try_;
      Break;
    end;
  end;
  Result := Result and (fpListen(Socket, 32) = 0);
  if not Result then
  begin
    CloseSocket(Socket);
    Exit;
  end;
  EnterCriticalSection(Lock);
  URemote.Page := Page;
  JoinCode := Code;
  HostPin := Pin;
  Listener := Socket;
  Command := rcNone;
  Active := true;
  Inc(Session);
  LeaveCriticalSection(Lock);
  if BeginThread(AcceptMain, Pointer(PtrInt(Session))) = TThreadID(0) then
  begin
    Active := false;
    CloseSocket(Socket);
    Exit(false);
  end;
  Log.LogStatus('Phones can connect at port ' + IntToStr(ListenPort), 'RemoteStart');
end;

procedure RemoteStop;
var
  Addr: TInetSockAddr;
  Len: TSockLen;
  Socket: THandle_;
begin
  if not Active then
    Exit;
  EnterCriticalSection(Lock);
  Active := false;
  LeaveCriticalSection(Lock);
  // wakes up the thread that waits for connections
  Len := SizeOf(Addr);
  if fpGetSockName(Listener, @Addr, @Len) = 0 then
  begin
    if Addr.sin_addr.s_addr = 0 then
      Addr.sin_addr := StrToNetAddr('127.0.0.1');
    Socket := fpSocket(AF_INET, SOCK_STREAM, 0);
    if Socket <> THandle_(-1) then
    begin
      fpConnect(Socket, @Addr, SizeOf(Addr));
      CloseSocket(Socket);
    end;
  end;
end;

function RemoteActive: boolean;
begin
  Result := Active;
end;

function RemotePort: integer;
begin
  Result := ListenPort;
end;

procedure RemoteSetCode(const Code, Pin: UTF8String);
begin
  EnterCriticalSection(Lock);
  JoinCode := Code;
  HostPin := Pin;
  SetLength(Hosts, 0);
  SetLength(Seen, 0);
  LeaveCriticalSection(Lock);
end;

procedure Sort(var List: array of TServedSong; First, Last: integer);
var
  I, J: integer;
  Middle: string[12];
  Help: TServedSong;
begin
  I := First;
  J := Last;
  if First >= Last then
    Exit;
  Middle := List[(First + Last) div 2].Id;
  repeat
    while List[I].Id < Middle do
      Inc(I);
    while List[J].Id > Middle do
      Dec(J);
    if I <= J then
    begin
      Help := List[I];
      List[I] := List[J];
      List[J] := Help;
      Inc(I);
      Dec(J);
    end;
  until I > J;
  Sort(List, First, J);
  Sort(List, I, Last);
end;

procedure RemoteSetSongs(const Songs: TRemoteSongs);
var
  List: array of TServedSong;
  S: UTF8String;
  Part: UTF8String;
  I, N: integer;
begin
  SetLength(List, Length(Songs));
  S := '';
  N := 0;
    for I := 0 to High(Songs) do
    begin
      List[I].Id := SongId(Songs[I].Key);
      List[I].Song := Songs[I];
      List[I].HasThumbnail := false;
      with Songs[I] do
        Part := '["' + List[I].Id + '",' + Quote(Artist) + ',' + Quote(Title) + ',' + Num(Year) + ',' + Num(Seconds) +
            ',' + Num(Stars) + ',' + Num(Ord(Duet)) + ',' + Num(Ord(Cover <> '')) + ',' + Quote(Genre) + '],';
      // grows in large steps, there can be thousands of songs
      if N + Length(Part) > Length(S) then
        SetLength(S, (N + Length(Part)) * 2);
      Move(Part[1], S[N + 1], Length(Part));
      Inc(N, Length(Part));
    end;
  SetLength(S, Max(0, N - 1));
  Sort(List, 0, High(List));

  EnterCriticalSection(Lock);
  SetLength(URemote.Songs, Length(List));
  for I := 0 to High(List) do
    URemote.Songs[I] := List[I];
  Thumbnails := 0;
  Inc(SongsVersion);
  SongsText := '{"version":' + Num(SongsVersion) + ',"songs":[' + S + ']}';
  LeaveCriticalSection(Lock);
end;

procedure RemoteSetBoard(const Json_: UTF8String);
begin
  EnterCriticalSection(Lock);
  BoardText := Json_;
  Inc(BoardVersion);
  LeaveCriticalSection(Lock);
end;

procedure RemoteSetState(const State: TRemoteState);
begin
  EnterCriticalSection(Lock);
  URemote.State := State;
  LeaveCriticalSection(Lock);
end;

function RemoteTakeCommand: TRemoteCommand;
begin
  EnterCriticalSection(Lock);
  Result := Command;
  Command := rcNone;
  LeaveCriticalSection(Lock);
end;

function RemotePhones: integer;
var
  I: integer;
begin
  EnterCriticalSection(Lock);
  Result := 0;
  for I := High(Seen) downto 0 do
    if Ticks - Seen[I].Time < PHONE_TIME then
      Inc(Result)
    else
    begin
      Seen[I] := Seen[High(Seen)];
      SetLength(Seen, Length(Seen) - 1);
    end;
  LeaveCriticalSection(Lock);
end;

{ address }

{$IFDEF MSWINDOWS}

type
  PAdapterInfo = ^TAdapterInfo;
  TAddrString = record
    Next:    Pointer;
    Address: array[0..15] of AnsiChar;
    Mask:    array[0..15] of AnsiChar;
    Context: DWORD;
  end;
  TAdapterInfo = record
    Next:          PAdapterInfo;
    ComboIndex:    DWORD;
    AdapterName:   array[0..259] of AnsiChar;
    Description:   array[0..131] of AnsiChar;
    AddressLength: UINT;
    HardwareAddr:  array[0..7] of byte;
    Index:         DWORD;
    Kind:          UINT;
    DhcpEnabled:   UINT;
    CurrentIp:     Pointer;
    IpList:        TAddrString;
    GatewayList:   TAddrString;
    DhcpServer:    TAddrString;
    HaveWins:      BOOL;
    PrimaryWins:   TAddrString;
    SecondaryWins: TAddrString;
    Obtained:      Int64;
    Expires:       Int64;
  end;

function GetAdaptersInfo(Info: PAdapterInfo; var Size: ULONG): DWORD; stdcall; external 'iphlpapi.dll';

// network cards with a router. The tunnel of a VPN is none of these
function LocalAddress: UTF8String;
var
  Size: ULONG;
  Data: array of byte;
  Info: PAdapterInfo;
begin
  Result := '';
  Size := 0;
  GetAdaptersInfo(nil, Size);
  if Size = 0 then
    Exit;
  SetLength(Data, Size + 2048);
  Size := Length(Data);
  if GetAdaptersInfo(@Data[0], Size) <> 0 then
    Exit;
  Info := @Data[0];
  while Info <> nil do
  begin
    // 6: cable, 71: Wi-Fi
    if ((Info.Kind = 6) or (Info.Kind = 71)) and (Info.IpList.Address[0] <> #0) and (Info.IpList.Address <> '0.0.0.0') and
        (Info.GatewayList.Address[0] <> #0) and (Info.GatewayList.Address <> '0.0.0.0') then
      Exit(Info.IpList.Address);
    Info := Info.Next;
  end;
end;

{$ELSE}

type
  PIfAddrs = ^TIfAddrs;
  TIfAddrs = record
    Next:    PIfAddrs;
    Name:    PAnsiChar;
    Flags:   cuint;
    Addr:    PSockAddr;
    Mask:    PSockAddr;
    Dest:    PSockAddr;
    Data:    Pointer;
  end;

function getifaddrs(out First: PIfAddrs): cint; cdecl; external 'c';
procedure freeifaddrs(First: PIfAddrs); cdecl; external 'c';

function LocalAddress: UTF8String;
const
  IFF_UP = 1;
  IFF_LOOPBACK = 8;
  IFF_POINTOPOINT = 16;
var
  First, One: PIfAddrs;
  S: UTF8String;
begin
  Result := '';
  if getifaddrs(First) <> 0 then
    Exit;
  One := First;
  while One <> nil do
  begin
    if (One.Addr <> nil) and (One.Addr.sa_family = AF_INET) and (One.Flags and IFF_UP <> 0) and
        (One.Flags and (IFF_LOOPBACK or IFF_POINTOPOINT) = 0) then
    begin
      S := NetAddrToStr(PInetSockAddr(One.Addr).sin_addr);
      // en: Wi-Fi and cable, others are bridges to virtual machines
      if (Copy(S, 1, 8) <> '169.254.') and ((Result = '') or (Copy(One.Name, 1, 2) = 'en')) then
        if (Result = '') or (Copy(One.Name, 1, 3) = 'en0') then
          Result := S;
    end;
    One := One.Next;
  end;
  freeifaddrs(First);
end;

{$ENDIF}

initialization
  InitCriticalSection(Lock);
  InitCriticalSection(PictureLock);
  // both are never freed, a phone can still be connected at the end

end.
