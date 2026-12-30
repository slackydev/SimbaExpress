{
  SimbaExpress - Copyright (c) 2026, Jarl K. Holta
  Licensed under the Apache License, Version 2.0, see LICENSE.

  The windows, mouse and keyboard of the system: X11 or Windows. Coordinates are
  of the screen, boxes hold their last pixel. Keys are the virtual key codes of
  Windows on both.
}
unit se.window;
{$I se.inc}

{$PACKENUM 1} // as in scripts

interface

uses
  se.types;

type
  TWindowId = type PtrUInt;
  TWindowArray = array of TWindowId;
  EMouseButton = (LEFT, RIGHT, MIDDLE, SCROLL_UP, SCROLL_DOWN);
  EWindowInfo = (VALID, VISIBLE, ACTIVE);

function DesktopWindow: TWindowId;
function ActiveWindow: TWindowId;
function TopWindows: TWindowArray;                 // the lowest first
function ChildWindows(W: TWindowId): TWindowArray; // the lowest first
function RootWindow(W: TWindowId): TWindowId;      // the top window that it is in
function WindowIs(W: TWindowId; What: EWindowInfo): Boolean;
function WindowTitle(W: TWindowId): string;
function WindowClass(W: TWindowId): string;
function WindowPID(W: TWindowId): Int32;
function WindowBounds(W: TWindowId): TBox;
function WindowInner(W: TWindowId): TBox;            // without its title and its frame
procedure MoveWindowTo(W: TWindowId; const B: TBox);
function ActivateWindow(W: TWindowId): Boolean;
{ The innermost window at a place of the screen, not counting those of a process:
  the frame that is dragged about to pick a window is one too. }
function WindowAt(P: TPoint; NotOf: Int32): TWindowId;

{ Clicks on it go to what is behind it, as with the overlays that graphics drivers and
  chat programs lay over the whole screen. }
function ClicksPass(W: TWindowId): Boolean;

{ The pixels of a box that is inside of the window, from its top left corner.
  False if the system would not say. }
function CaptureWindow(W: TWindowId; const B: TBox; Dest: PPixel): Boolean;

function MousePosition: TPoint;
procedure MoveMouse(P: TPoint);
procedure MouseButton(Button: EMouseButton; Down: Boolean);
function MouseIsDown(Button: EMouseButton): Boolean;
procedure Key(Code: Int32; Down: Boolean);
function KeyIsDown(Code: Int32): Boolean;
type
  TDownKeys = array[0..511] of Boolean;
{ All keys that are down now, by their codes, as KeyOfChar has them. Shift, control and
  alt are those of the left (160, 162, 164) and the right (161, 163, 165). }
procedure DownKeys(out Down: TDownKeys);
{ The key that types a character, and whether shift (1), control (2) or alt (4)
  are held for it. False if the layout has none. }
function KeyOfChar(C: Char; out Code, Shift: Int32): Boolean;

implementation

uses
  SysUtils,
{$IFDEF WINDOWS}
  Windows;
{$I se.window_windows.inc}
{$ELSE}
  ctypes, dynlibs;
{$I se.window_x11.inc}
{$ENDIF}

function WindowAt(P: se.types.TPoint; NotOf: Int32): TWindowId;

  function Holds(W: TWindowId): Boolean;
  var B: TBox;
  begin
    if not WindowIs(W, EWindowInfo.VISIBLE) or ClicksPass(W) then Exit(False);
    B := WindowBounds(W);
    Result := (P.X >= B.X1) and (P.X <= B.X2) and (P.Y >= B.Y1) and (P.Y <= B.Y2);
  end;

var
  All: TWindowArray;
  i: Int32;
  Deeper: Boolean;
  Hit: TWindowId;
begin
  Result := DesktopWindow;
  All := nil;
  // the system knows best which one a click goes to
  Hit := HitWindow(P);
  if (Hit <> 0) and ((NotOf = 0) or (WindowPID(Hit) <> NotOf)) then Result := Hit
  else All := TopWindows;
  for i := High(All) downto 0 do
    if Holds(All[i]) and ((NotOf = 0) or (WindowPID(All[i]) <> NotOf)) then
    begin
      Result := All[i];
      Break;
    end;
  if Result = DesktopWindow then Exit;
  repeat
    Deeper := False;
    All := ChildWindows(Result);
    for i := High(All) downto 0 do
      if Holds(All[i]) then
      begin
        Result := All[i];
        Deeper := True;
        Break;
      end;
  until not Deeper;
end;

end.
