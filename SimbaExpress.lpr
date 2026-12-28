{
  SimbaExpress - Copyright (c) 2026, Jarl K. Holta
  Licensed under the Apache License, Version 2.0, see LICENSE.

    SimbaExpress [files]                              the editor
    SimbaExpress --flow [file]                        the editor for flowcharts
    SimbaExpress --run script [--target=N] [args]     runs a script, or a flowchart
    SimbaExpress --check script                       only compiles it
}
program SimbaExpress;

{$mode objfpc}{$H+}
{$IFDEF WINDOWS}{$APPTYPE CONSOLE}{$ENDIF}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  {$IFDEF WINDOWS}
  Windows,
  {$ENDIF}
  SysUtils, xpr.MainThread, se.runner;

begin
  FormatSettings.DecimalSeparator := '.';
  FormatSettings.ThousandSeparator := ',';
  {$IFDEF WINDOWS}
  SetConsoleOutputCP(CP_UTF8);
  {$ENDIF}
  if (ParamCount >= 2) and (ParamStr(1) = '--run') then        ExitCode := RunScript(ParamStr(2), False)
  else if (ParamCount >= 2) and (ParamStr(1) = '--check') then ExitCode := RunScript(ParamStr(2), True)
  else
  begin
    {$IFDEF WINDOWS}
    FreeConsole; // of its own; the editor has windows
    {$ENDIF}
    if ParamStr(1) = '--flow' then ExitCode := RunEditor('flow.xpr')
    else                           ExitCode := RunEditor('main.xpr');
  end;
end.
