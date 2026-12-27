{
  SimbaExpress - Copyright (c) 2026, Jarl K. Holta
  Licensed under the Apache License, Version 2.0, see LICENSE.

  Reads LZMA, which Simba's image strings are packed with. Written from the
  format's description by Igor Pavlov, which is in the public domain.
}
unit se.lzma;
{$I se.inc}

interface

// an .lzma stream: five bytes of properties, eight of the size, the data
function LZMADecode(const S: string): string;

implementation

uses
  SysUtils, se.types;

type
  TProbs = array of Word;
  TLengths = record
    Choice: TProbs;
    Low, Mid: array[0..15] of TProbs;
    High: TProbs;
  end;

  TDecoder = record
    Src: PByte;
    Left: SizeInt;
    Range, Code: UInt32;
    procedure Start;
    procedure Normalize; inline;
    function Bit(var P: Word): UInt32; inline;
    function Direct(Count: Int32): UInt32;
    function Tree(var P: TProbs; Bits: Int32): UInt32;
    function TreeReverse(var P: TProbs; At, Bits: Int32): UInt32;
    function Len(var L: TLengths; PosState: UInt32): UInt32;
  end;

procedure Reset(var P: TProbs; Count: Int32);
var i: Int32;
begin
  SetLength(P, Count);
  for i := 0 to Count - 1 do P[i] := 1024;
end;

procedure ResetLengths(var L: TLengths);
var i: Int32;
begin
  Reset(L.Choice, 2);
  for i := 0 to 15 do
  begin
    Reset(L.Low[i], 8);
    Reset(L.Mid[i], 8);
  end;
  Reset(L.High, 256);
end;

procedure TDecoder.Normalize;
begin
  if Range < 1 shl 24 then
  begin
    if Left <= 0 then Fail('The packed data is cut short', []);
    Range := Range shl 8;
    Code := Code shl 8 or Src^;
    Inc(Src);
    Dec(Left);
  end;
end;

procedure TDecoder.Start;
var i: Int32;
begin
  if Left < 5 then Fail('The packed data is cut short', []);
  Range := $FFFFFFFF;
  Code := 0;
  for i := 0 to 4 do Code := Code shl 8 or Src[i];
  Src += 5;
  Left -= 5;
end;

function TDecoder.Bit(var P: Word): UInt32;
var Bound: UInt32;
begin
  Normalize;
  Bound := (Range shr 11) * P;
  if Code < Bound then
  begin
    Range := Bound;
    P += (2048 - P) shr 5;
    Result := 0;
  end else
  begin
    Range -= Bound;
    Code -= Bound;
    P -= P shr 5;
    Result := 1;
  end;
end;

function TDecoder.Direct(Count: Int32): UInt32;
begin
  Result := 0;
  for Count := Count downto 1 do
  begin
    Normalize;
    Range := Range shr 1;
    Result := Result shl 1;
    if Code >= Range then
    begin
      Code -= Range;
      Result := Result or 1;
    end;
  end;
end;

function TDecoder.Tree(var P: TProbs; Bits: Int32): UInt32;
var i: Int32;
begin
  Result := 1;
  for i := 1 to Bits do Result := Result shl 1 or Bit(P[Result]);
  Result -= UInt32(1) shl Bits;
end;

function TDecoder.TreeReverse(var P: TProbs; At, Bits: Int32): UInt32;
var
  i: Int32;
  M, B: UInt32;
begin
  Result := 0;
  M := 1;
  for i := 0 to Bits - 1 do
  begin
    B := Bit(P[At + M]);
    M := M shl 1 or B;
    Result := Result or B shl i;
  end;
end;

function TDecoder.Len(var L: TLengths; PosState: UInt32): UInt32;
begin
  if Bit(L.Choice[0]) = 0 then      Result := Tree(L.Low[PosState], 3)
  else if Bit(L.Choice[1]) = 0 then Result := 8 + Tree(L.Mid[PosState], 3)
  else                              Result := 16 + Tree(L.High, 8);
end;

function LZMADecode(const S: string): string;
var
  D: TDecoder;
  LC, LP, PB, i: Int32;
  Size: Int64;
  n: SizeInt;
  State, PosState, Rep0, Rep1, Rep2, Rep3, Count, Slot, Sym, M, B, Off: UInt32;
  Literal, IsMatch, IsRep, IsRep0, IsRep1, IsRep2, IsRep0Long, Special, Align: TProbs;
  Slots: array[0..3] of TProbs;
  Lens, RepLens: TLengths;

  procedure Put(C: AnsiChar); inline;
  begin
    if n = Length(Result) then SetLength(Result, n * 2 + 4096);
    Inc(n);
    Result[n] := C;
  end;

begin
  Result := '';
  if Length(S) < 13 then Fail('The packed data is cut short', []);
  i := Ord(S[1]);
  if i >= 225 then Fail('This is not LZMA', []);
  LC := i mod 9; i := i div 9;
  LP := i mod 5; PB := i div 5;
  Move(S[6], Size, 8);
  if (Size > 1 shl 30) or (Size < -1) then Fail('This is not LZMA', []);
  if Size > 0 then SetLength(Result, Size);
  D.Src := @S[1];
  D.Src += 13;
  D.Left := Length(S) - 13;
  D.Start;

  Reset(Literal, $300 shl (LC + LP));
  Reset(IsMatch, 12 * 16); Reset(IsRep, 12); Reset(IsRep0, 12); Reset(IsRep1, 12);
  Reset(IsRep2, 12); Reset(IsRep0Long, 12 * 16); Reset(Special, 128); Reset(Align, 16);
  for i := 0 to 3 do Reset(Slots[i], 64);
  ResetLengths(Lens);
  ResetLengths(RepLens);
  Rep0 := 0; Rep1 := 0; Rep2 := 0; Rep3 := 0;
  State := 0; n := 0;

  while (Size < 0) or (n < Size) do
  begin
    PosState := n and (1 shl PB - 1);
    if D.Bit(IsMatch[State * 16 + PosState]) = 0 then
    begin
      B := 0;
      if n > 0 then B := Ord(Result[n]);
      Off := $300 * ((UInt32(n) and (1 shl LP - 1)) shl LC + B shr (8 - LC));
      Sym := 1;
      if State >= 7 then
      begin
        // after a match: what the match would have gone on with is a hint
        M := Ord(Result[n - Rep0]);
        repeat
          B := M shr 7 and 1;
          M := M shl 1;
          Count := D.Bit(Literal[Off + (1 + B) shl 8 + Sym]);
          Sym := Sym shl 1 or Count;
        until (B <> Count) or (Sym >= $100);
      end;
      while Sym < $100 do Sym := Sym shl 1 or D.Bit(Literal[Off + Sym]);
      Put(AnsiChar(Sym and $FF));
      if State < 4 then       State := 0
      else if State < 10 then State -= 3
      else                    State -= 6;
      Continue;
    end;

    if D.Bit(IsRep[State]) = 0 then
    begin
      Rep3 := Rep2; Rep2 := Rep1; Rep1 := Rep0;
      Count := D.Len(Lens, PosState);
      if State < 7 then State := 7 else State := 10;
      i := Count;
      if i > 3 then i := 3;
      Slot := D.Tree(Slots[i], 6);
      Rep0 := Slot;
      if Slot >= 4 then
      begin
        i := Slot shr 1 - 1;
        Rep0 := (2 or Slot and 1) shl i;
        if Slot < 14 then Rep0 += D.TreeReverse(Special, Rep0 - Slot, i)
        else
        begin
          Rep0 += D.Direct(i - 4) shl 4;
          Rep0 += D.TreeReverse(Align, 0, 4);
          if Rep0 = $FFFFFFFF then Break; // the mark of the end
        end;
      end;
    end else
    begin
      if D.Bit(IsRep0[State]) = 0 then
      begin
        if D.Bit(IsRep0Long[State * 16 + PosState]) = 0 then
        begin
          if State < 7 then State := 9 else State := 11;
          if Rep0 >= n then Fail('The packed data is damaged', []);
          Put(Result[n - Rep0]);
          Continue;
        end;
      end else
      begin
        if D.Bit(IsRep1[State]) = 0 then Slot := Rep1
        else
        begin
          if D.Bit(IsRep2[State]) = 0 then Slot := Rep2
          else
          begin
            Slot := Rep3;
            Rep3 := Rep2;
          end;
          Rep2 := Rep1;
        end;
        Rep1 := Rep0;
        Rep0 := Slot;
      end;
      Count := D.Len(RepLens, PosState);
      if State < 7 then State := 8 else State := 11;
    end;

    if Rep0 >= n then Fail('The packed data is damaged', []);
    for Count := Count + 2 downto 1 do
    begin
      if (Size >= 0) and (n >= Size) then Break;
      Put(Result[n - Rep0]);
    end;
  end;
  SetLength(Result, n);
end;

end.
