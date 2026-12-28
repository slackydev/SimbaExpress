{
  SimbaExpress - Copyright (c) 2026, Jarl K. Holta
  Licensed under the Apache License, Version 2.0, see LICENSE.

  Moves the mouse like a hand does, on a thread of its own: the script either
  waits for it or goes on with something else. The idea, a mouse pulled to its goal
  by gravity and off it by wind, is BenLand100's WindMouse.
}
unit se.mouse;
{$I se.inc}

{$PACKENUM 1} // as in scripts

interface

uses
  se.types, se.window;

type
  TMouseMove = record
    Window: TWindowId;       // the goal is in it, and goes along when it moves
    Offset: TPoint;          // where (0, 0) of the script is in the window
    Dest: TPoint;
    Speed, Gravity, Wind: Double;
    Accuracy: Double;        // this near is there
    Timeout: Int32;          // in milliseconds
  end;
  PMouseMove = ^TMouseMove;

  EMoveState = (ARRIVED, MOVING, STOPPED, TIMED_OUT);

procedure StartMove(const Move: TMouseMove); // instead of a move that goes on
procedure RedirectMove(Dest: se.types.TPoint);
procedure StopMove;
function MoveState: EMoveState;

var
  HoldMouse: Boolean = False; // while the script is paused

implementation

uses
  SysUtils, Classes, SyncObjs, Math;

type
  TMover = class(TThread)
  protected
    procedure Execute; override;
  end;

var
  Lock: TRTLCriticalSection;
  Wake: TEvent;
  Mover: TMover = nil;
  Current: TMouseMove;
  Turn: Int32 = 0; // counts the moves: a newer one ends the one before
  State: EMoveState = EMoveState.ARRIVED;

procedure Travel(MyTurn: Int32);
var
  M: TMouseMove;
  At, Last, Goal: se.types.TPoint;
  X, Y, VX, VY, WX, WY, Far, Left, Step, Speed: Double;
  Deadline, Started: QWord;
  Due: Double; // when the next step is to be made

  // False when this move is over. The rest of the thread never holds the lock
  function Look: Boolean;
  var B: TBox;
  begin
    EnterCriticalSection(Lock);
    Result := (Turn = MyTurn) and (State = EMoveState.MOVING);
    M := Current;
    LeaveCriticalSection(Lock);
    if not Result then Exit;
    B := WindowBounds(M.Window);
    Goal.X := M.Dest.X + M.Offset.X + B.X1;
    Goal.Y := M.Dest.Y + M.Offset.Y + B.Y1;
    Left := Hypot(Goal.X - X, Goal.Y - Y);
  end;

  procedure Done(How: EMoveState);
  begin
    EnterCriticalSection(Lock);
    if (Turn = MyTurn) and (State = EMoveState.MOVING) then State := How;
    LeaveCriticalSection(Lock);
  end;

begin
  Last := MousePosition;
  X := Last.X; Y := Last.Y;
  VX := 0; VY := 0; WX := 0; WY := 0;
  Far := 1;
  if Look then Far := Max(Left, 1);
  Started := GetTickCount64;
  Due := Started;
  while Look do
  begin
    if HoldMouse then
    begin
      Sleep(10);
      Inc(Started, 10);
      Due := GetTickCount64;
      Continue;
    end;
    if Left <= Max(M.Accuracy, 0.5) then
    begin
      if M.Accuracy <= 1 then MoveMouse(Goal);
      begin Done(EMoveState.ARRIVED); Exit; end;
    end;
    Deadline := Started + QWord(Max(M.Timeout, 0));
    if GetTickCount64 > Deadline then begin Done(EMoveState.TIMED_OUT); Exit; end;

    Far := Max(Far, Left); // the goal may have gone away
    // fast in the middle, slow where it starts and ends
    Step := Sqrt(Far) * (0.35 + 1.5 * Sin(Pi * EnsureRange(0.12 + (1 - Left / Far) * 0.8, 0, 1)));
    Step := Max(1.5, Min(Left, Step));
    if Left > 12 then
    begin
      WX := WX / 1.8 + (Random * 2 - 1) * M.Wind / 2.2;
      WY := WY / 1.8 + (Random * 2 - 1) * M.Wind / 2.2;
      VX := VX * 0.7 + WX + M.Gravity * (Goal.X - X) / Left * 0.3;
      VY := VY * 0.7 + WY + M.Gravity * (Goal.Y - Y) / Left * 0.3;
      Speed := Hypot(VX, VY);
      if Speed > Step then
      begin
        VX := VX / Speed * Step;
        VY := VY / Speed * Step;
      end;
    end else
    begin
      Step := Min(Step, Left);
      VX := (Goal.X - X) / Left * Step;
      VY := (Goal.Y - Y) / Left * Step;
    end;
    X += VX;
    Y += VY;
    At.X := Round(X); At.Y := Round(Y);
    if (At.X <> Last.X) or (At.Y <> Last.Y) then MoveMouse(At);
    Last := At;
    // some systems sleep for 16 ms at least: more steps are made at once then, for the same speed
    Due := Max(Due + (4 + Random * 6) * 10 / Max(M.Speed, 0.1), GetTickCount64 - 40.0);
    if Due > GetTickCount64 then Sleep(Max(1, Round(Due - GetTickCount64)));
  end;
end;

procedure TMover.Execute;
var MyTurn: Int32;
begin
  while True do
  begin
    Wake.WaitFor(INFINITE);
    EnterCriticalSection(Lock);
    MyTurn := Turn;
    LeaveCriticalSection(Lock);
    Travel(MyTurn);
  end;
end;

procedure StartMove(const Move: TMouseMove);
begin
  EnterCriticalSection(Lock);
  Current := Move;
  Inc(Turn);
  State := EMoveState.MOVING;
  LeaveCriticalSection(Lock);
  if Mover = nil then
  begin
    MousePosition; // connects to the display first
    Mover := TMover.Create(False);
  end;
  Wake.SetEvent;
end;

procedure RedirectMove(Dest: se.types.TPoint);
begin
  EnterCriticalSection(Lock);
  Current.Dest := Dest;
  LeaveCriticalSection(Lock);
end;

procedure StopMove;
begin
  EnterCriticalSection(Lock);
  if State = EMoveState.MOVING then State := EMoveState.STOPPED;
  LeaveCriticalSection(Lock);
end;

function MoveState: EMoveState;
begin
  EnterCriticalSection(Lock);
  Result := State;
  LeaveCriticalSection(Lock);
end;

initialization
  InitCriticalSection(Lock);
  Wake := TEvent.Create(nil, False, False, '');
end.
