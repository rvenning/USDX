// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * What can be told about a song from its file, to sort and filter by it:
 * families of genres, decades and how difficult it is to sing.
 *}
unit USongTraits;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

type
  TGenreFamily = (gfAlternative, gfChildren, gfChristmas, gfClassical, gfCountry, gfDance, gfFolk,
      gfHipHop, gfJazz, gfLatin, gfMetal, gfPop, gfReggae, gfRnB, gfRock, gfSoundtrack, gfOther, gfNone);
  TGenreFamilies = set of TGenreFamily;

const
  GENRE_KEYS: array[TGenreFamily] of string = ('ALTERNATIVE', 'CHILDREN', 'CHRISTMAS', 'CLASSICAL', 'COUNTRY',
      'DANCE', 'FOLK', 'HIPHOP', 'JAZZ', 'LATIN', 'METAL', 'POP', 'REGGAE', 'RNB', 'ROCK', 'SOUNDTRACK', 'OTHER', 'NONE');
  MAX_STARS = 5;

type
  {**
   * Rates how difficult the notes of a song are. The result does not depend on other
   * songs, so it never changes when songs are added.
   *}
  TDifficultyMeter = record
    private
      Starts, Durations, Tones: array[0..1] of array of integer;
      Counts: array[0..1] of integer;
      Unpitched: integer;
      fLastBeat: integer;
      function TrackValue(Track: integer; BeatLength: double): single;
    public
      procedure Reset;
      procedure AddNote(Track, Start, Duration, Tone: integer);
      procedure AddRap;
      // 0: cannot be rated. The BPM are those of TSong, four times the value of the file
      function  Value(BPM: double): single;
      property  LastBeat: integer read fLastBeat;
  end;

// the first family is the one a song is sorted by
procedure FindGenreFamilies(const Genre: UTF8String; out Families: TGenreFamilies; out Main: TGenreFamily);
function  DifficultyStars(Value: single): integer; // 1..MAX_STARS, 0: not rated

// decades fit into a set: 0: unknown, 1: 1810 or before .. 31: 2110
function  DecadeIndex(Year: integer): integer;
function  DecadeStart(Index: integer): integer;

// without the guests
function  MainArtist(const Artist: UTF8String): UTF8String;

implementation

uses
  Math,
  SysUtils,
  UUnicodeUtils;

{ genres }

function Has(const S: UTF8String; const Words: array of UTF8String): boolean;
var
  I: integer;
begin
  for I := 0 to High(Words) do
    if Pos(Words[I], S) > 0 then
      Exit(true);
  Result := false;
end;

// the order matters: pop rock is rock, country pop is country
function FamilyOf(const S: UTF8String): TGenreFamily;
begin
  if Has(S, ['metal']) then
    Result := gfMetal
  else if Has(S, ['rock', 'punk', 'grunge']) or (S = 'emo') then
    Result := gfRock
  else if Has(S, ['soundtrack', 'musical', 'film', 'movie', 'disney', 'show tune', 'anime']) then
    Result := gfSoundtrack
  else if Has(S, ['christmas', 'xmas', 'holiday', 'weihnacht']) then
    Result := gfChristmas
  else if Has(S, ['children', 'kids', 'nursery', 'kinder']) then
    Result := gfChildren
  else if Has(S, ['country', 'americana', 'bluegrass']) then
    Result := gfCountry
  else if Has(S, ['hip hop', 'hip-hop', 'hiphop', 'rap']) then
    Result := gfHipHop
  else if Has(S, ['reggaeton', 'latin', 'salsa', 'samba', 'bossa']) then
    Result := gfLatin
  else if Has(S, ['reggae', 'dancehall']) or (S = 'ska') then
    Result := gfReggae
  else if Has(S, ['r&b', 'rnb', 'r''n''b', 'rhythm and blues', 'soul', 'funk', 'urban', 'motown', 'gospel']) then
    Result := gfRnB
  else if Has(S, ['jazz', 'blues', 'swing']) then
    Result := gfJazz
  else if Has(S, ['folk', 'singer', 'acoustic', 'celtic']) then
    Result := gfFolk
  else if Has(S, ['classical', 'klassik', 'opera']) then
    Result := gfClassical
  else if Has(S, ['alternative', 'indie']) then
    Result := gfAlternative
  else if Has(S, ['pop', 'ballad', 'schlager', 'chanson', 'new wave', 'adult contemporary']) then
    Result := gfPop
  else if Has(S, ['dance', 'electro', 'house', 'techno', 'trance', 'disco', 'edm', 'club']) then
    Result := gfDance
  else
    Result := gfOther;
end;

procedure FindGenreFamilies(const Genre: UTF8String; out Families: TGenreFamilies; out Main: TGenreFamily);
var
  I, From: integer;
  Rest, Part: UTF8String;
  Family: TGenreFamily;
begin
  Families := [];
  Main := gfNone;
  Rest := LowerCase(Genre) + ',';
  if Trim(Rest) <> 'unknown,' then
  begin
    From := 1;
    for I := 1 to Length(Rest) do
      if Rest[I] in [',', ';', '/', '|'] then
      begin
        Part := Trim(Copy(Rest, From, I - From));
        From := I + 1;
        if Part = '' then
          Continue;
        Family := FamilyOf(Part);
        if Main = gfNone then
          Main := Family;
        Include(Families, Family);
      end;
  end;
  if Families = [] then
    Families := [gfNone];
end;

{ decades and artists }

function DecadeIndex(Year: integer): integer;
begin
  if Year <= 0 then
    Result := 0
  else
    Result := EnsureRange((Year - 1800) div 10, 1, 31);
end;

function DecadeStart(Index: integer): integer;
begin
  Result := 1800 + 10 * Index;
end;

function MainArtist(const Artist: UTF8String): UTF8String;
const
  GUESTS: array[0..3] of UTF8String = (' feat.', ' feat ', ' ft.', ' featuring ');
var
  I, P: integer;
  S: UTF8String;
begin
  Result := Trim(Artist);
  S := LowerCase(Result); // only changes ASCII, so the positions stay
  for I := 0 to High(GUESTS) do
  begin
    P := Pos(GUESTS[I], S);
    if P > 1 then
      Exit(TrimRight(Copy(Result, 1, P - 1)));
  end;
end;

{ difficulty }

procedure TDifficultyMeter.Reset;
begin
  Counts[0] := 0;
  Counts[1] := 0;
  Unpitched := 0;
  fLastBeat := 0;
end;

procedure TDifficultyMeter.AddNote(Track, Start, Duration, Tone: integer);
var
  N: integer;
begin
  if (Track < 0) or (Track > 1) or (Duration <= 0) then
    Exit;
  fLastBeat := Max(fLastBeat, Start + Duration);
  N := Counts[Track];
  if N >= Length(Starts[Track]) then
  begin
    SetLength(Starts[Track], N * 2 + 256);
    SetLength(Durations[Track], N * 2 + 256);
    SetLength(Tones[Track], N * 2 + 256);
  end;
  // the notes of a file are nearly always in order
  while (N > 0) and (Starts[Track][N - 1] > Start) do
  begin
    Starts[Track][N] := Starts[Track][N - 1];
    Durations[Track][N] := Durations[Track][N - 1];
    Tones[Track][N] := Tones[Track][N - 1];
    Dec(N);
  end;
  Starts[Track][N] := Start;
  Durations[Track][N] := Duration;
  Tones[Track][N] := EnsureRange(Tone, -100, 100);
  Inc(Counts[Track]);
end;

procedure TDifficultyMeter.AddRap;
begin
  Inc(Unpitched);
end;

// value below which the given part of all entries is
function Quantile(const Histogram: array of integer; Total: integer; Part: double): integer;
var
  Rest: integer;
begin
  Rest := Min(Total - 1, Trunc(Total * Part));
  for Result := 0 to High(Histogram) do
  begin
    Dec(Rest, Histogram[Result]);
    if Rest < 0 then
      Exit;
  end;
  Result := High(Histogram);
end;

function TDifficultyMeter.TrackValue(Track: integer; BeatLength: double): single;
const
  WINDOW = 5;       // seconds
  LONG_NOTE = 1.5;  // seconds
  PAUSE = 2;        // seconds, after that the next note is no jump
var
  ToneCount, Busy: array[0..200] of integer;
  I, J, N, Jumps, LongNotes: integer;
  JumpSum, Sung: double;
  Range, Density, Jump, Long: double;

  // 0: easy .. 1: hard, a little more is possible
  function Scale(V, Easy, Hard: double): double;
  begin
    Result := EnsureRange((V - Easy) / (Hard - Easy), 0, 1.2);
  end;

begin
  N := Counts[Track];
  if N < 10 then
    Exit(0);
  FillChar(ToneCount, SizeOf(ToneCount), 0);
  FillChar(Busy, SizeOf(Busy), 0);
  Jumps := 0;
  JumpSum := 0;
  LongNotes := 0;
  Sung := 0;
  J := 0;
  for I := 0 to N - 1 do
  begin
    Inc(ToneCount[Tones[Track][I] + 100]);
    Sung := Sung + Durations[Track][I] * BeatLength;
    if Durations[Track][I] * BeatLength > LONG_NOTE then
      Inc(LongNotes);
    while (J < N) and ((Starts[Track][J] - Starts[Track][I]) * BeatLength < WINDOW) do
      Inc(J);
    Inc(Busy[Min(200, J - I)]);
    if (I > 0) and ((Starts[Track][I] - Starts[Track][I - 1]) * BeatLength < PAUSE) then
    begin
      Inc(Jumps);
      JumpSum := JumpSum + Min(12, Abs(Tones[Track][I] - Tones[Track][I - 1]));
    end;
  end;

  // single notes far away from all others do not count
  Range := Quantile(ToneCount, N, 0.97) - Quantile(ToneCount, N, 0.03);
  // notes per second where much is sung. The tempo of the music is part of it: the BPM of
  // a song file only tell how fine the notes are placed
  Density := Quantile(Busy, N, 0.8) / WINDOW;
  Jump := JumpSum / Max(1, Jumps);
  Long := LongNotes / (Sung / 60);

  // never 0, that is for songs that cannot be rated
  Result := Max(0.01, 0.35 * Scale(Range, 7, 20) + 0.30 * Scale(Density, 1.6, 4.6) +
      0.25 * Scale(Jump, 1, 3.2) + 0.10 * Scale(Long, 0, 8));
end;

function TDifficultyMeter.Value(BPM: double): single;
begin
  Result := 0;
  // the pitch of rap is not scored
  if (BPM <= 0) or (Unpitched > 1.5 * (Counts[0] + Counts[1])) then
    Exit;
  // the harder part of a duet counts
  Result := Max(TrackValue(0, 60 / BPM), TrackValue(1, 60 / BPM));
end;

function DifficultyStars(Value: single): integer;
const
  LIMITS: array[1..MAX_STARS - 1] of single = (0.28, 0.40, 0.52, 0.64);
var
  I: integer;
begin
  if Value <= 0 then
    Exit(0);
  Result := 1;
  for I := 1 to High(LIMITS) do
    if Value >= LIMITS[I] then
      Result := I + 1;
end;

end.
