{
  SimbaExpress - Copyright (c) 2013-2026, Jarl K. Holta
  Licensed under the Apache License, Version 2.0, see LICENSE.

  Colour spaces, the distance between colours in them, and ACA. From colorlib
  (https://github.com/slackydev/colorlib), which Simba's colour math is based on
  too. Olly (Oliver), who maintains Simba, has refined and tuned it there for years:
  his white point of XYZ and LAB and his handling of dark colours are followed here,
  so that scripts get the numbers they know.
}
unit se.color;
{$I se.inc}

{$PACKENUM 1} // as in scripts

interface

uses
  se.types;

type
  EColorSpace = (RGB, HSV, HSL, XYZ, LAB, LCH, DELTAE);
  // a colour in any of the spaces: R,G,B  H,S,V  H,S,L  X,Y,Z  L,A,B  L,C,H
  TChannels = array[0..2] of Single;

  PColorTolerance = ^TColorTolerance;
  TColorTolerance = record
    Color: TColor;
    Tolerance: Single;
    ColorSpace: EColorSpace;
    Multipliers: TChannels;
  end;

  // Distances to one colour, as percents of the largest there is in the space.
  // Remembers the colours it has seen, so a picture costs little more than its
  // different colours do.
  PColorMatcher = ^TColorMatcher;
  TColorMatcher = record
  private const
    CacheBits = 12;
  private
    FSpace: EColorSpace;
    FTo, FMul: TChannels;
    FScale: Single;
    FKeys: array[0..1 shl CacheBits - 1] of UInt32;
    FValues: array[0..1 shl CacheBits - 1] of Single;
    function Compute(P: TPixel): Single;
  public
    procedure Init(Color: TColor; Space: EColorSpace; const Mul: TChannels);
    function Distance(P: TPixel): Single; inline;
  end;

const
  NoMultipliers: TChannels = (1, 1, 1);

function ConvertColor(R, G, B: Byte; Space: EColorSpace): TChannels;
function ColorToSpace(C: TColor; Space: EColorSpace): TChannels;
function SpaceToColor(const C: TChannels; Space: EColorSpace): TColor;
function ColorToGray(C: TColor): Byte;
function ColorDistance(A, B: TColor; Space: EColorSpace; const Mul: TChannels): Single;

{ ACA: the colour, tolerance and multipliers that find all of Colors with the
  least of anything else. }
function BestColor(Space: EColorSpace; const Colors: TColorArray): TColorTolerance;

implementation

uses
  Math;

type
  TColorDelta = function(const A, B, Mul: TChannels): Single;

const
  SpaceMax: array[EColorSpace] of TChannels = (
    (255, 255, 255), (180, 100, 100), (180, 100, 100), (100, 100, 100),
    (100, 200, 200), (100, 142, 180), (100, 34, 87));

var
  Linear: array[Byte] of Single;                   // sRGB's curve
  GrayR, GrayG, GrayB: array[Byte] of Single;

// cube root of x > 0: a good guess from the bits, then Newton
function CubeRoot(X: Single): Single; inline;
var
  Bits: Int32 absolute Result;
  Source: Int32 absolute X;
begin
  Result := 0;
  Bits := Source div 3 + 709921077;
  Result := Result - (Result * Result * Result - X) / (3 * Result * Result);
  Result := Result - (Result * Result * Result - X) / (3 * Result * Result);
  Result := Result - (Result * Result * Result - X) / (3 * Result * Result);
end;

function LabCurve(X: Single): Single; inline;
begin
  if X > 0.008856 then Result := CubeRoot(X)
  else                 Result := 7.787 * X + 0.137931;
end;

procedure RGBToHSVorHSL(vR, vG, vB: Single; IsHSL: Boolean; out C: TChannels); inline;
var
  Lo, Hi, Chroma, H, S: Single;
begin
  if vR < vG then begin Lo := vR; Hi := vG; end else begin Lo := vG; Hi := vR; end;
  if vB < Lo then Lo := vB;
  if vB > Hi then Hi := vB;
  Chroma := Hi - Lo;
  if IsHSL then C[2] := (Hi + Lo) * 50 else C[2] := Hi * 100;
  if Chroma <= 0 then
  begin
    C[0] := 0;
    C[1] := 0;
    Exit;
  end;
  if not IsHSL then             S := Chroma / Hi
  else if Hi + Lo < 1 then      S := Chroma / (Hi + Lo)
  else                          S := Chroma / (2 - Hi - Lo);
  if vR = Hi then      H := (vG - vB) / Chroma
  else if vG = Hi then H := 2 + (vB - vR) / Chroma
  else                 H := 4 + (vR - vG) / Chroma;
  if H < 0 then H += 6;
  C[0] := H * 60;
  C[1] := S * 100;
end;

function ConvertColor(R, G, B: Byte; Space: EColorSpace): TChannels;
var
  X, Y, Z, vR, vG, vB: Single;
begin
  case Space of
    EColorSpace.RGB:
      begin
        Result[0] := R; Result[1] := G; Result[2] := B;
      end;
    EColorSpace.HSV, EColorSpace.HSL:
      RGBToHSVorHSL(R / 255, G / 255, B / 255, Space = EColorSpace.HSL, Result);
    else
      begin
        vR := Linear[R]; vG := Linear[G]; vB := Linear[B];
        // D65: X and Z are of the white point, that is 0..1 like Y
        X := (vR * 0.4124 + vG * 0.3576 + vB * 0.1805) * Single(1 / 0.95047);
        Y := (vR * 0.2126 + vG * 0.7152 + vB * 0.0722);
        Z := (vR * 0.0193 + vG * 0.1192 + vB * 0.9505) * Single(1 / 1.08883);
        if Space = EColorSpace.XYZ then
        begin
          Result[0] := X * 100; Result[1] := Y * 100; Result[2] := Z * 100;
          Exit;
        end;
        X := LabCurve(X); Y := LabCurve(Y); Z := LabCurve(Z);
        Result[0] := 116 * Y - 16;
        Result[1] := 500 * (X - Y);
        Result[2] := 200 * (Y - Z);
        if Space = EColorSpace.LCH then
        begin
          X := Result[1]; Y := Result[2];
          Result[1] := Sqrt(X * X + Y * Y);
          Result[2] := RadToDeg(ArcTan2(Y, X));
          if Result[2] < 0 then Result[2] += 360;
        end;
      end;
  end;
end;

function ColorToSpace(C: TColor; Space: EColorSpace): TChannels;
begin
  Result := ConvertColor(C and $FF, C shr 8 and $FF, C shr 16 and $FF, Space);
end;

function ColorToGray(C: TColor): Byte;
begin
  Result := Round(GrayR[C and $FF] + GrayG[C shr 8 and $FF] + GrayB[C shr 16 and $FF]);
end;

function PackRGB(R, G, B: Int32): TColor; inline;
begin
  Result := EnsureRange(R, 0, 255) or EnsureRange(G, 0, 255) shl 8 or EnsureRange(B, 0, 255) shl 16;
end;

function XYZToColor(X, Y, Z: Single): TColor;
  function Gamma(V: Single): Int32;
  begin
    if V > 0.0031308 then V := 1.055 * Power(V, 1 / 2.4) - 0.055
    else                  V := 12.92 * V;
    Result := Round(EnsureRange(V, 0, 1) * 255);
  end;
begin
  X /= 100; Y /= 100; Z /= 100;
  Result := PackRGB(Gamma(X *  3.2406 + Y * -1.5372 + Z * -0.4986),
                    Gamma(X * -0.9689 + Y *  1.8758 + Z *  0.0415),
                    Gamma(X *  0.0557 + Y * -0.2040 + Z *  1.0570));
end;

function LABToColor(L, A, B: Single): TColor;
  function Back(V: Single): Single;
  begin
    Result := V * V * V;
    if Result <= 0.008856 then Result := (V - 16 / 116) / 7.787;
  end;
var
  Y: Single;
begin
  Y := (L + 16) / 116;
  Result := XYZToColor(Back(A / 500 + Y) * 95.047, Back(Y) * 100, Back(Y - B / 200) * 108.883);
end;

function HSVToColor(H, S, V: Single): TColor;
var
  F, P, Q, T: Single;
  i: Int32;
begin
  H /= 60; S /= 100; V /= 100;
  i := Floor(H);
  F := H - i;
  P := V * (1 - S);
  Q := V * (1 - S * F);
  T := V * (1 - S * (1 - F));
  i := ((i mod 6) + 6) mod 6;
  V *= 255; P *= 255; Q *= 255; T *= 255;
  case i of
    0: Result := PackRGB(Trunc(V), Trunc(T), Trunc(P));
    1: Result := PackRGB(Trunc(Q), Trunc(V), Trunc(P));
    2: Result := PackRGB(Trunc(P), Trunc(V), Trunc(T));
    3: Result := PackRGB(Trunc(P), Trunc(Q), Trunc(V));
    4: Result := PackRGB(Trunc(T), Trunc(P), Trunc(V));
  else Result := PackRGB(Trunc(V), Trunc(P), Trunc(Q));
  end;
end;

function HSLToColor(H, S, L: Single): TColor;
var
  A, B: Single;
  function Channel(T: Single): Int32;
  begin
    if T < 0 then T += 1;
    if T > 1 then T -= 1;
    if 6 * T < 1 then      T := A + (B - A) * 6 * T
    else if 2 * T < 1 then T := B
    else if 3 * T < 2 then T := A + (B - A) * (2 / 3 - T) * 6
    else                   T := A;
    Result := Round(255 * T);
  end;
begin
  H /= 360; S /= 100; L /= 100;
  if L < 0.5 then B := L * (1 + S) else B := L + S - S * L;
  A := 2 * L - B;
  Result := PackRGB(Channel(H + 1 / 3), Channel(H), Channel(H - 1 / 3));
end;

function SpaceToColor(const C: TChannels; Space: EColorSpace): TColor;
begin
  case Space of
    EColorSpace.RGB: Result := PackRGB(Trunc(C[0]), Trunc(C[1]), Trunc(C[2]));
    EColorSpace.HSV: Result := HSVToColor(C[0], C[1], C[2]);
    EColorSpace.HSL: Result := HSLToColor(C[0], C[1], C[2]);
    EColorSpace.XYZ: Result := XYZToColor(C[0], C[1], C[2]);
    EColorSpace.LAB: Result := LABToColor(C[0], C[1], C[2]);
    else Result := LABToColor(C[0], Cos(DegToRad(C[2])) * C[1], Sin(DegToRad(C[2])) * C[1]);
  end;
end;

// -- distances -------------------------------------------------------------------

function DeltaPlain(const A, B, Mul: TChannels): Single; inline;
begin
  Result := Sqrt(Sqr((A[0] - B[0]) * Mul[0]) + Sqr((A[1] - B[1]) * Mul[1]) + Sqr((A[2] - B[2]) * Mul[2]));
end;

// The hue counts by how much colour there is: the hues of two dark, nearly grey
// colours can be far apart where the colours are not.
function DeltaHue(H1, H2, Amount, Most: Single): Single; inline;
begin
  Result := Abs(H1 - H2);
  if Result > 180 then Result := 360 - Result;
  Result *= Amount / Most;
end;

function DeltaHueFirst(const A, B, Mul: TChannels): Single; inline; // HSV, HSL
var H: Single;
begin
  if (A[1] < 1.0e-10) or (B[1] < 1.0e-10) then H := 0
  else H := DeltaHue(A[0], B[0], Max(A[1], B[1]), 100);
  Result := Sqrt(Sqr(H * Mul[0]) + Sqr((A[1] - B[1]) * Mul[1]) + Sqr((A[2] - B[2]) * Mul[2]));
end;

function DeltaHueLast(const A, B, Mul: TChannels): Single; inline;  // LCH
var H: Single;
begin
  if (A[1] < 0.4) or (B[1] < 0.4) then H := 0
  else H := DeltaHue(A[2], B[2], Max(A[1], B[1]), 142);
  Result := Sqrt(Sqr((A[0] - B[0]) * Mul[0]) + Sqr((A[1] - B[1]) * Mul[1]) + Sqr(H * Mul[2]));
end;

function DeltaE(const A, B, Mul: TChannels): Single;
var
  C1, C2, dL, dC, dH: Single;
begin
  C1 := Sqrt(Sqr(A[1]) + Sqr(A[2]));
  C2 := Sqrt(Sqr(B[1]) + Sqr(B[2]));
  dL := B[0] - A[0];
  dC := C2 - C1;
  dH := Sqr(A[1] - B[1]) + Sqr(A[2] - B[2]) - Sqr(dC);
  if dH > 0 then dH := Sqrt(dH) else dH := 0;
  dC /= 1 + 0.045 * (C1 + C2) * 0.5;
  dH /= 1 + 0.015 * (C1 + C2) * 0.5;
  Result := Sqrt(Sqr(dL * Mul[0]) + Sqr(dC * Mul[1]) + Sqr(dH * Mul[2]));
end;

function Delta(Space: EColorSpace; const A, B, Mul: TChannels): Single; inline;
begin
  case Space of
    EColorSpace.HSV, EColorSpace.HSL: Result := DeltaHueFirst(A, B, Mul);
    EColorSpace.LCH:                  Result := DeltaHueLast(A, B, Mul);
    EColorSpace.DELTAE:               Result := DeltaE(A, B, Mul);
    else                              Result := DeltaPlain(A, B, Mul);
  end;
end;

function MaxDistance(Space: EColorSpace; const Mul: TChannels): Single;
var Zero: TChannels = (0, 0, 0);
begin
  Result := DeltaPlain(SpaceMax[Space], Zero, Mul);
end;

function ColorDistance(A, B: TColor; Space: EColorSpace; const Mul: TChannels): Single;
var Most: Single;
begin
  Most := MaxDistance(Space, Mul);
  if Most = 0 then Exit(0);
  Result := Delta(Space, ColorToSpace(A, Space), ColorToSpace(B, Space), Mul) / Most * 100;
end;

procedure TColorMatcher.Init(Color: TColor; Space: EColorSpace; const Mul: TChannels);
begin
  FSpace := Space;
  FMul := Mul;
  FTo := ColorToSpace(Color, Space);
  FScale := MaxDistance(Space, Mul);
  // a key has its top bit set: 0 is an empty entry
  FillDWord(FKeys, Length(FKeys), 0);
end;

function TColorMatcher.Compute(P: TPixel): Single;
begin
  if FScale = 0 then Exit(0);
  Result := Delta(FSpace, ConvertColor(P shr 16 and $FF, P shr 8 and $FF, P and $FF, FSpace), FTo, FMul) / FScale * 100;
end;

function TColorMatcher.Distance(P: TPixel): Single;
var
  i, Key: UInt32;
begin
  Key := P or $FF000000;
  i := UInt32(Key * UInt32($9E3779B1)) shr (32 - CacheBits);
  if FKeys[i] = Key then Exit(FValues[i]);
  Result := Compute(P);
  FKeys[i] := Key;
  FValues[i] := Result;
end;

// -- ACA -------------------------------------------------------------------------

// The middle and half the width of the smallest arc that holds all of the hues:
// what the widest gap between them leaves
procedure HueArc(var Hues: TSingleArray; out Middle, Half: Single);
  procedure Sort(L, R: Int32);
  var
    i, j: Int32;
    P, T: Single;
  begin
    i := L; j := R; P := Hues[(L + R) div 2];
    repeat
      while Hues[i] < P do Inc(i);
      while Hues[j] > P do Dec(j);
      if i <= j then
      begin
        T := Hues[i]; Hues[i] := Hues[j]; Hues[j] := T;
        Inc(i); Dec(j);
      end;
    until i > j;
    if L < j then Sort(L, j);
    if i < R then Sort(i, R);
  end;
var
  i, After: Int32;
  Gap, Widest: Single;
begin
  Middle := 0; Half := 0;
  if Length(Hues) = 0 then Exit;
  Sort(0, High(Hues));
  Widest := Hues[0] + 360 - Hues[High(Hues)];
  After := 0;
  for i := 1 to High(Hues) do
  begin
    Gap := Hues[i] - Hues[i - 1];
    if Gap > Widest then
    begin
      Widest := Gap;
      After := i;
    end;
  end;
  Half := (360 - Widest) / 2;
  Middle := Hues[After] + Half;
  if Middle >= 360 then Middle -= 360;
end;

function BestColor(Space: EColorSpace; const Colors: TColorArray): TColorTolerance;
var
  In_: EColorSpace;
  All: array of TChannels;
  Lo, Hi, Mid, Half: TChannels;
  Hues: TSingleArray;
  i, c, HueAt, SatAt, n: Int32;
  Sum, MinSat: Single;
begin
  Result := Default(TColorTolerance);
  Result.ColorSpace := Space;
  Result.Multipliers := NoMultipliers;
  if Length(Colors) = 0 then Exit;

  // a DeltaE is over LAB, but how far colours spread shows in chroma and hue
  In_ := Space;
  if Space = EColorSpace.DELTAE then In_ := EColorSpace.LCH;
  HueAt := -1; SatAt := 1; MinSat := 1.0e-10;
  if Space in [EColorSpace.HSV, EColorSpace.HSL] then HueAt := 0;
  if In_ = EColorSpace.LCH then
  begin
    HueAt := 2;
    MinSat := 0.4;
  end;

  SetLength(All, Length(Colors));
  for i := 0 to High(Colors) do All[i] := ColorToSpace(Colors[i], In_);
  Lo := All[0]; Hi := All[0];
  for i := 1 to High(All) do
    for c := 0 to 2 do
    begin
      if All[i][c] < Lo[c] then Lo[c] := All[i][c];
      if All[i][c] > Hi[c] then Hi[c] := All[i][c];
    end;
  for c := 0 to 2 do
  begin
    Mid[c]  := (Lo[c] + Hi[c]) / 2;
    Half[c] := (Hi[c] - Lo[c]) / 2;
  end;
  if HueAt >= 0 then
  begin
    SetLength(Hues, Length(All));
    n := 0;
    for i := 0 to High(All) do
      if All[i][SatAt] >= MinSat then // a grey has no hue
      begin
        Hues[n] := All[i][HueAt];
        Inc(n);
      end;
    SetLength(Hues, n);
    HueArc(Hues, Mid[HueAt], Half[HueAt]);
  end;

  // the less a channel spreads the more it tells the colours from others
  Sum := 0;
  for c := 0 to 2 do
  begin
    Result.Multipliers[c] := 1 / Max(1.0, Half[c]);
    Sum += Result.Multipliers[c];
  end;
  for c := 0 to 2 do
    Result.Multipliers[c] := Ceil(Result.Multipliers[c] / Sum * 3 * 1000 - 0.001) / 1000;

  Result.Color := SpaceToColor(Mid, In_);
  for i := 0 to High(Colors) do
    Result.Tolerance := Max(Result.Tolerance, ColorDistance(Colors[i], Result.Color, Space, Result.Multipliers));
  Result.Tolerance := Ceil(Result.Tolerance * 1000) / 1000;
end;

var
  i: Int32;
initialization
  for i := 0 to 255 do
  begin
    if i / 255 > 0.04045 then Linear[i] := Power((i / 255 + 0.055) / 1.055, 2.4)
    else                      Linear[i] := i / 255 / 12.92;
    GrayR[i] := i * 0.299;
    GrayG[i] := i * 0.587;
    GrayB[i] := i * 0.114;
  end;
end.
