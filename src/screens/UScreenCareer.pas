// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * "Headliner", the career for one singer: everything between the songs.
 * The rules are in UCareer, the songs are sung with UCareerStage.
 *
 * Each page is drawn from scratch and registers what can be selected (Area). The keys move
 * between these areas, so there is no navigation to write for a page.
 *}
unit UScreenCareer;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  Classes,
  UCareer,
  UCommon,
  UConfetti,
  UMenu,
  UMusic,
  UPath,
  USingers,
  USong,
  UStage,
  UUnicodeUtils;

type
  TCareerPage = (cgList, cgNew, cgPhase, cgSongs, cgVoice);

  TAreaId = (aiNone, aiGo, aiOption, aiBook, aiSlot, aiPrep, aiRehearse, aiFill, aiRow, aiFilter, aiEncore, aiCareer,
      aiNew, aiName, aiType, aiLevel, aiRecord, aiForget);

  TArea = record
    Id:  TAreaId;
    Sub: integer;
    X, Y, W, H: single;
  end;

  TScreenCareer = class(TMenu)
    private
      Page:    TCareerPage;
      Career:  TCareer;
      FileId:  string;
      Age:     single; // of this page
      Areas:   array of TArea;
      FocusId: TAreaId;
      FocusSub: integer;
      Message_: UTF8String;
      MessageAge: single;
      Confetti: TConfetti;
      { all careers }
      Saved:   array of record
        Id: string;
        Career: TCareer;
      end;
      AskForget: integer;
      { new career }
      NewName, Typed: UTF8String;
      NewLevel: integer;
      NewRecord, Typing: boolean;
      { songs }
      AllSongs: TCareerSongs;
      Picks:   array of integer; // indices of the songs of the career
      PickRoom: array of single;
      PickSlot: integer; // -1: rehearsal
      Filter:  integer;
      Search:  UTF8String;
      Top:     integer;
      { players before the career }
      OldPlayers: integer;
      OldSingers: array[0..5] of TSinger;
      Changed: boolean; // other players are set up
      { recording }
      Voice:   TAudioPlaybackStream;
      Peaks:   array of single;
      PlayLength: single;
      Playing: boolean;

      function  Area(Id: TAreaId; Sub: integer; X, Y, W, H: single): single;
      function  Button_(Id: TAreaId; Sub: integer; X, Y, W, H: single; const Caption: UTF8String; const Col: TRGB): boolean;
      procedure Move(DX, DY: integer);
      procedure Activate;
      procedure Back;
      procedure GoTo_(NewPage: TCareerPage);
      procedure Say(const Text: UTF8String);

      procedure CollectSongs;
      procedure LoadAll;
      procedure FreeAll;
      procedure Save;
      function  CareerDir: IPath;
      function  Recording: IPath;
      procedure UseSinger;
      procedure RestoreSingers;
      procedure StartNew;
      procedure Forget;
      procedure Sing_(Kind: integer);
      procedure FillSlots;
      procedure OpenPicker(Slot: integer);
      procedure UpdatePicks;
      procedure Pick(Index: integer);
      procedure StartReplay;
      procedure StopReplay;

      function  Fill(const S: UTF8String): UTF8String;
      function  VenueName(Venue: integer): UTF8String;
      function  WishText(const Wish: TWish): UTF8String;
      function  ReasonText(const Reason: TReason): UTF8String;
      function  TitleOf(const Key: UTF8String): UTF8String;
      function  SongOf(const Key: UTF8String): TSong;
      procedure DrawCover(const Key: UTF8String; X, Y, H: single);
      procedure Header(const Title: UTF8String);
      procedure Chip(var X: single; Y: single; const S: UTF8String; const Col: TRGB; Strong: boolean);
      procedure DrawWishes(const Gig: TGig; X, Y, W: single; KnownSecret, Checked: boolean);
      procedure DrawReasons(const Reasons: TReasons; X, Y, W: single; Max_: integer);
      procedure DrawTraits(const Song: TCareerSong; X, Y: single);
      procedure DrawList;
      procedure DrawNew;
      procedure DrawStory;
      procedure DrawBookings;
      procedure DrawSet;
      procedure DrawBetween;
      procedure DrawEncore;
      procedure DrawResult;
      procedure DrawReplay;
      procedure DrawDone;
      procedure DrawSongs;
      procedure DrawVoice;
    public
      constructor Create; override;
      destructor Destroy; override;
      // from the main menu
      procedure Open;
      // called by UCareerStage
      procedure SongEnded;
      {$IFDEF DEVDRIVER}
      // plays by itself up to this gig, 0-based
      procedure Skip(ToGig: integer; Perf: single);
      // what somebody in a hurry would press
      procedure Step;
      function  Reached(Gig: integer): boolean;
      function  Status: UTF8String;
      {$ENDIF}
      function  ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean; override;
      function  ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean; override;
      procedure OnShow; override;
      procedure OnHide; override;
      function  Draw: boolean; override;
  end;

implementation

uses
  Math,
  sdl2,
  SysUtils,
  UCareerStage,
  UCoverCache,
  UDisplay,
  UFilesystem,
  UGraphic,
  UIni,
  ULanguage,
  ULog,
  UMain,
  UNote,
  UPlatform,
  URecord,
  URenderer,
  UScreenSongBoard,
  UScreenSongSingers,
  USongs,
  USongTraits;

const
  MARGIN = 40;
  INNER  = 800 - 2 * MARGIN;
  PICK_ROWS = 9;
  PICK_Y = 158;
  PICK_H = 40;
  TONES: array[0..11] of string = ('C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B');

function Tr(const Key: string): UTF8String;
begin
  Result := Language.Translate('CAREER_' + Key);
end;

function Number(Value: integer): UTF8String;
var
  I: integer;
begin
  Result := IntToStr(Abs(Value));
  I := Length(Result) - 2;
  while I > 1 do
  begin
    Insert(',', Result, I);
    Dec(I, 3);
  end;
  if Value < 0 then
    Result := UCS4ToUTF8String(UCS4Char($2212)) + Result;
end;

function ToneName(Tone: integer): UTF8String;
begin
  Result := TONES[Tone mod 12] + IntToStr(2 + Tone div 12);
end;

constructor TScreenCareer.Create;
begin
  inherited Create;
  Page := cgList;
  AskForget := -1;
end;

destructor TScreenCareer.Destroy;
begin
  FreeAll;
  inherited;
end;

{ files }

function TScreenCareer.CareerDir: IPath;
begin
  Result := Platform.GetGameUserPath.Append('careers');
end;

function TScreenCareer.Recording: IPath;
begin
  Result := CareerDir.Append(FileId + '.wav');
end;

procedure TScreenCareer.FreeAll;
var
  I: integer;
begin
  for I := 0 to High(Saved) do
    Saved[I].Career.Free;
  SetLength(Saved, 0);
  Career := nil;
end;

procedure TScreenCareer.LoadAll;
var
  Iter: IFileIterator;
  List: TStringList;
  Stream: TBinaryFileStream;
  Name: IPath;
  C: TCareer;
begin
  FreeAll;
  List := TStringList.Create;
  try
    Iter := FileSystem.FileFind(CareerDir.Append('*.career'), 0);
    while Iter.HasNext do
    begin
      Name := Iter.Next.Name;
      C := TCareer.Create;
      try
        Stream := TBinaryFileStream.Create(CareerDir.Append(Name), fmOpenRead or fmShareDenyWrite);
        try
          List.LoadFromStream(Stream);
        finally
          Stream.Free;
        end;
        C.SetSongs(Copy(AllSongs));
        if not C.Load(List) then
          FreeAndNil(C);
      except
        on E: Exception do
        begin
          Log.LogError('The career ' + Name.ToNative + ' could not be loaded: ' + E.Message, 'TScreenCareer.LoadAll');
          FreeAndNil(C);
        end;
      end;
      if C <> nil then
      begin
        SetLength(Saved, Length(Saved) + 1);
        Saved[High(Saved)].Id := Name.SetExtension('').ToNative;
        Saved[High(Saved)].Career := C;
      end;
    end;
  finally
    List.Free;
  end;
end;

procedure TScreenCareer.Save;
var
  List: TStringList;
  Stream: TBinaryFileStream;
  Temp, Target: IPath;
begin
  if Career = nil then
    Exit;
  List := TStringList.Create;
  try
    try
      if not CareerDir.Exists then
        CareerDir.CreateDirectory(true);
      Career.Save(List);
      Target := CareerDir.Append(FileId + '.career');
      Temp := CareerDir.Append(FileId + '.tmp');
      Stream := TBinaryFileStream.Create(Temp, fmCreate);
      try
        List.SaveToStream(Stream);
      finally
        Stream.Free;
      end;
      // the old file is only replaced by a complete one
      if Target.Exists then
        Target.DeleteFile;
      FileSystem.RenameFile(Temp, Target);
    except
      on E: Exception do
      begin
        Log.LogError('The career could not be saved: ' + E.Message, 'TScreenCareer.Save');
        Say(Tr('NOT_SAVED'));
      end;
    end;
  finally
    List.Free;
  end;
end;

procedure TScreenCareer.Forget;
begin
  if (FocusId <> aiCareer) or not InRange(FocusSub, 0, High(Saved)) then
    Exit;
  if AskForget <> FocusSub then
  begin
    AskForget := FocusSub;
    Say(Format(Tr('FORGET_ASK'), [Saved[FocusSub].Career.Name]));
    Exit;
  end;
  CareerDir.Append(Saved[FocusSub].Id + '.career').DeleteFile;
  if CareerDir.Append(Saved[FocusSub].Id + '.wav').Exists then
    CareerDir.Append(Saved[FocusSub].Id + '.wav').DeleteFile;
  AskForget := -1;
  MessageAge := 99;
  LoadAll;
  FocusSub := 0;
  AudioPlayback.PlaySound(SoundLib.Back);
  if Length(Saved) = 0 then
    GoTo_(cgNew);
end;

{ songs }

procedure TScreenCareer.CollectSongs;
var
  I, N: integer;
  S: TSong;
  Seen: TStringList;
begin
  SetLength(AllSongs, Length(CatSongs.Song));
  N := 0;
  Seen := TStringList.Create;
  try
    Seen.Sorted := true;
    Seen.CaseSensitive := true;
    for I := 0 to High(CatSongs.Song) do
    begin
      S := CatSongs.Song[I];
      // rap has no notes that could be hit
      if S.Main or S.isDuet or S.Relative or (S.Difficulty <= 0) or (Seen.IndexOf(CareerKey(S)) >= 0) then
        Continue;
      Seen.Add(CareerKey(S));
      with AllSongs[N] do
      begin
        Key := CareerKey(S);
        Title := S.Title;
        Artist := S.Artist;
        Year := S.Year;
        Stars := DifficultyStars(S.Difficulty);
        Pace := S.Pace;
        Mood := S.Mood;
        LongNote := S.LongNote;
        Families := S.GenreFamilies;
      end;
      Inc(N);
    end;
  finally
    Seen.Free;
  end;
  SetLength(AllSongs, N);
end;

function TScreenCareer.SongOf(const Key: UTF8String): TSong;
var
  I: integer;
begin
  for I := 0 to High(CatSongs.Song) do
    if not CatSongs.Song[I].Main and not CatSongs.Song[I].isDuet and (CareerKey(CatSongs.Song[I]) = Key) then
      Exit(CatSongs.Song[I]);
  Result := nil;
end;

function TScreenCareer.TitleOf(const Key: UTF8String): UTF8String;
begin
  Result := Copy(Key, Pos(#9, Key) + 1, MaxInt);
end;

procedure TScreenCareer.DrawCover(const Key: UTF8String; X, Y, H: single);
var
  Song: TSong;
  State: TCoverState;
  Average: TRGB;
  Texture: TTexture;
begin
  StageRect(X, Y, StageW(H), H, H * 0.075, STAGE_INK2);
  Texture := nil;
  Song := SongOf(Key);
  if (Song <> nil) and Song.Cover.IsSet then
    Texture := CoverCacheGet(Song.Path.Append(Song.Cover), COVER_SMALL, State, Average);
  if Texture <> nil then
    StageTexture(Texture, X, Y, StageW(H), H)
  else
    StageText(X + StageW(H) / 2, Y + H * 0.16, H * 0.55, UTF8UpperCase(UTF8Copy(TitleOf(Key), 1, 1)), STAGE_MUTED, 0.7, taCenter, true);
end;

{ players }

// the career is for one singer
procedure TScreenCareer.UseSinger;
var
  One: array[0..0] of TSinger;
  I: integer;
begin
  One[0].Name := Career.Name;
  One[0].Avatar := Career.Avatar;
  One[0].Level := Career.Level;
  if (Ini.Players = 0) and (Ini.Name[0] = One[0].Name) and (Ini.PlayerLevel[0] = One[0].Level) and (PlayersPlay = 1) then
    Exit;
  if not Changed then
  begin
    OldPlayers := Ini.Players;
    for I := 0 to High(OldSingers) do
    begin
      OldSingers[I].Name := Ini.Name[I];
      OldSingers[I].Avatar := Ini.PlayerAvatar[I];
      OldSingers[I].Level := Ini.PlayerLevel[I];
    end;
    Changed := true;
  end;
  PutSingers(0, One);
  PlayersPlay := 1;
end;

procedure TScreenCareer.RestoreSingers;
begin
  if not Changed then
    Exit;
  Changed := false;
  PutSingers(OldPlayers, OldSingers);
  PlayersPlay := IPlayersVals[OldPlayers];
end;

{ flow }

procedure TScreenCareer.Say(const Text: UTF8String);
begin
  Message_ := Text;
  MessageAge := 0;
end;

procedure TScreenCareer.GoTo_(NewPage: TCareerPage);
begin
  Page := NewPage;
  Age := 0;
  FocusId := aiNone;
  FocusSub := 0;
  if Typing or (Page = cgSongs) then
    SetTextInput(Page = cgSongs);
  Typing := false;
  SetLength(Areas, 0);
end;

procedure TScreenCareer.Open;
begin
  CollectSongs;
  if Length(AllSongs) < MIN_CAREER_SONGS then
  begin
    ScreenPopupError.ShowPopup(Format(Tr('TOO_FEW'), [MIN_CAREER_SONGS]));
    Exit;
  end;
  LoadAll;
  Confetti.Clear;
  MessageAge := 99;
  Changed := false;
  NewName := Ini.Name[0];
  if IsPlaceholderName(NewName) then
    NewName := '';
  NewLevel := EnsureRange(Ini.PlayerLevel[0], 0, 2);
  NewRecord := false;
  SingersFromPlayers;
  if (NewName = '') and (SingerCount > 0) then
    NewName := SingerAt(0).Name;
  if Length(Saved) > 0 then
    GoTo_(cgList)
  else
    GoTo_(cgNew);
  AudioPlayback.PlaySound(SoundLib.Start);
  Display.FadeTo(@ScreenCareer);
end;

procedure TScreenCareer.StartNew;
var
  Avatar: UTF8String;
  I: integer;
begin
  if Trim(NewName) = '' then
  begin
    Say(Tr('NEED_NAME'));
    Exit;
  end;
  Avatar := '';
  I := SingerFind(NewName);
  if I >= 0 then
    Avatar := SingerAt(I).Avatar
  else
    SingerRemember(NewName, '', NewLevel);
  SingersSave;
  SetLength(Saved, Length(Saved) + 1);
  Career := TCareer.Create;
  Career.SetSongs(Copy(AllSongs));
  Randomize;
  Career.Start(Trim(NewName), Avatar, NewLevel, 1 + Random(MaxInt - 2), NewRecord);
  FileId := 'career-' + IntToStr(Career.Seed);
  Saved[High(Saved)].Id := FileId;
  Saved[High(Saved)].Career := Career;
  Save;
  UseSinger;
  GoTo_(cgPhase);
  AudioPlayback.PlaySound(SoundLib.Start);
end;

// Kind: TStageKind, or -1: whatever is next
procedure TScreenCareer.Sing_(Kind: integer);
var
  Key: UTF8String;
  K: TStageKind;
  RecordTo: IPath;
begin
  RecordTo := PATH_NONE;
  if Kind = Ord(skRehearsal) then
  begin
    K := skRehearsal;
    Key := Search; // OpenPicker put it there
  end
  else
  begin
    Key := Career.CurrentKey;
    K := skSong;
    if Career.EncoreKey <> '' then
      K := skEncore;
    if Career.Recording and (Career.GigIndex = 0) and (Length(Career.Sung) = 0) then
      RecordTo := Recording;
  end;
  AudioPlayback.PlaySound(SoundLib.Start);
  if not CareerStage.Start(Career, Key, K, RecordTo) then
  begin
    Say(Tr('SONG_BROKEN'));
    Career.SongFailed(Key);
    Save;
    GoTo_(cgPhase);
  end;
end;

procedure TScreenCareer.SongEnded;
var
  Good: boolean;
begin
  GoTo_(cgPhase);
  with CareerStage do
  begin
    if Failed then
    begin
      Self.Say(Tr('SONG_BROKEN'));
      Career.SongFailed(Key);
    end
    else if Aborted then
      Self.Say(Tr('SONG_ABORTED'))
    else if Silent then
      Self.Say(Tr('SONG_SILENT'))
    else if Kind = skRehearsal then
    begin
      Career.RehearsalDone(Key, Room.Perf, Hold);
      Self.Say(Format(Tr('REHEARSED'), [Self.TitleOf(Key)]));
    end
    else
    begin
      if Recorded then
        Career.FirstStart := RecordStart;
      Career.SongDone(Room, Hold, Low, High);
      Good := Room.Level >= 76;
      if Career.Phase = cpResult then
        Good := (Career.Result_.Room >= 66) or (Career.Result_.Encore = 1) or Career.Result_.Won;
      if Good then
      begin
        Self.Confetti.Clear;
        Self.Confetti.Throw(200, 140, 70);
        Self.Confetti.Throw(600, 140, 70);
      end;
    end;
  end;
  Save;
end;

{$IFDEF DEVDRIVER}
function TScreenCareer.Reached(Gig: integer): boolean;
begin
  Result := (Career.Phase = cpDone) or (Career.GigIndex >= Gig);
end;

function TScreenCareer.Status: UTF8String;
begin
  Result := Format('gig %d phase %d fans %d repertoire %d voice %d', [Career.GigIndex, Ord(Career.Phase), Career.Fans, Length(Career.Repertoire), Length(Career.Voice)]);
end;

procedure TScreenCareer.Step;
begin
  if (Career = nil) or CareerLive or (Page <> cgPhase) then
    Exit;
  case Career.Phase of
    cpSet:
      if Career.ReadyToSing then
        FocusId := aiGo
      else
      begin
        Career.SetPrep(TPrep(1 + Random(3)));
        FocusId := aiFill;
      end;
    cpStory:
      if Career.Options > 0 then
      begin
        FocusId := aiOption;
        FocusSub := Random(Career.Options);
      end
      else
        FocusId := aiGo;
    cpBookings:
      begin
        FocusId := aiBook;
        FocusSub := Random(2);
      end;
    cpEncore:
      begin
        FocusId := aiEncore;
        FocusSub := Random(2);
      end;
    else
      FocusId := aiGo;
  end;
  Activate;
end;

procedure TScreenCareer.Skip(ToGig: integer; Perf: single);
var
  Room: TRoom;
  I: integer;
begin
  while (Career.Phase <> cpDone) and (Career.GigIndex < ToGig) do
    case Career.Phase of
      cpStory:    Career.Choose(Random(Max(1, Career.Options)));
      cpBookings: Career.Book(Random(2));
      cpSet:
        begin
          Career.SetPrep(TPrep(1 + Random(3)));
          FillSlots;
          Career.GoOnStage;
        end;
      cpReplay:   Career.ReplayDone;
      cpEncore:   Career.Encore(true, Random(2));
      cpResult:   Career.NextGig;
      cpSinging:
        begin
          Career.OpenRoom(Room, Career.CurrentKey, 15, Career.EncoreKey <> '');
          for I := 0 to 14 do
            Room.Line(EnsureRange(Perf + 0.01 * Career.GigIndex + 0.5 * (Random - 0.5), 0, 1));
          Career.SongDone(Room, 1 + 3 * Random, 18 + Random(5), 30 + Random(7));
        end;
    end;
  Save;
  GoTo_(cgPhase);
end;
{$ENDIF}

procedure TScreenCareer.FillSlots;
var
  List: TStringList;
  I, J, N, Tries: integer;
  Key: UTF8String;
  Used: boolean;
begin
  List := Career.Suggestions;
  try
    for I := 0 to SET_SONGS - 1 do
      if Career.SetList[I] = '' then
        for Tries := 0 to 99 do
        begin
          N := Random(Min(List.Count, 6 + Tries));
          Key := Copy(List[N], Pos(#10, List[N]) + 1, MaxInt);
          Used := false;
          for J := 0 to SET_SONGS - 1 do
            Used := Used or (Career.SetList[J] = Key);
          for J := 0 to High(Career.Sung) do
            Used := Used or (Career.Sung[J].Key = Key);
          if not Used then
          begin
            Career.SetList[I] := Key;
            Break;
          end;
        end;
  finally
    List.Free;
  end;
  Save;
end;

procedure TScreenCareer.OpenPicker(Slot: integer);
begin
  PickSlot := Slot;
  Search := '';
  Filter := 0;
  GoTo_(cgSongs);
  UpdatePicks;
  AudioPlayback.PlaySound(SoundLib.Change);
end;

// Filter: 0: the best for tonight, 1: repertoire, 2..5: wishes
procedure TScreenCareer.UpdatePicks;
var
  List: TStringList;
  I, K, N: integer;
  Key: UTF8String;
  S: TCareerSong;
  Ok: boolean;
begin
  List := Career.Suggestions;
  try
    SetLength(Picks, List.Count);
    SetLength(PickRoom, List.Count);
    N := 0;
    for I := 0 to List.Count - 1 do
    begin
      Key := Copy(List[I], Pos(#10, List[I]) + 1, MaxInt);
      K := Career.FindSong(Key);
      S := Career.Song(K);
      Ok := (Search = '') or UTF8ContainsText(S.Title + ' ' + S.Artist, Search);
      if Filter = 1 then
        Ok := Ok and (Career.InRepertoire(Key) >= 0)
      else if Filter > 1 then
        Ok := Ok and Career.Matches(S, Career.Gig.Wishes[Filter - 2]);
      if Ok then
      begin
        Picks[N] := K;
        PickRoom[N] := PtrInt(List.Objects[I]) / 10;
        Inc(N);
      end;
    end;
    SetLength(Picks, N);
    SetLength(PickRoom, N);
  finally
    List.Free;
  end;
  Top := 0;
  FocusId := aiRow;
  FocusSub := 0;
end;

procedure TScreenCareer.Pick(Index: integer);
var
  Key: UTF8String;
  I: integer;
begin
  if not InRange(Index, 0, High(Picks)) then
    Exit;
  Key := Career.Song(Picks[Index]).Key;
  if PickSlot < 0 then
  begin
    GoTo_(cgPhase);
    Search := Key;
    Sing_(Ord(skRehearsal));
    Exit;
  end;
  for I := 0 to High(Career.Sung) do
    if Career.Sung[I].Key = Key then
    begin
      Say(Tr('SUNG_ALREADY'));
      Exit;
    end;
  for I := 0 to SET_SONGS - 1 do
    if (Career.SetList[I] = Key) and (I <> PickSlot) then
    begin
      // they change places
      if (I < Length(Career.Sung)) or (Career.FixedCloser and (I = SET_SONGS - 1)) then
      begin
        Say(Tr('SUNG_ALREADY'));
        Exit;
      end;
      Career.SetList[I] := Career.SetList[PickSlot];
    end;
  Career.SetList[PickSlot] := Key;
  Save;
  AudioPlayback.PlaySound(SoundLib.Start);
  I := PickSlot;
  GoTo_(cgPhase);
  // the next empty one
  FocusId := aiSlot;
  FocusSub := I;
  if Career.ReadyToSing then
  begin
    FocusId := aiGo;
    FocusSub := 0;
  end
  else
    for I := SET_SONGS - 1 downto 0 do
      if Career.SetList[I] = '' then
        FocusSub := I;
end;

procedure TScreenCareer.Activate;
begin
  case FocusId of
    aiCareer:
      if InRange(FocusSub, 0, High(Saved)) then
      begin
        Career := Saved[FocusSub].Career;
        FileId := Saved[FocusSub].Id;
        UseSinger;
        GoTo_(cgPhase);
      end;
    aiNew:
      GoTo_(cgNew);
    aiForget:
      begin
        Forget;
        Exit;
      end;
    aiName:
      begin
        NewName := SingerAt(FocusSub).Name;
        NewLevel := SingerAt(FocusSub).Level;
      end;
    aiType:
      begin
        Typing := not Typing;
        Typed := '';
        SetTextInput(Typing);
      end;
    aiLevel:
      NewLevel := FocusSub;
    aiRecord:
      NewRecord := not NewRecord;
    aiOption:
      begin
        Career.Choose(FocusSub);
        Save;
        GoTo_(cgPhase);
      end;
    aiBook:
      begin
        Career.Book(FocusSub);
        Save;
        GoTo_(cgPhase);
      end;
    aiSlot:
      begin
        if FocusSub < Length(Career.Sung) then
          Say(Tr('SUNG_ALREADY'))
        else if Career.FixedCloser and (FocusSub = SET_SONGS - 1) then
          Say(Fill(Tr('CLOSER_FIXED')))
        else
          OpenPicker(FocusSub);
        Exit;
      end;
    aiPrep:
      begin
        if Career.Prep <> prNone then
        begin
          Say(Tr('PREP_ONCE'));
          Exit;
        end;
        if (TPrep(FocusSub) = prAsk) and (Career.Gig.Wishes[3].Kind = wkNone) then
        begin
          Say(Tr('NO_SECRET'));
          Exit;
        end;
        Career.SetPrep(TPrep(FocusSub));
        Save;
      end;
    aiRehearse:
      begin
        if Career.Rehearsed then
          Say(Tr('REHEARSED_ALREADY'))
        else
          OpenPicker(-1);
        Exit;
      end;
    aiFill:
      begin
        FillSlots;
        if Career.ReadyToSing then
          FocusId := aiGo;
      end;
    aiRow:
      begin
        Pick(FocusSub);
        Exit;
      end;
    aiFilter:
      begin
        Filter := FocusSub;
        UpdatePicks;
      end;
    aiEncore:
      begin
        Career.Encore(FocusSub < 2, FocusSub);
        Save;
        if Career.Phase = cpSinging then
          Sing_(-1)
        else
          GoTo_(cgPhase);
        Exit;
      end;
    aiGo:
      if Page = cgNew then
      begin
        StartNew;
        Exit;
      end
      else if Page = cgVoice then
        GoTo_(cgPhase)
      else
        case Career.Phase of
          cpStory:
            begin
              Career.Choose(0);
              Save;
              GoTo_(cgPhase);
            end;
          cpSet:
            begin
              if not Career.ReadyToSing then
              begin
                Say(Tr('SET_MISSING'));
                Exit;
              end;
              Career.GoOnStage;
              Save;
              Sing_(-1);
              Exit;
            end;
          cpSinging:
            begin
              Sing_(-1);
              Exit;
            end;
          cpReplay:
            begin
              StopReplay;
              Career.ReplayDone;
              Save;
              GoTo_(cgPhase);
            end;
          cpResult:
            begin
              Career.NextGig;
              Save;
              Confetti.Clear;
              GoTo_(cgPhase);
              if Career.Phase = cpDone then
              begin
                Confetti.Throw(200, 140, 90);
                Confetti.Throw(400, 110, 90);
                Confetti.Throw(600, 140, 90);
                AudioPlayback.PlaySound(SoundLib.Applause);
              end;
            end;
          cpDone:
            begin
              Back;
              Exit;
            end;
        end;
    else
      Exit;
  end;
  AudioPlayback.PlaySound(SoundLib.Change);
end;

procedure TScreenCareer.Back;
begin
  AudioPlayback.PlaySound(SoundLib.Back);
  case Page of
    cgSongs, cgVoice:
      GoTo_(cgPhase);
    cgNew:
      if Length(Saved) > 0 then
        GoTo_(cgList)
      else
        Display.FadeTo(@ScreenMain);
    else
      begin
        StopReplay;
        Display.FadeTo(@ScreenMain);
      end;
  end;
end;

{ input }

function TScreenCareer.Area(Id: TAreaId; Sub: integer; X, Y, W, H: single): single;
begin
  SetLength(Areas, Length(Areas) + 1);
  Areas[High(Areas)].Id := Id;
  Areas[High(Areas)].Sub := Sub;
  Areas[High(Areas)].X := X;
  Areas[High(Areas)].Y := Y;
  Areas[High(Areas)].W := W;
  Areas[High(Areas)].H := H;
  // the first one of a page is the one that is selected
  if FocusId = aiNone then
  begin
    FocusId := Id;
    FocusSub := Sub;
  end;
  Result := Ord((Id = FocusId) and (Sub = FocusSub));
end;

// goes to the nearest area in this direction
procedure TScreenCareer.Move(DX, DY: integer);
var
  I, Now_, Best: integer;
  CX, CY, X, Y, Along, Side, Rating, BestRating: single;
begin
  Now_ := -1;
  for I := 0 to High(Areas) do
    if (Areas[I].Id = FocusId) and (Areas[I].Sub = FocusSub) then
      Now_ := I;
  if Now_ < 0 then
  begin
    FocusId := aiNone;
    Exit;
  end;
  CX := Areas[Now_].X + Areas[Now_].W / 2;
  CY := Areas[Now_].Y + Areas[Now_].H / 2;
  Best := -1;
  BestRating := 1e9;
  for I := 0 to High(Areas) do
  begin
    if I = Now_ then
      Continue;
    X := Areas[I].X + Areas[I].W / 2 - CX;
    Y := Areas[I].Y + Areas[I].H / 2 - CY;
    if DX <> 0 then
    begin
      Along := X * DX;
      // 0 if they are side by side
      Side := Max(0, Abs(Y) - (Areas[I].H + Areas[Now_].H) / 2 + 4);
    end
    else
    begin
      Along := Y * DY;
      Side := Max(0, Abs(X) - (Areas[I].W + Areas[Now_].W) / 2 + 4);
    end;
    if (Along < 4) or ((DX <> 0) and (Side > 60)) then
      Continue;
    Rating := Along + 3 * Side + 0.05 * (Abs(X) + Abs(Y));
    if Rating < BestRating then
    begin
      BestRating := Rating;
      Best := I;
    end;
  end;
  if Best >= 0 then
  begin
    FocusId := Areas[Best].Id;
    FocusSub := Areas[Best].Sub;
    AskForget := -1;
    AudioPlayback.PlaySound(SoundLib.Option);
  end;
end;

function TScreenCareer.ParseInput(PressedKey: cardinal; CharCode: UCS4Char; PressedDown: boolean): boolean;

  procedure Row(Step: integer);
  begin
    FocusId := aiRow;
    FocusSub := EnsureRange(FocusSub + Step, 0, Max(0, High(Picks)));
    Top := EnsureRange(Top, FocusSub - PICK_ROWS + 1, FocusSub);
    Top := Max(0, Top);
    AudioPlayback.PlaySound(SoundLib.Option);
  end;

  procedure ChangeFilter(Step: integer);
  var
    Count: integer;
  begin
    Count := 5 + Ord(Career.Secret);
    Filter := (Filter + Step + Count) mod Count;
    UpdatePicks;
    AudioPlayback.PlaySound(SoundLib.Change);
  end;

begin
  Result := true;
  if not PressedDown or Assigned(Display.NextScreen) then
    Exit;

  if (Page = cgNew) and Typing then
  begin
    if (CharCode <> 0) and IsPrintableChar(CharCode) then
    begin
      if LengthUTF8(Typed) < MAX_SINGER_NAME then
        Typed := Typed + UCS4ToUTF8String(CharCode);
    end
    else if PressedKey = SDLK_BACKSPACE then
      Typed := UTF8Copy(Typed, 1, Max(0, LengthUTF8(Typed) - 1))
    else if (PressedKey = SDLK_RETURN) or (PressedKey = SDLK_ESCAPE) then
    begin
      if (PressedKey = SDLK_RETURN) and (Trim(Typed) <> '') then
        NewName := Trim(Typed);
      Typing := false;
      SetTextInput(false);
      AudioPlayback.PlaySound(SoundLib.Change);
    end;
    Exit;
  end;

  if Page = cgSongs then
  begin
    if (CharCode <> 0) and IsPrintableChar(CharCode) then
    begin
      if LengthUTF8(Search) < 30 then
        Search := Search + UCS4ToUTF8String(CharCode);
      UpdatePicks;
      Exit;
    end;
    case PressedKey of
      SDLK_BACKSPACE:
        if Search <> '' then
        begin
          Search := UTF8Copy(Search, 1, LengthUTF8(Search) - 1);
          UpdatePicks;
        end
        else
          Back;
      SDLK_ESCAPE:   Back;
      SDLK_DOWN:     Row(1);
      SDLK_UP:       Row(-1);
      SDLK_PAGEDOWN: Row(PICK_ROWS);
      SDLK_PAGEUP:   Row(-PICK_ROWS);
      SDLK_LEFT:     ChangeFilter(-1);
      SDLK_RIGHT:    ChangeFilter(1);
      SDLK_RETURN:   Activate;
    end;
    Exit;
  end;

  case PressedKey of
    SDLK_Q:
      Result := false;
    SDLK_ESCAPE, SDLK_BACKSPACE:
      Back;
    SDLK_RETURN, SDLK_SPACE:
      Activate;
    SDLK_LEFT:  Move(-1, 0);
    SDLK_RIGHT: Move(1, 0);
    SDLK_UP:    Move(0, -1);
    SDLK_DOWN:  Move(0, 1);
    SDLK_DELETE:
      if Page = cgList then
        Forget;
    SDLK_V:
      if (Page = cgPhase) and (Career.Phase <> cpReplay) then
      begin
        GoTo_(cgVoice);
        AudioPlayback.PlaySound(SoundLib.Change);
      end
      else if Page = cgVoice then
        Back;
  end;
end;

function TScreenCareer.ParseMouse(MouseButton: integer; BtnDown: boolean; X, Y: integer): boolean;
var
  I: integer;
begin
  Result := true;
  if Assigned(Display.NextScreen) then
    Exit;
  if BtnDown and (MouseButton = SDL_BUTTON_WHEELDOWN) then
    Exit(ParseInput(SDLK_DOWN, 0, true));
  if BtnDown and (MouseButton = SDL_BUTTON_WHEELUP) then
    Exit(ParseInput(SDLK_UP, 0, true));
  if BtnDown and (MouseButton = SDL_BUTTON_RIGHT) then
    Exit(ParseInput(SDLK_ESCAPE, 0, true));
  for I := High(Areas) downto 0 do
    if (X >= Areas[I].X) and (X < Areas[I].X + Areas[I].W) and (Y >= Areas[I].Y) and (Y < Areas[I].Y + Areas[I].H) then
    begin
      if Typing and not BtnDown then
        Exit;
      if (FocusId <> Areas[I].Id) or (FocusSub <> Areas[I].Sub) then
        if Areas[I].Id <> aiForget then
          AskForget := -1;
      if Areas[I].Id = aiForget then
      begin
        // belongs to the career it is drawn on
        if BtnDown and (MouseButton = SDL_BUTTON_LEFT) then
        begin
          FocusId := aiCareer;
          FocusSub := Areas[I].Sub;
          Forget;
        end;
        Exit;
      end;
      FocusId := Areas[I].Id;
      FocusSub := Areas[I].Sub;
      if BtnDown and (MouseButton = SDL_BUTTON_LEFT) then
        Activate;
      Exit;
    end;
end;

procedure TScreenCareer.OnShow;
begin
  inherited;
  Display.SetCursor;
  Age := 0;
  if (Page = cgPhase) and (Career <> nil) and (Career.Phase = cpReplay) then
    SoundLib.PauseBgMusic;
end;

procedure TScreenCareer.OnHide;
begin
  inherited;
  StopReplay;
  if Typing or (Page = cgSongs) then
    SetTextInput(false);
  Typing := false;
  // not while the sing screen is shown next
  if not CareerLive then
    RestoreSingers;
end;

{ the recording of the first song }

procedure TScreenCareer.StartReplay;
var
  Song: TSong;
  Stream: TBinaryFileStream;
  Samples: array of smallint;
  I, N, Per, Rate: integer;
  Loudest: single;
begin
  StopReplay;
  Song := SongOf(Career.FirstKey);
  if (Song = nil) or (Career.FirstStart < 0) or not Recording.Exists then
    Exit;
  // for the picture of the sound
  Stream := TBinaryFileStream.Create(Recording, fmOpenRead or fmShareDenyWrite);
  try
    Stream.Position := 24;
    Stream.ReadBuffer(Rate, 4);
    N := (Stream.Size - 44) div 2;
    SetLength(Samples, Max(1, N));
    Stream.Position := 44;
    if N > 0 then
      Stream.ReadBuffer(Samples[0], 2 * N);
  finally
    Stream.Free;
  end;
  SetLength(Peaks, 150);
  Per := Max(1, N div Length(Peaks));
  for I := 0 to High(Peaks) do
    Peaks[I] := 0;
  for I := 0 to N - 1 do
    Peaks[Min(High(Peaks), I div Per)] := Max(Peaks[Min(High(Peaks), I div Per)], Abs(Samples[I] / 32768));
  // quiet microphones are shown as large as loud ones
  Loudest := 0.02;
  for I := 0 to High(Peaks) do
    Loudest := Max(Loudest, Peaks[I]);
  for I := 0 to High(Peaks) do
    Peaks[I] := Peaks[I] / Loudest;
  PlayLength := N / Max(1, Rate);

  if (not Assigned(Song.Karaoke)) or (Song.Karaoke = PATH_NONE) then
    AudioPlayback.Open(Song.Path.Append(Song.Audio), nil)
  else
    AudioPlayback.Open(Song.Path.Append(Song.Audio), Song.Path.Append(Song.Karaoke));
  Voice := AudioPlayback.OpenSound(Recording);
  if Voice = nil then
    Exit;
  AudioPlayback.SetSyncSource(nil);
  AudioPlayback.SetVolume(0.4);
  AudioPlayback.Position := Career.FirstStart;
  Voice.Volume := 1;
  AudioPlayback.Play;
  Voice.Play;
  Playing := true;
end;

procedure TScreenCareer.StopReplay;
begin
  if Playing then
    AudioPlayback.Stop;
  Playing := false;
  if Voice <> nil then
  begin
    Voice.Stop;
    FreeAndNil(Voice);
  end;
end;

{ texts }

function TScreenCareer.VenueName(Venue: integer): UTF8String;
begin
  Result := Tr('VENUE_' + VENUES[Venue].Id);
end;

// names in the texts of the story
function TScreenCareer.Fill(const S: UTF8String): UTF8String;
begin
  Result := S;
  if Career = nil then
    Exit;
  Result := StringReplace(Result, '{name}', Career.Name, [rfReplaceAll]);
  Result := StringReplace(Result, '{rival}', Tr('RIVAL_' + Career.Rivals), [rfReplaceAll]);
  Result := StringReplace(Result, '{fans}', Number(Career.Fans), [rfReplaceAll]);
  if Career.FirstKey <> '' then
    Result := StringReplace(Result, '{first}', TitleOf(Career.FirstKey), [rfReplaceAll]);
  if Career.GigIndex = GIG_FINAL then
    Result := StringReplace(Result, '{final}', VenueName(Career.FinalVenue), [rfReplaceAll]);
end;

function TScreenCareer.WishText(const Wish: TWish): UTF8String;
begin
  case Wish.Kind of
    wkNone:      Result := '';
    wkDecade:    Result := Format(Tr('WISH_DECADE'), [Wish.Arg]);
    wkGenre:     Result := Language.Translate('SONG_GENRE_' + GENRE_KEYS[TGenreFamily(Wish.Arg)]);
    wkQuick:     Result := Tr('WISH_QUICK');
    wkLongNotes: Result := Tr('WISH_LONG');
    wkLove:      Result := Tr('WISH_LOVE');
    wkHeartache: Result := Tr('WISH_TEARS');
    wkParty:     Result := Tr('WISH_PARTY');
    wkBigNote:   Result := Tr('WISH_BIG');
    wkHard:      Result := Tr('WISH_HARD');
    wkNew:       Result := Tr('WISH_NEW');
    wkKnown:     Result := Tr('WISH_KNOWN');
  end;
end;

function TScreenCareer.ReasonText(const Reason: TReason): UTF8String;
const
  KEYS: array[TReasonKind] of string = ('VENUE', 'WISH', 'SECRET', 'WRONG', 'KNOWN', 'SIGNATURE', 'WORN', 'CARRY', 'BAND',
      'ASKED', 'PROMOTE', 'LABEL', 'SINGING', 'DROPOUT', 'BIGNOTE', 'PROMPTER', 'STREAK', 'COMEBACK', 'FRIEND', 'STRANGERS', 'FANS');
begin
  Result := Fill(Tr('REASON_' + KEYS[Reason.Kind]));
  if Reason.Kind = rkWish then
    Result := Format(Result, [WishText(Career.Gig.Wishes[Reason.Arg])])
  else if Reason.Kind = rkSecret then
    Result := Format(Result, [WishText(Career.Gig.Wishes[3])]);
end;

{ drawing }

function TScreenCareer.Button_(Id: TAreaId; Sub: integer; X, Y, W, H: single; const Caption: UTF8String; const Col: TRGB): boolean;
var
  F: single;
begin
  F := Area(Id, Sub, X, Y, W, H);
  Result := F > 0;
  StageButton(X, Y, W, H, Col, 1, F);
  StageText(X + W / 2, Y + H / 2 - 12, 19, Caption, StageTextOn(Col), 1, taCenter, true, W - 16);
end;

procedure TScreenCareer.Header(const Title: UTF8String);
var
  S: UTF8String;
begin
  StageText(MARGIN, 24, 34, Title, STAGE_WHITE, EaseOut(Age * 4), taLeft, true, 510);
  if Career = nil then
    Exit;
  S := Format(Tr('FANS'), [Number(Career.Fans)]);
  StageText(800 - MARGIN, 26, 22, S, STAGE_AMBER, 1, taRight, true);
  StageText(800 - MARGIN, 52, 15, Career.Name + ', ' + Format(Tr('GIG_OF'), [Career.GigIndex + 1, GIG_COUNT]), STAGE_MUTED, 1, taRight);
end;

// small label, X is moved behind it
procedure TScreenCareer.Chip(var X: single; Y: single; const S: UTF8String; const Col: TRGB; Strong: boolean);
var
  W: single;
begin
  W := StageTextWidth(13.5, S, Strong) + StageW(14);
  if Strong then
    StageRect(X, Y, W, 20, 10, Col)
  else
    StageRect(X, Y, W, 20, 10, Col, 0.35);
  if Strong then
    StageText(X + StageW(7), Y + 1.5, 13.5, S, StageTextOn(Col), 1, taLeft, true)
  else
    StageText(X + StageW(7), Y + 1.5, 13.5, S, STAGE_TEXT, 0.95);
  X := X + W + StageW(6);
end;

procedure TScreenCareer.DrawTraits(const Song: TCareerSong; X, Y: single);
var
  I: integer;

  function Wanted(Kind: TWishKind; Arg: integer = -1): boolean;
  var
    K: integer;
  begin
    Result := false;
    for K := 0 to 2 + Ord(Career.Secret) do
      if (Career.Gig.Wishes[K].Kind = Kind) and ((Arg < 0) or (Career.Gig.Wishes[K].Arg = Arg)) then
        Result := true;
  end;

  procedure Put(const S: UTF8String; Kind: TWishKind; Arg: integer = -1);
  begin
    if Wanted(Kind, Arg) then
      Chip(X, Y, S, STAGE_TEAL, true)
    else
      Chip(X, Y, S, STAGE_LINE, false);
  end;

var
  F: TGenreFamily;
begin
  if Career.IsWorn(Song.Key) then
    Chip(X, Y, Tr('WORN'), STAGE_CORAL, true)
  else if Career.IsSignature(Song.Key) then
    Chip(X, Y, Tr('SIGNATURE'), STAGE_AMBER, true)
  else if Career.InRepertoire(Song.Key) >= 0 then
    Chip(X, Y, Tr('KNOWN'), StageMix(STAGE_AMBER, STAGE_PANEL, 0.4), true);
  if Song.Year > 0 then
    Put(IntToStr(Song.Year div 10 * 10) + 's', wkDecade, Song.Year div 10 * 10);
  for I := 0 to 2 do
    if Career.Gig.Wishes[I].Kind = wkGenre then
    begin
      F := TGenreFamily(Career.Gig.Wishes[I].Arg);
      if F in Song.Families then
        Put(WishText(Career.Gig.Wishes[I]), wkGenre, Ord(F));
    end;
  for I := 0 to 7 do
    case I of
      0: if Career.Matches(Song, MakeWish(wkQuick)) then Put(Tr('WISH_QUICK'), wkQuick);
      1: if Career.Matches(Song, MakeWish(wkLongNotes)) then Put(Tr('WISH_LONG'), wkLongNotes);
      2: if Song.Mood = moLove then Put(Tr('WISH_LOVE'), wkLove);
      3: if Song.Mood = moHeartache then Put(Tr('WISH_TEARS'), wkHeartache);
      4: if Song.Mood = moParty then Put(Tr('WISH_PARTY'), wkParty);
      5: if Career.Matches(Song, MakeWish(wkBigNote)) then Put(Tr('WISH_BIG'), wkBigNote);
      6: if Song.Stars >= 4 then Put(Tr('WISH_HARD'), wkHard);
    end;
end;

procedure TScreenCareer.DrawWishes(const Gig: TGig; X, Y, W: single; KnownSecret, Checked: boolean);
var
  I, K, At: integer;
  S: UTF8String;
  Done: boolean;
  Col: TRGB;
begin
  for I := 0 to 3 do
  begin
    if Gig.Wishes[I].Kind = wkNone then
      Continue;
    Done := false;
    if Checked then
      for K := 0 to SET_SONGS - 1 do
      begin
        At := Career.FindSong(Career.SetList[K]);
        if At >= 0 then
          Done := Done or Career.Matches(Career.Song(At), Gig.Wishes[I]);
      end;
    Done := Done and ((I < 3) or KnownSecret);
    Col := STAGE_MUTED;
    if Done then
      Col := STAGE_TEAL;
    StageDisc(X + StageW(6), Y + 11, 6, Col, IfThen(Done, 1, 0.45));
    if Done then
      StageDisc(X + StageW(6), Y + 11, 2.5, STAGE_INK);
    S := WishText(Gig.Wishes[I]);
    if I = 3 then
      if KnownSecret then
        S := Format(Tr('SECRET_KNOWN'), [S])
      else
        S := Tr('SECRET');
    if (I = 3) and not KnownSecret then
      StageText(X + StageW(20), Y, 17, S, STAGE_MUTED, 0.85, taLeft, false, W - StageW(20))
    else
      StageText(X + StageW(20), Y, 17, S, STAGE_TEXT, 1, taLeft, Done, W - StageW(20));
    Y := Y + 25;
  end;
end;

procedure TScreenCareer.DrawReasons(const Reasons: TReasons; X, Y, W: single; Max_: integer);
var
  I, N: integer;
  Col: TRGB;
begin
  N := 0;
  for I := 0 to Reasons.Count - 1 do
    if Round(Reasons.Items[I].Value) <> 0 then
    begin
      Col := STAGE_TEAL;
      if Reasons.Items[I].Value < 0 then
        Col := STAGE_CORAL;
      if Reasons.Items[I].Kind = rkVenue then
        StageText(X + StageW(34), Y, 16, IntToStr(Round(Reasons.Items[I].Value)), STAGE_MUTED, 1, taRight, true)
      else
        StageText(X + StageW(34), Y, 16, Signed(Reasons.Items[I].Value), Col, 1, taRight, true);
      StageText(X + StageW(44), Y, 16, ReasonText(Reasons.Items[I]), STAGE_TEXT, 1, taLeft, false, W - StageW(44));
      Y := Y + 22;
      Inc(N);
      if N >= Max_ then
        Exit;
    end;
end;

procedure DrawRoomBar(X, Y, W: single; Value, Grow: single);
var
  Col: TRGB;
begin
  Value := Value * Grow;
  Col := RoomColor(Value);
  StageRect(X, Y, W, 14, 7, STAGE_INK2);
  StageGradientH(X, Y, Max(StageW(14), W * Value / 100), 14, 7, StageMix(Col, STAGE_INK, 0.35), Col, 1, 1);
end;

procedure TScreenCareer.DrawList;
var
  I: integer;
  Y, F: single;
  C: TCareer;
  S: UTF8String;
begin
  StageText(400, 48, 50, Tr('TITLE'), STAGE_WHITE, EaseOut(Age * 3), taCenter, true);
  StageText(400, 108, 19, Tr('SUBTITLE'), STAGE_MUTED, EaseOut(Age * 3 - 0.5), taCenter, false, 700);
  for I := 0 to Min(4, High(Saved)) do
  begin
    Y := 158 + I * 62;
    C := Saved[I].Career;
    F := Area(aiCareer, I, 150, Y, 500, 54);
    StageButton(150, Y, 500, 54, StageMix(STAGE_PANEL, STAGE_LINE, F), 0.96, F);
    DrawSingerAvatar(SingerOf(C.Name), STAGE_LINE, 150 + StageW(10), Y + 8, 38, 1);
    StageText(150 + StageW(62), Y + 6, 21, C.Name, STAGE_WHITE, 1, taLeft, true, 200);
    if C.Phase = cpDone then
      S := Tr(C.Ending + '_SHORT')
    else
      S := Format(Tr('GIG_OF'), [C.GigIndex + 1, GIG_COUNT]);
    StageText(150 + StageW(62), Y + 30, 15, S, STAGE_MUTED, 1, taLeft, false, 250);
    StageText(606, Y + 16, 19, Format(Tr('FANS'), [Number(C.Fans)]), STAGE_AMBER, 1, taRight, true);
    Area(aiForget, I, 612, Y + 10, 32, 34);
    StageText(628, Y + 14, 20, 'x', STAGE_MUTED, 0.9, taCenter, true);
  end;
  Button_(aiNew, 0, 290, 168 + Min(5, Length(Saved)) * 62, 220, 46, Tr('NEW'), STAGE_TEAL);
end;

procedure TScreenCareer.DrawNew;
const
  X1 = 150;
  W = 500;
var
  I, N: integer;
  X, Y, CW, F: single;
  S: UTF8String;
  Col: TRGB;
begin
  if (FocusId = aiNone) and (NewName <> '') then
    FocusId := aiGo;
  StageText(400, 34, 48, Tr('TITLE'), STAGE_WHITE, EaseOut(Age * 3), taCenter, true);
  StageParagraph(400, 92, 17, 600, Tr('INTRO_NEW'), STAGE_TEXT, EaseOut(Age * 3 - 0.4), taCenter);

  StageText(X1, 176, 18, Tr('NEW_NAME'), STAGE_MUTED, 1, taLeft, true);
  N := Min(8, SingerCount);
  CW := (W - 3 * 8) / 4;
  for I := 0 to N do
  begin
    X := X1 + (I mod 4) * (CW + 8);
    Y := 202 + (I div 4) * 40;
    if I < N then
    begin
      S := SingerAt(I).Name;
      F := Area(aiName, I, X, Y, CW, 33);
    end
    else
    begin
      S := Tr('NEW_TYPE');
      if Typing then
        S := Typed + '_'
      else if SingerFind(NewName) < 0 then
        if NewName <> '' then
          S := NewName;
      F := Area(aiType, 0, X, Y, CW, 33);
    end;
    Col := STAGE_PANEL;
    if (I < N) and not Typing and (UTF8CompareText(S, NewName) = 0) or (I = N) and (Typing or (NewName <> '') and (SingerFind(NewName) < 0)) then
      Col := STAGE_TEAL;
    StageButton(X, Y, CW, 33, Col, 1, F);
    StageText(X + CW / 2, Y + 6, 17, S, StageTextOn(Col), 1, taCenter, true, CW - 10);
  end;

  Y := 202 + (N div 4 + 1) * 40 + 10;
  StageText(X1, Y, 18, Tr('NEW_LEVEL'), STAGE_MUTED, 1, taLeft, true);
  for I := 0 to 2 do
  begin
    X := X1 + 200 + I * 102;
    F := Area(aiLevel, I, X, Y - 5, 96, 33);
    Col := STAGE_PANEL;
    if NewLevel = I then
      Col := STAGE_TEAL;
    StageButton(X, Y - 5, 96, 33, Col, 1, F);
    StageText(X + 48, Y + 1, 17, IDifficultyTranslated[I], StageTextOn(Col), 1, taCenter, true);
  end;
  StageText(X1, Y + 34, 15, Tr('NEW_LEVEL_INFO'), STAGE_MUTED, 1, taLeft, false, W + 60);

  Y := Y + 66;
  F := Area(aiRecord, 0, X1, Y, W, 54);
  StageButton(X1, Y, W, 54, STAGE_PANEL, 0.95, F);
  if NewRecord then
    StageRect(X1 + 14, Y + 16, StageW(40), 22, 11, STAGE_TEAL)
  else
    StageRect(X1 + 14, Y + 16, StageW(40), 22, 11, STAGE_LINE);
  StageDisc(X1 + 14 + StageW(IfThen(NewRecord, 29, 11)), Y + 27, 8.5, STAGE_WHITE);
  StageText(X1 + 74, Y + 7, 17, Tr('NEW_RECORD'), STAGE_WHITE, 1, taLeft, true, W - 84);
  StageText(X1 + 74, Y + 29, 14, Tr('NEW_RECORD_INFO'), STAGE_MUTED, 1, taLeft, false, W - 84);

  Button_(aiGo, 0, 290, Y + 72, 220, 46, Tr('NEW_START'), STAGE_CORAL);
end;

procedure TScreenCareer.DrawStory;
var
  I, N: integer;
  H, Y, BoxY, W, X, F: single;
  S, Key: UTF8String;
  C: TCrew;
  Crews: array[0..2] of TCrew;
begin
  Header(Fill(Tr('STORY_' + Career.Story + '_TITLE')));
  S := Fill(Tr('STORY_' + Career.Story));
  H := StageParagraph(0, 0, 20, 580, S, STAGE_TEXT, 0);
  BoxY := 96;
  StageRect(80, BoxY, 640, H + 44, 18, STAGE_INK, 0.84 * EaseOut(Age * 3));
  StageOutline(80, BoxY, 640, H + 44, 18, 1.4, STAGE_LINE, EaseOut(Age * 3));
  StageParagraph(110, BoxY + 20, 20, 580, S, STAGE_TEXT, EaseOut(Age * 3 - 0.3));
  Y := Max(BoxY + H + 62, 380);
  if Career.Options = 0 then
  begin
    Button_(aiGo, 0, 290, Y + 16, 220, 46, Tr('STORY_GO'), STAGE_CORAL);
    Exit;
  end;
  N := 0;
  for C := Low(TCrew) to High(TCrew) do
    if not (C in Career.Crew) then
    begin
      Crews[N] := C;
      Inc(N);
    end;
  W := (720 - (Career.Options - 1) * 12) / Career.Options;
  for I := 0 to Career.Options - 1 do
  begin
    X := MARGIN + I * (W + 12);
    if (Career.Story = 'CREW1') or (Career.Story = 'CREW2') then
      Key := 'CREW_' + IntToStr(Ord(Crews[I]))
    else
      Key := 'STORY_' + Career.Story + '_' + IntToStr(I + 1);
    F := Area(aiOption, I, X, Y, W, 128);
    StageButton(X, Y, W, 128, StageMix(STAGE_PANEL, STAGE_LINE, 0.8 * F), 0.97, F);
    StageText(X + W / 2, Y + 12, 20, Fill(Tr(Key)), STAGE_AMBER, 1, taCenter, true, W - 16);
    StageParagraph(X + W / 2, Y + 42, 15.5, W - 26, Fill(Tr(Key + '_INFO')), STAGE_TEXT, 1, taCenter);
  end;
end;

procedure TScreenCareer.DrawBookings;
var
  I: integer;
  X, W, F, Y: single;
  Venue: TVenue;
  S: UTF8String;
begin
  Header(Tr('BOOKINGS'));
  StageText(MARGIN, 68, 17, Tr('BOOKINGS_INFO'), STAGE_MUTED, 1, taLeft, false, 560);
  W := (INNER - 18) / 2;
  for I := 0 to 1 do
  begin
    X := MARGIN + I * (W + 18);
    Venue := VENUES[Career.Bookings[I].Venue];
    F := Area(aiBook, I, X, 104, W, 410);
    StageShadow(X, 110, W, 410, 24, STAGE_BLACK, 0.4);
    StageGradient(X, 104, W, 410, 18, StageMix(STAGE_PANEL, STAGE_LINE, 0.6 * F), STAGE_INK2, 0.96, 0.96);
    if F > 0 then
      StageOutline(X - 3, 101, W + 6, 416, 20, 2.4, STAGE_WHITE, 1);
    StageText(X + 20, 120, 25, VenueName(Career.Bookings[I].Venue), STAGE_WHITE, 1, taLeft, true, W - 40);
    StageText(X + 20, 152, 17, Format(Tr('SEATS'), [Number(Venue.Capacity)]), STAGE_AMBER, 1, taLeft, true);
    Y := 184 + StageParagraph(X + 20, 184, 18.5, W - 40, Tr('VENUE_' + Venue.Id + '_INFO'), STAGE_TEXT) + 10;
    if Venue.Tier > Career.Tier then
      S := Tr('BIG_STEP')
    else if Venue.Tier > 0 then
      S := Tr('YOUR_SIZE')
    else
      S := Tr('OLD_FRIENDS');
    Y := Y + StageParagraph(X + 20, Y, 17, W - 40, S, StageMix(STAGE_AMBER, STAGE_TEXT, 0.4)) + 6;
    if Venue.Twist in [twUnplugged, twPrompter, twRestless] then
      StageParagraph(X + 20, Y, 17, W - 40, Tr('TWIST_' + IntToStr(Ord(Venue.Twist))), StageMix(STAGE_CORAL, STAGE_TEXT, 0.35));
    StageText(X + 20, 384, 15, Tr('THEY_LIKE'), STAGE_MUTED, 1, taLeft, true);
    DrawWishes(Career.Bookings[I], X + 20, 408, W - 40, false, false);
  end;
end;

procedure TScreenCareer.DrawSet;
const
  LEFT_W = 236;
  X2 = MARGIN + LEFT_W + 20;
  W2 = 800 - MARGIN - X2;
var
  I, At: integer;
  Y, F, X: single;
  Reasons: TReasons;
  Venue: TVenue;
  S, M: UTF8String;
  Col: TRGB;
  Room: single;
begin
  if FocusId = aiNone then
  begin
    FocusSub := 0;
    if Career.ReadyToSing then
      FocusId := aiGo
    else
    begin
      FocusId := aiSlot;
      while (FocusSub < SET_SONGS - 1) and (Career.SetList[FocusSub] <> '') do
        Inc(FocusSub);
    end;
  end;
  Venue := VENUES[Career.Gig.Venue];
  Header(VenueName(Career.Gig.Venue));
  StageText(MARGIN, 66, 16, Format(Tr('SEATS'), [Number(Career.Audience)]), STAGE_AMBER, 1, taLeft, true);

  // what is known about the evening
  StageRect(MARGIN, 96, LEFT_W, 404, 16, STAGE_PANEL, 0.92);
  Y := 108;
  StageText(MARGIN + 16, Y, 15, Tr('THEY_LIKE'), STAGE_MUTED, 1, taLeft, true);
  DrawWishes(Career.Gig, MARGIN + 16, Y + 24, LEFT_W - 30, Career.Secret, true);
  Y := Y + 132;
  if Venue.Twist <> twNone then
    Y := Y + StageParagraph(MARGIN + 16, Y, 14.5, LEFT_W - 30, Fill(Tr('TWIST_' + IntToStr(Ord(Venue.Twist)))), StageMix(STAGE_CORAL, STAGE_TEXT, 0.35));
  Y := 346;
  StageText(MARGIN + 16, Y, 15, Tr('PREPARE'), STAGE_MUTED, 1, taLeft, true);
  for I := 1 to 3 do
  begin
    F := Area(aiPrep, I, MARGIN + 12, Y + 24 + (I - 1) * 41, LEFT_W - 24, 36);
    Col := STAGE_LINE;
    if Career.Prep = TPrep(I) then
      Col := STAGE_TEAL
    else if Career.Prep <> prNone then
      Col := STAGE_INK2;
    StageButton(MARGIN + 12, Y + 24 + (I - 1) * 41, LEFT_W - 24, 36, Col, 1, F);
    StageText(MARGIN + 22, Y + 25 + (I - 1) * 41, 15.5, Tr('PREP_' + IntToStr(I)), StageTextOn(Col), IfThen((Career.Prep <> prNone) and (Ord(Career.Prep) <> I), 0.5, 1), taLeft, true);
    StageText(MARGIN + 22, Y + 42 + (I - 1) * 41, 12.5, Tr('PREP_' + IntToStr(I) + '_INFO'), StageTextOn(Col), IfThen((Career.Prep <> prNone) and (Ord(Career.Prep) <> I), 0.4, 0.85), taLeft, false, LEFT_W - 44);
  end;

  // three songs
  for I := 0 to SET_SONGS - 1 do
  begin
    Y := 96 + I * 118;
    F := Area(aiSlot, I, X2, Y, W2, 110);
    StageButton(X2, Y, W2, 110, StageMix(STAGE_PANEL, STAGE_LINE, 0.7 * F), 0.95, F);
    M := Career.Moments(I, false);
    S := Tr('SLOT_' + IntToStr(I + 1));
    At := Career.FindSong(Career.SetList[I]);
    X := X2 + StageW(14);
    if At < 0 then
    begin
      StageText(X, Y + 12, 15, S, STAGE_MUTED, 1, taLeft, true);
      StageText(X2 + W2 / 2, Y + 42, 22, Tr('SLOT_EMPTY'), STAGE_WHITE, 0.55 + 0.45 * F, taCenter, true);
    end
    else
    begin
      DrawCover(Career.SetList[I], X, Y + 14, 82);
      X := X + StageW(96);
      StageText(X, Y + 10, 14, S, STAGE_MUTED, 1, taLeft, true);
      StageText(X, Y + 28, 21, Career.Song(At).Title, STAGE_WHITE, 1, taLeft, true, X2 + W2 - 84 - X);
      StageText(X, Y + 54, 15, Career.Song(At).Artist, STAGE_MUTED, 1, taLeft, false, X2 + W2 - 84 - X);
      DrawTraits(Career.Song(At), X, Y + 78);
      if I < Length(Career.Sung) then
      begin
        Room := Career.Sung[I].Room;
        S := Tr('SLOT_SUNG');
      end
      else
      begin
        Career.StartReasons(Career.SetList[I], false, Career.Secret, Reasons);
        Room := Reasons.Sum;
        S := Tr('SLOT_STARTS');
      end;
      StageText(X2 + W2 - StageW(14), Y + 26, 30, IntToStr(Round(Room)), RoomColor(Room), 1, taRight, true);
      StageText(X2 + W2 - StageW(14), Y + 60, 12.5, S, STAGE_MUTED, 1, taRight);
    end;
    X := X2 + W2 - StageW(14);
    S := '';
    if Pos('D', M) > 0 then
      S := Tr('SLOT_DROP');
    if Pos('P', M) > 0 then
    begin
      if S <> '' then
        S := S + ', ';
      S := S + Tr('SLOT_PROMPT');
    end;
    if Career.Target(I) > 0 then
      S := Format(Tr('SLOT_TARGET'), [Round(Career.Target(I))]) + '  ' + S;
    StageText(X, Y + 10, 13.5, S, StageMix(STAGE_CORAL, STAGE_TEXT, 0.3), 1, taRight, true);
  end;

  Button_(aiFill, 0, X2, 456, 130, 44, Tr('FILL'), STAGE_LINE);
  Button_(aiRehearse, 0, X2 + 138, 456, 120, 44, Tr('REHEARSE'), STAGE_LINE);
  if Career.ReadyToSing then
    Button_(aiGo, 0, X2 + 268, 456, W2 - 268, 44, Tr('ON_STAGE'), STAGE_CORAL)
  else
    Button_(aiGo, 0, X2 + 268, 456, W2 - 268, 44, Tr('ON_STAGE'), StageMix(STAGE_CORAL, STAGE_INK2, 0.65));
  S := '';
  case FocusId of
    aiRehearse: S := Tr('REHEARSE_INFO');
    aiFill:     S := Tr('FILL_INFO');
    aiSlot:     S := Tr('SLOT_INFO');
  end;
  StageText(X2, 510, 15, S, STAGE_MUTED, Clamp01((MessageAge - 4) * 2), taLeft, false, W2);
end;

procedure TScreenCareer.DrawBetween;
var
  Last: TSungSong;
  Y, A, X: single;
  Next: UTF8String;
  Reasons: TReasons;
  Show_: boolean;
  N: integer;
begin
  Header(VenueName(Career.Gig.Venue));
  N := Length(Career.Sung);
  Next := Career.CurrentKey;
  if N > 0 then
  begin
    Last := Career.Sung[N - 1];
    A := EaseOut(Age * 1.5);
    StageRect(MARGIN, 96, 440, 404, 16, STAGE_PANEL, 0.92);
    DrawCover(Last.Key, MARGIN + 18, 112, 62);
    X := MARGIN + 18 + StageW(74);
    StageText(X, 112, 22, TitleOf(Last.Key), STAGE_WHITE, 1, taLeft, true, MARGIN + 426 - X);
    StageText(X, 142, 17, Tr('SAID_' + IntToStr(RoomMood(Last.Room))), RoomColor(Last.Room), 1, taLeft, true, MARGIN + 426 - X);
    DrawRoomBar(MARGIN + 18, 190, 340, Last.Room, A);
    StageText(MARGIN + 422, 180, 30, IntToStr(Round(Last.Room * A)), RoomColor(Last.Room), 1, taRight, true);
    DrawReasons(Last.Reasons, MARGIN + 18, 222, 404, 11);
    Show_ := VENUES[Career.Gig.Venue].Twist = twShow;
    if Last.Rival > 0 then
    begin
      Y := 468;
      if Show_ then
      begin
        if Last.Room >= Last.Rival then
          StageText(MARGIN + 18, Y, 18, Format(Tr('SHOW_THROUGH'), [Round(Last.Rival)]), STAGE_TEAL, 1, taLeft, true, 410)
        else
          StageText(MARGIN + 18, Y, 18, Format(Tr('SHOW_SAVED'), [Round(Last.Rival)]), STAGE_AMBER, 1, taLeft, true, 410);
      end
      else if Last.Room >= Last.Rival then
        StageText(MARGIN + 18, Y, 18, Fill(Format(Tr('DUEL_AHEAD'), [Round(Last.Rival)])), STAGE_TEAL, 1, taLeft, true, 410)
      else
        StageText(MARGIN + 18, Y, 18, Fill(Format(Tr('DUEL_BEHIND'), [Round(Last.Rival)])), STAGE_CORAL, 1, taLeft, true, 410);
    end;
    X := MARGIN + 458;
  end
  else
    X := 400 - 131;
  // what comes now
  StageRect(X, 96, 262, 330, 16, STAGE_PANEL, 0.92);
  if Career.EncoreKey <> '' then
    StageText(X + 18, 108, 16, Tr('ENCORE'), STAGE_AMBER, 1, taLeft, true)
  else
    StageText(X + 18, 108, 16, Format(Tr('SONG_OF'), [N + 1, Career.SongsTonight]), STAGE_MUTED, 1, taLeft, true);
  DrawCover(Next, X + 18, 134, 96);
  StageText(X + 18, 238, 20, TitleOf(Next), STAGE_WHITE, 1, taLeft, true, 230);
  Career.StartReasons(Next, Career.EncoreKey <> '', Career.Secret, Reasons);
  StageText(X + 18 + StageW(112), 140, 40, IntToStr(Round(Reasons.Sum)), RoomColor(Reasons.Sum), 1, taLeft, true);
  StageText(X + 18 + StageW(112), 188, 13, Tr('SLOT_STARTS'), STAGE_MUTED);
  DrawReasons(Reasons, X + 10, 268, 244, 7);
  Button_(aiGo, 0, X, 442, 262, 58, Tr('SING_NEXT'), STAGE_CORAL);
end;

procedure TScreenCareer.DrawEncore;
var
  I, At: integer;
  X, W, F: single;
  Reasons: TReasons;
begin
  Header(Tr('ENCORE_TITLE'));
  StageRect(80, 100, 640, 84, 18, STAGE_INK, 0.84);
  StageParagraph(400, 114, 19, 600, Format(Tr('ENCORE_TEXT'), [Number(Career.Result_.Fans), Number(Career.Result_.Fans * 2),
      Number(Career.Result_.Fans div 2), ROOM_ENCORE]), STAGE_TEXT, 1, taCenter);
  W := (INNER - 18) / 2;
  for I := 0 to 1 do
  begin
    X := MARGIN + I * (W + 18);
    F := Area(aiEncore, I, X, 228, W, 210);
    StageButton(X, 228, W, 210, StageMix(STAGE_PANEL, STAGE_LINE, 0.7 * F), 0.97, F);
    At := Career.FindSong(Career.EncoreSongs[I]);
    if At < 0 then
      Continue;
    DrawCover(Career.EncoreSongs[I], X + 18, 246, 96);
    StageText(X + 18 + StageW(110), 246, 15, Tr('ENCORE_SHOUT'), STAGE_AMBER, 1, taLeft, true);
    StageParagraph(X + 18 + StageW(110), 268, 20, W - 36 - StageW(110), StageFitText(20, Career.Song(At).Title, true, 2 * (W - 60 - StageW(110))), STAGE_WHITE, 1, taLeft, true);
    StageText(X + 18 + StageW(110), 322, 15, Career.Song(At).Artist, STAGE_MUTED, 1, taLeft, false, W - 36 - StageW(110));
    Career.StartReasons(Career.EncoreSongs[I], true, Career.Secret, Reasons);
    StageText(X + 18, 354, 15, Format(Tr('ENCORE_STARTS'), [Round(Reasons.Sum)]), RoomColor(Reasons.Sum), 1, taLeft, true);
    DrawTraits(Career.Song(At), X + 18, 378);
    if Career.InRepertoire(Career.EncoreSongs[I]) < 0 then
      StageText(X + 18, 406, 14, Tr('ENCORE_NEW'), STAGE_MUTED, 1, taLeft, false, W - 36);
  end;
  Button_(aiEncore, 2, 270, 456, 260, 46, Format(Tr('ENCORE_BOW'), [Number(Career.Result_.Fans)]), STAGE_LINE);
end;

procedure TScreenCareer.DrawResult;
var
  A, Y, X: single;
  I, Shown, T: integer;
  S: UTF8String;
  R: TGigResult;
  Count: integer;

  procedure Line(const Caption, Value: UTF8String; const Col: TRGB; Delay: single);
  var
    B: single;
  begin
    B := EaseOut((Age - Delay) * 3);
    StageText(MARGIN + 18, Y, 18, Caption, STAGE_TEXT, B, taLeft, false, 250);
    StageText(MARGIN + 392, Y, 18, Value, Col, B, taRight, true);
    Y := Y + 27;
  end;

begin
  R := Career.Result_;
  if VENUES[Career.Gig.Venue].Twist = twShow then
    if R.Won then S := 'HEAD_SHOWWON' else S := 'HEAD_SHOW' + IntToStr(EnsureRange(R.OutAfter, 1, 3))
  else if VENUES[Career.Gig.Venue].Twist = twDuel then
    if R.Won then S := 'HEAD_DUELWON' else S := 'HEAD_DUELLOST'
  else if R.Encore = -1 then
    S := 'HEAD_ENCORE_BAD'
  else if R.Encore = 1 then
    S := 'HEAD_ENCORE_GOOD'
  else
    S := 'HEAD_' + IntToStr(RoomMood(R.Room)) + '_' + IntToStr((Career.Seed + Career.GigIndex) mod 2);
  Header(VenueName(Career.Gig.Venue));
  // the newspaper of the next day
  StageRect(MARGIN, 92, INNER, 66, 6, StageColor(0.93, 0.91, 0.86), 1);
  StageText(MARGIN + 14, 97, 12, Tr('PAPER'), StageColor(0.35, 0.33, 0.32), 1, taLeft, true);
  StageText(400, 112, 28, Fill(Tr(S)), StageColor(0.10, 0.10, 0.12), 1, taCenter, true, INNER - 30);

  StageRect(MARGIN, 172, 410, 328, 16, STAGE_PANEL, 0.92);
  Y := 186;
  Line(Tr('RESULT_AUDIENCE'), Number(R.Audience), STAGE_WHITE, 0.2);
  Line(Tr('RESULT_ROOM'), IntToStr(Round(R.Room)), RoomColor(R.Room), 0.5);
  Line(Tr('RESULT_WISHES'), IntToStr(R.Wishes) + ' / 4', STAGE_WHITE, 0.8);
  if Career.Gig.Wishes[3].Kind <> wkNone then
    Line(Tr('RESULT_SECRET'), WishText(Career.Gig.Wishes[3]), STAGE_TEAL, 1.1);
  case R.Encore of
    1:  Line(Tr('ENCORE'), Tr('ENCORE_WON'), STAGE_TEAL, 1.4);
    -1: Line(Tr('ENCORE'), Tr('ENCORE_LOST'), STAGE_CORAL, 1.4);
    2:  Line(Tr('ENCORE'), Tr('ENCORE_BOWED'), STAGE_MUTED, 1.4);
  end;
  A := EaseOut(Clamp01((Age - 1.6) / 1.4));
  Shown := Round(R.Fans * A);
  StageRect(MARGIN + 18, 340, 374, 1.5, 0, STAGE_LINE);
  if R.Fans >= 0 then
    StageText(MARGIN + 18, 352, 40, '+' + Number(Shown), STAGE_AMBER, 1, taLeft, true)
  else
    StageText(MARGIN + 18, 352, 40, Number(Shown), STAGE_CORAL, 1, taLeft, true);
  StageText(MARGIN + 392, 366, 20, Tr('RESULT_FANS'), STAGE_TEXT, 1, taRight, true);
  Count := Max(0, Career.Fans + Shown);
  StageText(MARGIN + 18, 406, 17, Format(Tr('RESULT_TOTAL'), [Number(Count)]), STAGE_MUTED, 1, taLeft);
  // the way to bigger rooms
  T := Career.Tier;
  if (T < 5) and (Career.GigIndex < GIG_FINAL) then
  begin
    StageRect(MARGIN + 18, 438, 374, 12, 6, STAGE_INK2);
    X := Clamp01((Count - TIER_FANS[T]) / (TIER_FANS[T + 1] - TIER_FANS[T]));
    StageGradientH(MARGIN + 18, 438, Max(StageW(12), 374 * X), 12, 6, STAGE_CORAL, STAGE_AMBER, 1, 1);
    if X >= 1 then
      StageText(MARGIN + 18, 458, 16, Tr('RESULT_TIER_UP'), STAGE_AMBER, EaseOut((Age - 2.8) * 3), taLeft, true, 374)
    else
      StageText(MARGIN + 18, 458, 16, Format(Tr('RESULT_TIER'), [Number(TIER_FANS[T + 1] - Count)]), STAGE_MUTED, 1, taLeft, false, 374);
  end;

  // the songs
  X := MARGIN + 426;
  StageRect(X, 172, INNER - 426, 262, 16, STAGE_PANEL, 0.92);
  Y := 184;
  for I := 0 to High(Career.Sung) do
  begin
    StageText(X + 14, Y, 17, TitleOf(Career.Sung[I].Key), STAGE_WHITE, 1, taLeft, true, 212);
    StageText(800 - MARGIN - 14, Y, 20, IntToStr(Round(Career.Sung[I].Room)), RoomColor(Career.Sung[I].Room), 1, taRight, true);
    S := Tr('MOOD_' + IntToStr(RoomMood(Career.Sung[I].Room)));
    if Career.Sung[I].Rival > 0 then
      if VENUES[Career.Gig.Venue].Twist = twShow then
        S := Format(Tr('SLOT_TARGET'), [Round(Career.Sung[I].Rival)])
      else
        S := Tr('RIVAL_' + Career.Rivals) + ' ' + IntToStr(Round(Career.Sung[I].Rival));
    if (Career.Sung[I].Room >= ROOM_GOOD) and Career.IsSignature(Career.Sung[I].Key) then
      S := Tr('SIGNATURE_NOW');
    StageText(X + 14, Y + 22, 14, S, STAGE_MUTED, 1, taLeft, false, 212);
    Y := Y + 52;
  end;
  if High(Career.Voice) >= 0 then
  begin
    S := Format(Tr('RESULT_HOLD'), [Career.Voice[High(Career.Voice)].Hold]);
    StageText(X + 14, 406, 15, S, StageMix(STAGE_TEAL, STAGE_TEXT, 0.4), 1, taLeft, true, INNER - 450);
  end;
  Button_(aiGo, 0, X, 446, INNER - 426, 54, Tr('CONTINUE'), STAGE_CORAL);
end;

procedure TScreenCareer.DrawReplay;
var
  X, P: single;
  I: integer;
begin
  if (Age > 0.8) and not Playing and (Length(Peaks) = 0) and not Assigned(Display.NextScreen) then
  begin
    SetLength(Peaks, 1);
    StartReplay;
  end;
  Header(Tr('REPLAY_TITLE'));
  StageRect(80, 96, 640, 320, 18, STAGE_INK, 0.84);
  if (Career.FirstStart >= 0) and Recording.Exists then
  begin
    StageParagraph(400, 116, 20, 580, Fill(Tr('REPLAY_TEXT')), STAGE_TEXT, EaseOut(Age * 2), taCenter);
    P := 0;
    if Playing and (Voice <> nil) then
      P := Voice.Position / Max(1, PlayLength);
    for I := 0 to High(Peaks) do
    begin
      X := 110 + I * 580 / Length(Peaks);
      if I / Length(Peaks) <= P then
        StageRect(X, 284 - 3 - 50 * Peaks[I], 2.6, 6 + 100 * Peaks[I], 1.3, STAGE_AMBER)
      else
        StageRect(X, 284 - 3 - 50 * Peaks[I], 2.6, 6 + 100 * Peaks[I], 1.3, STAGE_LINE);
    end;
    StageText(400, 366, 15, TitleOf(Career.FirstKey) + ', ' + VenueName(VENUE_ANCHOR), STAGE_MUTED, 1, taCenter);
  end
  else
    StageParagraph(400, 150, 20, 580, Fill(Format(Tr('REPLAY_NONE'), [Round(100 * Career.FirstPerf)])), STAGE_TEXT, EaseOut(Age * 2), taCenter);
  Button_(aiGo, 0, 250, 440, 300, 54, Tr('REPLAY_GO'), STAGE_CORAL);
end;

procedure TScreenCareer.DrawDone;
var
  H, Y: single;
  S: UTF8String;
  I, Signatures, Best: integer;
  Hold: single;

  procedure Fact(Column: integer; const Value, Caption: UTF8String);
  begin
    StageRect(MARGIN + Column * 182, 400, 174, 96, 14, STAGE_PANEL, 0.94 * EaseOut(Age * 2 - 1 - 0.3 * Column));
    StageText(MARGIN + Column * 182 + 87, 410, 30, Value, STAGE_AMBER, EaseOut(Age * 2 - 1 - 0.3 * Column), taCenter, true, 164);
    StageParagraph(MARGIN + Column * 182 + 87, 450, 14, 158, Caption, STAGE_TEXT, EaseOut(Age * 2 - 1 - 0.3 * Column), taCenter);
  end;

begin
  Header(Tr(Career.Ending + '_TITLE'));
  S := Tr(Career.Ending);
  if Career.Loyal then
    S := S + '\n' + Tr('END_LOYAL')
  else
    S := S + '\n' + Tr('END_BIG');
  if Career.Rival > 0 then
    S := S + '\n' + Tr('END_RIVAL_FRIEND')
  else
    S := S + '\n' + Tr('END_RIVAL_FOE');
  S := Fill(S);
  Y := 92;
  H := StageParagraph(0, 0, 18, 620, S, STAGE_TEXT, 0);
  StageRect(60, Y, 680, H + 36, 18, STAGE_INK, 0.86);
  StageParagraph(90, Y + 16, 18, 620, S, STAGE_TEXT, EaseOut(Age * 2));
  Signatures := 0;
  Best := -1;
  for I := 0 to High(Career.Repertoire) do
  begin
    if Career.Repertoire[I].Good >= 2 then
      Inc(Signatures);
    if (Best < 0) or (Career.Repertoire[I].Room > Career.Repertoire[Best].Room) then
      Best := I;
  end;
  Hold := 0;
  for I := 0 to High(Career.Voice) do
    Hold := Max(Hold, Career.Voice[I].Hold);
  if Career.LastPerf > Career.FirstPerf then
    Fact(0, Format('%d%% > %d%%', [Round(100 * Career.FirstPerf), Round(100 * Career.LastPerf)]), Fill(Tr('FACT_GROWTH')))
  else
    Fact(0, IntToStr(Length(Career.Repertoire)), Tr('FACT_SONGS'));
  Fact(1, IntToStr(Signatures), Tr('FACT_SIGNATURES'));
  Fact(2, Format('%.1f s', [Hold]), Tr('FACT_HOLD'));
  if Best >= 0 then
    Fact(3, IntToStr(Round(Career.Repertoire[Best].Room)), Format(Tr('FACT_BEST'), [TitleOf(Career.Repertoire[Best].Key)]));
  Button_(aiGo, 0, 290, 508, 220, 42, Tr('FINISH'), STAGE_CORAL);
end;

procedure TScreenCareer.DrawSongs;
var
  I, N, At: integer;
  X, Y, W, F, LX: single;
  S: UTF8String;
  Song: TCareerSong;
  Reasons: TReasons;
  Col: TRGB;
begin
  if PickSlot < 0 then
    Header(Tr('PICK_REHEARSE'))
  else
    Header(Tr('SLOT_' + IntToStr(PickSlot + 1)));
  // filters
  X := MARGIN;
  for I := 0 to 4 + Ord(Career.Secret) do
  begin
    case I of
      0: S := Tr('FILTER_BEST');
      1: S := Tr('FILTER_KNOWN');
      else S := WishText(Career.Gig.Wishes[I - 2]);
    end;
    if S = '' then
      Continue;
    W := StageTextWidth(15, S, true) + StageW(20);
    Area(aiFilter, I, X, 84, W, 28);
    Col := STAGE_PANEL;
    if Filter = I then
      Col := STAGE_TEAL;
    StageRect(X, 84, W, 28, 14, Col);
    StageText(X + W / 2, 88.5, 15, S, StageTextOn(Col), 1, taCenter, true);
    X := X + W + StageW(8);
  end;
  if Search <> '' then
    StageText(MARGIN, 124, 18, Tr('SEARCH') + ' ' + Search + '_', STAGE_AMBER, 1, taLeft, true, 440)
  else
    StageText(MARGIN, 125, 15, Tr('SEARCH_HINT'), STAGE_MUTED, 1, taLeft, false, 440);

  W := 446;
  N := Min(PICK_ROWS, Length(Picks) - Top);
  for I := 0 to N - 1 do
  begin
    At := Top + I;
    Song := Career.Song(Picks[At]);
    Y := PICK_Y + I * PICK_H;
    F := Area(aiRow, At, MARGIN, Y, W, PICK_H - 4);
    StageRect(MARGIN, Y, W, PICK_H - 4, 9, StageMix(STAGE_PANEL, STAGE_LINE, F), 0.94);
    if F > 0 then
      StageOutline(MARGIN, Y, W, PICK_H - 4, 9, 1.8, STAGE_WHITE);
    DrawCover(Song.Key, MARGIN + StageW(5), Y + 4, 28);
    LX := MARGIN + StageW(42);
    StageText(LX, Y + 2, 16, Song.Title, STAGE_WHITE, 1, taLeft, true, 330);
    StageText(LX, Y + 19, 13, Song.Artist, STAGE_MUTED, 1, taLeft, false, 230);
    for At := 0 to SET_SONGS - 1 do
      if Career.SetList[At] = Song.Key then
        StageText(MARGIN + W - 50, Y + 11, 13, Tr('IN_SET'), STAGE_TEAL, 1, taRight, true);
    StageText(MARGIN + W - 10, Y + 6, 21, IntToStr(Round(PickRoom[Top + I])), RoomColor(PickRoom[Top + I]), 1, taRight, true);
  end;
  if Length(Picks) = 0 then
  begin
    StageText(MARGIN, PICK_Y + 20, 18, Tr('NO_SONGS'), STAGE_TEXT);
    Exit;
  end;
  // scroll bar
  if Length(Picks) > PICK_ROWS then
  begin
    StageRect(MARGIN + W + 5, PICK_Y, 3, PICK_ROWS * PICK_H - 4, 1.5, STAGE_PANEL);
    StageRect(MARGIN + W + 5, PICK_Y + Top / Length(Picks) * (PICK_ROWS * PICK_H - 4), 3,
        Max(14, PICK_ROWS / Length(Picks) * (PICK_ROWS * PICK_H - 4)), 1.5, STAGE_MUTED);
  end;

  // what the crowd would say
  At := EnsureRange(FocusSub, 0, High(Picks));
  if FocusId <> aiRow then
    At := Top;
  Song := Career.Song(Picks[At]);
  X := MARGIN + W + 20;
  W := 800 - MARGIN - X;
  StageRect(X, PICK_Y - 34, W, PICK_ROWS * PICK_H + 30, 16, STAGE_PANEL, 0.94);
  DrawCover(Song.Key, X + 16, PICK_Y - 20, 84);
  LX := X + 16 + StageW(96);
  StageText(LX, PICK_Y - 20, 13, Tr('PICK_STARS'), STAGE_MUTED);
  for I := 1 to 5 do
    StageStar(LX + StageW(8 + (I - 1) * 17), PICK_Y + 6, 7, StageMix(STAGE_LINE, STAGE_AMBER, Ord(I <= Song.Stars)));
  if Song.Year > 0 then
    StageText(LX, PICK_Y + 20, 16, IntToStr(Song.Year), STAGE_TEXT, 1, taLeft, true);
  if Song.LongNote >= 1.5 then
    StageText(LX, PICK_Y + 42, 13, Format(Tr('PICK_LONGEST'), [Song.LongNote]), STAGE_TEXT, 1, taLeft, false, X + W - LX - 8);
  StageText(X + 16, PICK_Y + 74, 18, Song.Title, STAGE_WHITE, 1, taLeft, true, W - 30);
  StageText(X + 16, PICK_Y + 98, 14, Song.Artist, STAGE_MUTED, 1, taLeft, false, W - 30);
  StageClip(X, PICK_Y + 110, W - 6, 40);
  DrawTraits(Song, X + 16, PICK_Y + 122);
  StageClipOff;
  Career.StartReasons(Song.Key, false, Career.Secret, Reasons);
  DrawReasons(Reasons, X + 8, PICK_Y + 156, W - 20, 7);
  StageText(X + 16, PICK_Y + 318, 14, Tr('PICK_START'), STAGE_MUTED, 1, taLeft, false, W - 80);
  StageText(X + W - 16, PICK_Y + 306, 32, IntToStr(Round(Reasons.Sum)), RoomColor(Reasons.Sum), 1, taRight, true);
end;

procedure TScreenCareer.DrawVoice;
const
  CX = MARGIN + 18;
  CW = 384;
  CY = 128;
  CH = 150;
var
  I, N, Low_, High_, Row: integer;
  X, Y, Hold: single;
  P: array[0..GIG_COUNT - 1] of TRibbonPoint;
  Names: TStringList;
  S: UTF8String;
  Col: TRGB;
begin
  Header(Tr('VOICE_TITLE'));
  N := Min(GIG_COUNT, Length(Career.Voice));
  StageRect(MARGIN, 92, 420, 212, 16, STAGE_PANEL, 0.94);
  StageText(CX, 100, 15, Tr('VOICE_HITS'), STAGE_MUTED, 1, taLeft, true);
  for I := 1 to 3 do
    StageRect(CX, CY + CH * (1 - I * 0.25), CW, 0.8, 0, STAGE_LINE);
  Low_ := -1;
  High_ := -1;
  Hold := 0;
  for I := 0 to N - 1 do
  begin
    X := CX + CW * (I + 0.5) / GIG_COUNT;
    // the room as columns, the singing as line
    Y := CH * Career.Voice[I].Room / 100;
    StageRect(X - 10, CY + CH - Y, 20, Y, 5, StageMix(RoomColor(Career.Voice[I].Room), STAGE_PANEL, 0.45));
    P[I].X := X;
    P[I].Y := CY + CH * (1 - Career.Voice[I].Perf);
    P[I].Width := 3;
    P[I].Alpha := 1;
    StageText(X, CY + CH + 4, 12, IntToStr(Career.Voice[I].Gig + 1), STAGE_MUTED, 1, taCenter);
    Hold := Max(Hold, Career.Voice[I].Hold);
    if Career.Voice[I].Low >= 0 then
    begin
      if (Low_ < 0) or (Career.Voice[I].Low < Low_) then
        Low_ := Career.Voice[I].Low;
      High_ := Max(High_, Career.Voice[I].High);
    end;
  end;
  if N > 1 then
    StageRibbon(P, N, STAGE_WHITE);
  for I := 0 to N - 1 do
    StageDisc(P[I].X, P[I].Y, 4, STAGE_WHITE);

  StageRect(MARGIN, 318, 420, 182, 16, STAGE_PANEL, 0.94);
  if N = 0 then
    StageParagraph(CX, 332, 17, CW, Tr('VOICE_NONE'), STAGE_TEXT)
  else
  begin
    StageText(CX, 330, 15, Tr('VOICE_RANGE'), STAGE_MUTED, 1, taLeft, true);
    if Low_ >= 0 then
    begin
      StageText(CX, 350, 26, ToneName(Low_) + ' - ' + ToneName(High_), STAGE_WHITE, 1, taLeft, true);
      StageText(CX + 190, 356, 17, Format(Tr('VOICE_OCTAVES'), [(High_ - Low_) / 12]), STAGE_TEXT);
    end;
    StageText(CX, 390, 15, Tr('VOICE_HOLD'), STAGE_MUTED, 1, taLeft, true);
    StageText(CX, 410, 26, Format('%.1f s', [Hold]), STAGE_WHITE, 1, taLeft, true);
    if N > 1 then
    begin
      I := Round(100 * (Career.Voice[N - 1].Perf - Career.Voice[0].Perf));
      S := Format(Tr('VOICE_SINCE'), [Signed(I)]);
      StageParagraph(CX, 452, 16, CW, S, STAGE_TEXT);
    end;
  end;

  // repertoire, the best ones first
  StageRect(MARGIN + 436, 92, INNER - 436, 408, 16, STAGE_PANEL, 0.94);
  StageText(MARGIN + 450, 100, 15, Format(Tr('VOICE_REPERTOIRE'), [Length(Career.Repertoire)]), STAGE_MUTED, 1, taLeft, true);
  Names := TStringList.Create;
  try
    for I := 0 to High(Career.Repertoire) do
      Names.AddObject(Format('%.3d%.3d', [99 - Min(99, Career.Repertoire[I].Good * 10), 100 - Round(Career.Repertoire[I].Room)]), TObject(PtrInt(I)));
    Names.Sort;
    for Row := 0 to Min(10, Names.Count - 1) do
    begin
      I := PtrInt(Names.Objects[Row]);
      Y := 126 + Row * 30;
      Col := STAGE_LINE;
      if Career.IsWorn(Career.Repertoire[I].Key) then
        Col := STAGE_CORAL
      else if Career.IsSignature(Career.Repertoire[I].Key) then
        Col := STAGE_AMBER;
      StageStar(MARGIN + 456, Y + 10, 6.5, Col);
      StageText(MARGIN + 470, Y, 16, TitleOf(Career.Repertoire[I].Key), STAGE_WHITE, 1, taLeft, false, 204);
      if Career.Repertoire[I].Times > 0 then
        StageText(800 - MARGIN - 14, Y, 17, IntToStr(Round(Career.Repertoire[I].Room)), RoomColor(Career.Repertoire[I].Room), 1, taRight, true);
    end;
  finally
    Names.Free;
  end;
  X := MARGIN + 456;
  StageStar(X, 489, 5, STAGE_AMBER);
  StageText(X + 10, 482, 12.5, Tr('SIGNATURE'), STAGE_MUTED);
  StageStar(X + 90, 489, 5, STAGE_CORAL);
  StageText(X + 100, 482, 12.5, Tr('WORN'), STAGE_MUTED);
  Button_(aiGo, 0, 310, 510, 180, 40, Tr('BACK'), STAGE_LINE);
end;

function TScreenCareer.Draw: boolean;
var
  X, A, W: single;
  Venue: integer;
  Level, Crowd, Dim: single;
  I: integer;
  Known: boolean;
begin
  Result := true;
  if ScreenAct = 1 then
  begin
    Renderer.SetClearColor(STAGE_INK.R, STAGE_INK.G, STAGE_INK.B, 0);
    Renderer.ClearFrameBuffer(CLEAR_DEPTH or CLEAR_COLOR);
  end;
  Renderer.Blend := true;
  Age := Age + StageDelta;
  MessageAge := MessageAge + StageDelta;
  SetLength(Areas, 0);

  // behind everything: the place where the singer is
  Venue := VENUE_ANCHOR;
  Level := 50;
  Crowd := 0;
  Dim := 0.45;
  if (Career <> nil) and (Page in [cgPhase, cgSongs, cgVoice]) then
  begin
    Venue := Career.Gig.Venue;
    if Career.Phase in [cpSinging, cpEncore, cpResult, cpDone] then
    begin
      Crowd := 0.95;
      if Length(Career.Sung) > 0 then
        Level := Career.Sung[High(Career.Sung)].Room;
    end;
    if Career.Phase = cpEncore then
      Dim := 0.25;
    if Career.Phase = cpDone then
      Level := 92;
  end
  else if Page in [cgList, cgNew] then
  begin
    Venue := VENUE_FINAL + 3;
    Level := 80;
    Crowd := 1;
  end;
  DrawCareerScene(VENUES[Venue].Look, VENUES[Venue].Capacity, Level, Crowd, 0, StageTime * 1.7, Dim);

  Confetti.Draw;
  case Page of
    cgList:  DrawList;
    cgNew:   DrawNew;
    cgSongs: DrawSongs;
    cgVoice: DrawVoice;
    cgPhase:
      case Career.Phase of
        cpStory:    DrawStory;
        cpBookings: DrawBookings;
        cpSet:      DrawSet;
        cpSinging:  DrawBetween;
        cpEncore:   DrawEncore;
        cpResult:   DrawResult;
        cpReplay:   DrawReplay;
        cpDone:     DrawDone;
      end;
  end;
  // what was selected is not there any more
  Known := false;
  for I := 0 to High(Areas) do
    Known := Known or (Areas[I].Id = FocusId) and (Areas[I].Sub = FocusSub);
  if not Known then
    FocusId := aiNone;

  if MessageAge < 4.5 then
  begin
    A := Clamp01(MessageAge * 6) * Clamp01((4.5 - MessageAge) * 2);
    W := Min(700, StageTextWidth(18, Message_, true) + StageW(40));
    StageRect(400 - W / 2, 520, W, 36, 18, STAGE_INK, 0.95 * A);
    StageOutline(400 - W / 2, 520, W, 36, 18, 1.6, STAGE_AMBER, A);
    StageText(400, 527, 18, Message_, STAGE_WHITE, A, taCenter, true, W - 20);
  end;

  X := MARGIN;
  X := X + StageHint(X, 568, 'Enter', 'A', Tr('HINT_SELECT'));
  if Page = cgSongs then
    X := X + StageHint(X, 568, '< >', '', Tr('HINT_FILTER'));
  if Page = cgList then
    X := X + StageHint(X, 568, 'Del', '', Tr('HINT_FORGET'));
  if (Page = cgPhase) and (Career.Phase <> cpReplay) then
    X := X + StageHint(X, 568, 'V', '', Tr('HINT_VOICE'));
  if Page = cgPhase then
    StageHint(X, 568, 'Esc', 'B', Tr('HINT_LEAVE'))
  else
    StageHint(X, 568, 'Esc', 'B', Tr('HINT_BACK'));
end;

end.
