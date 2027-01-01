{* UltraStar Deluxe - Karaoke Game
 *
 * UltraStar Deluxe is the legal property of its developers, whose names
 * are too numerous to list here. Please refer to the COPYRIGHT
 * file distributed with this source distribution.
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; see the file COPYING. If not, write to
 * the Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
 * Boston, MA 02110-1301, USA.
 *
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/base/USkins.pas $
 * $Id: USkins.pas 3137 2015-09-14 00:11:19Z basisbit $
 *}

unit USkins;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UPath,
  UCommon;

type
  TSkinTexture = record
    Name:     string;
    FileName: IPath;
    Panel:    boolean;
    Special:  string; // "frame" or "key ...", see TSkin.Special
  end;

  TSkinEntry = record
    Theme:    string;
    Name:     string;
    Path:     IPath;
    FileName: IPath;

    DefaultColor: integer;
    Creator:  string; // not used yet
  end;

  TSkin = class
    Skin:        array of TSkinEntry;
    SkinTexture: array of TSkinTexture;
    SkinPath:    IPath;
    Color:       integer;
    constructor Create;
    procedure LoadList;
    procedure ParseDir(Dir: IPath);
    procedure LoadHeader(FileName: IPath);
    procedure LoadSkin(Name, Theme: string);
    function GetTextureFileName(TextureName: string): IPath;
    // a skin can declare textures as "panel": widgets are drawn as rounded panels instead of an image
    function IsPanel(TextureName: string): boolean;
    // other things that are drawn instead of an image: "frame" is an outline in the color of the static,
    // "key Esc B" a key cap, or the button B of a controller. Empty for normal textures
    function Special(TextureName: string): string;
    function GetSkinNumber(Name, Theme: string): integer;
    function GetDefaultColor(SkinNo: integer): integer;

    procedure GetSkinsByTheme(Theme: string; out Skins: TUTF8StringDynArray);
    function SkinExists(Name, Theme: string): boolean;

    procedure onThemeChange;
  end;

var
  Skin: TSkin;

implementation

uses
  IniFiles,
  Classes,
  SysUtils,
  Math,
  UIni,
  ULog,
  UMain,
  UPathUtils,
  UFileSystem;

constructor TSkin.Create;
begin
  inherited;
  LoadList;
//  LoadSkin('...');
//  SkinColor := Color;
end;

procedure TSkin.LoadList;
var
  Iter: IFileIterator;
  DirInfo: TFileInfo;
  I: integer;
begin
  for I := 0 to ThemePaths.Count - 1 do
  begin
    Iter := FileSystem.FileFind(IPath(ThemePaths[I]).Append('*'), faDirectory);
    while Iter.HasNext do
    begin
      DirInfo := Iter.Next();
      if (not DirInfo.Name.Equals('.')) and (not DirInfo.Name.Equals('..')) then
        ParseDir(IPath(ThemePaths[I]).Append(DirInfo.Name, pdAppend));
    end;
  end;
end;

procedure TSkin.ParseDir(Dir: IPath);
var
  Iter: IFileIterator;
  IniInfo: TFileInfo;
begin
  Iter := FileSystem.FileFind(Dir.Append('*.ini'), 0);
  while Iter.HasNext do
  begin
    IniInfo := Iter.Next;
    LoadHeader(Dir.Append(IniInfo.Name));
  end;
end;

procedure TSkin.LoadHeader(FileName: IPath);
var
  SkinIni: TMemIniFile;
  S:       integer;
  Theme, Name: string;
begin
  SkinIni := TMemIniFile.Create(FileName.ToNative);
  Theme    := SkinIni.ReadString('Skin', 'Theme', '');
  Name     := SkinIni.ReadString('Skin', 'Name', '');
  if (not SkinExists(Name, Theme)) then
  begin
    S := Length(Skin);
    SetLength(Skin, S+1);

    Skin[S].Path     := FileName.GetPath;
    Skin[S].FileName := FileName.GetName;
    Skin[S].Theme    := Theme;
    Skin[S].Name     := Name;
    Skin[S].Creator  := SkinIni.ReadString('Skin', 'Creator', '');
    Skin[S].DefaultColor := Max(0, GetArrayIndex(IColor, SkinIni.ReadString('Skin', 'Color', ''), true));
  end;
  SkinIni.Free;
end;

{ A skin can be based on the one of another theme (BaseSkin=OtherTheme/Name.ini).
  It lists the textures that differ. "none" removes a texture of the base skin. }
procedure TSkin.LoadSkin(Name, Theme: string);
var
  S: integer;

  procedure LoadTextures(const Dir, FileName: IPath; Depth: integer);
  var
    SkinIni: TMemIniFile;
    SL:      TStringList;
    T, I:    integer;
    Base:    IPath;
    Value:   string;
  begin
    SkinIni := TMemIniFile.Create(Dir.Append(FileName).ToNative);
    SL := TStringList.Create;
    try
      Value := SkinIni.ReadString('Skin', 'BaseSkin', '');
      if (Value <> '') and (Depth < 3) then
      begin
        Base := Dir.GetParent().Append(Path(Value));
        LoadTextures(Base.GetPath, Base.GetName, Depth + 1);
      end;

      SkinIni.ReadSection('Textures', SL);
      for T := 0 to SL.Count-1 do
      begin
        Value := SkinIni.ReadString('Textures', SL.Strings[T], '');
        I := High(SkinTexture);
        while (I >= 0) and (SkinTexture[I].Name <> SL.Strings[T]) do
          Dec(I);
        if (I < 0) then
        begin
          I := Length(SkinTexture);
          SetLength(SkinTexture, I + 1);
        end;
        SkinTexture[I].Name := SL.Strings[T];
        SkinTexture[I].Panel := SameText(Value, 'panel');
        SkinTexture[I].Special := '';
        if SameText(Value, 'frame') or (LowerCase(Copy(Value, 1, 4)) = 'key ') then
          SkinTexture[I].Special := Value;
        if (Value = '') or SkinTexture[I].Panel or SameText(Value, 'none') or (SkinTexture[I].Special <> '') then
          SkinTexture[I].FileName := PATH_NONE
        else
          SkinTexture[I].FileName := Dir.Append(Path(Value));
      end;
    finally
      SL.Free;
      SkinIni.Free;
    end;
  end;

begin
  S        := GetSkinNumber(Name, Theme);
  SkinPath := Skin[S].Path;
  SetLength(SkinTexture, 0);
  LoadTextures(SkinPath, Skin[S].FileName, 0);
end;

function TSkin.IsPanel(TextureName: string): boolean;
var
  T: integer;
begin
  Result := false;
  for T := 0 to High(SkinTexture) do
    if (SkinTexture[T].Name = TextureName) then
      Result := SkinTexture[T].Panel;
end;

function TSkin.Special(TextureName: string): string;
var
  T: integer;
begin
  Result := '';
  for T := 0 to High(SkinTexture) do
    if (SkinTexture[T].Name = TextureName) then
      Result := SkinTexture[T].Special;
end;

function TSkin.GetTextureFileName(TextureName: string): IPath;
var
  T: integer;
begin
  Result := PATH_NONE;
  
  for T := 0 to High(SkinTexture) do
  begin
    if (SkinTexture[T].Name = TextureName) and
       (SkinTexture[T].FileName.IsSet) then
    begin
      Result := SkinTexture[T].FileName;
    end;
  end;

  if (TextureName <> '') and (Result.IsSet) then
  begin
    //Log.LogError('', '-----------------------------------------');
    //Log.LogError('Was not able to retrieve Texture for ' + TextureName + ' - ' + Result.ToNative, 'TSkin.GetTextureFileName');
  end;
end;

function TSkin.GetSkinNumber(Name, Theme: string): integer;
var
  S: integer;
begin
  Result := 0; // set default to the first available skin
  for S := 0 to High(Skin) do
    if (CompareText(Skin[S].Name, Name) = 0) and (CompareText(Skin[S].Theme, Theme) = 0) then
      Result := S;
end;

procedure TSkin.GetSkinsByTheme(Theme: string; out Skins: UCommon.TUTF8StringDynArray);
  var
    I: Integer;
    Len: integer;
begin
  SetLength(Skins, 0);
  Len := 0;

  for I := 0 to High(Skin) do
    if CompareText(Theme, Skin[I].Theme) = 0 then
    begin
      SetLength(Skins, Len + 1);
      Skins[Len] := Skin[I].Name;
      Inc(Len);
    end;
end;

{ returns number of default color for skin with
  index SkinNo in ISkin (not in the actual skin array) }
function TSkin.GetDefaultColor(SkinNo: integer): integer;
  var
    I: Integer;
begin
  Result := 0;

  for I := 0 to High(Skin) do
    if CompareText(ITheme[Ini.Theme], Skin[I].Theme) = 0 then
    begin
      if SkinNo > 0 then
        Dec(SkinNo)
      else
      begin
        Result := Skin[I].DefaultColor;
        Break;
      end;
    end;
end;

function TSkin.SkinExists(Name, Theme: string): boolean;
var
  I: integer;
begin
  Result := false;
  for I := Low(Skin) to High(Skin) do
  begin
    if ((Name = Skin[I].Name) and (Theme = Skin[I].Theme)) then
    begin
      Result := true;
      Exit;
    end;
  end;
end;

procedure TSkin.onThemeChange;
begin
  Ini.SkinNo:=0;
  GetSkinsByTheme(ITheme[Ini.Theme], ISkin);
end;

end.
