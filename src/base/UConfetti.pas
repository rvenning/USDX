// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{* Paper and stars that are thrown for winners. *}
unit UConfetti;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

type
  TConfetti = record
    private
      Pieces: array of record
        X, Y, VX, VY, Spin, Size: single;
        Kind: integer;
      end;
    public
      procedure Clear;
      procedure Throw(X, Y: single; Count: integer = 90);
      procedure Draw;
  end;

implementation

uses
  Math,
  UCommon,
  UStage;

procedure TConfetti.Clear;
begin
  SetLength(Pieces, 0);
end;

procedure TConfetti.Throw(X, Y: single; Count: integer);
var
  I, N: integer;
begin
  N := Length(Pieces);
  SetLength(Pieces, N + Count);
  for I := N to High(Pieces) do
  begin
    Pieces[I].X := X + (Random - 0.5) * 160;
    Pieces[I].Y := Y + Random * 40;
    Pieces[I].VX := (Random - 0.5) * 420;
    Pieces[I].VY := -120 - Random * 300;
    Pieces[I].Spin := Random * 6;
    Pieces[I].Size := 4 + Random * 5;
    Pieces[I].Kind := Random(5);
  end;
end;

procedure TConfetti.Draw;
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

end.
