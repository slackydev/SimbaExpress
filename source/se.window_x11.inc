{ SimbaExpress, X11. Included by se.window.pas.

  The libraries are opened when a window is asked for: scripts that have no use
  for any also run where there is no X. }

type
  XID = culong;
  PXID = ^XID;
  PPXID = ^PXID;
  PDisplay = Pointer;
  PXImage = ^TXImage;
  TXImage = record
    width, height, xoffset, format: cint;
    data: PByte;
    byte_order, bitmap_unit, bitmap_bit_order, bitmap_pad, depth, bytes_per_line, bits_per_pixel: cint;
    red_mask, green_mask, blue_mask: culong;
    obdata: Pointer;
    create_image: Pointer;
    destroy_image: function(Image: PXImage): cint; cdecl;
    others: array[0..7] of Pointer;
  end;
  TXAttributes = record
    x, y, width, height, border_width, depth: cint;
    visual: Pointer;
    root: XID;
    c_class, bit_gravity, win_gravity, backing_store: cint;
    backing_planes, backing_pixel: culong;
    save_under: cint;
    colormap: XID;
    map_installed, map_state: cint;
    all_event_masks, your_event_mask, do_not_propagate_mask: clong;
    override_redirect: cint;
    screen: Pointer;
  end;
  TXClientMessage = record
    typ: cint;
    serial: culong;
    send_event: cint;
    display: PDisplay;
    window: XID;
    message_type: XID;
    format: cint;
    data: array[0..4] of clong;
    room: array[0..23] of clong; // an XEvent is 24 longs
  end;
  TXClassHint = record
    res_name, res_class: PChar;
  end;
  TKeys = array[0..31] of Byte;

const
  ZPixmap = 2;
  IsViewable = 2;
  AnyPropertyType = 0;
  ClientMessage = 33;

var
  XOpenDisplay: function(Name: PChar): PDisplay; cdecl;
  XDefaultRootWindow: function(D: PDisplay): XID; cdecl;
  XQueryTree: function(D: PDisplay; W: XID; Root, Parent: PXID; Children: PPXID; Count: pcuint): cint; cdecl;
  XFree: function(P: Pointer): cint; cdecl;
  XGetWindowAttributes: function(D: PDisplay; W: XID; out A: TXAttributes): cint; cdecl;
  XTranslateCoordinates: function(D: PDisplay; Src, Dest: XID; x, y: cint; dx, dy: pcint; Child: PXID): cint; cdecl;
  XInternAtom: function(D: PDisplay; Name: PChar; OnlyIfExists: cint): XID; cdecl;
  XGetWindowProperty: function(D: PDisplay; W, Prop: XID; Offset, Length: clong; Delete: cint; Req: XID;
    Typ: PXID; Format: pcint; Items, After: pculong; Data: PPointer): cint; cdecl;
  XFetchName: function(D: PDisplay; W: XID; Name: PPChar): cint; cdecl;
  XGetClassHint: function(D: PDisplay; W: XID; out Hint: TXClassHint): cint; cdecl;
  XGetImage: function(D: PDisplay; W: XID; x, y: cint; Width, Height: cuint; Planes: culong; Format: cint): PXImage; cdecl;
  XQueryPointer: function(D: PDisplay; W: XID; Root, Child: PXID; RootX, RootY, X, Y: pcint; Mask: pcuint): cint; cdecl;
  XWarpPointer: function(D: PDisplay; Src, Dest: XID; sx, sy: cint; sw, sh: cuint; dx, dy: cint): cint; cdecl;
  XQueryKeymap: function(D: PDisplay; out Keys: TKeys): cint; cdecl;
  XKeysymToKeycode: function(D: PDisplay; Sym: XID): Byte; cdecl;
  XkbKeycodeToKeysym: function(D: PDisplay; Code: Byte; Group, Level: cint): XID; cdecl;
  XSendEvent: function(D: PDisplay; W: XID; Propagate: cint; Mask: clong; Event: Pointer): cint; cdecl;
  XMoveResizeWindow: function(D: PDisplay; W: XID; x, y: cint; Width, Height: cuint): cint; cdecl;
  XRaiseWindow: function(D: PDisplay; W: XID): cint; cdecl;
  XSetInputFocus: function(D: PDisplay; W: XID; RevertTo: cint; Time: culong): cint; cdecl;
  XGetInputFocus: function(D: PDisplay; W: PXID; RevertTo: pcint): cint; cdecl;
  XFlush: function(D: PDisplay): cint; cdecl;
  XSync: function(D: PDisplay; Discard: cint): cint; cdecl;
  XSetErrorHandler: function(Handler: Pointer): Pointer; cdecl;
  XInitThreads: function(): cint; cdecl;
  XTestFakeKeyEvent: function(D: PDisplay; Code: cuint; Down: cint; Delay: culong): cint; cdecl;
  XTestFakeButtonEvent: function(D: PDisplay; Button: cuint; Down: cint; Delay: culong): cint; cdecl;
  // nil if it is not installed
  XShapeGetRectangles: function(D: PDisplay; W: XID; Kind: cint; out Count, Ordering: cint): Pointer; cdecl;

  Disp: PDisplay;
  Root: XID;
  Tried: Boolean;

// a window can go away at any time: that is an answer, not the end of the script
function NoError(D: PDisplay; Event: Pointer): cint; cdecl;
begin
  Result := 0;
end;

function X: PDisplay;
var
  Lib, Tst: TLibHandle;

  function Load(L: TLibHandle; Name: PChar): Pointer;
  begin
    Result := GetProcAddress(L, Name);
    if Result = nil then Fail('This X has no %s', [Name]);
  end;

begin
  if Disp <> nil then Exit(Disp);
  if Tried then Fail('There is no display to find windows on', []);
  Tried := True;
  Lib := LoadLibrary('libX11.so.6');
  Tst := LoadLibrary('libXtst.so.6');
  if Lib = 0 then Fail('Windows are found with libX11, and it is not installed', []);
  if Tst = 0 then Fail('The mouse and the keyboard are used with libXtst, and it is not installed', []);
  Pointer(XOpenDisplay) := Load(Lib, 'XOpenDisplay');
  Pointer(XDefaultRootWindow) := Load(Lib, 'XDefaultRootWindow');
  Pointer(XQueryTree) := Load(Lib, 'XQueryTree');
  Pointer(XFree) := Load(Lib, 'XFree');
  Pointer(XGetWindowAttributes) := Load(Lib, 'XGetWindowAttributes');
  Pointer(XTranslateCoordinates) := Load(Lib, 'XTranslateCoordinates');
  Pointer(XInternAtom) := Load(Lib, 'XInternAtom');
  Pointer(XGetWindowProperty) := Load(Lib, 'XGetWindowProperty');
  Pointer(XFetchName) := Load(Lib, 'XFetchName');
  Pointer(XGetClassHint) := Load(Lib, 'XGetClassHint');
  Pointer(XGetImage) := Load(Lib, 'XGetImage');
  Pointer(XQueryPointer) := Load(Lib, 'XQueryPointer');
  Pointer(XWarpPointer) := Load(Lib, 'XWarpPointer');
  Pointer(XQueryKeymap) := Load(Lib, 'XQueryKeymap');
  Pointer(XKeysymToKeycode) := Load(Lib, 'XKeysymToKeycode');
  Pointer(XkbKeycodeToKeysym) := Load(Lib, 'XkbKeycodeToKeysym');
  Pointer(XSendEvent) := Load(Lib, 'XSendEvent');
  Pointer(XMoveResizeWindow) := Load(Lib, 'XMoveResizeWindow');
  Pointer(XRaiseWindow) := Load(Lib, 'XRaiseWindow');
  Pointer(XSetInputFocus) := Load(Lib, 'XSetInputFocus');
  Pointer(XGetInputFocus) := Load(Lib, 'XGetInputFocus');
  Pointer(XFlush) := Load(Lib, 'XFlush');
  Pointer(XSync) := Load(Lib, 'XSync');
  Pointer(XSetErrorHandler) := Load(Lib, 'XSetErrorHandler');
  Pointer(XInitThreads) := Load(Lib, 'XInitThreads');
  Pointer(XShapeGetRectangles) := nil;
  if LoadLibrary('libXext.so.6') <> 0 then
    Pointer(XShapeGetRectangles) := GetProcAddress(LoadLibrary('libXext.so.6'), 'XShapeGetRectangles');
  Pointer(XTestFakeKeyEvent) := Load(Tst, 'XTestFakeKeyEvent');
  Pointer(XTestFakeButtonEvent) := Load(Tst, 'XTestFakeButtonEvent');
  XInitThreads();
  Disp := XOpenDisplay(nil);
  if Disp = nil then Fail('There is no display to find windows on', []);
  Root := XDefaultRootWindow(Disp);
  XSetErrorHandler(@NoError);
  Result := Disp;
end;

function Atom(const Name: string): XID;
begin
  Result := XInternAtom(X, PChar(Name), 0);
end;

type
  TLongs = array of culong;

function LongsOf(W: XID; const Prop: string): TLongs;
var
  Typ: XID;
  Format: cint;
  Items, After: culong;
  Data: Pointer;
begin
  Result := nil;
  Data := nil;
  Items := 0;
  if (XGetWindowProperty(X, W, Atom(Prop), 0, 4096, 0, AnyPropertyType, @Typ, @Format, @Items, @After, @Data) = 0) and
     (Data <> nil) and (Format = 32) and (Items > 0) then
  begin
    SetLength(Result, Items);
    Move(Data^, Result[0], Items * SizeOf(culong));
  end;
  if Data <> nil then XFree(Data);
end;

function DesktopWindow: TWindowId;
begin
  X;
  Result := Root;
end;

function ActiveWindow: TWindowId;
var
  L: TLongs;
  W: XID;
  Revert: cint;
begin
  X;
  L := LongsOf(Root, '_NET_ACTIVE_WINDOW');
  if (L <> nil) and (L[0] <> 0) then Exit(L[0]);
  W := 0;
  XGetInputFocus(X, @W, @Revert);
  if W <= 1 then Result := 0 else Result := RootWindow(W); // None and PointerRoot
end;

function ChildWindows(W: TWindowId): TWindowArray;
var
  R, Parent: XID;
  Kids: PXID;
  Count: cuint;
  i: Int32;
begin
  Result := nil;
  Kids := nil;
  Count := 0;
  if (XQueryTree(X, W, @R, @Parent, @Kids, @Count) = 0) or (Kids = nil) then Exit;
  SetLength(Result, Count);
  for i := 0 to Int32(Count) - 1 do Result[i] := Kids[i];
  XFree(Kids);
end;

// A window manager puts a frame around a top window: it says which are inside.
// What it does not manage (menus, or all where there is no manager) is not in there
function TopWindows: TWindowArray;
var
  L: TLongs;
  i: Int32;
begin
  X;
  L := LongsOf(Root, '_NET_CLIENT_LIST_STACKING');
  if L = nil then L := LongsOf(Root, '_NET_CLIENT_LIST');
  if L = nil then Exit(ChildWindows(Root));
  SetLength(Result, Length(L));
  for i := 0 to High(L) do Result[i] := L[i];
end;

function RootWindow(W: TWindowId): TWindowId;
var
  R, Parent: XID;
  Kids: PXID;
  Count: cuint;
  Top: TWindowArray;
  i: Int32;
begin
  Result := W;
  Top := TopWindows;
  repeat
    for i := 0 to High(Top) do
      if Top[i] = Result then Exit;
    Kids := nil;
    if XQueryTree(X, Result, @R, @Parent, @Kids, @Count) = 0 then Exit;
    if Kids <> nil then XFree(Kids);
    if (Parent = 0) or (Parent = Root) then Exit;
    Result := Parent;
  until False;
end;

function WindowIs(W: TWindowId; What: EWindowInfo): Boolean;
var A: TXAttributes;
begin
  Result := (W <> 0) and (XGetWindowAttributes(X, W, A) <> 0);
  if Result then
    case What of
      EWindowInfo.VISIBLE: Result := A.map_state = IsViewable;
      EWindowInfo.ACTIVE:  Result := (W = Root) or (RootWindow(W) = ActiveWindow);
    end;
end;

function TextOf(W: XID; const Prop: string): string;
var
  Typ: XID;
  Format: cint;
  Items, After: culong;
  Data: Pointer;
begin
  Result := '';
  Data := nil;
  if (XGetWindowProperty(X, W, Atom(Prop), 0, 1024, 0, AnyPropertyType, @Typ, @Format, @Items, @After, @Data) = 0) and
     (Data <> nil) and (Format = 8) then
    SetString(Result, PChar(Data), Items);
  if Data <> nil then XFree(Data);
end;

function ClicksPass(W: TWindowId): Boolean;
const SHAPE_INPUT = 2;
var
  Parts: Pointer;
  Count, Ordering: cint;
begin
  if X = nil then Exit(False);
  if not Assigned(XShapeGetRectangles) then Exit(False);
  Count := -1;
  Parts := XShapeGetRectangles(X, W, SHAPE_INPUT, Count, Ordering);
  if Parts <> nil then XFree(Parts);
  Result := Count = 0;
end;

function HitWindow(P: se.types.TPoint): TWindowId;
begin
  Result := 0;
end;

function WindowTitle(W: TWindowId): string;
var Name: PChar;
begin
  Result := TextOf(W, '_NET_WM_NAME');
  if Result <> '' then Exit;
  Name := nil;
  if (XFetchName(X, W, @Name) <> 0) and (Name <> nil) then
  begin
    Result := Name;
    XFree(Name);
  end;
end;

function WindowClass(W: TWindowId): string;
var H: TXClassHint;
begin
  Result := '';
  H := Default(TXClassHint);
  if XGetClassHint(X, W, H) = 0 then Exit;
  Result := H.res_class;
  if H.res_name <> nil then XFree(H.res_name);
  if H.res_class <> nil then XFree(H.res_class);
end;

function WindowPID(W: TWindowId): Int32;
var
  L: TLongs;
  Kid: TWindowId;
begin
  Result := 0;
  L := LongsOf(RootWindow(W), '_NET_WM_PID');
  if L <> nil then Exit(L[0]);
  // the frame of a window manager: it is the program's window that says it
  for Kid in ChildWindows(W) do
  begin
    L := LongsOf(Kid, '_NET_WM_PID');
    if L <> nil then Exit(L[0]);
  end;
end;

function WindowBounds(W: TWindowId): TBox;
var
  A: TXAttributes;
  px, py: cint;
  Child: XID;
begin
  if (W = 0) or (XGetWindowAttributes(X, W, A) = 0) then Exit(Bx(0, 0, -1, -1));
  px := A.x; py := A.y;
  if W <> Root then XTranslateCoordinates(X, W, Root, 0, 0, @px, @py, @Child);
  Result := Bx(px, py, px + A.width - 1, py + A.height - 1);
end;

// the frame is a window of its own here
function WindowInner(W: TWindowId): TBox;
begin
  Result := WindowBounds(W);
end;

procedure MoveWindowTo(W: TWindowId; const B: TBox);
begin
  XMoveResizeWindow(X, W, B.X1, B.Y1, B.Width, B.Height);
  XSync(X, 0);
end;

function ActivateWindow(W: TWindowId): Boolean;
var
  E: TXClientMessage;
  Top: TWindowId;
  i: Int32;
begin
  if WindowIs(W, EWindowInfo.ACTIVE) then Exit(True);
  Top := RootWindow(W);
  if LongsOf(Root, '_NET_SUPPORTED') <> nil then
  begin
    E := Default(TXClientMessage);
    E.typ := ClientMessage;
    E.window := Top;
    E.message_type := Atom('_NET_ACTIVE_WINDOW');
    E.format := 32;
    E.data[0] := 2; // as a pager: at once
    XSendEvent(X, Root, 0, 1 shl 19 or 1 shl 20, @E); // SubstructureNotify, SubstructureRedirect
  end else
  begin
    XRaiseWindow(X, Top);
    XSetInputFocus(X, Top, 1, 0);
  end;
  XSync(X, 0);
  for i := 1 to 50 do
  begin
    if WindowIs(W, EWindowInfo.ACTIVE) then Exit(True);
    Sleep(10);
  end;
  Result := False;
end;

function CaptureWindow(W: TWindowId; const B: TBox; Dest: PPixel): Boolean;
var
  Img: PXImage;
  y, i: Int32;
  Src: PPixel;
begin
  Img := XGetImage(X, W, B.X1, B.Y1, B.Width, B.Height, culong(-1), ZPixmap);
  if Img = nil then Exit(False);
  Result := Img^.bits_per_pixel = 32;
  if Result then
    for y := 0 to B.Height - 1 do
    begin
      Src := PPixel(Img^.data + y * Img^.bytes_per_line);
      for i := 0 to B.Width - 1 do Dest[i] := Src[i] or $FF000000;
      Dest += B.Width;
    end;
  Img^.destroy_image(Img);
end;

function Pointer_(out Mask: cuint): TPoint;
var
  R, C: XID;
  wx, wy: cint;
begin
  Result := Pt(0, 0);
  Mask := 0;
  X;
  XQueryPointer(X, Root, @R, @C, @Result.X, @Result.Y, @wx, @wy, @Mask);
end;

function MousePosition: TPoint;
var Mask: cuint;
begin
  Result := Pointer_(Mask);
end;

procedure MoveMouse(P: TPoint);
begin
  X;
  XWarpPointer(X, 0, Root, 0, 0, 0, 0, P.X, P.Y);
  XFlush(X);
end;

const
  ButtonNumber: array[EMouseButton] of cuint = (1, 3, 2, 4, 5);

procedure MouseButton(Button: EMouseButton; Down: Boolean);
begin
  XTestFakeButtonEvent(X, ButtonNumber[Button], Ord(Down), 0);
  XFlush(X);
end;

function MouseIsDown(Button: EMouseButton): Boolean;
var Mask: cuint;
begin
  Pointer_(Mask);
  Result := Mask and (128 shl ButtonNumber[Button]) <> 0;
end;

function SymOfKey(Code: Int32): XID;
begin
  case Code of
    8: Result := $FF08;  9: Result := $FF09;  12: Result := $FF0B; 13: Result := $FF0D;
    16, 160: Result := $FFE1; 161: Result := $FFE2;
    17, 162: Result := $FFE3; 163: Result := $FFE4;
    18, 164: Result := $FFE9; 165: Result := $FFEA;
    19: Result := $FF13; 20: Result := $FFE5; 27: Result := $FF1B; 32: Result := $20;
    33: Result := $FF55; 34: Result := $FF56; 35: Result := $FF57; 36: Result := $FF50;
    37..40: Result := $FF51 + Code - 37;       // left up right down
    41: Result := $FF60; 42, 44: Result := $FF61; 43: Result := $FF62; 45: Result := $FF63;
    46: Result := $FFFF; 47: Result := $FF6A;
    48..57: Result := Code;
    65..90: Result := Code + 32;
    91: Result := $FFEB; 92: Result := $FFEC; 93: Result := $FF67;
    96..105: Result := $FFB0 + Code - 96;
    106: Result := $FFAA; 107: Result := $FFAB; 108: Result := $FFAC; 109: Result := $FFAD;
    110: Result := $FFAE; 111: Result := $FFAF;
    112..135: Result := $FFBE + Code - 112;
    144: Result := $FF7F; 145: Result := $FF14;
    173: Result := $1008FF12; 174: Result := $1008FF11; 175: Result := $1008FF13;
    176: Result := $1008FF17; 177: Result := $1008FF16; 178: Result := $1008FF15; 179: Result := $1008FF14;
    186: Result := Ord(';'); 187: Result := Ord('='); 188: Result := Ord(','); 189: Result := Ord('-');
    190: Result := Ord('.'); 191: Result := Ord('/'); 192: Result := Ord('`');
    219: Result := Ord('['); 220: Result := Ord('\'); 221: Result := Ord(']'); 222: Result := Ord('''');
    226: Result := Ord('<');
    else Result := 0;
  end;
end;

function CodeOfKey(Code: Int32): Byte;
var Sym: XID;
begin
  if Code >= $100 then Exit(Code - $100); // of KeyOfChar, for a key without a name
  Sym := SymOfKey(Code);
  Result := 0;
  if Sym <> 0 then Result := XKeysymToKeycode(X, Sym);
end;

procedure Key(Code: Int32; Down: Boolean);
var K: Byte;
begin
  K := CodeOfKey(Code);
  if K = 0 then Fail('The keyboard has no key %d', [Code]);
  XTestFakeKeyEvent(X, K, Ord(Down), 0);
  XFlush(X);
end;

function KeyIsDown(Code: Int32): Boolean;
var
  Keys: TKeys;
  K: Byte;
begin
  case Code of
    1: Exit(MouseIsDown(EMouseButton.LEFT));
    2: Exit(MouseIsDown(EMouseButton.RIGHT));
    4: Exit(MouseIsDown(EMouseButton.MIDDLE));
    16..18: // either of the two that there are
      if KeyIsDown(161 + (Code - 16) * 2) then Exit(True);
  end;
  K := CodeOfKey(Code);
  if K = 0 then Exit(False);
  XQueryKeymap(X, Keys);
  Result := Keys[K shr 3] shr (K and 7) and 1 <> 0;
end;

var
  KeyCodes: array[Byte] of Int32; // of what the server calls a key

procedure DownKeys(out Down: TDownKeys);
var
  Keys: TKeys;
  Code, K: Int32;
begin
  Down := Default(TDownKeys);
  if KeyCodes[8] = 0 then
  begin
    for K := 8 to 255 do KeyCodes[K] := $100 + K;
    for Code := 254 downto 8 do
      if (not (Code in [16..18])) and (CodeOfKey(Code) >= 8) then KeyCodes[CodeOfKey(Code)] := Code;
  end;
  XQueryKeymap(X, Keys);
  for K := 8 to 255 do
    if Keys[K shr 3] shr (K and 7) and 1 <> 0 then Down[KeyCodes[K]] := True;
end;

function KeyOfChar(C: Char; out Code, Shift: Int32): Boolean;
var
  Sym: XID;
  K: Byte;
  i: Int32;
begin
  Shift := 0;
  case C of
    #10, #13: begin Code := 13; Exit(True); end;
    #9:       begin Code := 9; Exit(True); end;
  end;
  Sym := Ord(C); // those of Latin 1 are the characters
  K := XKeysymToKeycode(X, Sym);
  Code := 0;
  if K = 0 then Exit(False);
  if XkbKeycodeToKeysym(X, K, 0, 0) <> Sym then
    if XkbKeycodeToKeysym(X, K, 0, 1) = Sym then Shift := 1 else Exit(False);
  for i := 32 to 226 do
    if CodeOfKey(i) = K then
    begin
      Code := i;
      Exit(True);
    end;
  Code := $100 + K;
  Result := True;
end;
