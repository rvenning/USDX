// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * Notes of the singing screen with a dot that follows the voice.
 *
 * The dot moves from note to note with the music and up and down with the pitch. A trail
 * shows what was sung in this line. Notes fill with the color of the player where the
 * score counted them as hit, so the display never promises points that were not given.
 *}
unit USingPitchView;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

// false if the player prefers the classic bars
function PitchViewActive: boolean;

// has to be called when a song starts
procedure PitchViewReset;

// panel and lines behind the notes
procedure PitchViewDrawStaff(Left, Top, Right: single; LineSpacing: integer);

// Top: y-position of the base note of the line (like in UDraw)
procedure PitchViewDraw(Left, Top, Right: single; PlayerIndex, LineSpacing: integer);

implementation

uses
  Math,
  SysUtils,
  UCommon,
  UDraw,
  UGraphic,
  UIni,
  UMusic,
  UNote,
  UPitchTracker,
  URenderer,
  UScreenSingController,
  USong,
  UStage,
  UThemes;

const
  MAX_TRAIL  = 600;
  MAX_SPARKS = 40;
  ORB_RADIUS = 6.5;

type
  TTrailPoint = record
    Beat, Tone: single;
    Hit:   boolean;
    Start: boolean; // not connected with the point before
  end;

  TSpark = record
    X, Y, VX, VY, Life, Size: single;
    Col: TRGB;
  end;

  TPlayerView = record
    Line, Track: integer;
    Voice:   TSpring;  // halftones, folded into the octave of the notes
    Octave:  integer;
    Presence: single;  // 0: silent .. 1: singing
    Heat:    single;   // 0: beside the note .. 1: on the note
    Appear:  single;
    Bump:    single;
    Silent:  single;   // seconds
    Trail:   array[0..MAX_TRAIL-1] of TTrailPoint;
    Count:   integer;
    Done:    integer;  // notes of the line that are already rated
    Sparks:  array[0..MAX_SPARKS-1] of TSpark;
    NextSpark: integer;
  end;

var
  Views: array[0..UIni.IMaxPlayerCount-1] of TPlayerView;
  Ribbon: array[0..MAX_TRAIL] of TRibbonPoint;

function PitchViewActive: boolean;
begin
  Result := Ini.PitchFeedback = 0;
end;

procedure PitchViewReset;
var
  I, J: integer;
begin
  for I := 0 to High(Views) do
  begin
    Views[I].Line := -1;
    Views[I].Voice.Jump(0);
    Views[I].Presence := 0;
    Views[I].Heat := 0;
    Views[I].Octave := 0;
    Views[I].Count := 0;
    Views[I].Silent := 10;
    for J := 0 to MAX_SPARKS - 1 do
      Views[I].Sparks[J].Life := 0;
  end;
end;

procedure PitchViewDrawStaff(Left, Top, Right: single; LineSpacing: integer);
var
  I: integer;
begin
  StageRect(Left, Top - 2, Right - Left, 9 * LineSpacing + 4, 12, STAGE_INK, 0.46);
  for I := 0 to 4 do
    StageRect(Left + StageW(12), Top + (2 * I + 0.5) * LineSpacing, Right - Left - StageW(24), 1, 0, STAGE_WHITE, 0.09);
end;

procedure AddSpark(var View: TPlayerView; X, Y, Speed, Size: single; const Col: TRGB);
var
  Angle: single;
begin
  Angle := Random * 2 * Pi;
  View.NextSpark := (View.NextSpark + 1) mod MAX_SPARKS;
  View.Sparks[View.NextSpark].X := X;
  View.Sparks[View.NextSpark].Y := Y;
  View.Sparks[View.NextSpark].VX := Cos(Angle) * Speed * (0.4 + 0.6 * Random);
  View.Sparks[View.NextSpark].VY := Sin(Angle) * Speed * (0.4 + 0.6 * Random);
  View.Sparks[View.NextSpark].Life := 1;
  View.Sparks[View.NextSpark].Size := Size;
  View.Sparks[View.NextSpark].Col := Col;
end;

procedure PitchViewDraw(Left, Top, Right: single; PlayerIndex, LineSpacing: integer);
var
  View: ^TPlayerView;
  Line: PLine;
  LineLength: real;
  Scale, Beat, H, Now_: single;
  Col, Bright: TRGB;
  I, N, Active, Range: integer;
  Reference: single;
  Pitch: TVoicePitch;
  Tone, X, Y, X1, X2, Low, Top_: single;
  OnNote: boolean;

  function BeatX(B: single): single;
  begin
    Result := Left + (B - Line^.Notes[0].StartBeat) * Scale;
  end;

  function ToneY(T: single): single;
  begin
    Result := Top - (T - Line^.BaseNote) * LineSpacing / 2;
  end;

  // the note at this beat, the next one if there is a gap, or the last one
  function NoteAt(B: single; out Inside: boolean): integer;
  var
    K: integer;
  begin
    Inside := false;
    for K := 0 to Line^.HighNote do
      if B < Line^.Notes[K].StartBeat + Line^.Notes[K].Duration then
      begin
        Inside := B >= Line^.Notes[K].StartBeat;
        Exit(K);
      end;
    Result := Line^.HighNote;
  end;

  function IsGolden(K: integer): boolean;
  begin
    Result := Line^.Notes[K].NoteType in [ntGolden, ntRapGolden];
  end;

  function IsRap(K: integer): boolean;
  begin
    Result := Line^.Notes[K].NoteType in [ntRap, ntRapGolden];
  end;

  // share of the note that was hit according to the score
  function HitShare(K: integer): single;
  var
    J: integer;
  begin
    Result := 0;
    for J := 0 to Player[PlayerIndex].HighNote do
      with Player[PlayerIndex].Note[J] do
        if Hit then
          Result := Result + Max(0, Min(Start + Duration, Line^.Notes[K].StartBeat + Line^.Notes[K].Duration) -
              Max(Start, Line^.Notes[K].StartBeat));
    Result := Result / Max(1, Line^.Notes[K].Duration);
  end;

  procedure DrawNotes;
  var
    K, J: integer;
    A, Wave, Radius, R1, R2: single;
    Base, Fill: TRGB;
  begin
    for K := 0 to Line^.HighNote do
    begin
      if Line^.Notes[K].NoteType = ntFreestyle then
        Continue;
      X1 := BeatX(Line^.Notes[K].StartBeat) + StageW(1);
      X2 := Max(X1 + StageW(6), BeatX(Line^.Notes[K].StartBeat + Line^.Notes[K].Duration) - StageW(1));
      Y := ToneY(Line^.Notes[K].Tone);
      Radius := H;
      Base := StageMix(Col, STAGE_WHITE, 0.55);
      Fill := Col;
      if IsGolden(K) then
      begin
        Base := STAGE_AMBER;
        Fill := StageColor(1, 0.80, 0.36);
      end;

      if ScreenSing.Settings.NotesVisible[PlayerIndex] then
      begin
        A := 0.30;
        if K = Active then
          A := 0.42;
        if IsGolden(K) then
          StageShadow(X1, Y - H, X2 - X1, 2 * H, 20, STAGE_AMBER, 0.40 + 0.12 * Sin(Now_ * 3 + K));
        if IsRap(K) then
        begin
          // spoken: an open shape, the pitch does not matter
          StageRect(X1, Y - H, X2 - X1, 2 * H, Radius, Base, A * 0.45);
          Wave := X1 + StageW(H);
          while Wave < X2 - StageW(H * 0.6) do
          begin
            StageDisc(Wave, Y, H * 0.26, Base, 0.8);
            Wave := Wave + StageW(H * 1.1);
          end;
        end
        else
          StageRect(X1, Y - H, X2 - X1, 2 * H, Radius, Base, A);
        StageOutline(X1, Y - H, X2 - X1, 2 * H, Radius, 1.3, Base, 0.85);
      end;

      if ScreenSing.Settings.InputVisible then
        for J := 0 to Player[PlayerIndex].HighNote do
          with Player[PlayerIndex].Note[J] do
            if Hit and (Start < Line^.Notes[K].StartBeat + Line^.Notes[K].Duration) and (Start + Duration > Line^.Notes[K].StartBeat) then
            begin
              // the beat that is sung right now grows with the music
              R1 := Max(X1, BeatX(Start));
              R2 := Min(X2, BeatX(Min(Start + Duration, Max(Start, Beat))));
              if Start <= Line^.Notes[K].StartBeat then
                R1 := X1;
              if R2 - R1 > StageW(1) then
              begin
                StageShadow(R1, Y - H, R2 - R1, 2 * H, 14, Fill, 0.45);
                StageGradient(R1, Y - H, R2 - R1, 2 * H, Min(Radius, (R2 - R1) / 2 / StageAspect),
                  StageMix(Fill, STAGE_WHITE, 0.35), Fill, 1, 1);
              end;
            end;

      if IsGolden(K) and ScreenSing.Settings.NotesVisible[PlayerIndex] then
        for J := 0 to Min(5, Trunc((X2 - X1) / StageW(22))) do
        begin
          A := Frac(Now_ * 0.55 + J * 0.37 + K * 0.21);
          StageStar(X1 + StageW(8) + (X2 - X1 - StageW(16)) * Frac(J * 0.618 + 0.2), Y + H * 0.9 * Sin(J * 2.4 + K),
            (1.5 + H * 0.45) * Sin(A * Pi), STAGE_WHITE, 0.95 * Sin(A * Pi), A);
        end;
    end;
  end;

  procedure DrawTrail;
  var
    From, K, C: integer;
    Hot: boolean;
    A: single;
  begin
    From := 0;
    while From < View^.Count - 1 do
    begin
      C := 0;
      Hot := View^.Trail[From+1].Hit;
      K := From;
      while (K < View^.Count) and ((K = From) or (not View^.Trail[K].Start and (View^.Trail[K].Hit = Hot))) do
      begin
        // the newest part is bright, the rest of the line stays visible
        A := Beat - View^.Trail[K].Beat;
        A := Max(0.45, 0.95 - A * 0.08);
        Ribbon[C].X := BeatX(View^.Trail[K].Beat);
        Ribbon[C].Y := EnsureRange(ToneY(View^.Trail[K].Tone), Top_, Low);
        Ribbon[C].Width := 3;
        if Hot then
          Ribbon[C].Width := 4;
        Ribbon[C].Alpha := A;
        Inc(C);
        Inc(K);
      end;
      if C > 1 then
        if Hot then
          StageRibbon(Ribbon, C, Bright)
        else
          StageRibbon(Ribbon, C, StageMix(Col, STAGE_MUTED, 0.5));
      if (K < View^.Count) and View^.Trail[K].Start then
        From := K
      else
        From := Max(From + 1, K - 1);
    end;
  end;

begin
  if (PlayerIndex > High(Views)) then
    Exit;
  View := @Views[PlayerIndex];
  I := GetPlayerTrackIndex(PlayerIndex);
  Line := @CurrentSong.Tracks[I].Lines[CurrentSong.Tracks[I].CurrentLine];
  if (Line^.HighNote < 0) or not Line^.HasLength(LineLength) or (LineLength <= 0) then
    Exit;

  Scale := (Right - Left) / LineLength;
  Beat := LyricsState.MidBeatD;
  Now_ := StageTime;
  H := NotesH[PlayerIndex];
  Col := GetPlayerColor(Ini.SingColor[PlayerIndex]);
  Bright := StageMix(Col, STAGE_WHITE, 0.45);
  // borders of the staff, see the positions in UDraw.SingDraw
  if LineSpacing = 15 then
  begin
    Low := Top + 24;
    Top_ := Top - 99;
  end
  else
  begin
    Low := Top + 9;
    Top_ := Top - 91;
  end;

  if (View^.Line <> CurrentSong.Tracks[I].CurrentLine) or (View^.Track <> I) then
  begin
    View^.Line := CurrentSong.Tracks[I].CurrentLine;
    View^.Track := I;
    View^.Count := 0;
    View^.Appear := 0;
    View^.Done := 0;
    N := NoteAt(Beat, OnNote);
    View^.Voice.Jump(Line^.Notes[N].Tone);
  end;

  Active := NoteAt(Beat, OnNote);
  Reference := Line^.Notes[Active].Tone;
  if not OnNote then
    N := -1
  else
    N := Active;

  if StageDelta > 0 then
  begin
    Pitch := TrackPitch(PlayerIndex);
    View^.Appear := Approach(View^.Appear, 1, 6);
    if Pitch.Voiced then
    begin
      // Only the note counts, not the octave (as in the score). Stay in the octave that was
      // chosen unless it is clearly wrong, otherwise the dot would flip at a distance of 6
      Tone := Pitch.Tone + 12 * View^.Octave;
      if (View^.Silent > 0.12) or (Abs(Tone - Reference) > 7.5) then
      begin
        View^.Octave := Round((Reference - Pitch.Tone) / 12);
        Tone := Pitch.Tone + 12 * View^.Octave;
      end;
      if (N >= 0) and IsRap(N) then
        Tone := Reference + EnsureRange((Tone - Reference) * 0.25, -1, 1);
      if View^.Silent > 0.12 then
        View^.Voice.Jump(Tone);
      // fast enough for a vibrato, slow enough to hide the noise of the analysis
      View^.Voice.Follow(Tone, 38, StageDelta);
      View^.Silent := 0;
      View^.Presence := Approach(View^.Presence, 1, 24);
    end
    else
    begin
      View^.Silent := View^.Silent + StageDelta;
      if View^.Silent > 0.08 then
        View^.Presence := Approach(View^.Presence, 0, 9);
      if View^.Silent > 0.35 then
        View^.Voice.Follow(Reference, 5, StageDelta);
    end;

    Range := 2 - Player[PlayerIndex].Level;
    OnNote := (N >= 0) and (View^.Silent < 0.1) and (Line^.Notes[N].NoteType <> ntFreestyle) and
        (IsRap(N) or (Abs(View^.Voice.Value - Reference) <= Range + 0.5));
    if OnNote then
      View^.Heat := Approach(View^.Heat, 1, 16)
    else
      View^.Heat := Approach(View^.Heat, 0, 10);
    View^.Bump := Approach(View^.Bump, 0, 6);

    if (View^.Silent < 0.08) and (Beat >= Line^.Notes[0].StartBeat - 1) and
       ((View^.Count = 0) or (Beat - View^.Trail[View^.Count-1].Beat > LineLength / 400)) and (View^.Count < MAX_TRAIL) and
       (BeatX(Beat) <= Right + StageW(6)) then // the dot waits there for the next line
    begin
      View^.Trail[View^.Count].Beat := Beat;
      View^.Trail[View^.Count].Tone := View^.Voice.Value;
      View^.Trail[View^.Count].Hit := OnNote;
      View^.Trail[View^.Count].Start := (View^.Count = 0) or
          (Beat - View^.Trail[View^.Count-1].Beat > CurrentSong.BPM * 0.15 / 60 + LineLength / 200) or
          (Beat < View^.Trail[View^.Count-1].Beat);
      Inc(View^.Count);
    end;

    // a note is over: celebrate if it was hit completely
    while (View^.Done <= Line^.HighNote) and
          (Beat > Line^.Notes[View^.Done].StartBeat + Line^.Notes[View^.Done].Duration + 0.6) do
    begin
      if ScreenSing.Settings.InputVisible and (Line^.Notes[View^.Done].NoteType <> ntFreestyle) and (HitShare(View^.Done) > 0.95) then
      begin
        View^.Bump := 1;
        for I := 1 to 5 + 7 * Ord(IsGolden(View^.Done)) do
          if IsGolden(View^.Done) then
            AddSpark(View^, BeatX(Line^.Notes[View^.Done].StartBeat + Line^.Notes[View^.Done].Duration),
              ToneY(Line^.Notes[View^.Done].Tone), 95, 5, STAGE_AMBER)
          else
            AddSpark(View^, BeatX(Line^.Notes[View^.Done].StartBeat + Line^.Notes[View^.Done].Duration),
              ToneY(Line^.Notes[View^.Done].Tone), 60, 3.4, Bright);
      end;
      Inc(View^.Done);
    end;
    if OnNote and IsGolden(N) and (Random < StageDelta * 24) then
      AddSpark(View^, BeatX(Beat), ToneY(View^.Voice.Value), 70, 4, STAGE_AMBER);
  end;

  DrawNotes;

  if ScreenSing.Settings.InputVisible then
  begin
    DrawTrail;

    X := EnsureRange(BeatX(Beat), Left - StageW(12), Right + StageW(6));
    Y := EnsureRange(ToneY(View^.Voice.Value), Top_, Low);
    // where the music is
    StageRect(X - PixelW, Top_ - 5, 2 * PixelW, Low - Top_ + 10, 0, STAGE_WHITE, 0.16 * View^.Appear);

    Tone := ORB_RADIUS * Min(1, 0.55 + H / 18) * (0.72 + 0.28 * View^.Presence) * (1 + 0.25 * View^.Heat + 0.35 * View^.Bump);
    StageGlow(X, Y, Tone * (3.2 + 2.2 * View^.Heat), StageMix(Col, Bright, View^.Heat), (0.25 + 0.60 * View^.Heat) * View^.Presence * View^.Appear);
    StageDisc(X, Y, Tone + 2, STAGE_INK, 0.55 * View^.Appear * (0.4 + 0.6 * View^.Presence));
    StageDisc(X, Y, Tone, StageMix(STAGE_MUTED, Col, View^.Presence), View^.Appear * (0.45 + 0.55 * View^.Presence));
    StageDisc(X, Y, Tone * 0.62, STAGE_WHITE, View^.Appear * View^.Presence * (0.55 + 0.45 * View^.Heat));
    if View^.Bump > 0.02 then
      StageArc(X, Y, Tone + 14 * (1 - View^.Bump), 2, 0, 2 * Pi, Bright, View^.Bump);
  end;

  for I := 0 to MAX_SPARKS - 1 do
    with View^.Sparks[I] do
      if Life > 0 then
      begin
        Life := Life - StageDelta * 1.7;
        X := X + StageW(VX) * StageDelta;
        Y := Y + VY * StageDelta;
        VY := VY + 60 * StageDelta;
        StageStar(X, Y, Size * (0.4 + 0.6 * Life), Col, Clamp01(Life * 1.4), Life * 3);
      end;
end;

end.
