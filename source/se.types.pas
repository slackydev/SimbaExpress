{
  SimbaExpress - Copyright (c) 2026, Jarl K. Holta
  Licensed under the Apache License, Version 2.0, see LICENSE.

  The types that the engine shares with scripts (their layout is the one that
  library/simba.xpr declares), and a parallel for.
}
unit se.types;
{$I se.inc}

interface

uses
  SysUtils, Classes, syncobjs{$IFDEF UNIX}, ctypes{$ENDIF};

type
  TColor = type Int32;        // $BBGGRR, as Simba and Windows have it
  TPixel = UInt32;            // $AARRGGBB: B,G,R,A in memory, as a screen has it
  PPixel = ^TPixel;

  TColorArray  = array of TColor;
  TPixelArray  = array of TPixel;
  TInt32Array  = array of Int32;
  TInt64Array  = array of Int64;
  TSingleArray = array of Single;
  TDoubleArray = array of Double;
  TByteArray   = array of Byte;
  TStrArray    = array of string;
  TSingleMatrix = array of TSingleArray;
  TInt32Matrix  = array of TInt32Array;

  PPoint = ^TPoint;
  TPoint = record
    X, Y: Int32;
  end;
  TPointArray   = array of TPoint;
  T2DPointArray = array of TPointArray;

  PBox = ^TBox;
  TBox = record
    X1, Y1, X2, Y2: Int32;
    function Width: Int32; inline;
    function Height: Int32; inline;
    // all of an image for [-1,-1,-1,-1], else the part of the box inside of it.
    // False if that is nothing
    function ClipTo(W, H: Int32): Boolean;
  end;

  // the pixels of an image or a target, not owned
  TBitmapView = record
    Data: PPixel;
    Width, Height: Int32;
    function Row(Y: Int32): PPixel; inline;
  end;

  // A part of a parallel for: Lo..Hi, both included. Slot tells the parts apart
  TRangeProc = procedure(Lo, Hi, Slot: Int32) is nested;

const
  AllOfIt: TBox = (X1: -1; Y1: -1; X2: -1; Y2: -1);
  NoPoint: TPoint = (X: -1; Y: -1);
  MaxSlots = 32;

function Pt(X, Y: Int32): TPoint; inline;
function Bx(X1, Y1, X2, Y2: Int32): TBox; inline;
operator = (const A, B: TPoint): Boolean; inline;

function ToPixel(C: TColor): TPixel; inline;
function ToColor(P: TPixel): TColor; inline;

{ Runs Proc over Lo..Hi in up to MaxSlots parts at the same time and returns when
  all are done. In one part, here, if there are fewer than MinPart items for two. }
procedure ParallelFor(Lo, Hi, MinPart: Int32; Proc: TRangeProc);

procedure Fail(const Msg: string; const Args: array of const);

implementation

function TBox.Width: Int32; begin Result := X2 - X1 + 1; end;
function TBox.Height: Int32; begin Result := Y2 - Y1 + 1; end;

function TBox.ClipTo(W, H: Int32): Boolean;
begin
  if (X1 = -1) and (Y1 = -1) and (X2 = -1) and (Y2 = -1) then
  begin
    X1 := 0; Y1 := 0; X2 := W - 1; Y2 := H - 1;
  end else
  begin
    if X1 < 0 then X1 := 0;
    if Y1 < 0 then Y1 := 0;
    if X2 >= W then X2 := W - 1;
    if Y2 >= H then Y2 := H - 1;
  end;
  Result := (X2 >= X1) and (Y2 >= Y1);
end;

function TBitmapView.Row(Y: Int32): PPixel; begin Result := Data + PtrInt(Y) * Width; end;

function Pt(X, Y: Int32): TPoint; begin Result.X := X; Result.Y := Y; end;
function Bx(X1, Y1, X2, Y2: Int32): TBox;
begin
  Result.X1 := X1; Result.Y1 := Y1; Result.X2 := X2; Result.Y2 := Y2;
end;
operator = (const A, B: TPoint): Boolean; begin Result := (A.X = B.X) and (A.Y = B.Y); end;

function ToPixel(C: TColor): TPixel;
begin
  Result := (UInt32(C) and $FF) shl 16 or (UInt32(C) and $FF00) or (UInt32(C) shr 16 and $FF);
end;

function ToColor(P: TPixel): TColor;
begin
  Result := (P and $FF) shl 16 or (P and $FF00) or (P shr 16 and $FF);
end;

procedure Fail(const Msg: string; const Args: array of const);
begin
  raise Exception.CreateFmt(Msg, Args);
end;

// -- parallel for ----------------------------------------------------------------

type
  TWorker = class(TThread)
    Wake: TEvent;
    procedure Execute; override;
  end;

var
  Workers: array of TWorker;
  PoolLock: TRTLCriticalSection;
  PoolTried: Boolean;
  // the loop that runs now
  JobProc: TRangeProc;
  JobLo, JobCount, JobParts: Int32;
  JobNext, JobLeft: LongInt;
  JobError: string;
  JobDone: TEvent;

procedure DoParts;
var i: Int32;
begin
  repeat
    i := InterlockedIncrement(JobNext) - 1;
    if i >= JobParts then Exit;
    try
      JobProc(JobLo + Int64(JobCount) * i div JobParts,
              JobLo + Int64(JobCount) * (i + 1) div JobParts - 1, i);
    except
      on E: Exception do JobError := E.Message;
    end;
    InterlockedDecrement(JobLeft);
  until False;
end;

var
  JobBusy: LongInt;

procedure TWorker.Execute;
begin
  repeat
    Wake.WaitFor(INFINITE);
    Wake.ResetEvent;
    if Terminated then Exit;
    DoParts;
    if InterlockedDecrement(JobBusy) = 0 then JobDone.SetEvent;
  until False;
end;

{$IFDEF UNIX}
// (TThread.ProcessorCount is 1 on Linux)
function sysconf(Name: cint): clong; cdecl; external 'c';
function CoreCount: Int32;
const SC_NPROCESSORS_ONLN = {$IFDEF LINUX}84{$ELSE}58{$ENDIF};
begin
  Result := sysconf(SC_NPROCESSORS_ONLN);
end;
{$ELSE}
function CoreCount: Int32;
begin
  Result := TThread.ProcessorCount;
end;
{$ENDIF}

procedure StartPool;
var i: Int32;
begin
  PoolTried := True;
  JobDone := TEvent.Create(nil, True, False, '');
  i := CoreCount - 1;
  if i > 7 then i := 7;
  if i < 0 then i := 0;
  SetLength(Workers, i);
  for i := 0 to High(Workers) do
  begin
    Workers[i] := TWorker.Create(True);
    Workers[i].Wake := TEvent.Create(nil, True, False, '');
    Workers[i].FreeOnTerminate := False;
    Workers[i].Start;
  end;
end;

procedure ParallelFor(Lo, Hi, MinPart: Int32; Proc: TRangeProc);
var
  i, Parts, Count: Int32;
  Err: string;
begin
  Count := Hi - Lo + 1;
  if Count <= 0 then Exit;
  if MinPart < 1 then MinPart := 1;
  Parts := Count div MinPart;
  // a loop inside a loop, or of another thread at the same time, runs by itself
  if (Parts < 2) or (TryEnterCriticalSection(PoolLock) = 0) then
  begin
    Proc(Lo, Hi, 0);
    Exit;
  end;
  try
    if JobParts <> 0 then
    begin
      Proc(Lo, Hi, 0);
      Exit;
    end;
    if not PoolTried then StartPool;
    if Parts > Length(Workers) + 1 then Parts := Length(Workers) + 1;
    if Parts < 2 then
    begin
      Proc(Lo, Hi, 0);
      Exit;
    end;
    JobProc := Proc; JobLo := Lo; JobCount := Count;
    JobNext := 0; JobLeft := Parts; JobError := '';
    JobBusy := Parts - 1;
    JobDone.ResetEvent;
    JobParts := Parts;
    WriteBarrier;
    for i := 0 to Parts - 2 do Workers[i].Wake.SetEvent;
    DoParts;
    JobDone.WaitFor(INFINITE);
    JobParts := 0;
    Err := JobError;
  finally
    LeaveCriticalSection(PoolLock);
  end;
  if Err <> '' then raise Exception.Create(Err);
end;

initialization
  InitCriticalSection(PoolLock);
end.
