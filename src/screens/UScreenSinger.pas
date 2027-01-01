// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * The page of one singer, opened from the leaderboard: statistics, best songs and
 * progress. Two names of the same person can be joined here.
 *}
unit UScreenSinger;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  URanking,
  USongTraits;

type
  TSingerPage = class
    private
      fVisible: boolean;
      FadeIn:   single;
      Time:     single; // since it was opened, the numbers and bars grow
      Name:     UTF8String;
      Level:    integer;
      Stats:    TSingerStats;
      Titles:   array of UTF8String; // of the best songs
      HasGenre:    boolean;
      Genre:       TGenreFamily;
      GenreScore:  integer;
      // joining names
      Choosing: boolean;
      Asking:   boolean;
      Others:   array of UTF8String;
      Selected: integer;
      TopRow:   integer;
      Error:    UTF8String;
      procedure FindGenre;
      procedure OpenNames(const Names: TRankNames);
      procedure SelectName(Index: integer);
      procedure NameRect(I: integer; out X, Y, W, H: single);
      procedure ButtonRect(out X, Y, W, H: single);
      procedure DrawNames;
      procedure DrawStats;
    public
      JoinedTo: UTF8String; // not empty: the scores now belong to this name
      procedure Open(const Rows: TScoreRows; const Names: TRankNames; Person, NewLevel: integer);
      procedure Close;
      procedure ParseInput(PressedKey: cardinal; const Names: TRankNames);
      procedure ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer; const Names: TRankNames);
      procedure Draw;
      property  Visible: boolean read fVisible;
      property  Busy: boolean read Choosing; // the arrows select a name
  end;

implementation

uses
  sdl2,
  DateUtils,
  Math,
  SysUtils,
  UCommon,
  UDataBase,
  UIni,
  ULanguage,
  UMusic,
  UScreenSongBoard,
  UScreenSongSingers,
  USingers,
  USongs,
  UStage,
  UUnicodeUtils;

const
  X1 = BOARD_X + BOARD_PAD;
  W1 = 280;
  W2 = 270;
  X2 = BOARD_X + BOARD_W - BOARD_PAD - W2;
  TILES_Y = BOARD_Y + 88;
  BODY_Y  = BOARD_Y + 158;
  BEST_SONGS   = 6;
  MAX_EVENINGS = 8;
  GENRE_SONGS  = 3; // less are only luck
  COLS = 3;
  ROWS = 8;
  ROW_H = 38;

procedure TSingerPage.FindGenre;
var
  I, J, Value: integer;
  Artist, Title: UTF8String;
  Sum:   array[TGenreFamily] of int64;
  Count: array[TGenreFamily] of integer;
  F: TGenreFamily;
begin
  for F := Low(F) to High(F) do
  begin
    Sum[F] := 0;
    Count[F] := 0;
  end;
  SetLength(Titles, 0);
  SetLength(Titles, Length(Stats.Songs));
  for I := 0 to High(Stats.Songs) do
  begin
    DataBase.ScoreSongName(Stats.Songs[I].Song, Artist, Title);
    Titles[I] := Title;
    for J := 0 to High(CatSongs.Song) do
      if not CatSongs.Song[J].Main and (CatSongs.Song[J].Title = Title) and (CatSongs.Song[J].Artist = Artist) then
      begin
        F := CatSongs.Song[J].GenreFamily;
        Sum[F] := Sum[F] + Stats.Songs[I].Score;
        Inc(Count[F]);
        Break;
      end;
  end;
  HasGenre := false;
  GenreScore := 0;
  for F := Low(F) to High(F) do
    if not (F in [gfOther, gfNone]) and (Count[F] >= GENRE_SONGS) then
    begin
      Value := Round(Sum[F] / Count[F]);
      if Value > GenreScore then
      begin
        HasGenre := true;
        Genre := F;
        GenreScore := Value;
      end;
    end;
end;

procedure TSingerPage.Open(const Rows: TScoreRows; const Names: TRankNames; Person, NewLevel: integer);
begin
  Name := Names[Person];
  Level := NewLevel;
  Stats := RankSinger(Rows, Names, Person, Level);
  FindGenre;
  JoinedTo := '';
  Error := '';
  Choosing := false;
  Asking := false;
  if not fVisible then
    FadeIn := 0;
  Time := 0;
  fVisible := true;
end;

procedure TSingerPage.Close;
begin
  fVisible := false;
end;

{ joining names }

procedure TSingerPage.OpenNames(const Names: TRankNames);
var
  I: integer;

  procedure Add(const S: UTF8String);
  var
    J, K: integer;
  begin
    if IsPlaceholderName(S) or (UTF8CompareText(S, Name) = 0) then
      Exit;
    for J := 0 to High(Others) do
      if UTF8CompareText(Others[J], S) = 0 then
        Exit;
    K := Length(Others);
    SetLength(Others, K + 1);
    while (K > 0) and (UTF8CompareText(S, Others[K - 1]) < 0) do
    begin
      Others[K] := Others[K - 1];
      Dec(K);
    end;
    Others[K] := S;
  end;

begin
  SetLength(Others, 0);
  for I := 0 to High(Names) do
    Add(Names[I]);
  for I := 0 to SingerCount - 1 do
    Add(SingerAt(I).Name);
  Choosing := true;
  Asking := false;
  Error := '';
  TopRow := 0;
  Selected := 0;
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSingerPage.SelectName(Index: integer);
begin
  if (Index < 0) or (Index > High(Others)) then
    Exit;
  Selected := Index;
  Asking := false;
  TopRow := EnsureRange(TopRow, Selected div COLS - ROWS + 1, Selected div COLS);
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSingerPage.ParseInput(PressedKey: cardinal; const Names: TRankNames);
begin
  if Choosing then
  begin
    case PressedKey of
      SDLK_ESCAPE, SDLK_BACKSPACE:
        begin
          if Asking then
            Asking := false
          else
            Choosing := false;
          AudioPlayback.PlaySound(SoundLib.Back);
        end;
      SDLK_LEFT:  SelectName(Selected - 1);
      SDLK_RIGHT: SelectName(Selected + 1);
      SDLK_UP:    SelectName(Selected - COLS);
      SDLK_DOWN:  SelectName(Selected + COLS);
      SDLK_RETURN:
        if Others <> nil then
          if not Asking then
          begin
            Asking := true;
            AudioPlayback.PlaySound(SoundLib.Change);
          end
          else if DataBase.JoinPlayers(Name, Others[Selected]) then
          begin
            JoinedTo := Others[Selected];
            AudioPlayback.PlaySound(SoundLib.Start);
          end
          else
          begin
            Asking := false;
            Error := Language.Translate('SINGER_JOIN_FAILED');
          end;
    end;
    Exit;
  end;
  case PressedKey of
    SDLK_ESCAPE, SDLK_BACKSPACE:
      begin
        Close;
        AudioPlayback.PlaySound(SoundLib.Back);
      end;
    SDLK_RETURN: OpenNames(Names);
  end;
end;

procedure TSingerPage.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer; const Names: TRankNames);
var
  I: integer;
  RX, RY, RW, RH: single;
begin
  if not BtnDown then
    Exit;
  if MouseButton = SDL_BUTTON_RIGHT then
    ParseInput(SDLK_ESCAPE, Names)
  else if (MouseButton = SDL_BUTTON_WHEELUP) and Choosing then
    ParseInput(SDLK_UP, Names)
  else if (MouseButton = SDL_BUTTON_WHEELDOWN) and Choosing then
    ParseInput(SDLK_DOWN, Names);
  if MouseButton <> SDL_BUTTON_LEFT then
    Exit;
  if not Choosing then
  begin
    ButtonRect(RX, RY, RW, RH);
    if InBox(X, Y, RX, RY, RW, RH) then
      OpenNames(Names)
    else if not InBox(X, Y, BOARD_X, BOARD_Y, BOARD_W, BOARD_H) then
      ParseInput(SDLK_ESCAPE, Names);
    Exit;
  end;
  for I := TopRow * COLS to Min(High(Others), (TopRow + ROWS) * COLS - 1) do
  begin
    NameRect(I, RX, RY, RW, RH);
    if InBox(X, Y, RX, RY, RW, RH) then
    begin
      if I <> Selected then
        SelectName(I);
      ParseInput(SDLK_RETURN, Names);
      Exit;
    end;
  end;
  if not InBox(X, Y, BOARD_X, BOARD_Y, BOARD_W, BOARD_H) then
    ParseInput(SDLK_ESCAPE, Names);
end;

{ drawing }

procedure TSingerPage.NameRect(I: integer; out X, Y, W, H: single);
begin
  W := (BOARD_W - 2 * BOARD_PAD - (COLS - 1) * 8) / COLS;
  X := X1 + (I mod COLS) * (W + 8);
  Y := BOARD_Y + 134 + (I div COLS - TopRow) * ROW_H;
  H := ROW_H - 6;
end;

procedure TSingerPage.ButtonRect(out X, Y, W, H: single);
begin
  X := X1;
  Y := BOARD_Y + 430;
  W := 240;
  H := 32;
end;

procedure TSingerPage.DrawNames;
var
  I: integer;
  X, Y, W, H: single;
  S: UTF8String;
  Col: TRGB;
begin
  if Asking then
    StageText(X1, BOARD_Y + 94, 18, Format(Language.Translate('SINGER_JOIN_SURE'), [Name, Others[Selected]]), STAGE_AMBER,
        FadeIn, taLeft, true, BOARD_W - 2 * BOARD_PAD)
  else if Error <> '' then
    StageText(X1, BOARD_Y + 94, 18, Error, STAGE_CORAL, FadeIn, taLeft, true, BOARD_W - 2 * BOARD_PAD)
  else
  begin
    S := 'SINGER_JOIN_WHO';
    if Others = nil then
      S := 'SINGER_JOIN_NOBODY';
    StageText(X1, BOARD_Y + 94, 18, Format(Language.Translate(S), [Name]), STAGE_TEXT, FadeIn, taLeft, false,
        BOARD_W - 2 * BOARD_PAD - StageW(40));
  end;
  if TopRow > 0 then
    StageArrow(BOARD_X + BOARD_W - BOARD_PAD - StageW(24), BOARD_Y + 120, 5, 2, STAGE_TEXT, FadeIn);
  if Length(Others) > (TopRow + ROWS) * COLS then
    StageArrow(BOARD_X + BOARD_W - BOARD_PAD - StageW(8), BOARD_Y + 120, 5, 3, STAGE_TEXT, FadeIn);
  for I := TopRow * COLS to Min(High(Others), (TopRow + ROWS) * COLS - 1) do
  begin
    NameRect(I, X, Y, W, H);
    Col := STAGE_PANEL;
    if I = Selected then
      Col := STAGE_CORAL;
    StageButton(X, Y, W, H, Col, FadeIn, Ord(I = Selected));
    DrawSingerAvatar(SingerOf(Others[I]), STAGE_LINE, X + StageW(5), Y + 4, 24, FadeIn);
    StageText(X + StageW(36), Y + 7, 16, Others[I], STAGE_WHITE, FadeIn, taLeft, true, W - StageW(42));
  end;
end;

procedure TSingerPage.DrawStats;
var
  I, N, First, Lowest, Highest: integer;
  X, Y, W, H, BH, Grow: single;
  S: UTF8String;
  Col: TRGB;

  procedure Tile(Index: integer; const Value, Caption: UTF8String; const Color: TRGB);
  const
    GAP = 8;
  begin
    W := (BOARD_W - 2 * BOARD_PAD - 3 * GAP) / 4;
    X := X1 + Index * (W + GAP);
    StageRect(X, TILES_Y, W, 54, 10, STAGE_PANEL, FadeIn);
    StageText(X + W / 2, TILES_Y + 6, 24, Value, Color, FadeIn, taCenter, true, W - 10);
    StageText(X + W / 2, TILES_Y + 34, 13, Caption, STAGE_MUTED, FadeIn, taCenter, false, W - 10);
  end;

  procedure Hit(const Caption: string; Value: integer; const Color: TRGB);
  begin
    if Value < 0 then
      Exit;
    StageText(X2, Y, 14, Language.Translate(Caption), STAGE_TEXT, FadeIn, taLeft, false, 96);
    StageRect(X2 + 100, Y + 5, W2 - 145, 9, 4.5, STAGE_PANEL, FadeIn);
    if Value > 0 then
      StageRect(X2 + 100, Y + 5, Max(7, (W2 - 145) * Min(100, Value) / 100 * Grow), 9, 4.5, Color, FadeIn);
    StageText(X2 + W2, Y, 15, IntToStr(Value) + '%', STAGE_TEXT, FadeIn, taRight, true);
    Y := Y + 21;
  end;

begin
  Grow := EaseOut(Time * 1.8);
  if Stats.Times = 0 then
  begin
    StageText(X1, TILES_Y + 8, 18, Format(Language.Translate('BOARD_LEVEL_EMPTY'), [IDifficultyTranslated[Level]]), STAGE_TEXT, FadeIn);
    Exit;
  end;

  if Stats.Place > 0 then
    Tile(0, IntToStr(Stats.Average), Format(Language.Translate('SINGER_PLACE'), [Stats.Place]), STAGE_AMBER)
  else
    Tile(0, Format(Language.Translate('BOARD_SONGS_OF'), [Length(Stats.Songs), ALL_SONGS]), Language.Translate('SINGER_NO_PLACE'), STAGE_MUTED);
  Tile(1, IntToStr(Stats.Songs[0].Score), Language.Translate('SINGER_BEST'), STAGE_TEXT);
  Tile(2, IntToStr(Stats.TopPlaces), Language.Translate('SINGER_TOP'), STAGE_TEXT);
  Tile(3, IntToStr(Stats.FirstPlaces), Format(Language.Translate('SINGER_FIRSTS'), [Stats.Shared]), STAGE_TEXT);

  // best songs
  Y := BODY_Y;
  StageText(X1, Y, 15, Language.Translate('SINGER_BEST_SONGS'), STAGE_MUTED, FadeIn, taLeft, true, W1);
  Y := Y + 24;
  for I := 0 to Min(BEST_SONGS, Length(Stats.Songs)) - 1 do
  begin
    DrawPlace(Stats.Songs[I].Place, X1 + StageW(10), Y + 9, 8.5, FadeIn);
    StageText(X1 + StageW(26), Y, 16, Titles[I], STAGE_TEXT, FadeIn, taLeft, false, W1 - StageW(26) - 52);
    StageText(X1 + W1, Y, 16, IntToStr(Stats.Songs[I].Score), STAGE_TEXT, FadeIn, taRight, true);
    Y := Y + 25;
  end;

  // strongest genre
  Y := BODY_Y + 192;
  StageText(X1, Y, 15, Language.Translate('SINGER_GENRE'), STAGE_MUTED, FadeIn, taLeft, true, W1);
  if HasGenre then
    StageText(X1, Y + 20, 20, Format(Language.Translate('SINGER_GENRE_VALUE'), [Language.Translate('SONG_GENRE_' + GENRE_KEYS[Genre]), GenreScore]),
        STAGE_TEXT, FadeIn, taLeft, true, W1)
  else
    StageText(X1, Y + 21, 15, Language.Translate('SINGER_GENRE_NONE'), STAGE_TEXT, FadeIn, taLeft, false, W1);

  // one bar for each evening
  Y := BODY_Y;
  StageText(X2, Y, 15, Language.Translate('SINGER_PROGRESS'), STAGE_MUTED, FadeIn, taLeft, true, W2);
  N := Min(MAX_EVENINGS, Length(Stats.Evenings));
  First := Length(Stats.Evenings) - N;
  Lowest := MaxInt;
  Highest := 0;
  for I := First to High(Stats.Evenings) do
  begin
    Lowest := Min(Lowest, Stats.Evenings[I].Score);
    Highest := Max(Highest, Stats.Evenings[I].Score);
  end;
  // the differences shall be visible, but not look bigger than they are
  Lowest := Max(0, Min(Lowest - 1000, Highest div 2));
  H := 100;
  W := W2 / Max(4, N);
  for I := First to High(Stats.Evenings) do
  begin
    X := X2 + (I - First) * W;
    BH := Max(5, H * (Stats.Evenings[I].Score - Lowest) / Max(1, Highest - Lowest) * Grow);
    Col := STAGE_LINE;
    if I = High(Stats.Evenings) then
      Col := STAGE_TEAL;
    StageRect(X + 3, Y + 42 + H - BH, W - 6, BH, 4, Col, FadeIn);
    StageText(X + W / 2, Y + 42 + H - BH - 17, 13, IntToStr(Stats.Evenings[I].Score), STAGE_TEXT, FadeIn, taCenter, true, W);
    S := FormatDateTime('d mmm', UnixToDateTime(Stats.Evenings[I].Date));
    StageText(X + W / 2, Y + 45 + H, 12, S, STAGE_MUTED, FadeIn, taCenter, false, W);
  end;
  if N = 0 then
    StageText(X2, Y + 24, 15, Language.Translate('SINGER_NO_DATES'), STAGE_TEXT, FadeIn, taLeft, false, W2);

  // what was hit
  Y := BODY_Y + 192;
  StageText(X2, Y, 15, Language.Translate('SINGER_HITS'), STAGE_MUTED, FadeIn, taLeft, true, W2);
  Y := Y + 21;
  if (Stats.Notes < 0) and (Stats.Golden < 0) and (Stats.Lines < 0) then
    StageText(X2, Y, 15, Language.Translate('SINGER_HITS_NONE'), STAGE_TEXT, FadeIn, taLeft, false, W2);
  Hit('SING_NOTES', Stats.Notes, STAGE_CORAL);
  Hit('SING_GOLDEN_NOTES', Stats.Golden, STAGE_AMBER);
  Hit('SINGER_LINES', Stats.Lines, STAGE_TEAL);
end;

procedure TSingerPage.Draw;
var
  X, Y, W, H: single;
  S: UTF8String;
begin
  FadeIn := Approach(FadeIn, 1, 14);
  Time := Time + StageDelta;
  DrawSingerAvatar(SingerOf(Name), STAGE_LINE, X1, BOARD_Y + 18, 56, FadeIn);
  X := X1 + StageW(70);
  StageText(X, BOARD_Y + 18, 30, Name, STAGE_TEXT, FadeIn, taLeft, true, 330);
  if Stats.Times > 0 then
  begin
    if Length(Stats.Songs) = 1 then
      S := Language.Translate('SINGER_ONE_SONG')
    else
      S := Format(Language.Translate('SINGER_SONGS'), [Length(Stats.Songs)]);
    if Stats.Since > 0 then
      S := S + Format(Language.Translate('SINGER_SINCE'), [FormatDateTime('d mmm yyyy', UnixToDateTime(Stats.Since))]);
    StageText(X, BOARD_Y + 53, 16, S, STAGE_MUTED, FadeIn, taLeft, false, 400);
  end;
  if Choosing then
    DrawNames
  else
  begin
    DrawStats;
    ButtonRect(X, Y, W, H);
    StageButton(X, Y, W, H, STAGE_PANEL, FadeIn, 0);
    StageText(X + W / 2, Y + 7, 16, Language.Translate('SINGER_JOIN'), STAGE_WHITE, FadeIn, taCenter, true, W - 12);
  end;

  X := X1;
  if Choosing then
  begin
    if Asking then
      S := 'SINGER_JOIN_YES'
    else
      S := 'SONG_FILTER_CHOOSE';
    if Others <> nil then
      X := X + StageHint(X, BOARD_Y + BOARD_H - 30, 'Enter', 'A', Language.Translate(S), FadeIn);
    StageHint(X, BOARD_Y + BOARD_H - 30, 'Esc', 'B', Language.Translate('SONG_SINGERS_CANCEL'), FadeIn);
    Exit;
  end;
  X := X + StageHint(X, BOARD_Y + BOARD_H - 30, '< >', '', Language.Translate('SINGER_HINT_OTHER'), FadeIn);
  X := X + StageHint(X, BOARD_Y + BOARD_H - 30, 'Enter', 'A', Language.Translate('SINGER_JOIN'), FadeIn);
  StageHint(X, BOARD_Y + BOARD_H - 30, 'Esc', 'B', Language.Translate('BOARD_TITLE'), FadeIn);
end;

end.
