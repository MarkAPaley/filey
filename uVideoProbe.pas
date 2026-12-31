{ Filey - uVideoProbe.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uVideoProbe

   What is in the video files dropped on the Files tab.

   TVideoProbeCache reads every Matroska and MP4 file itself (uMKVReader,
   uMP4Reader), runs ffprobe on all the others at once (TForm1.
   PrefetchProbes) and keeps each output until ParsePass has used it
   (TForm1.ProbeFile). ProbeLabels turns one output into the labels the
   new name gets: the codec, the resolution, the audio and whether there
   are subtitles (TForm1.GetMKVAttributes writes them to LIST.DBF).

   The form keeps finding the video files, checking that ffprobe is there
   and building its command. Tested in tests/tcVideoProbe.pas.
============================================================================== }

unit uVideoProbe;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uUtils, uRunEx;

type
  // The labels ffprobe's output gives a file's new name. Each is '' when
  // it doesn't apply or the name already has it.
  TProbeLabels = record
    Codec, Height, AudioChan, Subtitles: String;
  end;

  // The ffprobe command for one file.
  TProbeCommandFunc = function(const AFileName: String): TRunExCommand of
    object;

  // ffprobe's output for each of a set of files, or our own readers' in
  // the same form, gathered side by side.
  // Paths are matched exactly (case and all): they are looked up again
  // with the very strings they were added as.
  TVideoProbeCache = class
  private
    FOutputs: TStringArray;
    FPaths: TStringList;
    procedure ReadJob(AIndex: Integer);

  public
    constructor Create;
    // Adds AFileName unless it is there already.
    procedure Add(const AFileName: String);
    function Count: Integer;
    // Reads what it can without ffprobe (ProbeDirectly), and returns how many
    // files are left for Run. Pumps messages while it waits.
    function ReadDirectly(AOnProgress: TParallelProgress = nil): Integer;
    // Runs ACommand's command for every file without an output yet, up to
    // ParallelThreadCount at a time, and waits. Each ffprobe is mostly
    // waiting on the disk and on process start-up (Wine's, for the
    // bundled Windows build on Linux), so a few more than the processor
    // count still helps - but not so many that a spinning disk thrashes
    // between files. If ffprobe hangs, the wait stops after two minutes
    // without a result, and what is missing is simply not in the cache.
    procedure Run(ACommand: TProbeCommandFunc;
      AOnProgress: TParallelProgress = nil);
    // AFileName's output, if it was probed and ffprobe said something.
    // An empty output (ffprobe failed, or the wait stopped first) is a
    // miss, so the caller probes that file again on its own.
    function TryGet(const AFileName: String; out AOutput: String): Boolean;
    destructor Destroy; override;
  end;

// What ffprobe would say of AFileName, cut down to what filey uses, read
// from the file itself if it is Matroska or an MP4 - whatever its name
// says. False means: ask ffprobe. Never raises; can run on any thread.
function ProbeDirectly(const AFileName: String; out AProbe: String): Boolean;
// The labels for ffprobe's -show_format -show_streams output AProbe, given
// the new name so far (ACurrentName), whose labels aren't added twice:
//   Codec      the codec name, upper case; 'x264' for any H.264.
//   Height     the resolution class (VideoResolutionLabel): '1080'.
//   AudioChan  '' for stereo, 'DD5.1' for six channels, else the channel
//              count; 'EAC3' in front for E-AC-3; 'MP3' for MP3.
//   Subtitles  'Subs' for SubRip or other subtitle streams.
function ProbeLabels(const AProbe, ACurrentName: String): TProbeLabels;

implementation

uses
  LazUTF8, StrUtils, uMKVReader, uMP4Reader;

function ProbeDirectly(const AFileName: String; out AProbe: String): Boolean;
begin
  Result := ProbeMKV(AFileName, AProbe) or ProbeMP4(AFileName, AProbe);
end;

function ProbeLabels(const AProbe, ACurrentName: String): TProbeLabels;
begin
  Result.Codec := UTF8UpperCase(ExtractAfterStr('codec_name=', AProbe));
  if UTF8ContainsText(Result.Codec, '264') then Result.Codec := 'x264';
  if UTF8ContainsText(ACurrentName, Result.Codec) then Result.Codec := '';
  // By class, as release names label it: a 1920x960 show is "1080p".
  Result.Height := VideoResolutionLabel(ExtractAfterStr('width=', AProbe),
    ExtractAfterStr('height=', AProbe));
  if UTF8ContainsText(ACurrentName, Result.Height) then Result.Height := '';
  Result.AudioChan := ExtractAfterStr('channels=', AProbe);
  if Result.AudioChan = '2' then Result.AudioChan := '';
  if Result.AudioChan = '6' then Result.AudioChan := 'DD5.1';
  if UTF8ContainsText(AProbe, 'codec_name=eac3') or
    UTF8ContainsText(AProbe, 'E-AC-3,') then
    Result.AudioChan := 'EAC3' + Result.AudioChan;
  if UTF8ContainsText(AProbe, 'codec_name=mp3') then Result.AudioChan := 'MP3';
  if UTF8ContainsText(ACurrentName, Result.AudioChan) then
    Result.AudioChan := '';
  Result.Subtitles := IfThen(UTF8ContainsText(AProbe, '=SubRip ') or
    UTF8ContainsText(AProbe, '=subtitle'), 'Subs', '');
  if UTF8ContainsText(ACurrentName, Result.Subtitles) then
    Result.Subtitles := '';
end;

{ TVideoProbeCache }

constructor TVideoProbeCache.Create;
begin
  inherited Create;
  FPaths := TStringList.Create;
  // Unsorted, so each path's index stays its command's index.
  FPaths.CaseSensitive := True;
end;

procedure TVideoProbeCache.Add(const AFileName: String);
begin
  if FPaths.IndexOf(AFileName) < 0 then FPaths.Add(AFileName);
end;

function TVideoProbeCache.Count: Integer;
begin
  Result := FPaths.Count;
end;

function TVideoProbeCache.ReadDirectly(AOnProgress:
  TParallelProgress): Integer;
var
  s: String;
begin
  SetLength(FOutputs, FPaths.Count);
  RunParallel(FPaths.Count, @ReadJob, ParallelThreadCount, AOnProgress);
  Result := 0;
  for s in FOutputs do if s = '' then Inc(Result);
end;

// One ReadDirectly file, on a worker thread.
procedure TVideoProbeCache.ReadJob(AIndex: Integer);
begin
  if FOutputs[AIndex] = '' then
    ProbeDirectly(FPaths[AIndex], FOutputs[AIndex]);
end;

procedure TVideoProbeCache.Run(ACommand: TProbeCommandFunc;
  AOnProgress: TParallelProgress);
var
  Commands: TRunExCommandArray;
  ExitCodes: TIntegerArray;
  i: Integer;
  Outputs: TStringArray;
  ToRun: TIntegerArray;
begin
  SetLength(FOutputs, FPaths.Count);
  Commands := nil;
  ToRun := nil;
  for i := 0 to FPaths.Count - 1 do if FOutputs[i] = '' then
    begin
      SetLength(ToRun, Length(ToRun) + 1);
      ToRun[High(ToRun)] := i;
      SetLength(Commands, Length(Commands) + 1);
      Commands[High(Commands)] := ACommand(FPaths[i]);
    end;
  if Length(Commands) = 0 then Exit;
  RunExBatchAndWait(Commands, [], Outputs, ExitCodes,
    ParallelThreadCount, True, AOnProgress);
  for i := 0 to High(ToRun) do if i <= High(Outputs) then
      FOutputs[ToRun[i]] := Outputs[i];
end;

function TVideoProbeCache.TryGet(const AFileName: String;
  out AOutput: String): Boolean;
var
  i: Integer;
begin
  AOutput := '';
  i := FPaths.IndexOf(AFileName);
  Result := (i >= 0) and (i <= High(FOutputs)) and (FOutputs[i] <> '');
  if Result then AOutput := FOutputs[i];
end;

destructor TVideoProbeCache.Destroy;
begin
  FPaths.Free;
  inherited Destroy;
end;

end.
