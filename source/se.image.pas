{
  SimbaExpress - Copyright (c) 2026, Jarl K. Holta
  Licensed under the Apache License, Version 2.0, see LICENSE.

  Files, strings and the slower filters of images. What only moves pixels about
  is written in Express, in library/simba.xpr.
}
unit se.image;
{$I se.inc}

{$PACKENUM 1} // as in scripts

interface

uses
  SysUtils, Classes, se.types;

type
  TPicture = record
    Pixels: TPixelArray;
    Width, Height: Int32;
    procedure SetSize(W, H: Int32);
    function View: TBitmapView;
  end;

  EResizeAlgo    = (NEAREST_NEIGHBOUR, BILINEAR, LANCZOS, BOX, HAMMING, BICUBIC);
  EThresholdAlgo = (MEAN, WOLF, GAUSSIAN);

{ Data is what is in such a file }
function LoadPicture(const FileName: string): TPicture;
function PictureFromData(const Data: string): TPicture;
{ A file that is in a .zip }
function ReadZip(const FileName, Entry: string): string;
procedure SavePicture(const View: TBitmapView; const FileName: string);

{ Simba's "IMG:" strings. All of its versions can be read; ToString writes the
  one that is a PNG, which every Simba reads. }
function PictureFromString(const S: string): TPicture;
function PictureToString(const View: TBitmapView): string;

function Resize(const V: TBitmapView; W, H: Int32; Algo: EResizeAlgo): TPicture;
function Rotate(const V: TBitmapView; Radians: Double; Expand, Smooth: Boolean): TPicture;
function Convolute(const V: TBitmapView; const Kernel: TSingleArray; KW, KH: Int32): TPicture;
function Blur(const V: TBitmapView; Radius: Single; Gauss: Boolean): TPicture;
function Threshold(const V: TBitmapView; Algo: EThresholdAlgo; Invert: Boolean; Radius: Int32; C: Single): TPicture;

function DecodeBase64(const S: string): string;
function EncodeBase64(const S: string): string;
function Deflate(const S: string): string;
function Inflate(const S: string): string;

implementation

uses
  Math, FPImage, FPReadPNG, FPWritePNG, FPReadBMP, FPWriteBMP, FPReadJPEG, FPWriteJPEG,
  base64, zstream, zipper, se.lzma, se.color;

procedure TPicture.SetSize(W, H: Int32);
begin
  if (W < 0) or (H < 0) then Fail('An image cannot be %dx%d', [W, H]);
  Width := W;
  Height := H;
  Pixels := nil;
  SetLength(Pixels, W * H);
end;

function TPicture.View: TBitmapView;
begin
  Result.Data := Pointer(Pixels);
  Result.Width := Width;
  Result.Height := Height;
end;

// -- files and strings -----------------------------------------------------------

type
  // FPImage's pictures, over our pixels: no copy in 16 bits a channel
  TView32 = class(TFPCustomImage)
  public
    Data: TPixelArray;
    procedure SetSize(AWidth, AHeight: Integer); override;
  protected
    procedure SetInternalColor(x, y: Integer; const Value: TFPColor); override;
    function GetInternalColor(x, y: Integer): TFPColor; override;
    procedure SetInternalPixel(x, y: Integer; Value: Integer); override;
    function GetInternalPixel(x, y: Integer): Integer; override;
  end;

procedure TView32.SetSize(AWidth, AHeight: Integer);
begin
  SetLength(Data, AWidth * AHeight);
  inherited;
end;

procedure TView32.SetInternalColor(x, y: Integer; const Value: TFPColor);
begin
  Data[y * Width + x] := (Value.Alpha shr 8) shl 24 or (Value.Red shr 8) shl 16 or (Value.Green and $FF00) or Value.Blue shr 8;
end;

function TView32.GetInternalColor(x, y: Integer): TFPColor;
var P: TPixel;
begin
  P := Data[y * Width + x];
  Result.Alpha := (P shr 24) * $101;
  Result.Red   := (P shr 16 and $FF) * $101;
  Result.Green := (P shr 8 and $FF) * $101;
  Result.Blue  := (P and $FF) * $101;
end;

procedure TView32.SetInternalPixel(x, y: Integer; Value: Integer); begin end;
function TView32.GetInternalPixel(x, y: Integer): Integer; begin Result := 0; end;

function ReadPicture(Stream: TStream; Reader: TFPCustomImageReader): TPicture;
var Img: TView32;
begin
  Img := TView32.Create(0, 0);
  try
    Img.LoadFromStream(Stream, Reader);
    Result.Width := Img.Width;
    Result.Height := Img.Height;
    Result.Pixels := Img.Data;
  finally
    Img.Free;
  end;
end;

procedure WritePicture(const View: TBitmapView; Stream: TStream; Writer: TFPCustomImageWriter);
var Img: TView32;
begin
  Img := TView32.Create(View.Width, View.Height);
  try
    if Length(Img.Data) > 0 then Move(View.Data^, Img.Data[0], Length(Img.Data) * SizeOf(TPixel));
    Img.SaveToStream(Stream, Writer);
  finally
    Img.Free;
  end;
end;

function PictureFromData(const Data: string): TPicture;
var
  Stream: TStringStream;
  Reader: TFPCustomImageReader;
begin
  if Copy(Data, 2, 3) = 'PNG' then            Reader := TFPReaderPNG.Create
  else if Copy(Data, 1, 2) = 'BM' then        Reader := TFPReaderBMP.Create
  else if Copy(Data, 1, 2) = #$FF#$D8 then    Reader := TFPReaderJPEG.Create
  else Fail('This is no image: it can be a .png, .bmp or .jpg', []);
  Stream := TStringStream.Create(Data);
  try
    Result := ReadPicture(Stream, Reader);
  finally
    Stream.Free;
    Reader.Free;
  end;
end;

function LoadPicture(const FileName: string): TPicture;
var Stream: TStringStream;
begin
  if not FileExists(FileName) then Fail('There is no file "%s"', [FileName]);
  Stream := TStringStream.Create('');
  try
    Stream.LoadFromFile(FileName);
    Result := PictureFromData(Stream.DataString);
  finally
    Stream.Free;
  end;
end;

type
  // the unzipper gives each file it is asked for as a stream
  TZipEntry = class
    Data: TStringStream;
    procedure Make(Sender: TObject; var Stream: TStream; Item: TFullZipFileEntry);
    procedure Done(Sender: TObject; var Stream: TStream; Item: TFullZipFileEntry);
  end;

procedure TZipEntry.Make(Sender: TObject; var Stream: TStream; Item: TFullZipFileEntry);
begin
  Data := TStringStream.Create('');
  Stream := Data;
end;

procedure TZipEntry.Done(Sender: TObject; var Stream: TStream; Item: TFullZipFileEntry);
begin
  Stream := nil; // stays ours
end;

function ReadZip(const FileName, Entry: string): string;
var
  Zip: TUnZipper;
  E: TZipEntry;
  Names: TStringList;
begin
  if not FileExists(FileName) then Fail('There is no file "%s"', [FileName]);
  Zip := TUnZipper.Create;
  E := TZipEntry.Create;
  Names := TStringList.Create;
  try
    Names.Add(Entry);
    Zip.FileName := FileName;
    Zip.OnCreateStream := @E.Make;
    Zip.OnDoneStream := @E.Done;
    Zip.UnZipFiles(Names);
    if E.Data = nil then Fail('"%s" has no "%s"', [FileName, Entry]);
    Result := E.Data.DataString;
  finally
    Names.Free;
    E.Data.Free;
    E.Free;
    Zip.Free;
  end;
end;

function PNGWriter: TFPCustomImageWriter;
begin
  Result := TFPWriterPNG.Create;
  TFPWriterPNG(Result).WordSized := False;
  TFPWriterPNG(Result).UseAlpha := True;
  TFPWriterPNG(Result).CompressionLevel := clfastest;
end;

procedure SavePicture(const View: TBitmapView; const FileName: string);
var
  Stream: TMemoryStream;
  Writer: TFPCustomImageWriter;
begin
  case LowerCase(ExtractFileExt(FileName)) of
    '.png':          Writer := PNGWriter;
    '.bmp':
      begin
        Writer := TFPWriterBMP.Create;
        TFPWriterBMP(Writer).BitsPerPixel := 32;
      end;
    '.jpg', '.jpeg': Writer := TFPWriterJPEG.Create;
    else Fail('Cannot save "%s": a .png, .bmp or .jpg is what images can be', [FileName]);
  end;
  Stream := TMemoryStream.Create;
  try
    WritePicture(View, Stream, Writer);
    Stream.SaveToFile(FileName);
  finally
    Stream.Free;
    Writer.Free;
  end;
end;

function DecodeBase64(const S: string): string;
begin
  Result := DecodeStringBase64(S);
end;

function EncodeBase64(const S: string): string;
begin
  Result := EncodeStringBase64(S);
end;

function Deflate(const S: string): string;
var
  Dest: TStringStream;
  Z: TCompressionStream;
begin
  Dest := TStringStream.Create('');
  try
    Z := TCompressionStream.Create(clDefault, Dest);
    if S <> '' then Z.WriteBuffer(S[1], Length(S));
    Z.Free;
    Result := Dest.DataString;
  finally
    Dest.Free;
  end;
end;

function Inflate(const S: string): string;
var
  Src: TStringStream;
  Z: TDecompressionStream;
  n, Got: Int32;
begin
  Src := TStringStream.Create(S);
  Z := TDecompressionStream.Create(Src);
  try
    Result := '';
    n := 0;
    repeat
      SetLength(Result, n + 65536);
      Got := Z.Read(Result[n + 1], 65536);
      n += Got;
    until Got = 0;
    SetLength(Result, n);
  finally
    Z.Free;
    Src.Free;
  end;
end;

type
  TStringHeader = packed record
    Version, Width, Height, NameLen: Int32;
  end;

const
  OldNameSize = 129; // version 1 has a string[128] where NameLen is

function PictureFromString(const S: string): TPicture;
var
  Raw, Data: string;
  H: TStringHeader;
  Stream: TStringStream;
  Reader: TFPReaderPNG;
  i, n, x, y, Stride: Int32;
  Colors: array[0..1] of TPixel;
begin
  if Copy(S, 1, 4) <> 'IMG:' then Fail('This is not the string of an image: it starts with "IMG:"', []);
  Raw := DecodeBase64(Copy(S, 5));
  if Length(Raw) < SizeOf(H) then Fail('The string of the image is cut short', []);
  Move(Raw[1], H, SizeOf(H));

  if H.Version = 1 then
  begin
    Stream := TStringStream.Create(Copy(Raw, 12 + OldNameSize + 1));
    Reader := TFPReaderPNG.Create;
    try
      Exit(ReadPicture(Stream, Reader));
    finally
      Reader.Free;
      Stream.Free;
    end;
  end;

  if not (H.Version in [2..4]) then Fail('The image is of a version that is not known: %d', [H.Version]);
  if (H.Width < 0) or (H.Height < 0) or (H.Width > 1 shl 20) or (H.Height > 1 shl 20) or (H.NameLen < 0) then Fail('The string of the image is damaged', []);
  Data := LZMADecode(Copy(Raw, SizeOf(H) + H.NameLen + 1));
  Result.SetSize(H.Width, H.Height);
  n := H.Width * H.Height;
  if H.Version = 4 then
  begin
    // two colours, then a bit for each pixel. Rows start at a byte
    Stride := (H.Width + 7) div 8;
    if Length(Data) < 8 + Stride * H.Height then Fail('The string of the image is cut short', []);
    Move(Data[1], Colors, 8);
    for y := 0 to H.Height - 1 do
      for x := 0 to H.Width - 1 do
        Result.Pixels[y * H.Width + x] := Colors[Ord(Data[9 + y * Stride + x shr 3]) shr (x and 7) and 1];
    Exit;
  end;
  if Length(Data) < n * 4 then Fail('The string of the image is cut short', []);
  if n = 0 then Exit;
  if H.Version = 2 then Move(Data[1], Result.Pixels[0], n * 4)
  else // all of the blue, all of the green ..
    for i := 0 to n - 1 do
      Result.Pixels[i] := Ord(Data[1 + i]) or Ord(Data[1 + i + n]) shl 8 or
                          Ord(Data[1 + i + n * 2]) shl 16 or UInt32(Ord(Data[1 + i + n * 3])) shl 24;
end;

function PictureToString(const View: TBitmapView): string;
var
  Stream: TStringStream;
  Writer: TFPCustomImageWriter;
  Head: string;
  H: TStringHeader;
begin
  Stream := TStringStream.Create('');
  Writer := PNGWriter;
  TFPWriterPNG(Writer).CompressionLevel := clMax;
  try
    WritePicture(View, Stream, Writer);
    H.Version := 1;
    H.Width := View.Width;
    H.Height := View.Height;
    Head := StringOfChar(#0, 12 + OldNameSize);
    Move(H, Head[1], 12);
    Result := 'IMG:' + EncodeBase64(Head + Stream.DataString);
  finally
    Writer.Free;
    Stream.Free;
  end;
end;

// -- filters ---------------------------------------------------------------------

type
  TFour = array[0..3] of Single;

function Unpack(P: TPixel): TFour; inline;
begin
  Result[0] := P and $FF;
  Result[1] := P shr 8 and $FF;
  Result[2] := P shr 16 and $FF;
  Result[3] := P shr 24;
end;

function Pack(const F: TFour): TPixel; inline;
begin
  Result := EnsureRange(Round(F[0]), 0, 255) or EnsureRange(Round(F[1]), 0, 255) shl 8 or
            EnsureRange(Round(F[2]), 0, 255) shl 16 or UInt32(EnsureRange(Round(F[3]), 0, 255)) shl 24;
end;

type
  // for each new column or row: the first old one, and how much of it and of the
  // ones after it goes in
  TWeights = record
    First: TInt32Array;
    W: array of TSingleArray;
  end;

{ One pass over the rows; the result is turned on its side, so that a second one
  is over the columns and turns it back. }
function Pass(const Src: TBitmapView; const Weights: TWeights): TPicture;
var
  OutW: Int32;

  procedure Rows(Lo, Hi, Slot: Int32);
  var
    x, y, i, c: Int32;
    Line: PPixel;
    Sum, F: TFour;
    W: PSingle;
  begin
    for y := Lo to Hi do
      for x := 0 to OutW - 1 do
      begin
        Line := Src.Row(y) + Weights.First[x];
        W := @Weights.W[x][0];
        Sum := Default(TFour);
        for i := 0 to High(Weights.W[x]) do
        begin
          F := Unpack(Line[i]);
          for c := 0 to 3 do Sum[c] += F[c] * W[i];
        end;
        Result.Pixels[x * Src.Height + y] := Pack(Sum);
      end;
  end;

begin
  OutW := Length(Weights.First);
  Result.SetSize(Src.Height, OutW);
  ParallelFor(0, Src.Height - 1, 16, @Rows);
end;

function Kernel(Algo: EResizeAlgo; X: Double): Double;
  function Sinc(X: Double): Double;
  begin
    if X = 0 then Result := 1 else Result := Sin(Pi * X) / (Pi * X);
  end;
begin
  X := Abs(X);
  Result := 0;
  case Algo of
    EResizeAlgo.BOX:      if X <= 0.5 then Result := 1;
    EResizeAlgo.BILINEAR: if X < 1 then Result := 1 - X;
    EResizeAlgo.HAMMING:  if X < 1 then Result := Sinc(X) * (0.54 + 0.46 * Cos(Pi * X));
    EResizeAlgo.LANCZOS:  if X < 3 then Result := Sinc(X) * Sinc(X / 3);
    EResizeAlgo.BICUBIC: // Keys, a = -0.5
      if X < 1 then      Result := (1.5 * X - 2.5) * X * X + 1
      else if X < 2 then Result := ((-0.5 * X + 2.5) * X - 4) * X + 2;
  end;
end;

function ResizeWeights(Old, New_: Int32; Algo: EResizeAlgo): TWeights;
const
  Reach: array[EResizeAlgo] of Double = (0, 1, 3, 0.5, 1, 2);
var
  Scale, Wide, Middle, Sum: Double;
  i, k, Lo, Hi: Int32;
begin
  Scale := Old / New_;
  Wide := Max(1.0, Scale); // smaller: all of the old pixels have a part in it
  SetLength(Result.First, New_);
  SetLength(Result.W, New_);
  for i := 0 to New_ - 1 do
  begin
    Middle := (i + 0.5) * Scale;
    Lo := Max(0, Round(Middle - Reach[Algo] * Wide));
    Hi := Min(Old, Round(Middle + Reach[Algo] * Wide)) - 1;
    if Hi < Lo then
    begin
      Lo := EnsureRange(Trunc(Middle), 0, Old - 1);
      Hi := Lo;
    end;
    Result.First[i] := Lo;
    SetLength(Result.W[i], Hi - Lo + 1);
    Sum := 0;
    for k := Lo to Hi do
    begin
      Result.W[i][k - Lo] := Kernel(Algo, (k + 0.5 - Middle) / Wide);
      Sum += Result.W[i][k - Lo];
    end;
    if Sum = 0 then
    begin
      Result.W[i][0] := 1;
      Sum := 1;
    end;
    for k := 0 to High(Result.W[i]) do Result.W[i][k] /= Sum;
  end;
end;

function Resize(const V: TBitmapView; W, H: Int32; Algo: EResizeAlgo): TPicture;
var
  x, y: Int32;
begin
  if (W <= 0) or (H <= 0) or (V.Width * V.Height = 0) then
  begin
    Result.SetSize(Max(0, W), Max(0, H));
    Exit;
  end;
  if Algo = EResizeAlgo.NEAREST_NEIGHBOUR then
  begin
    Result.SetSize(W, H);
    for y := 0 to H - 1 do
      for x := 0 to W - 1 do
        Result.Pixels[y * W + x] := V.Row(Int64(y) * V.Height div H)[Int64(x) * V.Width div W];
    Exit;
  end;
  Result := Pass(V, ResizeWeights(V.Width, W, Algo));
  Result := Pass(Result.View, ResizeWeights(V.Height, H, Algo));
end;

function BlurWeights(Size: Int32; Radius: Single; Gauss: Boolean): TWeights;
var
  i, k, R, Lo, Hi: Int32;
  Sum: Double;
begin
  SetLength(Result.First, Size);
  SetLength(Result.W, Size);
  if Gauss then R := Ceil(Radius * 3) else R := Round(Radius);
  for i := 0 to Size - 1 do
  begin
    Lo := Max(0, i - R);
    Hi := Min(Size - 1, i + R);
    Result.First[i] := Lo;
    SetLength(Result.W[i], Hi - Lo + 1);
    Sum := 0;
    for k := Lo to Hi do
    begin
      if Gauss then Result.W[i][k - Lo] := Exp(-Sqr(k - i) / (2 * Sqr(Radius)))
      else          Result.W[i][k - Lo] := 1;
      Sum += Result.W[i][k - Lo];
    end;
    for k := 0 to High(Result.W[i]) do Result.W[i][k] /= Sum;
  end;
end;

function Blur(const V: TBitmapView; Radius: Single; Gauss: Boolean): TPicture;
begin
  if (Radius <= 0) or (V.Width * V.Height = 0) then
  begin
    Result.SetSize(V.Width, V.Height);
    if Length(Result.Pixels) > 0 then Move(V.Data^, Result.Pixels[0], Length(Result.Pixels) * 4);
    Exit;
  end;
  Result := Pass(V, BlurWeights(V.Width, Radius, Gauss));
  Result := Pass(Result.View, BlurWeights(V.Height, Radius, Gauss));
end;

function Rotate(const V: TBitmapView; Radians: Double; Expand, Smooth: Boolean): TPicture;
var
  S, C, CX, CY, OX, OY, SX, SY, FX, FY: Double;
  W, H, x, y, ix, iy, k: Int32;
  A, B: TFour;

  function At(px, py: Int32): TFour;
  begin
    if (px < 0) or (py < 0) or (px >= V.Width) or (py >= V.Height) then Result := Default(TFour)
    else Result := Unpack(V.Row(py)[px]);
  end;

  function Mix(const A, B: TFour; T: Double): TFour;
  var k: Int32;
  begin
    for k := 0 to 3 do Result[k] := A[k] + (B[k] - A[k]) * T;
  end;

begin
  SinCos(Radians, S, C);
  W := V.Width; H := V.Height;
  if Expand then
  begin
    W := Ceil(Abs(V.Width * C) + Abs(V.Height * S) - 1e-6);
    H := Ceil(Abs(V.Width * S) + Abs(V.Height * C) - 1e-6);
  end;
  Result.SetSize(W, H);
  CX := (V.Width - 1) / 2; CY := (V.Height - 1) / 2;
  OX := (W - 1) / 2;       OY := (H - 1) / 2;
  for y := 0 to H - 1 do
    for x := 0 to W - 1 do
    begin
      SX := CX + (x - OX) * C + (y - OY) * S;
      SY := CY - (x - OX) * S + (y - OY) * C;
      if not Smooth then
      begin
        ix := Round(SX); iy := Round(SY);
        if (ix >= 0) and (iy >= 0) and (ix < V.Width) and (iy < V.Height) then
          Result.Pixels[y * W + x] := V.Row(iy)[ix];
        Continue;
      end;
      ix := Floor(SX); iy := Floor(SY);
      if (ix < -1) or (iy < -1) or (ix >= V.Width) or (iy >= V.Height) then Continue;
      FX := SX - ix; FY := SY - iy;
      A := Mix(At(ix, iy), At(ix + 1, iy), FX);
      B := Mix(At(ix, iy + 1), At(ix + 1, iy + 1), FX);
      A := Mix(A, B, FY);
      if A[3] > 0 then // at an edge: the colour of the pixel, with less of it
        for k := 0 to 2 do A[k] := A[k] * 255 / Max(A[3], 1);
      Result.Pixels[y * W + x] := Pack(A);
    end;
end;

function Convolute(const V: TBitmapView; const Kernel: TSingleArray; KW, KH: Int32): TPicture;
  procedure Rows(Lo, Hi, Slot: Int32);
  var
    x, y, i, j, c: Int32;
    Sum, F: TFour;
    P: PPixel;
    K: Single;
  begin
    for y := Lo to Hi do
      for x := 0 to V.Width - 1 do
      begin
        Sum := Default(TFour);
        for j := 0 to KH - 1 do
        begin
          P := V.Row(EnsureRange(y + j - KH div 2, 0, V.Height - 1));
          for i := 0 to KW - 1 do
          begin
            F := Unpack(P[EnsureRange(x + i - KW div 2, 0, V.Width - 1)]);
            K := Kernel[j * KW + i];
            for c := 0 to 2 do Sum[c] += F[c] * K;
          end;
        end;
        Sum[3] := V.Row(y)[x] shr 24;
        Result.Pixels[y * V.Width + x] := Pack(Sum);
      end;
  end;
begin
  if Length(Kernel) < KW * KH then Fail('The matrix is not %dx%d', [KW, KH]);
  Result.SetSize(V.Width, V.Height);
  ParallelFor(0, V.Height - 1, 16, @Rows);
end;

function Threshold(const V: TBitmapView; Algo: EThresholdAlgo; Invert: Boolean; Radius: Int32; C: Single): TPicture;
var
  Gray, Sums, Squares: TDoubleArray; // Sums: one wider and higher
  W, H, x, y, i: Int32;
  Limit, G, Mean, Dev, MaxDev, Darkest: Double;
  Smooth: TPicture;
  Devs, Means: TDoubleArray;
  Yes: Boolean;

  // the mean of the box around x, y, of what there is of it
  function Around(const Table: TDoubleArray; x, y, R: Int32): Double;
  var X1, Y1, X2, Y2: Int32;
  begin
    X1 := Max(0, x - R); X2 := Min(W, x + R + 1);
    Y1 := Max(0, y - R) * (W + 1); Y2 := Min(H, y + R + 1) * (W + 1);
    Result := (Table[Y2 + X2] - Table[Y1 + X2] - Table[Y2 + X1] + Table[Y1 + X1]) / (Int64(X2 - X1) * ((Y2 - Y1) div (W + 1)));
  end;

begin
  if Radius < 1 then Fail('The radius of a threshold is 1 at least', []);
  W := V.Width; H := V.Height;
  Result.SetSize(W, H);
  if W * H = 0 then Exit;
  SetLength(Gray, W * H);
  for i := 0 to W * H - 1 do Gray[i] := ColorToGray(ToColor(V.Data[i]));
  SetLength(Sums, (W + 1) * (H + 1));
  SetLength(Squares, Length(Sums));
  for y := 0 to H - 1 do
    for x := 0 to W - 1 do
    begin
      i := (y + 1) * (W + 1) + x + 1;
      G := Gray[y * W + x];
      Sums[i] := G + Sums[i - 1] + Sums[i - W - 1] - Sums[i - W - 2];
      Squares[i] := G * G + Squares[i - 1] + Squares[i - W - 1] - Squares[i - W - 2];
    end;

  MaxDev := 0; Darkest := 255;
  if Algo = EThresholdAlgo.WOLF then
  begin
    SetLength(Devs, W * H);
    SetLength(Means, W * H);
    for y := 0 to H - 1 do
      for x := 0 to W - 1 do
      begin
        i := y * W + x;
        Means[i] := Around(Sums, x, y, Radius);
        Devs[i] := Sqrt(Max(0, Around(Squares, x, y, Radius) - Sqr(Means[i])));
        MaxDev := Max(MaxDev, Devs[i]);
        Darkest := Min(Darkest, Gray[i]);
      end;
    if MaxDev = 0 then MaxDev := 1;
  end;
  if Algo = EThresholdAlgo.GAUSSIAN then
  begin
    Smooth.SetSize(W, H);
    for i := 0 to W * H - 1 do Smooth.Pixels[i] := Round(Gray[i]);
    Smooth := Blur(Smooth.View, 0.3 * Radius + 0.5, True); // the window is of 2r + 1
  end;

  for y := 0 to H - 1 do
    for x := 0 to W - 1 do
    begin
      i := y * W + x;
      G := Gray[i];
      case Algo of
        EThresholdAlgo.WOLF:
          begin
            Mean := Means[i]; Dev := Devs[i];
            Limit := Mean - C * (1 - Dev / MaxDev) * (Mean - Darkest);
          end;
        EThresholdAlgo.GAUSSIAN:
          Limit := (Smooth.Pixels[i] and $FF) - C;
        else
          begin
            G := Around(Sums, x, y, 1); // a little of its neighbours, against noise
            Limit := Around(Sums, x, y, Radius) - C;
          end;
      end;
      if Invert then Yes := G <= Limit else Yes := G >= Limit;
      if Yes then Result.Pixels[i] := $FFFFFFFF else Result.Pixels[i] := $FF000000;
    end;
end;

end.
