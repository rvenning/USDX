// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * "Sort and filter": a panel on top of the song grid. Everything that is chosen is
 * applied at once to the list behind it.
 *}
unit UScreenSongFilter;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon,
  USongTraits,
  UUnicodeUtils;

type
  TSortKind = (skArtist, skTitle, skYear, skGenre, skDifficulty);

  TChipKind = (ckSearch, ckSort, ckFamily, ckDecade, ckStars, ckArtist, ckMoreArtists, ckClear);

  TChip = record
    Kind:    TChipKind;
    Value:   integer;
    Caption: UTF8String;
    Count:   integer; // songs, 0: not shown
    X, Y, W: single;
    Chosen:  boolean;
  end;

  TSongFilterPanel = class
    private
      fVisible: boolean;
      FadeIn:   single;
      Chips:    array of TChip;
      Labels:   array[0..5] of record
        Caption: string;
        Y:       single;
      end;
      Focus:    integer;
      BoxH:     single;
      Resorted: boolean;

      // all artists, without guests
      Artists:      array of UTF8String;
      ArtistSongs:  array of integer;
      InArtists:    boolean;
      Artist:       integer;
      TopRow:       integer;

      // in the whole library
      FamilySongs:  array[TGenreFamily] of integer;
      DecadeSongs:  array[0..31] of integer;
      StarSongs:    array[0..MAX_STARS] of integer;

      procedure CountSongs;
      procedure Build;
      procedure Press(Index: integer);
      procedure PressArtist;
      procedure SelectArtist(Index: integer);
      procedure ClearChoice;
      procedure MoveVertical(Direction: integer);
      procedure ArtistRect(I: integer; out X, Y, W: single);
      procedure DrawChips;
      procedure DrawArtists;
    public
      procedure Open;
      procedure Close;
      procedure Cancel;
      function  ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean;
      function  ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
      procedure Draw;
      property  Visible: boolean read fVisible;
  end;

// for the header of the song grid
function SongSortingCaption: UTF8String;
function SongChoiceCaption: UTF8String;

implementation

uses
  sdl2,
  Math,
  SysUtils,
  UGraphic,
  UIni,
  ULanguage,
  UMusic,
  URenderer,
  UScreenSong,
  USong,
  USongs,
  UStage;

const
  BOX_X   = 84;
  BOX_Y   = 52;
  BOX_W   = 632;
  PAD     = 20;
  LABEL_W = 92;
  CHIP_X  = BOX_X + PAD + LABEL_W;
  CHIP_H  = 27;
  LINE_H  = 34;
  ROW_GAP = 7;

  ARTIST_COLS = 3;
  ARTIST_ROWS = 10;
  ARTIST_Y    = BOX_Y + 62;

  SORT_KEYS: array[TSortKind] of string = ('ARTIST', 'TITLE', 'YEAR', 'GENRE', 'DIFFICULTY');
  SORT_DIRECTIONS: array[TSortKind] of string = ('AZ', 'AZ', 'OLDNEW', 'AZ', 'EASYHARD');

// -1: one of the other sortings of the options
function CurrentSort: integer;
begin
  case TSortingType(Ini.Sorting) of
    sArtist, sArtist2: Result := Ord(skArtist);
    sTitle:            Result := Ord(skTitle);
    sYear, sYearReversed, sDecade: Result := Ord(skYear);
    sGenre:            Result := Ord(skGenre);
    sDifficulty:       Result := Ord(skDifficulty);
    else               Result := -1;
  end;
end;

function SortIsReversed: boolean;
begin
  Result := Ini.SortReversed <> (TSortingType(Ini.Sorting) = sYearReversed);
end;

function SongSortingCaption: UTF8String;
var
  Sort: integer;
  Key: string;
begin
  Sort := CurrentSort;
  if Sort < 0 then
    Exit(ISortingTranslated[Ini.Sorting]);
  Key := 'SONG_SORT_' + SORT_DIRECTIONS[TSortKind(Sort)];
  if SortIsReversed then
    Key := Key + '_REVERSED';
  Result := Language.Translate('SONG_SORT_' + SORT_KEYS[TSortKind(Sort)]) + ': ' + Language.Translate(Key);
end;

function DecadeCaption(Index: integer): UTF8String;
begin
  if Index = 0 then
    Result := Language.Translate('SONG_FILTER_UNKNOWN')
  else
    Result := Format(Language.Translate('SONG_FILTER_DECADE'), [DecadeStart(Index)]);
end;

function FamilyCaption(Family: TGenreFamily): UTF8String;
begin
  Result := Language.Translate('SONG_GENRE_' + GENRE_KEYS[Family]);
end;

function SongChoiceCaption: UTF8String;
var
  F: TGenreFamily;
  I: integer;
  Part: UTF8String;

  procedure Add(const S: UTF8String);
  begin
    if Part <> '' then
      Part := Part + ', ';
    Part := Part + S;
  end;

  procedure Finish;
  begin
    if (Part <> '') and (Result <> '') then
      Result := Result + ' + ';
    Result := Result + Part;
    Part := '';
  end;

begin
  Result := '';
  Part := '';
  if Trim(CatSongs.SearchText) <> '' then
    Add('“' + Trim(CatSongs.SearchText) + '”');
  Finish;
  for F := Low(F) to High(F) do
    if F in CatSongs.Choice.Families then
      Add(FamilyCaption(F));
  Finish;
  for I := 0 to 31 do
    if I in CatSongs.Choice.Decades then
      Add(DecadeCaption(I));
  Finish;
  for I := 0 to MAX_STARS do
    if I in CatSongs.Choice.Stars then
      if I = 0 then
        Add(Language.Translate('SONG_FILTER_NOT_RATED'))
      else
        Add(IntToStr(I));
  if (CatSongs.Choice.Stars <> []) and (CatSongs.Choice.Stars <> [0]) then
    Part := Language.Translate('SONG_SORT_DIFFICULTY') + ' ' + Part;
  Finish;
  for I := 0 to High(CatSongs.Choice.Artists) do
    Add(CatSongs.Choice.Artists[I]);
  Finish;
end;

{ content }

procedure TSongFilterPanel.CountSongs;
var
  I, J, N: integer;
  Song: TSong;
  F: TGenreFamily;
  Names: array of UTF8String;
  Gap: integer;
  S: UTF8String;
begin
  FillChar(FamilySongs, SizeOf(FamilySongs), 0);
  FillChar(DecadeSongs, SizeOf(DecadeSongs), 0);
  FillChar(StarSongs, SizeOf(StarSongs), 0);
  SetLength(Names, Length(CatSongs.Song));
  N := 0;
  for I := 0 to High(CatSongs.Song) do
  begin
    Song := CatSongs.Song[I];
    if Song.Main then
      Continue;
    for F := Low(F) to High(F) do
      if F in Song.GenreFamilies then
        Inc(FamilySongs[F]);
    Inc(DecadeSongs[DecadeIndex(Song.Year)]);
    Inc(StarSongs[DifficultyStars(Song.Difficulty)]);
    Names[N] := MainArtist(Song.Artist);
    Inc(N);
  end;

  // shell sort, a library can have many thousand songs
  Gap := N div 2;
  while Gap > 0 do
  begin
    for I := Gap to N - 1 do
    begin
      S := Names[I];
      J := I;
      while (J >= Gap) and (UTF8CompareText(Names[J - Gap], S) > 0) do
      begin
        Names[J] := Names[J - Gap];
        Dec(J, Gap);
      end;
      Names[J] := S;
    end;
    Gap := Gap div 2;
  end;

  SetLength(Artists, N);
  SetLength(ArtistSongs, N);
  J := 0;
  for I := 0 to N - 1 do
    if (J > 0) and (UTF8CompareText(Artists[J - 1], Names[I]) = 0) then
      Inc(ArtistSongs[J - 1])
    else
    begin
      Artists[J] := Names[I];
      ArtistSongs[J] := 1;
      Inc(J);
    end;
  SetLength(Artists, J);
  SetLength(ArtistSongs, J);
end;

// puts all chips to their places
procedure TSongFilterPanel.Build;
var
  X, Y: single;
  N, I: integer;
  F: TGenreFamily;
  K: TSortKind;
  S: UTF8String;

  procedure Add(Kind: TChipKind; Value: integer; const Caption: UTF8String; Count: integer; Chosen: boolean);
  var
    W: single;
  begin
    if Kind = ckStars then
      W := StageW(Max(1, Value) * 13 + 8)
    else
      W := 0;
    if (Kind <> ckStars) or (Value = 0) then
      W := StageTextWidth(15, Caption, true);
    if Count > 0 then
      W := W + StageW(6) + StageTextWidth(12, IntToStr(Count));
    W := Min(W + StageW(20), BOX_X + BOX_W - PAD - CHIP_X);
    if (X > CHIP_X) and (X + W > BOX_X + BOX_W - PAD) then
    begin
      X := CHIP_X;
      Y := Y + LINE_H;
    end;
    if N >= Length(Chips) then
      SetLength(Chips, N + 32);
    Chips[N].Kind := Kind;
    Chips[N].Value := Value;
    Chips[N].Caption := Caption;
    Chips[N].Count := Count;
    Chips[N].Chosen := Chosen;
    Chips[N].X := X;
    Chips[N].Y := Y;
    Chips[N].W := W;
    Inc(N);
    X := X + W + StageW(7);
  end;

  procedure Row(Index: integer; const Caption: string);
  begin
    if Index > 0 then
      Y := Y + LINE_H + ROW_GAP;
    X := CHIP_X;
    Labels[Index].Caption := Caption;
    Labels[Index].Y := Y;
  end;

begin
  N := 0;
  Y := BOX_Y + 62;

  Row(0, 'SONG_GRID_SEARCH');
  S := Trim(CatSongs.SearchText);
  if S = '' then
    S := Language.Translate('SONG_FILTER_SEARCH');
  Add(ckSearch, 0, S, 0, Trim(CatSongs.SearchText) <> '');

  Row(1, 'SONG_FILTER_SORT');
  for K := Low(K) to High(K) do
    if Ord(K) = CurrentSort then
      Add(ckSort, Ord(K), SongSortingCaption, 0, true)
    else
      Add(ckSort, Ord(K), Language.Translate('SONG_SORT_' + SORT_KEYS[K]), 0, false);

  Row(2, 'SONG_SORT_GENRE');
  for F := Low(F) to High(F) do
    if FamilySongs[F] > 0 then
      Add(ckFamily, Ord(F), FamilyCaption(F), FamilySongs[F], F in CatSongs.Choice.Families);

  Row(3, 'SONG_FILTER_DECADES');
  for I := 1 to 32 do
    if DecadeSongs[I mod 32] > 0 then
      Add(ckDecade, I mod 32, DecadeCaption(I mod 32), DecadeSongs[I mod 32], I mod 32 in CatSongs.Choice.Decades);

  Row(4, 'SONG_SORT_DIFFICULTY');
  for I := 1 to MAX_STARS do
    Add(ckStars, I, '', StarSongs[I], I in CatSongs.Choice.Stars);
  if StarSongs[0] > 0 then
    Add(ckStars, 0, Language.Translate('SONG_FILTER_NOT_RATED'), StarSongs[0], 0 in CatSongs.Choice.Stars);

  Row(5, 'SONG_SORT_ARTIST');
  // the list has more space for many
  for I := 0 to Min(3, High(CatSongs.Choice.Artists)) do
    Add(ckArtist, I, CatSongs.Choice.Artists[I], 0, true);
  Add(ckMoreArtists, 0, Language.Translate('SONG_FILTER_ARTISTS'), 0, false);
  if CatSongs.Choice.Active or (Trim(CatSongs.SearchText) <> '') then
    Add(ckClear, 0, Language.Translate('SONG_FILTER_CLEAR'), 0, false);

  SetLength(Chips, N);
  BoxH := Y + LINE_H + 44 - BOX_Y;
  Focus := EnsureRange(Focus, 0, N - 1);
end;

{ changes }

procedure TSongFilterPanel.Open;
var
  I: integer;
begin
  // a playlist or a category: start with all songs
  if CatSongs.CatNumShow <> -2 then
  begin
    CatSongs.Choice.Clear;
    CatSongs.SearchText := '';
  end;
  CountSongs;
  InArtists := false;
  Resorted := false;
  FadeIn := 0;
  Artist := 0;
  TopRow := 0;
  Focus := 0;
  Build;
  for I := 0 to High(Chips) do
    if (Chips[I].Kind = ckSort) and (Chips[I].Chosen or (Focus = 0)) then
      Focus := I;
  fVisible := true;
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSongFilterPanel.Cancel;
begin
  fVisible := false;
  InArtists := false;
end;

procedure TSongFilterPanel.Close;
begin
  // nothing would be left to sing
  if CatSongs.VisibleSongs = 0 then
  begin
    CatSongs.Choice.Clear;
    CatSongs.SearchText := '';
    ScreenSong.ApplySongChoice(false);
  end;
  Cancel;
  AudioPlayback.PlaySound(SoundLib.Back);
  // the categories are other ones now
  if Resorted and (Ini.Tabs = 1) then
  begin
    ScreenSong.SelectFirst := true;
    RequestSongReload;
  end;
end;

procedure TSongFilterPanel.ClearChoice;
begin
  if not CatSongs.Choice.Active and (Trim(CatSongs.SearchText) = '') then
    Exit;
  CatSongs.Choice.Clear;
  CatSongs.SearchText := '';
  ScreenSong.ApplySongChoice(false);
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSongFilterPanel.Press(Index: integer);
var
  F: TGenreFamily;
  V: integer;
begin
  if (Index < 0) or (Index > High(Chips)) then
    Exit;
  Focus := Index;
  V := Chips[Index].Value;
  case Chips[Index].Kind of
    ckSearch:
      begin
        Close;
        ScreenSong.OpenSearch;
        Exit;
      end;
    ckSort:
      begin
        if V = CurrentSort then
        begin
          if TSortingType(Ini.Sorting) = sYearReversed then
          begin
            Ini.Sorting := Ord(sYear);
            Ini.SortReversed := not Ini.SortReversed;
          end;
          Ini.SortReversed := not Ini.SortReversed;
        end
        else
        begin
          Ini.SortReversed := false;
          case TSortKind(V) of
            skArtist:     Ini.Sorting := Ord(sArtist);
            skTitle:      Ini.Sorting := Ord(sTitle);
            skYear:       Ini.Sorting := Ord(sYear);
            skGenre:      Ini.Sorting := Ord(sGenre);
            skDifficulty: Ini.Sorting := Ord(sDifficulty);
          end;
        end;
        Ini.SaveSorting;
        Resorted := true;
        ScreenSong.ApplySongChoice(true);
      end;
    ckFamily:
      begin
        F := TGenreFamily(V);
        if F in CatSongs.Choice.Families then
          Exclude(CatSongs.Choice.Families, F)
        else
          Include(CatSongs.Choice.Families, F);
      end;
    ckDecade:
      if V in CatSongs.Choice.Decades then
        Exclude(CatSongs.Choice.Decades, V)
      else
        Include(CatSongs.Choice.Decades, V);
    ckStars:
      if V in CatSongs.Choice.Stars then
        Exclude(CatSongs.Choice.Stars, V)
      else
        Include(CatSongs.Choice.Stars, V);
    ckArtist:
      if V <= High(CatSongs.Choice.Artists) then
        CatSongs.Choice.ToggleArtist(CatSongs.Choice.Artists[V]);
    ckMoreArtists:
      begin
        InArtists := true;
        SelectArtist(Artist);
        AudioPlayback.PlaySound(SoundLib.Change);
        Exit;
      end;
    ckClear:
      begin
        ClearChoice;
        Exit;
      end;
  end;
  if Chips[Index].Kind <> ckSort then
    ScreenSong.ApplySongChoice(false);
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSongFilterPanel.PressArtist;
begin
  if (Artist < 0) or (Artist > High(Artists)) then
    Exit;
  CatSongs.Choice.ToggleArtist(Artists[Artist]);
  ScreenSong.ApplySongChoice(false);
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSongFilterPanel.SelectArtist(Index: integer);
var
  Row: integer;
begin
  Artist := EnsureRange(Index, 0, Max(0, High(Artists)));
  Row := Artist div ARTIST_COLS;
  TopRow := EnsureRange(TopRow, Row - ARTIST_ROWS + 1, Row);
end;

{ input }

// to the nearest chip of the next line
procedure TSongFilterPanel.MoveVertical(Direction: integer);
var
  I, Best: integer;
  Middle, D, BestD: single;
begin
  Middle := Chips[Focus].X + Chips[Focus].W / 2;
  Best := -1;
  BestD := 0;
  for I := 0 to High(Chips) do
  begin
    if (Chips[I].Y - Chips[Focus].Y) * Direction < 1 then
      Continue;
    D := Abs(Chips[I].Y - Chips[Focus].Y) * 1000 + Max(0, Abs(Chips[I].X + Chips[I].W / 2 - Middle) - Chips[I].W / 2);
    if (Best < 0) or (D < BestD) then
    begin
      Best := I;
      BestD := D;
    end;
  end;
  if Best >= 0 then
    Focus := Best;
end;

function TSongFilterPanel.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean;
var
  I: integer;
  Letter: UTF8String;
begin
  Result := true;
  if not PressedDown then
    Exit;
  Build;

  if InArtists then
  begin
    case PressedKey of
      SDLK_ESCAPE, SDLK_BACKSPACE, SDLK_F14:
        begin
          InArtists := false;
          AudioPlayback.PlaySound(SoundLib.Back);
        end;
      SDLK_RETURN:   PressArtist;
      SDLK_LEFT:     SelectArtist(Artist - 1);
      SDLK_RIGHT:    SelectArtist(Artist + 1);
      SDLK_UP:       if Artist >= ARTIST_COLS then SelectArtist(Artist - ARTIST_COLS);
      SDLK_DOWN:
        if Artist div ARTIST_COLS < High(Artists) div ARTIST_COLS then
          SelectArtist(Artist + ARTIST_COLS);
      SDLK_PAGEUP:   SelectArtist(Artist - ARTIST_COLS * ARTIST_ROWS);
      SDLK_PAGEDOWN: SelectArtist(Artist + ARTIST_COLS * ARTIST_ROWS);
      SDLK_HOME:     SelectArtist(0);
      SDLK_END:      SelectArtist(High(Artists));
      else
        // the next artist with this letter
        if PressedKey in [SDLK_0..SDLK_9, SDLK_A..SDLK_Z] then
        begin
          Letter := UTF8UpperCase(Chr(PressedKey));
          for I := 1 to Length(Artists) do
            if UTF8UpperCase(UTF8Copy(Artists[(Artist + I) mod Length(Artists)], 1, 1)) = Letter then
            begin
              SelectArtist((Artist + I) mod Length(Artists));
              Break;
            end;
        end;
    end;
    Exit;
  end;

  case PressedKey of
    SDLK_ESCAPE, SDLK_BACKSPACE, SDLK_L, SDLK_F14:
      Close;
    SDLK_RETURN, SDLK_SPACE:
      Press(Focus);
    SDLK_LEFT:
      Focus := Max(0, Focus - 1);
    SDLK_RIGHT:
      Focus := Min(High(Chips), Focus + 1);
    SDLK_UP:
      MoveVertical(-1);
    SDLK_DOWN:
      MoveVertical(1);
    SDLK_DELETE, SDLK_R: // X of a controller is R
      ClearChoice;
    SDLK_J:
      Press(0);
  end;
end;

function TSongFilterPanel.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
var
  I, Wheel: integer;
  RX, RY, RW: single;
begin
  Result := true;
  Build;
  if BtnDown and (MouseButton = SDL_BUTTON_RIGHT) then
  begin
    ParseInput(SDLK_ESCAPE, 0, true);
    Exit;
  end;
  if BtnDown and ((MouseButton = SDL_BUTTON_WHEELDOWN) or (MouseButton = SDL_BUTTON_WHEELUP)) then
  begin
    Wheel := IfThen(MouseButton = SDL_BUTTON_WHEELDOWN, 2, -2);
    if InArtists then
      TopRow := EnsureRange(TopRow + Wheel, 0, Max(0, High(Artists) div ARTIST_COLS - ARTIST_ROWS + 1));
    Exit;
  end;
  if BtnDown and (MouseButton <> SDL_BUTTON_LEFT) then
    Exit;

  if InArtists then
  begin
    for I := TopRow * ARTIST_COLS to Min(High(Artists), (TopRow + ARTIST_ROWS) * ARTIST_COLS - 1) do
    begin
      ArtistRect(I, RX, RY, RW);
      if (X >= RX) and (X < RX + RW) and (Y >= RY) and (Y < RY + CHIP_H) then
      begin
        Artist := I;
        if BtnDown then
          PressArtist;
        Exit;
      end;
    end;
  end
  else
    for I := 0 to High(Chips) do
      if (X >= Chips[I].X) and (X < Chips[I].X + Chips[I].W) and (Y >= Chips[I].Y) and (Y < Chips[I].Y + CHIP_H) then
      begin
        Focus := I;
        if BtnDown then
          Press(I);
        Exit;
      end;

  if BtnDown and ((X < BOX_X) or (X > BOX_X + BOX_W) or (Y < BOX_Y) or (Y > BOX_Y + BoxH)) then
    ParseInput(SDLK_ESCAPE, 0, true);
end;

{ drawing }

procedure TSongFilterPanel.ArtistRect(I: integer; out X, Y, W: single);
begin
  W := (BOX_W - 2 * PAD - (ARTIST_COLS - 1) * 8) / ARTIST_COLS;
  X := BOX_X + PAD + (I mod ARTIST_COLS) * (W + 8);
  Y := ARTIST_Y + (I div ARTIST_COLS - TopRow) * 33;
end;

procedure TSongFilterPanel.DrawChips;
var
  I, J: integer;
  F, X, TW: single;
  Back, Fore: TRGB;
begin
  for I := 0 to High(Labels) do
    StageText(BOX_X + PAD, Labels[I].Y + 4.5, 16, Language.Translate(Labels[I].Caption), STAGE_MUTED, FadeIn, taLeft, true,
        LABEL_W - 8);
  for I := 0 to High(Chips) do
    with Chips[I] do
    begin
      F := Ord(I = Focus);
      Back := STAGE_PANEL;
      Fore := STAGE_TEXT;
      if Chosen then
      begin
        Back := STAGE_CORAL;
        Fore := STAGE_WHITE;
      end;
      StageButton(X, Y, W, CHIP_H, Back, FadeIn, F);
      if (Kind = ckStars) and (Value > 0) then
      begin
        for J := 0 to Value - 1 do
          if Chosen then
            StageStar(X + StageW(17 + J * 13), Y + CHIP_H / 2, 6, STAGE_WHITE, FadeIn)
          else
            StageStar(X + StageW(17 + J * 13), Y + CHIP_H / 2, 6, STAGE_AMBER, FadeIn);
      end
      else
      begin
        TW := W - StageW(18);
        if Count > 0 then
          TW := TW - StageW(6) - StageTextWidth(12, IntToStr(Count));
        StageText(X + StageW(10), Y + 4.5, 15, Caption, Fore, FadeIn, taLeft, true, TW);
      end;
      if Count > 0 then
        StageText(X + W - StageW(10), Y + 7, 12, IntToStr(Count), StageMix(STAGE_MUTED, Fore, Ord(Chosen)), FadeIn, taRight);
    end;
end;

procedure TSongFilterPanel.DrawArtists;
var
  I: integer;
  X, Y, W: single;
  Back: TRGB;
begin
  for I := TopRow * ARTIST_COLS to Min(High(Artists), (TopRow + ARTIST_ROWS) * ARTIST_COLS - 1) do
  begin
    ArtistRect(I, X, Y, W);
    Back := STAGE_PANEL;
    if CatSongs.Choice.HasArtist(Artists[I]) then
      Back := STAGE_CORAL;
    StageButton(X, Y, W, CHIP_H, Back, FadeIn, Ord(I = Artist));
    StageText(X + StageW(10), Y + 4.5, 15, Artists[I], STAGE_TEXT, FadeIn, taLeft, true, W - StageW(44));
    StageText(X + W - StageW(10), Y + 7, 12, IntToStr(ArtistSongs[I]), STAGE_MUTED, FadeIn, taRight);
  end;
  if TopRow > 0 then
    StageArrow(BOX_X + BOX_W - PAD - StageW(6), BOX_Y + 51, 5, 2, STAGE_TEXT, FadeIn);
  if High(Artists) div ARTIST_COLS >= TopRow + ARTIST_ROWS then
    StageArrow(BOX_X + BOX_W - PAD - StageW(24), BOX_Y + 51, 5, 3, STAGE_TEXT, FadeIn);
end;

procedure TSongFilterPanel.Draw;
var
  H, HX: single;
  I, All, Shown: integer;
  S: UTF8String;
  Col: TRGB;

  procedure Hint(const Key, Pad_, Caption: string);
  begin
    HX := HX + StageHint(HX, BOX_Y + H - 31, Key, Pad_, Language.Translate(Caption), FadeIn);
  end;

begin
  Build;
  Renderer.ClearFrameBuffer(CLEAR_DEPTH);
  Renderer.Blend := true;
  FadeIn := Approach(FadeIn, 1, 14);
  H := BoxH;
  if InArtists then
    H := ARTIST_Y - BOX_Y + 33 * ARTIST_ROWS + 42;

  StageRect(0, 0, 800, 600, 0, STAGE_INK, 0.55 * FadeIn);
  StageShadow(BOX_X, BOX_Y + 8, BOX_W, H, 50, STAGE_BLACK, 0.6 * FadeIn);
  StageRect(BOX_X, BOX_Y, BOX_W, H, 16, STAGE_INK2, FadeIn);
  if InArtists then
    S := Language.Translate('SONG_FILTER_ARTISTS')
  else
    S := Language.Translate('SONG_FILTER_TITLE');
  StageText(BOX_X + PAD, BOX_Y + 13, 28, S, STAGE_TEXT, FadeIn, taLeft, true, 360);

  All := 0;
  Shown := 0;
  for I := 0 to High(CatSongs.Song) do
    if not CatSongs.Song[I].Main then
    begin
      Inc(All);
      if CatSongs.Song[I].Visible then
        Inc(Shown);
    end;
  if CatSongs.CatNumShow = -1 then
    Shown := All;
  Col := STAGE_MUTED;
  if Shown = 0 then
    Col := STAGE_CORAL;
  StageText(BOX_X + BOX_W - PAD, BOX_Y + 20, 18, Format(Language.Translate('SONG_FILTER_COUNT'), [Shown, All]), Col, FadeIn,
      taRight, true, 220);

  if InArtists then
    DrawArtists
  else
    DrawChips;

  HX := BOX_X + PAD;
  Hint('Enter', 'A', 'SONG_FILTER_CHOOSE');
  if InArtists then
  begin
    if not StageInputIsPad then
      Hint('A-Z', '', 'SONG_FILTER_LETTER');
    Hint('Esc', 'B', 'SING_LEGEND_ESC');
  end
  else
  begin
    if CatSongs.Choice.Active or (Trim(CatSongs.SearchText) <> '') then
      Hint('Del', 'X', 'SONG_FILTER_CLEAR');
    Hint('Esc', 'B', 'SONG_SINGERS_DONE');
  end;
end;

end.
