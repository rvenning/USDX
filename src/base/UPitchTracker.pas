// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * Continuous pitch of the singers for the display.
 *
 * Scoring works with whole halftones, once per beat (see TCaptureBuffer.AnalyzeBuffer
 * and UNote.NewNote). That is much too coarse for something that should move with the
 * voice, so this unit looks at the newest part of the same capture buffer in every frame
 * and returns a fractional halftone. It only reads: scores do not depend on it.
 *
 * Algorithm: YIN (de Cheveigne and Kawahara, 2002) on the signal decimated to ~11 kHz.
 *}
unit UPitchTracker;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

type
  TVoicePitch = record
    Voiced: boolean;
    Tone:   single; // halftones above C2, fractional. 0 = C2 like TCaptureBuffer.ToneAbs
    Volume: single; // 0..1
  end;

// PlayerIndex: index of the microphone in AudioInputProcessor.Sound
function TrackPitch(PlayerIndex: integer): TVoicePitch;

// Samples: newest sample last. Returns the frequency in Hz or 0 if there is no clear pitch
function DetectFrequency(const Samples: array of single; SampleRate: double): double;

implementation

uses
  Math,
  UIni,
  URecord;

const
  WINDOW     = 2816; // samples of the capture buffer, 64 ms at 44.1 kHz
  DECIMATION = 4;
  MIN_FREQ   = 62;
  MAX_FREQ   = 1100;
  // depth of the dip in the normalized difference function
  CLEAR_DIP  = 0.15;
  WORST_DIP  = 0.35;
  C2_FREQ    = 65.4064;

type
  THistory = record
    Tones: array[0..2] of single;
    Count: integer;
  end;

var
  History: array[0..UIni.IMaxPlayerCount-1] of THistory;

function DetectFrequency(const Samples: array of single; SampleRate: double): double;
var
  MaxLag, MinLag, N, Lag, I, Best: integer;
  Diff: array[0..511] of single;
  Sum, Total, Delta, A, B, C, Shift: single;
begin
  Result := 0;
  MaxLag := Min(High(Diff) - 1, Ceil(SampleRate / MIN_FREQ));
  MinLag := Max(2, Floor(SampleRate / MAX_FREQ));
  N := Length(Samples) - MaxLag - 1;
  if N < MaxLag then
    Exit;

  // cumulative mean normalized difference
  Total := 0;
  Diff[0] := 1;
  for Lag := 1 to MaxLag + 1 do
  begin
    Sum := 0;
    // the newest samples are at the end
    for I := High(Samples) - N + 1 to High(Samples) do
    begin
      Delta := Samples[I] - Samples[I - Lag];
      Sum := Sum + Delta * Delta;
    end;
    Total := Total + Sum;
    if Total > 0 then
      Diff[Lag] := Sum * Lag / Total
    else
      Diff[Lag] := 1;
  end;

  // the first clear dip is the period, later ones are multiples of it
  Best := -1;
  Lag := MinLag;
  while Lag <= MaxLag do
  begin
    if Diff[Lag] < CLEAR_DIP then
    begin
      while (Lag < MaxLag) and (Diff[Lag+1] < Diff[Lag]) do
        Inc(Lag);
      Best := Lag;
      Break;
    end;
    Inc(Lag);
  end;
  if Best < 0 then
  begin
    Best := MinLag;
    for Lag := MinLag + 1 to MaxLag do
      if Diff[Lag] < Diff[Best] then
        Best := Lag;
    if (Diff[Best] > WORST_DIP) or (Best = MinLag) or (Best = MaxLag) then
      Exit;
  end;

  // the minimum of the parabola through the three points is between two samples
  A := Diff[Best-1];
  B := Diff[Best];
  C := Diff[Best+1];
  Shift := 0;
  if A - 2 * B + C > 1e-9 then
    Shift := EnsureRange(0.5 * (A - C) / (A - 2 * B + C), -0.5, 0.5);
  Result := SampleRate / (Best + Shift);
end;

function TrackPitch(PlayerIndex: integer): TVoicePitch;
var
  Sound: TCaptureBuffer;
  Samples: array[0..WINDOW div DECIMATION - 1] of single;
  I, J, Offset, Peak, Sum: integer;
  Rate, Freq: double;
begin
  Result.Voiced := false;
  Result.Tone := 0;
  Result.Volume := 0;
  if (AudioInputProcessor = nil) or (PlayerIndex < 0) or (PlayerIndex > High(AudioInputProcessor.Sound)) then
    Exit;
  Sound := AudioInputProcessor.Sound[PlayerIndex];
  Rate := Sound.AnalysisSampleRate;
  if Rate <= 0 then
    Exit;

  Peak := 0;
  Offset := Length(Sound.AnalysisBuffer) - WINDOW;
  Sound.LockAnalysisBuffer();
  try
    for I := 0 to High(Samples) do
    begin
      Sum := 0;
      for J := 0 to DECIMATION - 1 do
      begin
        Sum := Sum + Sound.AnalysisBuffer[Offset];
        Peak := Max(Peak, Abs(integer(Sound.AnalysisBuffer[Offset])));
        Inc(Offset);
      end;
      Samples[I] := Sum / (DECIMATION * 32768);
    end;
  finally
    Sound.UnlockAnalysisBuffer();
  end;
  Result.Volume := Peak / 32768;

  // same limit as for the score
  Freq := 0;
  if Result.Volume >= IThresholdVals[Ini.ThresholdIndex] then
    Freq := DetectFrequency(Samples, Rate / DECIMATION);
  with History[PlayerIndex] do
  begin
    if Freq <= 0 then
    begin
      Count := 0;
      Exit;
    end;
    // the median of three frames removes single wrong values
    Tones[2] := Tones[1];
    Tones[1] := Tones[0];
    Tones[0] := 12 * Log2(Freq / C2_FREQ);
    Count := Min(3, Count + 1);
    Result.Voiced := true;
    if Count = 3 then
      Result.Tone := Max(Min(Tones[0], Tones[1]), Min(Max(Tones[0], Tones[1]), Tones[2]))
    else
      Result.Tone := Tones[0];
  end;
end;

end.
