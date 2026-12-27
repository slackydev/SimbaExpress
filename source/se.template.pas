{
  SimbaExpress - Copyright (c) 2018-2026, Jarl K. Holta
  Licensed under the Apache License, Version 2.0, see LICENSE.

  Template matching by cross correlation, after
  https://github.com/slackydev/MatchTemplate, which is in Simba as well, where Olly
  (Oliver) maintains it and made it faster. The channels are correlated in one
  go: two of them fit in the two halves of a complex transform, and they can be
  added up before the way back.
}
unit se.template;
{$I se.inc}

{$PACKENUM 1} // as in scripts

interface

uses
  se.types;

type
  ETMFormula = (TM_CCORR, TM_CCORR_NORMED, TM_CCOEFF, TM_CCOEFF_NORMED, TM_SQDIFF, TM_SQDIFF_NORMED);

{ How well Templ matches at each place in the box of Image where it fits:
  Result[y][x] is for its top left corner. With Masked the black of Templ has no
  part in it, so that it need not be a rectangle. }
function MatchTemplate(const Image, Templ: TBitmapView; Box: TBox; Formula: ETMFormula; Masked: Boolean = False): TSingleMatrix;

implementation

uses
  Math, se.fftpack;

type
  TComplex = record Re, Im: Single; end;
  PComplex = ^TComplex;
  TSpectrum = array of TComplex;
  TChannel = 0..2;

// the next length that the transform is fast for: 2, 3 and 5 are its factors
function FastSize(N: Int32): Int32;
var Rest: Int32;
begin
  Result := N;
  repeat
    Rest := Result;
    while Rest mod 2 = 0 do Rest := Rest div 2;
    while Rest mod 3 = 0 do Rest := Rest div 3;
    while Rest mod 5 = 0 do Rest := Rest div 5;
    if Rest = 1 then Exit;
    Inc(Result);
  until False;
end;

procedure TransformRows(var M: TSpectrum; W, Rows: Int32; Inverse: Boolean);
  procedure Part(Lo, Hi, Slot: Int32);
  var
    Work: TSingleArray;
    y: Int32;
  begin
    SetLength(Work, 4 * W + 32);
    cffti(W, @Work[0]);
    for y := Lo to Hi do
      if Inverse then cfftb(W, @M[y * W], @Work[0])
      else            cfftf(W, @M[y * W], @Work[0]);
  end;
begin
  ParallelFor(0, Rows - 1, 16, @Part);
end;

procedure TransformColumns(var M: TSpectrum; W, H: Int32; Inverse: Boolean);
const
  Group = 8; // columns that are read in one go: a cache line of them
  procedure Part(Lo, Hi, Slot: Int32);
  var
    Work: TSingleArray;
    Lines: TSpectrum;
    g, i, n, x, y: Int32;
    P: PComplex;
  begin
    SetLength(Work, 4 * H + 32);
    SetLength(Lines, Group * H);
    cffti(H, @Work[0]);
    for g := Lo to Hi do
    begin
      x := g * Group;
      n := Min(Group, W - x);
      for y := 0 to H - 1 do
      begin
        P := @M[y * W + x];
        for i := 0 to n - 1 do Lines[i * H + y] := P[i];
      end;
      for i := 0 to n - 1 do
        if Inverse then cfftb(H, @Lines[i * H], @Work[0])
        else            cfftf(H, @Lines[i * H], @Work[0]);
      for y := 0 to H - 1 do
      begin
        P := @M[y * W + x];
        for i := 0 to n - 1 do P[i] := Lines[i * H + y];
      end;
    end;
  end;
begin
  ParallelFor(0, (W + Group - 1) div Group - 1, 2, @Part);
end;

function MatchTemplate(const Image, Templ: TBitmapView; Box: TBox; Formula: ETMFormula; Masked: Boolean): TSingleMatrix;
const
  SqrScale = 1 / 384; // of the squares, to be as large as what shares a transform with them
var
  W, H, TW, TH, FW, FH, OutW, OutH: Int32;
  Mean: array[TChannel] of Double;
  A, B, C: TSpectrum;                       // image R+iG, image B + i templ B, templ R+iG
  Mask, WinRG, WinB: TSpectrum;             // with a mask: the sums in each window, by correlation
  Sums, Squares: array of array[TChannel] of Double; // summed area tables, one wider and higher
  TemplVar, TemplSqr, Size: Double;
  x, y, i: Int32;
  Src: PPixel;
  P: TPixel;
  V: Double;

  function Ch(P: TPixel; i: Int32): Int32; inline;
  begin
    Result := P shr (16 - i * 8) and $FF;
  end;

  procedure Fill(Lo, Hi, Slot: Int32);
  var
    x, y: Int32;
    Src: PPixel;
    A0, B0: PComplex;
  begin
    for y := Lo to Hi do
    begin
      Src := Image.Row(Box.Y1 + y) + Box.X1;
      A0 := @A[y * FW]; B0 := @B[y * FW];
      for x := 0 to W - 1 do
      begin
        A0[x].Re := Ch(Src[x], 0) - 128;
        A0[x].Im := Ch(Src[x], 1) - 128;
        B0[x].Re := Ch(Src[x], 2) - 128;
      end;
    end;
  end;

  // Dest * conj(Mask), and back: both of the images in it are summed by the mask
  procedure SumByMask(var Dest: TSpectrum);
  var
    i: Int32;
    P, Q: TComplex;
  begin
    for i := 0 to High(Dest) do
    begin
      P := Dest[i]; Q := Mask[i];
      Dest[i].Re := P.Re * Q.Re + P.Im * Q.Im;
      Dest[i].Im := P.Im * Q.Re - P.Re * Q.Im;
    end;
    TransformColumns(Dest, FW, FH, True);
    TransformRows(Dest, FW, OutH, True);
  end;

  procedure MaskedWindows;
  var x, y, i: Int32;
  begin
    SetLength(Mask, FW * FH); SetLength(WinB, FW * FH);
    for y := 0 to TH - 1 do
      for x := 0 to TW - 1 do Mask[y * FW + x].Re := Ord(Templ.Row(y)[x] and $FFFFFF <> 0);
    for y := 0 to H - 1 do
    begin
      Src := Image.Row(Box.Y1 + y) + Box.X1;
      for x := 0 to W - 1 do
      begin
        WinB[y * FW + x].Re := Ch(Src[x], 2) - 128;
        V := 0;
        for i := 0 to 2 do V += Sqr(Ch(Src[x], i) - 128);
        WinB[y * FW + x].Im := V * SqrScale;
      end;
    end;
    TransformRows(Mask, FW, TH, False); TransformColumns(Mask, FW, FH, False);
    TransformRows(WinB, FW, H, False);  TransformColumns(WinB, FW, FH, False);
    WinRG := Copy(A);
    SumByMask(WinRG);
    SumByMask(WinB);
  end;

  // the sum over the channels of image * conj(templ), into A
  procedure Multiply(Lo, Hi, Slot: Int32);
  var
    x, y, mx, my: Int32;
    P, Q: TComplex;
    IR, IG, IB, TR, TG, TB: TComplex;
    // a = r + i g:  r = (a + conj(a-)) / 2,  g = (a - conj(a-)) / 2i
    procedure Split(const M: TSpectrum; out F, G: TComplex); inline;
    begin
      P := M[y * FW + x];
      Q := M[my * FW + mx];
      F.Re := (P.Re + Q.Re) * 0.5; F.Im := (P.Im - Q.Im) * 0.5;
      G.Re := (P.Im + Q.Im) * 0.5; G.Im := (Q.Re - P.Re) * 0.5;
    end;
  begin
    for y := Lo to Hi do
    begin
      my := (FH - y) mod FH;
      for x := 0 to FW - 1 do
      begin
        mx := (FW - x) mod FW;
        // half of them, each with its mirror: the sum's is the conjugate
        if (my < y) or ((my = y) and (mx < x)) then Continue;
        Split(A, IR, IG);
        Split(B, IB, TB);
        Split(C, TR, TG);
        P.Re := IR.Re * TR.Re + IR.Im * TR.Im + IG.Re * TG.Re + IG.Im * TG.Im + IB.Re * TB.Re + IB.Im * TB.Im;
        P.Im := IR.Im * TR.Re - IR.Re * TR.Im + IG.Im * TG.Re - IG.Re * TG.Im + IB.Im * TB.Re - IB.Re * TB.Im;
        A[y * FW + x] := P;
        P.Im := -P.Im;
        A[my * FW + mx] := P;
      end;
    end;
  end;

  procedure Score(Lo, Hi, Slot: Int32);
  var
    x, y, i, TL, TR, BL, BR: Int32;
    Num, Den, Win, WinSqr, WinVar, S: Double;
    Part: array[TChannel] of Double;
    Dest: PSingle;
  begin
    for y := Lo to Hi do
    begin
      Dest := @Result[y][0];
      for x := 0 to OutW - 1 do
      begin
        TL := y * (W + 1) + x; TR := TL + TW;
        BL := TL + TH * (W + 1); BR := BL + TW;
        Num := A[y * FW + x].Re / (Double(FW) * FH);
        WinSqr := 0; WinVar := 0; Win := 0;
        if Masked then
        begin
          i := y * FW + x;
          WinSqr := WinB[i].Im / SqrScale / (Double(FW) * FH) + 3 * 128 * 128 * Size;
          Part[0] := WinRG[i].Re; Part[1] := WinRG[i].Im; Part[2] := WinB[i].Re;
        end;
        for i := 0 to 2 do
        begin
          if Masked then
          begin
            S := Part[i] / (Double(FW) * FH);
            WinSqr += 256 * S;
            S += 128 * Size;
          end else
            S := Sums[TL][i] - Sums[TR][i] - Sums[BL][i] + Sums[BR][i];
          Win += S * Mean[i];
          WinVar -= S * S / Size;
          if not Masked then WinSqr += Squares[TL][i] - Squares[TR][i] - Squares[BL][i] + Squares[BR][i];
        end;
        WinVar += WinSqr;
        case Formula of
          ETMFormula.TM_CCOEFF, ETMFormula.TM_CCOEFF_NORMED: Den := TemplVar * WinVar;
          else
          begin
            Num += Win;
            Den := TemplSqr * WinSqr;
            if Formula >= ETMFormula.TM_SQDIFF then Num := Max(0, WinSqr - 2 * Num + TemplSqr);
          end;
        end;
        if Formula in [ETMFormula.TM_CCORR_NORMED, ETMFormula.TM_CCOEFF_NORMED, ETMFormula.TM_SQDIFF_NORMED] then
        begin
          Den := Sqrt(Max(0, Den));
          // as a quotient of nearly nothing it would be noise. One colour everywhere
          // is a match for a template that is one colour too
          if (Formula = ETMFormula.TM_CCOEFF_NORMED) and (TemplVar < 0.1) then Num := 1
          else if Den < 0.1 then Num := Ord((Formula = ETMFormula.TM_SQDIFF_NORMED) and (Num > 0.1))
          else Num := EnsureRange(Num / Den, -1, 1);
        end;
        Dest[x] := Num;
      end;
    end;
  end;

begin
  Result := nil;
  if not Box.ClipTo(Image.Width, Image.Height) then Exit;
  W := Box.Width; H := Box.Height;
  TW := Templ.Width; TH := Templ.Height;
  OutW := W - TW + 1; OutH := H - TH + 1;
  if (TW <= 0) or (TH <= 0) or (OutW <= 0) or (OutH <= 0) then Exit;
  FW := FastSize(W); FH := FastSize(H);
  Size := TW * TH;

  TemplSqr := 0;
  for i := 0 to 2 do Mean[i] := 0;
  if Masked then Size := 0;
  for i := 0 to TW * TH - 1 do
  begin
    if Masked then
      if Templ.Data[i] and $FFFFFF = 0 then Continue else Size += 1;
    for x := 0 to 2 do
    begin
      V := Ch(Templ.Data[i], x);
      Mean[x] += V;
      TemplSqr += V * V;
    end;
  end;
  if Size = 0 then Fail('The template is all black: none of it is to be matched', []);
  TemplVar := TemplSqr;
  for i := 0 to 2 do
  begin
    TemplVar -= Mean[i] * Mean[i] / Size;
    Mean[i] /= Size;
  end;

  if not Masked then
  begin
    SetLength(Sums, (W + 1) * (H + 1));
    SetLength(Squares, (W + 1) * (H + 1));
  end;
  for y := 1 to H * Ord(not Masked) do
  begin
    Src := Image.Row(Box.Y1 + y - 1) + Box.X1;
    for x := 1 to W do
      for i := 0 to 2 do
      begin
        V := Ch(Src[x - 1], i);
        TW := y * (W + 1) + x; TH := TW - W - 1;
        Sums[TW][i] := V + Sums[TW - 1][i] + Sums[TH][i] - Sums[TH - 1][i];
        Squares[TW][i] := V * V + Squares[TW - 1][i] + Squares[TH][i] - Squares[TH - 1][i];
      end;
  end;
  TW := Templ.Width; TH := Templ.Height;

  // The template has no mean, so that a constant that is off the image has no
  // say: what is left is small, and exact enough in singles
  SetLength(A, FW * FH); SetLength(B, FW * FH); SetLength(C, FW * FH);
  ParallelFor(0, H - 1, 32, @Fill);
  for y := 0 to TH - 1 do
    for x := 0 to TW - 1 do
    begin
      P := Templ.Row(y)[x];
      if Masked and (P and $FFFFFF = 0) then Continue;
      C[y * FW + x].Re := Ch(P, 0) - Mean[0];
      C[y * FW + x].Im := Ch(P, 1) - Mean[1];
      B[y * FW + x].Im := Ch(P, 2) - Mean[2];
    end;
  TransformRows(A, FW, H, False);  TransformColumns(A, FW, FH, False);
  TransformRows(B, FW, H, False);  TransformColumns(B, FW, FH, False);
  TransformRows(C, FW, TH, False); TransformColumns(C, FW, FH, False);
  if Masked then MaskedWindows;
  Multiply(0, FH div 2, 0);
  B := nil; C := nil;
  TransformColumns(A, FW, FH, True);
  TransformRows(A, FW, OutH, True);

  SetLength(Result, OutH, OutW);
  ParallelFor(0, OutH - 1, 16, @Score);
end;

end.
