// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * Drawing toolkit of the "Encore" look: anti-aliased shapes, soft shadows,
 * springs and the animated stage background.
 *
 * Everything is drawn on the 800x600 grid of the menus. That grid is stretched
 * over the whole screen, so sizes that have to look equal in both directions
 * (radii, line widths) are given in vertical units and multiplied by StageAspect
 * for the horizontal direction. Use StageW() to get e.g. the width of a square.
 *}
unit UStage;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon,
  URenderer;

type
  TStagePoint = record
    X, Y: single;
  end;

  TRibbonPoint = record
    X, Y:  single;
    Width: single; // full width in vertical units
    Alpha: single;
  end;

  TTextAlign = (taLeft, taCenter, taRight);

  // damped spring, does not depend on the frame rate
  TSpring = record
    Value, Velocity: single;
    procedure Jump(Target: single);
    procedure Follow(Target, Omega: single; Delta: single);
  end;

const
  STAGE_INK:     TRGB = (R: 0.043; G: 0.051; B: 0.106);
  STAGE_INK2:    TRGB = (R: 0.086; G: 0.102; B: 0.196);
  STAGE_PANEL:   TRGB = (R: 0.129; G: 0.149; B: 0.263);
  STAGE_LINE:    TRGB = (R: 0.247; G: 0.278; B: 0.439);
  STAGE_TEXT:    TRGB = (R: 0.973; G: 0.957; B: 0.925);
  STAGE_MUTED:   TRGB = (R: 0.663; G: 0.690; B: 0.796);
  STAGE_CORAL:   TRGB = (R: 1.000; G: 0.353; B: 0.373);
  STAGE_AMBER:   TRGB = (R: 1.000; G: 0.722; B: 0.302);
  STAGE_TEAL:    TRGB = (R: 0.204; G: 0.820; B: 0.761);
  STAGE_WHITE:   TRGB = (R: 1; G: 1; B: 1);
  STAGE_BLACK:   TRGB = (R: 0; G: 0; B: 0);

  STAGE_KEY_H = 19; // height of a key cap

var
  StageTime:  double = 0; // seconds since the start of the game
  StageDelta: single = 0; // seconds since the last frame, 0 while drawing a second screen
  StageZ:     single = 0; // depth of everything drawn by this unit

procedure StageBeginFrame;

function  StageAspect: single;             // width/height of a visual square on the 800x600 grid
function  StageW(Height: single): single;  // width of a square with this height
function  StageMix(const A, B: TRGB; T: single): TRGB;
function  StageColor(R, G, B: single): TRGB;
function  StageTextOn(const Back: TRGB): TRGB; // white or dark, whatever is readable on this color

{ animation }
function  Approach(Current, Target, Speed: single): single;
function  EaseOut(T: single): single;
function  EaseOutBack(T: single): single;
function  Clamp01(T: single): single;

{ shapes }
procedure StageRect(X, Y, W, H, Radius: single; const Col: TRGB; Alpha: single = 1);
procedure StageGradient(X, Y, W, H, Radius: single; const Top, Bottom: TRGB; AlphaTop, AlphaBottom: single);
procedure StageGradientH(X, Y, W, H, Radius: single; const Left, Right: TRGB; AlphaLeft, AlphaRight: single);
procedure StageShadow(X, Y, W, H, Spread: single; const Col: TRGB; Alpha: single);
procedure StageOutline(X, Y, W, H, Radius, Thickness: single; const Col: TRGB; Alpha: single = 1);
procedure StageDisc(X, Y, Radius: single; const Col: TRGB; Alpha: single = 1);
procedure StageGlow(X, Y, Radius: single; const Col: TRGB; Alpha: single = 1);
procedure StageArc(X, Y, Radius, Thickness, FromAngle, ToAngle: single; const Col: TRGB; Alpha: single = 1);
procedure StageRibbon(const Points: array of TRibbonPoint; Count: integer; const Col: TRGB);
// polygon around the center X, Y. Not closed: the last point is not connected with the first one
procedure StageFan(X, Y: single; const Outline: array of TStagePoint; const Col: TRGB; Alpha: single = 1; Closed: boolean = true);
procedure StageStar(X, Y, Radius: single; const Col: TRGB; Alpha: single = 1; Angle: single = 0);
procedure StageArrow(X, Y, Size: single; Direction: integer; const Col: TRGB; Alpha: single = 1); // 0: left, 1: right, 2: up, 3: down
procedure StageTexture(Texture: TTexture; X, Y, W, H: single; Alpha: single = 1; Int: single = 1);

{ text }
procedure StageText(X, Y, Size: single; const S: UTF8String; const Col: TRGB; Alpha: single = 1;
    Align: TTextAlign = taLeft; Bold: boolean = false; MaxWidth: single = 0);
function  StageTextWidth(Size: single; const S: UTF8String; Bold: boolean = false): single;
function  StageFitText(Size: single; const S: UTF8String; Bold: boolean; MaxWidth: single): UTF8String;
// text with line breaks, \n starts a new paragraph. Returns the height. Alpha = 0: only measures it
function  StageParagraph(X, Y, Size, MaxWidth: single; const S: UTF8String; const Col: TRGB; Alpha: single = 1;
    Align: TTextAlign = taLeft; Bold: boolean = false): single;

{ composed elements }
procedure StageBackground(Dim: single = 0);
// light cone from a lamp above the screen. Angle: 0: down
procedure StageBeam(X, Angle, Spread, Alpha: single; const Col: TRGB);
// button in the look of the theme, Focus: 0..1
procedure StageButton(X, Y, W, H: single; const Col: TRGB; Alpha, Focus: single);
// returns the used width. Key 'Arrows' is drawn as a symbol
function  StageKey(X, Y: single; const Key, Pad: UTF8String; Alpha: single = 1): single;
// key cap (or controller button if the player uses a controller) with a description, returns the used width
function  StageHint(X, Y: single; const Key, Pad, Caption: UTF8String; Alpha: single = 1): single;

procedure StageClip(X, Y, W, H: single);
procedure StageClipOff;

{ set by the event loop }
var
  StageInputIsPad: boolean = false;

implementation

uses
  Math,
  SysUtils,
  sdl2,
  UGraphic,
  UPath,
  UText;

const
  SHAPE_SIZE = 128;
  ARC_STEPS  = 10; // per quarter

var
  DiscTex: TTexture = nil;
  GlowTex: TTexture = nil;
  Mesh:      TMeshVertexList;
  MeshCount: integer = 0;
  LastTicks: UInt64 = 0;

{ TSpring }

procedure TSpring.Jump(Target: single);
begin
  Value := Target;
  Velocity := 0;
end;

// critically damped, exact solution for a constant target
procedure TSpring.Follow(Target, Omega: single; Delta: single);
var
  D, C, E: single;
begin
  if Delta <= 0 then
    Exit;
  E := Exp(-Omega * Delta);
  D := Value - Target;
  C := (Velocity + Omega * D) * Delta;
  Value := Target + (D + C) * E;
  Velocity := (Velocity - Omega * C) * E;
end;

{ animation }

procedure StageBeginFrame;
var
  Now_: UInt64;
begin
  Now_ := SDL_GetPerformanceCounter;
  if LastTicks = 0 then
    StageDelta := 0
  else
    StageDelta := Min(0.1, (Now_ - LastTicks) / SDL_GetPerformanceFrequency);
  LastTicks := Now_;
  StageTime := StageTime + StageDelta;
end;

function StageAspect: single;
begin
  Result := PixelW / PixelH;
end;

function StageW(Height: single): single;
begin
  Result := Height * PixelW / PixelH;
end;

function StageMix(const A, B: TRGB; T: single): TRGB;
begin
  Result.R := A.R + (B.R - A.R) * T;
  Result.G := A.G + (B.G - A.G) * T;
  Result.B := A.B + (B.B - A.B) * T;
end;

function StageColor(R, G, B: single): TRGB;
begin
  Result.R := R;
  Result.G := G;
  Result.B := B;
end;

function StageTextOn(const Back: TRGB): TRGB;
begin
  if 0.2126 * Power(Clamp01(Back.R), 2.2) + 0.7152 * Power(Clamp01(Back.G), 2.2) + 0.0722 * Power(Clamp01(Back.B), 2.2) > 0.36 then
    Result := STAGE_INK
  else
    Result := STAGE_WHITE;
end;

function Clamp01(T: single): single;
begin
  if T < 0 then
    Result := 0
  else if T > 1 then
    Result := 1
  else
    Result := T;
end;

function Approach(Current, Target, Speed: single): single;
begin
  Result := Target + (Current - Target) * Exp(-Speed * StageDelta);
  if Abs(Result - Target) < 0.0005 then
    Result := Target;
end;

function EaseOut(T: single): single;
begin
  T := 1 - Clamp01(T);
  Result := 1 - T * T * T;
end;

function EaseOutBack(T: single): single;
begin
  T := Clamp01(T) - 1;
  Result := 1 + 2.2 * T * T * T + 1.2 * T * T;
end;

{ mesh building }

// Alpha masks in the texture, drawn with vertex colors
procedure LoadShapes;
var
  Data: array of byte;
  I: integer;
  D, A: single;

  function Build(Glow: boolean): TTexture;
  var
    PX, PY: integer;
  begin
    for PY := 0 to SHAPE_SIZE - 1 do
      for PX := 0 to SHAPE_SIZE - 1 do
      begin
        D := Sqrt(Sqr(PX + 0.5 - SHAPE_SIZE / 2) + Sqr(PY + 0.5 - SHAPE_SIZE / 2));
        if Glow then
        begin
          // gaussian that reaches zero at the border
          D := Clamp01(D / (SHAPE_SIZE / 2 - 1));
          A := (Exp(-D * D * 4) - Exp(-4)) / (1 - Exp(-4));
        end
        else
          A := Clamp01(SHAPE_SIZE / 2 - 1 - D);
        I := (PY * SHAPE_SIZE + PX) * 4;
        Data[I] := 255;
        Data[I+1] := 255;
        Data[I+2] := 255;
        Data[I+3] := Round(A * 255);
      end;
    Result := Renderer.CreateTexture(PChar(@Data[0]), PATH_NONE, SHAPE_SIZE, SHAPE_SIZE, TEXTURE_TYPE_TRANSPARENT, true);
  end;

begin
  SetLength(Data, SHAPE_SIZE * SHAPE_SIZE * 4);
  DiscTex := Build(false);
  GlowTex := Build(true);
end;

procedure Vertex(X, Y, U, V: single; const Col: TRGB; Alpha: single); inline;
begin
  if MeshCount >= Length(Mesh) then
    SetLength(Mesh, Max(1024, Length(Mesh) * 2));
  with Mesh[MeshCount] do
  begin
    TexX := U;
    TexY := V;
    ColR := Col.R;
    ColG := Col.G;
    ColB := Col.B;
    Z := StageZ;
  end;
  Mesh[MeshCount].Alpha := Alpha;
  Mesh[MeshCount].X := X;
  Mesh[MeshCount].Y := Y;
  Inc(MeshCount);
end;

procedure Flush(Texture: TTexture);
begin
  if MeshCount > 0 then
    Renderer.DrawMesh(Texture, Mesh, MeshCount);
  MeshCount := 0;
end;

// quad with colors in the order top left, top right, bottom left, bottom right
procedure Quad(X1, Y1, X2, Y2, U1, V1, U2, V2: single; const C1, C2, C3, C4: TRGB; A1, A2, A3, A4: single);
begin
  Vertex(X1, Y1, U1, V1, C1, A1);
  Vertex(X2, Y1, U2, V1, C2, A2);
  Vertex(X1, Y2, U1, V2, C3, A3);
  Vertex(X2, Y1, U2, V1, C2, A2);
  Vertex(X2, Y2, U2, V2, C4, A4);
  Vertex(X1, Y2, U1, V2, C3, A3);
end;

// free quad: A-B and C-D are opposite edges
procedure Strip(const A, B, C, D: TStagePoint; const Col: TRGB; AlphaA, AlphaB, AlphaC, AlphaD: single);
begin
  Vertex(A.X, A.Y, 0.5, 0.5, Col, AlphaA);
  Vertex(B.X, B.Y, 0.5, 0.5, Col, AlphaB);
  Vertex(C.X, C.Y, 0.5, 0.5, Col, AlphaC);
  Vertex(B.X, B.Y, 0.5, 0.5, Col, AlphaB);
  Vertex(D.X, D.Y, 0.5, 0.5, Col, AlphaD);
  Vertex(C.X, C.Y, 0.5, 0.5, Col, AlphaC);
end;

function Point(X, Y: single): TStagePoint; inline;
begin
  Result.X := X;
  Result.Y := Y;
end;

procedure NineSlice(Texture: TTexture; X, Y, W, H, RX, RY: single; const CTL, CTR, CBL, CBR: TRGB; ATL, ATR, ABL, ABR: single);
var
  XS, YS: array[0..3] of single;
  US: array[0..3] of single;
  I, J: integer;
  C: array[0..3, 0..3] of TRGB;
  A: array[0..3, 0..3] of single;
  TX, TY: single;
begin
  if (W <= 0) or (H <= 0) then
    Exit;
  RX := Min(RX, W / 2);
  RY := Min(RY, H / 2);
  XS[0] := X; XS[1] := X + RX; XS[2] := X + W - RX; XS[3] := X + W;
  YS[0] := Y; YS[1] := Y + RY; YS[2] := Y + H - RY; YS[3] := Y + H;
  US[0] := 0; US[1] := 0.5; US[2] := 0.5; US[3] := 1;
  for J := 0 to 3 do
    for I := 0 to 3 do
    begin
      TX := (XS[I] - X) / W;
      TY := (YS[J] - Y) / H;
      C[J, I] := StageMix(StageMix(CTL, CTR, TX), StageMix(CBL, CBR, TX), TY);
      A[J, I] := (ATL + (ATR - ATL) * TX) * (1 - TY) + (ABL + (ABR - ABL) * TX) * TY;
    end;
  for J := 0 to 2 do
    for I := 0 to 2 do
      if (XS[I+1] > XS[I]) and (YS[J+1] > YS[J]) then
        Quad(XS[I], YS[J], XS[I+1], YS[J+1], US[I], US[J], US[I+1], US[J+1],
            C[J, I], C[J, I+1], C[J+1, I], C[J+1, I+1], A[J, I], A[J, I+1], A[J+1, I], A[J+1, I+1]);
  Flush(Texture);
end;

{ shapes }

// Enters the part of a rounded rectangle without its corners into the depth buffer,
// it covers what is drawn later at a lower z. Nothing is visible of it.
procedure Solid(X, Y, W, H, RX, RY: single);
begin
  if StageZ <= 0 then
    Exit;
  RX := Min(RX, W / 2) * 0.3; // the corner of the inner rectangle lies on the arc
  RY := Min(RY, H / 2) * 0.3;
  Renderer.DrawQuad(X + RX, Y + RY, StageZ, W - 2 * RX, H - 2 * RY, 0, 0, 0, 0);
end;

procedure StageGradient(X, Y, W, H, Radius: single; const Top, Bottom: TRGB; AlphaTop, AlphaBottom: single);
begin
  if DiscTex = nil then
    LoadShapes;
  NineSlice(DiscTex, X, Y, W, H, StageW(Radius), Radius, Top, Top, Bottom, Bottom, AlphaTop, AlphaTop, AlphaBottom, AlphaBottom);
  Solid(X, Y, W, H, StageW(Radius), Radius);
end;

procedure StageGradientH(X, Y, W, H, Radius: single; const Left, Right: TRGB; AlphaLeft, AlphaRight: single);
begin
  if DiscTex = nil then
    LoadShapes;
  NineSlice(DiscTex, X, Y, W, H, StageW(Radius), Radius, Left, Right, Left, Right, AlphaLeft, AlphaRight, AlphaLeft, AlphaRight);
  Solid(X, Y, W, H, StageW(Radius), Radius);
end;

procedure StageRect(X, Y, W, H, Radius: single; const Col: TRGB; Alpha: single);
begin
  if Alpha <= 0 then
    Exit;
  StageGradient(X, Y, W, H, Radius, Col, Col, Alpha, Alpha);
end;

procedure StageShadow(X, Y, W, H, Spread: single; const Col: TRGB; Alpha: single);
begin
  if Alpha <= 0 then
    Exit;
  if GlowTex = nil then
    LoadShapes;
  // the gaussian is at ~40% in the middle of its ramp, put that on the border of the box
  NineSlice(GlowTex, X - StageW(Spread) / 2, Y - Spread / 2, W + StageW(Spread), H + Spread,
      StageW(Spread), Spread, Col, Col, Col, Col, Alpha, Alpha, Alpha, Alpha);
end;

procedure StageDisc(X, Y, Radius: single; const Col: TRGB; Alpha: single);
begin
  if (Alpha <= 0) or (Radius <= 0) then
    Exit;
  if DiscTex = nil then
    LoadShapes;
  Quad(X - StageW(Radius), Y - Radius, X + StageW(Radius), Y + Radius, 0, 0, 1, 1, Col, Col, Col, Col, Alpha, Alpha, Alpha, Alpha);
  Flush(DiscTex);
end;

procedure StageGlow(X, Y, Radius: single; const Col: TRGB; Alpha: single);
begin
  if (Alpha <= 0) or (Radius <= 0) then
    Exit;
  if GlowTex = nil then
    LoadShapes;
  Quad(X - StageW(Radius), Y - Radius, X + StageW(Radius), Y + Radius, 0, 0, 1, 1, Col, Col, Col, Col, Alpha, Alpha, Alpha, Alpha);
  Flush(GlowTex);
end;

// closed or open band around a path given by center points and outward normals
procedure Band(const Path, Normal: array of TStagePoint; Count: integer; Thickness: single; Closed: boolean; const Col: TRGB; Alpha: single);
var
  I, J: integer;
  Offsets: array[0..3] of single;
  Alphas:  array[0..3] of single;
  K: integer;

  function At(Index, Ring: integer): TStagePoint;
  begin
    Result.X := Path[Index].X + StageW(Normal[Index].X * Offsets[Ring]);
    Result.Y := Path[Index].Y + Normal[Index].Y * Offsets[Ring];
  end;

begin
  // one pixel of feather on both sides
  Offsets[0] := -Thickness / 2 - PixelH / 2;
  Offsets[1] := Min(0, -Thickness / 2 + PixelH / 2);
  Offsets[2] := -Offsets[1];
  Offsets[3] := -Offsets[0];
  Alphas[0] := 0;
  Alphas[1] := Alpha;
  Alphas[2] := Alpha;
  Alphas[3] := 0;
  for I := 0 to Count - 1 do
  begin
    J := I + 1;
    if J = Count then
    begin
      if not Closed then
        Break;
      J := 0;
    end;
    for K := 0 to 2 do
      Strip(At(I, K), At(J, K), At(I, K+1), At(J, K+1), Col, Alphas[K], Alphas[K], Alphas[K+1], Alphas[K+1]);
  end;
  Flush(nil);
end;

procedure StageOutline(X, Y, W, H, Radius, Thickness: single; const Col: TRGB; Alpha: single);
var
  Path, Normal: array[0..4*(ARC_STEPS+1)-1] of TStagePoint;
  I, Corner, N: integer;
  Angle, CX, CY, RX: single;
begin
  if Alpha <= 0 then
    Exit;
  Radius := Min(Radius, Min(H / 2, W / 2 / StageAspect));
  RX := StageW(Radius);
  N := 0;
  for Corner := 0 to 3 do
  begin
    CX := X + RX;
    CY := Y + Radius;
    if Corner in [1, 2] then
      CX := X + W - RX;
    if Corner in [2, 3] then
      CY := Y + H - Radius;
    for I := 0 to ARC_STEPS do
    begin
      Angle := Pi + (Corner + I / ARC_STEPS) * Pi / 2;
      Normal[N] := Point(Cos(Angle), Sin(Angle));
      Path[N] := Point(CX + RX * Normal[N].X, CY + Radius * Normal[N].Y);
      Inc(N);
    end;
  end;
  Band(Path, Normal, N, Thickness, true, Col, Alpha);
end;

procedure StageArc(X, Y, Radius, Thickness, FromAngle, ToAngle: single; const Col: TRGB; Alpha: single);
const
  STEPS = 48;
var
  Path, Normal: array[0..STEPS] of TStagePoint;
  I: integer;
  Angle: single;
begin
  if (Alpha <= 0) or (ToAngle <= FromAngle) then
    Exit;
  for I := 0 to STEPS do
  begin
    Angle := FromAngle + (ToAngle - FromAngle) * I / STEPS;
    Normal[I] := Point(Cos(Angle), Sin(Angle));
    Path[I] := Point(X + StageW(Radius * Normal[I].X), Y + Radius * Normal[I].Y);
  end;
  Band(Path, Normal, STEPS + 1, Thickness, false, Col, Alpha);
end;

procedure StageRibbon(const Points: array of TRibbonPoint; Count: integer; const Col: TRGB);
var
  I, A, B: integer;
  DX, DY, L: single;
  Edge, Last: array[0..3] of TStagePoint;
  Half, Inner: single;
begin
  for I := 0 to Count - 1 do
  begin
    A := Max(0, I - 1);
    B := Min(Count - 1, I + 1);
    DX := (Points[B].X - Points[A].X) / StageAspect;
    DY := Points[B].Y - Points[A].Y;
    L := Sqrt(DX * DX + DY * DY);
    if L < 0.001 then
    begin
      DX := 1;
      DY := 0;
      L := 1;
    end;
    DX := DX / L;
    DY := DY / L;
    Half := Points[I].Width / 2 + PixelH / 2;
    Inner := Max(0, Points[I].Width / 2 - PixelH / 2);
    Edge[0] := Point(Points[I].X - StageW(DY * Half), Points[I].Y + DX * Half);
    Edge[1] := Point(Points[I].X - StageW(DY * Inner), Points[I].Y + DX * Inner);
    Edge[2] := Point(Points[I].X + StageW(DY * Inner), Points[I].Y - DX * Inner);
    Edge[3] := Point(Points[I].X + StageW(DY * Half), Points[I].Y - DX * Half);
    if I > 0 then
    begin
      Strip(Last[0], Edge[0], Last[1], Edge[1], Col, 0, 0, Points[I-1].Alpha, Points[I].Alpha);
      Strip(Last[1], Edge[1], Last[2], Edge[2], Col, Points[I-1].Alpha, Points[I].Alpha, Points[I-1].Alpha, Points[I].Alpha);
      Strip(Last[2], Edge[2], Last[3], Edge[3], Col, Points[I-1].Alpha, Points[I].Alpha, 0, 0);
    end;
    Last := Edge;
  end;
  Flush(nil);
end;

procedure StageFan(X, Y: single; const Outline: array of TStagePoint; const Col: TRGB; Alpha: single; Closed: boolean);
var
  I, J: integer;
  P, Q: TStagePoint;

  function Outer(const S: TStagePoint): TStagePoint;
  var
    DX, DY, L: single;
  begin
    DX := (S.X - X) / StageAspect;
    DY := S.Y - Y;
    L := Max(0.001, Sqrt(DX * DX + DY * DY));
    Result.X := S.X + StageW(DX / L * PixelH * 1.3);
    Result.Y := S.Y + DY / L * PixelH * 1.3;
  end;

begin
  if Alpha <= 0 then
    Exit;
  for I := 0 to High(Outline) do
  begin
    J := (I + 1) mod Length(Outline);
    if (J = 0) and not Closed then
      Break;
    P := Outline[I];
    Q := Outline[J];
    Vertex(X, Y, 0.5, 0.5, Col, Alpha);
    Vertex(P.X, P.Y, 0.5, 0.5, Col, Alpha);
    Vertex(Q.X, Q.Y, 0.5, 0.5, Col, Alpha);
    Strip(P, Q, Outer(P), Outer(Q), Col, Alpha, Alpha, 0, 0);
  end;
  Flush(nil);
end;

procedure StageStar(X, Y, Radius: single; const Col: TRGB; Alpha, Angle: single);
var
  Shape: array[0..9] of TStagePoint;
  I: integer;
  R, A: single;
begin
  for I := 0 to 9 do
  begin
    R := Radius;
    if Odd(I) then
      R := Radius * 0.48;
    A := Angle - Pi / 2 + I * Pi / 5;
    Shape[I] := Point(X + StageW(R * Cos(A)), Y + R * Sin(A));
  end;
  StageFan(X, Y, Shape, Col, Alpha);
end;

procedure StageArrow(X, Y, Size: single; Direction: integer; const Col: TRGB; Alpha: single);
var
  Shape: array[0..2] of TStagePoint;
  I: integer;
  A: single;
begin
  case Direction of
    0: A := Pi;
    1: A := 0;
    2: A := -Pi / 2;
    else A := Pi / 2;
  end;
  for I := 0 to 2 do
    Shape[I] := Point(X + StageW(Size * Cos(A + I * 2 * Pi / 3)), Y + Size * Sin(A + I * 2 * Pi / 3));
  StageFan(X, Y, Shape, Col, Alpha);
end;

procedure StageTexture(Texture: TTexture; X, Y, W, H, Alpha, Int: single);
var
  Col: TRGB;
begin
  if (Texture = nil) or Texture.IsEmpty or (Alpha <= 0) then
    Exit;
  Col := StageColor(Int, Int, Int);
  Quad(X, Y, X + W, Y + H, Texture.TexX1, Texture.TexY1, Texture.TexX2, Texture.TexY2,
      Col, Col, Col, Col, Alpha, Alpha, Alpha, Alpha);
  Flush(Texture);
end;

{ text }

type
  TFitEntry = record
    Source, Fitted: UTF8String;
    Size, MaxWidth, Aspect: single;
    Bold: boolean;
  end;

var
  FitCache: array[0..255] of TFitEntry;

procedure SelectFont(Size: single; Bold: boolean);
begin
  SetFontFamily(0);
  if not Bold then
    SetFontStyle(ftRegular)
  else if Size > 40 then
    SetFontStyle(ftBoldHighRes)
  else
    SetFontStyle(ftBold);
  ResetFont;
  SetFontSize(Size);
end;

function StageTextWidth(Size: single; const S: UTF8String; Bold: boolean): single;
begin
  SelectFont(Size, Bold);
  Result := TextWidth(S);
end;

function StageFitText(Size: single; const S: UTF8String; Bold: boolean; MaxWidth: single): UTF8String;
var
  Ellipsis: UTF8String;
  Slot: cardinal;
  I, Lo, Hi, Middle: integer;

  // do not cut inside of a UTF-8 sequence
  function CutAt(Len: integer): UTF8String;
  begin
    while (Len > 0) and (Len < Length(S)) and ((Ord(S[Len+1]) and $C0) = $80) do
      Dec(Len);
    while (Len > 0) and (S[Len] = ' ') do
      Dec(Len);
    Result := Copy(S, 1, Len) + Ellipsis;
  end;

begin
  {$PUSH}{$Q-}{$R-}
  Slot := 5381;
  for I := 1 to Length(S) do
    Slot := Slot * 33 + Ord(S[I]);
  Slot := (Slot + cardinal(Round(Size * 7 + MaxWidth * 3))) and 255;
  {$POP}
  if (FitCache[Slot].Source = S) and (FitCache[Slot].Size = Size) and (FitCache[Slot].MaxWidth = MaxWidth) and
     (FitCache[Slot].Bold = Bold) and (FitCache[Slot].Aspect = StageAspect) then
    Exit(FitCache[Slot].Fitted);

  Ellipsis := UTF8Encode(WideString(WideChar($2026)));
  SelectFont(Size, Bold);
  Result := S;
  if TextWidth(S) > MaxWidth then
  begin
    Lo := 0;
    Hi := Length(S) - 1;
    while Lo < Hi do
    begin
      Middle := (Lo + Hi + 1) div 2;
      if TextWidth(CutAt(Middle)) <= MaxWidth then
        Lo := Middle
      else
        Hi := Middle - 1;
    end;
    Result := CutAt(Lo);
  end;
  FitCache[Slot].Source := S;
  FitCache[Slot].Fitted := Result;
  FitCache[Slot].Size := Size;
  FitCache[Slot].MaxWidth := MaxWidth;
  FitCache[Slot].Bold := Bold;
  FitCache[Slot].Aspect := StageAspect;
end;

procedure StageText(X, Y, Size: single; const S: UTF8String; const Col: TRGB; Alpha: single;
    Align: TTextAlign; Bold: boolean; MaxWidth: single);
var
  Fitted: UTF8String;
begin
  if (S = '') or (Alpha <= 0) then
    Exit;
  Fitted := S;
  if MaxWidth > 0 then
    Fitted := StageFitText(Size, S, Bold, MaxWidth);
  SelectFont(Size, Bold);
  case Align of
    taCenter: X := X - TextWidth(Fitted) / 2;
    taRight:  X := X - TextWidth(Fitted);
  end;
  SetFontPos(X, Y);
  SetFontZ(StageZ);
  SetFontColor(Col.R, Col.G, Col.B, Alpha);
  PrintText(Fitted);
end;

function StageParagraph(X, Y, Size, MaxWidth: single; const S: UTF8String; const Col: TRGB; Alpha: single;
    Align: TTextAlign; Bold: boolean): single;
var
  Rest, Line, Word_, Part: UTF8String;
  P, Q: integer;
  LineH: single;

  procedure Put;
  begin
    StageText(X, Y + Result, Size, Line, Col, Alpha, Align, Bold);
    Result := Result + LineH;
    Line := '';
  end;

begin
  LineH := Size * 1.34;
  Result := 0;
  Rest := StringReplace(S, '\n', #10, [rfReplaceAll]);
  while Rest <> '' do
  begin
    P := Pos(#10, Rest);
    if P = 0 then
      P := Length(Rest) + 1;
    Part := Copy(Rest, 1, P - 1);
    Delete(Rest, 1, P);
    Line := '';
    while Part <> '' do
    begin
      Q := Pos(' ', Part);
      if Q = 0 then
        Q := Length(Part) + 1;
      Word_ := Copy(Part, 1, Q - 1);
      Delete(Part, 1, Q);
      if (Line <> '') and (StageTextWidth(Size, Line + ' ' + Word_, Bold) > MaxWidth) then
        Put;
      if Line <> '' then
        Line := Line + ' ';
      Line := Line + Word_;
    end;
    Put;
    if Rest <> '' then
      Result := Result + 0.4 * LineH;
  end;
end;

{ composed elements }

procedure Beam(X, Angle, Spread, Alpha: single; const Col: TRGB); forward;

procedure StageBeam(X, Angle, Spread, Alpha: single; const Col: TRGB);
begin
  Beam(X, Angle, Spread, Alpha, Col);
  Flush(nil);
end;

// light cone from a lamp above the screen
procedure Beam(X, Angle, Spread, Alpha: single; const Col: TRGB);
const
  COLUMNS = 6;
  ROWS = 4;
  LENGTH_ = 760;
var
  I, J: integer;
  P: array[0..ROWS, 0..COLUMNS] of TStagePoint;
  A: array[0..ROWS, 0..COLUMNS] of single;
  T, U, D: single;
begin
  for J := 0 to ROWS do
  begin
    T := J / ROWS;
    for I := 0 to COLUMNS do
    begin
      U := I / COLUMNS * 2 - 1;
      D := T * LENGTH_;
      P[J, I] := Point(X + StageW(D * Sin(Angle) + U * (6 + D * Spread)), -30 + D * Cos(Angle));
      A[J, I] := Alpha * Sqr(1 - U * U) * Sqr(1 - T);
    end;
  end;
  for J := 0 to ROWS - 1 do
    for I := 0 to COLUMNS - 1 do
      Strip(P[J, I], P[J, I+1], P[J+1, I], P[J+1, I+1], Col, A[J, I], A[J, I+1], A[J+1, I], A[J+1, I+1]);
end;

procedure StageBackground(Dim: single);
const
  DUST = 26;
var
  I: integer;
  T, F, X, Y, OldZ: single;
  Col: TRGB;
  Depth: boolean;
begin
  if ScreenAct = 1 then
  begin
    Renderer.SetClearColor(STAGE_INK.R, STAGE_INK.G, STAGE_INK.B, 0);
    Renderer.ClearFrameBuffer(CLEAR_DEPTH or CLEAR_COLOR);
  end;
  OldZ := StageZ;
  StageZ := 0;
  Depth := Renderer.DepthTest;
  Renderer.DepthTest := false;
  Renderer.Blend := true;
  T := StageTime;

  Quad(0, 0, 800, 600, 0.5, 0.5, 0.5, 0.5, STAGE_INK, STAGE_INK, STAGE_INK2, STAGE_INK2, 1, 1, 1, 1);
  // three lamps that slowly sweep over the stage
  Beam(120, 0.42 + 0.16 * Sin(T * 0.19), 0.17, 0.26, STAGE_CORAL);
  Beam(430, 0.05 + 0.24 * Sin(T * 0.13 + 2), 0.14, 0.13, STAGE_AMBER);
  Beam(700, -0.44 + 0.15 * Sin(T * 0.16 + 4), 0.18, 0.24, STAGE_TEAL);
  Flush(nil);
  StageGlow(150, 640, 260, STAGE_CORAL, 0.13);
  StageGlow(660, 640, 280, STAGE_TEAL, 0.11);

  // dust in the light
  for I := 0 to DUST - 1 do
  begin
    F := Frac(I * 0.618034);
    X := 800 * Frac(F + 0.02 * Sin(T * (0.11 + 0.09 * F) + I));
    Y := 620 - 660 * Frac(T * (0.010 + 0.014 * Frac(I * 0.377)) + Frac(I * 0.271));
    Col := StageMix(STAGE_AMBER, STAGE_WHITE, F);
    StageDisc(X, Y, 0.8 + 1.5 * Frac(I * 0.733), Col, 0.10 + 0.14 * (0.5 + 0.5 * Sin(T * (0.7 + F) + I)));
  end;

  if Dim > 0 then
    StageRect(0, 0, 800, 600, 0, STAGE_INK, Dim);
  Renderer.DepthTest := Depth;
  StageZ := OldZ;
end;

procedure StageButton(X, Y, W, H: single; const Col: TRGB; Alpha, Focus: single);
var
  Grow, Radius: single;
begin
  Grow := 2.2 * Focus;
  Radius := Min(10, H / 2);
  X := X - StageW(Grow);
  W := W + 2 * StageW(Grow);
  Y := Y - Grow;
  H := H + 2 * Grow;
  StageShadow(X, Y + 3, W, H, 14, STAGE_BLACK, 0.35 * Alpha);
  if Focus > 0 then
    StageShadow(X, Y, W, H, 26, Col, 0.55 * Focus * Alpha);
  StageGradient(X, Y, W, H, Radius, StageMix(Col, STAGE_WHITE, 0.10), Col, Alpha, Alpha);
  if Focus > 0 then
    StageOutline(X, Y, W, H, Radius, 1.6, STAGE_WHITE, 0.85 * Focus * Alpha);
end;

function StageKey(X, Y: single; const Key, Pad: UTF8String; Alpha: single): single;
const
  H = STAGE_KEY_H;
var
  W: single;
  S: UTF8String;
  Col: TRGB;
begin
  S := Key;
  if StageInputIsPad and (Pad <> '') then
    S := Pad;
  W := Max(StageW(H), StageTextWidth(14, S, true) + StageW(12));
  if S = 'Arrows' then
    W := StageW(34);
  Result := W;
  if StageInputIsPad and (Pad <> '') then
  begin
    Col := STAGE_TEXT;
    if Pad = 'A' then Col := StageColor(0.42, 0.80, 0.42)
    else if Pad = 'B' then Col := StageColor(0.95, 0.38, 0.38)
    else if Pad = 'X' then Col := StageColor(0.38, 0.62, 0.98)
    else if Pad = 'Y' then Col := StageColor(0.98, 0.80, 0.30);
    StageRect(X, Y, W, H, H / 2, Col, Alpha);
  end
  else
  begin
    StageRect(X, Y + 1.5, W, H, 5, STAGE_LINE, Alpha);
    StageRect(X, Y, W, H, 5, STAGE_TEXT, 0.94 * Alpha);
  end;
  if S = 'Arrows' then
  begin
    StageArrow(X + StageW(8), Y + H / 2, 3.6, 0, STAGE_INK, Alpha);
    StageArrow(X + StageW(26), Y + H / 2, 3.6, 1, STAGE_INK, Alpha);
    StageArrow(X + StageW(17), Y + H / 2 - 4.6, 3.6, 2, STAGE_INK, Alpha);
    StageArrow(X + StageW(17), Y + H / 2 + 4.6, 3.6, 3, STAGE_INK, Alpha);
  end
  else
    StageText(X + W / 2, Y + 1.5, 14, S, STAGE_INK, Alpha, taCenter, true);
end;

function StageHint(X, Y: single; const Key, Pad, Caption: UTF8String; Alpha: single): single;
var
  W: single;
begin
  W := StageKey(X, Y, Key, Pad, Alpha);
  StageText(X + W + StageW(7), Y - 0.5, 16, Caption, STAGE_TEXT, 0.9 * Alpha);
  Result := W + StageW(7) + StageTextWidth(16, Caption) + StageW(20);
end;

procedure StageClip(X, Y, W, H: single);
begin
  Renderer.SetScissorRect(
      Round(X * VertexW) + (ScreenAct - 1) * ScreenWPerScreen,
      Round((RenderH - Y - H) * VertexH),
      Max(0, Round(W * VertexW)), Max(0, Round(H * VertexH)));
  Renderer.ScissorTest := true;
end;

procedure StageClipOff;
begin
  Renderer.ScissorTest := false;
end;

end.
