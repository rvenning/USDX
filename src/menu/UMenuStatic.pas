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
 * $URL: svn://basisbit@svn.code.sf.net/p/ultrastardx/svn/trunk/src/menu/UMenuStatic.pas $
 * $Id: UMenuStatic.pas 1692 2009-04-24 18:43:12Z k-m_schindler $
 *}

unit UMenuStatic;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  SysUtils,
  URenderer,
  UMenuInteract;

type
  TStatic = class
    public
      Texture:           TTexture; // Button Screen position and size
      Visible:           boolean;

      // for list item
      TextureSelect:     TTexture;
      TextureDeselect:   TTexture; // Button Screen position and size

      //Reflection Mod
      Reflection:        boolean;
      Reflectionspacing: single;

      Special:           string; // drawn instead of an image, see TSkin.Special

      procedure Draw;
      constructor Create(Textura: TTexture); overload;
      destructor Destroy; override;
      function GetMouseOverArea: TMouseOverRect;
  end;

implementation
uses
  UCommon,
  UDisplay,
  UStage;

procedure TStatic.Draw;
var
  Key, Pad: string;
  P: integer;
begin
  if Special <> '' then
  begin
    if not Visible then
      Exit;
    StageZ := Texture.Z;
    if SameText(Special, 'frame') then
      StageOutline(Texture.X, Texture.Y, Texture.W, Texture.H, 7, 3,
        StageColor(Texture.ColR * Texture.Int, Texture.ColG * Texture.Int, Texture.ColB * Texture.Int), Texture.Alpha)
    else
    begin
      // key <keyboard> <controller>
      Key := Copy(Special, 5, Length(Special));
      Pad := '';
      P := Pos(' ', Key);
      if P > 0 then
      begin
        Pad := Copy(Key, P + 1, Length(Key));
        Key := Copy(Key, 1, P - 1);
      end;
      StageKey(Texture.X, Texture.Y + (Texture.H - STAGE_KEY_H) / 2, Key, Pad, Texture.Alpha);
    end;
    StageZ := 0;
  end
  else if Visible and Texture.Panel then
  begin
    StageZ := Texture.Z;
    StageRect(Texture.X, Texture.Y, Texture.W, Texture.H, 10,
      StageColor(Texture.ColR * Texture.Int, Texture.ColG * Texture.Int, Texture.ColB * Texture.Int), Texture.Alpha);
    StageZ := 0;
  end
  else if Visible then
  begin
    Texture.Reflection := Reflection;
    Texture.ReflectionSpacing := ReflectionSpacing;
    Renderer.DrawTexture(Texture);
  end;
end;

constructor TStatic.Create(Textura: TTexture);
begin
  inherited Create;
  Texture := Textura;
end;

destructor TStatic.Destroy();
begin
  Texture.Free;
  TextureSelect.Free;
  TextureDeselect.Free;
  inherited;
end;

function TStatic.GetMouseOverArea: TMouseOverRect;
begin
  if not(Display.Cursor_HiddenByScreen) then
  begin
    Result.X := Texture.X;
    Result.Y := Texture.Y;
    Result.W := Texture.W;
    Result.H := Texture.H;
  end;
end;

end.
