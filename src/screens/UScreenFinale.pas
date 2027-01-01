// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * The end of the evening: the places are revealed from the last to the first, then the
 * awards. It goes on by itself, so nobody has to stay at the keyboard.
 *}
unit UScreenFinale;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UConfetti,
  UMenu,
  UScreenSongBoard,
  UUnicodeUtils;

type
  TFinalePage = (fpIntro, fpRest, fpPlaces, fpAwards);

  TFinaleStep = record
    Page:    TFinalePage;
    Index:   integer; // fpRest, fpAwards: first entry. fpPlaces: all from this one on are visible
    Seconds: single;  // until the next step, 0: stays
  end;

  TScreenFinale = class(TMenu)
    private
      Evening:  TEveningResult;
      Awards:   array of record
        Title, Who, Detail: UTF8String;
      end;
      Steps:    array of TFinaleStep;
      Step:     integer;
      Age:      single; // of this step
      Shown:    array[0..4] of single; // since the place was revealed, < 0: hidden
      Faces:    array of UTF8String; // in the order of the alphabet, the places are a secret
      AwardsPerPage: integer;
      Winners:  integer; // more than one if they have the same points
      Confetti: TConfetti;
      procedure AddStep(Page: TFinalePage; Index: integer; Seconds: single);
      procedure GoToStep(Index: integer);
      procedure Leave;
      function  WinnerText: UTF8String;
      procedure DrawIntro;
      procedure DrawRest(First: integer);
      procedure DrawPlaces;
      procedure DrawColumn(I: integer; X, W: single);
      procedure DrawAwards(First: integer);
    public
      // shows the screen if somebody has been singing
      procedure Open;
      function  PlacesShown: boolean;
      function  ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean; override;
      function  ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean; override;
      procedure OnShow; override;
      procedure OnHide; override;
      function  Draw: boolean; override;
  end;

implementation

uses
  Math,
  sdl2,
  SysUtils,
  UCommon,
  UDisplay,
  UGraphic,
  UIni,
  ULanguage,
  UMusic,
  UQueue,
  URanking,
  URenderer,
  UScreenSongSingers,
  UStage;

const
  REST_COUNT  = 12; // on one page
  AWARD_COUNT = 9;
  MARGIN = 48;

procedure TScreenFinale.AddStep(Page: TFinalePage; Index: integer; Seconds: single);
begin
  SetLength(Steps, Length(Steps) + 1);
  Steps[High(Steps)].Page := Page;
  Steps[High(Steps)].Index := Index;
  Steps[High(Steps)].Seconds := Seconds;
end;

procedure TScreenFinale.Open;
var
  I, J, Count: integer;
begin
  if not BoardEveningResult(Evening) then
    Exit;
  SetLength(Faces, Length(Evening.Places));
  for I := 0 to High(Faces) do
  begin
    J := I;
    while (J > 0) and (UTF8CompareText(Evening.Places[I].Name, Faces[J - 1]) < 0) do
    begin
      Faces[J] := Faces[J - 1];
      Dec(J);
    end;
    Faces[J] := Evening.Places[I].Name;
  end;
  Winners := 0;
  while (Winners < Length(Evening.Places)) and (Evening.Places[Winners].Place = 1) do
    Inc(Winners);
  SetLength(Awards, 0);
  SetLength(Awards, Length(Evening.Awards));
  for I := 0 to High(Awards) do
    AwardText(Evening.Awards[I], Evening.Names, Awards[I].Title, Awards[I].Who, Awards[I].Detail);

  SetLength(Steps, 0);
  AddStep(fpIntro, 0, 5);
  // the last ones first
  Count := Length(Evening.Places);
  if Count > TOP_PLACES then
    for I := (Count - TOP_PLACES - 1) div REST_COUNT downto 0 do
      AddStep(fpRest, TOP_PLACES + I * REST_COUNT, 7);
  Count := Min(Count, TOP_PLACES);
  AddStep(fpPlaces, Count, 2);
  for I := Count - 1 downto 0 do
    // the same points are the same place, they are shown together
    if (I = 0) or (Evening.Places[I].Place <> Evening.Places[I - 1].Place) then
      AddStep(fpPlaces, I, 3.5);
  Steps[High(Steps)].Seconds := 9; // the winner
  // the same number on each page
  Count := (Length(Awards) + AWARD_COUNT - 1) div AWARD_COUNT;
  AwardsPerPage := (Length(Awards) + Count - 1) div Max(1, Count);
  I := 0;
  while I < Length(Awards) do
  begin
    AddStep(fpAwards, I, 12);
    Inc(I, AwardsPerPage);
  end;
  Steps[High(Steps)].Seconds := 0;
  Step := 0;
  Age := 0;
  for I := 0 to High(Shown) do
    Shown[I] := -1;
  Confetti.Clear;
  AudioPlayback.PlaySound(SoundLib.Start);
  Display.FadeTo(@ScreenFinale);
end;

function TScreenFinale.PlacesShown: boolean;
begin
  Result := (Steps <> nil) and ((Steps[Step].Page = fpAwards) or ((Steps[Step].Page = fpPlaces) and (Steps[Step].Index = 0)));
end;

procedure TScreenFinale.OnShow;
begin
  inherited;
  SoundLib.PauseBgMusic;
  Age := 0;
  Display.SetCursor;
end;

procedure TScreenFinale.OnHide;
begin
  inherited;
  AudioPlayback.StopSound(SoundLib.Applause);
end;

procedure TScreenFinale.GoToStep(Index: integer);
var
  I: integer;
  Forward_: boolean;
begin
  Index := EnsureRange(Index, 0, High(Steps));
  if Index = Step then
    Exit;
  Forward_ := Index > Step;
  Step := Index;
  Age := 0;
  for I := 0 to High(Shown) do
    if (Steps[Step].Page < fpPlaces) or ((Steps[Step].Page = fpPlaces) and (I < Steps[Step].Index)) then
      Shown[I] := -1
    else if Shown[I] < 0 then
      Shown[I] := 0;
  if Forward_ and (Steps[Step].Page = fpPlaces) and (Steps[Step].Index = 0) then
  begin
    Confetti.Throw(250, 150, 70);
    Confetti.Throw(400, 110, 110);
    Confetti.Throw(550, 150, 70);
    AudioPlayback.PlaySound(SoundLib.Applause);
  end
  else
    AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TScreenFinale.Leave;
begin
  AudioPlayback.PlaySound(SoundLib.Back);
  Display.FadeTo(@ScreenSong);
end;

function TScreenFinale.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean;
begin
  Result := true;
  if not PressedDown then
    Exit;
  case PressedKey of
    SDLK_Q:
      Result := false;
    SDLK_ESCAPE, SDLK_BACKSPACE:
      Leave;
    SDLK_RETURN, SDLK_SPACE:
      if Step < High(Steps) then
        GoToStep(Step + 1)
      else
        Leave;
    SDLK_RIGHT:
      GoToStep(Step + 1);
    SDLK_LEFT:
      GoToStep(Step - 1);
  end;
end;

function TScreenFinale.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
begin
  Result := true;
  if not BtnDown then
    Exit;
  if MouseButton = SDL_BUTTON_LEFT then
    Result := ParseInput(SDLK_RETURN, 0, true)
  else if MouseButton = SDL_BUTTON_RIGHT then
    Result := ParseInput(SDLK_ESCAPE, 0, true);
end;

{ drawing }

function TScreenFinale.WinnerText: UTF8String;
var
  List: TQueueNames;
  I: integer;
begin
  if Winners = 1 then
    Exit(Format(Language.Translate('FINALE_WINNER'), [Evening.Places[0].Name]));
  SetLength(List, Winners);
  for I := 0 to Winners - 1 do
    List[I] := Evening.Places[I].Name;
  Result := Format(Language.Translate('FINALE_WINNERS'), [QueueNames(List)]);
end;

procedure TScreenFinale.DrawIntro;
var
  S, T: UTF8String;
  A: single;
  I, N: integer;
  W: single;
begin
  A := EaseOut(Age * 2);
  StageText(400, 170 - 12 * A, 52, Language.Translate('FINALE_TITLE'), STAGE_WHITE, A, taCenter, true, 720);
  if Evening.Facts.Songs = 1 then
    S := Language.Translate('FINALE_SONG')
  else
    S := Format(Language.Translate('FINALE_SONGS'), [Evening.Facts.Songs]);
  if Evening.Facts.Singers = 1 then
    T := Language.Translate('FINALE_SINGER')
  else
    T := Format(Language.Translate('FINALE_SINGERS'), [Evening.Facts.Singers]);
  A := EaseOut((Age - 0.5) * 2);
  StageText(400, 232, 28, S + ', ' + T, STAGE_AMBER, A, taCenter, true, 720);
  // everybody who was there, not in the order of the places
  N := Min(10, Length(Faces));
  W := StageW(62);
  for I := 0 to N - 1 do
  begin
    A := EaseOutBack(Clamp01((Age - 0.9 - 0.08 * I) * 3));
    DrawSingerAvatar(SingerOf(Faces[I]), STAGE_LINE,
        400 + (I - N / 2) * W + StageW(4), 300 + 20 * (1 - A), 54, Clamp01(A));
  end;
  StageText(400, 388, 22, Language.Translate('FINALE_READY'), STAGE_TEXT, EaseOut((Age - 1.8) * 2), taCenter, false, 720);
end;

procedure TScreenFinale.DrawRest(First: integer);
const
  W = 346;
  H = 56;
var
  I, Last: integer;
  X, Y, A: single;
  S: UTF8String;
begin
  Last := Min(First + REST_COUNT, Length(Evening.Places)) - 1;
  if Evening.Places[First].Place = Evening.Places[Last].Place then
    S := Format(Language.Translate('FINALE_REST_ONE'), [Evening.Places[First].Place])
  else
    S := Format(Language.Translate('FINALE_REST'), [Evening.Places[First].Place, Evening.Places[Last].Place]);
  StageText(MARGIN, 44, 36, S, STAGE_WHITE, EaseOut(Age * 3), taLeft, true, 700);
  for I := First to Last do
  begin
    A := EaseOut((Age - 0.12 * (Last - I)) * 3);
    X := MARGIN + ((I - First) div 6) * (W + 12);
    Y := 118 + ((I - First) mod 6) * (H + 10) + 10 * (1 - A);
    StageRect(X, Y, W, H, 11, STAGE_PANEL, 0.9 * A);
    DrawPlace(Evening.Places[I].Place, X + StageW(24), Y + H / 2, 13, A);
    DrawSingerAvatar(SingerOf(Evening.Places[I].Name), STAGE_LINE, X + StageW(46), Y + 8, 40, A);
    StageText(X + StageW(98), Y + 15, 22, Evening.Places[I].Name, STAGE_WHITE, A, taLeft, true, W - StageW(98) - 82);
    StageText(X + W - 14, Y + 15, 22, IntToStr(Evening.Places[I].Value), STAGE_TEXT, A, taRight, true);
  end;
end;

procedure TScreenFinale.DrawColumn(I: integer; X, W: single);
const
  BASE = 528;
  HEIGHTS: array[1..5] of single = (232, 180, 138, 106, 82);
  COLORS: array[1..5] of TRGB = ((R: 1.000; G: 0.722; B: 0.302), (R: 0.62; G: 0.67; B: 0.80), (R: 0.80; G: 0.50; B: 0.32),
      (R: 0.247; G: 0.278; B: 0.439), (R: 0.247; G: 0.278; B: 0.439));
var
  Place: integer;
  Rise, H, A, Y, Size: single;
  Ink: TRGB;
  S: UTF8String;
begin
  Place := EnsureRange(Evening.Places[I].Place, 1, 5);
  if Shown[I] < 0 then
  begin
    // still a secret
    StageRect(X, BASE - 46, W, 46, 10, STAGE_PANEL, 0.8);
    StageText(X + W / 2, BASE - 38, 28, IntToStr(Place), STAGE_MUTED, 0.8, taCenter, true);
    Exit;
  end;
  Rise := EaseOutBack(Clamp01(Shown[I] * 1.5));
  H := 46 + (HEIGHTS[Place] - 46) * Rise;
  Y := BASE - H;
  A := EaseOut((Shown[I] - 0.35) * 3);
  if Place = 1 then
    StageGlow(X + W / 2, Y - 60, 190, STAGE_AMBER, 0.28 * A);
  StageGradient(X, Y, W, H, 10, COLORS[Place], StageMix(COLORS[Place], STAGE_INK2, 0.55), 1, 1);
  Ink := STAGE_INK;
  if Place > 3 then
    Ink := STAGE_WHITE;
  StageText(X + W / 2, Y + 6, 38, IntToStr(Place), Ink, 0.9, taCenter, true);
  if H > 100 then
  begin
    if Evening.Places[I].Songs = 1 then
      S := Language.Translate('FINALE_SONG')
    else
      S := Format(Language.Translate('FINALE_SONGS'), [Evening.Places[I].Songs]);
    StageText(X + W / 2, BASE - 28, 15, S, STAGE_WHITE, 0.9 * A, taCenter, false, W - 10);
  end;

  Size := 64;
  if Place = 1 then
    Size := 84;
  StageText(X + W / 2, Y - 28, 20, IntToStr(Evening.Places[I].Value), STAGE_AMBER, A, taCenter, true);
  StageText(X + W / 2, Y - 52, 21, Evening.Places[I].Name, STAGE_WHITE, A, taCenter, true, W);
  DrawSingerAvatar(SingerOf(Evening.Places[I].Name), STAGE_LINE, X + W / 2 - StageW(Size) / 2, Y - 62 - Size - 10 * (1 - A), Size, A);
end;

procedure TScreenFinale.DrawPlaces;
const
  // from left to right, the winner is in the middle
  ORDER: array[0..4] of integer = (3, 1, 0, 2, 4);
  W   = 132;
  GAP = 10;
var
  I, Count: integer;
  X, A: single;
begin
  Count := Min(TOP_PLACES, Length(Evening.Places));
  if PlacesShown then
  begin
    A := EaseOut((Age - 0.5) * 2);
    StageText(400, 36, 38, WinnerText, STAGE_AMBER, A, taCenter, true, 720);
  end
  else
  begin
    StageText(400, 40, 32, Language.Translate('FINALE_PLACES'), STAGE_WHITE, 1, taCenter, true, 720);
    StageText(400, 80, 17, Language.Translate('BOARD_TONIGHT_HINT'), STAGE_MUTED, 1, taCenter, false, 720);
  end;
  X := 400 - (Count * W + (Count - 1) * GAP) / 2;
  for I := 0 to High(ORDER) do
    if ORDER[I] < Count then
    begin
      DrawColumn(ORDER[I], X, W);
      X := X + W + GAP;
    end;
end;

procedure TScreenFinale.DrawAwards(First: integer);
const
  COLS = 3;
  GAP  = 12;
  H    = 132;
var
  I, N, InRow: integer;
  X, Y, W, A, TX: single;
  Award: TAward;
  Singer: integer;
begin
  StageText(MARGIN, 36, 36, Language.Translate('FINALE_AWARDS'), STAGE_WHITE, EaseOut(Age * 3), taLeft, true, 300);
  StageText(800 - MARGIN, 50, 18, WinnerText, STAGE_AMBER, EaseOut(Age * 3), taRight, true, 400);
  N := Min(AwardsPerPage, Length(Awards) - First);
  W := (800 - 2 * MARGIN - (COLS - 1) * GAP) / COLS;
  for I := 0 to N - 1 do
  begin
    A := EaseOut((Age - 0.3 - 0.45 * I) * 3);
    if A <= 0 then
      Continue;
    // the last row is in the middle
    InRow := Min(COLS, N - (I div COLS) * COLS);
    X := 400 - (InRow * W + (InRow - 1) * GAP) / 2 + (I mod COLS) * (W + GAP);
    Y := 100 + (I div COLS) * (H + GAP) + 14 * (1 - A);
    Award := Evening.Awards[First + I];
    StageShadow(X, Y + 4, W, H, 20, STAGE_BLACK, 0.35 * A);
    StageRect(X, Y, W, H, 13, STAGE_PANEL, A);
    StageStar(X + StageW(20), Y + 22, 7.5, STAGE_AMBER, A);
    StageText(X + StageW(34), Y + 11, 17, Awards[First + I].Title, STAGE_AMBER, A, taLeft, true, W - StageW(46));
    Singer := Award.Person;
    DrawSingerAvatar(SingerOf(Evening.Names[Singer]), STAGE_LINE, X + StageW(13), Y + 42, 44, A);
    TX := X + StageW(67);
    if Award.Other >= 0 then
    begin
      DrawSingerAvatar(SingerOf(Evening.Names[Award.Other]), STAGE_LINE, X + StageW(61), Y + 42, 44, A);
      TX := X + StageW(114);
    end;
    StageText(TX, Y + 52, 21, Awards[First + I].Who, STAGE_WHITE, A, taLeft, true, X + W - TX - 8);
    StageText(X + StageW(14), Y + 98, 15, Awards[First + I].Detail, STAGE_TEXT, 0.9 * A, taLeft, false, W - StageW(26));
  end;
end;

function TScreenFinale.Draw: boolean;
var
  X: single;
  I: integer;
begin
  Result := true;
  StageBackground;
  Renderer.Blend := true;
  if Steps = nil then
    Exit;
  // the time starts when the screen is there
  if Display.CurrentScreen = @ScreenFinale then
  begin
    Age := Age + StageDelta;
    for I := 0 to High(Shown) do
      if Shown[I] >= 0 then
        Shown[I] := Shown[I] + StageDelta;
    if not Assigned(Display.NextScreen) and (Steps[Step].Seconds > 0) and (Age >= Steps[Step].Seconds) then
      GoToStep(Step + 1);
  end;
  case Steps[Step].Page of
    fpIntro:  DrawIntro;
    fpRest:   DrawRest(Steps[Step].Index);
    fpPlaces: DrawPlaces;
    fpAwards: DrawAwards(Steps[Step].Index);
  end;
  Confetti.Draw;

  X := MARGIN;
  if Step < High(Steps) then
    X := X + StageHint(X, 564, 'Enter', 'A', Language.Translate('FINALE_NEXT'))
  else
    StageText(800 - MARGIN, 563, 17, Language.Translate('FINALE_THANKS'), STAGE_TEXT, EaseOut((Age - 1) * 2), taRight, true, 380);
  if Step > 0 then
    X := X + StageHint(X, 564, '<', '', Language.Translate('FINALE_BACK'));
  StageHint(X, 564, 'Esc', 'B', Language.Translate('QUEUE_SONGS_LONG'));
end;

end.
