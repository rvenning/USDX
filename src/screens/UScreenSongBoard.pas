// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * The leaderboard in the song selection, the places of this evening between two
 * songs and what each singer achieved with the last song. See URanking.
 *}
unit UScreenSongBoard;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon,
  URanking,
  UScreenSinger,
  USingers,
  USong,
  UUnicodeUtils;

const
  // also of the singer page
  BOARD_X   = 90;
  BOARD_Y   = 48;
  BOARD_W   = 620;
  BOARD_H   = 508;
  BOARD_PAD = 22;

type
  TSongBoardPanel = class
    private
      fVisible: boolean;
      FadeIn:   single;
      RowsIn:   single;
      View:     TRankView;
      Level:    integer;
      HasLevel: array[0..2] of boolean;
      TopRow:   integer;
      Selected: integer;
      Page:     TSingerPage;
      Message_: UTF8String;
      procedure SelectRow(Index: integer);
      procedure OpenPage;
      procedure AfterPage;
      procedure NextSinger(Direction: integer);
      procedure Show(NewView: TRankView; NewLevel: integer);
      function  CanFinish: boolean;
      procedure Finish;
      procedure FinishRect(out X, Y, W, H: single);
      procedure NextLevel;
      procedure TabRect(V: TRankView; out X, Y, W, H: single);
      procedure LevelRect(out X, Y, W, H: single);
      procedure DrawRow(const Entry: TRankEntry; Y: single);
    public
      constructor Create;
      destructor Destroy; override;
      procedure Open;
      procedure Close;
      procedure Cancel;
      function  ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean;
      function  ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
      procedure Draw;
      property  Visible: boolean read fVisible;
  end;

{ last song }

// before the scores of this song are saved
procedure BoardNoteScores(Song: TSong);
procedure BoardClearScores;
// what a player achieved, empty: nothing to tell. Good: reason to celebrate
procedure BoardAchievement(P: integer; out First, Second: UTF8String; out Good: boolean);

function  SingerOf(const Name: UTF8String): TSinger;
function  InBox(PX, PY: integer; X, Y, W, H: single): boolean;
procedure DrawPlace(Place: integer; X, Y, Radius, Alpha: single);

{ the end of the evening }

type
  TEveningResult = record
    Level:  integer; // the difficulty most of them have been singing with
    Places: TRankEntries;
    Awards: TAwards;
    Names:  TRankNames; // of the persons in the awards
    Facts:  TEveningFacts;
  end;

// false: nobody has been singing with a name
function  BoardEveningResult(out Result_: TEveningResult): boolean;
procedure AwardText(const Award: TAward; const Names: TRankNames; out Title, Who, Detail: UTF8String);
procedure DrawMovement(const Entry: TRankEntry; X, Y, Alpha: single);

{ phones }

// the lists as JSON, '': as they were. Awards: also those of the evening
function  BoardForPhones(Awards, Always: boolean): UTF8String;
// what was loaded for them has places of an evening
function  BoardHasEvening: boolean;

{ small lists }

// best singers of a song, best score of each
function  BoardOfSong(Song: TSong; Level: integer; out OtherLevels: boolean): TRankEntries;
// one line for each place. Returns the height that was used
function  DrawSongPlaces(const Entries: TRankEntries; X, Y, W, MaxH, Alpha: single): single;
// the first places of this evening side by side, nothing if nobody has been singing
procedure DrawTonight(X, Y, W, Alpha: single);

implementation

uses
  sdl2,
  DateUtils,
  Math,
  SysUtils,
  UDataBase,
  UGraphic,
  UIni,
  UQueue,
  ULanguage,
  UMusic,
  UNote,
  URemote,
  URenderer,
  UScreenSongSingers,
  UStage,
  UThemes;

const
  TABS_Y = BOARD_Y + 62;
  TAB_H  = 34;
  LIST_Y = BOARD_Y + 142;
  LINE_H  = 40;
  LIST_ROWS = 8;

  SILVER: TRGB = (R: 0.78; G: 0.82; B: 0.90);
  BRONZE: TRGB = (R: 0.85; G: 0.55; B: 0.35);

  MINUS: UTF8String = #$E2#$88#$92;

var
  // everything that is known, loaded when it is needed
  Rows:    TScoreRows;
  Names:   TRankNames;
  Evening: int64;
  IsNow:   boolean;

  Tonight:     TRankEntries;
  TonightOld:  boolean = true;
  TonightTime: cardinal = 0;

  PhonesOld:    boolean = true;
  PhonesTime:   cardinal = 0;
  PhonesText:   UTF8String;
  PhonesAwards: boolean;

  Achieved: array of record
    Valid: boolean;
    Named: boolean;
    Score: integer;
    What:  TAchievement;
  end;

// names like "Player1" are a different person every time
procedure Load;
var
  I, N: integer;
begin
  Rows := DataBase.ReadScoreRows(nil);
  N := 0;
  for I := 0 to High(Rows) do
    if not IsPlaceholderName(Rows[I].Name) then
    begin
      if N < I then
        Rows[N] := Rows[I];
      Inc(N);
    end;
  SetLength(Rows, N);
  Names := RankPeople(Rows);
  // the database keeps local time
  Evening := RankEvening(Rows, DateTimeToUnix(Now), IsNow);
end;

function SingerOf(const Name: UTF8String): TSinger;
var
  I: integer;
begin
  I := SingerFind(Name);
  if I >= 0 then
    Result := SingerAt(I)
  else
  begin
    Result.Name := Name;
    Result.Avatar := '';
    Result.Level := 0;
  end;
end;

function PlaceColor(Place: integer): TRGB;
begin
  case Place of
    1: Result := STAGE_AMBER;
    2: Result := SILVER;
    3: Result := BRONZE;
  else
    Result := STAGE_MUTED;
  end;
end;

{ last song }

procedure BoardClearScores;
begin
  SetLength(Achieved, 0);
end;

procedure BoardNoteScores(Song: TSong);
var
  Round_: TScoreRows;
  Index:  array of integer;
  Before: TScoreRows;
  I, N, SongID: integer;
begin
  TonightOld := true;
  PhonesOld := true;
  SetLength(Achieved, 0);
  SetLength(Achieved, PlayersPlay);
  SetLength(Index, PlayersPlay);
  Round_ := nil;
  SongID := DataBase.ScoreSongID(Song);
  for I := 0 to PlayersPlay - 1 do
  begin
    Index[I] := -1;
    Achieved[I].Valid := false;
    if Player[I].ScoreTotalInt <= 0 then
      Continue;
    N := Length(Round_);
    SetLength(Round_, N + 1);
    Round_[N] := Default(TScoreRow);
    Round_[N].Name := Player[I].Name;
    Round_[N].Song := SongID;
    Round_[N].Level := Player[I].Level;
    Round_[N].TrackCount := Length(Song.Tracks);
    Round_[N].TrackMask := 1 shl Player[I].Track;
    Round_[N].Score := Player[I].ScoreTotalInt;
    Index[I] := N;
  end;
  if Round_ = nil then
    Exit;
  Before := DataBase.ReadScoreRows(nil);
  for I := 0 to PlayersPlay - 1 do
    if Index[I] >= 0 then
    begin
      Achieved[I].Valid := true;
      Achieved[I].Named := not IsPlaceholderName(Player[I].Name);
      Achieved[I].Score := Player[I].ScoreTotalInt;
      Achieved[I].What := RankAchievement(Before, Round_, Index[I]);
    end;
end;

procedure BoardAchievement(P: integer; out First, Second: UTF8String; out Good: boolean);

  procedure Add(const S: UTF8String);
  begin
    if First = '' then
      First := S
    else if Second = '' then
      Second := S;
  end;

var
  NewPlace: boolean;
begin
  First := '';
  Second := '';
  Good := false;
  if (P < 0) or (P > High(Achieved)) or not Achieved[P].Valid then
    Exit;
  with Achieved[P].What do
  begin
    // nobody else has to be beaten for a place on a new song
    NewPlace := (Singers > 1) and (Place <= TOP_PLACES) and ((OldPlace = 0) or (Place < OldPlace));
    Good := true;
    if Achieved[P].Named and Highest then
      Add(Language.Translate('BOARD_HIGHEST'));
    if NewPlace and (Place = 1) then
      Add(Language.Translate('BOARD_NEW_FIRST'));
    if Achieved[P].Named and not NotBefore and (Achieved[P].Score > Before) then
      Add(Format(Language.Translate('BOARD_PERSONAL_BEST'), [Achieved[P].Score - Before]));
    if NewPlace and (Place > 1) then
      Add(Format(Language.Translate('BOARD_NEW_PLACE'), [Place]));
    if Singers = 1 then
    begin
      if NotBefore then
        Add(Language.Translate('BOARD_FIRST_SCORE'));
    end
    else if Achieved[P].Named and NotBefore then
      Add(Language.Translate('BOARD_FIRST_TIME'));
    if First = '' then
    begin
      Good := false;
      if not Achieved[P].Named then
        Exit;
      if Achieved[P].Score = Before then
        Add(Language.Translate('BOARD_SAME'))
      else
        Add(Format(Language.Translate('BOARD_TO_GO'), [Before, Before - Achieved[P].Score]));
    end;
  end;
end;

{ small lists }

function BoardOfSong(Song: TSong; Level: integer; out OtherLevels: boolean): TRankEntries;
var
  SongRows: TScoreRows;
  SongNames: TRankNames;
begin
  SongRows := DataBase.ReadScoreRows(Song);
  SongNames := RankPeople(SongRows);
  OtherLevels := SongRows <> nil;
  Result := RankSong(SongRows, SongNames, Level, DataBase.GetScoreTrackCount(Song));
end;

procedure DrawPlace(Place: integer; X, Y, Radius, Alpha: single);
begin
  if Place in [1..3] then
  begin
    StageDisc(X, Y, Radius, PlaceColor(Place), Alpha);
    StageText(X, Y - Radius * 0.9, Radius * 1.6, IntToStr(Place), STAGE_INK, Alpha, taCenter, true);
  end
  else if Place > 0 then
    StageText(X, Y - Radius * 0.9, Radius * 1.6, IntToStr(Place), STAGE_MUTED, Alpha, taCenter, true);
end;

function DrawSongPlaces(const Entries: TRankEntries; X, Y, W, MaxH, Alpha: single): single;
const
  LINE = 18;
var
  I, Count: integer;
  Col: TRGB;
  Value: UTF8String;
begin
  Result := 0;
  Count := Min(TOP_PLACES, Trunc(MaxH / LINE));
  for I := 0 to Min(Count, Length(Entries)) - 1 do
  begin
    DrawPlace(Entries[I].Place, X + StageW(8), Y + 8, 7.5, Alpha);
    DrawSingerAvatar(SingerOf(Entries[I].Name), STAGE_LINE, X + StageW(21), Y, 16, Alpha);
    Value := IntToStr(Entries[I].Value);
    Col := STAGE_TEXT;
    if Entries[I].Place = 1 then
      Col := STAGE_AMBER;
    StageText(X + W, Y - 0.5, 15, Value, Col, Alpha, taRight, true);
    StageText(X + StageW(43), Y - 0.5, 15, Entries[I].Name, STAGE_TEXT, 0.95 * Alpha, taLeft, false,
        W - StageW(51) - StageTextWidth(15, Value, true));
    Y := Y + LINE;
    Result := Result + LINE;
  end;
  if (Entries <> nil) and (Length(Entries) < Count) then
  begin
    // there is still a place for somebody
    StageText(X + StageW(8), Y + 0.5, 13, IntToStr(Length(Entries) + 1), STAGE_MUTED, 0.7 * Alpha, taCenter, true);
    StageText(X + StageW(21), Y + 0.5, 13, Language.Translate('BOARD_FREE_PLACE'), STAGE_MUTED, 0.8 * Alpha, taLeft, false, W - StageW(21));
    Result := Result + LINE;
  end;
end;

// 1: up, -1: down, 2: new, 0: the same
function Movement(const Entry: TRankEntry): integer;
begin
  if Entry.Before = 0 then
    Result := 2
  else
    Result := Sign(Entry.Before - Entry.Place);
end;

procedure DrawMovement(const Entry: TRankEntry; X, Y, Alpha: single);
begin
  case Movement(Entry) of
    1:  StageArrow(X, Y, 4.5, 2, STAGE_TEAL, Alpha);
    -1: StageArrow(X, Y, 4.5, 3, STAGE_CORAL, Alpha);
    2:  StageStar(X, Y, 5, STAGE_AMBER, Alpha);
  end;
end;

// the difficulty most of them sing with
function UsualLevel(FromDate: int64): integer;
var
  Count: array[0..2] of integer;
  I: integer;
begin
  for I := 0 to 2 do
    Count[I] := 0;
  for I := 0 to High(Rows) do
    if Rows[I].Date >= FromDate then
      Inc(Count[Rows[I].Level]);
  Result := 0;
  for I := 1 to 2 do
    if Count[I] > Count[Result] then
      Result := I;
end;

procedure DrawTonight(X, Y, W, Alpha: single);
const
  GAP = 6;
var
  I: integer;
  CW, TX: single;
  S: UTF8String;
begin
  // also looked up again after a while, the evening can be over
  if TonightOld or (SDL_GetTicks - TonightTime > 60000) then
  begin
    TonightOld := false;
    TonightTime := SDL_GetTicks;
    Load;
    Tonight := nil;
    if IsNow then
      Tonight := RankBoard(Rows, Names, rvTonight, UsualLevel(Evening), Evening);
  end;
  if Tonight = nil then
    Exit;
  StageText(X, Y, 15, Language.Translate('BOARD_TONIGHT'), STAGE_MUTED, Alpha, taLeft, true, W);
  CW := (W - (TOP_PLACES - 1) * GAP) / TOP_PLACES;
  for I := 0 to Min(TOP_PLACES, Length(Tonight)) - 1 do
  begin
    StageRect(X, Y + 21, CW, 40, 8, STAGE_PANEL, 0.8 * Alpha);
    DrawSingerAvatar(SingerOf(Tonight[I].Name), STAGE_LINE, X + StageW(5), Y + 27, 28, Alpha);
    DrawPlace(Tonight[I].Place, X + StageW(6), Y + 27, 7, Alpha);
    TX := X + StageW(39);
    StageText(TX, Y + 24, 14, Tonight[I].Name, STAGE_WHITE, Alpha, taLeft, true, X + CW - TX - 3);
    S := IntToStr(Tonight[I].Value);
    StageText(TX, Y + 41, 14, S, STAGE_AMBER, Alpha, taLeft, true);
    DrawMovement(Tonight[I], X + CW - StageW(9), Y + 50, Alpha);
    X := X + CW + GAP;
  end;
end;

{ the end of the evening }

function BoardEveningResult(out Result_: TEveningResult): boolean;
begin
  Load;
  Result_ := Default(TEveningResult);
  Result := Evening < High(int64);
  if not Result then
    Exit;
  Result_.Level := UsualLevel(Evening);
  Result_.Places := RankBoard(Rows, Names, rvTonight, Result_.Level, Evening);
  Result_.Awards := RankAwards(Rows, Names, Result_.Level, Evening);
  Result_.Names := Copy(Names);
  Result_.Facts := RankFacts(Rows, Evening);
  Result := Result_.Places <> nil;
end;

procedure AwardText(const Award: TAward; const Names: TRankNames; out Title, Who, Detail: UTF8String);
const
  KEYS: array[TAwardKind] of string = ('BEST_SONG', 'IMPROVED', 'PERSONAL_BESTS', 'GOLDEN', 'MOST_SONGS', 'STEADY', 'DUEL', 'MOMENT');
var
  Artist, Song, Key: UTF8String;
begin
  Key := 'AWARD_' + KEYS[Award.Kind];
  Title := Language.Translate(Key);
  Who := Names[Award.Person];
  if Award.Other >= 0 then
    Who := Format(Language.Translate('QUEUE_AND'), [Who, Names[Award.Other]]);
  if Award.Song >= 0 then
    DataBase.ScoreSongName(Award.Song, Artist, Song);
  case Award.Kind of
    akBestSong, akMoment:
      Detail := Format(Language.Translate('AWARD_SONG_VALUE'), [Award.Value, Song]);
    akDuel:
      if Award.Value = 0 then
        Detail := Format(Language.Translate('AWARD_DUEL_SAME'), [Song])
      else
        Detail := Format(Language.Translate('AWARD_DUEL_VALUE'), [Award.Value, Song]);
    akPersonalBests:
      if Award.Value = 1 then
        Detail := Language.Translate('AWARD_PERSONAL_BESTS_ONE')
      else
        Detail := Format(Language.Translate('AWARD_PERSONAL_BESTS_VALUE'), [Award.Value]);
  else
    Detail := Format(Language.Translate(Key + '_VALUE'), [Award.Value]);
  end;
end;

{ phones }

function BoardHasEvening: boolean;
begin
  Result := (Rows <> nil) and (Evening < High(int64));
end;

function BoardForPhones(Awards, Always: boolean): UTF8String;
const
  MAX_ENTRIES = 100;
var
  Result_: TEveningResult;
  Lists: TRankEntries;
  L, I, N: integer;
  V: TRankView;
  Used: array[0..2] of boolean;
  S, Title, Who, Detail: UTF8String;
begin
  Result := '';
  // also looked up again after a while, the evening can be over
  if not Always and not PhonesOld and (Awards = PhonesAwards) and (SDL_GetTicks - PhonesTime < 60000) then
    Exit;
  PhonesOld := false;
  PhonesAwards := Awards;
  PhonesTime := SDL_GetTicks;

  BoardEveningResult(Result_);
  for L := 0 to 2 do
    Used[L] := false;
  for I := 0 to High(Rows) do
    Used[Rows[I].Level] := true;
  if Evening = High(int64) then
    L := UsualLevel(0)
  else
    L := Result_.Level;
  S := '{"now":' + LowerCase(BoolToStr(IsNow, true)) + ',"level":' + IntToStr(L) + ',"levels":[';
  N := 0;
  for L := 0 to 2 do
  begin
    if not Used[L] then
      Continue;
    if N > 0 then
      S := S + ',';
    Inc(N);
    S := S + '{"level":' + IntToStr(L) + ',"name":' + JsonText(IDifficultyTranslated[L]) + ',"lists":[';
    for V := Low(V) to High(V) do
    begin
      if V > Low(V) then
        S := S + ',';
      S := S + '[';
      Lists := RankBoard(Rows, Names, V, L, Evening);
      for I := 0 to Min(MAX_ENTRIES, Length(Lists)) - 1 do
      begin
        if I > 0 then
          S := S + ',';
        S := S + Format('[%s,%d,%d,%d,%d,%d,%d,%d]', [JsonText(Lists[I].Name), Lists[I].Place, Lists[I].Value, Lists[I].Songs,
            Lists[I].Need, Lists[I].Best, Lists[I].Usual, Lists[I].Before]);
      end;
      S := S + ']';
    end;
    S := S + ']}';
  end;
  S := S + '],"awards":[';
  if Awards then
    for I := 0 to High(Result_.Awards) do
    begin
      AwardText(Result_.Awards[I], Result_.Names, Title, Who, Detail);
      if I > 0 then
        S := S + ',';
      S := S + '[' + JsonText(Title) + ',' + JsonText(Who) + ',' + JsonText(Detail) + ']';
    end;
  S := S + ']}';
  if Always or (S <> PhonesText) then
    Result := S;
  PhonesText := S;
end;

{ TSongBoardPanel }

function InBox(PX, PY: integer; X, Y, W, H: single): boolean;
begin
  Result := (PX >= X) and (PX < X + W) and (PY >= Y) and (PY < Y + H);
end;

var
  Entries: TRankEntries; // of the panel

procedure TSongBoardPanel.Show(NewView: TRankView; NewLevel: integer);
begin
  View := NewView;
  Level := NewLevel;
  TopRow := 0;
  Selected := 0;
  RowsIn := 0;
  Message_ := '';
  Entries := RankBoard(Rows, Names, View, Level, Evening);
end;

constructor TSongBoardPanel.Create;
begin
  inherited;
  Page := TSingerPage.Create;
end;

destructor TSongBoardPanel.Destroy;
begin
  Page.Free;
  inherited;
end;

procedure TSongBoardPanel.SelectRow(Index: integer);
begin
  Selected := EnsureRange(Index, 0, Max(0, High(Entries)));
  TopRow := EnsureRange(TopRow, Max(0, Selected - LIST_ROWS + 1), Selected);
end;

procedure TSongBoardPanel.OpenPage;
begin
  if Entries = nil then
    Exit;
  Message_ := '';
  Page.Open(Rows, Names, Entries[Selected].Person, Level);
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSongBoardPanel.NextSinger(Direction: integer);
var
  Old: integer;
begin
  Old := Selected;
  SelectRow(Selected + Direction);
  if Selected <> Old then
    OpenPage;
end;

// two names were joined: everything has to be counted again
procedure TSongBoardPanel.AfterPage;
var
  I, J: integer;
  Old, Joined: TSinger;
  Sings: boolean; // the other name too
begin
  if Page.JoinedTo = '' then
    Exit;
  // the picture goes along, the other name is not offered any more
  Old := SingerOf(Entries[Selected].Name);
  Joined := SingerOf(Page.JoinedTo);
  if Joined.Avatar = '' then
    Joined.Avatar := Old.Avatar;
  SingerRemember(Joined.Name, Joined.Avatar, Joined.Level);
  QueueRenameSinger(Old.Name, Joined.Name);
  Sings := false;
  for I := 0 to IPlayersVals[Ini.Players] - 1 do
    Sings := Sings or (UTF8CompareText(Ini.Name[I], Joined.Name) = 0);
  for I := 0 to IPlayersVals[Ini.Players] - 1 do
    if not Sings and (UTF8CompareText(Ini.Name[I], Old.Name) = 0) then
    begin
      Ini.Name[I] := Joined.Name;
      Ini.PlayerAvatar[I] := Joined.Avatar;
      PlayersChanged;
      Sings := true;
    end;
  if SingerFind(Old.Name) >= 0 then
    SingerForget(SingerFind(Old.Name));
  SingersSave;
  Load;
  TonightOld := true;
  PhonesOld := true;
  Show(View, Level);
  Message_ := Format(Language.Translate('SINGER_JOINED'), [Old.Name, Joined.Name]);
  for J := 0 to High(Entries) do
    if UTF8CompareText(Entries[J].Name, Joined.Name) = 0 then
      SelectRow(J);
  Page.Close;
end;

procedure TSongBoardPanel.Open;
var
  I: integer;
begin
  SingersFromPlayers;
  Load;
  for I := 0 to 2 do
    HasLevel[I] := false;
  for I := 0 to High(Rows) do
    HasLevel[Rows[I].Level] := true;
  if Evening = High(int64) then
    Show(rvAll, UsualLevel(0))
  else
    Show(rvTonight, UsualLevel(Evening));
  FadeIn := 0;
  fVisible := true;
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSongBoardPanel.Cancel;
begin
  fVisible := false;
  Page.Close;
end;

procedure TSongBoardPanel.Close;
begin
  Cancel;
  AudioPlayback.PlaySound(SoundLib.Back);
end;

procedure TSongBoardPanel.NextLevel;
var
  I: integer;
begin
  for I := 1 to 2 do
    if HasLevel[(Level + I) mod 3] then
    begin
      Show(View, (Level + I) mod 3);
      AudioPlayback.PlaySound(SoundLib.Change);
      Exit;
    end;
end;

// the places of the evening are in the list
function TSongBoardPanel.CanFinish: boolean;
begin
  Result := (View = rvTonight) and (Entries <> nil);
end;

procedure TSongBoardPanel.Finish;
begin
  Cancel;
  ScreenSong.StopMusicPreview;
  ScreenFinale.Open;
end;

procedure TSongBoardPanel.FinishRect(out X, Y, W, H: single);
begin
  W := 190;
  H := 28;
  X := BOARD_X + BOARD_W - BOARD_PAD - W - 122;
  Y := BOARD_Y + 18;
end;

function TSongBoardPanel.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean;
begin
  Result := true;
  if not PressedDown then
    Exit;
  if Page.Visible then
  begin
    if not Page.Busy and (PressedKey = SDLK_LEFT) then
      NextSinger(-1)
    else if not Page.Busy and (PressedKey = SDLK_RIGHT) then
      NextSinger(1)
    else if not Page.Busy and ((PressedKey = SDLK_B) or (PressedKey = SDLK_F16)) then
      Close
    else
      Page.ParseInput(PressedKey, Names);
    AfterPage;
    Exit;
  end;
  case PressedKey of
    SDLK_ESCAPE, SDLK_BACKSPACE, SDLK_B, SDLK_F16:
      Close;
    SDLK_LEFT:
      if View > Low(View) then
      begin
        Show(Pred(View), Level);
        AudioPlayback.PlaySound(SoundLib.Change);
      end;
    SDLK_RIGHT:
      if View < High(View) then
      begin
        Show(Succ(View), Level);
        AudioPlayback.PlaySound(SoundLib.Change);
      end;
    SDLK_UP:
      SelectRow(Selected - 1);
    SDLK_DOWN:
      SelectRow(Selected + 1);
    SDLK_RETURN:
      OpenPage;
    SDLK_F, SDLK_M: // Y of a controller is M
      if CanFinish then
        Finish;
    SDLK_D, SDLK_R: // X of a controller is R
      NextLevel;
  end;
end;

function TSongBoardPanel.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
var
  V: TRankView;
  I: integer;
  RX, RY, RW, RH: single;
begin
  Result := true;
  if Page.Visible then
  begin
    Page.ParseMouse(MouseButton, BtnDown, X, Y, Names);
    AfterPage;
    Exit;
  end;
  for I := TopRow to Min(High(Entries), TopRow + LIST_ROWS - 1) do
    if InBox(X, Y, BOARD_X + BOARD_PAD, LIST_Y + (I - TopRow) * LINE_H, BOARD_W - 2 * BOARD_PAD, LINE_H) then
    begin
      Selected := I;
      if BtnDown and (MouseButton = SDL_BUTTON_LEFT) then
      begin
        OpenPage;
        Exit;
      end;
    end;
  if not BtnDown then
    Exit;
  case MouseButton of
    SDL_BUTTON_RIGHT: Exit(ParseInput(SDLK_ESCAPE, 0, true));
    SDL_BUTTON_WHEELUP: Exit(ParseInput(SDLK_UP, 0, true));
    SDL_BUTTON_WHEELDOWN: Exit(ParseInput(SDLK_DOWN, 0, true));
    SDL_BUTTON_LEFT: ;
  else
    Exit;
  end;
  for V := Low(V) to High(V) do
  begin
    TabRect(V, RX, RY, RW, RH);
    if InBox(X, Y, RX, RY, RW, RH) then
    begin
      Show(V, Level);
      AudioPlayback.PlaySound(SoundLib.Change);
      Exit;
    end;
  end;
  FinishRect(RX, RY, RW, RH);
  if CanFinish and InBox(X, Y, RX, RY, RW, RH) then
  begin
    Finish;
    Exit;
  end;
  LevelRect(RX, RY, RW, RH);
  if InBox(X, Y, RX, RY, RW, RH) then
    NextLevel
  else if not InBox(X, Y, BOARD_X, BOARD_Y, BOARD_W, BOARD_H) then
    Close;
end;

procedure TSongBoardPanel.TabRect(V: TRankView; out X, Y, W, H: single);
const
  GAP = 10;
begin
  W := (BOARD_W - 2 * BOARD_PAD - 2 * GAP) / 3;
  X := BOARD_X + BOARD_PAD + Ord(V) * (W + GAP);
  Y := TABS_Y;
  H := TAB_H;
end;

procedure TSongBoardPanel.LevelRect(out X, Y, W, H: single);
begin
  W := 110;
  X := BOARD_X + BOARD_W - BOARD_PAD - W;
  Y := BOARD_Y + 18;
  H := 28;
end;

procedure TSongBoardPanel.DrawRow(const Entry: TRankEntry; Y: single);
var
  X, W, A, VW: single;
  Value, Detail: UTF8String;
  Col: TRGB;
begin
  X := BOARD_X + BOARD_PAD;
  W := BOARD_W - 2 * BOARD_PAD;
  A := FadeIn * RowsIn;
  Col := STAGE_PANEL;
  if Entry.Place = 1 then
    Col := StageMix(STAGE_PANEL, STAGE_AMBER, 0.22);
  StageRect(X, Y, W, LINE_H - 5, 9, Col, A);
  DrawPlace(Entry.Place, X + StageW(20), Y + (LINE_H - 5) / 2, 11, A);
  if View = rvTonight then
    DrawMovement(Entry, X + StageW(44), Y + (LINE_H - 5) / 2, A);
  DrawSingerAvatar(SingerOf(Entry.Name), STAGE_LINE, X + StageW(58), Y + 3.5, 28, A);

  Col := STAGE_TEXT;
  if Entry.Place = 0 then
  begin
    Value := Format(Language.Translate('BOARD_SONGS_OF'), [Entry.Songs, Entry.Need]);
    Col := STAGE_MUTED;
  end
  else if View <> rvSelf then
    Value := IntToStr(Entry.Value)
  else if Entry.Value >= 0 then
  begin
    Value := '+' + IntToStr(Entry.Value);
    Col := STAGE_TEAL;
  end
  else
    Value := MINUS + IntToStr(-Entry.Value);
  if (Entry.Place = 1) and (View <> rvSelf) then
    Col := STAGE_AMBER;
  case View of
    rvSelf: Detail := Format(Language.Translate('BOARD_USUAL'), [Entry.Usual]);
    else
      if Entry.Songs = 1 then
        Detail := Format(Language.Translate('BOARD_ONE_SONG'), [Entry.Best])
      else
        Detail := Format(Language.Translate('BOARD_SONGS_BEST'), [Entry.Songs, Entry.Best]);
  end;
  if Entry.Place = 0 then
    VW := StageTextWidth(16, Value, false)
  else
    VW := StageTextWidth(22, Value, true);
  if Entry.Place = 0 then
    StageText(X + W - StageW(14), Y + 8, 16, Value, Col, A, taRight, false)
  else
    StageText(X + W - StageW(14), Y + 4, 22, Value, Col, A, taRight, true);
  StageText(X + StageW(98), Y + 6, 19, Entry.Name, STAGE_WHITE, A, taLeft, true, 190);
  StageText(X + 290, Y + 8.5, 15, Detail, STAGE_MUTED, A, taLeft, false, W - 290 - VW - StageW(28));
end;

procedure TSongBoardPanel.Draw;
const
  CAPTIONS: array[TRankView] of string = ('BOARD_TONIGHT', 'BOARD_SELF', 'BOARD_ALL');
var
  V: TRankView;
  I: integer;
  X, Y, W, H, HX: single;
  Col: TRGB;
  S: UTF8String;
  Levels: integer;

  procedure Hint(const Key, Pad_, Caption: string);
  begin
    HX := HX + StageHint(HX, BOARD_Y + BOARD_H - 30, Key, Pad_, Language.Translate(Caption), FadeIn);
  end;

begin
  Renderer.ClearFrameBuffer(CLEAR_DEPTH);
  Renderer.Blend := true;
  FadeIn := Approach(FadeIn, 1, 14);
  RowsIn := Approach(RowsIn, 1, 12);

  StageRect(0, 0, 800, 600, 0, STAGE_INK, 0.62 * FadeIn);
  StageShadow(BOARD_X, BOARD_Y + 8, BOARD_W, BOARD_H, 50, STAGE_BLACK, 0.6 * FadeIn);
  StageRect(BOARD_X, BOARD_Y, BOARD_W, BOARD_H, 16, STAGE_INK2, FadeIn);
  if Page.Visible then
  begin
    Page.Draw;
    Exit;
  end;
  StageText(BOARD_X + BOARD_PAD, BOARD_Y + 16, 28, Language.Translate('BOARD_TITLE'), STAGE_TEXT, FadeIn, taLeft, true);

  // the same singing gets other points, so each difficulty has its own places
  Levels := Ord(HasLevel[0]) + Ord(HasLevel[1]) + Ord(HasLevel[2]);
  LevelRect(X, Y, W, H);
  if Levels > 1 then
    StageButton(X, Y, W, H, STAGE_PANEL, FadeIn, 0);
  if Levels > 1 then
    StageText(X + W / 2, Y + 5.5, 15, IDifficultyTranslated[Level], STAGE_TEXT, FadeIn, taCenter, true, W - 10)
  else if Levels = 1 then
    StageText(X + W, Y + 5.5, 15, IDifficultyTranslated[Level], STAGE_MUTED, FadeIn, taRight, true, W);

  if CanFinish then
  begin
    FinishRect(X, Y, W, H);
    StageButton(X, Y, W, H, STAGE_PANEL, FadeIn, 0);
    StageText(X + W / 2, Y + 5.5, 15, Language.Translate('FINALE_BUTTON'), STAGE_AMBER, FadeIn, taCenter, true, W - 10);
  end;

  for V := Low(V) to High(V) do
  begin
    TabRect(V, X, Y, W, H);
    if V = View then
      Col := STAGE_CORAL
    else
      Col := STAGE_PANEL;
    StageButton(X, Y, W, H, Col, FadeIn, 0);
    S := CAPTIONS[V];
    if (V = rvTonight) and not IsNow and (Evening < High(int64)) then
      S := 'BOARD_LAST_EVENING';
    StageText(X + W / 2, Y + 8, 17, Language.Translate(S), STAGE_WHITE, FadeIn, taCenter, true, W - 12);
  end;

  // what counts here
  if Message_ <> '' then
    StageText(BOARD_X + BOARD_PAD, LIST_Y - 31, 15, Message_, STAGE_AMBER, FadeIn, taLeft, true, BOARD_W - 2 * BOARD_PAD - StageW(40))
  else
    StageText(BOARD_X + BOARD_PAD, LIST_Y - 31, 15, Language.Translate(CAPTIONS[View] + '_HINT'), STAGE_MUTED, FadeIn, taLeft, false, BOARD_W - 2 * BOARD_PAD - StageW(40));
  if TopRow > 0 then
    StageArrow(BOARD_X + BOARD_W - BOARD_PAD - StageW(24), LIST_Y - 20, 5, 2, STAGE_TEXT, FadeIn);
  if Length(Entries) > TopRow + LIST_ROWS then
    StageArrow(BOARD_X + BOARD_W - BOARD_PAD - StageW(8), LIST_Y - 20, 5, 3, STAGE_TEXT, FadeIn);

  for I := TopRow to Min(High(Entries), TopRow + LIST_ROWS - 1) do
  begin
    DrawRow(Entries[I], LIST_Y + (I - TopRow) * LINE_H);
    if I = Selected then
      StageOutline(BOARD_X + BOARD_PAD, LIST_Y + (I - TopRow) * LINE_H, BOARD_W - 2 * BOARD_PAD, LINE_H - 5, 9, 2, STAGE_WHITE, 0.9 * FadeIn * RowsIn);
  end;
  if Entries = nil then
  begin
    if (View = rvSelf) and (Rows <> nil) then
      S := 'BOARD_SELF_EMPTY'
    else
      S := 'BOARD_EMPTY';
    StageText(BOARD_X + BOARD_PAD, LIST_Y + 10, 18, Language.Translate(S), STAGE_TEXT, FadeIn * RowsIn, taLeft, false, BOARD_W - 2 * BOARD_PAD);
  end;

  HX := BOARD_X + BOARD_PAD;
  Hint('< >', '', 'BOARD_HINT_VIEW');
  if Entries <> nil then
    Hint('Enter', 'A', 'BOARD_HINT_SINGER');
  if Levels > 1 then
    Hint('D', 'X', 'SONG_SINGERS_LEVEL');
  if CanFinish then
    Hint('F', 'Y', 'FINALE_HINT');
  Hint('Esc', 'B', 'SONG_SINGERS_DONE');
end;

end.
