// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * Test driver, only compiled in with -dDEVDRIVER (tools/dev/build-win.sh dev).
 *
 * Runs the script named by the environment variable USDX_DEV_SCRIPT. It sends
 * real SDL input events, takes screenshots, measures frame times and can feed a
 * synthetic singer into the capture buffers. One command per line:
 *
 *   wait <ms>              key <name> [shift|ctrl|alt]    text <string>
 *   repeat <n> <ms> <key>  mouse <x> <y> (window pixels)  click | wheel <dy>
 *   shot <file.jpg>        perf start | perf stop <label>
 *   sing <on|off>          state                          quit
 *   seek <seconds>         waitsing
 *}
unit UDevDriver;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

procedure DevDriverTick;      // before the events are polled
procedure DevDriverAfterDraw; // frame is drawn, but not swapped yet

implementation

uses
  UPitchTracker,
  USongTraits,
  {$IFDEF MSWINDOWS}
  Windows,
  {$ENDIF}
  Classes,
  Math,
  SysUtils,
  sdl2,
  UBeatTimer,
  UCareerStage,
  UDisplay,
  UGraphic,
  UImage,
  UIni,
  UMusic,
  UNote,
  UPath,
  URecord,
  URenderer,
  UScreenSingController,
  USongs;

const
  RATE = 44100;
  MAX_SINGERS = 6;

var
  Script: TStringList = nil;
  Loaded: boolean = false;
  Line: integer = 0;
  WaitUntil: cardinal = 0;
  WaitStart: cardinal = 0;
  ShotName: string = '';
  RepeatLeft: integer = 0;
  RepeatDelay: integer = 0;
  RepeatKey: string = '';
  Singing: boolean = false;
  AutoUntil: integer = -1;
  AutoWait: cardinal = 0;
  LastSing: cardinal = 0;
  Phase: array[0..MAX_SINGERS-1] of double;
  CurTone: array[0..MAX_SINGERS-1] of double;
  PerfOn: boolean = false;
  PerfLast: UInt64 = 0;
  PerfTimes: array of double;
  Out_: TextFile;

procedure Say(const S: string);
begin
  WriteLn(Out_, Format('[%8d] %s', [SDL_GetTicks, S]));
  Flush(Out_);
end;

{$IFDEF MSWINDOWS}
{ reports where the main thread hangs and ends the process }
var
  LastTick: cardinal = 0;
  MainThread: THandle;

function Watchdog(Param: pointer): ptrint;
type
  PQWordArray = ^TQWordArray;
  TQWordArray = array[0..511] of QWord;
var
  Raw: array[0..SizeOf(TContext) + 15] of byte;
  Context: PContext;
  I, N: integer;
begin
  Result := 0;
  repeat
    Windows.Sleep(500);
  until SDL_GetTicks - LastTick > 12000;
  SuspendThread(MainThread);
  Context := pointer((PtrUInt(@Raw) + 15) and not PtrUInt(15));
  Context^.ContextFlags := CONTEXT_FULL;
  GetThreadContext(MainThread, Context^);
  WriteLn(StdErr, 'HANG at', BackTraceStrFunc(pointer(Context^.Rip)));
  N := 0;
  for I := 0 to 511 do
    if (PQWordArray(Context^.Rsp)^[I] > $100001000) and (PQWordArray(Context^.Rsp)^[I] < $101000000) and (N < 25) then
    begin
      WriteLn(StdErr, BackTraceStrFunc(pointer(PQWordArray(Context^.Rsp)^[I])));
      Inc(N);
    end;
  Flush(StdErr);
  TerminateProcess(GetCurrentProcess, 3);
end;
{$ENDIF}

function KeyCode(const Name: string): TSDL_KeyCode;
var
  N: string;
begin
  N := UpperCase(Name);
  if N = 'RETURN' then Result := SDLK_RETURN
  else if N = 'ESC' then Result := SDLK_ESCAPE
  else if N = 'UP' then Result := SDLK_UP
  else if N = 'DOWN' then Result := SDLK_DOWN
  else if N = 'LEFT' then Result := SDLK_LEFT
  else if N = 'RIGHT' then Result := SDLK_RIGHT
  else if N = 'SPACE' then Result := SDLK_SPACE
  else if N = 'TAB' then Result := SDLK_TAB
  else if N = 'BACKSPACE' then Result := SDLK_BACKSPACE
  else if N = 'PAGEUP' then Result := SDLK_PAGEUP
  else if N = 'PAGEDOWN' then Result := SDLK_PAGEDOWN
  else if N = 'HOME' then Result := SDLK_HOME
  else if N = 'END' then Result := SDLK_END
  else if Length(N) = 1 then Result := Ord(LowerCase(N)[1])
  else Result := SDL_GetKeyFromName(PAnsiChar(AnsiString(Name)));
end;

procedure PushKey(const Name, Modifier: string);
var
  Event: TSDL_Event;
  M: word;
begin
  M := KMOD_NONE;
  if Modifier = 'shift' then M := KMOD_LSHIFT
  else if Modifier = 'ctrl' then M := KMOD_LCTRL
  else if Modifier = 'alt' then M := KMOD_LALT;
  SDL_SetModState(TSDL_KeyMod(M));
  FillChar(Event, SizeOf(Event), 0);
  Event.type_ := SDL_KEYDOWN;
  Event.key.state := 1;
  Event.key.keysym.sym := KeyCode(Name);
  Event.key.keysym._mod := M;
  SDL_PushEvent(@Event);
end;

procedure PushText(const S: string);
var
  Event: TSDL_Event;
  I: integer;
begin
  for I := 1 to Length(S) do
  begin
    FillChar(Event, SizeOf(Event), 0);
    Event.type_ := SDL_TEXTINPUT;
    Event.text.text[0] := AnsiChar(S[I]);
    SDL_PushEvent(@Event);
  end;
end;

procedure PushMouse(Kind: cardinal; X, Y, Wheel: integer);
var
  Event: TSDL_Event;
begin
  FillChar(Event, SizeOf(Event), 0);
  Event.type_ := Kind;
  if Kind = SDL_MOUSEWHEEL then
    Event.wheel.y := Wheel
  else
  begin
    Event.button.button := SDL_BUTTON_LEFT;
    Event.button.x := X;
    Event.button.y := Y;
    if Kind = SDL_MOUSEMOTION then
    begin
      Event.motion.x := X;
      Event.motion.y := Y;
    end;
  end;
  SDL_PushEvent(@Event);
end;

var
  MouseX: integer = 0;
  MouseY: integer = 0;

procedure SayState;
var
  I: integer;
  S: string;
begin
  S := Format('interaction=%d', [Display.CurrentScreen^.Interaction]);
  if Display.CurrentScreen = @ScreenSong then
    S := S + Format(' screen=song visible=%d artist="%s" title="%s"', [CatSongs.VisibleSongs,
        CatSongs.Song[ScreenSong.Interaction].Artist, CatSongs.Song[ScreenSong.Interaction].Title]) +
        Format(' sort=%s/%d show=%d value=%.3f stars=%d genre="%s" year=%d', [ISorting[Ini.Sorting], Ord(Ini.SortReversed),
        CatSongs.CatNumShow, CatSongs.Song[ScreenSong.Interaction].Difficulty,
        DifficultyStars(CatSongs.Song[ScreenSong.Interaction].Difficulty),
        CatSongs.Song[ScreenSong.Interaction].Genre, CatSongs.Song[ScreenSong.Interaction].Year]);
  if (Display.CurrentScreen = @ScreenSing) or (Display.CurrentScreen = @ScreenScore) then
    for I := 0 to PlayersPlay-1 do
      S := S + Format(' P%d=%d/%d/%d', [I+1, Player[I].ScoreInt, Player[I].ScoreGoldenInt, Player[I].ScoreLineInt]);
  for I := 0 to Min(PlayersPlay, Length(Player))-1 do
    S := S + Format(' [%s %d %d]', [Player[I].Name, Player[I].Level, Ini.PlayerColor[I]]);
  Say(S);
end;

procedure PerfStop(const Name: string);
var
  I, J, Slow: integer;
  Sum, T: double;
begin
  PerfOn := false;
  if Length(PerfTimes) = 0 then
    Exit;
  for I := 1 to High(PerfTimes) do
  begin
    T := PerfTimes[I];
    J := I - 1;
    while (J >= 0) and (PerfTimes[J] > T) do
    begin
      PerfTimes[J+1] := PerfTimes[J];
      Dec(J);
    end;
    PerfTimes[J+1] := T;
  end;
  Sum := 0;
  Slow := 0;
  for I := 0 to High(PerfTimes) do
  begin
    Sum := Sum + PerfTimes[I];
    if PerfTimes[I] > 25 then Inc(Slow);
  end;
  Say(Format('perf %s frames=%d avg=%.2f p50=%.2f p99=%.2f max=%.2f over25ms=%d', [Name,
      Length(PerfTimes), Sum / Length(PerfTimes), PerfTimes[Length(PerfTimes) div 2],
      PerfTimes[(Length(PerfTimes) * 99) div 100], PerfTimes[High(PerfTimes)], Slow]));
end;

{ player 1 sings well with vibrato, the others are off for some of the notes }
procedure FeedSingers;
var
  Now_: cardinal;
  Count, P, I, N, L, Track, NoteIndex: integer;
  Beat, Target, Freq, S: double;
  Found: boolean;
  Sound: TCaptureBuffer;
begin
  Now_ := SDL_GetTicks;
  Count := Round((Now_ - LastSing) * RATE / 1000);
  LastSing := Now_;
  if (Display.CurrentScreen <> @ScreenSing) or (CurrentSong = nil) or (Count <= 0) then
    Exit;
  if Count > 4000 then
    Count := 4000;
  Beat := LyricsState.MidBeatD;
  for P := 0 to Min(PlayersPlay, MAX_SINGERS) - 1 do
  begin
    Track := 0;
    if CurrentSong.isDuet then
      Track := P mod 2;
    Found := false;
    Target := 0;
    NoteIndex := 0;
    for L := 0 to CurrentSong.Tracks[Track].High do
      for N := 0 to CurrentSong.Tracks[Track].Lines[L].HighNote do
        with CurrentSong.Tracks[Track].Lines[L].Notes[N] do
          if (Beat >= StartBeat - 0.3) and (Beat < StartBeat + Duration) then
          begin
            Found := true;
            Target := Tone;
            NoteIndex := L * 7 + N;
          end;
    if (P > 0) and (NoteIndex mod 3 = P mod 3) then
      Target := Target + 4 - (NoteIndex mod 2) * 7;
    if P = 0 then
      Target := Target + 0.35 * Sin(Now_ / 1000 * 2 * Pi * 5.5);
    CurTone[P] := CurTone[P] + (Target - CurTone[P]) * Min(1, Count / RATE / 0.035);

    Sound := AudioInputProcessor.Sound[P];
    Sound.SimulateCapture;
    Sound.LockAnalysisBuffer;
    Move(Sound.AnalysisBuffer[Count], Sound.AnalysisBuffer[0], (4096 - Count) * SizeOf(smallint));
    Freq := 261.63 * Power(2, CurTone[P] / 12);
    while Freq > 900 do Freq := Freq / 2;
    while Freq < 90 do Freq := Freq * 2;
    for I := 4096 - Count to 4095 do
    begin
      Phase[P] := Frac(Phase[P] + Freq / RATE);
      S := 0;
      if Found then
        S := 6000 * Sin(2*Pi*Phase[P]) + 3500 * Sin(4*Pi*Phase[P]) + 1800 * Sin(6*Pi*Phase[P]) + Random(300) - 150;
      Sound.AnalysisBuffer[I] := Round(S);
    end;
    Sound.UnlockAnalysisBuffer;
    if Sound.KeepAll then
      Sound.LogBuffer.Write(Sound.AnalysisBuffer[4096 - Count], Count * SizeOf(smallint));
  end;
end;

{ plays a career on the real screens until this gig, 99: to the end }
procedure AutoCareer;
begin
  if (AutoUntil < 0) or Assigned(Display.NextScreen) or (SDL_GetTicks < AutoWait) then
    Exit;
  AutoWait := SDL_GetTicks + 900;
  if CareerLive then
  begin
    if (Display.CurrentScreen = @ScreenSing) and (LyricsState.MidBeatD > CurrentSong.Medley.StartBeat) then
      CareerStage.Simulate(0.25 + 0.7 * Random);
  end
  else if (Display.CurrentScreen = @ScreenCareer) then
  begin
    if ScreenCareer.Reached(AutoUntil) then
      AutoUntil := -1
    else
      ScreenCareer.Step;
  end;
end;

{ checks the pitch detection with synthetic voices }
procedure PitchTest;
var
  S: array[0..703] of single;
  I, K, N, Bad: integer;
  F, R, Cents, Worst, P: double;
begin
  Bad := 0;
  N := 0;
  Worst := 0;
  F := 70;
  while F < 1000 do
  begin
    for K := 0 to 3 do
    begin
      // fundamental with harmonics; K=2: weak fundamental, K=3: noisy
      for I := 0 to High(S) do
      begin
        P := 2 * Pi * F * I / 11025 + K;
        S[I] := 0.25 * Sin(P) + 0.15 * Sin(2 * P) + 0.1 * Sin(3 * P);
        if K = 2 then S[I] := S[I] - 0.18 * Sin(P);
        if K = 3 then S[I] := S[I] + 0.08 * (Random - 0.5);
      end;
      R := DetectFrequency(S, 11025);
      Inc(N);
      if R <= 0 then
        Cents := 9999
      else
        Cents := Abs(1200 * Log2(R / F));
      if Cents > 25 then
      begin
        Inc(Bad);
        if Bad < 8 then
          Say(Format('pitchtest %.1f Hz kind %d: %.1f Hz', [F, K, R]));
      end
      else if Cents > Worst then
        Worst := Cents;
    end;
    F := F * 1.037;
  end;
  for I := 0 to High(S) do
    S[I] := Random - 0.5;
  Say(Format('pitchtest %d tones, %d wrong, worst %.1f cents, noise: %.1f Hz', [N, Bad, Worst, DetectFrequency(S, 11025)]));
end;

procedure DevDriverTick;
var
  S, Cmd, A, B: string;
  Args: TStringList;
  I: integer;
begin
  if not Loaded then
  begin
    Loaded := true;
    if GetEnvironmentVariable('USDX_DEV_SCRIPT') <> '' then
    begin
      Script := TStringList.Create;
      Script.LoadFromFile(GetEnvironmentVariable('USDX_DEV_SCRIPT'));
      AssignFile(Out_, GetEnvironmentVariable('USDX_DEV_SCRIPT') + '.out');
      Rewrite(Out_);
      LastSing := SDL_GetTicks;
      Say('start');
      {$IFDEF MSWINDOWS}
      LastTick := SDL_GetTicks;
      DuplicateHandle(GetCurrentProcess, GetCurrentThread, GetCurrentProcess, @MainThread, 0, false, DUPLICATE_SAME_ACCESS);
      BeginThread(@Watchdog);
      {$ENDIF}
    end;
  end;
  if Script = nil then
    Exit;
  {$IFDEF MSWINDOWS}
  LastTick := SDL_GetTicks;
  {$ENDIF}

  if Singing then
    FeedSingers;
  AutoCareer;

  while true do
  begin
    if (SDL_GetTicks < WaitUntil) or (ShotName <> '') then
      Exit;
    if RepeatLeft > 0 then
    begin
      Dec(RepeatLeft);
      PushKey(RepeatKey, '');
      WaitUntil := SDL_GetTicks + cardinal(RepeatDelay);
      Exit;
    end;
    if Line >= Script.Count then
      Exit;
    S := Trim(Script[Line]);
    Inc(Line);
    if (S = '') or (S[1] = '#') then
      Continue;
    Args := TStringList.Create;
    try
      Args.Delimiter := ' ';
      Args.DelimitedText := S;
      Cmd := LowerCase(Args[0]);
      A := '';
      B := '';
      if Args.Count > 1 then A := Args[1];
      if Args.Count > 2 then B := Args[2];
      if (GetEnvironmentVariable('USDX_DEV_TRACE') <> '') and ((Cmd <> 'waitsing') or (WaitStart = 0)) then
        Say('> ' + S);

      if Cmd = 'wait' then WaitUntil := SDL_GetTicks + cardinal(StrToInt(A))
      else if Cmd = 'key' then
      begin
        PushKey(A, B);
        Exit;
      end
      else if Cmd = 'text' then PushText(Copy(S, 6, MaxInt))
      else if Cmd = 'repeat' then
      begin
        RepeatLeft := StrToInt(A);
        RepeatDelay := StrToInt(B);
        RepeatKey := Args[3];
      end
      else if Cmd = 'mouse' then
      begin
        MouseX := StrToInt(A);
        MouseY := StrToInt(B);
        PushMouse(SDL_MOUSEMOTION, MouseX, MouseY, 0);
      end
      else if Cmd = 'click' then
      begin
        PushMouse(SDL_MOUSEBUTTONDOWN, MouseX, MouseY, 0);
        PushMouse(SDL_MOUSEBUTTONUP, MouseX, MouseY, 0);
      end
      else if Cmd = 'wheel' then PushMouse(SDL_MOUSEWHEEL, 0, 0, StrToInt(A))
      else if Cmd = 'shot' then ShotName := A
      else if Cmd = 'state' then SayState
      else if Cmd = 'traits' then
      begin
        for I := 0 to High(CatSongs.Song) do
          with CatSongs.Song[I] do
            if not Main then
              Say(Format('trait %.2f %d %.1f %d %d | %s - %s | %s', [Pace, Ord(Mood), LongNote, DifficultyStars(Difficulty), Year, Artist, Title, Genre]));
      end
      else if Cmd = 'pitchtest' then PitchTest
      else if Cmd = 'sing' then Singing := A = 'on'
      else if Cmd = 'careerauto' then AutoUntil := StrToInt(A)
      else if Cmd = 'careerwait' then
      begin
        if AutoUntil >= 0 then
          Dec(Line)
        else
          Say('career: ' + ScreenCareer.Status);
        Exit;
      end
      else if Cmd = 'careerdrop' then
      begin
        AudioPlayback.Position := CareerStage.DropTime;
        LyricsState.SetCurrentTime(CareerStage.DropTime);
      end
      else if Cmd = 'careerstep' then ScreenCareer.Step
      else if Cmd = 'careerskip' then ScreenCareer.Skip(StrToInt(A), 0.65)
      // ends the song of the career as if it was sung like this, 0..1
      else if Cmd = 'careersong' then
      begin
        if CareerLive then
          CareerStage.Simulate(StrToFloatDef(A, 0.7))
      end
      else if Cmd = 'seek' then
      begin
        AudioPlayback.Position := StrToFloat(A);
        LyricsState.SetCurrentTime(StrToFloat(A));
        LyricsState.UpdateBeats();
      end
      else if Cmd = 'waitsing' then
      begin
        if Display.CurrentScreen = @ScreenSing then
          WaitStart := 0
        else
        begin
          if WaitStart = 0 then
            WaitStart := SDL_GetTicks;
          if SDL_GetTicks - WaitStart > 8000 then
          begin
            Say('FAILED: no singing screen after 8 s');
            Script.Clear;
            Script.Add('shot failed.jpg');
            Script.Add('quit');
            Line := 0;
            Exit;
          end;
          Dec(Line);
          WaitUntil := SDL_GetTicks + 100;
        end;
      end
      else if Cmd = 'perf' then
      begin
        if A = 'start' then
        begin
          SetLength(PerfTimes, 0);
          PerfLast := 0;
          PerfOn := true;
        end
        else
          PerfStop(B);
      end
      else if Cmd = 'quit' then
      begin
        Say('quit');
        Display.Fade := 0;
        Display.NextScreenWithCheck := nil;
        Display.CheckOK := true;
      end
      else
        Say('unknown command: ' + S);
    finally
      Args.Free;
    end;
  end;
end;

procedure DevDriverAfterDraw;
var
  Data: PByte;
  Surface: PSDL_Surface;
  RowSize: integer;
  T: UInt64;
begin
  if Script = nil then
    Exit;
  if PerfOn then
  begin
    T := SDL_GetPerformanceCounter;
    if PerfLast <> 0 then
    begin
      SetLength(PerfTimes, Length(PerfTimes) + 1);
      PerfTimes[High(PerfTimes)] := (T - PerfLast) * 1000 / SDL_GetPerformanceFrequency;
    end;
    PerfLast := T;
  end;
  if ShotName <> '' then
  begin
    Data := Renderer.GetFrameBufferData(RowSize);
    Surface := SDL_CreateRGBSurfaceFrom(Data, ScreenW, ScreenH, 24, RowSize, $0000FF, $00FF00, $FF0000, 0);
    WriteJPGImage(Path(ShotName), Surface, 90);
    SDL_FreeSurface(Surface);
    FreeMem(Data);
    Say('shot ' + ShotName);
    ShotName := '';
  end;
end;

end.
