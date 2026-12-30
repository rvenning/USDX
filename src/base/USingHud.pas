// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{* Score, ratings and time bar of the singing screen for themes with Look=Stage *}
unit USingHud;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon;

// Quality: 0..1, how well the last lines were sung
procedure HudScore(X, Y, W, H: single; Score: integer; Quality: single; ShowQuality: boolean; const Col: TRGB);

// "Perfect!" etc. Rating: 0..8, Age: seconds
procedure HudPopup(CenterX, Y, Size: single; const Caption: UTF8String; Rating: integer; Age, Duration: single);

implementation

uses
  Math,
  SysUtils,
  UStage;

procedure HudScore(X, Y, W, H: single; Score: integer; Quality: single; ShowQuality: boolean; const Col: TRGB);
var
  Bar: TRGB;
begin
  StageShadow(X, Y + 2, W, H, 12, STAGE_BLACK, 0.4);
  StageRect(X, Y, W, H, H / 2, STAGE_INK, 0.78);
  StageOutline(X, Y, W, H, H / 2, 1.6, Col, 0.95);
  StageText(X + W / 2, Y + H * 0.10, H * 0.66, IntToStr(Score), STAGE_TEXT, 1, taCenter, true, W - StageW(10));
  if ShowQuality then
  begin
    if Quality < 0.5 then
      Bar := StageMix(STAGE_CORAL, STAGE_AMBER, Quality * 2)
    else
      Bar := StageMix(STAGE_AMBER, STAGE_TEAL, Quality * 2 - 1);
    StageRect(X + W * 0.2, Y + H * 0.80, W * 0.6, 2.6, 1.3, STAGE_LINE, 0.8);
    StageRect(X + W * 0.2, Y + H * 0.80, Max(StageW(2.6), W * 0.6 * Clamp01(Quality)), 2.6, 1.3, Bar);
  end;
end;

procedure HudPopup(CenterX, Y, Size: single; const Caption: UTF8String; Rating: integer; Age, Duration: single);
var
  Col: TRGB;
  A, S, W: single;
begin
  case Rating of
    0..3: Col := STAGE_MUTED;
    4, 5: Col := STAGE_TEAL;
    6, 7: Col := STAGE_AMBER;
    else  Col := STAGE_CORAL;
  end;
  A := Clamp01(Age * 8) * Clamp01((Duration - Age) * 3);
  if A <= 0 then
    Exit;
  S := Size * (0.7 + 0.3 * EaseOutBack(Clamp01(Age * 4)));
  Y := Y - 12 * EaseOut(Age / Duration);
  W := StageTextWidth(S, Caption, true) + StageW(S * 1.1);
  if Rating > 5 then
    StageShadow(CenterX - W / 2, Y, W, S * 1.5, 24, Col, 0.6 * A);
  StageRect(CenterX - W / 2, Y, W, S * 1.5, S * 0.75, StageMix(Col, STAGE_INK, 0.12), 0.95 * A);
  StageText(CenterX, Y + S * 0.16, S, Caption, STAGE_INK, A, taCenter, true);
end;

end.
