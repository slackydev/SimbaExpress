{
  SimbaExpress - Copyright (c) 2026, Jarl K. Holta
  Licensed under the Apache License, Version 2.0, see LICENSE.

  What the user does with the mouse and the keyboard, for a recording. A thread looks
  many times a second, so that nothing is lost while a script is busy with a picture.
}
unit se.recording;
{$I se.inc}

interface

uses
  se.types;

procedure WatchInput(Yes: Boolean);
{ The next thing that happened, or nothing: how many milliseconds ago it was,
  what (1 and 2 a button goes down and up, 3 and 4 a key, 5 the wheel), which,
  x and y. Of the wheel it is how far it was turned: more than 0 is down. }
function NextInput: TInt32Array;

implementation

uses
  SysUtils, Classes, se.window, se.wheel;

type
  TWatch = class(TThread)
    procedure Execute; override;
  end;
  TInputEvent = record
    Time: QWord;
    What, Code: Int32;
    Place: se.types.TPoint;
  end;

var
  Watch: TWatch;
  Lock: TRTLCriticalSection;
  Events: array of TInputEvent;

procedure TWatch.Execute;
var
  Keys, WereKeys: TDownKeys;
  Buttons, WereButtons: array[EMouseButton.LEFT..EMouseButton.MIDDLE] of Boolean;
  B: EMouseButton;
  i: Int32;

  procedure Add(What, Code: Int32);
  var E: TInputEvent;
  begin
    E.Time := GetTickCount64;
    E.What := What;
    E.Code := Code;
    E.Place := MousePosition;
    EnterCriticalSection(Lock);
    Insert(E, Events, Length(Events));
    LeaveCriticalSection(Lock);
  end;

begin
  // what is down already is not a part of it
  DownKeys(WereKeys);
  for B := EMouseButton.LEFT to EMouseButton.MIDDLE do WereButtons[B] := MouseIsDown(B);
  StartWheel;
  while not Terminated do
  begin
    i := Turned(6);
    if i <> 0 then Add(5, i);
    for B := EMouseButton.LEFT to EMouseButton.MIDDLE do
    begin
      Buttons[B] := MouseIsDown(B);
      if Buttons[B] <> WereButtons[B] then Add(1 + Ord(not Buttons[B]), Ord(B));
    end;
    DownKeys(Keys);
    for i := 0 to High(Keys) do
      if Keys[i] <> WereKeys[i] then Add(3 + Ord(not Keys[i]), i);
    WereButtons := Buttons;
    WereKeys := Keys;
  end;
  StopWheel;
end;

procedure WatchInput(Yes: Boolean);
begin
  if Yes = (Watch <> nil) then Exit;
  if Yes then
  begin
    MousePosition; // the display is opened by this thread
    Events := nil;
    Watch := TWatch.Create(False);
  end else
  begin
    Watch.Terminate;
    Watch.WaitFor;
    FreeAndNil(Watch);
  end;
end;

function NextInput: TInt32Array;
begin
  Result := nil;
  EnterCriticalSection(Lock);
  if Length(Events) > 0 then
  begin
    with Events[0] do
      Result := [Int32(GetTickCount64 - Time), What, Code, Place.X, Place.Y];
    Delete(Events, 0, 1);
  end;
  LeaveCriticalSection(Lock);
end;

initialization
  InitCriticalSection(Lock);
finalization
  WatchInput(False);
  DoneCriticalSection(Lock);

end.
