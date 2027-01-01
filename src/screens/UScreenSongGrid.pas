// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * Song grid: the default presentation of the song screen.
 *
 * TScreenSong keeps the selection, the filters, the previews and all modes. This
 * unit lays out the visible songs as a smoothly scrolling grid of covers with a
 * panel for the selected song next to it.
 *}
unit UScreenSongGrid;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon,
  UMusic,
  URenderer,
  URanking,
  USong,
  UStage;

type
  TSongGrid = class
    private
      Visible:    array of integer; // indices into CatSongs.Song
      Count:      integer;
      Zoom:       array of single;  // 0: normal .. 1: selected, per song

      Cols:       integer;
      CoverW, CoverH, PitchX, PitchY: single;
      PanelX, PanelW: single;

      Scroll:     TSpring;
      ScrollTo:   single;
      FocusX, FocusY: TSpring;
      Selected:   integer; // position in Visible
      LastSong:   integer;
      LastCount:  integer;
      KeepScroll: boolean; // the mouse is used, do not move the covers below it
      Letter:     UTF8String;
      LetterAlpha: single;

      PanelSong:  integer;
      PanelIn:    single;
      BigAlpha:   single;
      VideoIn:    single;
      Glow:       TRGB;
      ScoreSong, ScoreLevel, ScoreSite: integer;
      ScoreTime:  double;
      Places:     TRankEntries; // best singers of this song
      OtherLevels: boolean;     // it has scores with another difficulty
      SortingX, ChoiceW: single; // where the header can be clicked
      Bars:       array[0..23] of single;

      function MaxScroll: single;
      procedure Layout;
      procedure Collect(Interaction: integer);
      procedure DrawHeader;
      procedure DrawCovers;
      procedure DrawScrollbar;
      procedure DrawPanel(const Video: IVideo; Previewing: boolean);
      procedure DrawSpectrum(X, Y, W, H, Alpha: single);
      procedure DrawQueue(X, Y, W: single; Lines: integer);
      procedure DrawHints;
      procedure DrawSingers;
      procedure DrawMessage;
    public
      First, Last: integer; // first and last visible song
      constructor Create;
      procedure Reset;
      // has to be called when the selection changed, before the next input is handled
      procedure Update(Interaction: integer);
      procedure Draw(const Video: IVideo; Previewing: boolean);
      function  SongAt(X, Y: single): integer; // -1: none
      procedure Wheel(Rows: integer);
      procedure SelectedByMouse;
      function  OnSingers(X, Y: integer): boolean;
      function  OnQueue(X, Y: integer): boolean;
      function  OnBoard(X, Y: integer): boolean;
      function  OnSorting(X, Y: integer): boolean;
      function  OnChoice(X, Y: integer): boolean;
      function  Columns: integer;
      function  VisibleRows: integer;
  end;

// instead of a cover
procedure DrawPlaceholder(X, Y, W, H: single; Song: TSong; Alpha: single);

implementation

uses
  Math,
  SysUtils,
  UCoverCache,
  UDLLManager,
  UGraphic,
  UIni,
  ULanguage,
  UNote,
  UParty,
  UPath,
  UPlaylist,
  UQueue,
  UScreenSongBoard,
  UScreenSong,
  UScreenSongFilter,
  USongTraits,
  USongs,
  UThemes,
  UUnicodeUtils;

const
  GRID_X  = 36;
  GRID_Y  = 82;
  GRID_H  = 468;
  COVER   = 111;
  CAPTION = 46;

constructor TSongGrid.Create;
begin
  inherited;
  Reset;
end;

procedure TSongGrid.Reset;
begin
  LastSong := -1;
  LastCount := -1;
  PanelSong := -1;
  ScoreSong := -1;
  KeepScroll := false;
  Glow := STAGE_CORAL;
  Layout;
end;

function TSongGrid.Columns: integer;
begin
  Result := Cols;
end;

function TSongGrid.VisibleRows: integer;
begin
  Result := Max(1, Trunc(GRID_H / PitchY));
end;

function TSongGrid.MaxScroll: single;
begin
  Result := Max(0, ((Count + Cols - 1) div Cols) * PitchY - GRID_H + 6);
end;

procedure TSongGrid.Layout;
var
  W, Gap: single;
begin
  PanelW := Min(StageW(290), 290);
  PanelX := 800 - GRID_X - PanelW;
  CoverH := COVER;
  CoverW := StageW(COVER);
  Gap := StageW(16);
  W := PanelX - StageW(44) - GRID_X;
  Cols := Max(2, Trunc((W + Gap) / (CoverW + Gap)));
  // very narrow windows
  if Cols * (CoverW + Gap) - Gap > W then
  begin
    CoverW := (W + Gap) / Cols - Gap;
    CoverH := CoverW / StageAspect;
  end;
  PitchX := (W - CoverW) / (Cols - 1);
  PitchY := CoverH + CAPTION;
end;

procedure TSongGrid.Collect(Interaction: integer);
var
  I: integer;
begin
  if Length(Visible) < Length(CatSongs.Song) then
    SetLength(Visible, Length(CatSongs.Song));
  if Length(Zoom) <> Length(CatSongs.Song) then
  begin
    SetLength(Zoom, Length(CatSongs.Song));
    for I := 0 to High(Zoom) do
      Zoom[I] := 0;
  end;
  Count := 0;
  Selected := 0;
  for I := 0 to High(CatSongs.Song) do
    if CatSongs.Song[I].Visible then
    begin
      if I = Interaction then
        Selected := Count;
      Visible[Count] := I;
      Inc(Count);
    end;
  First := 0;
  Last := 0;
  if Count > 0 then
  begin
    First := Visible[0];
    Last := Visible[Count - 1];
  end;
end;

procedure TSongGrid.Update(Interaction: integer);
var
  Row: integer;
  Top, X, Y: single;
  Changed: boolean;
begin
  Layout;
  Collect(Interaction);
  Row := Selected div Cols;
  Top := Row * PitchY;
  X := (Selected mod Cols) * PitchX;
  Y := Top;

  Changed := Count <> LastCount;
  if (Interaction <> LastSong) or Changed then
  begin
    if KeepScroll and not Changed then
      ScrollTo := EnsureRange(ScrollTo, Top + PitchY - GRID_H, Top)
    else
      // keep the selected row in the middle, so the next songs can be seen in both directions
      ScrollTo := Top - (GRID_H - PitchY) / 2;
    KeepScroll := false;
    if Changed or (LastSong < 0) then
    begin
      // another list of songs: do not fly through it
      Scroll.Jump(EnsureRange(ScrollTo, 0, MaxScroll));
      FocusX.Jump(X);
      FocusY.Jump(Y);
    end;
    LastSong := Interaction;
    LastCount := Count;
  end;
  ScrollTo := EnsureRange(ScrollTo, 0, MaxScroll);

  // far jumps (random song, first letter) start close to the target
  if Abs(Scroll.Value - ScrollTo) > 3 * GRID_H then
    Scroll.Value := ScrollTo + Sign(Scroll.Value - ScrollTo) * 3 * GRID_H;
  if Abs(FocusY.Value - Y) > 3 * GRID_H then
    FocusY.Value := Y + Sign(FocusY.Value - Y) * 3 * GRID_H;
  Scroll.Follow(ScrollTo, 13, StageDelta);
  FocusX.Follow(X, 26, StageDelta);
  FocusY.Follow(Y, 26, StageDelta);
end;

function TSongGrid.SongAt(X, Y: single): integer;
var
  Col, Index: integer;
  CY: single;
begin
  Result := -1;
  if (Y < GRID_Y - 8) or (Y > GRID_Y + GRID_H) or (X < GRID_X) then
    Exit;
  Col := Trunc((X - GRID_X) / PitchX);
  if (Col >= Cols) or (X - GRID_X - Col * PitchX > CoverW) then
    Exit;
  CY := Y - GRID_Y + Scroll.Value;
  if (CY < 0) or (Frac(CY / PitchY) * PitchY > CoverH + CAPTION - 8) then
    Exit;
  Index := Trunc(CY / PitchY) * Cols + Col;
  if Index < Count then
    Result := Visible[Index];
end;

procedure TSongGrid.Wheel(Rows: integer);
begin
  ScrollTo := EnsureRange(ScrollTo + Rows * PitchY * 0.75, 0, MaxScroll);
end;

procedure TSongGrid.SelectedByMouse;
begin
  KeepScroll := true;
end;

{ drawing }

function IsInitial(Sorting: TSortingType): boolean;
begin
  Result := Sorting in [sTitle, sArtist, sArtist2];
end;

procedure DrawPlaceholder(X, Y, W, H: single; Song: TSong; Alpha: single);
var
  Hue: single;
  A: TRGB;
begin
  // a color per artist, so songs without a cover can be told apart
  Hue := Frac((Length(Song.Artist) * 7 + Ord((Song.Artist + '?')[1]) * 13) * 0.0618);
  if Hue < 0.33 then
    A := StageMix(STAGE_CORAL, STAGE_INK, 0.45)
  else if Hue < 0.66 then
    A := StageMix(STAGE_TEAL, STAGE_INK, 0.55)
  else
    A := StageMix(STAGE_AMBER, STAGE_INK, 0.55);
  StageGradient(X, Y, W, H, H * 0.075, A, StageMix(A, STAGE_INK, 0.5), Alpha, Alpha);
  StageText(X + W / 2, Y + H * 0.28, H * 0.36, UTF8Copy(Song.Artist, 1, 1), STAGE_TEXT, 0.75 * Alpha, taCenter, true);
end;

procedure DrawCover(X, Y, W, H: single; Song: TSong; Alpha: single);
var
  Texture: TTexture;
  State: TCoverState;
  Average: TRGB;
begin
  Texture := nil;
  State := csFailed;
  if Song.Cover.IsSet then
    Texture := CoverCacheGet(Song.Path.Append(Song.Cover), COVER_SMALL, State, Average);
  if Texture <> nil then
    StageTexture(Texture, X, Y, W, H, Alpha)
  else if State = csFailed then
    DrawPlaceholder(X, Y, W, H, Song, Alpha)
  else
    StageRect(X, Y, W, H, H * 0.075, STAGE_PANEL, Alpha);
end;

function SongCount(N: integer): UTF8String;
begin
  if N = 1 then
    Result := '1 ' + Language.Translate('SING_SONG_IN_CAT')
  else
    Result := IntToStr(N) + ' ' + Language.Translate('SING_SONGS_IN_CAT');
end;

procedure TSongGrid.DrawCovers;
var
  I, Song, FirstRow, LastRow: integer;
  X, Y, Grow, GW, Fade, Target: single;
  Title, Sub: UTF8String;

  procedure DrawTile(Pos: integer);
  begin
    Song := Visible[Pos];
    X := GRID_X + (Pos mod Cols) * PitchX;
    Y := GRID_Y + (Pos div Cols) * PitchY - Scroll.Value;
    Grow := 5 * Zoom[Song];
    GW := StageW(Grow);
    StageShadow(X - GW, Y - Grow + 4, CoverW + 2 * GW, CoverH + 2 * Grow, 18, STAGE_BLACK, 0.45);
    DrawCover(X - GW, Y - Grow, CoverW + 2 * GW, CoverH + 2 * Grow, CatSongs.Song[Song], 1);

    if CatSongs.Song[Song].Main then
    begin
      Title := CatSongs.Song[Song].Artist;
      Sub := SongCount(CatSongs.Song[Song].CatNumber);
    end
    else
    begin
      Title := CatSongs.Song[Song].Title;
      Sub := CatSongs.Song[Song].Artist;
    end;
    Fade := 0.82 + 0.18 * Zoom[Song];
    StageText(X, Y + CoverH + 4 + Grow, 15, Title, STAGE_TEXT, Fade, taLeft, true, CoverW + StageW(6));
    StageText(X, Y + CoverH + 19 + Grow, 13, Sub, STAGE_MUTED, Fade, taLeft, false, CoverW + StageW(6));
  end;

begin
  FirstRow := Max(0, Trunc((Scroll.Value - 20) / PitchY));
  LastRow := Trunc((Scroll.Value + GRID_H + 10) / PitchY);

  for I := FirstRow * Cols to Min(Count, (LastRow + 1) * Cols) - 1 do
  begin
    Target := 0;
    if I = Selected then
      Target := 1;
    Zoom[Visible[I]] := Approach(Zoom[Visible[I]], Target, 15);
  end;

  StageClip(0, GRID_Y - 14, PanelX - StageW(8), GRID_H + 14);
  // the light of the selected cover is behind all covers
  X := GRID_X + FocusX.Value;
  Y := GRID_Y + FocusY.Value - Scroll.Value;
  StageShadow(X - StageW(8), Y - 8, CoverW + StageW(16), CoverH + 16, 70, Glow, 0.55 + 0.1 * Sin(StageTime * 2.4));
  for I := FirstRow * Cols to Min(Count, (LastRow + 1) * Cols) - 1 do
    if I <> Selected then
      DrawTile(I);
  if (Selected >= FirstRow * Cols) and (Selected < (LastRow + 1) * Cols) then
    DrawTile(Selected);
  // the frame glides from cover to cover
  X := GRID_X + FocusX.Value;
  Y := GRID_Y + FocusY.Value - Scroll.Value;
  StageOutline(X - StageW(8), Y - 8, CoverW + StageW(16), CoverH + 16, CoverH * 0.075 + 6, 3, STAGE_CORAL);
  StageClipOff;
end;

procedure TSongGrid.DrawScrollbar;
var
  X, H, Y, Target: single;
  Song: TSong;
begin
  if MaxScroll < 1 then
    Exit;
  X := PanelX - StageW(24);
  StageRect(X, GRID_Y, StageW(4), GRID_H, 2, STAGE_LINE, 0.45);
  H := Max(28, GRID_H * GRID_H / (MaxScroll + GRID_H));
  Y := GRID_Y + (GRID_H - H) * EnsureRange(Scroll.Value / MaxScroll, 0, 1);
  StageRect(X, Y, StageW(4), H, 2, STAGE_TEXT, 0.8);

  // first letter while moving fast through a sorted list
  Song := CatSongs.Song[Visible[Selected]];
  if IsInitial(TSortingType(Ini.Sorting)) and not Song.Main then
  begin
    if TSortingType(Ini.Sorting) = sTitle then
      Letter := UTF8UpperCase(UTF8Copy(Song.Title, 1, 1))
    else
      Letter := UTF8UpperCase(UTF8Copy(Song.Artist, 1, 1));
    Target := 0;
    if Abs(Scroll.Velocity) > 500 then
      Target := 1;
    if Target > LetterAlpha then
      LetterAlpha := Approach(LetterAlpha, Target, 14)
    else
      LetterAlpha := Approach(LetterAlpha, Target, 3.5);
    if LetterAlpha > 0.01 then
    begin
      StageRect(X - StageW(66), Y + H / 2 - 27, StageW(54), 54, 14, STAGE_CORAL, LetterAlpha);
      StageText(X - StageW(39), Y + H / 2 - 21, 36, Letter, STAGE_WHITE, LetterAlpha, taCenter, true);
    end;
  end;
end;

procedure TSongGrid.DrawHeader;
var
  S: UTF8String;
  X, W: single;
  I, J: integer;
begin
  S := Language.Translate('SING_SONG_SELECTION');
  ChoiceW := 0;
  if (CatSongs.CatNumShow = -2) and CatSongs.Choice.Active then
  begin
    // everything that is filtered, and how to get all songs back
    StageText(GRID_X, 15, 21, S, STAGE_MUTED, 1, taLeft, true, 300);
    S := SongChoiceCaption;
    // the sorting is to the right, its place is that of the last frame
    W := StageHint(0, 45, 'Esc', 'B', Language.Translate('SONG_FILTER_ALL'), 0) + StageW(20);
    if SortingX > GRID_X + 250 then
      W := SortingX - GRID_X - W
    else
      W := PanelX - GRID_X - 200 - W;
    W := Min(W, StageTextWidth(16, S, true) + StageW(20));
    StageRect(GRID_X, 41, W, 25, 12.5, STAGE_CORAL, 0.9);
    StageText(GRID_X + StageW(10), 44.5, 16, S, STAGE_WHITE, 1, taLeft, true, W - StageW(18));
    X := GRID_X + W + StageW(10);
    ChoiceW := W + StageW(10) + StageHint(X, 44, 'Esc', 'B', Language.Translate('SONG_FILTER_ALL'), 1);
  end
  else
  begin
    if (CatSongs.CatNumShow <> -1) and (ScreenSong.Text[ScreenSong.TextCat].Text <> '') then
      S := ScreenSong.Text[ScreenSong.TextCat].Text;
    StageText(GRID_X, 22, 36, S, STAGE_TEXT, 1, taLeft, true, PanelX - GRID_X - 200);
  end;

  if Count > 0 then
  begin
    S := IntToStr(Selected + 1) + ' / ' + IntToStr(Count);
    if (Ini.Sorting >= 0) and (Ini.Sorting <= High(ISortingTranslated)) then
    begin
      if ScreenSong.CanFilter then
      begin
        SortingX := PanelX - StageW(24) - StageTextWidth(15, SongSortingCaption, true) - StageW(8);
        // the width of the key is not known before it is drawn
        if StageInputIsPad then
          SortingX := SortingX - StageKey(SortingX, 50, 'L', 'LB', 0)
        else
          SortingX := SortingX - StageKey(SortingX, 50, 'L', '', 0);
        if StageInputIsPad then
          StageKey(SortingX, 50, 'L', 'LB')
        else
          StageKey(SortingX, 50, 'L', '');
        StageText(PanelX - StageW(24), 51, 15, SongSortingCaption, STAGE_TEXT, 0.95, taRight, true);
      end
      else
        StageText(PanelX - StageW(24), 47, 14, ISortingTranslated[Ini.Sorting], STAGE_MUTED, 0.9, taRight);
    end;
    StageText(PanelX - StageW(24), 27, 19, S, STAGE_TEXT, 0.95, taRight, true);
  end;

  // jokers that are left in a party game
  if ScreenSong.Mode = smPartyClassic then
  begin
    X := PanelX;
    for I := 0 to Min(2, High(Party.Teams)) do
    begin
      W := PanelW / 3;
      StageText(X, 24, 14, Party.Teams[I].Name, STAGE_MUTED, 1, taLeft, true, W - StageW(6));
      for J := 0 to 4 do
        if J < Party.Teams[I].JokersLeft then
          StageStar(X + StageW(7 + J * 14), 51, 7, STAGE_AMBER)
        else
          StageDisc(X + StageW(7 + J * 14), 51, 2, STAGE_LINE);
      X := X + W;
    end;
  end
  else if Theme.StageLook then // other themes have a logo there
  begin
    if ScreenSong.CanQueue then
    begin
      X := PanelX + StageKey(PanelX, 27, 'U', 'Back') + StageW(8);
      I := QueueCount;
      if I = 0 then
        StageText(X, 27, 17, Language.Translate('QUEUE_TITLE'), STAGE_TEXT, 0.9, taLeft, true)
      else
        StageText(X, 27, 17, Format(Language.Translate('QUEUE_TITLE_COUNT'), [I]), STAGE_AMBER, 1, taLeft, true);
    end;
    if ScreenSong.CanShowBoard then
    begin
      X := PanelX + StageKey(PanelX, 50, 'B', 'RS') + StageW(8);
      StageText(X, 50, 17, Language.Translate('BOARD_TITLE'), STAGE_TEXT, 0.9, taLeft, true);
    end;
    StageText(PanelX + PanelW, 27, 19, FormatDateTime('hh:nn', Now), STAGE_MUTED, 0.9, taRight, true);
  end;
end;

// covers the corners of a rectangular image
procedure RoundOff(X, Y, W, H, Radius: single; const Col: TRGB);
const
  STEPS = 8;
var
  Corner, I: integer;
  Shape: array[0..STEPS] of TStagePoint;
  CX, CY, SX, SY, A: single;
begin
  for Corner := 0 to 3 do
  begin
    SX := 1;
    SY := 1;
    CX := X;
    CY := Y;
    if Odd(Corner) then
    begin
      SX := -1;
      CX := X + W;
    end;
    if Corner > 1 then
    begin
      SY := -1;
      CY := Y + H;
    end;
    for I := 0 to STEPS do
    begin
      A := I / STEPS * Pi / 2;
      Shape[I].X := CX + SX * StageW(Radius * (1 - Sin(A)));
      Shape[I].Y := CY + SY * Radius * (1 - Cos(A));
    end;
    StageFan(CX, CY, Shape, Col, 1, false);
  end;
end;

procedure TSongGrid.DrawSpectrum(X, Y, W, H, Alpha: single);
var
  Data: TFFTData;
  I, J, A, B: integer;
  Level, Step: single;
begin
  if StageDelta > 0 then
  begin
    AudioPlayback.GetFFTData(Data);
    for I := 0 to High(Bars) do
    begin
      A := Trunc(Power(2, 1 + I * 0.28));
      B := Max(A, Trunc(Power(2, 1 + (I + 1) * 0.28)) - 1);
      Level := 0;
      for J := A to Min(B, High(Data)) do
        Level := Max(Level, Data[J]);
      Level := Min(1, Sqrt(Max(0, Level)) * (1.2 + I * 0.09));
      if Level > Bars[I] then
        Bars[I] := Approach(Bars[I], Level, 30)
      else
        Bars[I] := Approach(Bars[I], Level, 7);
    end;
  end;
  StageGradient(X, Y, W, H, 0, STAGE_INK, STAGE_INK, 0, 0.6 * Alpha);
  Step := (W - StageW(20)) / Length(Bars);
  for I := 0 to High(Bars) do
  begin
    Level := 3 + (H - 14) * Bars[I];
    StageRect(X + StageW(10) + I * Step, Y + H - 9 - Level, Step * 0.55, Level, 2, STAGE_WHITE, 0.85 * Alpha);
  end;
end;

// songs of a medley or of the jukebox that were chosen so far
procedure TSongGrid.DrawQueue(X, Y, W: single; Lines: integer);
var
  I, N, Start: integer;
  Song: TSong;
begin
  if ScreenSong.Mode = smJukebox then
    N := Length(ScreenJukebox.JukeboxSongsList)
  else
    N := Length(PlaylistMedley.Song);
  Start := Max(0, N - Lines);
  for I := Start to N - 1 do
  begin
    if ScreenSong.Mode = smJukebox then
      Song := CatSongs.Song[ScreenJukebox.JukeboxSongsList[I]]
    else
      Song := CatSongs.Song[PlaylistMedley.Song[I]];
    StageRect(X, Y, W, 24, 6, STAGE_LINE, 0.55);
    StageText(X + StageW(16), Y + 4, 14, IntToStr(I + 1), STAGE_AMBER, 1, taCenter, true);
    StageText(X + StageW(30), Y + 4, 14, Song.Title + ' - ' + Song.Artist, STAGE_TEXT, 1, taLeft, false, W - StageW(38));
    Y := Y + 27;
  end;
end;

procedure TSongGrid.DrawPanel(const Video: IVideo; Previewing: boolean);
const
  PAD = 14;
var
  Song: TSong;
  Texture: TTexture;
  State: TCoverState;
  Average: TRGB;
  X, Y, W, H, BX, TopX, TopY, Shift, A, Brightest: single;
  I, Track, Tracks, Players: integer;
  S: UTF8String;
  Queue: boolean;

  procedure Badge(const Caption: UTF8String; const Col: TRGB);
  var
    BW: single;
  begin
    BW := StageTextWidth(13, Caption, true) + StageW(16);
    if BX + BW > X + W then
      Exit;
    StageRect(BX, Y, BW, 19, 9.5, Col, 0.24 * PanelIn);
    StageText(BX + StageW(8), Y + 2, 13, Caption, StageMix(Col, STAGE_WHITE, 0.45), PanelIn, taLeft, true);
    BX := BX + BW + StageW(6);
  end;

  procedure ScoreLine(const Caption, Value, Who: UTF8String);
  begin
    if (Value = '') or ((Value = '0') and (Ini.ShowScores = 1)) then
      Exit;
    StageText(X, Y + 2, 14, Caption, STAGE_MUTED, PanelIn, taLeft, false, W * 0.36);
    if Value = '0' then
      StageText(X + W, Y, 17, '-', STAGE_MUTED, PanelIn, taRight, true)
    else
      StageText(X + W, Y, 17, Value, STAGE_AMBER, PanelIn, taRight, true);
    StageText(X + W - StageTextWidth(17, Value, true) - StageW(10), Y + 2, 14, Who, STAGE_TEXT, 0.9 * PanelIn, taRight, false, W * 0.3);
    Y := Y + 21;
  end;

begin
  StageShadow(PanelX, GRID_Y + 6, PanelW, GRID_H, 50, STAGE_BLACK, 0.4);
  StageRect(PanelX, GRID_Y, PanelW, GRID_H, 16, STAGE_PANEL);
  Song := CatSongs.Song[Visible[Selected]];
  if PanelSong <> Visible[Selected] then
  begin
    PanelSong := Visible[Selected];
    PanelIn := 0;
    BigAlpha := 0;
    VideoIn := 0;
  end;
  PanelIn := Approach(PanelIn, 1, 9);
  Shift := StageW(14) * (1 - PanelIn);

  Queue := (ScreenSong.Mode = smJukebox) or ScreenSong.MakeMedley;
  X := PanelX + StageW(PAD);
  W := PanelW - 2 * StageW(PAD);
  H := W / StageAspect;
  if Queue then
    H := H * 0.62;
  Y := GRID_Y + PAD;

  // cover, the small one is already there
  Texture := nil;
  if Song.Cover.IsSet then
    Texture := CoverCacheGet(Song.Path.Append(Song.Cover), COVER_LARGE, State, Average);
  if Queue then
    BX := X + (W - StageW(H)) / 2
  else
    BX := X;
  DrawCover(BX, Y, StageW(H), H, Song, 1);
  if Texture <> nil then
  begin
    BigAlpha := Approach(BigAlpha, 1, 12);
    StageTexture(Texture, BX, Y, StageW(H), H, BigAlpha);
    // light in the color of the cover
    Brightest := Max(0.15, Max(Average.R, Max(Average.G, Average.B)));
    Average := StageMix(StageColor(Average.R / Brightest, Average.G / Brightest, Average.B / Brightest), STAGE_CORAL, 0.35);
  end
  else
    Average := STAGE_CORAL;
  Glow := StageMix(Glow, Average, 1 - Exp(-6 * StageDelta));

  if Assigned(Video) then
  begin
    VideoIn := Approach(VideoIn, 1, 4);
    Video.SetScreen(ScreenAct);
    Video.Alpha := VideoIn;
    Video.SetScreenPosition(BX, Y, 0);
    Video.Width := StageW(H);
    Video.Height := H;
    Video.Reflection := false;
    Video.AspectCorrection := acoCrop;
    Video.Draw;
  end;
  if Previewing then
    DrawSpectrum(BX, Y + H * 0.8, StageW(H), H * 0.2, 1);
  RoundOff(BX - PixelW, Y - PixelH, StageW(H) + 2 * PixelW, H + 2 * PixelH, H * 0.075, STAGE_PANEL);

  Y := Y + H + 12;
  if Song.Main then
  begin
    StageText(X + Shift, Y, 26, Song.Artist, STAGE_TEXT, PanelIn, taLeft, true, W);
    StageText(X + Shift, Y + 30, 18, SongCount(Song.CatNumber), STAGE_MUTED, PanelIn, taLeft, false, W);
    Exit;
  end;

  StageText(X + Shift, Y, 25, Song.Title, STAGE_TEXT, PanelIn, taLeft, true, W);
  Y := Y + 28;
  S := Song.Artist;
  if Song.Year <> 0 then
    S := S + ', ' + IntToStr(Song.Year);
  StageText(X + Shift, Y, 18, S, STAGE_MUTED, PanelIn, taLeft, false, W - Ord(Song.Difficulty > 0) * StageW(MAX_STARS * 14 + 8));
  // how difficult it is to sing
  if Song.Difficulty > 0 then
    for I := 1 to MAX_STARS do
      if I <= DifficultyStars(Song.Difficulty) then
        StageStar(X + W - StageW((MAX_STARS - I) * 14 + 7), Y + 9, 6.5, STAGE_AMBER, PanelIn)
      else
        StageDisc(X + W - StageW((MAX_STARS - I) * 14 + 7), Y + 9, 2, STAGE_MUTED, 0.6 * PanelIn);
  Y := Y + 27;

  BX := X;
  if Song.isDuet then
    Badge(Language.Translate('SONG_GRID_DUET'), STAGE_CORAL);
  if Song.hasRap then
    if ScreenSong.RapToFreestyle then
      Badge(Language.Translate('SONG_GRID_RAP_OFF'), STAGE_MUTED)
    else
      Badge(Language.Translate('SONG_GRID_RAP'), STAGE_AMBER);
  if Song.Medley.Source = msTag then
    Badge(Language.Translate('SONG_GRID_MEDLEY'), STAGE_TEAL)
  else if Song.Medley.Source = msCalculated then
    Badge(Language.Translate('SONG_GRID_MEDLEY'), STAGE_MUTED);
  if Song.Video.IsSet then
    Badge(Language.Translate('SONG_GRID_VIDEO'), STAGE_MUTED);
  if (Song.Language <> '') and (Song.Language <> 'Unknown') then
    Badge(Song.Language, STAGE_MUTED);
  TopX := BX;
  TopY := Y;
  if BX > X then
    Y := Y + 28;

  if Queue then
  begin
    DrawQueue(X, Y, W, Trunc((GRID_Y + GRID_H - 8 - Y) / 27));
    Exit;
  end;

  if Song.isDuet then
  begin
    // who sings which part
    Players := PlayersPlay;
    if Players = 1 then
      Players := 2;
    Tracks := Min(6, Players);
    for I := 0 to Min(1, Tracks - 1) do
    begin
      Track := I;
      if ScreenSong.DuetChange then
        Track := 1 - I;
      StageRect(X, Y, W, 22, 7, ScreenSong.ColPlayer[I], 0.30 * PanelIn);
      S := 'P' + IntToStr(I + 1);
      if Tracks > 2 then
        S := S + '+' + IntToStr(I + 3);
      if Tracks > 4 then
        S := S + '+' + IntToStr(I + 5);
      StageText(X + StageW(8), Y + 3, 14, S, StageMix(ScreenSong.ColPlayer[I], STAGE_WHITE, 0.6), PanelIn, taLeft, true);
      StageText(X + W - StageW(8), Y + 3, 14, Song.DuetNames[Track], STAGE_TEXT, PanelIn, taRight, false, W * 0.6);
      Y := Y + 26;
    end;
  end;

  if (Ini.ShowScores = 0) or (ScreenSong.Mode <> smNormal) or ScreenSong.RapToFreestyle then
    Exit;
  // the scores are read from the database once the selection rests
  if (ScoreSong <> PanelSong) or (ScoreLevel <> Player[0].Level) or (ScoreSite <> Ini.ShowWebScore) then
  begin
    if PanelIn < 0.93 then
      Exit;
    ScoreSong := PanelSong;
    ScoreLevel := Player[0].Level;
    ScoreSite := Ini.ShowWebScore;
    ScreenSong.SongScore;
    Places := BoardOfSong(Song, ScoreLevel, OtherLevels);
    ScoreTime := StageTime;
  end;
  A := PanelIn;
  PanelIn := EaseOut((StageTime - ScoreTime) * 4);
  if Places <> nil then
  begin
    // the caption is beside the badges if there is space
    S := Format(Language.Translate('BOARD_TOP'), [IDifficultyTranslated[ScoreLevel]]);
    if (TopX > X) and (TopX + StageTextWidth(14, S, true) < X + W) then
      StageText(X + W, TopY + 2, 14, S, STAGE_MUTED, PanelIn, taRight, true);
    Y := Y + DrawSongPlaces(Places, X, Y, W, GRID_Y + GRID_H - 7 - Y - 21 * Ord(High(DLLMan.Websites) >= 0), PanelIn);
  end
  else if OtherLevels then
    StageText(X, Y + 2, 15, Format(Language.Translate('BOARD_LEVEL_EMPTY'), [IDifficultyTranslated[ScoreLevel]]), STAGE_MUTED, PanelIn, taLeft, false, W)
  else if Ini.ShowScores = 2 then
    StageText(X, Y + 2, 15, Language.Translate('BOARD_SONG_EMPTY'), STAGE_MUTED, PanelIn, taLeft, false, W);
  if High(DLLMan.Websites) >= 0 then
    ScoreLine(ScreenSong.Text[ScreenSong.TextScore].Text, ScreenSong.Text[ScreenSong.TextMaxScore2].Text,
        ScreenSong.Text[ScreenSong.TextScoreUser].Text);
  PanelIn := A;
end;

procedure TSongGrid.DrawHints;
const
  Y = 564;
var
  X: single;
  Song: TSong;
  Skip, Pass: integer;

  // Extra: left out if there is no space, the highest number first
  procedure Hint(const Key, Pad, Caption: string; Extra: integer = 0);
  begin
    if (Extra = 0) or (Extra <= 2 - Skip) then
      X := X + StageHint(X, Y, Key, Pad, Language.Translate(Caption), Pass);
  end;

  procedure AllHints;
  begin
    X := GRID_X;
    Song := nil;
    if Count > 0 then
      Song := CatSongs.Song[Visible[Selected]];
    if (Song <> nil) and Song.Main then
      Hint('Enter', 'A', 'SONG_GRID_OPEN')
    else if Song <> nil then
      Hint('Enter', 'A', 'SONG_MENU_PLAY');
    if (Song <> nil) and (ScreenSong.Mode = smJukebox) and not Song.Main then
      Hint('Space', '', 'SONG_GRID_ADD');
    if (Song <> nil) and (ScreenSong.Mode = smNormal) and Song.isDuet then
      Hint('Space', '', 'SONG_GRID_SWAP');
    if ScreenSong.Mode = smPartyClassic then
      Hint('1 2 3', '', 'SONG_MENU_JOKER')
    else
    begin
      Hint('R', 'X', 'SONG_GRID_RANDOM', 2);
      if not StageInputIsPad then
        Hint('J', '', 'SONG_GRID_SEARCH', 1);
    end;
    Hint('M', 'Y', 'SING_SONG_SELECTION_MENU');
    Hint('Esc', 'B', 'SING_LEGEND_ESC');
  end;

begin
  // measure first, the singers are to the right
  Skip := 0;
  Pass := 0;
  AllHints;
  while ScreenSong.CanChangeSingers and (X - StageW(12) > PanelX) and (Skip < 2) do
  begin
    Inc(Skip);
    AllHints;
  end;
  Pass := 1;
  AllHints;
end;

// who is singing, below the panel
procedure TSongGrid.DrawSingers;
const
  Y = 564;
var
  I, Count_: integer;
  X, W: single;
  Col: TRGB;
begin
  Count_ := Min(PlayersPlay, Length(Player));
  if not ScreenSong.CanChangeSingers or (Count_ = 0) then
    Exit;
  X := PanelX;
  if StageInputIsPad then
    X := X + StageKey(X, Y, 'N', 'RB') + StageW(8)
  else
    X := X + StageKey(X, Y, 'N', '') + StageW(8);
  W := (PanelX + PanelW - X) / Count_;
  for I := 0 to Count_ - 1 do
  begin
    Col := GetPlayerColor(Ini.PlayerColor[I]);
    if Count_ > 3 then
    begin
      // no space for names
      StageDisc(X + StageW(10), Y + 9.5, 10, Col);
      StageText(X + StageW(10), Y + 1.5, 14, UTF8UpperCase(UTF8Copy(Player[I].Name, 1, 1)), StageTextOn(Col), 1, taCenter, true);
      X := X + StageW(26);
    end
    else
    begin
      StageDisc(X + StageW(5), Y + 10, 5, Col);
      StageText(X + StageW(14), Y - 0.5, 16, Player[I].Name, STAGE_TEXT, 1, taLeft, true, W - StageW(20));
      X := X + Min(W, StageW(14) + StageTextWidth(16, Player[I].Name, true) + StageW(12));
    end;
  end;
end;

function TSongGrid.OnSingers(X, Y: integer): boolean;
begin
  Result := (X >= PanelX) and (X < PanelX + PanelW) and (Y >= 556) and (Y < 592);
end;

function TSongGrid.OnQueue(X, Y: integer): boolean;
begin
  Result := Theme.StageLook and (X >= PanelX) and (X < PanelX + PanelW - StageW(50)) and (Y >= 18) and (Y < 48);
end;

function TSongGrid.OnBoard(X, Y: integer): boolean;
begin
  Result := Theme.StageLook and (X >= PanelX) and (X < PanelX + PanelW) and (Y >= 48) and (Y < 76);
end;

function TSongGrid.OnSorting(X, Y: integer): boolean;
begin
  Result := (Count > 0) and (X >= SortingX) and (X < PanelX - 10) and (Y >= 44) and (Y < 76);
end;

function TSongGrid.OnChoice(X, Y: integer): boolean;
begin
  Result := (X >= GRID_X) and (X < GRID_X + ChoiceW) and (Y >= 38) and (Y < 72);
end;

procedure TSongGrid.DrawMessage;
var
  W, A: single;
  S: UTF8String;
begin
  with ScreenSong do
  begin
    if not Text[InfoMessageText].Visible then
      Exit;
    A := EnsureRange(Text[InfoMessageText].Alpha, 0, 1);
    S := Text[InfoMessageText].Text;
  end;
  W := Min(640, StageTextWidth(20, S, true) + StageW(48));
  StageShadow(400 - W / 2, 494, W, 40, 30, STAGE_BLACK, 0.6 * A);
  StageRect(400 - W / 2, 490, W, 40, 20, STAGE_CORAL, A);
  StageText(400, 499, 20, S, STAGE_WHITE, A, taCenter, true, W - StageW(30));
end;

procedure TSongGrid.Draw(const Video: IVideo; Previewing: boolean);
begin
  Renderer.Blend := true;
  DrawHeader;
  if Count > 0 then
  begin
    DrawCovers;
    DrawScrollbar;
    DrawPanel(Video, Previewing);
  end
  else
    StageText(400, 270, 28, Language.Translate('SONG_JUMPTO_NOSONGSFOUND'), STAGE_MUTED, 1, taCenter, true);
  DrawHints;
  DrawSingers;
  DrawMessage;
end;

end.
