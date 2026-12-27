{
  SimbaExpress - Copyright (c) 2014-2026, Jarl K. Holta
  Licensed under the Apache License, Version 2.0, see LICENSE.

  The finders of Simba: by Jarl, maintained and tuned there by Olly (Oliver), whose
  way of finding is what this one answers like.

  Finds colours and images in a box of an image. The answers are in the
  order that a page is read, whatever the number of threads.
}
unit se.finder;
{$I se.inc}

{$PACKENUM 1} // as in scripts

interface

uses
  se.types, se.color;

type
  // where to look: a box of an image, whose (0, 0) is at Offset for the caller
  PView = ^TView;
  TView = record
    Pixels: TPixelArray;
    Width, Height: Int32;
    Box: TBox;
    Offset: TPoint;
    function Open(out Img: TBitmapView; out B: TBox): Boolean;
  end;

  EBrightnessAlgo = (MEAN, MIN, MAX);

function FindColor(const View: TView; const C: TColorTolerance): TPointArray;
function CountColor(const View: TView; const C: TColorTolerance; Enough: Int32 = -1): Int32;
function MatchColor(const View: TView; Color: TColor; Space: EColorSpace; const Mul: TChannels): TSingleMatrix;
function FindImage(const View: TView; const Needle: TBitmapView; Tolerance: Single; Space: EColorSpace; const Mul: TChannels; Most: Int32): TPointArray;
function FindEdges(const View: TView; MinDiff: Single; Space: EColorSpace; const Mul: TChannels): TPointArray;
function FindDifference(const A, B: TView; Tolerance: Single): TPointArray;
function Brightness(const View: TView; Algo: EBrightnessAlgo): Int32;

implementation

uses
  Math;

const
  PartRows = 24; // fewer rows than this are not worth a thread

type
  // points that the parts of a loop add, each to its own
  TPointLists = record
    Lists: array[0..MaxSlots - 1] of TPointArray;
    Counts: array[0..MaxSlots - 1] of Int32;
    procedure Add(Slot, X, Y: Int32); inline;
    procedure Grow(Slot: Int32);
    function Join(Most: Int32 = -1): TPointArray;
  end;

function TView.Open(out Img: TBitmapView; out B: TBox): Boolean;
begin
  Img.Width := Width;
  Img.Height := Height;
  Img.Data := Pointer(Pixels);
  B := Box;
  Result := (Img.Data <> nil) and (Length(Pixels) >= Int64(Width) * Height) and B.ClipTo(Width, Height);
end;

procedure TPointLists.Grow(Slot: Int32);
begin
  SetLength(Lists[Slot], 256 + Length(Lists[Slot]) * 2);
end;

procedure TPointLists.Add(Slot, X, Y: Int32);
var n: Int32;
begin
  n := Counts[Slot];
  if n = Length(Lists[Slot]) then Grow(Slot);
  Lists[Slot][n].X := X;
  Lists[Slot][n].Y := Y;
  Counts[Slot] := n + 1;
end;

function TPointLists.Join(Most: Int32): TPointArray;
var
  i, n: Int32;
begin
  n := 0;
  for i := 0 to High(Lists) do n += Counts[i];
  SetLength(Result, n);
  n := 0;
  for i := 0 to High(Lists) do
    if Counts[i] > 0 then
    begin
      Move(Lists[i][0], Result[n], Counts[i] * SizeOf(TPoint));
      n += Counts[i];
    end;
  if (Most >= 0) and (Length(Result) > Most) then SetLength(Result, Most);
end;

// -- colours ---------------------------------------------------------------------

function FindColor(const View: TView; const C: TColorTolerance): TPointArray;
var
  Img: TBitmapView;
  B: TBox;
  Found: TPointLists;

  procedure Rows(Lo, Hi, Slot: Int32);
  var
    M: PColorMatcher;
    x, y: Int32;
    Src: PPixel;
    Last: TPixel;
    Yes: Boolean;
  begin
    New(M);
    M^.Init(C.Color, C.ColorSpace, C.Multipliers);
    Last := Img.Row(Lo)[B.X1];
    Yes := M^.Distance(Last) <= C.Tolerance;
    for y := Lo to Hi do
    begin
      Src := Img.Row(y);
      for x := B.X1 to B.X2 do
      begin
        if Src[x] <> Last then
        begin
          Last := Src[x];
          Yes := M^.Distance(Last) <= C.Tolerance;
        end;
        if Yes then Found.Add(Slot, x + View.Offset.X, y + View.Offset.Y);
      end;
    end;
    Dispose(M);
  end;

begin
  if not View.Open(Img, B) then Exit(nil);
  Found := Default(TPointLists);
  ParallelFor(B.Y1, B.Y2, PartRows, @Rows);
  Result := Found.Join;
end;

function CountColor(const View: TView; const C: TColorTolerance; Enough: Int32): Int32;
var
  Img: TBitmapView;
  B: TBox;
  Total: LongInt;

  procedure Rows(Lo, Hi, Slot: Int32);
  var
    M: PColorMatcher;
    x, y, n: Int32;
    Src: PPixel;
    Last: TPixel;
    Yes: Int32;
  begin
    New(M);
    M^.Init(C.Color, C.ColorSpace, C.Multipliers);
    Last := Img.Row(Lo)[B.X1];
    Yes := Ord(M^.Distance(Last) <= C.Tolerance);
    for y := Lo to Hi do
    begin
      if (Enough > 0) and (Total >= Enough) then Break;
      Src := Img.Row(y);
      n := 0;
      for x := B.X1 to B.X2 do
      begin
        if Src[x] <> Last then
        begin
          Last := Src[x];
          Yes := Ord(M^.Distance(Last) <= C.Tolerance);
        end;
        n += Yes;
      end;
      InterlockedExchangeAdd(Total, n);
    end;
    Dispose(M);
  end;

begin
  if not View.Open(Img, B) then Exit(0);
  Total := 0;
  ParallelFor(B.Y1, B.Y2, PartRows, @Rows);
  Result := Total;
end;

function MatchColor(const View: TView; Color: TColor; Space: EColorSpace; const Mul: TChannels): TSingleMatrix;
var
  Img: TBitmapView;
  B: TBox;

  procedure Rows(Lo, Hi, Slot: Int32);
  var
    M: PColorMatcher;
    x, y: Int32;
    Src: PPixel;
    Dest: PSingle;
  begin
    New(M);
    M^.Init(Color, Space, Mul);
    for y := Lo to Hi do
    begin
      Src := Img.Row(y) + B.X1;
      Dest := @Result[y - B.Y1][0];
      for x := 0 to B.X2 - B.X1 do Dest[x] := M^.Distance(Src[x]);
    end;
    Dispose(M);
  end;

begin
  Result := nil;
  if not View.Open(Img, B) then Exit;
  SetLength(Result, B.Height, B.Width);
  ParallelFor(B.Y1, B.Y2, PartRows, @Rows);
end;

// -- images ----------------------------------------------------------------------

function FindImage(const View: TView; const Needle: TBitmapView; Tolerance: Single; Space: EColorSpace; const Mul: TChannels; Most: Int32): TPointArray;
type
  TPart = record
    At: PtrInt;          // from the pixel of the top left corner
    P: TPixel;
  end;
var
  Img: TBitmapView;
  B: TBox;
  Found: TPointLists;
  Parts: array of TPart;
  FirstFull: LongInt;

  // the pixels of the needle that count, in an order that jumps about in it: then
  // a place that does not match is known for it after a few
  procedure ListParts;
  var
    i, n, Step: Int32;
    T: TPart;
  begin
    SetLength(Parts, Needle.Width * Needle.Height);
    n := 0;
    for i := 0 to High(Parts) do
      if Needle.Data[i] shr 24 <> 0 then // not of a transparent one
      begin
        Parts[n].At := PtrInt(i div Needle.Width) * Img.Width + i mod Needle.Width;
        Parts[n].P := Needle.Data[i] and $FFFFFF;
        Inc(n);
      end;
    SetLength(Parts, n);
    Step := n * 5 div 8;
    for i := 0 to n div 2 do
    begin
      Step := (Int64(Step) * 7919 + 104729) mod n;
      T := Parts[i]; Parts[i] := Parts[Step]; Parts[Step] := T;
    end;
  end;

  // With a tolerance the first few pixels are of matchers, which are quick to ask:
  // they rule nearly all places out
  procedure Rows(Lo, Hi, Slot: Int32);
  const
    Checks = 4;
  var
    M: array[0..Checks - 1] of PColorMatcher;
    x, y, i, n: Int32;
    Src: PPixel;
  label
    Next;
  begin
    n := 0;
    if Tolerance > 0 then n := Min(Checks, Length(Parts));
    for i := 0 to n - 1 do
    begin
      New(M[i]);
      M[i]^.Init(ToColor(Parts[i].P), Space, Mul);
    end;
    for y := Lo to Hi do
    begin
      if Slot > FirstFull then Break;
      Src := Img.Row(y) + B.X1;
      for x := B.X1 to B.X2 - Needle.Width + 1 do
      begin
        for i := 0 to n - 1 do
          if M[i]^.Distance(Src[Parts[i].At]) > Tolerance then goto Next;
        for i := n to High(Parts) do
          if (Parts[i].P <> (Src[Parts[i].At] and $FFFFFF)) and
             ((Tolerance <= 0) or (ColorDistance(ToColor(Parts[i].P), ToColor(Src[Parts[i].At]), Space, Mul) > Tolerance)) then
            goto Next;
        Found.Add(Slot, x + View.Offset.X, y + View.Offset.Y);
        Next:
        Inc(Src);
      end;
      if (Most > 0) and (Found.Counts[Slot] >= Most) then
      begin
        // the parts after this one are not needed any more
        if Slot < FirstFull then FirstFull := Slot;
        Break;
      end;
    end;
    for i := 0 to n - 1 do Dispose(M[i]);
  end;

begin
  if (Needle.Data = nil) or (Needle.Width * Needle.Height = 0) or not View.Open(Img, B) then Exit(nil);
  if (Needle.Width > B.Width) or (Needle.Height > B.Height) then Exit(nil);
  ListParts;
  if Length(Parts) = 0 then Exit(nil);
  Found := Default(TPointLists);
  FirstFull := MaxInt;
  ParallelFor(B.Y1, B.Y2 - Needle.Height + 1, 4, @Rows);
  if Most <= 0 then Most := -1;
  Result := Found.Join(Most);
end;

// -- the rest --------------------------------------------------------------------

function FindEdges(const View: TView; MinDiff: Single; Space: EColorSpace; const Mul: TChannels): TPointArray;
var
  Img: TBitmapView;
  B: TBox;
  Found: TPointLists;

  function Differ(P, Q: TPixel): Boolean; inline;
  begin
    Result := ((P xor Q) and $FFFFFF <> 0) and (ColorDistance(ToColor(P), ToColor(Q), Space, Mul) > MinDiff);
  end;

  procedure Rows(Lo, Hi, Slot: Int32);
  var
    x, y: Int32;
    Src, Below: PPixel;
  begin
    for y := Lo to Hi do
    begin
      Src := Img.Row(y);
      Below := Img.Row(y + 1);
      for x := B.X1 to B.X2 - 1 do
        if Differ(Src[x], Src[x + 1]) or Differ(Src[x], Below[x]) then
          Found.Add(Slot, x + View.Offset.X, y + View.Offset.Y);
    end;
  end;

begin
  if not View.Open(Img, B) then Exit(nil);
  Found := Default(TPointLists);
  ParallelFor(B.Y1, B.Y2 - 1, PartRows, @Rows);
  Result := Found.Join;
end;

function FindDifference(const A, B: TView; Tolerance: Single): TPointArray;
var
  ImgA, ImgB: TBitmapView;
  BoxA, BoxB: TBox;
  Found: TPointLists;
  x, y: Int32;
  P, Q: PPixel;
begin
  if not (A.Open(ImgA, BoxA) and B.Open(ImgB, BoxB)) then Exit(nil);
  if (BoxA.Width <> BoxB.Width) or (BoxA.Height <> BoxB.Height) then
    Fail('The images are not the same size: %dx%d and %dx%d', [BoxA.Width, BoxA.Height, BoxB.Width, BoxB.Height]);
  Found := Default(TPointLists);
  for y := 0 to BoxA.Height - 1 do
  begin
    P := ImgA.Row(BoxA.Y1 + y) + BoxA.X1;
    Q := ImgB.Row(BoxB.Y1 + y) + BoxB.X1;
    for x := 0 to BoxA.Width - 1 do
      if ((P[x] xor Q[x]) and $FFFFFF <> 0) and
         ((Tolerance <= 0) or (ColorDistance(ToColor(P[x]), ToColor(Q[x]), EColorSpace.RGB, NoMultipliers) > Tolerance)) then
        Found.Add(0, BoxA.X1 + x + A.Offset.X, BoxA.Y1 + y + A.Offset.Y);
  end;
  Result := Found.Join;
end;

function Brightness(const View: TView; Algo: EBrightnessAlgo): Int32;
var
  Img: TBitmapView;
  B: TBox;
  x, y, V, Lo, Hi: Int32;
  Sum: Int64;
begin
  if not View.Open(Img, B) then Exit(0);
  Lo := 255; Hi := 0; Sum := 0;
  for y := B.Y1 to B.Y2 do
    for x := B.X1 to B.X2 do
    begin
      V := ColorToGray(ToColor(Img.Row(y)[x]));
      Lo := Min(Lo, V);
      Hi := Max(Hi, V);
      Sum += V;
    end;
  case Algo of
    EBrightnessAlgo.MIN: Result := Lo;
    EBrightnessAlgo.MAX: Result := Hi;
    else Result := Sum div (Int64(B.Width) * B.Height);
  end;
end;

end.
