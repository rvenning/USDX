// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * Leads through an evening with the queue (UQueue): what comes after a song, who
 * takes which microphone and the notices in the corner. Only the main thread.
 *}
unit UQueueHost;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UMenu,
  UQueue,
  USingers,
  USong;

// the queue is part of the song grid, parties have their own order
function  QueueAllowed: boolean;
// the screen after the scores: the next song or the song selection
function  AfterSong: PMenu;

procedure QueueHostStart; // once, all screens exist
procedure QueueHostStop;
procedure QueueHostTick;  // every frame
procedure QueueHostInput; // somebody uses the keyboard, mouse or controller
procedure DrawQueueNotice;
procedure ShowQueueNotice(const Title, Detail: UTF8String);

function  SongKey(Song: TSong): UTF8String;
function  FindSongByKey(const Key: UTF8String): integer; // index of CatSongs.Song, -1: not there any more
// number of microphones that are set up, without any all places can be used
function  QueueSingerLimit: integer;
// who gets which microphone
procedure QueueSeats(const Item: TQueueItem; IsDuet: boolean; out CountIndex: integer; out Places: array of TSinger);
// takes the song out of the queue and starts it
procedure QueueSing(Id: integer);

{ phones }

// returns false if it was not possible
function  PhonesTurnOn: boolean;
procedure PhonesTurnOff;
procedure PhonesNewCode;
function  PhonesAddress(WithCode: boolean): UTF8String; // empty: no network
function  PhonesCode: UTF8String;
function  PhonesPin: UTF8String;  // for the host
function  QueueNoticeOn: boolean; // while somebody sings
procedure SetQueueNotice(Value: boolean);
// with the white border it needs
procedure DrawPhonesQr(X, Y, Size, Alpha: single);

implementation

uses
  Classes,
  IniFiles,
  Math,
  sdl2,
  SysUtils,
  UCommon,
  UDisplay,
  UGraphic,
  UIni,
  ULanguage,
  ULog,
  UMusic,
  UNote,
  UParty,
  UPath,
  UPathUtils,
  UQrCode,
  URecord,
  URemote,
  URenderer,
  UScreenSongBoard,
  UScreenSongSingers,
  USongs,
  USongTraits,
  UStage,
  UUnicodeUtils;

const
  NOTICE_SECONDS = 6;
  // the scores stay this long if nobody does anything
  SCORE_SECONDS = 15;
  HIGHSCORE_SECONDS = 7;
  SECTION = 'Remote';
  // without letters and digits that look the same
  CODE_LETTERS = 'abcdefghjkmnpqrstuvwxyz23456789';

var
  LastInput:   cardinal = 0;
  LastScreen:  PMenu = nil;
  LastSave:    cardinal = 0;
  AutoLeft:    integer = -1; // seconds until the next screen, -1: waits for a key
  NoticeTitle, NoticeDetail: UTF8String;
  NoticeStart: double = -100;
  NoticeOn:    boolean = true;
  // phones
  Code, Pin, BindTo: UTF8String;
  Port:        integer = REMOTE_PORT;
  Own:         UTF8String;  // address of this computer
  OwnTime:     cardinal = 0;
  Qr:          TQrCode;
  QrText:      UTF8String;
  StateTime:   cardinal = 0;
  SongsCount:  integer = -1; // what the phones know
  SongsFirst, SongsLast: TSong;
  BoardKnown:  boolean = false;
  BoardAwards: boolean = false;

function QueueAllowed: boolean;
begin
  Result := SongMenuIsGrid and not Party.bPartyGame;
end;

function AfterSong: PMenu;
begin
  if QueueAllowed and (ScreenSong.Mode = smNormal) and ((QueueCount > 0) or ScreenNext.CanWait) then
    Result := @ScreenNext
  else
    Result := @ScreenSong;
end;

function SongKey(Song: TSong): UTF8String;
begin
  Result := '';
  if not Song.Main and Assigned(Song.Path) and Assigned(Song.FileName) then
    Result := Song.Path.Append(Song.FileName).ToUTF8;
end;

function FindSongByKey(const Key: UTF8String): integer;
var
  I: integer;
begin
  if Key <> '' then
    for I := 0 to High(CatSongs.Song) do
      if SongKey(CatSongs.Song[I]) = Key then
        Exit(I);
  Result := -1;
end;

function QueueSingerLimit: integer;
var
  HasMic: TBooleanDynArray;
begin
  AudioInputProcessor.CheckPlayersConfig(MAX_QUEUE_SINGERS, HasMic);
  Result := 0;
  while (Result <= High(HasMic)) and HasMic[Result] do
    Inc(Result);
  if Result = 0 then
    Result := MAX_QUEUE_SINGERS;
end;

procedure QueueSeats(const Item: TQueueItem; IsDuet: boolean; out CountIndex: integer; out Places: array of TSinger);
var
  I, J, Count: integer;
  Taken: array[0..MAX_QUEUE_SINGERS - 1] of boolean;
  Waiting: TQueueNames;

  procedure Put(Place: integer; const Name: UTF8String);
  var
    Known: integer;
  begin
    Known := SingerFind(Name);
    if Known >= 0 then
      Places[Place] := SingerAt(Known)
    else
    begin
      Places[Place].Name := Name;
      Places[Place].Avatar := '';
      Places[Place].Level := 1;
    end;
    Taken[Place] := true;
  end;

begin
  CountIndex := EnsureRange(Ini.Players, 0, High(IPlayersVals));
  if Length(Item.Singers) > 0 then
  begin
    CountIndex := 0;
    while (CountIndex < High(IPlayersVals)) and (IPlayersVals[CountIndex] < Length(Item.Singers)) do
      Inc(CountIndex);
  end;
  Count := IPlayersVals[CountIndex];
  for I := 0 to High(Taken) do
    Taken[I] := false;
  // those who stay keep the microphone. In a duet the first one sings the first part
  SetLength(Waiting, 0);
  for I := 0 to High(Item.Singers) do
  begin
    J := 0;
    if IsDuet then
      J := Count
    else
      while (J < Count) and (Taken[J] or (UTF8CompareText(Ini.Name[J], Item.Singers[I]) <> 0)) do
        Inc(J);
    if J < Count then
      Put(J, Item.Singers[I])
    else
    begin
      SetLength(Waiting, Length(Waiting) + 1);
      Waiting[High(Waiting)] := Item.Singers[I];
    end;
  end;
  J := 0;
  for I := 0 to Count - 1 do
    if not Taken[I] then
      if J <= High(Waiting) then
      begin
        Put(I, Waiting[J]);
        Inc(J);
      end
      else if Length(Item.Singers) = 0 then
      begin
        // nobody was chosen: as it is
        Places[I].Name := Ini.Name[I];
        Places[I].Avatar := Ini.PlayerAvatar[I];
        Places[I].Level := EnsureRange(Ini.PlayerLevel[I], 0, High(IDifficulty));
      end
      else
      begin
        Places[I].Name := 'Player' + IntToStr(I + 1);
        Places[I].Avatar := '';
        Places[I].Level := 1;
      end;
end;

procedure QueueSing(Id: integer);
var
  Items: TQueueItems;
  Item: TQueueItem;
  I, Index, CountIndex: integer;
  Places: array[0..MAX_QUEUE_SINGERS - 1] of TSinger;
  Same: boolean;
begin
  Items := QueueItems;
  Index := -1;
  for I := 0 to High(Items) do
    if Items[I].Id = Id then
      Index := FindSongByKey(Items[I].Key);
  if Index < 0 then
  begin
    QueueRemove(Id);
    Exit;
  end;
  if not QueueTake(Id, Item) then
    Exit;

  QueueSeats(Item, CatSongs.Song[Index].isDuet, CountIndex, Places);
  Same := CountIndex = Ini.Players;
  for I := 0 to IPlayersVals[CountIndex] - 1 do
  begin
    SingerRemember(Places[I].Name, Places[I].Avatar, Places[I].Level);
    Same := Same and (Places[I].Name = Ini.Name[I]) and (Places[I].Avatar = Ini.PlayerAvatar[I]) and
        (Places[I].Level = Ini.PlayerLevel[I]);
  end;
  SingersSave;
  if Same then
    ScreenName.LoadPlayersFromIni(false)
  else
    PutSingers(CountIndex, Places);

  AudioPlayback.Stop;
  SetLength(PlaylistMedley.Song, 0);
  ScreenSong.MakeMedley := false;
  ScreenSong.Mode := smNormal;
  ScreenSong.DuetChange := false;
  ScreenSong.RapToFreestyle := false;
  CatSongs.Selected := Index;
  Display.FadeTo(@ScreenSing);
end;

function PopupVisible: boolean;
begin
  Result := ScreenPopupError.Visible or ScreenPopupInfo.Visible or ScreenPopupCheck.Visible or
      ScreenPopupInsertUser.Visible or ScreenPopupSendScore.Visible or ScreenPopupScoreDownload.Visible or
      ScreenPopupHelp.Visible;
end;

{ phones }

procedure WriteSettings;
var
  IniFile: TIniFile;
begin
  try
    IniFile := TIniFile.Create(Ini.Filename.ToNative);
    try
      IniFile.WriteBool(SECTION, 'Enabled', RemoteActive);
      IniFile.WriteBool(SECTION, 'Notice', NoticeOn);
      IniFile.WriteString(SECTION, 'Code', Code);
      IniFile.WriteString(SECTION, 'HostPin', Pin);
    finally
      IniFile.Free;
    end;
  except
    on E: Exception do
      Log.LogError('The settings of the phones could not be saved: ' + E.Message, 'UQueueHost');
  end;
end;

function ReadPage: RawByteString;
var
  Stream: TBinaryFileStream;
begin
  Stream := TBinaryFileStream.Create(ResourcesPath.Append('phone.html'), fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, Stream.Size);
    if Result <> '' then
      Stream.ReadBuffer(Result[1], Length(Result));
  finally
    Stream.Free;
  end;
end;

// the songs do not change often
procedure PublishSongs;
var
  List: TRemoteSongs;
  I, N: integer;
begin
  N := Length(CatSongs.Song);
  if (N = SongsCount) and ((N = 0) or ((CatSongs.Song[0] = SongsFirst) and (CatSongs.Song[N - 1] = SongsLast))) then
    Exit;
  SongsCount := N;
  if N > 0 then
  begin
    SongsFirst := CatSongs.Song[0];
    SongsLast := CatSongs.Song[N - 1];
  end;
  SetLength(List, N);
  N := 0;
  for I := 0 to High(CatSongs.Song) do
    with CatSongs.Song[I] do
    begin
      if Main then
        Continue;
      List[N].Key := SongKey(CatSongs.Song[I]);
      List[N].Artist := Artist;
      List[N].Title := Title;
      List[N].Genre := Genre;
      List[N].Year := Year;
      List[N].Seconds := Seconds;
      List[N].Duet := isDuet;
      List[N].Stars := 0;
      if Difficulty > 0 then
        List[N].Stars := DifficultyStars(Difficulty);
      List[N].Cover := '';
      if Cover.IsSet then
        List[N].Cover := Path.Append(Cover).ToUTF8;
      Inc(N);
    end;
  SetLength(List, N);
  RemoteSetSongs(List);
end;

// a screen that can be left for the finale
function FinaleScreen: boolean;
var
  Screen: PMenu;
begin
  Screen := Display.CurrentScreen;
  Result := (Screen = @ScreenSong) or (Screen = @ScreenMain) or (Screen = @ScreenNext) or (Screen = @ScreenScore) or
      (Screen = @ScreenHighScores);
end;

procedure PublishState;
var
  State: TRemoteState;
  Item: TQueueItem;
  I: integer;
  Board: UTF8String;

  procedure AddPerson(const Name: UTF8String);
  var
    K: integer;
  begin
    for K := 0 to High(State.People) do
      if UTF8CompareText(State.People[K], Name) = 0 then
        Exit;
    SetLength(State.People, Length(State.People) + 1);
    State.People[High(State.People)] := Name;
  end;

begin
  State.Title := '';
  State.Artist := '';
  SetLength(State.Singers, 0);
  SetLength(State.People, 0);
  State.Singing := Display.CurrentScreen = @ScreenSing;
  State.NextIn := -2;
  State.Limit := QueueSingerLimit;
  State.Allowed := QueueAllowed;
  State.Board := QueueAllowed and (Ini.ShowScores > 0);
  State.Finale := 0;
  State.CanFinish := false;
  if State.Board then
  begin
    if Display.CurrentScreen = @ScreenFinale then
      State.Finale := IfThen(ScreenFinale.PlacesShown, 2, 1);
    // the awards stay until the next song
    if Display.CurrentScreen = @ScreenFinale then
      BoardAwards := State.Finale = 2
    else if State.Singing then
      BoardAwards := false;
    // not while somebody sings, the scores are the same until the end
    if not State.Singing or not BoardKnown then
    begin
      Board := BoardForPhones(BoardAwards, not BoardKnown);
      if Board <> '' then
        RemoteSetBoard(Board);
      BoardKnown := true;
    end;
    State.CanFinish := FinaleScreen and BoardHasEvening;
  end;
  if State.Singing and Assigned(CurrentSong) then
  begin
    State.Title := CurrentSong.Title;
    State.Artist := CurrentSong.Artist;
    for I := 0 to IPlayersVals[Ini.Players] - 1 do
      if not IsPlaceholderName(Ini.Name[I]) then
      begin
        SetLength(State.Singers, Length(State.Singers) + 1);
        State.Singers[High(State.Singers)] := Ini.Name[I];
      end;
  end
  else if (Display.CurrentScreen = @ScreenNext) and QueueFirst(Item) then
    State.NextIn := ScreenNext.SecondsLeft;
  for I := 0 to SingerCount - 1 do
    AddPerson(SingerAt(I).Name);
  RemoteSetState(State);
end;

function PhonesTurnOn: boolean;
var
  Html: RawByteString;
begin
  Result := RemoteActive;
  if Result then
    Exit;
  try
    if Code = '' then
      PhonesNewCode;
    Html := ReadPage;
    SongsCount := -1;
    BoardKnown := false;
    PublishSongs;
    PublishState;
    Result := RemoteStart(BindTo, Port, Html, Code, Pin);
  except
    on E: Exception do
      Log.LogError(E.Message, 'PhonesTurnOn');
  end;
  if Result then
    WriteSettings
  else
    Log.LogError('The phone page could not be started', 'PhonesTurnOn');
end;

procedure PhonesTurnOff;
begin
  RemoteStop;
  WriteSettings;
end;

procedure PhonesNewCode;
begin
  Code := RandomText(6, CODE_LETTERS);
  Pin := RandomText(6, '0123456789');
  RemoteSetCode(Code, Pin);
  WriteSettings;
end;

function PhonesCode: UTF8String;
begin
  Result := Code;
end;

function PhonesPin: UTF8String;
begin
  Result := Pin;
end;

function PhonesAddress(WithCode: boolean): UTF8String;
begin
  // the network can change, for example after the computer was asleep
  if (Own = '') or (SDL_GetTicks - OwnTime > 5000) then
  begin
    OwnTime := SDL_GetTicks;
    if BindTo <> '' then
      Own := BindTo
    else
      Own := LocalAddress;
  end;
  if Own = '' then
    Exit('');
  Result := 'http://' + Own + ':' + IntToStr(RemotePort);
  if WithCode then
    Result := Result + '/#' + Code;
end;

function QueueNoticeOn: boolean;
begin
  Result := NoticeOn;
end;

procedure SetQueueNotice(Value: boolean);
begin
  NoticeOn := Value;
  WriteSettings;
end;

procedure DrawPhonesQr(X, Y, Size, Alpha: single);
var
  Text: UTF8String;
  Row, Column, Start: integer;
  Cell, W: single;
begin
  Text := PhonesAddress(true);
  if Text = '' then
    Exit;
  if Text <> QrText then
  begin
    QrText := Text;
    Qr := MakeQrCode(Text);
  end;
  if Qr.Size = 0 then
    Exit;
  StageRect(X, Y, StageW(Size), Size, 8, STAGE_WHITE, Alpha);
  Cell := Size / (Qr.Size + 6);
  W := StageW(Cell);
  for Row := 0 to Qr.Size - 1 do
  begin
    Column := 0;
    while Column < Qr.Size do
    begin
      Start := Column;
      while (Column < Qr.Size) and Qr.Dark[Row, Column] do
        Inc(Column);
      // a little higher, so there are no gaps between the rows
      if Column > Start then
        StageRect(X + (3 + Start) * W, Y + (3 + Row) * Cell, (Column - Start) * W, Cell * 1.04, 0, STAGE_BLACK, Alpha)
      else
        Inc(Column);
    end;
  end;
end;

// what the host wants to do from the phone
procedure RunCommand(Command: TRemoteCommand);
var
  Screen: PMenu;
  Item: TQueueItem;
begin
  Screen := Display.CurrentScreen;
  if (Command = rcNone) or Assigned(Display.NextScreen) or PopupVisible or not QueueAllowed then
    Exit;
  case Command of
    rcStart:
      if Screen = @ScreenNext then
        ScreenNext.Start
      else if (Screen = @ScreenScore) or (Screen = @ScreenHighScores) then
        Screen^.ParseInput(SDLK_RETURN, 0, true)
      else if ((Screen = @ScreenSong) or (Screen = @ScreenMain) or (Screen = @ScreenFinale)) and (QueueCount > 0) then
      begin
        if Screen = @ScreenSong then
          ScreenSong.StopMusicPreview;
        ScreenSong.Mode := smNormal;
        Display.FadeTo(@ScreenNext);
      end;
    rcFinale:
      if Screen = @ScreenFinale then
        Screen^.ParseInput(SDLK_RETURN, 0, true)
      else if FinaleScreen and (Ini.ShowScores > 0) then
      begin
        if Screen = @ScreenSong then
          ScreenSong.StopMusicPreview;
        ScreenFinale.Open;
      end;
    rcWait:
      if Screen = @ScreenNext then
        ScreenNext.ToggleWait;
    rcSkip:
      if Screen = @ScreenSing then
        Screen^.ParseInput(SDLK_ESCAPE, 0, true)
      else if (Screen = @ScreenNext) and QueueFirst(Item) then
        QueueRemove(Item.Id);
  end;
end;

procedure QueueHostStart;
var
  IniFile: TIniFile;
  Wanted: boolean;
begin
  QueueLoad;
  IniFile := TIniFile.Create(Ini.Filename.ToNative);
  try
    Wanted := IniFile.ReadBool(SECTION, 'Enabled', false);
    NoticeOn := IniFile.ReadBool(SECTION, 'Notice', true);
    Code := IniFile.ReadString(SECTION, 'Code', '');
    Pin := IniFile.ReadString(SECTION, 'HostPin', '');
    Port := EnsureRange(IniFile.ReadInteger(SECTION, 'Port', REMOTE_PORT), 1024, 65000);
    // only this address, for example 127.0.0.1 for tests. Empty: the home network
    BindTo := IniFile.ReadString(SECTION, 'Address', '');
  finally
    IniFile.Free;
  end;
  if (Length(Code) < 6) or (Length(Pin) < 6) then
    Code := '';
  if Wanted then
    PhonesTurnOn;
end;

procedure QueueHostStop;
begin
  RemoteStop;
  QueueSaveIfChanged;
end;

procedure QueueHostInput;
begin
  LastInput := SDL_GetTicks;
end;

procedure ShowQueueNotice(const Title, Detail: UTF8String);
begin
  NoticeTitle := Title;
  NoticeDetail := Detail;
  NoticeStart := StageTime;
end;

// goes on from the scores to the next song without anybody at the keyboard
procedure GoOn;
var
  Time, Wait: cardinal;
begin
  AutoLeft := -1;
  Wait := 0;
  if (Display.CurrentScreen = @ScreenScore) and ScreenScore.Finished then
    Wait := SCORE_SECONDS * 1000
  else if Display.CurrentScreen = @ScreenHighScores then
    Wait := HIGHSCORE_SECONDS * 1000;
  if (Wait = 0) or Assigned(Display.NextScreen) or PopupVisible or (QueueCount = 0) or (AfterSong <> @ScreenNext) then
  begin
    if (Display.CurrentScreen = @ScreenScore) and not ScreenScore.Finished then
      LastInput := SDL_GetTicks; // the time starts when all points are counted
    Exit;
  end;
  Time := SDL_GetTicks - LastInput;
  if Time < Wait then
    AutoLeft := (Wait - Time + 999) div 1000
  else
    Display.CurrentScreen^.ParseInput(SDLK_ESCAPE, 0, true);
end;

procedure QueueHostTick;
var
  Item: TQueueItem;
  Place: integer;
begin
  if (Display = nil) or (ScreenNext = nil) or (ScreenSong = nil) then
    Exit;
  if Display.CurrentScreen <> LastScreen then
  begin
    LastScreen := Display.CurrentScreen;
    LastInput := SDL_GetTicks;
  end;
  if SDL_GetTicks - LastSave > 1000 then
  begin
    LastSave := SDL_GetTicks;
    // not while somebody sings, writing can take a moment
    if Display.CurrentScreen <> @ScreenSing then
      QueueSaveIfChanged;
  end;
  if QueueTakeNews(Item, Place) then
    ShowQueueNotice(Item.Title, Format(Language.Translate('QUEUE_NOTICE'), [QueueNames(Item.Singers), Place + 1]));
  if RemoteActive and (SDL_GetTicks - StateTime > 500) then
  begin
    StateTime := SDL_GetTicks;
    PublishSongs;
    PublishState;
  end;
  RunCommand(RemoteTakeCommand);
  GoOn;
  if (Display.CurrentScreen = @ScreenNext) and not Assigned(Display.NextScreen) and not PopupVisible then
    ScreenNext.Tick;
end;

{ drawing }

procedure Card(X, Y, W, H, A: single);
begin
  StageShadow(X, Y + 3, W, H, 20, STAGE_BLACK, 0.5 * A);
  StageRect(X, Y, W, H, 9, STAGE_PANEL, 0.95 * A);
  StageRect(X, Y, StageW(4), H, 2, STAGE_TEAL, A);
end;

// with more than two singers the scores are at the top, in duets lyrics. Only a narrow line is free above them
procedure DrawNarrowNotice;
const
  H = 17;
var
  A, T, W, TitleW, NamesW: single;
begin
  T := StageTime - NoticeStart;
  A := EaseOut(Clamp01(T * 4)) * Clamp01((NOTICE_SECONDS - T) * 3);
  TitleW := Min(StageTextWidth(13, NoticeTitle, true), 180);
  NamesW := Min(StageTextWidth(13, NoticeDetail), 260);
  W := TitleW + NamesW + StageW(30);
  StageRect(788 - W, 0, W, H, 4, STAGE_PANEL, 0.95 * A);
  StageRect(788 - W, 0, StageW(4), H, 1, STAGE_TEAL, A);
  StageText(788 - W + StageW(11), -0.5, 13, NoticeTitle, STAGE_WHITE, A, taLeft, true, TitleW + 1);
  StageText(788 - StageW(9), -0.5, 13, NoticeDetail, STAGE_TEXT, 0.85 * A, taRight, false, NamesW + 1);
end;

procedure DrawQueueNotice;
const
  Y = 12;
  H = 44;
var
  T, A, X, W: single;
  Item: TQueueItem;
  S: UTF8String;
  Depth: boolean;
  OldZ: single;
begin
  T := StageTime - NoticeStart;
  if (T > NOTICE_SECONDS) and (AutoLeft < 0) then
    Exit;
  if not NoticeOn and (Display.CurrentScreen = @ScreenSing) then
    Exit;
  Renderer.ClearFrameBuffer(CLEAR_DEPTH);
  Depth := Renderer.DepthTest;
  OldZ := StageZ;
  StageZ := 0;
  Renderer.DepthTest := false;
  Renderer.Blend := true;
  if (T <= NOTICE_SECONDS) and (Display.CurrentScreen = @ScreenSing) and
      ((PlayersPlay > 2) or CurrentSong.isDuet) then
    DrawNarrowNotice
  else if T <= NOTICE_SECONDS then
  begin
    A := EaseOut(Clamp01(T * 4)) * Clamp01((NOTICE_SECONDS - T) * 3);
    W := EnsureRange(Max(StageTextWidth(17, NoticeTitle, true) + StageW(24 + 12), StageTextWidth(14, NoticeDetail) + StageW(24)), 120, 250);
    X := 788 - W + StageW(30) * (1 - A);
    Card(X, Y, W, H, A);
    StageText(X + StageW(13), Y + 4, 17, NoticeTitle, STAGE_WHITE, A, taLeft, true, W - StageW(22));
    StageText(X + StageW(13), Y + 24, 14, NoticeDetail, STAGE_MUTED, A, taLeft, false, W - StageW(22));
  end
  else if QueueFirst(Item) then
  begin
    S := Format(Language.Translate('QUEUE_NEXT_IN'), [AutoLeft]);
    W := EnsureRange(Max(StageTextWidth(17, Item.Title, true), StageTextWidth(14, S + QueueNames(Item.Singers)) + StageW(8)) +
        StageW(26), 120, 250);
    X := 788 - W;
    Card(X, Y, W, H, 1);
    StageText(X + StageW(13), Y + 4, 17, Item.Title, STAGE_WHITE, 1, taLeft, true, W - StageW(22));
    StageText(X + StageW(13), Y + 24, 14, S, STAGE_AMBER, 1, taLeft, false, W - StageW(22));
    T := StageTextWidth(14, S) + StageW(8);
    if W - StageW(22) - T > StageW(20) then
      StageText(X + StageW(13) + T, Y + 24, 14, QueueNames(Item.Singers), STAGE_MUTED, 1, taLeft, false, W - StageW(22) - T);
  end;
  StageZ := OldZ;
  Renderer.DepthTest := Depth;
end;

end.
