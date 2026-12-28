{
  SimbaExpress - Copyright (c) 2026, Jarl K. Holta
  Licensed under the Apache License, Version 2.0, see LICENSE.

  How far the mouse wheel was turned, in any program. No system can be asked for that, it
  only tells when it happens: Windows by a hook, X11 by the raw events of XInput 2.
  All of it is called from one thread, that calls Turned often.
}
unit se.wheel;
{$I se.inc}

interface

procedure StartWheel;
{ Waits for so many milliseconds, and gives the clicks of the wheel since the last time:
  more than 0 is down. }
function Turned(Wait: Int32): Int32;
procedure StopWheel;

implementation

uses
  SysUtils,
{$IFDEF WINDOWS}
  Windows;
{$ELSE}
  ctypes, dynlibs;
{$ENDIF}

{$IFDEF WINDOWS}
type
  TMouseHook = record
    Place: Windows.TPoint;
    Data, Flags, Time: DWORD;
    Extra: PtrUInt;
  end;

var
  Hook: HHOOK;
  Turns: Int32; // 120 are a click, and some mice tell less at a time

function OnMouse(Code: LongInt; W: WPARAM; L: LPARAM): LRESULT; stdcall;
const WHEEL = $020A;
begin
  if (Code >= 0) and (W = WHEEL) then
    Turns := Turns - SmallInt(TMouseHook(Pointer(L)^).Data shr 16);
  Result := CallNextHookEx(Hook, Code, W, L);
end;

procedure StartWheel;
begin
  Turns := 0;
  Hook := SetWindowsHookEx(14 {WH_MOUSE_LL}, @OnMouse, GetModuleHandle(nil), 0);
end;

function Turned(Wait: Int32): Int32;
var
  M: TMsg;
  Stop, Now_: QWord;
begin
  // the mouse stands still until the hook has answered, so it is never kept waiting
  Stop := GetTickCount64 + Wait;
  repeat
    Now_ := GetTickCount64;
    if Now_ >= Stop then Break;
    MsgWaitForMultipleObjects(0, nil, False, Stop - Now_, QS_ALLINPUT);
    while PeekMessage(M, 0, 0, 0, PM_REMOVE) do DispatchMessage(M);
  until False;
  Result := Turns div 120;
  Turns := Turns - Result * 120;
end;

procedure StopWheel;
begin
  if Hook <> 0 then UnhookWindowsHookEx(Hook);
  Hook := 0;
end;

{$ELSE}
type
  TEventMask = record
    Device, Len: cint;
    Mask: Pointer;
  end;
  // XGenericEventCookie, in a buffer as large as XEvent
  TCookie = record
    Kind: cint;
    Serial: culong;
    Sent: cint;
    Display: Pointer;
    Extension, What: cint;
    Cookie: cuint;
    Data: Pointer;
    Rest: array[0..23] of clong;
  end;
  TRawEvent = record
    Kind: cint;
    Serial: culong;
    Sent: cint;
    Display: Pointer;
    Extension, What: cint;
    Time: culong;
    Device, Source, Detail: cint;
  end;
  PRawEvent = ^TRawEvent;

var
  X11, Xi: TLibHandle;
  Display: Pointer;
  Opcode: cint;
  XPending: function(D: Pointer): cint; cdecl;
  XNextEvent: function(D: Pointer; out E: TCookie): cint; cdecl;
  XGetEventData: function(D: Pointer; var E: TCookie): cint; cdecl;
  XFreeEventData: procedure(D: Pointer; var E: TCookie); cdecl;
  XCloseDisplay: function(D: Pointer): cint; cdecl;

procedure StartWheel;
const RAW_PRESS = 15;
var
  XOpenDisplay: function(Name: PChar): Pointer; cdecl;
  XDefaultRootWindow: function(D: Pointer): culong; cdecl;
  XQueryExtension: function(D: Pointer; Name: PChar; out Op, Event, Error: cint): cint; cdecl;
  XFlush: function(D: Pointer): cint; cdecl;
  XIQueryVersion: function(D: Pointer; var Major, Minor: cint): cint; cdecl;
  XISelectEvents: function(D: Pointer; Window: culong; Masks: Pointer; Count: cint): cint; cdecl;
  Event, Error, Major, Minor: cint;
  Bits: array[0..3] of Byte;
  Mask: TEventMask;
begin
  Display := nil;
  X11 := LoadLibrary('libX11.so.6');
  Xi := LoadLibrary('libXi.so.6');
  if (X11 = 0) or (Xi = 0) then Exit; // then the wheel is not recorded
  Pointer(XOpenDisplay) := GetProcAddress(X11, 'XOpenDisplay');
  Pointer(XCloseDisplay) := GetProcAddress(X11, 'XCloseDisplay');
  Pointer(XDefaultRootWindow) := GetProcAddress(X11, 'XDefaultRootWindow');
  Pointer(XQueryExtension) := GetProcAddress(X11, 'XQueryExtension');
  Pointer(XFlush) := GetProcAddress(X11, 'XFlush');
  Pointer(XPending) := GetProcAddress(X11, 'XPending');
  Pointer(XNextEvent) := GetProcAddress(X11, 'XNextEvent');
  Pointer(XGetEventData) := GetProcAddress(X11, 'XGetEventData');
  Pointer(XFreeEventData) := GetProcAddress(X11, 'XFreeEventData');
  Pointer(XIQueryVersion) := GetProcAddress(Xi, 'XIQueryVersion');
  Pointer(XISelectEvents) := GetProcAddress(Xi, 'XISelectEvents');
  Display := XOpenDisplay(nil);
  if Display = nil then Exit;
  Major := 2;
  Minor := 2;
  if (XQueryExtension(Display, 'XInputExtension', Opcode, Event, Error) = 0) or (XIQueryVersion(Display, Major, Minor) <> 0) then
  begin
    XCloseDisplay(Display);
    Display := nil;
    Exit;
  end;
  FillChar(Bits, SizeOf(Bits), 0);
  Bits[RAW_PRESS shr 3] := 1 shl (RAW_PRESS and 7);
  Mask.Device := 1; // all mice, once
  Mask.Len := SizeOf(Bits);
  Mask.Mask := @Bits;
  XISelectEvents(Display, XDefaultRootWindow(Display), @Mask, 1);
  XFlush(Display);
end;

function Turned(Wait: Int32): Int32;
const GENERIC = 35;
var E: TCookie;
begin
  Result := 0;
  Sleep(Wait);
  if Display = nil then Exit;
  while XPending(Display) > 0 do
  begin
    XNextEvent(Display, E);
    if (E.Kind <> GENERIC) or (E.Extension <> Opcode) or (XGetEventData(Display, E) = 0) then Continue;
    case PRawEvent(E.Data)^.Detail of
      4: Dec(Result);
      5: Inc(Result);
    end;
    XFreeEventData(Display, E);
  end;
end;

procedure StopWheel;
begin
  if Display <> nil then XCloseDisplay(Display);
  Display := nil;
end;
{$ENDIF}

end.
