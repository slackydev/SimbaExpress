{
  SimbaExpress - Copyright (c) 2026, Jarl K. Holta
  Licensed under the Apache License, Version 2.0, see LICENSE.

  Runs a script: Express (.xpr) or Pascal (.simba, .pas), with library/simba.xpr
  there without asking. The editor runs scripts in a program of their own, which
  is this one again: what a script does wrong cannot take the editor with it, and
  Stop always stops.
}
unit se.runner;
{$I se.inc}

interface

{ What the program exits with. With Check the script is only compiled }
function RunScript(const FileName: string; Check: Boolean): Int32;
{ The editor, which is a script too }
{ main.xpr is the editor for scripts, flow.xpr that for flowcharts. }
function RunEditor(const Name: string): Int32;

{ library/, ide/ and Express's system/ are found from here }
function HomeDir: string;

implementation

uses
  SysUtils, Classes, xpr.Types, xpr.Tokenizer, xpr.Express, xpr.Errors, se.api, se.mouse
  {$IFDEF WINDOWS}, xpr.libffi{$ENDIF};

const
  Prefix: array[Boolean] of string = (
    'uses simba; ',
    '{$mode lape}uses simba; ');

type
  TOutput = class
    Failed: Boolean;
    IsPascal: Boolean;
    procedure Write_(const Text: string; NewLine: Boolean);
    procedure Error(const Msg: string; const Pos: TDocPos; const Trace: string);
  end;

procedure Send(Handle: THandle; const S: string);
var Done, n: Int64;
begin
  Done := 0;
  while Done < Length(S) do
  begin
    n := FileWrite(Handle, S[Done + 1], Length(S) - Done);
    if n <= 0 then Exit; // nobody reads any more
    Done += n;
  end;
end;

procedure TOutput.Write_(const Text: string; NewLine: Boolean);
begin
  if NewLine then Send(StdOutputHandle, Text + LineEnding)
  else            Send(StdOutputHandle, Text);
end;

{ The first line of the script has the import in front of it: that is not for the
  user. "file:1:30: error" is of column 1 there. }
function WithoutPrefix(const Msg: string; IsPascal: Boolean): string;
var
  Lines: TStringList;
  i, p, q, n, Bar: Int32;
  L: string;
begin
  n := Length(Prefix[IsPascal]);
  Lines := TStringList.Create;
  try
    Lines.Text := Msg;
    i := 0;
    while i < Lines.Count do
    begin
      L := Lines[i];
      p := Pos(':1:', L);
      if p > 0 then
      begin
        q := p + 3;
        while (q <= Length(L)) and (L[q] in ['0'..'9']) do Inc(q);
        if (q > p + 3) and (StrToInt(Copy(L, p + 3, q - p - 3)) > n) then
          Lines[i] := Copy(L, 1, p + 2) + IntToStr(StrToInt(Copy(L, p + 3, q - p - 3)) - n) + Copy(L, q);
      end;
      Bar := Pos(Prefix[IsPascal], L);
      if (Bar > 0) and (Pos('|', L) > 0) then
      begin
        Lines[i] := StringReplace(L, Prefix[IsPascal], '', []);
        if (i + 1 < Lines.Count) and (Pos('|', Lines[i + 1]) > 0) then
        begin
          L := Lines[i + 1];
          Lines[i + 1] := Copy(L, 1, Pos('|', L)) + Copy(L, Pos('|', L) + n + 1);
        end;
      end;
      Inc(i);
    end;
    Result := TrimRight(Lines.Text);
  finally
    Lines.Free;
  end;
end;

procedure TOutput.Error(const Msg: string; const Pos: TDocPos; const Trace: string);
var S: string;
begin
  Failed := True;
  S := Msg;
  if Trace <> '' then S += LineEnding + Trace;
  Send(StdErrorHandle, WithoutPrefix(S, IsPascal) + LineEnding);
end;

function HomeDir: string;
begin
  Result := ExtractFilePath(ExpandFileName(ParamStr(0)));
end;

// What the editor writes to a script it runs, a line each. The script waits while
// its AddOnTerminate functions are called, and then it is stopped.
type
  TCommands = class(TThread)
    Express: TExpress;
    procedure Execute; override;
  end;

procedure TCommands.Execute;
var
  Line: string;
  C: Char;
begin
  Line := '';
  while FileRead(StdInputHandle, C, 1) = 1 do
    if C <> #10 then Line += C
    else
    begin
      case Line of
        'pause':  begin Express.Pause; HoldMouse := True; end;
        'resume': begin HoldMouse := False; Express.Resume; end;
        'stop':
          begin
            Express.Pause;
            StopMove;
            try
              Express.Call('__OnTerminate', []);
            except
            end;
            Express.Stop;
          end;
        else if Copy(Line, 1, 5) = 'word ' then AddEditorWord(Copy(Line, 6));
      end;
      Line := '';
    end;
  Halt(1); // the editor is gone
end;

function ReadFile(const FileName: string): string;
var F: TStringStream;
begin
  F := TStringStream.Create('');
  try
    F.LoadFromFile(FileName);
    Result := F.DataString;
  finally
    F.Free;
  end;
  if Copy(Result, 1, 3) = #$EF#$BB#$BF then Delete(Result, 1, 3);
end;

function FromEditor: Boolean;
var i: Int32;
begin
  for i := 3 to ParamCount do
    if ParamStr(i) = '--editor' then Exit(True);
  Result := False;
end;

// The editor runs what is not saved: the text of the script is in another file then
function TextOf(const FileName: string): string;
var
  i: Int32;
  Name: string;
begin
  Result := FileName;
  // a flowchart is walked by simba/flow.xpr, made by simba/flowrecord.xpr with --record,
  // and with --try=N only the thing that step N looks for is found
  if LowerCase(ExtractFileExt(FileName)) = '.flow' then
  begin
    Name := '''' + StringReplace(ExpandFileName(FileName), '''', '''''', [rfReplaceAll]) + '''';
    for i := 3 to ParamCount do
      if ParamStr(i) = '--record' then Exit('import ''simba/flowrecord.xpr'' as *; RecordFlow(' + Name + ')')
      else if Copy(ParamStr(i), 1, 6) = '--try=' then
        Exit('import ''simba/flow.xpr'' as *; TryStep(' + Name + ', ' + IntToStr(StrToIntDef(Copy(ParamStr(i), 7, MaxInt), 0)) + ')');
    Exit('import ''simba/flow.xpr'' as *; RunFlow(' + Name + ')');
  end;
  for i := 3 to ParamCount do
    if Copy(ParamStr(i), 1, 9) = '--source=' then Result := Copy(ParamStr(i), 10, MaxInt);
  Result := ReadFile(Result);
end;

function CacheDir: string;
begin
  Result := HomeDir + 'cache' + PathDelim;
  if ForceDirectories(Result) and not FileIsReadOnly(Result) then Exit;
  Result := GetAppConfigDir(False) + 'cache' + PathDelim;
  if not ForceDirectories(Result) then Result := '';
end;

function Prepare: TExpress;
begin
  {$IFDEF WINDOWS}
  if not FFILoaded then LoadFFI(HomeDir + 'express\compiler\ffi\bin\win64\', 'libffi.dll');
  {$ENDIF}
  Result := TExpress.Create;
  Result.Context.LibrarySearchPaths.Add(HomeDir + 'library' + PathDelim);
  Result.Context.LibrarySearchPaths.Add(HomeDir + 'ide' + PathDelim);
  Result.Context.LibrarySearchPaths.Add(HomeDir + 'express' + PathDelim);
  Result.Context.LibrarySearchPaths.Add(HomeDir);
  Result.UnitCacheDir := CacheDir;
  AddNatives(Result);
end;

function RunScript(const FileName: string; Check: Boolean): Int32;
const
  Languages: array[Boolean] of EExpressLanguage = (xlExpress, xlPascal);
var
  X: TExpress;
  Output: TOutput;
  Commands: TCommands;
begin
  Result := 1;
  Output := TOutput.Create;
  case LowerCase(ExtractFileExt(FileName)) of
    '.xpr', '.flow': Output.IsPascal := False;
    else Output.IsPascal := True;
  end;
  X := nil;
  try
    try
      X := Prepare;
      X.OnOutput := @Output.Write_;
      X.OnRuntimeError := @Output.Error;
      X.Context.ImplicitUnit := 'simba'; // imported files have the library as well
      X.Compile(Prefix[Output.IsPascal] + TextOf(FileName), FileName, Languages[Output.IsPascal]);
      if not Check then
      begin
        if FromEditor then
        begin
          Commands := TCommands.Create(True);
          Commands.Express := X;
          Commands.Start;
        end;
        X.Run;
        X.Call('__OnTerminate', []);
      end;
      if not Output.Failed then Result := 0;
    except
      on E: Exception do
        if not Output.Failed then Send(StdErrorHandle, WithoutPrefix(E.Message, Output.IsPascal) + LineEnding);
    end;
  finally
    X.Free;
    Output.Free;
  end;
end;

function RunEditor(const Name: string): Int32;
var X: TExpress;
begin
  Result := 1;
  X := nil;
  try
    X := Prepare;
    X.CompileFile(HomeDir + 'ide' + PathDelim + Name);
    X.Run;
    Result := 0;
  except
    on E: Exception do Send(StdErrorHandle, E.Message + LineEnding);
  end;
  X.Free;
end;

end.
