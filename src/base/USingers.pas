// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

{ The people who have been singing: name, avatar and difficulty.
  Kept in the section [Singers] of the config file. }
unit USingers;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

type
  TSinger = record
    Name:   UTF8String;
    Avatar: UTF8String; // MD5 of the picture like in Ini.PlayerAvatar, empty: none
    Level:  integer;    // difficulty, index of IDifficulty
  end;

const
  MAX_SINGER_NAME = 24;

function  SingerCount: integer;
function  SingerAt(Index: integer): TSinger;
function  SingerFind(const Name: UTF8String): integer; // -1: unknown
// adds the singer or updates the one with this name. Names like "Player1" are not kept
procedure SingerRemember(const Name, Avatar: UTF8String; Level: integer);
procedure SingerForget(Index: integer);
// remembers everybody who is set up to sing now
procedure SingersFromPlayers;
procedure SingersSave;

function  IsPlaceholderName(const Name: UTF8String): boolean;

implementation

uses
  IniFiles,
  Math,
  SysUtils,
  UIni,
  ULog,
  UPath,
  UUnicodeUtils;

const
  SECTION = 'Singers';

var
  List:    array of TSinger;
  Loaded:  boolean = false;
  Changed: boolean = false;

procedure Load;
var
  IniFile: TIniFile;
  I, Count: integer;
  Singer: TSinger;
begin
  if Loaded then
    Exit;
  Loaded := true;
  IniFile := TIniFile.Create(Ini.Filename.ToNative);
  try
    Count := EnsureRange(IniFile.ReadInteger(SECTION, 'Count', 0), 0, 1000);
    for I := 1 to Count do
    begin
      Singer.Name := Trim(IniFile.ReadString(SECTION, 'Name' + IntToStr(I), ''));
      Singer.Avatar := IniFile.ReadString(SECTION, 'Avatar' + IntToStr(I), '');
      Singer.Level := EnsureRange(IniFile.ReadInteger(SECTION, 'Level' + IntToStr(I), 1), 0, High(IDifficulty));
      if (Singer.Name = '') or (SingerFind(Singer.Name) >= 0) then
        Continue;
      SetLength(List, Length(List) + 1);
      List[High(List)] := Singer;
    end;
  finally
    IniFile.Free;
  end;
end;

procedure SingersSave;
var
  IniFile: TIniFile;
  I: integer;
begin
  if not Changed then
    Exit;
  Changed := false;
  try
    IniFile := TIniFile.Create(Ini.Filename.ToNative);
    try
      IniFile.CacheUpdates := true;
      IniFile.EraseSection(SECTION);
      IniFile.WriteInteger(SECTION, 'Count', Length(List));
      for I := 0 to High(List) do
      begin
        IniFile.WriteString(SECTION, 'Name' + IntToStr(I + 1), List[I].Name);
        IniFile.WriteString(SECTION, 'Avatar' + IntToStr(I + 1), List[I].Avatar);
        IniFile.WriteInteger(SECTION, 'Level' + IntToStr(I + 1), List[I].Level);
      end;
      IniFile.UpdateFile;
    finally
      IniFile.Free;
    end;
  except
    on E: Exception do // for example a write protected file
      Log.LogError('The singers could not be saved: ' + E.Message, 'SingersSave');
  end;
end;

function SingerCount: integer;
begin
  Load;
  Result := Length(List);
end;

function SingerAt(Index: integer): TSinger;
begin
  Load;
  Result := List[Index];
end;

function SingerFind(const Name: UTF8String): integer;
var
  I: integer;
begin
  Load;
  for I := 0 to High(List) do
    if UTF8CompareText(List[I].Name, Name) = 0 then
      Exit(I);
  Result := -1;
end;

function IsPlaceholderName(const Name: UTF8String): boolean;
var
  I: integer;
begin
  Result := Trim(Name) = '';
  for I := 1 to IMaxPlayerCount do
    if SameText(Trim(Name), 'Player' + IntToStr(I)) or SameText(Trim(Name), 'Player ' + IntToStr(I)) then
      Exit(true);
end;

procedure SingerRemember(const Name, Avatar: UTF8String; Level: integer);
var
  I: integer;
begin
  if IsPlaceholderName(Name) then
    Exit;
  I := SingerFind(Trim(Name));
  if I < 0 then
  begin
    I := Length(List);
    SetLength(List, I + 1);
    List[I].Name := Trim(Name);
    Changed := true;
  end;
  if (List[I].Avatar <> Avatar) or (List[I].Level <> Level) then
    Changed := true;
  List[I].Avatar := Avatar;
  List[I].Level := EnsureRange(Level, 0, High(IDifficulty));
end;

procedure SingerForget(Index: integer);
var
  I: integer;
begin
  Load;
  if (Index < 0) or (Index > High(List)) then
    Exit;
  for I := Index to High(List) - 1 do
    List[I] := List[I + 1];
  SetLength(List, Length(List) - 1);
  Changed := true;
end;

procedure SingersFromPlayers;
var
  I: integer;
begin
  for I := 0 to IPlayersVals[Ini.Players] - 1 do
    SingerRemember(Ini.Name[I], Ini.PlayerAvatar[I], Ini.PlayerLevel[I]);
  SingersSave;
end;

end.
