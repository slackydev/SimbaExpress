{
  SimbaExpress - Copyright (c) 2026, Jarl K. Holta
  Licensed under the Apache License, Version 2.0, see LICENSE.

  The part of the engine that scripts reach: what library/simba declares with
  @native('!host::Name') is here by that name. Each gets pointers to its
  arguments and to where its result goes.
}
unit se.api;
{$I se.inc}

interface

uses
  xpr.Express;

procedure AddNatives(Express: TExpress);
{ An answer of the editor, for the script that asked }
procedure AddEditorWord(const S: string);

implementation

uses
  SysUtils, Classes, Process, xpr.Types,
  se.types, se.color, se.finder, se.template, se.image, se.window, se.mouse, se.process, se.recording;

type
  PStr = ^string;
  PF32 = ^Single;
  PSpace = ^EColorSpace;
  PChannels = ^TChannels;
  PPoints = ^TPointArray;
  PColors = ^TColorArray;
  PMatrix = ^TSingleMatrix;
  PIntMatrix = ^TInt32Matrix;
  PDoubles = ^TDoubleArray;
  PSingles = ^TSingleArray;
  PInts = ^TInt32Array;
  PPicture = ^TPicture;
  PWindowId = ^TWindowId;
  PWindows = ^TWindowArray;
  PI32 = ^Int32;
  PI64 = ^Int64;
  PBool = ^Boolean;
  PF64 = ^Double;

{$define NATIVE := (const Params: PParamArray; const Result: Pointer); cdecl}

// -- colours ---------------------------------------------------------------------

procedure ColorToSpace_ NATIVE;
begin
  PChannels(Result)^ := ColorToSpace(PI32(Params^[0])^, PSpace(Params^[1])^);
end;

procedure SpaceToColor_ NATIVE;
begin
  PI32(Result)^ := SpaceToColor(PChannels(Params^[0])^, PSpace(Params^[1])^);
end;

procedure ColorDistance_ NATIVE;
begin
  PF32(Result)^ := ColorDistance(PI32(Params^[0])^, PI32(Params^[1])^, PSpace(Params^[2])^, PChannels(Params^[3])^);
end;

procedure BestColor_ NATIVE;
begin
  PColorTolerance(Result)^ := BestColor(PSpace(Params^[0])^, PColors(Params^[1])^);
end;

// -- finders ---------------------------------------------------------------------

procedure FindColor_ NATIVE;
begin
  PPoints(Result)^ := FindColor(PView(Params^[0])^, PColorTolerance(Params^[1])^);
end;

procedure CountColor_ NATIVE;
begin
  PI32(Result)^ := CountColor(PView(Params^[0])^, PColorTolerance(Params^[1])^, PI32(Params^[2])^);
end;

procedure MatchColor_ NATIVE;
begin
  PMatrix(Result)^ := MatchColor(PView(Params^[0])^, PI32(Params^[1])^, PSpace(Params^[2])^, PChannels(Params^[3])^);
end;

procedure FindImage_ NATIVE;
begin
  PPoints(Result)^ := FindImage(PView(Params^[0])^, PPicture(Params^[1])^.View, PF32(Params^[2])^,
    PSpace(Params^[3])^, PChannels(Params^[4])^, PI32(Params^[5])^);
end;

procedure FindEdges_ NATIVE;
begin
  PPoints(Result)^ := FindEdges(PView(Params^[0])^, PF32(Params^[1])^, PSpace(Params^[2])^, PChannels(Params^[3])^);
end;

procedure FindDifference_ NATIVE;
begin
  PPoints(Result)^ := FindDifference(PView(Params^[0])^, PView(Params^[1])^, PF32(Params^[2])^);
end;

procedure Brightness_ NATIVE;
begin
  PI32(Result)^ := Brightness(PView(Params^[0])^, EBrightnessAlgo(PI32(Params^[1])^));
end;

procedure MatchTemplate_ NATIVE;
var
  Img: TBitmapView;
  B: TBox;
begin
  if PView(Params^[0])^.Open(Img, B) then
    PMatrix(Result)^ := MatchTemplate(Img, PPicture(Params^[1])^.View, B, ETMFormula(PI32(Params^[2])^), PBool(Params^[3])^)
  else
    PMatrix(Result)^ := nil;
end;

// -- images ----------------------------------------------------------------------

procedure LoadPicture_ NATIVE;
begin
  PPicture(Result)^ := LoadPicture(PStr(Params^[0])^);
end;

procedure PictureFromData_ NATIVE; begin PPicture(Result)^ := PictureFromData(PStr(Params^[0])^); end;
procedure ReadZip_ NATIVE;         begin PStr(Result)^ := ReadZip(PStr(Params^[0])^, PStr(Params^[1])^); end;

procedure SavePicture_ NATIVE;
begin
  SavePicture(PPicture(Params^[0])^.View, PStr(Params^[1])^);
end;

procedure PictureFromString_ NATIVE;
begin
  PPicture(Result)^ := PictureFromString(PStr(Params^[0])^);
end;

procedure PictureToString_ NATIVE;
begin
  PStr(Result)^ := PictureToString(PPicture(Params^[0])^.View);
end;

procedure Resize_ NATIVE;
begin
  PPicture(Result)^ := Resize(PPicture(Params^[0])^.View, PI32(Params^[1])^, PI32(Params^[2])^, EResizeAlgo(PI32(Params^[3])^));
end;

procedure Rotate_ NATIVE;
begin
  PPicture(Result)^ := Rotate(PPicture(Params^[0])^.View, PF64(Params^[1])^, PBool(Params^[2])^, PBool(Params^[3])^);
end;

procedure Convolute_ NATIVE;
begin
  PPicture(Result)^ := Convolute(PPicture(Params^[0])^.View, PSingles(Params^[1])^, PI32(Params^[2])^, PI32(Params^[3])^);
end;

procedure Blur_ NATIVE;
begin
  PPicture(Result)^ := Blur(PPicture(Params^[0])^.View, PF32(Params^[1])^, PBool(Params^[2])^);
end;

procedure Threshold_ NATIVE;
begin
  PPicture(Result)^ := Threshold(PPicture(Params^[0])^.View, EThresholdAlgo(PI32(Params^[1])^), PBool(Params^[2])^, PI32(Params^[3])^, PF32(Params^[4])^);
end;

procedure EncodeBase64_ NATIVE; begin PStr(Result)^ := EncodeBase64(PStr(Params^[0])^); end;
procedure DecodeBase64_ NATIVE; begin PStr(Result)^ := DecodeBase64(PStr(Params^[0])^); end;
procedure Deflate_ NATIVE;      begin PStr(Result)^ := Deflate(PStr(Params^[0])^); end;
procedure Inflate_ NATIVE;      begin PStr(Result)^ := Inflate(PStr(Params^[0])^); end;

// -- windows, mouse and keyboard -------------------------------------------------

procedure DesktopWindow_ NATIVE; begin PWindowId(Result)^ := DesktopWindow; end;
procedure ActiveWindow_ NATIVE;  begin PWindowId(Result)^ := ActiveWindow; end;
procedure TopWindows_ NATIVE;    begin PWindows(Result)^ := TopWindows; end;
procedure ChildWindows_ NATIVE;  begin PWindows(Result)^ := ChildWindows(PWindowId(Params^[0])^); end;
procedure RootWindow_ NATIVE;    begin PWindowId(Result)^ := RootWindow(PWindowId(Params^[0])^); end;
procedure WindowTitle_ NATIVE;   begin PStr(Result)^ := WindowTitle(PWindowId(Params^[0])^); end;
procedure WindowClass_ NATIVE;   begin PStr(Result)^ := WindowClass(PWindowId(Params^[0])^); end;
procedure WindowPID_ NATIVE;     begin PI32(Result)^ := WindowPID(PWindowId(Params^[0])^); end;
procedure WindowInner_ NATIVE;  begin PBox(Result)^ := WindowInner(PWindowId(Params^[0])^); end;
procedure WindowBounds_ NATIVE;  begin PBox(Result)^ := WindowBounds(PWindowId(Params^[0])^); end;
procedure MoveWindow_ NATIVE;    begin MoveWindowTo(PWindowId(Params^[0])^, PBox(Params^[1])^); end;
procedure ActivateWindow_ NATIVE; begin PBool(Result)^ := ActivateWindow(PWindowId(Params^[0])^); end;
procedure WindowAt_ NATIVE;      begin PWindowId(Result)^ := WindowAt(PPoint(Params^[0])^, PI32(Params^[1])^); end;

procedure WindowIs_ NATIVE;
begin
  PBool(Result)^ := WindowIs(PWindowId(Params^[0])^, EWindowInfo(PI32(Params^[1])^));
end;

procedure CaptureWindow_ NATIVE;
var
  Pic: TPicture;
  B: TBox;
begin
  B := PBox(Params^[1])^;
  Pic.SetSize(B.Width, B.Height);
  if (Length(Pic.Pixels) > 0) and not CaptureWindow(PWindowId(Params^[0])^, B, @Pic.Pixels[0]) then
    Pic := Default(TPicture);
  PPicture(Result)^ := Pic;
end;

procedure MousePosition_ NATIVE; begin PPoint(Result)^ := MousePosition; end;
procedure MoveMouse_ NATIVE;     begin MoveMouse(PPoint(Params^[0])^); end;
procedure StartMove_ NATIVE;     begin StartMove(PMouseMove(Params^[0])^); end;
procedure RedirectMove_ NATIVE;  begin RedirectMove(PPoint(Params^[0])^); end;
procedure StopMove_ NATIVE;      begin StopMove; end;
procedure MoveState_ NATIVE;     begin PI32(Result)^ := Ord(MoveState); end;
procedure MouseButton_ NATIVE;   begin MouseButton(EMouseButton(PI32(Params^[0])^), PBool(Params^[1])^); end;
procedure MouseIsDown_ NATIVE;   begin PBool(Result)^ := MouseIsDown(EMouseButton(PI32(Params^[0])^)); end;
procedure Key_ NATIVE;           begin Key(PI32(Params^[0])^, PBool(Params^[1])^); end;
procedure KeyIsDown_ NATIVE;     begin PBool(Result)^ := KeyIsDown(PI32(Params^[0])^); end;

// the code, and what is held for it in the next byte but one. -1 for no key
procedure KeyOfChar_ NATIVE;
var Code, Shift: Int32;
begin
  if KeyOfChar(PAnsiChar(Params^[0])^, Code, Shift) then PI32(Result)^ := Code or Shift shl 16
  else PI32(Result)^ := -1;
end;

procedure ProcessId_ NATIVE;
begin
  PI32(Result)^ := GetProcessID;
end;

// -- other programs --------------------------------------------------------------

type
  PProcess = ^TProcess;
  PStrings = ^TStringList_;

procedure StartProcess_ NATIVE;   begin PProcess(Result)^ := StartProcess(PStr(Params^[0])^, PStrings(Params^[1])^, PStr(Params^[2])^); end;
procedure ReadProcess_ NATIVE;    begin PStr(Result)^ := ReadProcess(PProcess(Params^[0])^); end;
procedure WriteProcess_ NATIVE;   begin WriteProcess(PProcess(Params^[0])^, PStr(Params^[1])^); end;
procedure ProcessResult_ NATIVE;  begin PI32(Result)^ := ProcessResult(PProcess(Params^[0])^); end;
procedure StopProcess_ NATIVE;    begin PProcess(Params^[0])^.Terminate(1); end;
procedure FreeProcess_ NATIVE;    begin PProcess(Params^[0])^.Free; end;

var
  Words: TStringList;
  WordsLock: TRTLCriticalSection;

procedure AddEditorWord(const S: string);
begin
  EnterCriticalSection(WordsLock);
  Words.Add(S);
  LeaveCriticalSection(WordsLock);
end;

// the first that was not read yet, or ''
procedure EditorWord_ NATIVE;
begin
  EnterCriticalSection(WordsLock);
  if Words.Count > 0 then
  begin
    PStr(Result)^ := Words[0];
    Words.Delete(0);
  end else
    PStr(Result)^ := '';
  LeaveCriticalSection(WordsLock);
end;

procedure WatchInput_ NATIVE;     begin WatchInput(PBool(Params^[0])^); end;
procedure WatchStopKey_ NATIVE;   begin WatchStopKey(PBool(Params^[0])^); end;
procedure StopKeyPressed_ NATIVE; begin PBool(Result)^ := StopKeyPressed; end;
procedure NextInput_ NATIVE;      begin PInts(Result)^ := NextInput; end;

procedure AddNatives(Express: TExpress);
  procedure Add(const Name: string; P: Pointer);
  begin
    Express.AddNative(Name, P);
  end;
begin
  Add('ColorToSpace', @ColorToSpace_);
  Add('SpaceToColor', @SpaceToColor_);
  Add('ColorDistance', @ColorDistance_);
  Add('BestColor', @BestColor_);
  Add('FindColor', @FindColor_);
  Add('CountColor', @CountColor_);
  Add('MatchColor', @MatchColor_);
  Add('FindImage', @FindImage_);
  Add('FindEdges', @FindEdges_);
  Add('FindDifference', @FindDifference_);
  Add('Brightness', @Brightness_);
  Add('MatchTemplate', @MatchTemplate_);
  Add('LoadPicture', @LoadPicture_);
  Add('SavePicture', @SavePicture_);
  Add('PictureFromData', @PictureFromData_);
  Add('ReadZip', @ReadZip_);
  Add('PictureFromString', @PictureFromString_);
  Add('PictureToString', @PictureToString_);
  Add('Resize', @Resize_);
  Add('Rotate', @Rotate_);
  Add('Convolute', @Convolute_);
  Add('Blur', @Blur_);
  Add('Threshold', @Threshold_);
  Add('EncodeBase64', @EncodeBase64_);
  Add('DecodeBase64', @DecodeBase64_);
  Add('Deflate', @Deflate_);
  Add('Inflate', @Inflate_);
  Add('DesktopWindow', @DesktopWindow_);
  Add('ActiveWindow', @ActiveWindow_);
  Add('TopWindows', @TopWindows_);
  Add('ChildWindows', @ChildWindows_);
  Add('RootWindow', @RootWindow_);
  Add('WindowIs', @WindowIs_);
  Add('WindowTitle', @WindowTitle_);
  Add('WindowClass', @WindowClass_);
  Add('WindowPID', @WindowPID_);
  Add('WindowBounds', @WindowBounds_);
  Add('WindowInner', @WindowInner_);
  Add('MoveWindow', @MoveWindow_);
  Add('ActivateWindow', @ActivateWindow_);
  Add('WindowAt', @WindowAt_);
  Add('CaptureWindow', @CaptureWindow_);
  Add('MousePosition', @MousePosition_);
  Add('MoveMouse', @MoveMouse_);
  Add('StartMove', @StartMove_);
  Add('RedirectMove', @RedirectMove_);
  Add('StopMove', @StopMove_);
  Add('MoveState', @MoveState_);
  Add('MouseButton', @MouseButton_);
  Add('MouseIsDown', @MouseIsDown_);
  Add('Key', @Key_);
  Add('KeyIsDown', @KeyIsDown_);
  Add('KeyOfChar', @KeyOfChar_);
  Add('ProcessId', @ProcessId_);
  Add('StartProcess', @StartProcess_);
  Add('ReadProcess', @ReadProcess_);
  Add('WriteProcess', @WriteProcess_);
  Add('ProcessResult', @ProcessResult_);
  Add('StopProcess', @StopProcess_);
  Add('FreeProcess', @FreeProcess_);
  Add('EditorWord', @EditorWord_);
  Add('WatchInput', @WatchInput_);
  Add('NextInput', @NextInput_);
  Add('WatchStopKey', @WatchStopKey_);
  Add('StopKeyPressed', @StopKeyPressed_);
end;

initialization
  InitCriticalSection(WordsLock);
  Words := TStringList.Create;
finalization
  Words.Free;
  DoneCriticalSection(WordsLock);

end.
