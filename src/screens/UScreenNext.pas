// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * Between two songs of the queue: what comes next, who sings it with which microphone,
 * and time to hand them over. Starts the song when the time is up.
 *}
unit UScreenNext;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UMenu,
  UQueue,
  UUnicodeUtils;

type
  TNextButton = (nbStart, nbWait, nbLater, nbRemove, nbSongs, nbFinale);

  TScreenNext = class(TMenu)
    private
      Item:      TQueueItem;
      HasItem:   boolean;
      Index:     integer; // of the song in CatSongs, -1: not there any more
      Left:      double;  // seconds until the start
      Waiting:   boolean;
      Focus:     TNextButton;
      LastTicks: cardinal;
      FadeIn:    single;
      Playing:   integer; // Id of the song whose preview was started
      Running:   boolean; // the last song came from the queue
      procedure Take(const Next: TQueueItem);
      procedure Prepare;
      procedure Press(Button: TNextButton);
      procedure ButtonRect(B: TNextButton; out X, Y, W, H: single);
      procedure PlayPreview;
      procedure Leave;
      procedure DrawSong;
      procedure DrawSeats;
      procedure DrawButtons;
      procedure DrawRest;
      function  Offers(Button: TNextButton): boolean;
    public
      constructor Create; override;
      function  ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean; override;
      function  ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean; override;
      procedure OnShow; override;
      procedure OnHide; override;
      procedure Tick;
      function  Draw: boolean; override;
      // the screen can stay without a song, phones will bring one
      function  CanWait: boolean;
      procedure Start; // starts the song that is shown
      procedure ToggleWait;
      function  SecondsLeft: integer; // -1: waits
  end;

const
  HANDOVER_TIME = 15; // seconds

implementation

uses
  Math,
  sdl2,
  SysUtils,
  UCommon,
  UCoverCache,
  UDisplay,
  UGraphic,
  UIni,
  ULanguage,
  UMusic,
  UPath,
  UQueueHost,
  URecord,
  URemote,
  URenderer,
  UScreenSongGrid,
  UScreenSongSingers,
  USingers,
  USong,
  USongs,
  USongTraits,
  UScreenSongBoard,
  UStage,
  UThemes;

const
  LEFT_X = 48;
  LEFT_W = 440;
  COVER  = 190;
  TOP    = 92;
  SEATS_Y = TOP + COVER + 26;
  SEATS_H = 104;
  BUTTON_Y = SEATS_Y + SEATS_H + 30;
  BUTTON_H = 38;
  RIGHT_X = 524;
  RIGHT_W = 228;
  QR_SIZE = 176;

constructor TScreenNext.Create;
begin
  inherited Create;
  Focus := nbStart;
end;

// without a song the evening can be finished
function TScreenNext.Offers(Button: TNextButton): boolean;
begin
  case Button of
    nbSongs:  Result := true;
    nbFinale: Result := not HasItem and (Ini.ShowScores > 0) and BoardHasEvening;
  else
    Result := HasItem;
  end;
end;

function TScreenNext.CanWait: boolean;
begin
  Result := Running and RemoteActive;
end;

function TScreenNext.SecondsLeft: integer;
begin
  Result := -1;
  if HasItem and not Waiting then
    Result := Max(1, Ceil(Left));
end;

procedure TScreenNext.ToggleWait;
begin
  Press(nbWait);
end;

procedure TScreenNext.PlayPreview;
var
  From, To_: real;
begin
  AudioPlayback.Stop;
  if (Index < 0) or (Ini.PreviewVolume = 0) then
    Exit;
  with CatSongs.Song[Index] do
    if AudioPlayback.Open(Path.Append(Audio), nil) then
    begin
      GetPreviewRange(AudioPlayback.Length, From, To_);
      AudioPlayback.Position := From;
      AudioPlayback.SetVolume(0);
      AudioPlayback.FadeIn(1.5, EnsureRange(Ini.PreviewVolume, 0, 100) / 100);
    end;
end;

procedure TScreenNext.Take(const Next: TQueueItem);
begin
  Item := Next;
  HasItem := true;
  Index := FindSongByKey(Item.Key);
  Left := HANDOVER_TIME;
  Waiting := false;
  Focus := nbStart;
  FadeIn := 0;
end;

// the screen is already drawn while it fades in
procedure TScreenNext.Prepare;
var
  First: TQueueItem;
begin
  if not QueueFirst(First) then
  begin
    HasItem := false;
    Focus := nbSongs;
  end
  else if not HasItem or (First.Id <> Item.Id) then
    Take(First);
  Left := HANDOVER_TIME;
  Waiting := false;
end;

procedure TScreenNext.OnShow;
begin
  inherited;
  SoundLib.PauseBgMusic;
  Prepare;
  Playing := -1;
  LastTicks := SDL_GetTicks;
  Display.SetCursor;
end;

procedure TScreenNext.OnHide;
begin
  inherited;
  AudioPlayback.Stop;
  AudioPlayback.SetVolume(1.0);
end;

procedure TScreenNext.Leave;
begin
  Running := false;
  AudioPlayback.PlaySound(SoundLib.Back);
  FadeTo(@ScreenSong);
end;

procedure TScreenNext.Start;
begin
  if not HasItem then
    Exit;
  Running := true;
  AudioPlayback.PlaySound(SoundLib.Start);
  QueueSing(Item.Id);
end;

procedure TScreenNext.Tick;
var
  First: TQueueItem;
  Delta: cardinal;
begin
  Delta := SDL_GetTicks - LastTicks;
  LastTicks := SDL_GetTicks;
  // the queue can be changed by others at any time
  if QueueFirst(First) then
  begin
    if not HasItem or (First.Id <> Item.Id) then
      Take(First);
  end
  else
  begin
    if HasItem or (Playing >= 0) then
      AudioPlayback.Stop;
    Playing := -1;
    if HasItem then
      Focus := nbSongs;
    HasItem := false;
    if not CanWait then
      FadeTo(@ScreenSong);
    Exit;
  end;
  if Index < 0 then
  begin
    ShowQueueNotice(Item.Title, Language.Translate('QUEUE_MISSING'));
    QueueRemove(Item.Id);
    Exit;
  end;
  if Playing <> Item.Id then
  begin
    Playing := Item.Id;
    PlayPreview;
  end;
  if Waiting then
    Exit;
  Left := Left - Min(Delta, 200) / 1000;
  if Left <= 0 then
    Start;
end;

procedure TScreenNext.Press(Button: TNextButton);
begin
  Focus := Button;
  if not Offers(Button) then
    Exit;
  case Button of
    nbStart:
      Start;
    nbWait:
      begin
        Waiting := not Waiting;
        if not Waiting then
          Left := HANDOVER_TIME;
        AudioPlayback.PlaySound(SoundLib.Change);
      end;
    nbLater:
      if QueueMove(Item.Id, 1) then
        AudioPlayback.PlaySound(SoundLib.Change);
    nbRemove:
      begin
        QueueRemove(Item.Id);
        AudioPlayback.PlaySound(SoundLib.Change);
      end;
    nbSongs:
      Leave;
    nbFinale:
      begin
        Running := false;
        ScreenFinale.Open;
      end;
  end;
end;

function TScreenNext.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean;
begin
  Result := true;
  if not PressedDown then
    Exit;
  case PressedKey of
    SDLK_Q:
      Result := false;
    SDLK_ESCAPE, SDLK_BACKSPACE:
      Leave;
    SDLK_RETURN:
      Press(Focus);
    SDLK_SPACE, SDLK_P:
      Press(nbWait);
    SDLK_L, SDLK_M:
      Press(nbLater);
    SDLK_DELETE, SDLK_R:
      Press(nbRemove);
    SDLK_LEFT:
      if (Focus > Low(TNextButton)) and Offers(Pred(Focus)) then
      begin
        Dec(Focus);
        AudioPlayback.PlaySound(SoundLib.Change);
      end;
    SDLK_RIGHT:
      if (Focus < High(TNextButton)) and Offers(Succ(Focus)) then
      begin
        Inc(Focus);
        AudioPlayback.PlaySound(SoundLib.Change);
      end;
  end;
end;

function TScreenNext.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
var
  B: TNextButton;
  BX, BY, BW, BH: single;
begin
  Result := true;
  // to the 800x600 raster
  X := Round((X / (ScreenW / Screens)) * RenderW);
  if X > RenderW then
    X := X - RenderW;
  Y := Round((Y / ScreenH) * RenderH);
  if BtnDown and (MouseButton = SDL_BUTTON_RIGHT) then
    Exit(ParseInput(SDLK_ESCAPE, 0, true));
  for B := Low(B) to High(B) do
  begin
    if not Offers(B) then
      Continue;
    ButtonRect(B, BX, BY, BW, BH);
    if (X >= BX) and (X < BX + BW) and (Y >= BY) and (Y < BY + BH) then
    begin
      Focus := B;
      if BtnDown and (MouseButton = SDL_BUTTON_LEFT) then
        Press(B);
    end;
  end;
end;

{ drawing }

procedure TScreenNext.ButtonRect(B: TNextButton; out X, Y, W, H: single);
const
  WIDTHS: array[TNextButton] of single = (118, 84, 72, 84, 74, 0);
var
  I: TNextButton;
begin
  X := LEFT_X;
  for I := Low(I) to B do
    if I < B then
      X := X + WIDTHS[I] + 6;
  W := WIDTHS[B];
  Y := BUTTON_Y;
  H := BUTTON_H;
  if not HasItem then
  begin
    X := LEFT_X;
    Y := TOP + 96;
    W := 140;
    if B = nbFinale then
    begin
      X := X + W + 10;
      W := 200;
    end;
  end;
end;

procedure TScreenNext.DrawSong;
var
  Song: TSong;
  Texture: TTexture;
  State: TCoverState;
  Average: TRGB;
  X, W: single;
  I: integer;
  S: UTF8String;
begin
  Song := CatSongs.Song[Index];
  Texture := nil;
  if Song.Cover.IsSet then
    Texture := CoverCacheGet(Song.Path.Append(Song.Cover), COVER_LARGE, State, Average);
  StageShadow(LEFT_X, TOP + 6, StageW(COVER), COVER, 40, STAGE_BLACK, 0.5 * FadeIn);
  StageRect(LEFT_X, TOP, StageW(COVER), COVER, 14, STAGE_PANEL, FadeIn);
  if Texture <> nil then
    StageTexture(Texture, LEFT_X, TOP, StageW(COVER), COVER, FadeIn)
  else
    DrawPlaceholder(LEFT_X, TOP, StageW(COVER), COVER, Song, FadeIn);

  X := LEFT_X + StageW(COVER) + StageW(22);
  W := LEFT_X + LEFT_W - X;
  StageText(X, TOP + 4, 18, Language.Translate('QUEUE_UP_NEXT'), STAGE_TEAL, FadeIn, taLeft, true, W);
  StageText(X, TOP + 30, 34, Song.Title, STAGE_WHITE, FadeIn, taLeft, true, W);
  StageText(X, TOP + 72, 21, Song.Artist, STAGE_MUTED, FadeIn, taLeft, false, W);
  if Song.Difficulty > 0 then
    for I := 1 to MAX_STARS do
      if I <= DifficultyStars(Song.Difficulty) then
        StageStar(X + StageW(I * 16 - 8), TOP + 115, 7.5, STAGE_AMBER, FadeIn)
      else
        StageDisc(X + StageW(I * 16 - 8), TOP + 115, 2.2, STAGE_MUTED, 0.6 * FadeIn);
  S := '';
  if Song.Seconds > 0 then
    S := Format('%d:%.2d', [Song.Seconds div 60, Song.Seconds mod 60]);
  if Song.isDuet then
  begin
    if S <> '' then
      S := S + ', ';
    S := S + Language.Translate('SONG_GRID_DUET');
  end;
  StageText(X, TOP + 130, 17, S, STAGE_MUTED, FadeIn, taLeft, false, W);

  // the time that is left
  if Waiting then
    S := Language.Translate('QUEUE_WAITING')
  else
    S := Format(Language.Translate('QUEUE_STARTS_IN'), [Max(1, Ceil(Left))]);
  StageText(X, TOP + 162, 18, S, STAGE_AMBER, FadeIn, taLeft, true, W);
end;

procedure TScreenNext.DrawSeats;
var
  CountIndex, Count, I: integer;
  Places: array[0..MAX_QUEUE_SINGERS - 1] of TSinger;
  HasMic: TBooleanDynArray;
  X, W, A: single;
  Col: TRGB;
  Duet: boolean;
begin
  Duet := CatSongs.Song[Index].isDuet;
  QueueSeats(Item, Duet, CountIndex, Places);
  Count := IPlayersVals[CountIndex];
  AudioInputProcessor.CheckPlayersConfig(Count, HasMic);
  W := Min(140, (LEFT_W - (Count - 1) * 8) / Count);
  A := FadeIn;
  for I := 0 to Count - 1 do
  begin
    X := LEFT_X + I * (W + 8);
    Col := GetPlayerColor(EnsureRange(Ini.PlayerColor[I], 1, Length(IPlayerColorTranslated)));
    StageRect(X, SEATS_Y, W, SEATS_H, 10, StageMix(STAGE_PANEL, Col, 0.25), A);
    StageRect(X, SEATS_Y + SEATS_H - 5, W, 5, 2.5, Col, A);
    DrawSingerAvatar(Places[I], Col, X + W / 2 - StageW(20), SEATS_Y + 9, 40, A);
    StageText(X + W / 2, SEATS_Y + 53, 19, Places[I].Name, STAGE_WHITE, A, taCenter, true, W - 10);
    if (I <= High(HasMic)) and HasMic[I] then
      StageText(X + W / 2, SEATS_Y + 77, 14, Format(Language.Translate('SONG_SINGERS_MIC'), [I + 1]), STAGE_TEXT, 0.85 * A,
          taCenter, false, W - 10)
    else
      StageText(X + W / 2, SEATS_Y + 77, 14, Language.Translate('SONG_SINGERS_NO_MIC'), STAGE_CORAL, A, taCenter, true, W - 10);
  end;
  if Length(Item.Singers) = 0 then
    StageText(LEFT_X, SEATS_Y - 20, 14, Language.Translate('QUEUE_ANYONE_HINT'), STAGE_MUTED, A, taLeft, false, LEFT_W);
end;

procedure TScreenNext.DrawButtons;
const
  CAPTIONS: array[TNextButton] of string = ('QUEUE_START', 'QUEUE_WAIT', 'QUEUE_LATER', 'QUEUE_REMOVE', 'QUEUE_SONGS', 'FINALE_BUTTON');
var
  B: TNextButton;
  X, Y, W, H, F: single;
  Col: TRGB;
  S: UTF8String;
begin
  for B := Low(B) to High(B) do
  begin
    if not Offers(B) then
      Continue;
    ButtonRect(B, X, Y, W, H);
    F := Ord(B = Focus);
    if F > 0 then
      Col := STAGE_CORAL
    else
      Col := STAGE_PANEL;
    StageButton(X, Y, W, H, Col, 1, F);
    S := Language.Translate(CAPTIONS[B]);
    if (B = nbWait) and Waiting then
      S := Language.Translate('QUEUE_GO_ON');
    // the time runs along the button
    if (B = nbStart) and not Waiting then
      StageRect(X + StageW(8), Y + H - 6, (W - StageW(16)) * EnsureRange(Left / HANDOVER_TIME, 0, 1), 2.5, 1.2, STAGE_WHITE, 0.8);
    StageText(X + W / 2, Y + 8, 18, S, STAGE_WHITE, 1, taCenter, true, W - 10);
  end;
end;

// place of the QR code, below the list
function PhonesY(Count: integer): single;
begin
  if Count <= 0 then
    Result := TOP
  else
    Result := TOP + 46 + 44 * Min(3, Count) + 20 * Ord(Count > 3) + 16;
end;

procedure TScreenNext.DrawRest;
var
  Items: TQueueItems;
  I, Rows: integer;
  Y: single;
begin
  Items := QueueItems;
  Rows := 6;
  if RemoteActive then
  begin
    Rows := 3;
    Y := PhonesY(Length(Items) - 1);
    DrawPhonesQr(RIGHT_X + (RIGHT_W - StageW(QR_SIZE)) / 2, Y, QR_SIZE, 1);
    StageText(RIGHT_X + RIGHT_W / 2, Y + QR_SIZE + 6, 16, Language.Translate('QUEUE_SCAN'), STAGE_TEXT, 1, taCenter, true, RIGHT_W);
  end;
  if Length(Items) < 2 then
    Exit;
  StageRect(RIGHT_X, TOP, RIGHT_W, 46 + 44 * Min(Rows, Length(Items) - 1) + 20 * Ord(Length(Items) > Rows + 1), 14, STAGE_PANEL, 0.75);
  StageText(RIGHT_X + StageW(16), TOP + 12, 17, Language.Translate('QUEUE_AFTER_THAT'), STAGE_MUTED, 1, taLeft, true, RIGHT_W - 24);
  Y := TOP + 40;
  for I := 1 to Min(Rows, High(Items)) do
  begin
    StageText(RIGHT_X + StageW(16), Y, 17, Items[I].Title, STAGE_WHITE, 1, taLeft, true, RIGHT_W - StageW(30));
    StageText(RIGHT_X + StageW(16), Y + 19, 14, QueueNames(Items[I].Singers), STAGE_MUTED, 1, taLeft, false, RIGHT_W - StageW(30));
    Y := Y + 44;
  end;
  if High(Items) > Rows then
    StageText(RIGHT_X + StageW(16), Y, 14, Format(Language.Translate('QUEUE_MORE'), [High(Items) - Rows]), STAGE_MUTED, 1);
end;

function TScreenNext.Draw: boolean;
var
  X: single;
begin
  Result := true;
  if Display.NextScreen = @ScreenNext then
    Prepare;
  StageBackground;
  Renderer.Blend := true;
  FadeIn := Approach(FadeIn, 1, 9);
  if HasItem and (Index >= 0) and (Index <= High(CatSongs.Song)) then
  begin
    DrawSong;
    DrawSeats;
  end
  else if not HasItem then
  begin
    StageText(LEFT_X, TOP, 34, Language.Translate('QUEUE_EMPTY'), STAGE_WHITE, FadeIn, taLeft, true, LEFT_W);
    StageText(LEFT_X, TOP + 46, 19, Language.Translate('QUEUE_EMPTY_HINT'), STAGE_MUTED, FadeIn, taLeft, false, LEFT_W);
  end;
  DrawButtons;
  DrawRest;
  if (Ini.ShowScores > 0) and HasItem then
    DrawTonight(LEFT_X, BUTTON_Y + BUTTON_H + 12, LEFT_W, FadeIn);
  X := LEFT_X;
  if HasItem then
  begin
    X := X + StageHint(X, 564, 'Enter', 'A', Language.Translate('SONG_FILTER_CHOOSE'));
    X := X + StageHint(X, 564, 'Space', '', Language.Translate('QUEUE_WAIT'));
  end;
  if not HasItem and Offers(nbFinale) then
    X := X + StageHint(X, 564, 'Enter', 'A', Language.Translate('SONG_FILTER_CHOOSE'));
  StageHint(X, 564, 'Esc', 'B', Language.Translate('QUEUE_SONGS_LONG'));
end;

end.
