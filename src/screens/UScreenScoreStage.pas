// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * Results after a song for themes with Look=Stage: one card for each singer with a score
 * that counts up, what it is made of, the title that was earned and confetti for the winner.
 *}
unit UScreenScoreStage;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UPath,
  UStage;

type
  TScoreStage = class
    private
      Start: double;
      Shown: array[1..12] of single; // score that is displayed
      Pieces: array of record
        X, Y, VX, VY, Spin, Size: single;
        Kind: integer;
      end;
      Celebrated: boolean;
      procedure Celebrate(X: single);
      procedure DrawPieces;
      procedure DrawCard(P: integer; X, Y, W, H, Age: single; Winner: boolean);
      procedure DrawAchievement(P: integer; X, Y, W, Age: single; Lines: integer);
    public
      procedure Restart;
      procedure Skip;                // show everything now
      function  Finished: boolean;
      // First, Last: players on this screen (0-based)
      procedure Draw(First, Last: integer; const Caption, Title, Artist: UTF8String; const Cover: IPath; Rounds: boolean);
  end;

function RatingName(Score: integer): UTF8String;

implementation

uses
  Math,
  SysUtils,
  UAvatars,
  UCommon,
  UCoverCache,
  UIni,
  ULanguage,
  UNote,
  URenderer,
  UScreenSongBoard,
  UThemes;

const
  COUNT_TIME = 2.6;  // the score counts up
  END_TIME   = 3.4;  // rating and winner are visible

function RatingIndex(Score: integer): integer;
const
  // same limits as in UScreenScore.ShowRating
  Limits: array[1..7] of integer = (2010, 4010, 5010, 6010, 7510, 8510, 9010);
begin
  Result := 0;
  while (Result < 7) and (Score >= Limits[Result + 1]) do
    Inc(Result);
end;

function RatingName(Score: integer): UTF8String;
const
  Names: array[0..7] of string = ('TONE_DEAF', 'AMATEUR', 'WANNABE', 'HOPEFUL', 'RISING_STAR', 'LEAD_SINGER', 'SUPERSTAR', 'ULTRASTAR');
begin
  Result := Language.Translate('SING_SCORE_' + Names[RatingIndex(Score)]);
end;

procedure TScoreStage.Restart;
begin
  Start := StageTime;
  SetLength(Pieces, 0);
  Celebrated := false;
end;

procedure TScoreStage.Skip;
begin
  Start := Min(Start, StageTime - END_TIME);
end;

function TScoreStage.Finished: boolean;
begin
  Result := StageTime - Start >= END_TIME;
end;

procedure TScoreStage.Celebrate(X: single);
var
  I, N: integer;
begin
  N := Length(Pieces);
  SetLength(Pieces, N + 90);
  for I := N to High(Pieces) do
  begin
    Pieces[I].X := X + (Random - 0.5) * 160;
    Pieces[I].Y := 130 + Random * 40;
    Pieces[I].VX := (Random - 0.5) * 420;
    Pieces[I].VY := -120 - Random * 300;
    Pieces[I].Spin := Random * 6;
    Pieces[I].Size := 4 + Random * 5;
    Pieces[I].Kind := Random(5);
  end;
end;

procedure TScoreStage.DrawPieces;
var
  I: integer;
  Col: TRGB;
  Flat: single;
begin
  for I := 0 to High(Pieces) do
  begin
    if Pieces[I].Y > 620 then
      Continue;
    if StageDelta > 0 then
    begin
      Pieces[I].VX := Pieces[I].VX * Exp(-1.3 * StageDelta);
      Pieces[I].VY := Min(95 + Pieces[I].Size * 6, Pieces[I].VY + 330 * StageDelta);
      Pieces[I].X := Pieces[I].X + (Pieces[I].VX + 22 * Sin(Pieces[I].Spin)) * StageDelta;
      Pieces[I].Y := Pieces[I].Y + Pieces[I].VY * StageDelta;
      Pieces[I].Spin := Pieces[I].Spin + (2 + Pieces[I].Size * 0.5) * StageDelta;
    end;
    case Pieces[I].Kind of
      0: Col := STAGE_CORAL;
      1: Col := STAGE_AMBER;
      2: Col := STAGE_TEAL;
      3: Col := STAGE_TEXT;
      else Col := StageColor(0.55, 0.50, 0.98);
    end;
    if Pieces[I].Kind = 1 then
      StageStar(Pieces[I].X, Pieces[I].Y, Pieces[I].Size, Col, 0.95, Pieces[I].Spin)
    else
    begin
      // paper that turns
      Flat := 0.25 + 0.75 * Abs(Sin(Pieces[I].Spin));
      StageRect(Pieces[I].X, Pieces[I].Y, StageW(Pieces[I].Size), Pieces[I].Size * 1.5 * Flat, 1, Col, 0.95);
    end;
  end;
end;

// personal best, place on this song and the like
procedure TScoreStage.DrawAchievement(P: integer; X, Y, W, Age: single; Lines: integer);
var
  First, Second: UTF8String;
  Good: boolean;
  A, TW: single;
begin
  A := EaseOut((Age - END_TIME + 0.2) * 3);
  if A <= 0 then
    Exit;
  BoardAchievement(P, First, Second, Good);
  if First = '' then
    Exit;
  Y := Y + 8 * (1 - A);
  if (Lines > 1) and (Second = '') then
    Y := Y + 9;
  if Good then
  begin
    TW := Min(W - StageW(44), StageTextWidth(17, First, true));
    StageStar(X + W / 2 - TW / 2 - StageW(3), Y + 9.5, 7, STAGE_AMBER, A);
    StageText(X + W / 2 + StageW(9), Y, 17, First, STAGE_AMBER, A, taCenter, true, W - StageW(44));
  end
  else
    StageText(X + W / 2, Y + 1, 15, First, STAGE_MUTED, A, taCenter, false, W - StageW(20));
  if Lines > 1 then
    StageText(X + W / 2, Y + 20, 15, Second, STAGE_TEXT, 0.9 * A, taCenter, false, W - StageW(20));
end;

procedure TScoreStage.DrawCard(P: integer; X, Y, W, H, Age: single; Winner: boolean);
var
  Col: TRGB;
  In_, Part, S, BarY, BarW, Total, A, Size, Row, Pop: single;
  I, Score: integer;
  Avatar: TTexture;
  Values: array[0..2] of integer;
  Colors: array[0..2] of TRGB;
  Sum: single;
  Compact: boolean;
const
  Labels: array[0..2] of string = ('SING_NOTES', 'SING_PHRASE_BONUS', 'SING_GOLDEN_NOTES');
begin
  Compact := H < 250;
  Col := GetPlayerColor(Ini.SingColor[P]);
  In_ := EaseOut(Age * 2.2);
  Y := Y + 24 * (1 - In_);
  Score := Player[P].ScoreTotalInt;
  Values[0] := Player[P].ScoreInt;
  Values[1] := Player[P].ScoreLineInt;
  Values[2] := Player[P].ScoreGoldenInt;
  Colors[0] := Col;
  Colors[1] := STAGE_TEAL;
  Colors[2] := STAGE_AMBER;

  StageShadow(X, Y + 6, W, H, 34, STAGE_BLACK, 0.45 * In_);
  A := Clamp01((Age - COUNT_TIME) * 2.5);
  if Winner then
    StageShadow(X, Y, W, H, 60, STAGE_AMBER, (0.42 + 0.12 * Sin(StageTime * 2.6)) * A);
  StageGradient(X, Y, W, H, 18, StageMix(STAGE_PANEL, Col, 0.30), STAGE_PANEL, In_, In_);
  if Winner then
    StageOutline(X, Y, W, H, 18, 2.4, STAGE_AMBER, A);

  // singer
  Size := 46;
  if Compact then
    Size := 34;
  Avatar := AvatarPlayerTextures[P + 1];
  if Avatar <> nil then
  begin
    StageTexture(Avatar, X + StageW(16), Y + 16, StageW(Size), Size, In_);
    StageOutline(X + StageW(14), Y + 14, StageW(Size + 4), Size + 4, 6, 2.5, Col, In_);
    S := X + StageW(28 + Size);
  end
  else
    S := X + StageW(18);
  StageText(S, Y + 13 + Size * 0.22, Size * 0.52, Player[P].Name, STAGE_TEXT, In_, taLeft, true, X + W - S - StageW(14));

  // score
  Part := Clamp01((Age - 0.35) / (COUNT_TIME - 0.35));
  Total := Score * EaseOut(Part);
  Pop := 1;
  if (Age > COUNT_TIME) and (Age < COUNT_TIME + 0.35) then
    Pop := 1 + 0.10 * Sin((Age - COUNT_TIME) / 0.35 * Pi);
  Size := Min(74, W * 0.24) * Pop;
  if Compact then
    Size := Min(44, W * 0.2) * Pop;
  Row := Y + 76;
  if Compact then
    Row := Y + 56;
  StageText(X + W / 2, Row, Size, IntToStr(Round(Total)), STAGE_TEXT, In_, taCenter, true, W - StageW(20));
  Row := Row + Size / Pop * 1.12;

  // rating
  A := Clamp01((Age - COUNT_TIME) * 3);
  S := StageTextWidth(17, RatingName(Score), true) + StageW(26);
  if A > 0 then
  begin
    Pop := EaseOutBack(A);
    StageRect(X + W / 2 - S * Pop / 2, Row + 13 - 13 * Pop, S * Pop, 26 * Pop, 13 * Pop, Col, 0.95 * A);
    StageText(X + W / 2, Row + 4, 17, RatingName(Score), StageMix(STAGE_INK, Col, 0.05), A * A, taCenter, true, W - StageW(20));
  end;
  Row := Row + 38;
  if not Compact then
    // one star for each step of the rating
    for I := 1 to 7 do
    begin
      A := 0;
      if I <= RatingIndex(Score) then
        A := EaseOutBack(Clamp01((Age - COUNT_TIME - 0.08 * I) * 4));
      StageStar(X + W / 2 + StageW((I - 4) * Min(25, W / 9 / StageAspect)), Row + 10, 9, STAGE_LINE, 0.8 * In_);
      if A > 0 then
        StageStar(X + W / 2 + StageW((I - 4) * Min(25, W / 9 / StageAspect)), Row + 10, 10 * A, STAGE_AMBER);
    end;

  if Compact then
    DrawAchievement(P, X, Row - 6, W, Age, 1)
  else
    DrawAchievement(P, X, Row + 27, W, Age, 2);

  // where the points come from
  BarY := Y + H - 26;
  BarW := W - StageW(36);
  if not Compact then
  begin
    BarY := Y + H - 110;
    for I := 0 to 2 do
    begin
      StageDisc(X + StageW(24), BarY + 28 + I * 25, 4.5, Colors[I], In_);
      StageText(X + StageW(36), BarY + 19 + I * 25, 16, Language.Translate(Labels[I]), STAGE_MUTED, In_, taLeft, false, W * 0.55);
      StageText(X + W - StageW(18), BarY + 18 + I * 25, 17, IntToStr(Round(Values[I] * EaseOut(Part))), STAGE_TEXT, In_, taRight, true);
    end;
  end;
  StageRect(X + StageW(18), BarY, BarW, 10, 5, STAGE_INK, 0.65 * In_);
  Sum := 0;
  if Total > 0 then
    StageRect(X + StageW(18), BarY, Max(StageW(10), BarW * Total / 10000), 10, 5, Colors[2]);
  for I := 1 downto 0 do
  begin
    Sum := Values[0] + I * Values[1];
    Sum := Sum * EaseOut(Part);
    if Sum > 0 then
      StageRect(X + StageW(18), BarY, Max(StageW(10), BarW * Min(1, Sum / 10000)), 10, 5, Colors[I]);
  end;
end;

procedure TScoreStage.Draw(First, Last: integer; const Caption, Title, Artist: UTF8String; const Cover: IPath; Rounds: boolean);
var
  I, N, Cols, Rows, Best, Same: integer;
  W, H, X, Y, Gap, Top, TextX, Age: single;
  Texture: TTexture;
  State: TCoverState;
  Average: TRGB;
begin
  Age := StageTime - Start;
  N := Last - First + 1;
  Cols := N;
  Rows := 1;
  if N > 4 then
  begin
    Cols := 3;
    Rows := (N + 2) div 3;
  end;

  // song
  TextX := 40;
  if (Cover <> nil) and Cover.IsSet then
  begin
    Texture := CoverCacheGet(Cover, COVER_SMALL, State, Average);
    if Texture <> nil then
    begin
      StageShadow(40, 32, StageW(76), 76, 20, STAGE_BLACK, 0.5);
      StageTexture(Texture, 40, 28, StageW(76), 76);
      TextX := 40 + StageW(94);
    end;
  end;
  StageText(TextX, 26, 16, Caption, STAGE_AMBER, 1, taLeft, true, 400);
  StageText(TextX, 43, 34, Title, STAGE_TEXT, 1, taLeft, true, 760 - TextX);
  StageText(TextX, 81, 18, Artist, STAGE_MUTED, 1, taLeft, false, 760 - TextX);

  Best := First;
  Same := 0;
  for I := First to Last do
    if Player[I].ScoreTotalInt > Player[Best].ScoreTotalInt then
      Best := I;
  for I := First to Last do
    if Player[I].ScoreTotalInt = Player[Best].ScoreTotalInt then
      Inc(Same);

  Gap := StageW(18);
  W := Min((720 - (Cols - 1) * Gap) / Cols, 330);
  Top := 140;
  H := 382;
  if Rows > 1 then
  begin
    Top := 128;
    H := (412 - 14) / Rows;
  end;
  for I := First to Last do
  begin
    X := 400 - (Cols * W + (Cols - 1) * Gap) / 2 + ((I - First) mod Cols) * (W + Gap);
    Y := Top + ((I - First) div Cols) * (H + 14);
    DrawCard(I, X, Y, W, H, Age - 0.1 * (I - First), (N > 1) and (Same = 1) and (I = Best) and (Player[Best].ScoreTotalInt > 0));
    if (I = Best) and not Celebrated and (Age > COUNT_TIME) and (StageDelta > 0) and
       (((N > 1) and (Same = 1) and (Player[I].ScoreTotalInt > 0)) or (Player[I].ScoreTotalInt >= 7510)) then
    begin
      Celebrated := true;
      Celebrate(X + W / 2);
    end;
  end;
  DrawPieces;

  X := 40;
  X := X + StageHint(X, 564, 'Enter', 'A', Language.Translate('SING_LEGEND_CONTINUE'));
  if Rounds then
    StageHint(X, 564, '< >', '', Language.Translate('SING_LEGEND_NAVIGATE'));
end;

end.
