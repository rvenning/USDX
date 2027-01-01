// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * A song of the career (see UCareer) while it is sung: chooses the part of the song,
 * shows the audience instead of the video, lets the band drop out and the prompter fail,
 * and tells the room what it heard.
 *
 * The song runs as a medley with one song. The sing screen calls the hooks below.
 *}
unit UCareerStage;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  UCareer,
  UCommon,
  UConfetti,
  UIni,
  UPath,
  USong,
  UStage;

type
  TStageKind = (skSong, skEncore, skRehearsal);

  TStageCaption = record
    Text:  UTF8String;
    Value: single;
    Since: double;
  end;

  TStageLight = (slNormal, slAlone, slDark);

  TCareerStage = class
    private
      fActive: boolean;
      Song:    TSong;
      OldMedley: TMedley;
      OldSelected: integer;
      OldMode: TSingMode;
      FirstLine, LastLine: integer; // the part that is sung
      Scored:  integer;
      DropLine, PromptLine, BigLine, BigNote: integer; // -1: none
      DropFrom, DropTo, PromptFrom, PromptTo, BigFrom, BigTo, SongEnd: double;
      Dropped, Prompted, BigStarted, BigDone, EndReached: boolean;
      BigHits: integer;
      HoldNote, HoldBeat, HoldRun: integer;
      Tones:   array[0..127] of integer;
      Heard:   boolean;
      Captions: array of TStageCaption;
      Shown:   TSpring;
      Flash:   single;
      Light:   single; // 1: only the spot
      Anchor:  Int64;  // bytes of the recording at AnchorTime
      AnchorTime: double;
      Confetti: TConfetti;
      procedure Say(const Key: string; Value: single);
      procedure Told(const Text: UTF8String; Value: single);
      function  NoteSeconds(Beats: integer): double;
      procedure KeepRecording(const FileName: IPath);
      procedure Done;
    public
      Career:  TCareer;
      Kind:    TStageKind;
      Key:     UTF8String;
      Room:    TRoom;
      { result }
      Aborted: boolean; // not sung to the end
      Silent:  boolean; // there was no sound from the microphone
      Failed:  boolean; // the song could not be loaded
      Hold:    single;
      Low, High: integer; // halftones above C2, -1: unknown
      RecordTo: IPath;  // where the voice is kept, PATH_NONE: nowhere
      RecordStart: double; // seconds of the song where the recording starts
      Recorded: boolean;

      // returns false if there is no such song
      function  Start(ACareer: TCareer; const AKey: UTF8String; AKind: TStageKind; const ARecordTo: IPath): boolean;
      property  Active: boolean read fActive;

      { called by the sing screen }
      procedure PrepareSong(ASong: TSong);
      procedure LineEnd(Index: integer; Perfection: single);
      procedure Beat(ActualBeat, Tone: integer; Hit: boolean);
      procedure Update;
      procedure DrawBack;
      procedure DrawFront;
      procedure Cancel; // the player leaves
      procedure Error;
      procedure Finish; // goes back to the career
      function  Applause: boolean;
      {$IFDEF DEVDRIVER}
      procedure Simulate(Perf: single);
      function  DropTime: real;
      {$ENDIF}
  end;

function CareerStage: TCareerStage;
// a song of the career is sung
function CareerLive: boolean;

// Look: see TVenue. Level: 0..100. Crowd: part of the places that are taken. Light: 1: only the singer is lit
procedure DrawCareerScene(Look, Capacity: integer; Level, Crowd, Light, BeatPos, Dim: single);
function  RoomColor(Level: single): TRGB;
function  CareerKey(Song: TSong): UTF8String;
// number with sign
function  Signed(Value: single): UTF8String;

implementation

uses
  UUnicodeUtils,
  Math,
  SysUtils,
  UBeatTimer,
  UDisplay,
  UFilesystem,
  UGraphic,
  ULanguage,
  ULog,
  UMusic,
  UNote,
  URecord,
  URenderer,
  UScreenCareer,
  UScreenSong,
  USongs;

const
  SECONDS_SONG  = 85;
  SECONDS_SHORT = 52; // encore and rehearsal
  MIN_BIG_NOTE  = 1.7;
  CAPTION_TIME  = 3.2;

var
  Stage_: TCareerStage = nil;

function CareerStage: TCareerStage;
begin
  if Stage_ = nil then
    Stage_ := TCareerStage.Create;
  Result := Stage_;
end;

function CareerLive: boolean;
begin
  Result := (Stage_ <> nil) and Stage_.fActive;
end;

function CareerKey(Song: TSong): UTF8String;
begin
  Result := Song.Artist + #9 + Song.Title;
end;

function Signed(Value: single): UTF8String;
begin
  Result := IntToStr(Abs(Round(Value)));
  if Round(Value) < 0 then
    Result := UCS4ToUTF8String(UCS4Char($2212)) + Result
  else
    Result := '+' + Result;
end;

function RoomColor(Level: single): TRGB;
begin
  if Level < 56 then
    Result := StageMix(StageColor(0.50, 0.57, 0.78), STAGE_TEAL, Clamp01((Level - 36) / 20))
  else if Level < 72 then
    Result := StageMix(STAGE_TEAL, STAGE_AMBER, (Level - 56) / 16)
  else
    Result := StageMix(STAGE_AMBER, STAGE_CORAL, Clamp01((Level - 72) / 20));
end;

{ the room }

const
  SKY: array[0..5, 0..1] of TRGB = (
    ((R: 0.145; G: 0.070; B: 0.055), (R: 0.300; G: 0.130; B: 0.070)),  // pub
    ((R: 0.055; G: 0.060; B: 0.160), (R: 0.330; G: 0.160; B: 0.200)),  // garden at dusk
    ((R: 0.060; G: 0.035; B: 0.120), (R: 0.190; G: 0.070; B: 0.200)),  // hall
    ((R: 0.030; G: 0.070; B: 0.110), (R: 0.050; G: 0.180; B: 0.220)),  // studio
    ((R: 0.020; G: 0.030; B: 0.100), (R: 0.130; G: 0.090; B: 0.230)),  // open air
    ((R: 0.020; G: 0.022; B: 0.055), (R: 0.080; G: 0.070; B: 0.170))); // arena
  LAMPS: array[0..5, 0..2] of TRGB = (
    ((R: 1.00; G: 0.65; B: 0.30), (R: 1.00; G: 0.45; B: 0.25), (R: 1.00; G: 0.80; B: 0.50)),
    ((R: 1.00; G: 0.72; B: 0.40), (R: 0.95; G: 0.40; B: 0.50), (R: 0.50; G: 0.60; B: 1.00)),
    ((R: 1.00; G: 0.35; B: 0.37), (R: 0.65; G: 0.40; B: 1.00), (R: 1.00; G: 0.72; B: 0.30)),
    ((R: 0.20; G: 0.82; B: 0.76), (R: 0.90; G: 0.95; B: 1.00), (R: 0.30; G: 0.55; B: 1.00)),
    ((R: 1.00; G: 0.35; B: 0.60), (R: 0.25; G: 0.75; B: 1.00), (R: 0.70; G: 0.45; B: 1.00)),
    ((R: 0.25; G: 0.55; B: 1.00), (R: 1.00; G: 0.30; B: 0.45), (R: 0.95; G: 0.95; B: 1.00)));

// always the same number 0..1 for the same arguments
function Noise(A, B: integer): single;
begin
  Result := Frac(Abs(Sin(A * 12.9898 + B * 78.233) * 43758.5453));
end;

procedure Arm(X, Y, TopX, TopY, W: single; const Col: TRGB);
var
  P: array[0..2] of TRibbonPoint;
  I: integer;
begin
  for I := 0 to 2 do
  begin
    P[I].X := X + (TopX - X) * I / 2;
    P[I].Y := Y + (TopY - Y) * I / 2;
    P[I].Width := W * (1 - 0.12 * I);
    P[I].Alpha := 1;
  end;
  P[1].X := P[1].X + (TopX - X) * 0.15;
  StageRibbon(P, 3, Col);
  StageDisc(TopX, TopY, W * 0.62, Col);
end;

procedure DrawCareerScene(Look, Capacity: integer; Level, Crowd, Light, BeatPos, Dim: single);
var
  Rows, Row, I, N, Id: integer;
  Size, X, Y, BaseY, E, Bob, Depth, Away, T, Glow, W, Sway: single;
  Body, Rim, Lamp: TRGB;
  Full: single;
begin
  Look := EnsureRange(Look, 0, High(SKY));
  T := StageTime;
  Full := Clamp01((Level - 15) / 75);
  StageZ := 0;
  Depth := 1 - 0.72 * Light;
  StageGradient(0, 0, 800, 330, 0, StageMix(STAGE_BLACK, SKY[Look][0], Depth), StageMix(STAGE_BLACK, SKY[Look][1], Depth * (0.55 + 0.45 * Full)), 1, 1);
  StageGradient(0, 330, 800, 270, 0, StageMix(STAGE_BLACK, SKY[Look][1], Depth * (0.55 + 0.45 * Full)), STAGE_INK, 1, 1);

  // what the place looks like
  case Look of
    0, 1:
      for I := 0 to 14 do
      begin
        // string of bulbs
        X := 20 + I * 54;
        Y := 62 + 20 * Sin((I mod 5) / 4 * Pi) + 10 * (I div 5);
        Glow := (0.55 + 0.25 * Sin(T * 1.3 + I * 2.1)) * Depth;
        StageGlow(X, Y, 17, STAGE_AMBER, 0.55 * Glow);
        StageDisc(X, Y, 2.3, StageMix(STAGE_AMBER, STAGE_WHITE, 0.5), Glow);
      end;
    2:
      for I := 0 to 1 do
      begin
        // balcony
        StageRect(0, 92 + I * 34, 800, 4, 0, StageMix(SKY[2][1], STAGE_AMBER, 0.25), 0.5 * Depth);
        StageRect(0, 96 + I * 34, 800, 12, 0, STAGE_BLACK, 0.35);
      end;
    3:
      begin
        for I := 0 to 7 do
          StageRect(40 + I * 92, 76, 76, 62, 5, StageMix(SKY[3][1], STAGE_WHITE, 0.06 + 0.05 * Noise(I, 3)), 0.5 * Depth);
        StageRect(364, 82, 72, 21, 6, StageMix(STAGE_CORAL, STAGE_BLACK, 0.15), 0.9 * (1 - Dim));
        StageText(400, 86, 12.5, 'ON AIR', STAGE_WHITE, 1 - Dim, taCenter, true);
      end;
    4:
      for I := 0 to 45 do
        StageDisc(800 * Noise(I, 1), 130 * Noise(I, 2), 0.5 + 0.9 * Noise(I, 3), STAGE_WHITE,
            (0.3 + 0.3 * Sin(T * (0.5 + Noise(I, 4)) + I)) * Depth);
    5:
      for I := 0 to 89 do
        StageDisc(800 * Noise(I, 1), 64 + 74 * Noise(I, 2), 0.7 + 0.7 * Noise(I, 3), StageMix(STAGE_AMBER, STAGE_WHITE, Noise(I, 5)),
            (0.15 + 0.5 * Full * Max(0, Sin(T * (0.8 + 2 * Noise(I, 4)) + I))) * Depth);
  end;

  // lamps: the better the room, the more they move
  for I := 0 to 2 do
  begin
    Lamp := LAMPS[Look][I];
    StageBeam(130 + 270 * I, 0.42 * (1 - I) + (0.10 + 0.16 * Full) * Sin(T * (0.25 + 0.7 * Full) + 2.1 * I), 0.16,
        (0.10 + 0.24 * Full) * (1 - Light) * (0.8 + 0.2 * Cos(2 * Pi * BeatPos)), Lamp);
  end;

  // the audience: the last row first
  if Capacity < 200 then
    Rows := 3
  else if Capacity < 3000 then
    Rows := 4
  else
    Rows := 5;
  for Row := Rows - 1 downto 0 do
  begin
    Depth := Row / Max(1, Rows - 1); // 0: in front
    Size := 1.0 - 0.52 * Depth;
    if Rows = 3 then
      Size := 1.1 - 0.4 * Depth;
    BaseY := 300 - 108 * Power(Depth, 0.85);
    N := Round(11 / Size);
    for I := 0 to N - 1 do
    begin
      Id := Row * 50 + I;
      if Noise(Id, 9) > Crowd then
        Continue;
      X := (I + 0.5 + 0.35 * (Noise(Id, 1) - 0.5) + 0.5 * (Row mod 2)) * 800 / N;
      // somebody always starts first and somebody is never impressed
      E := Clamp01((Level / 100 - 0.14 - 0.55 * Noise(Id, 2)) / 0.28);
      Bob := E * 7 * Size * Abs(Sin(Pi * (BeatPos + 0.12 * Noise(Id, 3))));
      Away := 0;
      if Level < 40 then
        Away := Clamp01((40 - Level) / 18 - 0.9 * Noise(Id, 4));
      Y := BaseY + 10 * (Noise(Id, 5) - 0.5) - Bob;
      Lamp := LAMPS[Look][Id mod 3];
      Body := StageMix(StageMix(STAGE_INK, SKY[Look][1], 0.25 + 0.4 * Depth), Lamp, (0.05 + 0.10 * Full) * (1 - Light));
      Rim := StageMix(Body, Lamp, (0.25 + 0.35 * Full) * (1 - 0.8 * Light));
      W := StageW(23 * Size);
      Sway := Sin(Pi * BeatPos + Noise(Id, 6));
      if E > 0.45 then
      begin
        if Noise(Id, 7) < 0.3 then
        begin
          // light of a phone, moves slowly
          Arm(X + W * 0.7, Y + 8 * Size, X + W * 0.8 + StageW(7 * Size * Sway), Y - 33 * Size, 6 * Size, Body);
          StageGlow(X + W * 0.8 + StageW(7 * Size * Sway), Y - 37 * Size, 15 * Size, STAGE_WHITE, 0.7 * E);
          StageDisc(X + W * 0.8 + StageW(7 * Size * Sway), Y - 37 * Size, 2.6 * Size, STAGE_WHITE, E);
        end
        else
        begin
          Arm(X - W * 0.75, Y + 10 * Size, X - W * 0.95 + StageW(4 * Size * Sway), Y + (4 - 34 * E) * Size, 6.5 * Size, Body);
          Arm(X + W * 0.75, Y + 10 * Size, X + W * 0.95 + StageW(4 * Size * Sway), Y + (4 - 34 * E) * Size, 6.5 * Size, Body);
        end;
      end;
      StageDisc(X + StageW(0.8), Y - 1.0 * Size, 12.4 * Size, Rim);
      StageDisc(X, Y + 0.6 * Size + 3 * Away, 12 * Size, Body);
      // neck, shoulders
      StageRect(X - W * 0.3, Y + 6 * Size, W * 0.6, 14 * Size, 0, Body);
      StageRect(X - W, Y + 13 * Size, 2 * W, 340 - Y, 19 * Size, Body);
      if Away > 0.15 then
      begin
        // looks at the phone
        StageGlow(X, Y + 20 * Size, 20 * Size, StageColor(0.45, 0.65, 1), 0.5 * Away);
        StageRect(X - StageW(3.2 * Size), Y + 17 * Size, StageW(6.4 * Size), 9 * Size, 1.5, StageColor(0.65, 0.8, 1), 0.85 * Away);
      end;
    end;
  end;
  // the edge of the stage
  StageGradient(0, 282, 800, 60, 0, STAGE_INK, STAGE_INK, 0, 0.93);
  StageRect(0, 342, 800, 258, 0, STAGE_INK, 0.93);
  if Light > 0.01 then
  begin
    StageBeam(400, 0, 0.16, 0.55 * Light, STAGE_WHITE);
    StageGlow(400, 330, 170, STAGE_WHITE, 0.20 * Light);
  end;
  if Dim > 0 then
    StageRect(0, 0, 800, 600, 0, STAGE_INK, Dim);
end;

{ TCareerStage }

procedure TCareerStage.Told(const Text: UTF8String; Value: single);
var
  I: integer;
begin
  if Length(Captions) > 3 then
  begin
    for I := 1 to System.High(Captions) do
      Captions[I - 1] := Captions[I];
    SetLength(Captions, Length(Captions) - 1);
  end;
  SetLength(Captions, Length(Captions) + 1);
  Captions[System.High(Captions)].Text := Text;
  Captions[System.High(Captions)].Value := Value;
  Captions[System.High(Captions)].Since := StageTime;
end;

procedure TCareerStage.Say(const Key: string; Value: single);
begin
  Told(Language.Translate('CAREER_LIVE_' + Key), Value);
end;

function TCareerStage.NoteSeconds(Beats: integer): double;
begin
  Result := Beats * 60 / Max(1, Song.BPM);
end;

function TCareerStage.Start(ACareer: TCareer; const AKey: UTF8String; AKind: TStageKind; const ARecordTo: IPath): boolean;
var
  I, Index: integer;
begin
  Index := -1;
  for I := 0 to System.High(CatSongs.Song) do
    if not CatSongs.Song[I].Main and not CatSongs.Song[I].isDuet and (CareerKey(CatSongs.Song[I]) = AKey) then
    begin
      Index := I;
      Break;
    end;
  Result := Index >= 0;
  if not Result then
    Exit;
  Career := ACareer;
  Key := AKey;
  Kind := AKind;
  RecordTo := ARecordTo;
  Recorded := false;
  Aborted := false;
  Silent := false;
  Failed := false;
  Song := nil;
  OldSelected := CatSongs.Selected;
  OldMode := ScreenSong.Mode;
  SetLength(PlaylistMedley.Song, 1);
  PlaylistMedley.Song[0] := Index;
  PlaylistMedley.NumMedleySongs := 1;
  PlaylistMedley.CurrentMedleySong := 0;
  ScreenSong.Mode := smMedley;
  ScreenSong.RapToFreestyle := false;
  ScreenSong.DuetChange := false;
  fActive := true;
  Display.FadeTo(@ScreenSing);
end;

// called when the notes are loaded: decides what is sung and what happens
procedure TCareerStage.PrepareSong(ASong: TSong);
var
  Index: array of integer; // lines with notes
  Starts, Ends: array of double;
  I, J, N, From, To_, First, Last, Count, Long, LongI: integer;
  Moments: string;
  Target: double;

  // best line for something that should happen at this part of the song
  function Find(Where, Min_, Max_: double; Not1, Not2: integer): integer;
  var
    K, M, C: integer;
    Len, Rating, Best: double;
  begin
    Result := -1;
    Best := 1e9;
    for K := First + 2 to Last - 1 do
    begin
      if (Index[K] = Not1) or (Index[K] = Not2) or (K = First) then
        Continue;
      Len := Ends[K] - Starts[K];
      C := 0;
      for M := 0 to Song.Tracks[0].Lines[Index[K]].HighNote do
        if Song.Tracks[0].Lines[Index[K]].Notes[M].NoteType <> ntFreestyle then
          Inc(C);
      if (Len < Min_) or (Len > Max_) or (C < 3) then
        Continue;
      Rating := Abs((Starts[K] - Starts[First]) / Max(1, Ends[Last] - Starts[First]) - Where);
      // a pause before it makes it easier to understand
      if Starts[K] - Ends[K - 1] < 0.25 then
        Rating := Rating + 0.12;
      if Rating < Best then
      begin
        Best := Rating;
        Result := Index[K];
      end;
    end;
  end;

  procedure Times(Line: integer; out A, B: double);
  begin
    with Song.Tracks[0].Lines[Line] do
    begin
      A := GetTimeFromBeat(Notes[0].StartBeat, Song);
      B := GetTimeFromBeat(Notes[HighNote].StartBeat + Notes[HighNote].Duration, Song);
    end;
  end;

begin
  Song := ASong;
  OldMedley := Song.Medley;
  SetLength(Index, 0);
  for I := 0 to System.High(Song.Tracks[0].Lines) do
  begin
    Count := 0;
    for J := 0 to Song.Tracks[0].Lines[I].HighNote do
      if Song.Tracks[0].Lines[I].Notes[J].NoteType <> ntFreestyle then
        Inc(Count);
    if Count > 0 then
    begin
      N := Length(Index);
      SetLength(Index, N + 1);
      SetLength(Starts, N + 1);
      SetLength(Ends, N + 1);
      Index[N] := I;
      Times(I, Starts[N], Ends[N]);
    end;
  end;
  if Length(Index) < 5 then
  begin
    Song.Medley.Source := msNone; // the sing screen reports an error
    Exit;
  end;

  // the refrain
  From := -1;
  To_ := -1;
  if Song.Medley.Source >= msCalculated then
    for I := 0 to System.High(Index) do
    begin
      if (From < 0) and (Song.Tracks[0].Lines[Index[I]].Notes[0].StartBeat >= Song.Medley.StartBeat) then
        From := I;
      if Song.Tracks[0].Lines[Index[I]].Notes[0].StartBeat < Song.Medley.EndBeat then
        To_ := I;
    end;
  Target := SECONDS_SONG;
  if Kind <> skSong then
    Target := SECONDS_SHORT;
  // the last song of the evening is for those who can hold a note: take the part with the long one
  ChooseSection(Starts, Ends, From, To_, Target, First, Last);

  FirstLine := Index[First];
  LastLine := Index[Last];
  Song.Medley.Source := msCalculated;
  Song.Medley.StartBeat := Song.Tracks[0].Lines[FirstLine].Notes[0].StartBeat;
  with Song.Tracks[0].Lines[LastLine] do
    Song.Medley.EndBeat := Notes[HighNote].StartBeat + Notes[HighNote].Duration;
  Song.Medley.FadeIn_time := 5;
  Song.Medley.FadeOut_time := 2.5;
  Scored := Last - First + 1;

  // what happens
  if Kind = skRehearsal then
    Moments := 'B'
  else
    Moments := Career.Moments(Length(Career.Sung), Kind = skEncore);
  DropLine := -1;
  PromptLine := -1;
  BigLine := -1;
  BigNote := -1;
  Long := 0;
  LongI := -1;
  if Pos('B', Moments) > 0 then
    for I := First to Last do
      for J := 0 to Song.Tracks[0].Lines[Index[I]].HighNote do
        with Song.Tracks[0].Lines[Index[I]].Notes[J] do
          // in case of doubt the later one
          if (NoteType in [ntNormal, ntGolden]) and (Duration >= Long * 0.98) and (NoteSeconds(Duration) >= MIN_BIG_NOTE) then
          begin
            Long := Max(Long, Duration);
            LongI := I;
            BigLine := Index[I];
            BigNote := J;
          end;
  if LongI >= 0 then
    with Song.Tracks[0].Lines[BigLine].Notes[BigNote] do
    begin
      BigFrom := GetTimeFromBeat(StartBeat, Song);
      BigTo := GetTimeFromBeat(StartBeat + Duration, Song);
    end;
  if Pos('D', Moments) > 0 then
  begin
    DropLine := Find(0.68, 1.8, 6.5, BigLine, -1);
    if DropLine < 0 then
      DropLine := Find(0.68, 1.2, 9, -1, -1);
  end;
  if Pos('P', Moments) > 0 then
  begin
    PromptLine := Find(0.36, 1.8, 7, BigLine, DropLine);
    // all lyrics are hidden, so the one after the other would be too much
    if (PromptLine >= 0) and (DropLine >= 0) and (Abs(PromptLine - DropLine) < 2) then
      PromptLine := -1;
  end;
  if DropLine >= 0 then
  begin
    Times(DropLine, DropFrom, DropTo);
    for I := First + 1 to Last do
      if Index[I] = DropLine then
        DropFrom := Max(DropFrom - 0.45, (Ends[I - 1] + Starts[I]) / 2);
  end;
  if PromptLine >= 0 then
  begin
    Times(PromptLine, PromptFrom, PromptTo);
    for I := First + 1 to Last do
      if Index[I] = PromptLine then
        PromptFrom := Max(PromptFrom - 0.25, Ends[I - 1]);
  end;
  SongEnd := Ends[Last];

  Dropped := false;
  Prompted := false;
  BigStarted := false;
  BigDone := false;
  EndReached := false;
  BigHits := 0;
  HoldNote := -1;
  HoldRun := 0;
  Hold := 0;
  Low := -1;
  High := -1;
  Heard := false;
  FillChar(Tones, SizeOf(Tones), 0);
  SetLength(Captions, 0);
  Flash := 0;
  Light := 0;
  AnchorTime := -1;
  Confetti.Clear;
  if Kind <> skRehearsal then
  begin
    Career.OpenRoom(Room, Key, Scored, Kind = skEncore);
    Shown.Jump(Room.Level);
  end;
  AudioInputProcessor.Sound[0].KeepAll := RecordTo.IsSet;
end;

procedure TCareerStage.LineEnd(Index: integer; Perfection: single);
var
  Before: single;
  Streak: integer;
begin
  if (Kind = skRehearsal) or (Index < FirstLine) or (Index > LastLine) then
  begin
    Room.PerfSum := Room.PerfSum + Perfection;
    Inc(Room.Lines);
    Exit;
  end;
  Before := Room.Level;
  Streak := Room.Streak;
  Room.Line(Perfection);
  if Index = DropLine then
  begin
    Before := Room.Level;
    if Room.Moment(mkDropOut, Perfection) then
    begin
      Say('DROP_GOOD', Room.Level - Before);
      Flash := 1;
      AudioPlayback.PlaySound(SoundLib.Applause);
      Confetti.Throw(400, 200, 60);
    end
    else
      Say('DROP_BAD', Room.Level - Before);
  end
  else if Index = PromptLine then
  begin
    Before := Room.Level;
    if Room.Moment(mkPrompter, Perfection) then
      Say('PROMPT_GOOD', Room.Level - Before)
    else
      Say('PROMPT_BAD', Room.Level - Before);
  end
  else if Room.CameBack and (Room.Reasons.Items[Room.Reasons.Count - 1].Kind = rkComeback) and (Before < 54) then
  begin
    Say('COMEBACK', Room.Level - Before);
    Flash := 1;
  end
  else if (Room.Streak <> Streak) and (Room.Streak mod Room.StreakStep = 0) and (Room.Streak > 0) then
    Told(Format(Language.Translate('CAREER_LIVE_STREAK'), [Room.Streak]), Room.Level - Before)
  else if Room.Level - Before >= 3 then
    Say('LINE_GOOD', Room.Level - Before)
  else if Room.Level - Before <= -3 then
    Say('LINE_BAD', Room.Level - Before);
end;

// one beat of the microphone while a note is sung
procedure TCareerStage.Beat(ActualBeat, Tone: integer; Hit: boolean);
var
  L, N, Note: integer;
begin
  Heard := true;
  if not Hit then
    Exit;
  if (Tone >= 0) and (Tone <= System.High(Tones)) then
    Inc(Tones[Tone]);
  // the note it belongs to
  Note := -1;
  for L := Max(0, Song.Tracks[0].CurrentLine - 1) to Min(Song.Tracks[0].CurrentLine, System.High(Song.Tracks[0].Lines)) do
    for N := 0 to Song.Tracks[0].Lines[L].HighNote do
      with Song.Tracks[0].Lines[L].Notes[N] do
        if (ActualBeat >= StartBeat) and (ActualBeat < StartBeat + Duration) then
        begin
          Note := StartBeat;
          if (L = BigLine) and (N = BigNote) then
            Inc(BigHits);
        end;
  // a very short gap is a mistake of the detection
  if (Note = HoldNote) and (ActualBeat - HoldBeat <= 2) then
    HoldRun := HoldRun + ActualBeat - HoldBeat
  else
    HoldRun := 1;
  HoldNote := Note;
  HoldBeat := ActualBeat;
  Hold := Max(Hold, NoteSeconds(HoldRun));
end;

procedure TCareerStage.Update;
var
  Time, Before, Part: double;
  Sound: TCaptureBuffer;
begin
  Time := LyricsState.GetCurrentTime;
  if (AnchorTime < 0) and RecordTo.IsSet and (Time > SongEnd - 30) then
  begin
    // the recording runs since the microphone was opened, this is the connection to the song
    Sound := AudioInputProcessor.Sound[0];
    Anchor := Sound.LogBuffer.Size;
    AnchorTime := Time;
  end;

  // the band stops, and the voice of the original singer with it
  if (DropLine >= 0) and not Dropped and (Time >= DropFrom) and (Time < DropTo) then
  begin
    Dropped := true;
    AudioPlayback.Fade(0.12, 0);
  end
  else if Dropped and (DropLine >= 0) and (Time >= DropTo) then
  begin
    AudioPlayback.Fade(0.15, 1);
    Dropped := false;
    DropFrom := 1e9;
  end;
  ScreenSing.Settings.LyricsVisible := not ((PromptLine >= 0) and (Time >= PromptFrom) and (Time < PromptTo));
  Light := Approach(Light, IfThen(Dropped, 1, 0), 9);

  // shortly after its end, because the microphone is late
  if (BigLine >= 0) and not BigDone and (LyricsState.CurrentBeatD >
      Song.Tracks[0].Lines[BigLine].Notes[BigNote].StartBeat + Song.Tracks[0].Lines[BigLine].Notes[BigNote].Duration) then
  begin
    BigDone := true;
    Part := BigHits / Max(1, Song.Tracks[0].Lines[BigLine].Notes[BigNote].Duration);
    if Kind <> skRehearsal then
    begin
      Before := Room.Level;
      if Room.Moment(mkBigNote, Part) then
      begin
        Told(Format(Language.Translate('CAREER_LIVE_BIG_GOOD'), [BigTo - BigFrom]), Room.Level - Before);
        Flash := 1;
        AudioPlayback.PlaySound(SoundLib.Applause);
      end
      else if Part > 0.3 then
        Say('BIG_BAD', 0);
    end;
  end;
  if Time > SongEnd + 0.35 then
    EndReached := true;
end;

{ drawing }

procedure TCareerStage.DrawBack;
var
  Tempo, Crowd: double;
begin
  Tempo := Song.BPM / 4;
  while Tempo > 140 do
    Tempo := Tempo / 2;
  Shown.Follow(Room.Level, 7, StageDelta);
  Flash := Max(0, Flash - StageDelta * 0.9);
  if Kind = skRehearsal then
    DrawCareerScene(VENUES[Career.Gig.Venue].Look, VENUES[Career.Gig.Venue].Capacity, 45, 0, 0.35, 0, 0.1)
  else
  begin
    // people leave a bad show and come back for a good one
    Crowd := 0.62 + 0.4 * Clamp01((Shown.Value - 12) / 45);
    DrawCareerScene(VENUES[Career.Gig.Venue].Look, VENUES[Career.Gig.Venue].Capacity, Min(100, Shown.Value + 25 * Flash), Crowd,
        Light, (LyricsState.GetCurrentTime - Song.GAP / 1000) * Tempo / 60, 0);
  end;
  if Flash > 0 then
    StageRect(0, 0, 800, 320, 0, STAGE_WHITE, 0.25 * Sqr(Flash));
end;

procedure TCareerStage.DrawFront;
const
  BAR_W = 300;
  BAR_Y = 42;
  BAR_X = 400 - BAR_W / 2;
var
  I: integer;
  A, Y, X, Target, Time: single;
  Col: TRGB;
  S: UTF8String;

  procedure Announce(const Key: string; From, To_: double; Ahead: single; const Color: TRGB);
  var
    Left, P: single;
    T: UTF8String;
  begin
    if (Time < From - Ahead) or (Time > To_) then
      Exit;
    Left := From - Time;
    P := Clamp01((Time - From + Ahead) * 4);
    StageRect(210, 104, 380, 52, 14, STAGE_INK, 0.78 * P);
    StageOutline(210, 104, 380, 52, 14, 1.6, Color, 0.9 * P);
    if Left > 0 then
    begin
      T := Language.Translate('CAREER_LIVE_' + Key + '_SOON');
      StageText(400, 109, 20, T, STAGE_WHITE, P, taCenter, true, 360);
      StageRect(230, 142, 340 * Left / Ahead, 5, 2.5, Color, P);
    end
    else
    begin
      T := Language.Translate('CAREER_LIVE_' + Key + '_NOW');
      StageText(400, 112 - 2 * Sin(StageTime * 9), 26, T, Color, P, taCenter, true, 360);
    end;
  end;

begin
  StageZ := 0.9;
  Time := LyricsState.GetCurrentTime;
  StageGradient(0, 0, 800, 84, 0, STAGE_INK, STAGE_INK, 0.85, 0);
  // where and what
  StageText(24, 16, 17, Language.Translate('CAREER_VENUE_' + VENUES[Career.Gig.Venue].Id), STAGE_WHITE, 0.95, taLeft, true, 200);
  case Kind of
    skEncore:    S := Language.Translate('CAREER_ENCORE');
    skRehearsal: S := Language.Translate('CAREER_REHEARSAL');
    else S := Format(Language.Translate('CAREER_SONG_OF'), [Length(Career.Sung) + 1, Career.SongsTonight]);
  end;
  StageText(24, 38, 15, S, STAGE_MUTED, 1, taLeft, false, 200);
  StageText(776, 16, 17, Song.Title, STAGE_WHITE, 0.95, taRight, true, 205);
  StageText(776, 38, 15, Song.Artist, STAGE_MUTED, 1, taRight, false, 205);

  if Kind = skRehearsal then
    StageText(400, 20, 22, Language.Translate('CAREER_EMPTY_ROOM'), STAGE_MUTED, 1, taCenter, true, 320)
  else
  begin
    // the room
    Col := RoomColor(Shown.Value);
    StageText(BAR_X, 16, 20, Language.Translate('CAREER_MOOD_' + IntToStr(RoomMood(Shown.Value))), Col, 1, taLeft, true);
    StageText(BAR_X + BAR_W, 16, 20, IntToStr(Round(Shown.Value)), STAGE_WHITE, 1, taRight, true);
    StageRect(BAR_X, BAR_Y, BAR_W, 12, 6, STAGE_PANEL, 0.95);
    StageGradientH(BAR_X, BAR_Y, Max(StageW(12), BAR_W * Shown.Value / 100), 12, 6, StageMix(Col, STAGE_INK, 0.35), Col, 1, 1);
    Target := 0;
    S := '';
    if Kind = skEncore then
    begin
      Target := ROOM_ENCORE;
      S := Language.Translate('CAREER_LIVE_TARGET_ENCORE');
    end
    else
    begin
      Target := Career.Target(Length(Career.Sung));
      if VENUES[Career.Gig.Venue].Twist = twShow then
        S := Language.Translate('CAREER_LIVE_TARGET_SHOW')
      else if Target > 0 then
        S := Language.Translate('CAREER_RIVAL_' + Career.Rivals);
    end;
    if Target > 0 then
    begin
      X := BAR_X + BAR_W * Target / 100;
      StageRect(X - 1.2, BAR_Y - 4, 2.4, 20, 1, STAGE_WHITE);
      StageText(X, BAR_Y + 18, 14, S + ' ' + IntToStr(Round(Target)), STAGE_WHITE, 0.9, taCenter, true);
    end;
  end;

  // the newest one on top
  Y := 84;
  if (DropLine >= 0) and (Time > DropFrom - 4) and (Time < DropTo) or (BigLine >= 0) and (Time > BigFrom - 3) and (Time < BigTo) or
      (PromptLine >= 0) and (Time > PromptFrom - 3) and (Time < PromptTo) then
    Y := 166;
  for I := System.High(Captions) downto 0 do
  begin
    A := StageTime - Captions[I].Since;
    if A > CAPTION_TIME then
      Continue;
    A := Clamp01(A * 6) * Clamp01((CAPTION_TIME - A) * 2);
    S := Captions[I].Text;
    X := StageTextWidth(19, S, true);
    if Round(Captions[I].Value) <> 0 then
      X := X + StageW(36);
    StageRect(400 - X / 2 - StageW(12), Y, X + StageW(24), 28, 14, STAGE_INK, 0.72 * A);
    Col := STAGE_TEAL;
    if Captions[I].Value < 0 then
      Col := STAGE_CORAL;
    if Round(Captions[I].Value) <> 0 then
      StageText(400 - X / 2, Y + 3, 19, Signed(Captions[I].Value), Col, A, taLeft, true);
    StageText(400 + X / 2, Y + 3, 19, S, STAGE_WHITE, A, taRight, true);
    Y := Y + 32;
  end;

  if BigLine >= 0 then
  begin
    Announce('BIG', BigFrom, BigTo, 3, STAGE_AMBER);
    if (Time >= BigFrom) and (Time < BigTo) then
    begin
      // how much of it is held
      StageRect(230, 146, 340, 5, 2.5, STAGE_PANEL);
      StageRect(230, 146, 340 * Clamp01(BigHits / Max(1, Song.Tracks[0].Lines[BigLine].Notes[BigNote].Duration)), 5, 2.5, STAGE_AMBER);
    end;
  end;
  if PromptLine >= 0 then
    Announce('PROMPT', PromptFrom, PromptTo, 3, STAGE_CORAL);
  if DropLine >= 0 then
    if Dropped or (DropFrom < 1e8) then
      Announce('DROP', DropFrom, DropTo, 4, STAGE_TEAL);
  // not in front of notes and lyrics
  StageClip(0, 0, 800, 288);
  Confetti.Draw;
  StageClipOff;
  StageZ := 0;
end;

{ the end }

procedure TCareerStage.Cancel;
begin
  if not EndReached then
    Aborted := true;
end;

procedure TCareerStage.Done;
begin
  if Song <> nil then
    Song.Medley := OldMedley;
  AudioInputProcessor.Sound[0].KeepAll := false;
  CatSongs.Selected := OldSelected;
  ScreenSong.Mode := OldMode;
  SetLength(PlaylistMedley.Song, 0);
  PlaylistMedley.NumMedleySongs := 0;
  fActive := false;
end;

procedure TCareerStage.Error;
begin
  Failed := true;
  Aborted := true;
  Done;
  ScreenCareer.SongEnded;
end;

// range of the voice without the few beats that were detected wrongly
procedure FindRange(const Tones: array of integer; out Low, High: integer);
var
  I, Sum, Count: integer;
begin
  Low := -1;
  High := -1;
  Sum := 0;
  for I := 0 to System.High(Tones) do
    Inc(Sum, Tones[I]);
  if Sum < 40 then
    Exit;
  Count := 0;
  for I := 0 to System.High(Tones) do
  begin
    Inc(Count, Tones[I]);
    if (Low < 0) and (Count > Sum * 0.03) then
      Low := I;
    if (High < 0) and (Count >= Sum * 0.97) then
      High := I;
  end;
end;

procedure TCareerStage.Finish;
begin
  Aborted := Aborted or not EndReached;
  Silent := not Aborted and not Heard;
  FindRange(Tones, Low, High);
  if not Aborted and not Silent and RecordTo.IsSet and (AnchorTime > 0) then
    try
      KeepRecording(RecordTo);
    except
      on E: Exception do
        Log.LogError('The recording could not be saved: ' + E.Message, 'TCareerStage.Finish');
    end;
  AudioInputProcessor.Sound[0].LogBuffer.Clear;
  Done;
  Display.FadeTo(@ScreenCareer);
  ScreenCareer.SongEnded;
end;

function TCareerStage.Applause: boolean;
begin
  Result := (Kind <> skRehearsal) and (Room.Level >= 45);
end;

// WAV file with the voice from the first line on
procedure TCareerStage.KeepRecording(const FileName: IPath);
type
  THeader = packed record
    Riff: array[0..3] of AnsiChar;
    Size: cardinal;
    Wave, Fmt: array[0..3] of AnsiChar;
    FmtSize: cardinal;
    Format, Channels: word;
    Rate, ByteRate: cardinal;
    Align, Bits: word;
    Data: array[0..3] of AnsiChar;
    DataSize: cardinal;
  end;
var
  Head: THeader;
  Sound: TCaptureBuffer;
  Rate: integer;
  From, To_: Int64;
  Stream: TStream;
begin
  Sound := AudioInputProcessor.Sound[0];
  if (Sound.AudioFormat = nil) or (Sound.AudioFormat.Format <> asfS16) then
    Exit;
  Rate := Round(Sound.AudioFormat.SampleRate);
  RecordStart := GetTimeFromBeat(Song.Tracks[0].Lines[FirstLine].Notes[0].StartBeat, Song) - 0.5;
  // the sound of a moment arrives later
  From := Anchor + 2 * Round((RecordStart - AnchorTime + Ini.MicDelay / 1000) * Rate);
  To_ := Min(Sound.LogBuffer.Size, From + 2 * Round((SongEnd + 1 - RecordStart) * Rate));
  if From < 0 then
  begin
    RecordStart := RecordStart - From / 2 / Rate;
    From := 0;
  end;
  if To_ - From < 4 * Rate then
    Exit;
  Head.Riff := 'RIFF';
  Head.Wave := 'WAVE';
  Head.Fmt := 'fmt ';
  Head.Data := 'data';
  Head.FmtSize := 16;
  Head.Format := 1;
  Head.Channels := 1;
  Head.Rate := Rate;
  Head.ByteRate := 2 * Rate;
  Head.Align := 2;
  Head.Bits := 16;
  Head.DataSize := To_ - From;
  Head.Size := Head.DataSize + 36;
  Stream := TBinaryFileStream.Create(FileName, fmCreate);
  try
    Stream.WriteBuffer(Head, SizeOf(Head));
    Stream.WriteBuffer(PByte(PtrUInt(Sound.LogBuffer.Memory) + PtrUInt(From))^, To_ - From);
    Recorded := true;
  finally
    Stream.Free;
  end;
end;

{$IFDEF DEVDRIVER}
// a little before the band drops out
function TCareerStage.DropTime: real;
begin
  if DropLine < 0 then
    Exit(SongEnd - 31);
  Result := GetTimeFromBeat(Song.Tracks[0].Lines[Max(0, DropLine - 1)].Notes[0].StartBeat, Song);
end;

// ends the song as if it was sung like this
procedure TCareerStage.Simulate(Perf: single);
var
  I, L: integer;
begin
  Heard := true;
  for L := Song.Tracks[0].CurrentLine + 1 to LastLine do
    if (L >= FirstLine) and (Song.Tracks[0].Lines[L].ScoreValue > 0) then
    begin
      BigDone := true;
      LineEnd(L, EnsureRange(Perf + 0.3 * (Random - 0.5), 0, 1));
    end;
  for I := 20 to 34 do
    Tones[I] := 20;
  Hold := Max(Hold, 1 + 2 * Random);
  EndReached := true;
  ScreenSing.EndSong;
end;
{$ENDIF}

end.
