// UltraStar Deluxe - Karaoke Game
// SPDX-License-Identifier: GPL-2.0-or-later

unit UMenuBackgroundStage;

interface

{$IFDEF FPC}
  {$MODE Delphi}
{$ENDIF}

{$I switches.inc}

uses
  UThemes,
  UMenuBackground;

//TMenuBackgroundStage - animated stage, see UStage
//--------

type
  TMenuBackgroundStage = class (TMenuBackground)
    public
      constructor Create(const ThemedSettings: TThemeBackground); override;
      procedure   Draw; override;
  end;

implementation
uses
  UStage;

constructor TMenuBackgroundStage.Create(const ThemedSettings: TThemeBackground);
begin
  inherited;
end;

procedure   TMenuBackgroundStage.Draw;
begin
  StageBackground;
end;

end.
