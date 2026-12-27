{
  SimbaExpress - Copyright (c) 2026, Jarl K. Holta
  Licensed under the Apache License, Version 2.0, see LICENSE.

  Other programs: what they write is read from here and they can be written to. The
  editor runs scripts with it.
}
unit se.process;
{$I se.inc}

interface

uses
  SysUtils, Classes, Process;

type
  TStringList_ = array of string;

const
  StillRunning = Low(Int32);

function StartProcess(const FileName: string; const Args: TStringList_; const Folder: string): TProcess;
{ What it wrote since the last time, without waiting }
function ReadProcess(P: TProcess): string;
procedure WriteProcess(P: TProcess; const S: string);
{ What it exited with, or StillRunning }
function ProcessResult(P: TProcess): Int32;

implementation

function StartProcess(const FileName: string; const Args: TStringList_; const Folder: string): TProcess;
var S: string;
begin
  Result := TProcess.Create(nil);
  try
    Result.Executable := FileName;
    if (ExtractFilePath(FileName) = '') and not FileExists(FileName) then
      Result.Executable := ExeSearch(FileName {$IFDEF WINDOWS}+ '.exe'{$ENDIF}, GetEnvironmentVariable('PATH'));
    for S in Args do Result.Parameters.Add(S);
    Result.CurrentDirectory := Folder;
    Result.Options := [poUsePipes, poStderrToOutPut, poNoConsole];
    Result.Execute;
  except
    Result.Free;
    raise;
  end;
end;

function ReadProcess(P: TProcess): string;
var n: Int32;
begin
  Result := '';
  n := P.Output.NumBytesAvailable;
  if n <= 0 then Exit;
  SetLength(Result, n);
  SetLength(Result, P.Output.Read(Result[1], n));
end;

procedure WriteProcess(P: TProcess; const S: string);
begin
  if (S <> '') and P.Running then P.Input.Write(S[1], Length(S));
end;

function ProcessResult(P: TProcess): Int32;
begin
  if P.Running then Result := StillRunning
  else              Result := P.ExitCode;
end;

end.
