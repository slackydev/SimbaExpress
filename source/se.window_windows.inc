{ SimbaExpress, Windows. Included by se.window.pas. }

const
  DWMWA_EXTENDED_FRAME_BOUNDS = 9;
  DWMWA_CLOAKED = 14;

function DwmGetWindowAttribute(W: HWND; Attribute: DWORD; Data: Pointer; Size: DWORD): HRESULT; stdcall; external 'dwmapi.dll';

function DesktopWindow: TWindowId;
begin
  Result := GetDesktopWindow;
end;

function ActiveWindow: TWindowId;
begin
  Result := GetForegroundWindow;
end;

procedure Reverse(var A: TWindowArray);
var
  i: Int32;
  T: TWindowId;
begin
  for i := 0 to Length(A) div 2 - 1 do
  begin
    T := A[i]; A[i] := A[High(A) - i]; A[High(A) - i] := T;
  end;
end;

// the children of W by z-order; those of the desktop are the top windows
function ChildWindows(W: TWindowId): TWindowArray;
var Kid: HWND;
begin
  Result := nil;
  Kid := GetWindow(W, GW_CHILD);
  while (Kid <> 0) and (Length(Result) < 100000) do
  begin
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := Kid;
    Kid := GetWindow(Kid, GW_HWNDNEXT);
  end;
  Reverse(Result);
end;

function TopWindows: TWindowArray;
begin
  Result := ChildWindows(DesktopWindow);
end;

function RootWindow(W: TWindowId): TWindowId;
begin
  Result := GetAncestor(W, GA_ROOT);
end;

function WindowIs(W: TWindowId; What: EWindowInfo): Boolean;
var Cloaked: DWORD;
begin
  Result := (W <> 0) and IsWindow(W);
  if Result then
    case What of
      EWindowInfo.VISIBLE:
        begin
          Cloaked := 0; // there, but not on this desktop, or of an app that sleeps
          DwmGetWindowAttribute(W, DWMWA_CLOAKED, @Cloaked, SizeOf(Cloaked));
          Result := IsWindowVisible(W) and not IsIconic(W) and (Cloaked = 0);
        end;
      EWindowInfo.ACTIVE: Result := (W = DesktopWindow) or (RootWindow(W) = ActiveWindow);
    end;
end;

function ClicksPass(W: TWindowId): Boolean;
const BOTH = WS_EX_TRANSPARENT or WS_EX_LAYERED;
begin
  Result := GetWindowLong(W, GWL_EXSTYLE) and BOTH = BOTH;
end;

// the top window that gets a click there, or 0 if that is not known
function HitWindow(P: se.types.TPoint): TWindowId;
var At: Windows.TPoint;
begin
  At.X := P.X;
  At.Y := P.Y;
  Result := WindowFromPoint(At);
  if Result <> 0 then Result := RootWindow(Result);
end;

function WindowTitle(W: TWindowId): string;
var Buf: array[0..1023] of WideChar;
begin
  Buf[0] := #0;
  GetWindowTextW(W, @Buf[0], Length(Buf));
  Result := UTF8Encode(UnicodeString(PWideChar(@Buf[0])));
end;

function WindowClass(W: TWindowId): string;
var Buf: array[0..255] of WideChar;
begin
  Buf[0] := #0;
  GetClassNameW(W, @Buf[0], Length(Buf));
  Result := UTF8Encode(UnicodeString(PWideChar(@Buf[0])));
end;

function WindowPID(W: TWindowId): Int32;
var PID: DWORD;
begin
  PID := 0;
  GetWindowThreadProcessId(W, @PID);
  Result := PID;
end;

function DesktopBox: TBox;
begin
  Result.X1 := GetSystemMetrics(SM_XVIRTUALSCREEN);
  Result.Y1 := GetSystemMetrics(SM_YVIRTUALSCREEN);
  Result.X2 := Result.X1 + GetSystemMetrics(SM_CXVIRTUALSCREEN) - 1;
  Result.Y2 := Result.Y1 + GetSystemMetrics(SM_CYVIRTUALSCREEN) - 1;
end;

function WindowBounds(W: TWindowId): TBox;
var R: TRect;
begin
  if W = DesktopWindow then Exit(DesktopBox);
  R := Default(TRect);
  // what is seen of a top window: around that there is a border to grab it by
  if (W <> RootWindow(W)) or (DwmGetWindowAttribute(W, DWMWA_EXTENDED_FRAME_BOUNDS, @R, SizeOf(R)) <> S_OK) then
    if not GetWindowRect(W, R) then Exit(Bx(0, 0, -1, -1));
  Result := Bx(R.Left, R.Top, R.Right - 1, R.Bottom - 1);
end;

function WindowInner(W: TWindowId): TBox;
var
  R: TRect;
  P: TPoint;
begin
  Result := WindowBounds(W);
  if W = DesktopWindow then Exit;
  R := Default(TRect);
  P := Default(TPoint);
  if not Windows.GetClientRect(W, R) or not Windows.ClientToScreen(W, P) then Exit;
  if (R.Right > 0) and (R.Bottom > 0) then Result := Bx(P.X, P.Y, P.X + R.Right - 1, P.Y + R.Bottom - 1);
end;

procedure MoveWindowTo(W: TWindowId; const B: TBox);
var
  R: TRect;
  Seen: TBox;
begin
  Seen := WindowBounds(W);
  R := Default(TRect);
  GetWindowRect(W, R);
  SetWindowPos(W, 0, B.X1 + R.Left - Seen.X1, B.Y1 + R.Top - Seen.Y1,
    B.Width + (R.Right - R.Left) - Seen.Width, B.Height + (R.Bottom - R.Top) - Seen.Height,
    SWP_NOACTIVATE or SWP_NOZORDER);
end;

function ActivateWindow(W: TWindowId): Boolean;
var
  Top: TWindowId;
  Mine, Other: DWORD;
  i: Int32;
begin
  if WindowIs(W, EWindowInfo.ACTIVE) then Exit(True);
  Top := RootWindow(W);
  if IsIconic(Top) then ShowWindow(Top, SW_RESTORE);
  // only the program that has the focus may give it away
  Mine := GetCurrentThreadId;
  Other := GetWindowThreadProcessId(GetForegroundWindow, nil);
  if Other <> 0 then AttachThreadInput(Mine, Other, True);
  BringWindowToTop(Top);
  SetForegroundWindow(Top);
  if Other <> 0 then AttachThreadInput(Mine, Other, False);
  for i := 1 to 50 do
  begin
    if WindowIs(W, EWindowInfo.ACTIVE) then Exit(True);
    Sleep(10);
  end;
  Result := False;
end;

function CaptureWindow(W: TWindowId; const B: TBox; Dest: PPixel): Boolean;
var
  Src, Mem: HDC;
  Bmp, Old: HGDIOBJ;
  Info: TBitmapInfo;
  Bits: Pointer;
  Seen: TBox;
  R: TRect;
  i, OX, OY: Int32;
begin
  OX := B.X1; OY := B.Y1;
  if W = DesktopWindow then
  begin
    Src := GetDC(0);
    OX += DesktopBox.X1;
    OY += DesktopBox.Y1;
  end else
  begin
    Src := GetWindowDC(W);
    if GetWindowRect(W, R) then
    begin
      Seen := WindowBounds(W);
      OX += Seen.X1 - R.Left;
      OY += Seen.Y1 - R.Top;
    end;
  end;
  if Src = 0 then Exit(False);
  Info := Default(TBitmapInfo);
  Info.bmiHeader.biSize := SizeOf(Info.bmiHeader);
  Info.bmiHeader.biWidth := B.Width;
  Info.bmiHeader.biHeight := -B.Height; // the top row first
  Info.bmiHeader.biPlanes := 1;
  Info.bmiHeader.biBitCount := 32;
  Mem := CreateCompatibleDC(Src);
  Bits := nil;
  Bmp := CreateDIBSection(Src, Info, DIB_RGB_COLORS, Bits, 0, 0);
  Result := (Bmp <> 0) and (Bits <> nil);
  if Result then
  begin
    Old := SelectObject(Mem, Bmp);
    Result := BitBlt(Mem, 0, 0, B.Width, B.Height, Src, OX, OY, SRCCOPY);
    GdiFlush;
    if Result then
      for i := 0 to B.Width * B.Height - 1 do Dest[i] := PPixel(Bits)[i] or $FF000000;
    SelectObject(Mem, Old);
  end;
  if Bmp <> 0 then DeleteObject(Bmp);
  DeleteDC(Mem);
  if W = DesktopWindow then ReleaseDC(0, Src) else ReleaseDC(W, Src);
end;

function MousePosition: se.types.TPoint;
var P: Windows.TPoint;
begin
  P := Default(Windows.TPoint);
  GetCursorPos(P);
  Result := Pt(P.X, P.Y);
end;

procedure MoveMouse(P: se.types.TPoint);
begin
  SetCursorPos(P.X, P.Y);
end;

procedure MouseButton(Button: EMouseButton; Down: Boolean);
const
  Flags: array[EMouseButton, Boolean] of DWORD = (
    (MOUSEEVENTF_LEFTUP, MOUSEEVENTF_LEFTDOWN), (MOUSEEVENTF_RIGHTUP, MOUSEEVENTF_RIGHTDOWN),
    (MOUSEEVENTF_MIDDLEUP, MOUSEEVENTF_MIDDLEDOWN), (0, MOUSEEVENTF_WHEEL), (0, MOUSEEVENTF_WHEEL));
var E: TInput;
begin
  if Flags[Button, Down] = 0 then Exit;
  E := Default(TInput);
  E._Type := INPUT_MOUSE;
  E.mi.dwFlags := Flags[Button, Down];
  if Button = EMouseButton.SCROLL_UP then E.mi.mouseData := 120;
  if Button = EMouseButton.SCROLL_DOWN then E.mi.mouseData := DWORD(-120);
  SendInput(1, @E, SizeOf(E));
end;

function MouseIsDown(Button: EMouseButton): Boolean;
const Codes: array[EMouseButton] of Int32 = (1, 2, 4, 0, 0);
begin
  Result := (Codes[Button] <> 0) and KeyIsDown(Codes[Button]);
end;

procedure Key(Code: Int32; Down: Boolean);
var E: TInput;
begin
  E := Default(TInput);
  E._Type := INPUT_KEYBOARD;
  E.ki.wVk := Code;
  E.ki.wScan := MapVirtualKey(Code, 0); // games read this one
  if Code in [33..40, 45, 46, 91..93, 163, 165] then E.ki.dwFlags := KEYEVENTF_EXTENDEDKEY;
  if not Down then E.ki.dwFlags := E.ki.dwFlags or KEYEVENTF_KEYUP;
  SendInput(1, @E, SizeOf(E));
end;

function KeyIsDown(Code: Int32): Boolean;
begin
  Result := GetAsyncKeyState(Code) < 0;
end;

procedure DownKeys(out Down: TDownKeys);
var Code: Int32;
begin
  Down := Default(TDownKeys);
  for Code := 8 to 254 do
    if not (Code in [16..18]) then Down[Code] := GetAsyncKeyState(Code) < 0;
end;

function KeyOfChar(C: Char; out Code, Shift: Int32): Boolean;
var V: SHORT;
begin
  if C = #10 then C := #13;
  V := VkKeyScan(C);
  Code := V and $FF;
  Shift := V shr 8 and 7;
  Result := V <> -1;
end;
