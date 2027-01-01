// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * The queue in the song selection: adds the selected song with its singers and
 * shows, sorts and starts the queue.
 *}
unit UScreenSongQueue;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon,
  UQueue,
  UUnicodeUtils;

type
  TQueueFocus = (qfPeople, qfAdd, qfList, qfButtons);
  TQueueButton = (qbStart, qbFair, qbPhones);

  TSongQueuePanel = class
    private
      fVisible: boolean;
      FadeIn:   single;
      Focus:    TQueueFocus;
      Song:     integer; // index of CatSongs.Song, -1: no song is selected
      Chosen:   TQueueNames;
      Limit:    integer;
      Person:   integer; // SingerCount: new singer
      TopRow:   integer;
      Typing:   boolean;
      NewName:  UTF8String;
      Items:    TQueueItems; // of this frame
      Selected: integer;
      TopItem:  integer;
      Moving:   boolean;
      Button:   TQueueButton;
      Message_: UTF8String;
      Phones:   boolean; // the page about the phones is shown
      PhoneButton: integer;
      procedure SetMessage(const S: UTF8String);
      procedure Update;
      function  ChosenIndex(const Name: UTF8String): integer;
      procedure Toggle(const Name: UTF8String);
      procedure PressPerson;
      procedure FinishTyping;
      procedure Add;
      procedure SelectPerson(Index: integer);
      procedure SelectItem(Index: integer);
      procedure RemoveItem;
      procedure Press(B: TQueueButton);
      procedure MoveVertical(Direction: integer);
      procedure MoveHorizontal(Direction: integer);
      procedure PersonRect(I: integer; out X, Y, W, H: single);
      procedure ButtonRect(B: TQueueButton; out X, Y, W, H: single);
      procedure PressPhones(Index: integer);
      procedure PhoneRect(I: integer; out X, Y, W, H: single);
      procedure DrawPhones;
      procedure DrawAdd;
      procedure DrawList;
    public
      procedure Open;
      procedure Close;
      procedure Cancel;
      function  ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean;
      function  ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
      procedure Draw;
      property  Visible: boolean read fVisible;
  end;

implementation

uses
  sdl2,
  Math,
  SysUtils,
  UDisplay,
  UGraphic,
  UIni,
  ULanguage,
  UMain,
  UMusic,
  UQueueHost,
  URemote,
  URenderer,
  UScreenSongSingers,
  USingers,
  USongs,
  UStage;

const
  BOX_X = 60;
  BOX_Y = 48;
  BOX_W = 680;
  BOX_H = 508;

  LEFT_X = BOX_X + 22;
  LEFT_W = 306;
  LIST_X = LEFT_X + LEFT_W + 24;
  LIST_W = BOX_X + BOX_W - 22 - LIST_X;

  COLS = 2;
  ROWS = 5;
  PEOPLE_Y = BOX_Y + 158;
  PERSON_H = 34;
  ADD_Y = PEOPLE_Y + ROWS * (PERSON_H + 6) + 8;
  ADD_H = 38;

  LIST_Y = BOX_Y + 88;
  LIST_ROWS = 7;
  ITEM_H = 42;

  BUTTON_Y = BOX_Y + 424;
  BUTTON_H = 34;

  PHONE_BUTTONS = 4;

  TIMES: UTF8String = #$C3#$97; // the cross to remove a song

function Hit(PX, PY: integer; X, Y, W, H: single): boolean;
begin
  Result := (PX >= X) and (PX < X + W) and (PY >= Y) and (PY < Y + H);
end;

{ state }

procedure TSongQueuePanel.SetMessage(const S: UTF8String);
begin
  Message_ := S;
end;

procedure TSongQueuePanel.Update;
begin
  Items := QueueItems;
  if Items = nil then
  begin
    Moving := false;
    if Focus = qfList then
      Focus := qfButtons;
  end;
  SelectItem(Selected);
end;

procedure TSongQueuePanel.Open;
begin
  SingersFromPlayers;
  Song := -1;
  if (CatSongs.VisibleSongs > 0) and InRange(ScreenSong.Interaction, 0, High(CatSongs.Song)) and
      not CatSongs.Song[ScreenSong.Interaction].Main then
    Song := ScreenSong.Interaction;
  SetLength(Chosen, 0);
  Limit := QueueSingerLimit;
  Person := 0;
  TopRow := 0;
  Typing := false;
  Moving := false;
  Selected := 0;
  TopItem := 0;
  Button := qbStart;
  Phones := false;
  PhoneButton := 0;
  SetMessage('');
  if Song >= 0 then
    Focus := qfPeople
  else
    Focus := qfList;
  FadeIn := 0;
  fVisible := true;
  Update;
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSongQueuePanel.Cancel;
begin
  if Typing then
    SetTextInput(false);
  Typing := false;
  Moving := false;
  fVisible := false;
end;

procedure TSongQueuePanel.Close;
begin
  SingersSave;
  QueueSaveIfChanged;
  Cancel;
  AudioPlayback.PlaySound(SoundLib.Back);
end;

function TSongQueuePanel.ChosenIndex(const Name: UTF8String): integer;
begin
  for Result := 0 to High(Chosen) do
    if UTF8CompareText(Chosen[Result], Name) = 0 then
      Exit;
  Result := -1;
end;

procedure TSongQueuePanel.Toggle(const Name: UTF8String);
var
  I: integer;
begin
  I := ChosenIndex(Name);
  SetMessage('');
  if I >= 0 then
  begin
    for I := I to High(Chosen) - 1 do
      Chosen[I] := Chosen[I + 1];
    SetLength(Chosen, Length(Chosen) - 1);
  end
  else if Length(Chosen) >= Limit then
  begin
    if Limit = 1 then
      SetMessage(Language.Translate('QUEUE_LIMIT_ONE'))
    else
      SetMessage(Format(Language.Translate('QUEUE_LIMIT'), [Limit]));
  end
  else
  begin
    SetLength(Chosen, Length(Chosen) + 1);
    Chosen[High(Chosen)] := Name;
  end;
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSongQueuePanel.SelectPerson(Index: integer);
var
  Row: integer;
begin
  Person := EnsureRange(Index, 0, SingerCount);
  Row := Person div COLS;
  TopRow := EnsureRange(TopRow, Row - ROWS + 1, Row);
end;

procedure TSongQueuePanel.SelectItem(Index: integer);
begin
  Selected := EnsureRange(Index, 0, Max(0, High(Items)));
  TopItem := EnsureRange(TopItem, Selected - LIST_ROWS + 1, Selected);
  TopItem := EnsureRange(TopItem, 0, Max(0, Length(Items) - LIST_ROWS));
end;

procedure TSongQueuePanel.PressPerson;
begin
  if Person < SingerCount then
    Toggle(SingerAt(Person).Name)
  else
  begin
    Typing := true;
    NewName := '';
    SetMessage('');
    SetTextInput(true);
  end;
end;

procedure TSongQueuePanel.FinishTyping;
begin
  NewName := Trim(NewName);
  if NewName = '' then
    SetMessage(Language.Translate('SONG_SINGERS_NO_NAME'))
  else if IsPlaceholderName(NewName) then
    SetMessage(Format(Language.Translate('SONG_SINGERS_BAD_NAME'), [NewName]))
  else
  begin
    if SingerFind(NewName) < 0 then
      SingerRemember(NewName, '', 1);
    Typing := false;
    SetTextInput(false);
    SelectPerson(SingerFind(NewName));
    if ChosenIndex(NewName) < 0 then
      Toggle(SingerAt(Person).Name);
  end;
end;

procedure TSongQueuePanel.Add;
var
  Place: integer;
begin
  if Song < 0 then
    Exit;
  with CatSongs.Song[Song] do
    Place := QueueAdd(SongKey(CatSongs.Song[Song]), Artist, Title, Seconds, Chosen, '');
  if Place < 0 then
  begin
    SetMessage(Language.Translate('QUEUE_FULL'));
    Exit;
  end;
  SetMessage(Format(Language.Translate('QUEUE_ADDED'), [CatSongs.Song[Song].Title, Place + 1]));
  SetLength(Chosen, 0);
  Update;
  SelectItem(Place);
  AudioPlayback.PlaySound(SoundLib.Start);
end;

procedure TSongQueuePanel.RemoveItem;
begin
  if (Focus <> qfList) or (Items = nil) then
    Exit;
  SetMessage(Format(Language.Translate('QUEUE_REMOVED'), [Items[Selected].Title]));
  QueueRemove(Items[Selected].Id);
  Moving := false;
  Update;
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSongQueuePanel.Press(B: TQueueButton);
begin
  Button := B;
  Focus := qfButtons;
  case B of
    qbStart:
      if Items = nil then
        SetMessage(Language.Translate('QUEUE_EMPTY'))
      else
      begin
        Close;
        ScreenSong.StopMusicPreview;
        Display.FadeTo(@ScreenNext);
      end;
    qbFair:
      begin
        QueueSetFair(not QueueFair);
        if QueueFair then
          SetMessage(Language.Translate('QUEUE_FAIR_ON_HINT'))
        else
          SetMessage(Language.Translate('QUEUE_FAIR_OFF_HINT'));
        Update;
        AudioPlayback.PlaySound(SoundLib.Change);
      end;
    qbPhones:
      begin
        Phones := true;
        PhoneButton := 0;
        SetMessage('');
        AudioPlayback.PlaySound(SoundLib.Change);
      end;
  end;
end;

procedure TSongQueuePanel.PressPhones(Index: integer);
begin
  PhoneButton := Index;
  SetMessage('');
  case Index of
    0:
      if RemoteActive then
        PhonesTurnOff
      else if not PhonesTurnOn then
        SetMessage(Language.Translate('PHONES_FAILED'));
    1: SetQueueNotice(not QueueNoticeOn);
    2:
      begin
        PhonesNewCode;
        SetMessage(Language.Translate('PHONES_NEW_CODE_HINT'));
      end;
    3: Phones := false;
  end;
  AudioPlayback.PlaySound(SoundLib.Change);
end;

{ input }

procedure TSongQueuePanel.MoveVertical(Direction: integer);
begin
  case Focus of
    qfPeople:
      if (Direction < 0) and (Person >= COLS) then
        SelectPerson(Person - COLS)
      else if Direction > 0 then
        if Person div COLS < SingerCount div COLS then
          SelectPerson(Person + COLS)
        else
          Focus := qfAdd;
    qfAdd:
      if Direction < 0 then
      begin
        Focus := qfPeople;
        SelectPerson((SingerCount div COLS) * COLS);
      end
      else
      begin
        Focus := qfButtons;
        Button := qbStart;
      end;
    qfList:
      if Moving then
      begin
        QueueMove(Items[Selected].Id, EnsureRange(Selected + Direction, 0, High(Items)));
        Items := QueueItems;
        SelectItem(Selected + Direction);
      end
      else if (Direction > 0) and (Selected = High(Items)) then
      begin
        Focus := qfButtons;
        Button := qbFair;
      end
      else
        SelectItem(Selected + Direction);
    qfButtons:
      if Direction < 0 then
        if (Song >= 0) and ((Button = qbStart) or (Items = nil)) then
          Focus := qfAdd
        else if Items <> nil then
          Focus := qfList;
  end;
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TSongQueuePanel.MoveHorizontal(Direction: integer);
begin
  case Focus of
    qfPeople:
      if (Direction < 0) and (Person mod COLS > 0) then
        SelectPerson(Person - 1)
      else if Direction > 0 then
        if (Person mod COLS < COLS - 1) and (Person < SingerCount) then
          SelectPerson(Person + 1)
        else if Items <> nil then
          Focus := qfList;
    qfAdd:
      if (Direction > 0) and (Items <> nil) then
        Focus := qfList;
    qfList:
      if (Direction < 0) and (Song >= 0) and not Moving then
        Focus := qfPeople;
    qfButtons:
      Button := TQueueButton(EnsureRange(Ord(Button) + Direction, 0, Ord(High(TQueueButton))));
  end;
  AudioPlayback.PlaySound(SoundLib.Change);
end;

function TSongQueuePanel.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean;
begin
  Result := true;
  if not PressedDown then
    Exit;
  Update;

  if Typing then
  begin
    if (CharCode <> 0) and IsPrintableChar(CharCode) then
    begin
      if LengthUTF8(NewName) < MAX_SINGER_NAME then
        NewName := NewName + UCS4ToUTF8String(CharCode);
      SetMessage('');
    end
    else case PressedKey of
      SDLK_BACKSPACE:
        NewName := UTF8Copy(NewName, 1, Max(0, LengthUTF8(NewName) - 1));
      SDLK_RETURN:
        FinishTyping;
      SDLK_ESCAPE:
        begin
          Typing := false;
          SetMessage('');
          SetTextInput(false);
          AudioPlayback.PlaySound(SoundLib.Back);
        end;
    end;
    Exit;
  end;

  if Phones then
  begin
    case PressedKey of
      SDLK_ESCAPE, SDLK_BACKSPACE: PressPhones(3);
      SDLK_RETURN: PressPhones(PhoneButton);
      SDLK_U, SDLK_F15: Close;
      SDLK_UP, SDLK_LEFT, SDLK_DOWN, SDLK_RIGHT:
        begin
          if (PressedKey = SDLK_UP) or (PressedKey = SDLK_LEFT) then
            PhoneButton := Max(0, PhoneButton - 1)
          else
            PhoneButton := Min(PHONE_BUTTONS - 1, PhoneButton + 1);
          AudioPlayback.PlaySound(SoundLib.Change);
        end;
    end;
    Exit;
  end;

  case PressedKey of
    SDLK_ESCAPE, SDLK_BACKSPACE:
      if Moving then
        Moving := false
      else
        Close;
    SDLK_U, SDLK_F15:
      Close;
    SDLK_A: // without going to the button
      Add;
    SDLK_RETURN:
      case Focus of
        qfPeople:  PressPerson;
        qfAdd:     Add;
        qfList:
          begin
            Moving := not Moving;
            AudioPlayback.PlaySound(SoundLib.Change);
          end;
        qfButtons: Press(Button);
      end;
    SDLK_UP:    MoveVertical(-1);
    SDLK_DOWN:  MoveVertical(1);
    SDLK_LEFT:  MoveHorizontal(-1);
    SDLK_RIGHT: MoveHorizontal(1);
    SDLK_DELETE, SDLK_R: // X of a controller is R
      RemoveItem;
  end;
end;

function TSongQueuePanel.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
var
  I: integer;
  B: TQueueButton;
  RX, RY, RW, RH: single;
begin
  Result := true;
  if BtnDown and (MouseButton = SDL_BUTTON_RIGHT) then
    Exit(ParseInput(SDLK_ESCAPE, 0, true));
  if Typing then
    Exit;
  if Phones then
  begin
    for I := 0 to PHONE_BUTTONS - 1 do
    begin
      PhoneRect(I, RX, RY, RW, RH);
      if Hit(X, Y, RX, RY, RW, RH) then
      begin
        PhoneButton := I;
        if BtnDown and (MouseButton = SDL_BUTTON_LEFT) then
          PressPhones(I);
        Exit;
      end;
    end;
    if BtnDown and (MouseButton = SDL_BUTTON_LEFT) and not Hit(X, Y, BOX_X, BOX_Y, BOX_W, BOX_H) then
      Close;
    Exit;
  end;
  Update;
  if BtnDown and ((MouseButton = SDL_BUTTON_WHEELDOWN) or (MouseButton = SDL_BUTTON_WHEELUP)) then
  begin
    I := IfThen(MouseButton = SDL_BUTTON_WHEELDOWN, 1, -1);
    if Focus = qfPeople then
      TopRow := EnsureRange(TopRow + I, 0, Max(0, SingerCount div COLS - ROWS + 1))
    else if Focus = qfList then
    begin
      SelectItem(Selected + I);
      Moving := false;
    end;
    Exit;
  end;
  if BtnDown and (MouseButton <> SDL_BUTTON_LEFT) then
    Exit;
  // the mouse moves a little while clicking
  if Moving and not BtnDown then
    Exit;

  if Song >= 0 then
  begin
    for I := TopRow * COLS to Min(SingerCount, (TopRow + ROWS) * COLS - 1) do
    begin
      PersonRect(I, RX, RY, RW, RH);
      if Hit(X, Y, RX, RY, RW, RH) then
      begin
        Focus := qfPeople;
        Person := I;
        Moving := false;
        if BtnDown then
          PressPerson;
        Exit;
      end;
    end;
    if Hit(X, Y, LEFT_X, ADD_Y, LEFT_W, ADD_H) then
    begin
      Focus := qfAdd;
      Moving := false;
      if BtnDown then
        Add;
      Exit;
    end;
  end;
  for I := TopItem to Min(High(Items), TopItem + LIST_ROWS - 1) do
    if Hit(X, Y, LIST_X, LIST_Y + (I - TopItem) * (ITEM_H + 4), LIST_W, ITEM_H) then
    begin
      Focus := qfList;
      if Moving then
      begin
        // the second click is the new place
        QueueMove(Items[Selected].Id, I);
        Moving := false;
        Update;
        SelectItem(I);
        AudioPlayback.PlaySound(SoundLib.Change);
        Exit;
      end;
      Selected := I;
      if BtnDown then
        if X > LIST_X + LIST_W - StageW(30) then
          RemoveItem
        else
          ParseInput(SDLK_RETURN, 0, true);
      Exit;
    end;
  for B := Low(B) to High(B) do
  begin
    ButtonRect(B, RX, RY, RW, RH);
    if Hit(X, Y, RX, RY, RW, RH) then
    begin
      Focus := qfButtons;
      Button := B;
      Moving := false;
      if BtnDown then
        Press(B);
      Exit;
    end;
  end;
  if BtnDown and not Hit(X, Y, BOX_X, BOX_Y, BOX_W, BOX_H) then
    Close;
end;

{ drawing }

procedure TSongQueuePanel.PersonRect(I: integer; out X, Y, W, H: single);
begin
  W := (LEFT_W - (COLS - 1) * 8) / COLS;
  X := LEFT_X + (I mod COLS) * (W + 8);
  Y := PEOPLE_Y + (I div COLS - TopRow) * (PERSON_H + 6);
  H := PERSON_H;
end;

procedure TSongQueuePanel.ButtonRect(B: TQueueButton; out X, Y, W, H: single);
const
  GAP = 10;
begin
  W := (BOX_W - 44 - 2 * GAP) / 3;
  X := LEFT_X + Ord(B) * (W + GAP);
  Y := BUTTON_Y;
  H := BUTTON_H;
end;

procedure TSongQueuePanel.PhoneRect(I: integer; out X, Y, W, H: single);
begin
  X := LEFT_X;
  W := 286;
  H := 36;
  Y := BOX_Y + 272 + I * (H + 8);
end;

procedure TSongQueuePanel.DrawPhones;
const
  QR_SIZE = 300;
var
  I: integer;
  X, Y, W, H, F: single;
  Col: TRGB;
  S: UTF8String;

  procedure Line(const Caption, Value: UTF8String; Size: single);
  begin
    StageText(LEFT_X, Y, 15, Caption, STAGE_MUTED, FadeIn, taLeft, true, 290);
    StageText(LEFT_X, Y + 18, Size, Value, STAGE_WHITE, FadeIn, taLeft, true, 290);
    Y := Y + 54;
  end;

begin
  Y := BOX_Y + 64;
  X := BOX_X + BOX_W - 24 - StageW(QR_SIZE);
  if not RemoteActive then
  begin
    for I := 1 to 4 do
      StageText(LEFT_X, Y + (I - 1) * 40, 18, Language.Translate('PHONES_ABOUT_' + IntToStr(I)), STAGE_TEXT, FadeIn, taLeft, false, BOX_W - 44);
  end
  else if PhonesAddress(false) = '' then
    StageText(LEFT_X, Y, 18, Language.Translate('PHONES_NO_NETWORK'), STAGE_CORAL, FadeIn, taLeft, true, BOX_W - 44)
  else
  begin
    Line(Language.Translate('PHONES_SCAN'), PhonesAddress(false), 20);
    Line(Language.Translate('PHONES_CODE'), PhonesCode, 24);
    Line(Language.Translate('PHONES_PIN'), PhonesPin, 24);
    DrawPhonesQr(X, BOX_Y + 84, QR_SIZE, FadeIn);
  end;
  for I := 0 to PHONE_BUTTONS - 1 do
  begin
    PhoneRect(I, X, Y, W, H);
    F := Ord(I = PhoneButton);
    if F > 0 then
      Col := STAGE_CORAL
    else
      Col := STAGE_PANEL;
    StageButton(X, Y, W, H, Col, FadeIn, F);
    case I of
      0: if RemoteActive then
           S := 'PHONES_TURN_OFF'
         else
           S := 'PHONES_TURN_ON';
      1: if QueueNoticeOn then
           S := 'PHONES_NOTICE_ON'
         else
           S := 'PHONES_NOTICE_OFF';
      2: S := 'PHONES_NEW_CODE';
    else
      S := 'PHONES_BACK';
    end;
    StageText(X + W / 2, Y + 9, 17, Language.Translate(S), STAGE_WHITE, FadeIn, taCenter, true, W - 14);
  end;
end;

procedure TSongQueuePanel.DrawAdd;
var
  I, N: integer;
  X, Y, W, H, F: single;
  Col: TRGB;
  S: UTF8String;
begin
  if Song < 0 then
  begin
    StageText(LEFT_X, LIST_Y, 17, Language.Translate('QUEUE_NO_SONG'), STAGE_MUTED, FadeIn, taLeft, false, LEFT_W);
    Exit;
  end;
  with CatSongs.Song[Song] do
  begin
    StageText(LEFT_X, BOX_Y + 66, 22, Title, STAGE_WHITE, FadeIn, taLeft, true, LEFT_W);
    StageText(LEFT_X, BOX_Y + 93, 16, Artist, STAGE_MUTED, FadeIn, taLeft, false, LEFT_W);
  end;
  if Typing then
    S := Language.Translate('SONG_SINGERS_TYPE')
  else
    S := Language.Translate('QUEUE_WHO');
  StageText(LEFT_X, PEOPLE_Y - 27, 16, S, STAGE_MUTED, FadeIn, taLeft, true, LEFT_W - StageW(40));
  if TopRow > 0 then
    StageArrow(LEFT_X + LEFT_W - StageW(24), PEOPLE_Y - 16, 5, 2, STAGE_TEXT, FadeIn);
  if SingerCount div COLS >= TopRow + ROWS then
    StageArrow(LEFT_X + LEFT_W - StageW(8), PEOPLE_Y - 16, 5, 3, STAGE_TEXT, FadeIn);

  for I := TopRow * COLS to Min(SingerCount, (TopRow + ROWS) * COLS - 1) do
  begin
    PersonRect(I, X, Y, W, H);
    F := Ord((Focus = qfPeople) and (I = Person));
    N := -1;
    if I < SingerCount then
      N := ChosenIndex(SingerAt(I).Name);
    if F > 0 then
      Col := STAGE_CORAL
    else if N >= 0 then
      Col := StageMix(STAGE_PANEL, STAGE_TEAL, 0.45)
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
        while (S <> '') and (StageTextWidth(16, S, true) > W - StageW(16)) do
          S := UTF8Copy(S, 2);
        StageText(X + StageW(8), Y + 8, 16, S, STAGE_WHITE, FadeIn, taLeft, true);
      end
      else
        StageText(X + W / 2, Y + 8, 16, Language.Translate('SONG_SINGERS_NEW'), STAGE_WHITE, FadeIn, taCenter, false, W - 12);
      Continue;
    end;
    DrawSingerAvatar(SingerAt(I), STAGE_LINE, X + StageW(6), Y + 5, 24, FadeIn);
    StageText(X + StageW(37), Y + 8, 16, SingerAt(I).Name, STAGE_WHITE, FadeIn, taLeft, true, W - StageW(43 + 22 * Ord(N >= 0)));
    if N >= 0 then
    begin
      StageDisc(X + W - StageW(15), Y + H / 2, 9, STAGE_WHITE, FadeIn);
      StageText(X + W - StageW(15), Y + H / 2 - 8, 14, IntToStr(N + 1), STAGE_INK, FadeIn, taCenter, true);
    end;
  end;

  F := Ord(Focus = qfAdd);
  if F > 0 then
    Col := STAGE_CORAL
  else
    Col := StageMix(STAGE_PANEL, STAGE_CORAL, 0.35);
  StageButton(LEFT_X, ADD_Y, LEFT_W, ADD_H, Col, FadeIn, F);
  if Chosen = nil then
    S := Language.Translate('QUEUE_ADD_ANYONE')
  else
    S := Format(Language.Translate('QUEUE_ADD_FOR'), [QueueNames(Chosen)]);
  StageText(LEFT_X + LEFT_W / 2, ADD_Y + 9, 18, S, STAGE_WHITE, FadeIn, taCenter, true, LEFT_W - 16);
end;

procedure TSongQueuePanel.DrawList;
var
  I: integer;
  Y, F: single;
  Col: TRGB;
  S: UTF8String;
begin
  S := Language.Translate('QUEUE_LIST');
  if Items <> nil then
    S := S + ', ' + Format(Language.Translate('QUEUE_MINUTES'), [QueueMinutes]);
  StageText(LIST_X, BOX_Y + 62, 16, S, STAGE_MUTED, FadeIn, taLeft, true, LIST_W - StageW(40));
  if Items = nil then
    StageText(LIST_X, LIST_Y + 8, 17, Language.Translate('QUEUE_EMPTY'), STAGE_MUTED, FadeIn, taLeft, false, LIST_W);
  if TopItem > 0 then
    StageArrow(LIST_X + LIST_W - StageW(24), BOX_Y + 73, 5, 2, STAGE_TEXT, FadeIn);
  if Length(Items) > TopItem + LIST_ROWS then
    StageArrow(LIST_X + LIST_W - StageW(8), BOX_Y + 73, 5, 3, STAGE_TEXT, FadeIn);
  for I := TopItem to Min(High(Items), TopItem + LIST_ROWS - 1) do
  begin
    Y := LIST_Y + (I - TopItem) * (ITEM_H + 4);
    F := Ord((Focus = qfList) and (I = Selected));
    Col := STAGE_PANEL;
    if F > 0 then
      if Moving then
        Col := StageMix(STAGE_AMBER, STAGE_INK, 0.35)
      else
        Col := STAGE_CORAL;
    StageButton(LIST_X, Y, LIST_W, ITEM_H, Col, FadeIn, F);
    StageText(LIST_X + StageW(18), Y + 11, 18, IntToStr(I + 1), STAGE_WHITE, 0.8 * FadeIn, taCenter, true);
    StageText(LIST_X + StageW(36), Y + 3, 17, Items[I].Title, STAGE_WHITE, FadeIn, taLeft, true, LIST_W - StageW(70));
    StageText(LIST_X + StageW(36), Y + 22, 14, QueueNames(Items[I].Singers), STAGE_TEXT, 0.8 * FadeIn, taLeft, false, LIST_W - StageW(70));
    if F > 0 then
      if Moving then
      begin
        StageArrow(LIST_X + LIST_W - StageW(16), Y + 14, 5, 2, STAGE_WHITE, FadeIn);
        StageArrow(LIST_X + LIST_W - StageW(16), Y + 28, 5, 3, STAGE_WHITE, FadeIn);
      end
      else
        StageText(LIST_X + LIST_W - StageW(16), Y + 9, 20, TIMES, STAGE_WHITE, FadeIn, taCenter, true);
  end;
end;

procedure TSongQueuePanel.Draw;
var
  B: TQueueButton;
  X, Y, W, H, F, HX: single;
  Col: TRGB;
  S: UTF8String;

  procedure Hint(const Key, Pad, Caption: string);
  begin
    HX := HX + StageHint(HX, BOX_Y + BOX_H - 30, Key, Pad, Language.Translate(Caption), FadeIn);
  end;

begin
  Renderer.ClearFrameBuffer(CLEAR_DEPTH);
  Renderer.Blend := true;
  FadeIn := Approach(FadeIn, 1, 14);
  Update;

  StageRect(0, 0, 800, 600, 0, STAGE_INK, 0.62 * FadeIn);
  StageShadow(BOX_X, BOX_Y + 8, BOX_W, BOX_H, 50, STAGE_BLACK, 0.6 * FadeIn);
  StageRect(BOX_X, BOX_Y, BOX_W, BOX_H, 16, STAGE_INK2, FadeIn);
  StageText(BOX_X + BOX_W - 22, BOX_Y + 25, 16, Message_, STAGE_AMBER, FadeIn, taRight, true, BOX_W - 160);
  HX := LEFT_X;
  if Phones then
  begin
    StageText(LEFT_X, BOX_Y + 16, 28, Language.Translate('PHONES_TITLE'), STAGE_TEXT, FadeIn, taLeft, true);
    DrawPhones;
    Hint('Enter', 'A', 'SONG_FILTER_CHOOSE');
    Hint('Esc', 'B', 'PHONES_BACK');
    Exit;
  end;
  StageText(LEFT_X, BOX_Y + 16, 28, Language.Translate('QUEUE_TITLE'), STAGE_TEXT, FadeIn, taLeft, true);
  DrawAdd;
  DrawList;

  for B := Low(B) to High(B) do
  begin
    ButtonRect(B, X, Y, W, H);
    F := Ord((Focus = qfButtons) and (B = Button));
    if F > 0 then
      Col := STAGE_CORAL
    else
      Col := STAGE_PANEL;
    StageButton(X, Y, W, H, Col, FadeIn, F);
    case B of
      qbStart: S := Language.Translate('QUEUE_START_QUEUE');
      qbFair:
        if QueueFair then
          S := Language.Translate('QUEUE_FAIR_ON')
        else
          S := Language.Translate('QUEUE_FAIR_OFF');
      qbPhones:
        if RemoteActive then
          S := Format(Language.Translate('PHONES_ON'), [RemotePhones])
        else
          S := Language.Translate('PHONES_OFF');
    end;
    StageText(X + W / 2, Y + 8, 16, S, STAGE_WHITE, FadeIn, taCenter, true, W - 12);
  end;

  if Typing then
  begin
    Hint('Enter', 'A', 'SONG_SINGERS_ADD');
    Hint('Esc', 'B', 'SONG_SINGERS_CANCEL');
    Exit;
  end;
  case Focus of
    qfPeople:
      Hint('Enter', 'A', 'QUEUE_HINT_CHOOSE');
    qfAdd:
      Hint('Enter', 'A', 'SONG_SINGERS_ADD');
    qfList:
      if Moving then
      begin
        Hint('Arrows', '', 'QUEUE_HINT_MOVE');
        Hint('Enter', 'A', 'SONG_SINGERS_DONE');
        Exit;
      end
      else
      begin
        Hint('Enter', 'A', 'QUEUE_HINT_MOVE');
        Hint('Del', 'X', 'SONG_SINGERS_FORGET');
      end;
    qfButtons:
      Hint('Enter', 'A', 'SONG_FILTER_CHOOSE');
  end;
  if (Song >= 0) and (Focus <> qfAdd) then
    Hint('A', '', 'QUEUE_HINT_ADD');
  Hint('Esc', 'B', 'SONG_SINGERS_DONE');
end;

end.
