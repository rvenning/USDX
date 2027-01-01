// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * Tiles of the main menu for themes with Look=Stage.
 * TScreenMain keeps its buttons (they define the interactions and what the mouse can hit),
 * this unit defines where they are and how they look.
 *}
unit UScreenMainStage;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

type
  TMainTile = record
    X, Y, W, H: single;
  end;

const
  MAIN_TILES = 9;
  MAIN_CAREER = 8;

function  MainStageTile(Index: integer): TMainTile;

// next tile in this direction. DX, DY: -1, 0, 1
function  MainStageMove(Index, DX, DY: integer): integer;

procedure MainStageDraw(Selected: integer; const Description: UTF8String);

implementation

uses
  Math,
  SysUtils,
  UCommon,
  UCoverCache,
  UGraphic,
  UIni,
  ULanguage,
  URenderer,
  USong,
  USongs,
  UStage;

const
  LEFT_X = 40;
  TOP_Y  = 128;
  GAP    = 14;
  BIG_H  = 300;
  LOW_H  = 74;
  COVERS = 4;
  COVER_SECONDS = 5;

  Captions: array[0..MAIN_TILES-1] of string = (
    'SING_SING', 'SING_MULTI', 'SING_JUKEBOX', 'SING_STATS', 'SING_EDITOR', 'SING_OPTIONS', 'SING_ABOUT', 'SING_EXIT',
    'CAREER_TITLE');

type
  TShownCover = record
    Song, Next: integer;
    Since: double;
  end;

var
  Focus:  array[0..MAIN_TILES-1] of single;
  Shown:  array[0..COVERS-1] of TShownCover;
  Amount: integer = -1; // songs when the covers were chosen

function MainStageTile(Index: integer): TMainTile;
var
  Gx, Hero, Side, Low: single;
begin
  Gx := StageW(GAP);
  Hero := (800 - 2 * LEFT_X) * 0.62;
  Side := 800 - 2 * LEFT_X - Hero - Gx;
  Low := (800 - 2 * LEFT_X - 4 * Gx) / 5;
  Result.X := LEFT_X;
  Result.Y := TOP_Y;
  Result.W := Hero;
  Result.H := BIG_H;
  case Index of
    1, 2, MAIN_CAREER:
      begin
        Result.X := LEFT_X + Hero + Gx;
        Result.W := Side;
        Result.H := (BIG_H - 2 * GAP) / 3;
        Result.Y := TOP_Y + (Index mod MAIN_CAREER) * (Result.H + GAP);
      end;
    3..7:
      begin
        Result.X := LEFT_X + (Index - 3) * (Low + Gx);
        Result.Y := TOP_Y + BIG_H + GAP;
        Result.W := Low;
        Result.H := LOW_H;
      end;
  end;
end;

function MainStageMove(Index, DX, DY: integer): integer;
begin
  Result := Index;
  if DX > 0 then
    case Index of
      0: Result := MAIN_CAREER;
      1, 2, MAIN_CAREER: Result := 0;
      7: Result := 3;
      else Result := Index + 1;
    end
  else if DX < 0 then
    case Index of
      0: Result := MAIN_CAREER;
      1, 2, MAIN_CAREER: Result := 0;
      3: Result := 7;
      else Result := Index - 1;
    end
  else if DY > 0 then
    case Index of
      0: Result := 3;
      MAIN_CAREER: Result := 1;
      1: Result := 2;
      2: Result := 6;
      3..5: Result := 0;
      else Result := MAIN_CAREER;
    end
  else if DY < 0 then
    case Index of
      0: Result := 3;
      MAIN_CAREER: Result := 6;
      1: Result := MAIN_CAREER;
      2: Result := 1;
      3..5: Result := 0;
      else Result := 2;
    end;
end;

{ icons, drawn in a square with the center X, Y and the half height R }

procedure IconMic(X, Y, R: single; const Col: TRGB; Alpha: single);
begin
  StageRect(X - StageW(R * 0.32), Y - R, StageW(R * 0.64), R * 1.15, R * 0.32, Col, Alpha);
  StageArc(X, Y - R * 0.1, R * 0.62, R * 0.15, 0, Pi, Col, Alpha);
  StageRect(X - StageW(R * 0.075), Y + R * 0.5, StageW(R * 0.15), R * 0.42, 0, Col, Alpha);
  StageRect(X - StageW(R * 0.4), Y + R * 0.86, StageW(R * 0.8), R * 0.15, R * 0.075, Col, Alpha);
end;

procedure Icon(Index: integer; X, Y, R: single; const Col: TRGB; Alpha: single);
var
  I: integer;
  A: single;
const
  Heights: array[0..2] of single = (0.7, 1.7, 1.2);
begin
  case Index of
    0: IconMic(X, Y, R, Col, Alpha);
    1: // singers
      for I := -1 to 1 do
      begin
        A := R * (1 - 0.18 * Abs(I));
        StageDisc(X + StageW(I * R * 0.85), Y - A * 0.45, A * 0.3, Col, Alpha * (1 - 0.3 * Abs(I)));
        StageRect(X + StageW(I * R * 0.85 - A * 0.38), Y - A * 0.02, StageW(A * 0.76), A * 0.82, A * 0.34, Col, Alpha * (1 - 0.3 * Abs(I)));
      end;
    2: // record
      begin
        StageArc(X, Y, R * 0.9, R * 0.16, 0, 2 * Pi, Col, Alpha);
        StageArc(X, Y, R * 0.6, R * 0.07, StageTime, StageTime + 2, Col, 0.7 * Alpha);
        StageArc(X, Y, R * 0.6, R * 0.07, StageTime + Pi, StageTime + Pi + 2, Col, 0.7 * Alpha);
        StageDisc(X, Y, R * 0.26, Col, Alpha);
      end;
    3: // bars
      for I := 0 to 2 do
        StageRect(X + StageW(R * (-0.8 + I * 0.6)), Y + R * 0.85 - R * Heights[I], StageW(R * 0.4), R * Heights[I], R * 0.1, Col, Alpha);
    4: // note
      begin
        StageDisc(X - StageW(R * 0.35), Y + R * 0.55, R * 0.32, Col, Alpha);
        StageRect(X - StageW(R * 0.17), Y - R * 0.85, StageW(R * 0.15), R * 1.4, 0, Col, Alpha);
        StageRect(X - StageW(R * 0.17), Y - R * 0.85, StageW(R * 0.85), R * 0.3, R * 0.08, Col, Alpha);
      end;
    5: // sliders
      for I := 0 to 2 do
      begin
        A := Y + R * (-0.6 + I * 0.6);
        StageRect(X - StageW(R * 0.85), A - R * 0.06, StageW(R * 1.7), R * 0.12, R * 0.06, Col, 0.7 * Alpha);
        StageDisc(X + StageW(R * (0.4 - 0.75 * Ord(I = 1))), A, R * 0.21, Col, Alpha);
      end;
    6: // info
      begin
        StageArc(X, Y, R * 0.85, R * 0.14, 0, 2 * Pi, Col, Alpha);
        StageDisc(X, Y - R * 0.38, R * 0.12, Col, Alpha);
        StageRect(X - StageW(R * 0.09), Y - R * 0.13, StageW(R * 0.18), R * 0.62, R * 0.05, Col, Alpha);
      end;
    7: // power
      begin
        StageArc(X, Y, R * 0.8, R * 0.16, -Pi / 2 + 0.65, 1.5 * Pi - 0.65, Col, Alpha);
        StageRect(X - StageW(R * 0.08), Y - R * 0.95, StageW(R * 0.16), R * 0.85, R * 0.08, Col, Alpha);
      end;
    MAIN_CAREER:
      StageStar(X, Y, R * 1.15, Col, Alpha, 0.12 * Sin(StageTime * 1.3));
  end;
end;

function RandomCover: integer;
var
  I: integer;
begin
  Result := -1;
  for I := 1 to 20 do
  begin
    Result := Random(Songs.SongList.Count);
    if TSong(Songs.SongList[Result]).Cover.IsSet then
      Exit;
  end;
end;

procedure DrawSongCover(Index: integer; X, Y, H, Alpha: single);
var
  State: TCoverState;
  Average: TRGB;
  Texture: TTexture;
  Song: TSong;
begin
  if (Index < 0) or (Index >= Songs.SongList.Count) or (Alpha <= 0) then
    Exit;
  Song := TSong(Songs.SongList[Index]);
  if not Song.Cover.IsSet then
    Exit;
  Texture := CoverCacheGet(Song.Path.Append(Song.Cover), COVER_SMALL, State, Average);
  if Texture <> nil then
    StageTexture(Texture, X, Y, StageW(H), H, Alpha);
end;

// some covers of the library, one of them is replaced from time to time
procedure DrawCovers(X, Y, W: single);
var
  I: integer;
  CX, CY, H, T: single;
begin
  if Songs.SongList.Count = 0 then
    Exit;
  if Amount <> Songs.SongList.Count then
  begin
    Amount := Songs.SongList.Count;
    for I := 0 to COVERS - 1 do
    begin
      Shown[I].Song := RandomCover;
      Shown[I].Next := RandomCover;
      Shown[I].Since := StageTime + I * COVER_SECONDS / COVERS;
    end;
  end;
  H := Min(118, (W - StageW(12)) / 2 / StageAspect);
  for I := 0 to COVERS - 1 do
  begin
    CX := X + W - StageW((2 - I mod 2) * (H + 12) - 12);
    CY := Y + (I div 2) * (H + 12) + 2.5 * Sin(StageTime * 0.9 + I * 1.7);
    StageShadow(CX, CY + 5, StageW(H), H, 18, STAGE_BLACK, 0.4);
    StageRect(CX, CY, StageW(H), H, H * 0.075, STAGE_INK, 0.35);
    T := StageTime - Shown[I].Since - COVER_SECONDS;
    DrawSongCover(Shown[I].Song, CX, CY, H, 1);
    if T > -1 then
      // request it before it is needed
      DrawSongCover(Shown[I].Next, CX, CY, H, Max(0.004, Clamp01(T / 0.7)));
    if T > 0.7 then
    begin
      Shown[I].Song := Shown[I].Next;
      Shown[I].Next := RandomCover;
      Shown[I].Since := StageTime;
    end;
  end;
end;

procedure DrawTile(Index: integer; Selected: boolean);
var
  T: TMainTile;
  Col, Text: TRGB;
  F, Grow, Target: single;
  Caption: UTF8String;
begin
  Target := 0;
  if Selected then
    Target := 1;
  Focus[Index] := Approach(Focus[Index], Target, 14);
  F := Focus[Index];
  T := MainStageTile(Index);
  Grow := F * 4;
  if Index in [3..7] then
    Grow := F * 2.5;
  T.X := T.X - StageW(Grow);
  T.W := T.W + 2 * StageW(Grow);
  T.Y := T.Y - Grow;
  T.H := T.H + 2 * Grow;
  Caption := Language.Translate(Captions[Index]);

  Col := STAGE_PANEL;
  case Index of
    0: Col := STAGE_CORAL;
    1: Col := STAGE_TEAL;
    2: Col := STAGE_AMBER;
    MAIN_CAREER: Col := StageColor(0.62, 0.36, 0.92);
  end;
  StageShadow(T.X, T.Y + 6, T.W, T.H, 26, STAGE_BLACK, 0.45);
  if F > 0.01 then
    StageShadow(T.X, T.Y, T.W, T.H, 46, StageMix(Col, STAGE_WHITE, 0.15), (0.45 + 0.1 * Sin(StageTime * 2.4)) * F);
  Text := STAGE_TEXT;
  if Index = 0 then
    StageGradient(T.X, T.Y, T.W, T.H, 18, StageMix(Col, STAGE_AMBER, 0.22), StageMix(Col, STAGE_INK, 0.28), 1, 1)
  else if not (Index in [3..7]) then
    StageGradient(T.X, T.Y, T.W, T.H, 18, StageMix(Col, STAGE_INK, 0.30), StageMix(Col, STAGE_INK, 0.58), 1, 1)
  else
    StageGradient(T.X, T.Y, T.W, T.H, 14, StageMix(StageMix(Col, STAGE_LINE, F * 0.8), STAGE_WHITE, 0.04), StageMix(Col, STAGE_LINE, F * 0.6), 0.96, 0.96);

  case Index of
    0:
      begin
        DrawCovers(T.X + T.W * 0.42, T.Y + 26, T.W * 0.58 - StageW(26));
        Icon(0, T.X + StageW(62), T.Y + 74, 38, STAGE_WHITE, 0.96);
        StageText(T.X + StageW(26), T.Y + T.H - 104, 58, Caption, Text, 1, taLeft, true, T.W * 0.42);
        if Songs.SongList.Count > 0 then
          StageText(T.X + StageW(28), T.Y + T.H - 42, 18, IntToStr(Songs.SongList.Count) + ' ' + Language.Translate('SING_SONGS_IN_CAT'),
            Text, 0.85, taLeft, false, T.W * 0.4);
      end;
    1, 2, MAIN_CAREER:
      begin
        Icon(Index, T.X + StageW(46), T.Y + T.H / 2, 22, STAGE_WHITE, 0.96);
        StageText(T.X + StageW(86), T.Y + T.H / 2 - 18, 28, Caption, Text, 1, taLeft, true, T.W - StageW(98));
      end;
    else
      begin
        Icon(Index, T.X + T.W / 2, T.Y + 26, 13, StageMix(STAGE_MUTED, STAGE_WHITE, F), 1);
        StageText(T.X + T.W / 2, T.Y + T.H - 27, 17, Caption, Text, 0.85 + 0.15 * F, taCenter, true, T.W - StageW(12));
      end;
  end;
  if F > 0.01 then
    StageOutline(T.X - StageW(4), T.Y - 4, T.W + StageW(8), T.H + 8, IfThen(Index in [3..7], 17, 21), 2.4, STAGE_TEXT, F);
end;

procedure MainStageDraw(Selected: integer; const Description: UTF8String);
var
  I, Bar: integer;
  X, H: single;
begin
  // word mark with a small equalizer
  for Bar := 0 to 4 do
  begin
    H := 14 + 10 * Sin(StageTime * (2.1 + Bar * 0.37) + Bar * 1.3) + 5 * Sin(StageTime * 5.3 + Bar * 2.1);
    StageRect(LEFT_X + StageW(Bar * 9), 70 - H / 2, StageW(5.5), H, 2.7, StageMix(STAGE_CORAL, STAGE_AMBER, Bar / 4));
  end;
  StageText(LEFT_X + StageW(58), 42, 46, 'UltraStar', STAGE_TEXT, 1, taLeft, true);
  X := LEFT_X + StageW(66) + StageTextWidth(46, 'UltraStar', true);
  StageText(X, 42, 46, 'Deluxe', STAGE_MUTED, 0.8);
  StageText(800 - LEFT_X, 56, 26, FormatDateTime('hh:nn', Now), STAGE_TEXT, 0.9, taRight, true);

  for I := 0 to MAIN_TILES - 1 do
    if I <> Selected then
      DrawTile(I, false);
  if (Selected >= 0) and (Selected < MAIN_TILES) then
    DrawTile(Selected, true);

  StageText(400, 526, 18, Description, STAGE_MUTED, 1, taCenter, false, 700);
  X := LEFT_X;
  X := X + StageHint(X, 564, 'Enter', 'A', Language.Translate('SING_LEGEND_SELECT'));
  X := X + StageHint(X, 564, 'Tab', '', Language.Translate('MAIN_HELP'));
end;

end.
