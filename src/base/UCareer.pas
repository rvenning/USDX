// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * "Headliner", the career for one singer: twelve gigs from the open mic to the own show.
 * These are only the rules, without any graphics or sound: what a crowd wants, how the
 * room reacts to the singing, who becomes a fan and what happens next.
 *
 * Two principles:
 *  - The crowd judges singers against their own usual level, so it is the same challenge
 *    for everybody.
 *  - Everything that moves the room has a reason that can be shown (TReason).
 *}
unit UCareer;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  USongTraits;

const
  GIG_COUNT   = 12;
  GIG_SHOW    = 4;  // the talent show
  GIG_DUEL    = 8;  // double bill with the rival
  GIG_BENEFIT = 10; // the pub or the festival
  GIG_FINAL   = 11;
  SET_SONGS   = 3;
  MIN_CAREER_SONGS = 12;
  ROOM_ENCORE = 62;  // the room that makes an encore a success
  ROOM_FLOP   = 47;
  ROOM_OFFER  = 50;  // from here on they shout for more
  ROOM_GOOD   = 62;  // a song that goes this well counts for the repertoire
  MAX_REASONS = 14;

type
  TCareerSong = record
    Key, Title, Artist: UTF8String;
    Year:     integer;
    Stars:    integer; // 1..5
    Pace:     single;  // see TSong
    Mood:     TSongMood;
    LongNote: single;
    Families: TGenreFamilies;
  end;
  TCareerSongs = array of TCareerSong;

  TWishKind = (wkNone, wkDecade, wkGenre, wkQuick, wkLongNotes, wkLove, wkHeartache, wkParty, wkBigNote, wkHard, wkNew,
      wkKnown);
  TWish = record
    Kind: TWishKind;
    Arg:  integer; // wkDecade: first year, wkGenre: Ord(TGenreFamily)
  end;

  TTwist = (twNone, twFriendly, twUnplugged, twPrompter, twRestless, twShow, twDuel, twFinal);

  TVenue = record
    Id:       string;   // part of the names of its texts
    Tier:     integer;  // 1..5, 0: not for bookings
    Capacity: integer;
    Base:     integer;  // room before the first song
    Twist:    TTwist;
    Wishes:   string;   // what they like, see AddWishes
    Look:     integer;  // for the stage: 0: pub, 1: garden, 2: hall, 3: studio, 4: open air, 5: arena
  end;

  TGig = record
    Venue:  integer;
    Wishes: array[0..3] of TWish; // the last one is a secret
  end;

  TPrep = (prNone, prAsk, prWarmUp, prPromote);

  TReasonKind = (rkVenue, rkWish, rkSecret, rkWrongCrowd, rkKnown, rkSignature, rkWorn, rkCarry, rkBand, rkAsked,
      rkPromote, rkLabel, rkSinging, rkDropOut, rkBigNote, rkPrompter, rkStreak, rkComeback, rkFriend, rkStrangers, rkFans);
  TReason = record
    Kind:  TReasonKind;
    Value: single;
    Arg:   integer; // rkWish: index of the wish
  end;
  TReasons = record
    Count: integer;
    Items: array[0..MAX_REASONS - 1] of TReason;
    procedure Clear;
    procedure Add(Kind: TReasonKind; Value: single; Arg: integer = 0);
    function  Sum: single;
  end;

  // what makes a song special while somebody sings
  TMomentKind = (mkDropOut, mkBigNote, mkPrompter);

  // the people in front of the stage during one song, 0..100
  TRoom = record
    Level, Start, Lowest: single;
    Skill, Trust: single;  // the usual level of the singer, 0: still unknown
    Stars:    integer;
    LineCount, Lines, Streak, BestStreak: integer;
    PerfSum:  single;
    Calm:     boolean;     // warmed up: the first lines cannot lose the room
    Restless: boolean;
    Safe:     boolean;     // a failed drop-out costs nothing
    CameBack: boolean;
    DropOuts, DropOutsHeld, BigNotes, BigNotesHeld: integer;
    Reasons:  TReasons;
    procedure Open(AStart, ASkill, ATrust: single; AStars, ALineCount: integer);
    // so many strong lines in a row count, more in songs with many short lines
    function  StreakStep: integer;
    function  Expected: single; // part of a line that is usual for this singer
    procedure Move(Kind: TReasonKind; Value: single);
    procedure Line(Perf: single);
    // returns if it was a success
    function  Moment(Kind: TMomentKind; Perf: single): boolean;
    function  Perf: single;     // of the whole song
    function  Final: single;
  end;

  TSungSong = record
    Key, Title, Artist: UTF8String;
    Perf, Room: single;
    Hold: single;
    Reasons: TReasons;
    Encore: boolean;
    Rival: single;    // what the others got, 0: nobody
  end;

  TRepertoireSong = record
    Key:     UTF8String;
    Times:   integer;
    Good:    integer;
    LastGig: integer;
    Room:    single; // best
    Perf:    single; // best
  end;

  TVoiceEntry = record
    Gig:  integer;
    Perf, Room, Hold: single;
    Low, High: integer; // halftones above C2
    Fans: integer;
    Venue: integer;
  end;

  TCareerPhase = (cpStory, cpBookings, cpSet, cpSinging, cpEncore, cpResult, cpReplay, cpDone);

  TCrew = (crSound, crGuitar, crMedia);
  TCrews = set of TCrew;

  TGigResult = record
    Room:       single;
    Audience:   integer;
    Fans:       integer; // that are added
    Wishes:     integer; // fulfilled
    Encore:     integer; // 0: none, 1: success, -1: failed, 2: bowed
    Won:        boolean; // show, duel
    OutAfter:   integer; // show: songs until the end, 0: won
  end;

  TCareer = class
    private
      Songs:  TCareerSongs;
      function  Dice(Stream, Count: integer): integer; // 0..Count - 1, always the same for the same gig and stream
      function  CountFor(const Wish: TWish): integer;
      procedure MakeWishes(var Gig: TGig; Stream: integer);
      function  MakeGig(Venue, Stream: integer): TGig;
      function  PickVenue(Tier, Not_: integer; Stream: integer): integer;
      procedure StartGig;
      procedure AfterStory;
      procedure MakeBookings;
      procedure PickEncoreSongs;
    public
      Name, Avatar: UTF8String;
      Level:    integer; // difficulty, index of IDifficulty
      Seed:     integer;
      Recording: boolean; // the singer wants it
      GigIndex: integer;
      Fans:     integer;
      Skill, Trust: single;
      Rival:    integer;  // < 0: enemies, > 0: friends
      Crew:     TCrews;
      LabelDeal, Indie, Loyal: boolean;
      ShowWon, DuelWon: boolean;
      Repertoire: array of TRepertoireSong;
      Voice:    array of TVoiceEntry;
      FirstKey: UTF8String; // the first song of the career
      FirstPerf, LastPerf: single;
      FirstStart: single; // seconds of the song where the recording starts, < 0: there is none
      Used:     array of integer; // venues

      Phase:    TCareerPhase;
      Story:    string;   // cpStory: name of the text
      Options:  integer;  // number of choices, 0: only goes on
      Bookings: array[0..1] of TGig;
      Gig:      TGig;
      Prep:     TPrep;
      Secret:   boolean;  // the secret wish is known
      SetList:  array[0..SET_SONGS - 1] of UTF8String;
      Sung:     array of TSungSong;
      EncoreSongs: array[0..1] of UTF8String;
      EncoreKey: UTF8String; // accepted
      Rehearsed: boolean; // in this gig
      Result_:  TGigResult;

      procedure SetSongs(const List: TCareerSongs);
      procedure Start(const AName, AAvatar: UTF8String; ALevel, ASeed: integer; ARecording: boolean);

      function  FindSong(const Key: UTF8String): integer;
      function  Song(Index: integer): TCareerSong;
      function  SongCount: integer;
      function  InRepertoire(const Key: UTF8String): integer; // index, -1
      function  IsSignature(const Key: UTF8String): boolean;
      function  IsWorn(const Key: UTF8String): boolean;
      function  Matches(const ASong: TCareerSong; const Wish: TWish): boolean;
      // reasons for the room at the start of a song. Honest: without secrets of this gig the player does not know
      procedure StartReasons(const Key: UTF8String; Encore, WithSecret: boolean; out Reasons: TReasons);
      function  Expectation(const Key: UTF8String): single; // sum of these reasons
      // the songs the crowd likes best first
      function  Suggestions: TStringList;
      function  Rivals: string; // id of the rival
      function  Audience: integer;
      function  Tier: integer; // by fans
      function  FinalVenue: integer;
      function  SongsTonight: integer;
      function  FixedCloser: boolean; // the last song of the final is the first one of the career
      // show: the room that is needed in this round, duel: the room of the rival. 0: nothing
      function  Target(Index: integer): single;
      // what happens during this song
      function  Moments(Index: integer; Encore: boolean): string; // letters: D, B, P

      { what the player does }
      procedure Choose(Option: integer);  // cpStory
      procedure Book(Index: integer);     // cpBookings
      procedure SetPrep(Value: TPrep);
      function  ReadyToSing: boolean;
      procedure GoOnStage;                // cpSet
      function  CurrentKey: UTF8String;   // cpSinging
      procedure OpenRoom(out Room: TRoom; const Key: UTF8String; LineCount: integer; Encore: boolean);
      procedure SongDone(const Room: TRoom; Hold: single; Low, High: integer);
      procedure RehearsalDone(const Key: UTF8String; Perf: single; Hold: single);
      procedure ReplayDone;
      // the files of a song are broken: it is not offered again
      procedure SongFailed(const Key: UTF8String);
      procedure Encore(Accept: boolean; Index: integer = 0); // cpEncore
      procedure NextGig;                  // cpResult
      function  Ending: string;

      procedure Save(List: TStrings);
      function  Load(List: TStrings): boolean;
  end;

const
  VENUE_ANCHOR  = 0;
  VENUE_BENEFIT = 14;
  VENUE_SUNRISE = 15;
  VENUE_SHOW    = 17;
  VENUE_DUEL    = 18;
  VENUE_FINAL   = 19; // and the next three

  VENUES: array[0..22] of TVenue = (
    (Id: 'ANCHOR';   Tier: 0; Capacity: 40;    Base: 49; Twist: twFriendly;  Wishes: 'any';                    Look: 0),
    (Id: 'CHAIN';    Tier: 1; Capacity: 80;    Base: 43; Twist: twNone;      Wishes: 'rock 70 80 quick hard big'; Look: 0),
    (Id: 'CAFE';     Tier: 1; Capacity: 60;    Base: 47; Twist: twUnplugged; Wishes: 'long tears love big 60 70';  Look: 0),
    (Id: 'WEDDING';  Tier: 2; Capacity: 180;   Base: 47; Twist: twNone;      Wishes: 'love long party 80 90 pop';  Look: 2),
    (Id: 'REUNION';  Tier: 2; Capacity: 220;   Base: 46; Twist: twNone;      Wishes: '90 00 party quick pop rock'; Look: 2),
    (Id: 'CRUISE';   Tier: 2; Capacity: 320;   Base: 44; Twist: twNone;      Wishes: '60 70 80 film big love';     Look: 2),
    (Id: 'CAMPUS';   Tier: 2; Capacity: 380;   Base: 42; Twist: twPrompter;  Wishes: '00 10 party quick tears';    Look: 2),
    (Id: 'FAIR';     Tier: 1; Capacity: 130;   Base: 44; Twist: twRestless;  Wishes: 'pop party quick 80 10 known'; Look: 1),
    (Id: 'THEATRE';  Tier: 3; Capacity: 1100;  Base: 42; Twist: twNone;      Wishes: 'film big hard long 60 80';   Look: 2),
    (Id: 'RADIO';    Tier: 3; Capacity: 1500;  Base: 44; Twist: twUnplugged; Wishes: 'tears love new long big';    Look: 3),
    (Id: 'SIDESTAGE';Tier: 3; Capacity: 2200;  Base: 41; Twist: twRestless;  Wishes: 'quick rock known 90 00 hard'; Look: 4),
    (Id: 'GALA';     Tier: 4; Capacity: 6000;  Base: 42; Twist: twNone;      Wishes: 'party love big 70 80 90';    Look: 2),
    (Id: 'HALFTIME'; Tier: 4; Capacity: 11000; Base: 39; Twist: twRestless;  Wishes: 'rock party known 80 quick';  Look: 5),
    (Id: 'LATESHOW'; Tier: 4; Capacity: 8000;  Base: 41; Twist: twPrompter;  Wishes: 'hard new big 00 10 tears';   Look: 3),
    (Id: 'BENEFIT';  Tier: 0; Capacity: 160;   Base: 54; Twist: twFriendly;  Wishes: 'known love 70 80 long';      Look: 0),
    (Id: 'SUNRISE';  Tier: 5; Capacity: 24000; Base: 38; Twist: twRestless;  Wishes: 'quick party rock big 00 10'; Look: 4),
    (Id: 'SUPPORT';  Tier: 5; Capacity: 18000; Base: 39; Twist: twNone;      Wishes: 'pop rock big hard 90 00';    Look: 5),
    (Id: 'SHOW';     Tier: 0; Capacity: 2500;  Base: 44; Twist: twShow;      Wishes: 'hard big love party 80 pop'; Look: 3),
    (Id: 'DUEL';     Tier: 0; Capacity: 5000;  Base: 44; Twist: twDuel;      Wishes: 'known hard party big 90 00'; Look: 2),
    (Id: 'FINALPUB'; Tier: 0; Capacity: 200;   Base: 52; Twist: twFinal;     Wishes: 'known love big 80 90';       Look: 0),
    (Id: 'FINALTHEATRE'; Tier: 0; Capacity: 1400; Base: 48; Twist: twFinal;  Wishes: 'known love big 80 hard';     Look: 2),
    (Id: 'FINALHALL';Tier: 0; Capacity: 8000;  Base: 46; Twist: twFinal;     Wishes: 'known party big 90 hard';    Look: 2),
    (Id: 'FINALARENA';Tier: 0; Capacity: 30000; Base: 45; Twist: twFinal;    Wishes: 'known party big quick hard'; Look: 5));

  RIVALS_IDS: array[0..2] of string = ('JUNO', 'DEX', 'SASKIA');

  // from this number of fans on the rooms of the tier are booked
  TIER_FANS: array[1..5] of integer = (0, 80, 600, 4200, 20000);
  // theatre, hall and arena for the own show
  FINAL_FANS: array[1..3] of integer = (5000, 22000, 60000);

// how loud is it in the room, 0: restless, 1: polite, 2: singing along, 3: on fire
function RoomMood(Level: single): integer;
function MakeWish(Kind: TWishKind; Arg: integer = 0): TWish;

{ which part of a song is sung. Starts, Ends: seconds of the lines. Refrain: index of the lines or -1 }
procedure ChooseSection(const Starts, Ends: array of double; RefrainFrom, RefrainTo: integer; Target: double;
    out First, Last: integer);

implementation

uses
  Math,
  SysUtils;

function MakeWish(Kind: TWishKind; Arg: integer): TWish;
begin
  Result.Kind := Kind;
  Result.Arg := Arg;
end;

function RoomMood(Level: single): integer;
begin
  if Level < 36 then
    Result := 0
  else if Level < 56 then
    Result := 1
  else if Level < 76 then
    Result := 2
  else
    Result := 3;
end;

procedure ChooseSection(const Starts, Ends: array of double; RefrainFrom, RefrainTo: integer; Target: double;
    out First, Last: integer);
var
  I, N: integer;
  Best, Gap: double;
begin
  N := Length(Starts);
  First := 0;
  Last := N - 1;
  if (N = 0) or (Ends[N - 1] - Starts[0] <= Target * 1.15) then
    Exit;
  if (RefrainTo >= 0) and (RefrainTo < N) and (RefrainFrom >= 0) and (Ends[RefrainTo] - Starts[0] > Target * 0.8) then
  begin
    // up to the end of the refrain
    Last := RefrainTo;
    while (Last > RefrainFrom) and (Ends[Last] - Starts[RefrainFrom] > Target * 1.1) do
      Dec(Last);
    First := Last;
    while (First > 0) and (Ends[Last] - Starts[First - 1] <= Target) do
      Dec(First);
    // it sounds better after a pause
    for I := First to Min(First + 2, Last - 4) do
      if (I > 0) and (Starts[I] - Ends[I - 1] > 1.5) then
      begin
        First := I;
        Break;
      end;
  end
  else
  begin
    // from the start until the best pause
    Best := -1;
    for I := 1 to N - 2 do
      if (Ends[I] - Starts[0] >= Target * 0.75) and (Ends[I] - Starts[0] <= Target * 1.15) then
      begin
        Gap := Starts[I + 1] - Ends[I];
        if Gap > Best then
        begin
          Best := Gap;
          Last := I;
        end;
      end;
    if Best < 0 then
    begin
      Last := 0;
      while (Last < N - 1) and (Ends[Last] - Starts[0] < Target) do
        Inc(Last);
    end;
  end;
end;

{ TReasons }

procedure TReasons.Clear;
begin
  Count := 0;
end;

procedure TReasons.Add(Kind: TReasonKind; Value: single; Arg: integer);
var
  I: integer;
begin
  for I := 0 to Count - 1 do
    if (Items[I].Kind = Kind) and (Items[I].Arg = Arg) then
    begin
      Items[I].Value := Items[I].Value + Value;
      Exit;
    end;
  if Count > High(Items) then
    Exit;
  Items[Count].Kind := Kind;
  Items[Count].Value := Value;
  Items[Count].Arg := Arg;
  Inc(Count);
end;

function TReasons.Sum: single;
var
  I: integer;
begin
  Result := 0;
  for I := 0 to Count - 1 do
    Result := Result + Items[I].Value;
end;

{ TRoom }

procedure TRoom.Open(AStart, ASkill, ATrust: single; AStars, ALineCount: integer);
begin
  Self := Default(TRoom);
  Start := EnsureRange(AStart, 15, 85);
  Level := Start;
  Lowest := Level;
  Skill := ASkill;
  Trust := ATrust;
  Stars := AStars;
  LineCount := Max(1, ALineCount);
end;

// harder songs are expected to go worse
function Handicap(Stars: integer): single;
begin
  Result := 0.03 * (EnsureRange(Stars, 1, 5) - 2.5);
end;

function TRoom.Expected: single;
var
  Known, Here: single;
begin
  Known := Skill - Handicap(Stars);
  if (Trust < 1) and (Lines > 0) then
  begin
    // nobody knows the singer yet: what they hear now is the measure
    Here := PerfSum / Lines;
    Known := (Known * (1 + 7 * Trust) + Here * Lines) / (1 + 7 * Trust + Lines);
  end;
  Result := EnsureRange(Known, 0.08, 0.92);
end;

procedure TRoom.Move(Kind: TReasonKind; Value: single);
var
  Before: single;
begin
  Before := Level;
  Level := EnsureRange(Level + Value, 2, 100);
  Reasons.Add(Kind, Level - Before);
  Lowest := Min(Lowest, Level);
  if not CameBack and (Lowest < 32) and (Level > 54) then
  begin
    CameBack := true;
    Before := Level;
    Level := Min(100, Level + 9);
    Reasons.Add(rkComeback, Level - Before);
  end;
end;

function TRoom.StreakStep: integer;
begin
  Result := Max(4, Round(LineCount / 4));
end;

procedure TRoom.Line(Perf: single);
var
  E, Spread, Gain: single;
begin
  Perf := EnsureRange(Perf, 0, 1);
  E := Expected;
  Spread := Max(0.13, 0.56 * Sqrt(E * (1 - E)));
  // the same for short and long songs
  Gain := EnsureRange(5.2 * (Perf - E) / Spread, -8, 8) * EnsureRange(15 / LineCount, 0.5, 2);
  if Gain < 0 then
  begin
    if Calm and (Lines < 4) then
      Gain := 0
    else if Restless then
      Gain := Gain * 1.3;
  end;
  // a full room stays full only with good singing, an empty one forgives
  Gain := Gain - (Level - 53) * IfThen(Restless, 0.045, 0.03) * EnsureRange(15 / LineCount, 0.3, 2);
  Inc(Lines);
  PerfSum := PerfSum + Perf;
  Move(rkSinging, Gain);
  if Perf > Max(0.55, E) then
  begin
    Inc(Streak);
    BestStreak := Max(BestStreak, Streak);
    if Streak mod StreakStep = 0 then
      Move(rkStreak, 3);
  end
  else if Perf < E * 0.8 then
    Streak := 0;
end;

function TRoom.Moment(Kind: TMomentKind; Perf: single): boolean;
var
  E: single;
begin
  E := Expected;
  Result := false;
  case Kind of
    mkDropOut:
      begin
        Inc(DropOuts);
        Result := Perf >= E * 0.8;
        if Result then
        begin
          Inc(DropOutsHeld);
          Move(rkDropOut, IfThen(Safe, 13, 9) + 5 * EnsureRange(Perf - E, 0, 0.4) / 0.4);
        end
        else if not Safe then
          Move(rkDropOut, -6);
      end;
    mkBigNote:
      begin
        // Perf: part of the note that was held
        Inc(BigNotes);
        Result := Perf >= 0.6;
        if Result then
        begin
          Inc(BigNotesHeld);
          Move(rkBigNote, 5 + 5 * (Min(Perf, 1) - 0.6) / 0.4);
        end;
      end;
    mkPrompter:
      begin
        Result := Perf >= E * 0.75;
        Move(rkPrompter, IfThen(Result, 8, -3));
      end;
  end;
end;

function TRoom.Perf: single;
begin
  Result := PerfSum / Max(1, Lines);
end;

function TRoom.Final: single;
begin
  Result := Level; // exactly what the meter shows when the song ends
end;

{ TCareer }

procedure TCareer.SetSongs(const List: TCareerSongs);
begin
  Songs := List;
end;

function TCareer.Dice(Stream, Count: integer): integer;
var
  H: cardinal;
begin
  {$PUSH}{$Q-}{$R-}
  H := cardinal(Seed) * 2654435761 + cardinal(GigIndex) * 40503 + cardinal(Stream) * 2246822519 + 97;
  H := H xor (H shr 15);
  H := H * 2246822519;
  H := H xor (H shr 13);
  H := H * 3266489917;
  H := H xor (H shr 16);
  {$POP}
  Result := integer(H mod cardinal(Max(1, Count)));
end;

procedure TCareer.Start(const AName, AAvatar: UTF8String; ALevel, ASeed: integer; ARecording: boolean);
begin
  Name := AName;
  Avatar := AAvatar;
  Level := ALevel;
  Seed := ASeed;
  Recording := ARecording;
  GigIndex := 0;
  Fans := 0;
  Skill := 0.6;
  Trust := 0;
  Rival := 0;
  Crew := [];
  LabelDeal := false;
  Indie := false;
  Loyal := false;
  ShowWon := false;
  DuelWon := false;
  SetLength(Repertoire, 0);
  SetLength(Voice, 0);
  SetLength(Used, 0);
  FirstKey := '';
  FirstPerf := 0;
  FirstStart := -1;
  LastPerf := 0;
  Phase := cpStory;
  Story := 'INTRO';
  Options := 0;
  Gig := MakeGig(VENUE_ANCHOR, 1);
  StartGig;
end;

function TCareer.FindSong(const Key: UTF8String): integer;
begin
  for Result := 0 to High(Songs) do
    if Songs[Result].Key = Key then
      Exit;
  Result := -1;
end;

function TCareer.Song(Index: integer): TCareerSong;
begin
  Result := Songs[Index];
end;

function TCareer.SongCount: integer;
begin
  Result := Length(Songs);
end;

function TCareer.InRepertoire(const Key: UTF8String): integer;
begin
  for Result := 0 to High(Repertoire) do
    if Repertoire[Result].Key = Key then
      Exit;
  Result := -1;
end;

function TCareer.IsSignature(const Key: UTF8String): boolean;
var
  I: integer;
begin
  I := InRepertoire(Key);
  Result := (I >= 0) and (Repertoire[I].Good >= 2);
end;

function TCareer.IsWorn(const Key: UTF8String): boolean;
var
  I: integer;
begin
  I := InRepertoire(Key);
  // not in the last two shows
  Result := (I >= 0) and (Repertoire[I].LastGig >= 0) and (Repertoire[I].LastGig < GigIndex) and
      (GigIndex - Repertoire[I].LastGig <= 2);
end;

function TCareer.Matches(const ASong: TCareerSong; const Wish: TWish): boolean;
var
  I: integer;
begin
  case Wish.Kind of
    wkDecade:    Result := (ASong.Year >= Wish.Arg) and (ASong.Year < Wish.Arg + 10);
    wkGenre:     Result := TGenreFamily(Wish.Arg) in ASong.Families;
    wkQuick:     Result := ASong.Pace >= 0.82;
    wkLongNotes: Result := (ASong.Pace >= 0) and (ASong.Pace <= 0.52);
    wkLove:      Result := ASong.Mood = moLove;
    wkHeartache: Result := ASong.Mood = moHeartache;
    wkParty:     Result := ASong.Mood = moParty;
    wkBigNote:   Result := ASong.LongNote >= 2.5;
    wkHard:      Result := ASong.Stars >= 4;
    wkNew:       Result := InRepertoire(ASong.Key) < 0;
    wkKnown:
      begin
        I := InRepertoire(ASong.Key);
        Result := (I >= 0) and (Repertoire[I].Times > 0);
      end;
    else Result := false;
  end;
end;

function TCareer.CountFor(const Wish: TWish): integer;
var
  I: integer;
begin
  Result := 0;
  for I := 0 to High(Songs) do
    if Matches(Songs[I], Wish) then
      Inc(Result);
end;

procedure TCareer.MakeWishes(var Gig: TGig; Stream: integer);
var
  Pool: array of TWish;
  List: TStringList;
  I, N: integer;
  Wish: TWish;
  Family: TGenreFamily;

  procedure Offer(Kind: TWishKind; Arg: integer = 0);
  var
    K, Count: integer;
  begin
    for K := 0 to High(Pool) do
      if (Pool[K].Kind = Kind) and (Pool[K].Arg = Arg) then
        Exit;
    Wish.Kind := Kind;
    Wish.Arg := Arg;
    Count := CountFor(Wish);
    // there has to be a choice, and it has to be one
    if (Count < 4) or ((Count > Length(Songs) * 0.7) and (Kind <> wkNew)) then
      Exit;
    SetLength(Pool, Length(Pool) + 1);
    Pool[High(Pool)] := Wish;
  end;

  procedure OfferWord(const S: string);
  begin
    if S = 'rock' then Offer(wkGenre, Ord(gfRock))
    else if S = 'pop' then Offer(wkGenre, Ord(gfPop))
    else if S = 'film' then Offer(wkGenre, Ord(gfSoundtrack))
    else if S = 'quick' then Offer(wkQuick)
    else if S = 'long' then Offer(wkLongNotes)
    else if S = 'love' then Offer(wkLove)
    else if S = 'tears' then Offer(wkHeartache)
    else if S = 'party' then Offer(wkParty)
    else if S = 'big' then Offer(wkBigNote)
    else if S = 'hard' then Offer(wkHard)
    else if S = 'new' then Offer(wkNew)
    else if S = 'known' then Offer(wkKnown)
    else if S = '60' then Offer(wkDecade, 1960)
    else if S = '70' then Offer(wkDecade, 1970)
    else if S = '80' then Offer(wkDecade, 1980)
    else if S = '90' then Offer(wkDecade, 1990)
    else if S = '00' then Offer(wkDecade, 2000)
    else if S = '10' then Offer(wkDecade, 2010);
  end;

  function Same(const A, B: TWish): boolean;
  begin
    Result := (A.Kind = B.Kind) and (A.Arg = B.Arg);
    // two decades in one evening are fine, three are a history lesson. New and known exclude each other
    Result := Result or ((A.Kind in [wkNew, wkKnown]) and (B.Kind in [wkNew, wkKnown])) or
        ((A.Kind in [wkQuick, wkLongNotes]) and (B.Kind in [wkQuick, wkLongNotes]));
  end;

  procedure Draw(Slot: integer);
  var
    K, J, Tries: integer;
    Ok: boolean;
  begin
    Gig.Wishes[Slot].Kind := wkNone;
    Gig.Wishes[Slot].Arg := 0;
    if Length(Pool) = 0 then
      Exit;
    K := Dice(Stream * 10 + Slot, Length(Pool));
    for Tries := 0 to High(Pool) do
    begin
      Ok := true;
      for J := 0 to Slot - 1 do
        if Same(Pool[(K + Tries) mod Length(Pool)], Gig.Wishes[J]) then
          Ok := false;
      if Ok then
      begin
        Gig.Wishes[Slot] := Pool[(K + Tries) mod Length(Pool)];
        Exit;
      end;
    end;
  end;

begin
  SetLength(Pool, 0);
  List := TStringList.Create;
  try
    List.Delimiter := ' ';
    List.DelimitedText := VENUES[Gig.Venue].Wishes;
    for I := 0 to List.Count - 1 do
      OfferWord(List[I]);
  finally
    List.Free;
  end;
  // what this library has, if the crowd of the venue finds nothing it likes
  if Length(Pool) < 4 then
  begin
    Offer(wkBigNote);
    Offer(wkLove);
    Offer(wkHard);
    Offer(wkQuick);
    Offer(wkParty);
    Offer(wkHeartache);
  end;
  if Length(Pool) < 4 then
  begin
    for N := 0 to 7 do
      Offer(wkDecade, 2020 - 10 * N);
    for Family := Low(TGenreFamily) to gfSoundtrack do
      Offer(wkGenre, Ord(Family));
  end;
  for I := 0 to High(Gig.Wishes) do
    Draw(I);
end;

function TCareer.MakeGig(Venue, Stream: integer): TGig;
begin
  Result.Venue := Venue;
  MakeWishes(Result, Stream);
end;

function TCareer.PickVenue(Tier, Not_: integer; Stream: integer): integer;
var
  I, J, Round_, N: integer;
  List: array[0..High(VENUES)] of integer;
  Ok: boolean;
begin
  // first those where nobody has been yet
  for Round_ := 0 to 2 do
  begin
    N := 0;
    for I := 0 to High(VENUES) do
      if (VENUES[I].Tier = Tier) and (I <> Not_) then
      begin
        Ok := true;
        for J := 0 to High(Used) do
          if (Used[J] = I) and ((Round_ = 0) or ((Round_ = 1) and (J = High(Used)))) then
            Ok := false;
        if Ok then
        begin
          List[N] := I;
          Inc(N);
        end;
      end;
    if N > 0 then
      Exit(List[Dice(Stream, N)]);
  end;
  Result := VENUE_BENEFIT;
end;

function TCareer.Tier: integer;
begin
  Result := 5;
  while (Result > 1) and (Fans < TIER_FANS[Result]) do
    Dec(Result);
end;

procedure TCareer.MakeBookings;
var
  T: integer;
begin
  if GigIndex = GIG_BENEFIT then
  begin
    Bookings[0] := MakeGig(VENUE_BENEFIT, 1);
    Bookings[1] := MakeGig(PickVenue(Min(5, Tier + 1), -1, 7), 2);
    Exit;
  end;
  T := Tier;
  // one room that fits and one that is a size too big
  Bookings[0] := MakeGig(PickVenue(T, -1, 5), 1);
  Bookings[1] := MakeGig(PickVenue(Min(5, T + 1), Bookings[0].Venue, 6), 2);
end;

function TCareer.FinalVenue: integer;
begin
  Result := 3;
  while (Result > 0) and (Fans < FINAL_FANS[Result]) do
    Dec(Result);
  Inc(Result, VENUE_FINAL);
end;

function TCareer.Rivals: string;
begin
  Result := RIVALS_IDS[cardinal(Seed) mod Length(RIVALS_IDS)];
end;

procedure TCareer.StartGig;
var
  I: integer;
begin
  Prep := prNone;
  Secret := false;
  Rehearsed := false;
  EncoreKey := '';
  for I := 0 to High(SetList) do
    SetList[I] := '';
  for I := 0 to High(EncoreSongs) do
    EncoreSongs[I] := '';
  SetLength(Sung, 0);
  Result_ := Default(TGigResult);
end;

function TCareer.FixedCloser: boolean;
begin
  Result := (GigIndex = GIG_FINAL) and (FindSong(FirstKey) >= 0);
end;

function TCareer.SongsTonight: integer;
begin
  Result := SET_SONGS;
end;

procedure TCareer.AfterStory;
begin
  Options := 0;
  case GigIndex of
    0: Gig := MakeGig(VENUE_ANCHOR, 1);
    GIG_SHOW: Gig := MakeGig(VENUE_SHOW, 1);
    GIG_DUEL: Gig := MakeGig(VENUE_DUEL, 1);
    GIG_FINAL: Gig := MakeGig(FinalVenue, 1);
    else
      begin
        MakeBookings;
        Phase := cpBookings;
        Exit;
      end;
  end;
  StartGig;
  if FixedCloser then
    SetList[SET_SONGS - 1] := FirstKey;
  Phase := cpSet;
end;

procedure TCareer.Choose(Option: integer);
var
  C: TCrew;
  N: integer;
begin
  if Phase <> cpStory then
    Exit;
  if Options > 0 then
    Option := EnsureRange(Option, 0, Options - 1);
  if (Story = 'CREW1') or (Story = 'CREW2') then
  begin
    // the ones who are not in the crew yet
    N := 0;
    for C := Low(TCrew) to High(TCrew) do
      if not (C in Crew) then
      begin
        if N = Option then
        begin
          Include(Crew, C);
          Break;
        end;
        Inc(N);
      end;
  end
  else if Story = 'RIVAL1' then
    Inc(Rival, IfThen(Option = 0, 1, -1))
  else if Story = 'LABEL' then
  begin
    LabelDeal := Option = 0;
    Indie := Option = 1;
  end
  else if (Story = 'DUELWON') or (Story = 'DUELLOST') then
    Inc(Rival, IfThen(Option = 0, 2, -2));
  AfterStory;
end;

procedure TCareer.Book(Index: integer);
begin
  if Phase <> cpBookings then
    Exit;
  Gig := Bookings[EnsureRange(Index, 0, 1)];
  Loyal := Loyal or (Gig.Venue = VENUE_BENEFIT);
  StartGig;
  Phase := cpSet;
end;

procedure TCareer.SetPrep(Value: TPrep);
begin
  if (Phase = cpSet) and (Prep = prNone) then
  begin
    Prep := Value;
    Secret := Secret or (Value = prAsk);
  end;
end;

function TCareer.Audience: integer;
begin
  Result := VENUES[Gig.Venue].Capacity;
  if Prep = prPromote then
    Result := Round(Result * 1.3);
  if LabelDeal then
    Result := Round(Result * 1.2);
end;

procedure TCareer.StartReasons(const Key: UTF8String; Encore, WithSecret: boolean; out Reasons: TReasons);
var
  I, K, Hits: integer;
  S: TCareerSong;
begin
  Reasons.Clear;
  Reasons.Add(rkVenue, VENUES[Gig.Venue].Base);
  // in a room that is too big nobody knows the singer, in a small one they came for the singer
  if VENUES[Gig.Venue].Tier > Tier then
    Reasons.Add(rkStrangers, -7)
  else if (VENUES[Gig.Venue].Tier > 0) and (GigIndex > 1) then
    Reasons.Add(rkFans, 4);
  I := FindSong(Key);
  if I < 0 then
    Exit;
  S := Songs[I];
  Hits := 0;
  for K := 0 to 2 do
    if Matches(S, Gig.Wishes[K]) then
    begin
      Inc(Hits);
      if Hits <= 2 then
        Reasons.Add(rkWish, IfThen(Hits = 1, 8, 5), K);
    end;
  if WithSecret and Matches(S, Gig.Wishes[3]) then
  begin
    Reasons.Add(rkSecret, 9);
    Inc(Hits);
  end;
  if Encore then
    Reasons.Add(rkAsked, 5)
  else if (Hits = 0) and (Gig.Wishes[0].Kind <> wkNone) then
  begin
    Reasons.Add(rkWrongCrowd, -8);
    if LabelDeal then
      Reasons.Add(rkLabel, -4);
  end;
  K := InRepertoire(Key);
  if IsWorn(Key) and not ((GigIndex = GIG_FINAL) and (Key = FirstKey)) then
    Reasons.Add(rkWorn, -10)
  else if IsSignature(Key) then
    Reasons.Add(rkSignature, IfThen(Indie, 13, 9))
  else if K >= 0 then
    Reasons.Add(rkKnown, 4);
  if (crGuitar in Crew) and (K >= 0) then
    Reasons.Add(rkBand, 4);
  if Prep = prPromote then
    Reasons.Add(rkPromote, -5);
  if (GigIndex = GIG_FINAL) and (Rival > 0) then
    Reasons.Add(rkFriend, 4);
  if Length(Sung) > 0 then
    Reasons.Add(rkCarry, 0.3 * (Sung[High(Sung)].Room - 50));
end;

function TCareer.Expectation(const Key: UTF8String): single;
var
  Reasons: TReasons;
begin
  StartReasons(Key, false, Secret, Reasons);
  Result := Reasons.Sum;
end;

function CompareSuggestions(List: TStringList; A, B: integer): integer;
begin
  Result := PtrInt(List.Objects[B]) - PtrInt(List.Objects[A]);
  if Result = 0 then
    Result := CompareText(List[A], List[B]);
end;

// Objects: 10 * the room at the start. Strings: title, a line feed and the key
function TCareer.Suggestions: TStringList;
var
  I: integer;
begin
  Result := TStringList.Create;
  for I := 0 to High(Songs) do
    Result.AddObject(Songs[I].Title + #10 + Songs[I].Key, TObject(PtrInt(Round(10 * Expectation(Songs[I].Key)))));
  Result.CustomSort(CompareSuggestions);
end;

function TCareer.ReadyToSing: boolean;
var
  I, J: integer;
begin
  Result := Phase = cpSet;
  for I := 0 to SET_SONGS - 1 do
  begin
    Result := Result and (FindSong(SetList[I]) >= 0);
    for J := 0 to I - 1 do
      Result := Result and (SetList[I] <> SetList[J]);
  end;
end;

procedure TCareer.GoOnStage;
begin
  if not ReadyToSing then
    Exit;
  if (GigIndex = 0) and (Length(Sung) = 0) then
    FirstKey := SetList[0];
  Phase := cpSinging;
end;

function TCareer.CurrentKey: UTF8String;
begin
  if EncoreKey <> '' then
    Result := EncoreKey
  else if Length(Sung) < SET_SONGS then
    Result := SetList[Length(Sung)]
  else
    Result := '';
end;

function TCareer.Target(Index: integer): single;
begin
  Result := 0;
  case VENUES[Gig.Venue].Twist of
    // gets higher in each round
    twShow: Result := 41 + 7 * Index + Dice(60 + Index, 9);
    twDuel: Result := 54 + Dice(60 + Index, 17);
  end;
end;

// D: the band drops out, B: big note, P: no lyrics for a line
function TCareer.Moments(Index: integer; Encore: boolean): string;
begin
  Result := 'B';
  if Encore then
    Exit('BD');
  case VENUES[Gig.Venue].Twist of
    twUnplugged:
      Result := 'BD';
    twPrompter:
      if Index > 0 then
        Result := 'BP';
    twFriendly:
      if Index = 1 then
        Result := 'BD';
    twFinal, twShow, twDuel:
      if Index > 0 then
        Result := 'BD';
    else
      if Index = SET_SONGS - 1 then
        Result := 'BD'
      else if (Index = 1) and (Dice(40, 2) = 0) then
        Result := 'BP';
  end;
  if (VENUES[Gig.Venue].Twist = twPrompter) and (Index = SET_SONGS - 1) then
    Result := 'BPD';
end;

procedure TCareer.OpenRoom(out Room: TRoom; const Key: UTF8String; LineCount: integer; Encore: boolean);
var
  Reasons: TReasons;
begin
  StartReasons(Key, Encore, true, Reasons);
  Room.Open(Reasons.Sum, Skill, Trust, Songs[Max(0, FindSong(Key))].Stars, LineCount);
  Room.Reasons := Reasons;
  Room.Calm := Prep = prWarmUp;
  Room.Restless := VENUES[Gig.Venue].Twist = twRestless;
  Room.Safe := crSound in Crew;
end;

procedure TCareer.PickEncoreSongs;
var
  List: TStringList;
  I, N, P: integer;
  Key: UTF8String;
  Tonight: boolean;
  J: integer;
begin
  // the best ones of the repertoire and the library that were not sung tonight
  N := 0;
  List := Suggestions;
  try
    I := 0;
    while (I < List.Count) and (N < 2) do
    begin
      P := Pos(#10, List[I]);
      Key := Copy(List[I], P + 1, MaxInt);
      Tonight := false;
      for J := 0 to High(Sung) do
        Tonight := Tonight or (Sung[J].Key = Key);
      // one they know from this singer, and one that is new
      if not Tonight and ((N = 0) and ((InRepertoire(Key) >= 0) or (Length(Repertoire) <= SET_SONGS)) or
          (N = 1) and (Key <> EncoreSongs[0]) and ((InRepertoire(Key) < 0) or (I > List.Count div 2))) then
      begin
        EncoreSongs[N] := Key;
        Inc(N);
        I := 0;
        if (N = 1) then
          I := Dice(50, Max(1, Min(8, List.Count div 4)));
        Continue;
      end;
      Inc(I);
    end;
    if (N = 1) then
      EncoreSongs[1] := EncoreSongs[0];
  finally
    List.Free;
  end;
end;

procedure TCareer.SongDone(const Room: TRoom; Hold: single; Low, High: integer);
var
  S: TSungSong;
  I, N, Limit: integer;
  P, Sum: single;
  Fulfilled: array[0..3] of boolean;
  V: TVoiceEntry;
  IsEncore, GoesOn: boolean;
  Conv: single;

  procedure Finish;
  var
    K, J, At: integer;
  begin
    // what the whole evening was like
    Sum := 0;
    N := 0;
    FillChar(Fulfilled, SizeOf(Fulfilled), 0);
    for K := 0 to System.High(Sung) do
    begin
      if not Sung[K].Encore then
      begin
        Sum := Sum + Sung[K].Room;
        Inc(N);
      end;
      At := FindSong(Sung[K].Key);
      if At >= 0 then
        for J := 0 to 3 do
          Fulfilled[J] := Fulfilled[J] or Matches(Songs[At], Gig.Wishes[J]);
    end;
    Result_.Room := Sum / Max(1, N);
    Result_.Wishes := 0;
    for J := 0 to 3 do
      if (Gig.Wishes[J].Kind <> wkNone) and Fulfilled[J] then
        Inc(Result_.Wishes);
    Result_.Audience := Audience;
    Conv := EnsureRange((Result_.Room - 38) / 65, 0.03, 0.8) + 0.03 * Result_.Wishes;
    if crMedia in Crew then
      Conv := Conv * 1.2;
    Result_.Fans := Round(Result_.Audience * Conv * N / SET_SONGS);
    // a bad night in a room that was too big makes the round
    if (VENUES[Gig.Venue].Tier > Tier) and (Result_.Room < ROOM_FLOP) then
      Result_.Fans := -Round(Fans * 0.2);
  end;

begin
  if Phase <> cpSinging then
    Exit;
  IsEncore := EncoreKey <> '';
  S.Key := CurrentKey;
  I := FindSong(S.Key);
  if I >= 0 then
  begin
    S.Title := Songs[I].Title;
    S.Artist := Songs[I].Artist;
  end;
  S.Perf := Room.Perf;
  S.Room := Room.Final;
  S.Hold := Hold;
  S.Reasons := Room.Reasons;
  S.Encore := IsEncore;
  S.Rival := 0;
  if not IsEncore then
    S.Rival := Target(Length(Sung));
  if (Length(Sung) = 0) and (GigIndex = 0) then
    FirstPerf := S.Perf;
  if (GigIndex = GIG_FINAL) and (S.Key = FirstKey) then
    LastPerf := S.Perf;

  // what is usual for this singer. It goes up quickly and down slowly, so it does not help to sing badly
  P := EnsureRange(S.Perf + Handicap(Room.Stars), 0.05, 0.98);
  if Trust <= 0 then
    Skill := P
  else if P > Skill then
    Skill := Skill + Min(0.7, 0.22 + 2 * (P - Skill)) * (P - Skill)
  else
    Skill := Skill + 0.10 * (P - Skill);
  Trust := Min(1, Trust + 0.34);

  I := InRepertoire(S.Key);
  if I < 0 then
  begin
    I := Length(Repertoire);
    SetLength(Repertoire, I + 1);
    Repertoire[I] := Default(TRepertoireSong);
    Repertoire[I].Key := S.Key;
  end;
  Inc(Repertoire[I].Times);
  if S.Room >= ROOM_GOOD then
    Inc(Repertoire[I].Good);
  Repertoire[I].LastGig := GigIndex;
  Repertoire[I].Room := Max(Repertoire[I].Room, S.Room);
  Repertoire[I].Perf := Max(Repertoire[I].Perf, S.Perf);

  SetLength(Sung, Length(Sung) + 1);
  Sung[System.High(Sung)] := S;

  // the voice of this evening
  if (Length(Voice) = 0) or (Voice[System.High(Voice)].Gig <> GigIndex) then
  begin
    V := Default(TVoiceEntry);
    V.Gig := GigIndex;
    V.Venue := Gig.Venue;
    V.Low := Low;
    V.High := High;
    SetLength(Voice, Length(Voice) + 1);
    Voice[System.High(Voice)] := V;
  end;
  N := Length(Sung);
  with Voice[System.High(Voice)] do
  begin
    Perf := (Perf * (N - 1) + S.Perf) / N;
    Room := (Room * (N - 1) + S.Room) / N;
  end;
  Voice[System.High(Voice)].Hold := Max(Voice[System.High(Voice)].Hold, Hold);
  if Low >= 0 then
  begin
    if (Voice[System.High(Voice)].Low < 0) or (Low < Voice[System.High(Voice)].Low) then
      Voice[System.High(Voice)].Low := Low;
    Voice[System.High(Voice)].High := Max(Voice[System.High(Voice)].High, High);
  end;

  if IsEncore then
  begin
    if S.Room >= ROOM_ENCORE then
    begin
      Result_.Encore := 1;
      Result_.Fans := Result_.Fans * 2;
    end
    else
    begin
      Result_.Encore := -1;
      Result_.Fans := Result_.Fans div 2;
    end;
    Phase := cpResult;
    Exit;
  end;

  GoesOn := Length(Sung) < SET_SONGS;
  if (VENUES[Gig.Venue].Twist = twShow) and (S.Room < S.Rival) then
  begin
    // the audience saves everybody once in the first round
    Limit := 1;
    if Length(Sung) > Limit then
    begin
      GoesOn := false;
      Result_.OutAfter := Length(Sung);
    end;
  end;
  if GoesOn then
  begin
    if FixedCloser and (Length(Sung) = SET_SONGS - 1) then
      Phase := cpReplay;
    Exit;
  end;

  Finish;
  case VENUES[Gig.Venue].Twist of
    twShow:
      begin
        Result_.Won := (Length(Sung) = SET_SONGS) and (S.Room >= S.Rival);
        ShowWon := Result_.Won;
        if Result_.Won then
          Result_.Fans := Round(Result_.Fans * 1.6)
        else if Result_.OutAfter = 0 then
          Result_.OutAfter := SET_SONGS;
        Phase := cpResult; // television has no time for encores
        Exit;
      end;
    twDuel:
      begin
        Sum := 0;
        for I := 0 to System.High(Sung) do
          Sum := Sum + Sung[I].Room - Sung[I].Rival;
        Result_.Won := Sum >= 0;
        DuelWon := Result_.Won;
        if Result_.Won then
          Result_.Fans := Round(Result_.Fans * 1.4)
        else if Rival <= 0 then
          Result_.Fans := Round(Result_.Fans * 0.8);
      end;
  end;
  if (S.Room >= ROOM_OFFER) and (Result_.Fans > 0) then
  begin
    PickEncoreSongs;
    if EncoreSongs[0] <> '' then
      Phase := cpEncore
    else
      Phase := cpResult;
  end
  else
    Phase := cpResult;
end;

procedure TCareer.RehearsalDone(const Key: UTF8String; Perf: single; Hold: single);
var
  I: integer;
begin
  Rehearsed := true;
  I := InRepertoire(Key);
  if I < 0 then
  begin
    SetLength(Repertoire, Length(Repertoire) + 1);
    I := High(Repertoire);
    Repertoire[I] := Default(TRepertoireSong);
    Repertoire[I].Key := Key;
    Repertoire[I].LastGig := -1;
  end;
  Repertoire[I].Perf := Max(Repertoire[I].Perf, Perf);
end;

procedure TCareer.SongFailed(const Key: UTF8String);
var
  I, K: integer;
begin
  I := FindSong(Key);
  if I >= 0 then
  begin
    for K := I to High(Songs) - 1 do
      Songs[K] := Songs[K + 1];
    SetLength(Songs, Length(Songs) - 1);
  end;
  if Phase <> cpSinging then
    Exit;
  if EncoreKey <> '' then
  begin
    Result_.Encore := 2;
    Phase := cpResult;
  end
  else
  begin
    if Key = FirstKey then
      FirstKey := '';
    for I := Length(Sung) to High(SetList) do
      if SetList[I] = Key then
        SetList[I] := '';
    Phase := cpSet;
  end;
end;

procedure TCareer.ReplayDone;
begin
  if Phase = cpReplay then
    Phase := cpSinging;
end;

procedure TCareer.Encore(Accept: boolean; Index: integer);
begin
  if Phase <> cpEncore then
    Exit;
  if Accept then
  begin
    EncoreKey := EncoreSongs[EnsureRange(Index, 0, 1)];
    Phase := cpSinging;
  end
  else
  begin
    Result_.Encore := 2;
    Phase := cpResult;
  end;
end;

procedure TCareer.NextGig;
begin
  if Phase <> cpResult then
    Exit;
  Inc(Fans, Result_.Fans);
  if Length(Voice) > 0 then
    Voice[High(Voice)].Fans := Fans;
  SetLength(Used, Length(Used) + 1);
  Used[High(Used)] := Gig.Venue;
  if GigIndex = GIG_FINAL then
  begin
    Phase := cpDone;
    Story := Ending;
    Exit;
  end;
  Phase := cpStory;
  Options := 0;
  case GigIndex of
    0: begin Story := 'CREW1'; Options := 3; end;
    1: begin Story := 'RIVAL1'; Options := 2; end;
    2: if Result_.Room < 48 then Story := 'ROUGH' else Story := 'GOOD';
    3: Story := 'SHOWCALL';
    4: if ShowWon then Story := 'SHOWWON' else Story := 'SHOWLOST';
    5: begin Story := 'LABEL'; Options := 2; end;
    6: begin Story := 'CREW2'; Options := 2; end;
    7: if Rival > 0 then Story := 'DUELFRIEND' else Story := 'DUELFOE';
    8: begin if DuelWon then Story := 'DUELWON' else Story := 'DUELLOST'; Options := 2; end;
    9: Story := 'CLOSING';
    10: if Loyal then Story := 'FINALLOYAL' else Story := 'FINALSTAR';
  end;
  Inc(GigIndex);
end;

function TCareer.Ending: string;
begin
  case FinalVenue of
    VENUE_FINAL:     Result := 'END_PUB';
    VENUE_FINAL + 1: Result := 'END_THEATRE';
    VENUE_FINAL + 2: Result := 'END_HALL';
    else             Result := 'END_ARENA';
  end;
end;

{ saving: one value in a line. Keys of songs are at the end of a line, they can contain everything else }

const
  SAVE_VERSION = 1;

procedure TCareer.Save(List: TStrings);
var
  F: TFormatSettings;
  I, K: integer;
  C, Flags: integer;
  Crew_: TCrew;

  procedure Put(const Key, Value: UTF8String);
  begin
    List.Add(Key + '=' + StringReplace(StringReplace(Value, #10, ' ', [rfReplaceAll]), #13, ' ', [rfReplaceAll]));
  end;

  function N(Value: single): string;
  begin
    Result := FloatToStrF(Value, ffFixed, 15, 4, F);
  end;

  procedure PutGig(const Key: string; const G: TGig);
  var
    J: integer;
    S: string;
  begin
    S := VENUES[G.Venue].Id;
    for J := 0 to 3 do
      S := S + Format('|%d|%d', [Ord(G.Wishes[J].Kind), G.Wishes[J].Arg]);
    Put(Key, S);
  end;

begin
  F := DefaultFormatSettings;
  F.DecimalSeparator := '.';
  List.Clear;
  Put('version', IntToStr(SAVE_VERSION));
  Put('name', Name);
  Put('avatar', Avatar);
  Put('level', IntToStr(Level));
  Put('seed', IntToStr(Seed));
  Put('gig', IntToStr(GigIndex));
  Put('fans', IntToStr(Fans));
  Put('skill', N(Skill));
  Put('trust', N(Trust));
  Put('rival', IntToStr(Rival));
  C := 0;
  for Crew_ := Low(TCrew) to High(TCrew) do
    if Crew_ in Crew then
      C := C or (1 shl Ord(Crew_));
  Put('crew', IntToStr(C));
  Flags := Ord(Recording) + 2 * Ord(LabelDeal) + 4 * Ord(Indie) + 8 * Ord(Loyal) + 16 * Ord(ShowWon) + 32 * Ord(DuelWon) +
      64 * Ord(Secret) + 128 * Ord(Rehearsed);
  Put('flags', IntToStr(Flags));
  Put('first', FirstKey);
  Put('firstperf', N(FirstPerf));
  Put('lastperf', N(LastPerf));
  Put('firststart', N(FirstStart));
  Put('phase', IntToStr(Ord(Phase)));
  Put('story', Story);
  Put('options', IntToStr(Options));
  Put('prep', IntToStr(Ord(Prep)));
  PutGig('current', Gig);
  if Phase = cpBookings then
    for I := 0 to 1 do
      PutGig('booking', Bookings[I]);
  for I := 0 to High(SetList) do
    Put('set', SetList[I]);
  for I := 0 to High(EncoreSongs) do
    Put('shout', EncoreSongs[I]);
  Put('encore', EncoreKey);
  for I := 0 to High(Used) do
    Put('used', VENUES[Used[I]].Id);
  for I := 0 to High(Repertoire) do
    with Repertoire[I] do
      Put('song', Format('%d|%d|%d|%s|%s|%s', [Times, Good, LastGig, N(Room), N(Perf), Key]));
  for I := 0 to High(Voice) do
    with Voice[I] do
      Put('voice', Format('%d|%s|%s|%s|%d|%d|%d|%s', [Gig, N(Perf), N(Room), N(Hold), Low, High, Fans, VENUES[Venue].Id]));
  for I := 0 to High(Sung) do
  begin
    with Sung[I] do
      Put('sung', Format('%s|%s|%s|%s|%d|%s', [N(Perf), N(Room), N(Hold), N(Rival), Ord(Encore), Key]));
    for K := 0 to Sung[I].Reasons.Count - 1 do
      with Sung[I].Reasons.Items[K] do
        Put('reason', Format('%d|%s|%d', [Ord(Kind), N(Value), Arg]));
  end;
  with Result_ do
    Put('result', Format('%s|%d|%d|%d|%d|%d|%d', [N(Room), Audience, Fans, Wishes, Encore, Ord(Won), OutAfter]));
  Put('end', '1');
end;

function TCareer.Load(List: TStrings): boolean;
var
  F: TFormatSettings;
  I, P, Shouts, Sets, Books: integer;
  C: TCrew;
  Key, Value, Rest: UTF8String;
  Complete: boolean;

  function Next: UTF8String;
  var
    Q: integer;
  begin
    Q := Pos('|', Rest);
    if Q = 0 then
      Q := Length(Rest) + 1;
    Result := Copy(Rest, 1, Q - 1);
    Delete(Rest, 1, Q);
  end;

  function NextI: integer;
  begin
    Result := StrToIntDef(Next, 0);
  end;

  function NextN: single;
  begin
    Result := StrToFloatDef(Next, 0, F);
    if IsNan(Result) or IsInfinite(Result) then
      Result := 0;
  end;

  function VenueOf(const Id: string): integer;
  begin
    for Result := 0 to High(VENUES) do
      if VENUES[Result].Id = Id then
        Exit;
    Result := VENUE_ANCHOR;
  end;

  procedure GetGig(out G: TGig);
  var
    J: integer;
  begin
    G.Venue := VenueOf(Next);
    for J := 0 to 3 do
    begin
      G.Wishes[J].Kind := TWishKind(EnsureRange(NextI, 0, Ord(High(TWishKind))));
      G.Wishes[J].Arg := NextI;
      if G.Wishes[J].Kind = wkGenre then
        G.Wishes[J].Arg := EnsureRange(G.Wishes[J].Arg, 0, Ord(High(TGenreFamily)));
    end;
  end;

var
  Flags, K: integer;
begin
  Result := false;
  F := DefaultFormatSettings;
  F.DecimalSeparator := '.';
  Start('', '', 0, 0, false);
  Shouts := 0;
  Sets := 0;
  Books := 0;
  Complete := false;
  for I := 0 to List.Count - 1 do
  begin
    P := Pos('=', List[I]);
    if P = 0 then
      Continue;
    Key := Copy(List[I], 1, P - 1);
    Value := Copy(List[I], P + 1, MaxInt);
    Rest := Value;
    if Key = 'version' then
    begin
      if StrToIntDef(Value, 0) <> SAVE_VERSION then
        Exit;
    end
    else if Key = 'name' then Name := Value
    else if Key = 'avatar' then Avatar := Value
    else if Key = 'level' then Level := EnsureRange(NextI, 0, 2)
    else if Key = 'seed' then Seed := NextI
    else if Key = 'gig' then GigIndex := EnsureRange(NextI, 0, GIG_COUNT - 1)
    else if Key = 'fans' then Fans := Max(0, NextI)
    else if Key = 'skill' then Skill := EnsureRange(NextN, 0.05, 0.98)
    else if Key = 'trust' then Trust := EnsureRange(NextN, 0, 1)
    else if Key = 'rival' then Rival := NextI
    else if Key = 'crew' then
    begin
      K := NextI;
      Crew := [];
      for C := Low(TCrew) to High(TCrew) do
        if K and (1 shl Ord(C)) <> 0 then
          Include(Crew, C);
    end
    else if Key = 'flags' then
    begin
      Flags := NextI;
      Recording := Flags and 1 <> 0;
      LabelDeal := Flags and 2 <> 0;
      Indie := Flags and 4 <> 0;
      Loyal := Flags and 8 <> 0;
      ShowWon := Flags and 16 <> 0;
      DuelWon := Flags and 32 <> 0;
      Secret := Flags and 64 <> 0;
      Rehearsed := Flags and 128 <> 0;
    end
    else if Key = 'first' then FirstKey := Value
    else if Key = 'firstperf' then FirstPerf := NextN
    else if Key = 'lastperf' then LastPerf := NextN
    else if Key = 'firststart' then FirstStart := NextN
    else if Key = 'phase' then Phase := TCareerPhase(EnsureRange(NextI, 0, Ord(High(TCareerPhase))))
    else if Key = 'story' then Story := Value
    else if Key = 'options' then Options := EnsureRange(NextI, 0, 3)
    else if Key = 'prep' then Prep := TPrep(EnsureRange(NextI, 0, Ord(High(TPrep))))
    else if Key = 'current' then GetGig(Gig)
    else if (Key = 'booking') and (Books < 2) then
    begin
      GetGig(Bookings[Books]);
      Inc(Books);
    end
    else if (Key = 'set') and (Sets < SET_SONGS) then
    begin
      SetList[Sets] := Value;
      Inc(Sets);
    end
    else if (Key = 'shout') and (Shouts < 2) then
    begin
      EncoreSongs[Shouts] := Value;
      Inc(Shouts);
    end
    else if Key = 'encore' then EncoreKey := Value
    else if Key = 'used' then
    begin
      SetLength(Used, Length(Used) + 1);
      Used[High(Used)] := VenueOf(Value);
    end
    else if Key = 'song' then
    begin
      SetLength(Repertoire, Length(Repertoire) + 1);
      with Repertoire[High(Repertoire)] do
      begin
        Times := NextI;
        Good := NextI;
        LastGig := NextI;
        Room := NextN;
        Perf := NextN;
      end;
      Repertoire[High(Repertoire)].Key := Rest;
    end
    else if Key = 'voice' then
    begin
      SetLength(Voice, Length(Voice) + 1);
      with Voice[High(Voice)] do
      begin
        Gig := NextI;
        Perf := NextN;
        Room := NextN;
        Hold := NextN;
        Low := NextI;
        High := NextI;
        Fans := NextI;
      end;
      Voice[System.High(Voice)].Venue := VenueOf(Next);
    end
    else if Key = 'sung' then
    begin
      SetLength(Sung, Length(Sung) + 1);
      with Sung[High(Sung)] do
      begin
        Perf := NextN;
        Room := NextN;
        Hold := NextN;
        Rival := NextN;
        Encore := NextI = 1;
        Reasons.Clear;
      end;
      Sung[High(Sung)].Key := Rest;
      K := FindSong(Rest);
      if K >= 0 then
      begin
        Sung[High(Sung)].Title := Songs[K].Title;
        Sung[High(Sung)].Artist := Songs[K].Artist;
      end;
    end
    else if (Key = 'reason') and (Length(Sung) > 0) then
    begin
      K := EnsureRange(NextI, 0, Ord(High(TReasonKind)));
      Flags := High(Sung);
      if Sung[Flags].Reasons.Count < MAX_REASONS then
      begin
        Sung[Flags].Reasons.Items[Sung[Flags].Reasons.Count].Kind := TReasonKind(K);
        Sung[Flags].Reasons.Items[Sung[Flags].Reasons.Count].Value := NextN;
        Sung[Flags].Reasons.Items[Sung[Flags].Reasons.Count].Arg := NextI;
        Inc(Sung[Flags].Reasons.Count);
      end;
    end
    else if Key = 'result' then
    begin
      Result_.Room := NextN;
      Result_.Audience := NextI;
      Result_.Fans := NextI;
      Result_.Wishes := NextI;
      Result_.Encore := NextI;
      Result_.Won := NextI = 1;
      Result_.OutAfter := NextI;
    end
    else if Key = 'end' then
      Complete := true;
  end;
  // songs that are not there any more: choose others, nothing else is lost
  if Complete then
  begin
    for I := 0 to High(SetList) do
      if (SetList[I] <> '') and (FindSong(SetList[I]) < 0) then
      begin
        SetList[I] := '';
        if Phase = cpSinging then
          if EncoreKey = '' then
            if I >= Length(Sung) then
              Phase := cpSet;
      end;
    if (EncoreKey <> '') and (Phase = cpSinging) and (FindSong(EncoreKey) < 0) then
    begin
      Result_.Encore := 2;
      Phase := cpResult;
    end;
  end;
  Result := Complete and (Name <> '');
end;

end.
