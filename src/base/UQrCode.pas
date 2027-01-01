// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * QR codes for short texts like a web address: bytes, error correction level M,
 * version 1 to 6 (up to 106 bytes). See ISO/IEC 18004.
 *}
unit UQrCode;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

const
  QR_MAX_SIZE = 41;

type
  TQrCode = record
    Size: integer; // 0: the text is too long
    Dark: array[0..QR_MAX_SIZE - 1, 0..QR_MAX_SIZE - 1] of boolean; // row, column
  end;

function MakeQrCode(const Text: RawByteString): TQrCode;

implementation

type
  TVersion = record
    Blocks: integer; // all of the same size
    Data:   integer; // bytes per block
    Check:  integer;
  end;
  TGrid = array[0..QR_MAX_SIZE - 1, 0..QR_MAX_SIZE - 1] of boolean;

const
  VERSIONS: array[1..6] of TVersion = (
    (Blocks: 1; Data: 16; Check: 10),
    (Blocks: 1; Data: 28; Check: 16),
    (Blocks: 1; Data: 44; Check: 26),
    (Blocks: 2; Data: 32; Check: 18),
    (Blocks: 2; Data: 43; Check: 24),
    (Blocks: 4; Data: 27; Check: 16)
  );

// product in the field with 256 elements
function Mul(A, B: integer): integer;
begin
  Result := 0;
  while B > 0 do
  begin
    if B and 1 <> 0 then
      Result := Result xor A;
    A := A shl 1;
    if A > 255 then
      A := A xor $11D;
    B := B shr 1;
  end;
end;

// Reed-Solomon
procedure AddCheck(const Data: array of byte; Count: integer; out Check: array of byte);
var
  Factor: array of integer;
  I, J, Root, F: integer;
begin
  SetLength(Factor, Count);
  for I := 0 to Count - 1 do
    Factor[I] := 0;
  Factor[Count - 1] := 1;
  Root := 1;
  for I := 1 to Count do
  begin
    for J := 0 to Count - 1 do
    begin
      Factor[J] := Mul(Factor[J], Root);
      if J + 1 < Count then
        Factor[J] := Factor[J] xor Factor[J + 1];
    end;
    Root := Mul(Root, 2);
  end;
  for I := 0 to Count - 1 do
    Check[I] := 0;
  for I := 0 to High(Data) do
  begin
    F := Data[I] xor Check[0];
    for J := 0 to Count - 2 do
      Check[J] := Check[J + 1];
    Check[Count - 1] := 0;
    for J := 0 to Count - 1 do
      Check[J] := Check[J] xor Mul(Factor[J], F);
  end;
end;

function Masked(Mask, Y, X: integer): boolean;
begin
  case Mask of
    0: Result := (X + Y) mod 2 = 0;
    1: Result := Y mod 2 = 0;
    2: Result := X mod 3 = 0;
    3: Result := (X + Y) mod 3 = 0;
    4: Result := (X div 3 + Y div 2) mod 2 = 0;
    5: Result := (X * Y) mod 2 + (X * Y) mod 3 = 0;
    6: Result := ((X * Y) mod 2 + (X * Y) mod 3) mod 2 = 0;
  else
    Result := ((X + Y) mod 2 + (X * Y) mod 3) mod 2 = 0;
  end;
end;

// how hard it is to read
function Penalty(const Qr: TQrCode): integer;
var
  X, Y, Pass, Run, History, Count: integer;
  Cell, Last: boolean;
begin
  Result := 0;
  Count := 0;
  for Pass := 0 to 1 do
    for Y := 0 to Qr.Size - 1 do
    begin
      Run := 0;
      Last := false;
      History := 0;
      for X := 0 to Qr.Size - 1 do
      begin
        if Pass = 0 then
          Cell := Qr.Dark[Y, X]
        else
          Cell := Qr.Dark[X, Y];
        if (X > 0) and (Cell = Last) then
          Inc(Run)
        else
          Run := 1;
        Last := Cell;
        if Run = 5 then
          Inc(Result, 3)
        else if Run > 5 then
          Inc(Result);
        // looks like one of the corners
        History := ((History shl 1) or Ord(Cell)) and $7FF;
        if (X >= 10) and ((History = $5D0) or (History = $05D)) then
          Inc(Result, 40);
        if Pass = 0 then
        begin
          Inc(Count, Ord(Cell));
          if (X > 0) and (Y > 0) and (Qr.Dark[Y, X - 1] = Cell) and (Qr.Dark[Y - 1, X] = Cell) and
              (Qr.Dark[Y - 1, X - 1] = Cell) then
            Inc(Result, 3);
        end;
      end;
    end;
  Inc(Result, Abs(Count * 20 - Qr.Size * Qr.Size * 10) div (Qr.Size * Qr.Size) * 10);
end;

function MakeQrCode(const Text: RawByteString): TQrCode;
var
  Version, Total, I, J, N, X, Y, Bit, Mask, BestMask, Score, BestScore: integer;
  Bytes, Block, Check, Final: array of byte;
  Used: TGrid;
  Plain: TQrCode;
  Up: boolean;

  procedure Put(Value, Bits: integer);
  var
    K: integer;
  begin
    for K := Bits - 1 downto 0 do
    begin
      if (Value shr K) and 1 <> 0 then
        Bytes[N div 8] := Bytes[N div 8] or ($80 shr (N mod 8));
      Inc(N);
    end;
  end;

  procedure Fix(Y, X: integer; Dark: boolean);
  begin
    if (X < 0) or (Y < 0) or (X >= Plain.Size) or (Y >= Plain.Size) then
      Exit;
    Plain.Dark[Y, X] := Dark;
    Used[Y, X] := true;
  end;

  procedure Corner(CY, CX: integer);
  var
    DX, DY, D: integer;
  begin
    for DY := -4 to 4 do
      for DX := -4 to 4 do
      begin
        D := Abs(DX);
        if Abs(DY) > D then
          D := Abs(DY);
        Fix(CY + DY, CX + DX, (D <> 2) and (D <> 4));
      end;
  end;

  procedure Format(var Qr: TQrCode; Mask: integer);
  var
    Data, Rest, K: integer;
    Dark: boolean;
  begin
    Data := Mask; // level M is 00
    Rest := Data;
    for K := 1 to 10 do
    begin
      Rest := Rest shl 1;
      if Rest and $400 <> 0 then
        Rest := Rest xor $537;
    end;
    Data := ((Data shl 10) or Rest) xor $5412;
    for K := 0 to 14 do
    begin
      Dark := (Data shr K) and 1 <> 0;
      // around the corner at the top left
      if K < 6 then
        Qr.Dark[K, 8] := Dark
      else if K < 8 then
        Qr.Dark[K + 1, 8] := Dark
      else if K = 8 then
        Qr.Dark[8, 7] := Dark
      else
        Qr.Dark[8, 14 - K] := Dark;
      // at the other two corners
      if K < 8 then
        Qr.Dark[8, Qr.Size - 1 - K] := Dark
      else
        Qr.Dark[Qr.Size - 15 + K, 8] := Dark;
    end;
    Qr.Dark[Qr.Size - 8, 8] := true;
  end;

begin
  FillChar(Result, SizeOf(Result), 0);
  Version := 1;
  while (Version <= 6) and (Length(Text) + 2 > VERSIONS[Version].Blocks * VERSIONS[Version].Data) do
    Inc(Version);
  if Version > 6 then
    Exit;

  // the text
  with VERSIONS[Version] do
  begin
    Total := Blocks * Data;
    SetLength(Bytes, Total);
    FillChar(Bytes[0], Total, 0);
    N := 0;
    Put(4, 4);
    Put(Length(Text), 8);
    for I := 1 to Length(Text) do
      Put(Ord(Text[I]), 8);
    Put(0, 4);
    I := Length(Text) + 2;
    J := 0;
    while I < Total do
    begin
      if J = 0 then
        Bytes[I] := $EC
      else
        Bytes[I] := $11;
      J := 1 - J;
      Inc(I);
    end;

    // the blocks are mixed
    SetLength(Final, Blocks * (Data + Check));
  end;
  SetLength(Block, VERSIONS[Version].Data);
  SetLength(Check, VERSIONS[Version].Check);
  for I := 0 to VERSIONS[Version].Blocks - 1 do
  begin
    for J := 0 to High(Block) do
    begin
      Block[J] := Bytes[I * Length(Block) + J];
      Final[J * VERSIONS[Version].Blocks + I] := Block[J];
    end;
    AddCheck(Block, Length(Check), Check);
    for J := 0 to High(Check) do
      Final[Total + J * VERSIONS[Version].Blocks + I] := Check[J];
  end;

  // what is the same in all codes
  FillChar(Plain, SizeOf(Plain), 0);
  FillChar(Used, SizeOf(Used), 0);
  Plain.Size := 17 + 4 * Version;
  for I := 0 to Plain.Size - 1 do
  begin
    Fix(6, I, I mod 2 = 0);
    Fix(I, 6, I mod 2 = 0);
  end;
  Corner(3, 3);
  Corner(3, Plain.Size - 4);
  Corner(Plain.Size - 4, 3);
  if Version > 1 then
    for Y := -2 to 2 do
      for X := -2 to 2 do
        Fix(Plain.Size - 7 + Y, Plain.Size - 7 + X, (Abs(X) = 2) or (Abs(Y) = 2) or ((X = 0) and (Y = 0)));
  for I := 0 to 8 do
  begin
    Used[I, 8] := true;
    Used[8, I] := true;
    if I < 8 then
    begin
      Used[8, Plain.Size - 1 - I] := true;
      Used[Plain.Size - 1 - I, 8] := true;
    end;
  end;

  // the data goes up and down in columns of two
  Bit := 0;
  X := Plain.Size - 1;
  Up := true;
  while X > 0 do
  begin
    if X = 6 then
      Dec(X);
    for I := 0 to Plain.Size - 1 do
    begin
      if Up then
        Y := Plain.Size - 1 - I
      else
        Y := I;
      for J := 0 to 1 do
        if not Used[Y, X - J] and (Bit < Length(Final) * 8) then
        begin
          Plain.Dark[Y, X - J] := Final[Bit div 8] and ($80 shr (Bit mod 8)) <> 0;
          Inc(Bit);
        end;
    end;
    Up := not Up;
    Dec(X, 2);
  end;

  BestScore := MaxInt;
  BestMask := 0;
  for Mask := 0 to 7 do
  begin

    Result := Plain;
    for Y := 0 to Plain.Size - 1 do
      for X := 0 to Plain.Size - 1 do
        if not Used[Y, X] then
          Result.Dark[Y, X] := Plain.Dark[Y, X] xor Masked(Mask, Y, X);
    Format(Result, Mask);
    Score := Penalty(Result);
    if Score < BestScore then
    begin
      BestScore := Score;
      BestMask := Mask;
    end;
  end;
  Result := Plain;
  for Y := 0 to Plain.Size - 1 do
    for X := 0 to Plain.Size - 1 do
      if not Used[Y, X] then
        Result.Dark[Y, X] := Plain.Dark[Y, X] xor Masked(BestMask, Y, X);
  Format(Result, BestMask);
end;

end.
