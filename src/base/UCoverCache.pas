// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{*
 * Square covers for the song grid and the menus.
 *
 * Images are read, cropped to a square and scaled down by a worker thread. The
 * main thread only uploads finished pixels, a few per frame, so scrolling through
 * a big library never waits for the disk. All functions of this unit have to be
 * called by the main thread.
 *}
unit UCoverCache;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UCommon,
  UPath,
  URenderer;

const
  COVER_SMALL = 256;
  COVER_LARGE = 512;

type
  TCoverState = (csWaiting, csLoading, csPixels, csReady, csFailed);

{ Call once per frame before covers are requested }
procedure CoverCacheNextFrame;

{ Returns nil until the cover is available. The texture belongs to the cache and is only valid in this frame.
  Average is the mean color of the cover. }
function CoverCacheGet(const FileName: IPath; Size: integer; out State: TCoverState; out Average: TRGB): TTexture;

{ Forget everything, e.g. after the songs were reloaded }
procedure CoverCacheClear;

// small JPEG file of a cover, empty: cannot be read. For any thread, takes a while
function CoverThumbnail(const FileName: UTF8String; Size: integer): RawByteString;

implementation

uses
  Classes,
  Math,
  sdl2,
  SysUtils,
  UImage;

const
  MAX_SMALL = 180;
  MAX_LARGE = 4;
  UPLOADS_PER_FRAME = 3;
  // requests that are not renewed for this many frames are dropped
  STALE_FRAMES = 20;

type
  TCoverEntry = class
    FileName: string; // UTF-8
    Size:     integer;
    State:    TCoverState;
    LastUsed: cardinal; // frame
    Dropped:  boolean;  // removed from the list while the worker was using it
    Pixels:   array of byte;
    Average:  TRGB;
    Texture:  TTexture;
    destructor Destroy; override;
  end;

var
  Entries:  TStringList = nil; // sorted, main thread changes it while holding the lock
  Lock:     PSDL_Mutex = nil;
  Wake:     PSDL_Cond = nil;
  Worker:   TThreadID;
  Running:  boolean = false;
  Quit:     boolean = false;
  Frame:    cardinal = 0;
  Uploads:  integer = 0;

destructor TCoverEntry.Destroy;
begin
  Texture.Free;
  inherited;
end;

{ Worker thread }

procedure ReadPixels(Entry: TCoverEntry);
var
  Source, Surface: PSDL_Surface;
  Crop, Left, Top, X, Y, SX, SY, X1, X2, Y1, Y2, I, N: integer;
  R, G, B, A, Weight: integer;
  SumR, SumG, SumB: double;
  Line: PByte;
  Corner, DX, DY, D: double;
begin
  Source := LoadImage(Path(Entry.FileName));
  if Source = nil then
    Exit;
  Surface := SDL_ConvertSurfaceFormat(Source, {$IFDEF ENDIAN_BIG}SDL_PIXELFORMAT_RGBA8888{$ELSE}SDL_PIXELFORMAT_ABGR8888{$ENDIF}, 0);
  SDL_FreeSurface(Source);
  if Surface = nil then
    Exit;

  if (Surface^.w > 0) and (Surface^.h > 0) then
  begin
    SetLength(Entry.Pixels, Entry.Size * Entry.Size * 4);
    Crop := Min(Surface^.w, Surface^.h);
    Left := (Surface^.w - Crop) div 2;
    Top := (Surface^.h - Crop) div 2;
    SumR := 0;
    SumG := 0;
    SumB := 0;
    Corner := Entry.Size * 0.075;
    I := 0;
    for Y := 0 to Entry.Size - 1 do
    begin
      Y1 := Top + Y * Crop div Entry.Size;
      Y2 := Max(Y1, Top + (Y + 1) * Crop div Entry.Size - 1);
      for X := 0 to Entry.Size - 1 do
      begin
        // mean of all source pixels below this one
        X1 := Left + X * Crop div Entry.Size;
        X2 := Max(X1, Left + (X + 1) * Crop div Entry.Size - 1);
        R := 0;
        G := 0;
        B := 0;
        Weight := 0;
        N := 0;
        for SY := Y1 to Y2 do
        begin
          Line := PByte(Surface^.pixels) + SY * Surface^.pitch + X1 * 4;
          for SX := X1 to X2 do
          begin
            A := Line[3];
            Inc(R, Line[0] * A div 255);
            Inc(G, Line[1] * A div 255);
            Inc(B, Line[2] * A div 255);
            Inc(Weight, A);
            Inc(N);
            Inc(Line, 4);
          end;
        end;
        R := R div N;
        G := G div N;
        B := B div N;
        SumR := SumR + R;
        SumG := SumG + G;
        SumB := SumB + B;

        // rounded corners
        A := 255;
        DX := Max(Corner - X - 0.5, X + 0.5 - (Entry.Size - Corner));
        DY := Max(Corner - Y - 0.5, Y + 0.5 - (Entry.Size - Corner));
        if (DX > 0) and (DY > 0) then
        begin
          D := Corner - Sqrt(DX * DX + DY * DY);
          A := Round(255 * EnsureRange(D + 0.5, 0, 1));
        end;

        Entry.Pixels[I] := R;
        Entry.Pixels[I+1] := G;
        Entry.Pixels[I+2] := B;
        Entry.Pixels[I+3] := A;
        Inc(I, 4);
      end;
    end;
    N := Entry.Size * Entry.Size * 255;
    Entry.Average.R := SumR / N;
    Entry.Average.G := SumG / N;
    Entry.Average.B := SumB / N;
  end;
  SDL_FreeSurface(Surface);
end;

function CoverThumbnail(const FileName: UTF8String; Size: integer): RawByteString;
var
  Entry: TCoverEntry;
begin
  Result := '';
  Entry := TCoverEntry.Create;
  try
    Entry.FileName := FileName;
    Entry.Size := Size;
    ReadPixels(Entry);
    if Length(Entry.Pixels) > 0 then
      Result := JPGOfPixels(@Entry.Pixels[0], Size, Size, 82);
  finally
    Entry.Free;
  end;
end;

// the cover that was requested last is the one the player is looking at
function NextRequest: TCoverEntry;
var
  I: integer;
  Entry: TCoverEntry;
begin
  Result := nil;
  for I := 0 to Entries.Count - 1 do
  begin
    Entry := TCoverEntry(Entries.Objects[I]);
    if (Entry.State = csWaiting) and (Entry.LastUsed + STALE_FRAMES >= Frame) and
       ((Result = nil) or (Entry.LastUsed > Result.LastUsed) or
        ((Entry.LastUsed = Result.LastUsed) and (Entry.Size > Result.Size))) then
      Result := Entry;
  end;
end;

function WorkerMain(Data: Pointer): PtrInt;
var
  Entry: TCoverEntry;
  Done: TCoverState;
begin
  Result := 0;
  // only the main thread has this from the start, but the JPEG decoder of macOS needs it here
  DisableFloatingPointExceptions;
  SDL_LockMutex(Lock);
  while not Quit do
  begin
    Entry := NextRequest;
    if Entry = nil then
    begin
      SDL_CondWait(Wake, Lock);
      Continue;
    end;
    Entry.State := csLoading;
    SDL_UnlockMutex(Lock);

    Done := csFailed;
    try
      ReadPixels(Entry);
      if Length(Entry.Pixels) > 0 then
        Done := csPixels;
    except
      // a broken image must not end the game, the song is shown without a cover
    end;

    SDL_LockMutex(Lock);
    if Entry.Dropped then
      Entry.Free
    else
      Entry.State := Done;
  end;
  SDL_UnlockMutex(Lock);
end;

{ Main thread }

procedure Start;
begin
  Entries := TStringList.Create;
  Entries.UseLocale := false;
  Entries.CaseSensitive := true;
  Entries.Sorted := true;
  Lock := SDL_CreateMutex;
  Wake := SDL_CreateCond;
  Quit := false;
  Worker := BeginThread(@WorkerMain, nil);
  Running := true;
end;

// the lock has to be held
procedure RemoveEntry(Index: integer);
var
  Entry: TCoverEntry;
begin
  Entry := TCoverEntry(Entries.Objects[Index]);
  Entries.Delete(Index);
  if Entry.State = csLoading then
    Entry.Dropped := true // freed by the worker
  else
    Entry.Free;
end;

procedure CoverCacheNextFrame;
var
  Size, Limit, I, Count, Oldest: integer;
  Entry: TCoverEntry;
begin
  if not Running then
    Start;
  SDL_LockMutex(Lock);
  Inc(Frame);
  Uploads := 0;
  // remove the covers that were not used for the longest time
  for Size := 0 to 1 do
  begin
    if Size = 0 then
      Limit := MAX_SMALL
    else
      Limit := MAX_LARGE;
    repeat
      Count := 0;
      Oldest := -1;
      for I := 0 to Entries.Count - 1 do
      begin
        Entry := TCoverEntry(Entries.Objects[I]);
        if (Entry.Size > COVER_SMALL) = (Size = 1) then
        begin
          Inc(Count);
          if (Entry.LastUsed + 1 < Frame) and
             ((Oldest < 0) or (Entry.LastUsed < TCoverEntry(Entries.Objects[Oldest]).LastUsed)) then
            Oldest := I;
        end;
      end;
      if (Count > Limit) and (Oldest >= 0) then
      begin
        RemoveEntry(Oldest);
        Dec(Count);
      end
      else
        Break;
    until Count <= Limit;
  end;
  SDL_UnlockMutex(Lock);
end;

function CoverCacheGet(const FileName: IPath; Size: integer; out State: TCoverState; out Average: TRGB): TTexture;
var
  Key: string;
  Index: integer;
  Entry: TCoverEntry;
begin
  Result := nil;
  Average.R := 0;
  Average.G := 0;
  Average.B := 0;
  State := csFailed;
  if (FileName = nil) or FileName.IsUnset then
    Exit;
  if not Running then
    Start;

  Key := IntToStr(Size) + '|' + FileName.ToUTF8;
  SDL_LockMutex(Lock);
  if not Entries.Find(Key, Index) then
  begin
    Entry := TCoverEntry.Create;
    Entry.FileName := FileName.ToUTF8;
    UniqueString(Entry.FileName);
    Entry.Size := Size;
    Entry.State := csWaiting;
    Entry.LastUsed := Frame;
    Index := Entries.AddObject(Key, Entry);
    SDL_CondSignal(Wake);
  end;
  Entry := TCoverEntry(Entries.Objects[Index]);
  if (Entry.State = csWaiting) and (Entry.LastUsed <> Frame) then
    SDL_CondSignal(Wake); // may have been dropped as stale
  Entry.LastUsed := Frame;
  if (Entry.State = csPixels) and (Uploads < UPLOADS_PER_FRAME) then
  begin
    Entry.Texture := Renderer.CreateTexture(PChar(@Entry.Pixels[0]), PATH_NONE, Size, Size, TEXTURE_TYPE_TRANSPARENT, true);
    SetLength(Entry.Pixels, 0);
    Entry.State := csReady;
    Inc(Uploads);
  end;
  State := Entry.State;
  if State = csReady then
  begin
    Result := Entry.Texture;
    Average := Entry.Average;
  end;
  SDL_UnlockMutex(Lock);
end;

procedure CoverCacheClear;
begin
  if not Running then
    Exit;
  SDL_LockMutex(Lock);
  while Entries.Count > 0 do
    RemoveEntry(Entries.Count - 1);
  SDL_UnlockMutex(Lock);
end;

procedure Stop;
begin
  SDL_LockMutex(Lock);
  Quit := true;
  SDL_CondSignal(Wake);
  SDL_UnlockMutex(Lock);
  // the process ends, so textures and entries are not worth to be freed one by one
  WaitForThreadTerminate(Worker, 3000);
  Running := false;
end;

initialization

finalization
  if Running then
    Stop;

end.
