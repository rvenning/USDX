// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * "Who's singing?": changes the singers without leaving the song selection.
 *
 * The microphones and their colors are fixed, a name, an avatar and a difficulty
 * are put to them. The changes are applied when the panel is closed.
 *}
unit UScreenSongSingers;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon,
  URecord,
  USingers,
  UUnicodeUtils;

type
  TSingerFocus = (sfCount, sfPlaces, sfPeople);

  TSongSingers = class
    private
      fVisible: boolean;
      CountIndex: integer; // index of IPlayersVals
      Places:   array[0..5] of TSinger;
      HasMic:   TBooleanDynArray;
      Place:    integer; // the selected microphone
      Focus:    TSingerFocus;
      Person:   integer; // selected in the list, SingerCount: new singer
      TopRow:   integer;
      Typing:   boolean;
      NewName:  UTF8String;
      Message_: UTF8String;
      AskForget: integer; // has to be confirmed
      FadeIn:   single;
      Before:   UTF8String; // state when the panel was opened

      function  Count: integer;
      function  BoxH: single;
      function  State: UTF8String;
      function  PlaceOf(const Name: UTF8String): integer;
      procedure FillPlaces;
      procedure ChangeCount(Step: integer);
      procedure ChangeLevel;
      procedure ChoosePerson;
      procedure PutHere(const Singer: TSinger);
      procedure Forget;
      procedure FinishTyping;
      procedure SelectPerson(Index: integer);
      procedure Apply;
      procedure PlaceRect(I: integer; out X, Y, W, H: single);
      procedure PersonRect(I: integer; out X, Y, W, H: single);
    public
      procedure Open;
      procedure Close;
      procedure Cancel; // closes the panel without changes
      function  ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean;
      function  ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
      procedure Draw;
      property  Visible: boolean read fVisible;
  end;

// sets up these people to sing. Count: index of IPlayersVals. Not while the sing or score screen is shown
procedure PutSingers(CountIndex: integer; const Places: array of TSinger);
// the picture, or the first letter of the name
procedure DrawSingerAvatar(const Singer: TSinger; const Col: TRGB; X, Y, Size, Alpha: single);

// saves the players of the ini and makes the screens that depend on them again
procedure PlayersChanged;

implementation

uses
  sdl2,
  Math,
  SysUtils,
  UAvatars,
  UGraphic,
  UIni,
  ULanguage,
  UMain,
  UMusic,
  UNote,
  URenderer,
  UScreenScore,
  UScreenSingController,
  UScreenSong,
  UStage,
  UThemes;

const
  BOX_X = 120;
  BOX_Y = 66;
  BOX_W = 560;
  PAD   = 20;
  GAP   = 8;

  COUNT_X = 480;
  COUNT_W = 180;
  COUNT_H = 32;

  PLACE_Y = BOX_Y + 66;
  PLACE_H = 122;
  PLACE_MAX_W = 150;

  PEOPLE_Y = PLACE_Y + PLACE_H + 48;
  PEOPLE_H = 36;
  PEOPLE_COLS = 4;
  PEOPLE_ROWS = 4;

function Hit(PX, PY: integer; X, Y, W, H: single): boolean;
begin
  Result := (PX >= X) and (PX < X + W) and (PY >= Y) and (PY < Y + H);
end;

{ state }

function TSongSingers.Count: integer;
begin
  Result := IPlayersVals[CountIndex];
end;

// not higher than needed for the list
function TSongSingers.BoxH: single;
begin
  Result := PEOPLE_Y - BOX_Y + EnsureRange(SingerCount div PEOPLE_COLS + 1, 2, PEOPLE_ROWS) * (PEOPLE_H + 7) + 66;
end;

function TSongSingers.State: UTF8String;
var
  I: integer;
begin
  Result := IntToStr(Count);
  for I := 0 to Count - 1 do
    Result := Result + #10 + Places[I].Name + #9 + Places[I].Avatar + #9 + IntToStr(Places[I].Level);
end;

function TSongSingers.PlaceOf(const Name: UTF8String): integer;
var
  I: integer;
begin
  for I := 0 to Count - 1 do
    if UTF8CompareText(Places[I].Name, Name) = 0 then
      Exit(I);
  Result := -1;
end;

// nobody can sing with two microphones, that happens with names of an earlier session
procedure TSongSingers.FillPlaces;
var
  I, J: integer;
begin
  for I := 1 to Count - 1 do
    for J := 0 to I - 1 do
      if UTF8CompareText(Places[I].Name, Places[J].Name) = 0 then
      begin
        Places[I].Name := 'Player' + IntToStr(I + 1);
        Places[I].Avatar := '';
        Places[I].Level := Ini.PlayerLevel[I];
        Break;
      end;
  Place := EnsureRange(Place, 0, Count - 1);
  AudioInputProcessor.CheckPlayersConfig(Count, HasMic);
end;

procedure TSongSingers.Open;
var
  I: integer;
begin
  SingersFromPlayers;
  CountIndex := EnsureRange(Ini.Players, 0, High(IPlayersVals));
  for I := 0 to High(Places) do
  begin
    Places[I].Name := Ini.Name[I];
    Places[I].Avatar := Ini.PlayerAvatar[I];
    Places[I].Level := EnsureRange(Ini.PlayerLevel[I], 0, High(IDifficulty));
  end;
  Before := State;
  Place := 0;
  Person := 0;
  TopRow := 0;
  Focus := sfPlaces;
  Typing := false;
  Message_ := '';
  AskForget := -1;
  FadeIn := 0;
  FillPlaces;
  fVisible := true;
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSongSingers.Cancel;
begin
  if Typing then
    SetTextInput(false);
  Typing := false;
  fVisible := false;
end;

procedure TSongSingers.Close;
begin
  if State <> Before then
    Apply;
  SingersSave;
  Cancel;
  AudioPlayback.PlaySound(SoundLib.Back);
end;

procedure TSongSingers.Apply;
begin
  PutSingers(CountIndex, Places);
end;

procedure PlayersChanged;
begin
  ScreenName.LoadPlayersFromIni;
  Ini.SaveNumberOfPlayers;
  Ini.SaveNames;
  Ini.SavePlayerColors;
  Ini.SavePlayerAvatars;
  Ini.SavePlayerLevels;

  // the same as at the end of the player setup: these screens are made for the players
  LoadPlayersColors;
  Theme.ThemeScoreLoad;
  ScreenScore.Free;
  ScreenSing.Free;
  ScreenScore := TScreenScore.Create;
  ScreenSing := TScreenSingController.Create;
  ScreenSing.CheckPlayerConfigOnNextSong := true;
end;

procedure PutSingers(CountIndex: integer; const Places: array of TSinger);
var
  I, J: integer;
  Again: boolean;
begin
  Ini.Players := CountIndex;
  for I := 0 to IPlayersVals[CountIndex] - 1 do
  begin
    Ini.Name[I] := Places[I].Name;
    Ini.PlayerAvatar[I] := Places[I].Avatar;
    Ini.PlayerLevel[I] := Places[I].Level;
    // two microphones never have the same color
    repeat
      Again := false;
      Ini.PlayerColor[I] := EnsureRange(Ini.PlayerColor[I], 1, Length(IPlayerColorTranslated));
      for J := 0 to I - 1 do
        if Ini.PlayerColor[J] = Ini.PlayerColor[I] then
          Again := true;
      if Again then
        Ini.PlayerColor[I] := Ini.PlayerColor[I] mod Length(IPlayerColorTranslated) + 1;
    until not Again;
    Ini.SingColor[I] := Ini.PlayerColor[I];
    ScreenSong.ColPlayer[I] := GetPlayerColor(Ini.PlayerColor[I]);
  end;

  PlayersChanged;
end;

{ changes }

procedure TSongSingers.ChangeCount(Step: integer);
begin
  if not InRange(CountIndex + Step, 0, High(IPlayersVals)) then
    Exit;
  CountIndex := CountIndex + Step;
  Message_ := '';
  FillPlaces;
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSongSingers.ChangeLevel;
begin
  with Places[Place] do
  begin
    Level := (Level + 1) mod Length(IDifficulty);
    SingerRemember(Name, Avatar, Level);
  end;
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSongSingers.SelectPerson(Index: integer);
var
  Row: integer;
begin
  Person := EnsureRange(Index, 0, SingerCount);
  if AskForget <> Person then
    AskForget := -1;
  Row := Person div PEOPLE_COLS;
  if Row < TopRow then
    TopRow := Row
  else if Row >= TopRow + PEOPLE_ROWS then
    TopRow := Row - PEOPLE_ROWS + 1;
end;

// goes to the list, starting with the one who has the microphone now
procedure TSongSingers.ChoosePerson;
var
  I: integer;
begin
  Focus := sfPeople;
  Message_ := '';
  I := SingerFind(Places[Place].Name);
  if I >= 0 then
    SelectPerson(I)
  else
    SelectPerson(0);
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSongSingers.PutHere(const Singer: TSinger);
var
  Other: integer;
begin
  Other := PlaceOf(Singer.Name);
  Message_ := '';
  if (Other >= 0) and (Other <> Place) then
  begin
    Message_ := Format(Language.Translate('SONG_SINGERS_SWAPPED'), [Singer.Name, Places[Place].Name]);
    Places[Other] := Places[Place];
  end;
  Places[Place] := Singer;
  Focus := sfPlaces;
  AudioPlayback.PlaySound(SoundLib.Start);
end;

procedure TSongSingers.Forget;
var
  Name: UTF8String;
begin
  if Person >= SingerCount then
    Exit;
  Name := SingerAt(Person).Name;
  if PlaceOf(Name) >= 0 then
    Message_ := Format(Language.Translate('SONG_SINGERS_IS_SINGING'), [Name])
  else if AskForget <> Person then
  begin
    AskForget := Person;
    Message_ := Format(Language.Translate('SONG_SINGERS_FORGET_ASK'), [Name]);
  end
  else
  begin
    SingerForget(Person);
    AskForget := -1;
    Message_ := Format(Language.Translate('SONG_SINGERS_FORGOTTEN'), [Name]);
    SelectPerson(Person);
  end;
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSongSingers.FinishTyping;
var
  Singer: TSinger;
begin
  NewName := Trim(NewName);
  if NewName = '' then
  begin
    Message_ := Language.Translate('SONG_SINGERS_NO_NAME');
    Exit;
  end;
  if IsPlaceholderName(NewName) then
  begin
    Message_ := Format(Language.Translate('SONG_SINGERS_BAD_NAME'), [NewName]);
    Exit;
  end;
  // a known name just picks the singer
  if SingerFind(NewName) < 0 then
    SingerRemember(NewName, '', 1);
  Singer := SingerAt(SingerFind(NewName));
  Typing := false;
  SetTextInput(false);
  PutHere(Singer);
end;

{ input }

function TSongSingers.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean;
begin
  Result := true;
  if not PressedDown then
    Exit;

  if Typing then
  begin
    if (CharCode <> 0) and IsPrintableChar(CharCode) then
    begin
      if LengthUTF8(NewName) < MAX_SINGER_NAME then
        NewName := NewName + UCS4ToUTF8String(CharCode);
      Message_ := '';
    end
    else case PressedKey of
      SDLK_BACKSPACE:
        NewName := UTF8Copy(NewName, 1, Max(0, LengthUTF8(NewName) - 1));
      SDLK_RETURN:
        FinishTyping;
      SDLK_ESCAPE:
        begin
          Typing := false;
          Message_ := '';
          SetTextInput(false);
          AudioPlayback.PlaySound(SoundLib.Back);
        end;
    end;
    Exit;
  end;

  case PressedKey of
    SDLK_ESCAPE, SDLK_BACKSPACE, SDLK_N, SDLK_F13:
      Close;

    SDLK_RETURN:
      case Focus of
        sfCount:  Focus := sfPlaces;
        sfPlaces: ChoosePerson;
        sfPeople:
          if Person < SingerCount then
            PutHere(SingerAt(Person))
          else
          begin
            Typing := true;
            NewName := '';
            Message_ := '';
            SetTextInput(true);
          end;
      end;

    SDLK_LEFT, SDLK_RIGHT:
      case Focus of
        sfCount:
          ChangeCount(IfThen(PressedKey = SDLK_LEFT, -1, 1));
        sfPlaces:
          begin
            Place := EnsureRange(Place + IfThen(PressedKey = SDLK_LEFT, -1, 1), 0, Count - 1);
            AudioPlayback.PlaySound(SoundLib.Change);
          end;
        sfPeople:
          SelectPerson(Person + IfThen(PressedKey = SDLK_LEFT, -1, 1));
      end;

    SDLK_UP:
      case Focus of
        sfPlaces: Focus := sfCount;
        sfPeople:
          if Person < PEOPLE_COLS then
          begin
            Focus := sfPlaces;
            AskForget := -1;
          end
          else
            SelectPerson(Person - PEOPLE_COLS);
      end;

    SDLK_DOWN:
      case Focus of
        sfCount:  Focus := sfPlaces;
        sfPlaces: ChoosePerson;
        sfPeople:
          if Person div PEOPLE_COLS < SingerCount div PEOPLE_COLS then
            SelectPerson(Person + PEOPLE_COLS);
      end;

    SDLK_D, SDLK_M: // Y of a controller is M
      if Focus = sfPlaces then
        ChangeLevel;

    SDLK_DELETE, SDLK_R: // X of a controller is R
      if Focus = sfPeople then
        Forget;
  end;
end;

function TSongSingers.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
var
  I: integer;
  RX, RY, RW, RH: single;
begin
  Result := true;
  if BtnDown and (MouseButton = SDL_BUTTON_RIGHT) then
  begin
    ParseInput(SDLK_ESCAPE, 0, true);
    Exit;
  end;
  if Typing then
    Exit;
  if BtnDown and ((MouseButton = SDL_BUTTON_WHEELDOWN) or (MouseButton = SDL_BUTTON_WHEELUP)) then
  begin
    I := Max(0, SingerCount div PEOPLE_COLS - PEOPLE_ROWS + 1);
    TopRow := EnsureRange(TopRow + IfThen(MouseButton = SDL_BUTTON_WHEELDOWN, 1, -1), 0, I);
    Exit;
  end;
  if BtnDown and (MouseButton <> SDL_BUTTON_LEFT) then
    Exit;

  for I := TopRow * PEOPLE_COLS to Min(SingerCount, (TopRow + PEOPLE_ROWS) * PEOPLE_COLS - 1) do
  begin
    PersonRect(I, RX, RY, RW, RH);
    if Hit(X, Y, RX, RY, RW, RH) then
    begin
      if (Focus <> sfPeople) or (Person <> I) then
      begin
        Focus := sfPeople;
        SelectPerson(I);
      end;
      if BtnDown then
        ParseInput(SDLK_RETURN, 0, true);
      Exit;
    end;
  end;

  if not BtnDown then
    Exit;
  for I := 0 to Count - 1 do
  begin
    PlaceRect(I, RX, RY, RW, RH);
    if Hit(X, Y, RX, RY, RW, RH) then
    begin
      Place := I;
      Focus := sfPlaces;
      Message_ := '';
      AskForget := -1;
      AudioPlayback.PlaySound(SoundLib.Change);
      Exit;
    end;
  end;
  if Hit(X, Y, COUNT_X, BOX_Y + 14, COUNT_W, COUNT_H) then
  begin
    Focus := sfCount;
    if X < COUNT_X + COUNT_W / 3 then
      ChangeCount(-1)
    else if X > COUNT_X + COUNT_W * 2 / 3 then
      ChangeCount(1);
  end
  else if not Hit(X, Y, BOX_X, BOX_Y, BOX_W, BoxH) then
    Close;
end;

{ drawing }

procedure TSongSingers.PlaceRect(I: integer; out X, Y, W, H: single);
begin
  W := Min(PLACE_MAX_W, (BOX_W - 2 * PAD - (Count - 1) * GAP) / Count);
  X := BOX_X + PAD + I * (W + GAP);
  Y := PLACE_Y;
  H := PLACE_H;
end;

procedure TSongSingers.PersonRect(I: integer; out X, Y, W, H: single);
begin
  W := (BOX_W - 2 * PAD - (PEOPLE_COLS - 1) * GAP) / PEOPLE_COLS;
  X := BOX_X + PAD + (I mod PEOPLE_COLS) * (W + GAP);
  Y := PEOPLE_Y + (I div PEOPLE_COLS - TopRow) * (PEOPLE_H + 7);
  H := PEOPLE_H;
end;

procedure DrawSingerAvatar(const Singer: TSinger; const Col: TRGB; X, Y, Size, Alpha: single);
var
  Texture: TTexture;
begin
  Texture := ScreenName.AvatarTexture(Singer.Avatar);
  if Texture <> nil then
    StageTexture(Texture, X, Y, StageW(Size), Size, Alpha)
  else
  begin
    StageRect(X, Y, StageW(Size), Size, Size * 0.2, Col, Alpha);
    StageText(X + StageW(Size) / 2, Y + Size * 0.13, Size * 0.62, UTF8UpperCase(UTF8Copy(Singer.Name, 1, 1)),
        StageTextOn(Col), Alpha, taCenter, true);
  end;
end;

procedure TSongSingers.Draw;
var
  I, J: integer;
  X, Y, W, H, F: single;
  Col: TRGB;
  S: UTF8String;
  Duet: boolean;
  HX: single;

  procedure Hint(const Key, Pad_, Caption: string);
  begin
    HX := HX + StageHint(HX, BOX_Y + BoxH - 32, Key, Pad_, Language.Translate(Caption), FadeIn);
  end;

begin
  Renderer.ClearFrameBuffer(CLEAR_DEPTH);
  Renderer.Blend := true;
  FadeIn := Approach(FadeIn, 1, 14);

  StageRect(0, 0, 800, 600, 0, STAGE_INK, 0.62 * FadeIn);
  StageShadow(BOX_X, BOX_Y + 8, BOX_W, BoxH, 50, STAGE_BLACK, 0.6 * FadeIn);
  StageRect(BOX_X, BOX_Y, BOX_W, BoxH, 16, STAGE_INK2, FadeIn);
  StageText(BOX_X + PAD, BOX_Y + 14, 28, Language.Translate('SONG_SINGERS_TITLE'), STAGE_TEXT, FadeIn, taLeft, true,
      COUNT_X - BOX_X - PAD - 10);

  // number of singers
  F := Ord(Focus = sfCount);
  if F > 0 then
    Col := STAGE_CORAL
  else
    Col := STAGE_PANEL;
  StageButton(COUNT_X, BOX_Y + 14, COUNT_W, COUNT_H, Col, FadeIn, F);
  if Count = 1 then
    S := Language.Translate('SONG_SINGERS_ONE')
  else
    S := Format(Language.Translate('SONG_SINGERS_COUNT'), [Count]);
  StageText(COUNT_X + COUNT_W / 2, BOX_Y + 20, 18, S, STAGE_WHITE, FadeIn, taCenter, true, COUNT_W - 60);
  if CountIndex > 0 then
    StageArrow(COUNT_X + 16, BOX_Y + 14 + COUNT_H / 2, 6, 0, STAGE_WHITE, FadeIn);
  if CountIndex < High(IPlayersVals) then
    StageArrow(COUNT_X + COUNT_W - 16, BOX_Y + 14 + COUNT_H / 2, 6, 1, STAGE_WHITE, FadeIn);

  // microphones
  Duet := ScreenSong.SelectedIsDuet and (Count > 1);
  for I := 0 to Count - 1 do
  begin
    PlaceRect(I, X, Y, W, H);
    Col := GetPlayerColor(EnsureRange(Ini.PlayerColor[I], 1, Length(IPlayerColorTranslated)));
    F := Ord((I = Place) and (Focus = sfPlaces));
    StageButton(X, Y, W, H, StageMix(STAGE_PANEL, Col, 0.16 + 0.12 * Ord(I = Place)), FadeIn, F);
    if (I = Place) and (Focus <> sfPlaces) then
      StageOutline(X, Y, W, H, 10, 1.6, Col, FadeIn);
    DrawSingerAvatar(Places[I], Col, X + W / 2 - StageW(20), Y + 9, 40, FadeIn);
    StageText(X + W / 2, Y + 53, 18, Places[I].Name, STAGE_WHITE, FadeIn, taCenter, true, W - 10);
    S := IDifficultyTranslated[Places[I].Level];
    if Duet then
    begin
      J := I mod 2;
      if ScreenSong.DuetChange then
        J := 1 - J;
      StageText(X + W / 2, Y + 75, 13, ScreenSong.SelectedDuetName(J), STAGE_AMBER, FadeIn, taCenter, true, W - 10);
      StageText(X + W / 2, Y + 89, 13, S, STAGE_MUTED, FadeIn, taCenter, false, W - 10);
    end
    else
      StageText(X + W / 2, Y + 78, 14, S, STAGE_MUTED, FadeIn, taCenter, false, W - 10);
    if (I <= High(HasMic)) and HasMic[I] then
      StageText(X + W / 2, Y + 103, 13, Format(Language.Translate('SONG_SINGERS_MIC'), [I + 1]), STAGE_TEXT, 0.8 * FadeIn,
          taCenter, false, W - 10)
    else
      StageText(X + W / 2, Y + 103, 13, Language.Translate('SONG_SINGERS_NO_MIC'), STAGE_CORAL, FadeIn, taCenter, true, W - 10);
  end;

  // people
  if Typing then
    S := Language.Translate('SONG_SINGERS_TYPE')
  else
    S := Format(Language.Translate('SONG_SINGERS_WHO'), [Place + 1]);
  StageText(BOX_X + PAD, PEOPLE_Y - 28, 17, S, STAGE_MUTED, FadeIn, taLeft, true, BOX_W - 2 * PAD);
  for I := TopRow * PEOPLE_COLS to Min(SingerCount, (TopRow + PEOPLE_ROWS) * PEOPLE_COLS - 1) do
  begin
    PersonRect(I, X, Y, W, H);
    F := Ord((Focus = sfPeople) and (I = Person));
    if F > 0 then
      Col := STAGE_CORAL
    else
      Col := STAGE_PANEL;
    StageButton(X, Y, W, H, Col, FadeIn, F);
    if I = SingerCount then
    begin
      if Typing then
      begin
        S := NewName;
        if Frac(StageTime) < 0.5 then
          S := S + '|';
        // the end of a long name has to be visible
        while (S <> '') and (StageTextWidth(16, S, true) > W - StageW(16)) do
          S := UTF8Copy(S, 2);
        StageText(X + StageW(8), Y + 9, 16, S, STAGE_WHITE, FadeIn, taLeft, true);
      end
      else
        StageText(X + W / 2, Y + 9, 16, Language.Translate('SONG_SINGERS_NEW'), STAGE_WHITE, FadeIn, taCenter, false, W - 12);
      Continue;
    end;
    J := PlaceOf(SingerAt(I).Name);
    DrawSingerAvatar(SingerAt(I), STAGE_LINE, X + StageW(6), Y + 6, 24, FadeIn);
    StageText(X + StageW(37), Y + 9, 16, SingerAt(I).Name, STAGE_WHITE, FadeIn, taLeft, true,
        W - StageW(43 + 14 * Ord(J >= 0)));
    if J >= 0 then
    begin
      Col := GetPlayerColor(EnsureRange(Ini.PlayerColor[J], 1, Length(IPlayerColorTranslated)));
      StageDisc(X + W - StageW(11), Y + H / 2, 6, STAGE_WHITE, FadeIn);
      StageDisc(X + W - StageW(11), Y + H / 2, 4.8, Col, FadeIn);
    end;
  end;
  // there are more above or below
  if TopRow > 0 then
    StageArrow(BOX_X + BOX_W - PAD - StageW(6), PEOPLE_Y - 16, 5, 2, STAGE_TEXT, FadeIn);
  if SingerCount div PEOPLE_COLS >= TopRow + PEOPLE_ROWS then
    StageArrow(BOX_X + BOX_W - PAD - StageW(24), PEOPLE_Y - 16, 5, 3, STAGE_TEXT, FadeIn);

  StageText(BOX_X + PAD, BOX_Y + BoxH - 60, 15, Message_, STAGE_AMBER, FadeIn, taLeft, true, BOX_W - 2 * PAD);

  HX := BOX_X + PAD;
  if Typing then
  begin
    Hint('Enter', 'A', 'SONG_SINGERS_ADD');
    Hint('Esc', 'B', 'SONG_SINGERS_CANCEL');
    Exit;
  end;
  case Focus of
    sfCount:
      Hint('Arrows', '', 'SONG_SINGERS_CHANGE');
    sfPlaces:
      begin
        Hint('Enter', 'A', 'SONG_SINGERS_CHOOSE');
        Hint('D', 'Y', 'SONG_SINGERS_LEVEL');
      end;
    sfPeople:
      if Person < SingerCount then
      begin
        Hint('Enter', 'A', 'SONG_SINGERS_PUT');
        Hint('Del', 'X', 'SONG_SINGERS_FORGET');
      end
      else
        Hint('Enter', 'A', 'SONG_SINGERS_ADD');
  end;
  Hint('Esc', 'B', 'SONG_SINGERS_DONE');
end;

end.
