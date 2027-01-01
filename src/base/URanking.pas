// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * Calculates places from the saved scores: the best singers of a song, the
 * leaderboard with its three views and what a singer achieved with a new score.
 * Knows nothing about the database or the screen.
 *}
unit URanking;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

type
  TScoreRow = record
    Name:       UTF8String;
    Person:     integer; // set by RankPeople
    Song:       integer;
    Level:      integer; // 0: easy, 1: medium, 2: hard
    TrackCount: integer;
    TrackMask:  integer;
    Score:      integer;
    Date:       int64;   // seconds, 0: unknown
    Notes, Golden, Lines: integer; // percent of all notes, golden notes and lines that were hit, -1: unknown
  end;
  TScoreRows = array of TScoreRow;
  TRankNames = array of UTF8String;

  TRankView = (rvTonight, rvSelf, rvAll);

  TRankEntry = record
    Name:   UTF8String;
    Person: integer;
    Place:  integer; // 0: not enough songs yet. The same value is the same place
    Value:  integer; // what counts in this view
    Songs:  integer; // different songs: of this evening or of all time
    Need:   integer; // songs that are needed for a place
    Best:   integer; // highest score
    Usual:  integer; // only rvSelf: average before this evening
    Before: integer; // only rvTonight: place before the last song, 0: none
  end;
  TRankEntries = array of TRankEntry;

  TAchievement = record
    NotBefore: boolean; // first time on this song
    Before:    integer; // best score until now
    Place:     integer;
    OldPlace:  integer; // 0: none
    Singers:   integer; // on this song, with this one
    Highest:   boolean; // higher than on any song before
  end;

  TSingerSong = record
    Song:    integer;
    Score:   integer;
    Place:   integer;
    Singers: integer; // everybody who has a score on this song
  end;

  TSingerEvening = record
    Date:  int64;
    Score: integer; // average of this evening
    Songs: integer;
  end;

  TSingerStats = record
    Times:       integer; // scores
    Since:       int64;
    Place:       integer; // in the view of all time
    Average:     integer; // best five songs
    Songs:       array of TSingerSong;    // the best first
    Evenings:    array of TSingerEvening; // the oldest first
    TopPlaces:   integer; // songs with a place in the top five
    Shared:      integer; // songs that others have been singing too
    FirstPlaces: integer; // of these
    Notes, Golden, Lines: integer; // percent, -1: unknown
  end;

const
  TOP_PLACES    = 5;
  TONIGHT_SONGS = 3;
  ALL_SONGS     = 5;
  USUAL_SONGS   = 5;     // that many songs are needed to know what is usual
  USUAL_SCORES  = 20;    // the latest ones count, everybody gets better
  EVENING_BREAK = 6 * 60 * 60; // longer without a song: the next evening

// gives everybody a number, upper and lower case is the same person.
// The rows are sorted by date, the latest way to write the name is kept
function  RankPeople(var Rows: TScoreRows): TRankNames;
// first second of the last evening. IsNow: it still goes on
function  RankEvening(const Rows: TScoreRows; Now_: int64; out IsNow: boolean): int64;
// rows sorted by date and prepared by RankPeople
function  RankBoard(const Rows: TScoreRows; const Names: TRankNames; View: TRankView; Level: integer; Evening: int64): TRankEntries;
// best score of each person, the rows of one song
function  RankSong(const Rows: TScoreRows; const Names: TRankNames; Level, TrackCount: integer): TRankEntries;
// Rows: everything before this song, prepared. Round: all scores of this song, Index: the one that is asked
function  RankAchievement(const Rows, Round: TScoreRows; Index: integer): TAchievement;

// everything about one person, the rows of all songs
function  RankSinger(const Rows: TScoreRows; const Names: TRankNames; Person, Level: integer): TSingerStats;

implementation

uses
  Math,
  UUnicodeUtils;

function RankPeople(var Rows: TScoreRows): TRankNames;
var
  // every way to write a name that occurs
  Written: array of record
    Name:   UTF8String;
    Person: integer;
  end;
  I, J, Found: integer;
begin
  Result := nil;
  SetLength(Written, 0);
  for I := 0 to High(Rows) do
  begin
    Found := -1;
    for J := 0 to High(Written) do
      if Written[J].Name = Rows[I].Name then
      begin
        Found := Written[J].Person;
        Break;
      end;
    if Found < 0 then
    begin
      for J := 0 to High(Result) do
        if UTF8CompareText(Result[J], Rows[I].Name) = 0 then
        begin
          Found := J;
          Break;
        end;
      if Found < 0 then
      begin
        Found := Length(Result);
        SetLength(Result, Found + 1);
      end;
      SetLength(Written, Length(Written) + 1);
      Written[High(Written)].Name := Rows[I].Name;
      Written[High(Written)].Person := Found;
    end;
    Rows[I].Person := Found;
    Result[Found] := Rows[I].Name;
  end;
end;

function RankEvening(const Rows: TScoreRows; Now_: int64; out IsNow: boolean): int64;
var
  I: integer;
begin
  IsNow := false;
  I := High(Rows);
  if (I < 0) or (Rows[I].Date <= 0) then
    Exit(High(int64));
  IsNow := Now_ - Rows[I].Date < EVENING_BREAK;
  while (I > 0) and (Rows[I - 1].Date > 0) and (Rows[I].Date - Rows[I - 1].Date < EVENING_BREAK) do
    Dec(I);
  Result := Rows[I].Date;
end;

type
  TSongBest = record
    Song, Score: integer;
  end;
  TSongBests = array of TSongBest; // highest first

// best score on each song of a person
function SongBests(const Rows: TScoreRows; Person, Level: integer; FromDate, ToDate: int64): TSongBests;
var
  I, J, Count: integer;
  Swap: TSongBest;
begin
  Result := nil;
  Count := 0;
  for I := 0 to High(Rows) do
  begin
    if (Rows[I].Person <> Person) or (Rows[I].Level <> Level) or (Rows[I].Date < FromDate) or (Rows[I].Date >= ToDate) then
      Continue;
    J := 0;
    while (J < Count) and (Result[J].Song <> Rows[I].Song) do
      Inc(J);
    if J = Count then
    begin
      Inc(Count);
      SetLength(Result, Count);
      Result[J].Song := Rows[I].Song;
      Result[J].Score := Rows[I].Score;
    end
    else if Rows[I].Score > Result[J].Score then
      Result[J].Score := Rows[I].Score;
    while (J > 0) and (Result[J].Score > Result[J - 1].Score) do
    begin
      Swap := Result[J];
      Result[J] := Result[J - 1];
      Result[J - 1] := Swap;
      Dec(J);
    end;
  end;
end;

function BestSum(const Bests: TSongBests; Count: integer): integer;
var
  I: integer;
begin
  Result := 0;
  for I := 0 to Min(Count, Length(Bests)) - 1 do
    Result := Result + Bests[I].Score;
end;

// does A belong before B?
function IsBefore(const A, B: TRankEntry): boolean;
begin
  if (A.Songs >= A.Need) <> (B.Songs >= B.Need) then
    Exit(A.Songs >= A.Need);
  if A.Songs < A.Need then
  begin
    if A.Songs <> B.Songs then
      Exit(A.Songs > B.Songs);
    Exit(A.Best > B.Best);
  end;
  Result := A.Value > B.Value;
end;

procedure SortAndPlace(var Entries: TRankEntries);
var
  I, J: integer;
  Swap: TRankEntry;
begin
  for I := 1 to High(Entries) do
  begin
    J := I;
    while (J > 0) and IsBefore(Entries[J], Entries[J - 1]) do
    begin
      Swap := Entries[J];
      Entries[J] := Entries[J - 1];
      Entries[J - 1] := Swap;
      Dec(J);
    end;
  end;
  for I := 0 to High(Entries) do
    if Entries[I].Songs < Entries[I].Need then
      Entries[I].Place := 0
    else if (I > 0) and (Entries[I].Value = Entries[I - 1].Value) then
      Entries[I].Place := Entries[I - 1].Place
    else
      Entries[I].Place := I + 1;
end;

// ToDate: only the scores before count
function BoardUntil(const Rows: TScoreRows; const Names: TRankNames; View: TRankView; Level: integer; Evening, ToDate: int64): TRankEntries;
var
  Person, I, Count, Different: integer;
  Sum: int64;
  Bests, Earlier: TSongBests;
  Entry: TRankEntry;
begin
  Result := nil;
  for Person := 0 to High(Names) do
  begin
    if View = rvAll then
      Bests := SongBests(Rows, Person, Level, Low(int64), ToDate)
    else
      Bests := SongBests(Rows, Person, Level, Evening, ToDate);
    if Bests = nil then
      Continue;
    Entry := Default(TRankEntry);
    Entry.Name := Names[Person];
    Entry.Person := Person;
    Entry.Songs := Length(Bests);
    Entry.Best := Bests[0].Score;
    case View of
      rvTonight:
        begin
          Entry.Need := 1;
          Entry.Value := BestSum(Bests, TONIGHT_SONGS);
        end;
      rvAll:
        begin
          Entry.Need := ALL_SONGS;
          Entry.Value := Round(BestSum(Bests, ALL_SONGS) / Min(ALL_SONGS, Length(Bests)));
        end;
      rvSelf:
        begin
          // new guests have nothing to compare with
          Earlier := SongBests(Rows, Person, Level, Low(int64), Evening);
          Different := Length(Earlier);
          if Different < USUAL_SONGS then
            Continue;
          Sum := 0;
          Count := 0;
          for I := High(Rows) downto 0 do
            if (Rows[I].Person = Person) and (Rows[I].Level = Level) and (Rows[I].Date < Evening) and (Count < USUAL_SCORES) then
            begin
              Sum := Sum + Rows[I].Score;
              Inc(Count);
            end;
          Entry.Usual := Round(Sum / Count);
          Entry.Need := TONIGHT_SONGS;
          Entry.Value := Round(BestSum(Bests, TONIGHT_SONGS) / Min(TONIGHT_SONGS, Length(Bests))) - Entry.Usual;
        end;
    end;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := Entry;
  end;
  SortAndPlace(Result);
end;

function RankBoard(const Rows: TScoreRows; const Names: TRankNames; View: TRankView; Level: integer; Evening: int64): TRankEntries;
const
  // the scores of all singers of a song are saved within this time
  SAVE_TIME = 10;
var
  Last: integer;
  Old: TRankEntries;
  I, J: integer;
  Since: int64;
begin
  Result := BoardUntil(Rows, Names, View, Level, Evening, High(int64));
  if (View <> rvTonight) or (Result = nil) then
    Exit;
  Last := High(Rows);
  Since := Rows[Last].Date;
  while (Last > 0) and (Rows[Last - 1].Song = Rows[High(Rows)].Song) and (Rows[High(Rows)].Date - Rows[Last - 1].Date < SAVE_TIME) do
  begin
    Dec(Last);
    Since := Rows[Last].Date;
  end;
  Old := BoardUntil(Rows, Names, View, Level, Evening, Since);
  for I := 0 to High(Result) do
    for J := 0 to High(Old) do
      if Old[J].Person = Result[I].Person then
        Result[I].Before := Old[J].Place;
end;

function RankSong(const Rows: TScoreRows; const Names: TRankNames; Level, TrackCount: integer): TRankEntries;
var
  I, J: integer;
begin
  Result := nil;
  for I := 0 to High(Rows) do
  begin
    if (Rows[I].Level <> Level) or (Rows[I].TrackCount <> TrackCount) then
      Continue;
    J := 0;
    while (J < Length(Result)) and (Result[J].Person <> Rows[I].Person) do
      Inc(J);
    if J = Length(Result) then
    begin
      SetLength(Result, J + 1);
      Result[J] := Default(TRankEntry);
      Result[J].Person := Rows[I].Person;
      Result[J].Name := Names[Rows[I].Person];
      Result[J].Need := 1;
    end;
    Result[J].Songs := Result[J].Songs + 1;
    Result[J].Value := Max(Result[J].Value, Rows[I].Score);
    Result[J].Best := Result[J].Value;
  end;
  SortAndPlace(Result);
end;

function RankSinger(const Rows: TScoreRows; const Names: TRankNames; Person, Level: integer): TSingerStats;
var
  I, J, K, N, Count: integer;
  Entry, Swap: TSingerSong;
  OfSong: TScoreRows;
  Places: TRankEntries;
  Board: TRankEntries;
  Sums, Counts: array[0..2] of int64;
  Evening: TSingerEvening;
  Sum, Start: int64;
  Known: boolean;

  procedure AddHit(Kind, Value: integer);
  begin
    if Value < 0 then
      Exit;
    Sums[Kind] := Sums[Kind] + Value;
    Inc(Counts[Kind]);
  end;

  function Hit(Kind: integer): integer;
  begin
    Result := -1;
    if Counts[Kind] > 0 then
      Result := Round(Sums[Kind] / Counts[Kind]);
  end;

  procedure CloseEvening;
  begin
    if Evening.Songs > 0 then
    begin
      Evening.Date := Start;
      Evening.Score := Round(Sum / Evening.Songs);
      SetLength(Result.Evenings, Length(Result.Evenings) + 1);
      Result.Evenings[High(Result.Evenings)] := Evening;
    end;
    Evening := Default(TSingerEvening);
    Sum := 0;
  end;

begin
  Result := Default(TSingerStats);
  Board := RankBoard(Rows, Names, rvAll, Level, 0);
  for I := 0 to High(Board) do
    if Board[I].Person = Person then
    begin
      Result.Place := Board[I].Place;
      Result.Average := Board[I].Value;
    end;

  for I := 0 to 2 do
  begin
    Sums[I] := 0;
    Counts[I] := 0;
  end;
  Evening := Default(TSingerEvening);
  Sum := 0;
  Start := 0;
  Count := 0;
  SetLength(OfSong, Length(Rows));
  for I := 0 to High(Rows) do
  begin
    // everybody counts for the limits of an evening
    if (Rows[I].Date > 0) and ((I = 0) or (Rows[I].Date - Rows[I - 1].Date >= EVENING_BREAK) or (Rows[I - 1].Date <= 0)) then
    begin
      CloseEvening;
      Start := Rows[I].Date;
    end;
    if (Rows[I].Person <> Person) or (Rows[I].Level <> Level) then
      Continue;
    Inc(Result.Times);
    if Rows[I].Date > 0 then
    begin
      if Result.Since = 0 then
        Result.Since := Rows[I].Date;
      Inc(Evening.Songs);
      Sum := Sum + Rows[I].Score;
    end;
    AddHit(0, Rows[I].Notes);
    AddHit(1, Rows[I].Golden);
    AddHit(2, Rows[I].Lines);

    // the first time on this song: look up everybody who has been singing it
    Known := false;
    for J := 0 to I - 1 do
      if (Rows[J].Person = Person) and (Rows[J].Level = Level) and (Rows[J].Song = Rows[I].Song) and (Rows[J].TrackCount = Rows[I].TrackCount) then
      begin
        Known := true;
        Break;
      end;
    if Known then
      Continue;
    N := 0;
    for J := 0 to High(Rows) do
      if Rows[J].Song = Rows[I].Song then
      begin
        OfSong[N] := Rows[J];
        Inc(N);
      end;
    Places := RankSong(Copy(OfSong, 0, N), Names, Level, Rows[I].TrackCount);
    Entry := Default(TSingerSong);
    Entry.Song := Rows[I].Song;
    Entry.Singers := Length(Places);
    for J := 0 to High(Places) do
      if Places[J].Person = Person then
      begin
        Entry.Place := Places[J].Place;
        Entry.Score := Places[J].Value;
      end;
    if Entry.Place <= TOP_PLACES then
      Inc(Result.TopPlaces);
    if Entry.Singers > 1 then
    begin
      Inc(Result.Shared);
      if Entry.Place = 1 then
        Inc(Result.FirstPlaces);
    end;
    SetLength(Result.Songs, Count + 1);
    Result.Songs[Count] := Entry;
    K := Count;
    while (K > 0) and (Result.Songs[K].Score > Result.Songs[K - 1].Score) do
    begin
      Swap := Result.Songs[K];
      Result.Songs[K] := Result.Songs[K - 1];
      Result.Songs[K - 1] := Swap;
      Dec(K);
    end;
    Inc(Count);
  end;
  CloseEvening;
  Result.Notes := Hit(0);
  Result.Golden := Hit(1);
  Result.Lines := Hit(2);
end;

function RankAchievement(const Rows, Round: TScoreRows; Index: integer): TAchievement;
var
  All, Old: TScoreRows;
  Names: TRankNames;
  Places: TRankEntries;
  Me: TScoreRow;
  I, N, Earlier, Highest: integer;
begin
  Result := Default(TAchievement);
  SetLength(All, Length(Rows) + Length(Round));
  for I := 0 to High(Rows) do
    All[I] := Rows[I];
  for I := 0 to High(Round) do
    All[Length(Rows) + I] := Round[I];
  Names := RankPeople(All);
  Me := All[Length(Rows) + Index];

  Highest := 0;
  Earlier := 0;
  for I := 0 to High(Rows) do
    if (All[I].Person = Me.Person) and (All[I].Level = Me.Level) then
    begin
      Inc(Earlier);
      Highest := Max(Highest, All[I].Score);
      if (All[I].Song = Me.Song) and (All[I].TrackCount = Me.TrackCount) and (All[I].TrackMask = Me.TrackMask) then
        Result.Before := Max(Result.Before, All[I].Score);
    end;
  Result.NotBefore := Result.Before = 0;
  Result.Highest := (Earlier >= USUAL_SONGS) and (Me.Score > Highest);

  // places on this song
  N := 0;
  SetLength(Old, Length(All));
  for I := 0 to High(Rows) do
    if All[I].Song = Me.Song then
    begin
      Old[N] := All[I];
      Inc(N);
    end;
  SetLength(Old, N);
  Places := RankSong(Old, Names, Me.Level, Me.TrackCount);
  for I := 0 to High(Places) do
    if Places[I].Person = Me.Person then
      Result.OldPlace := Places[I].Place;
  SetLength(Old, N + Length(Round));
  for I := 0 to High(Round) do
    Old[N + I] := All[Length(Rows) + I];
  Places := RankSong(Old, Names, Me.Level, Me.TrackCount);
  Result.Singers := Length(Places);
  for I := 0 to High(Places) do
    if Places[I].Person = Me.Person then
      Result.Place := Places[I].Place;
end;

end.
