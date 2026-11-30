<#
.SYNOPSIS
  Adds results to DvdToMkv_results.csv from a converter log, for runs whose rows were never saved
  (for example because the CSV was open in Excel).

.DESCRIPTION
  Reads a DvdToMkv_<date>.log from Documents and appends one row per OK / CHECK / FAILED line to
  DvdToMkv_results.csv, in the same columns the converter uses. Nothing is deleted or changed on the
  NAS. Close Excel (and any program that has the CSV open) first.

  - Films that already have a row in the CSV dated on or after the log's date are skipped, so it is
    safe to run twice.
  - The log does not record the DVD's size, so DvdGB is left empty. The delete helper then skips its
    "MKV is at least 70% of the DVD" check for these rows, and its GB total will be too low.
  - An OK row that was made with the direct VOB method is saved as CHECK, because for those the
    converter had no DVD length to compare against and the file can be cut short. The delete helper
    never touches CHECK rows. Play the end of the film; if it is complete, delete the original by hand.
#>
[CmdletBinding()]
param(
    [string]$Log = ((Get-ChildItem -LiteralPath ([Environment]::GetFolderPath('MyDocuments')) -Filter 'DvdToMkv_*.log' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^DvdToMkv_\d{4}-\d{2}-\d{2}\.log$' } |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName),
    [string]$Results = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'DvdToMkv_results.csv'),
    [string]$SourceRoot = '\\NASDE4EB7\Multimedia\Danes vids',
    [string]$OutputRoot = '\\NASDE4EB7\Multimedia\MKV Movies'
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Log)) { Write-Host "Log not found: $Log" -ForegroundColor Red; exit 1 }
if (-not (Test-Path -LiteralPath $Results)) { Write-Host "Results file not found: $Results" -ForegroundColor Red; exit 1 }

# Make sure the CSV is not open in Excel.
try {
    $fs = [System.IO.File]::Open($Results, 'Open', 'ReadWrite', 'None')
    $fs.Close()
} catch {
    Write-Host 'The results file is open in another program (probably Excel). Close it and run this again.' -ForegroundColor Red
    exit 1
}

if ($Log -notmatch '(\d{4})-(\d{2})-(\d{2})\.log$') { Write-Host 'The log name must end in yyyy-mm-dd.log' -ForegroundColor Red; exit 1 }
$baseDate = Get-Date -Year ([int]$Matches[1]) -Month ([int]$Matches[2]) -Day ([int]$Matches[3]) -Hour 0 -Minute 0 -Second 0

# Films that already have a row on or after the log's date.
$have = @{}
foreach ($r in (Import-Csv -LiteralPath $Results)) {
    $t = [datetime]::MinValue
    if ([datetime]::TryParse($r.Time, [ref]$t) -and $t -ge $baseDate) { $have[$r.Input] = $true }
}

$rows = New-Object System.Collections.ArrayList
$day = $baseDate
$prev = [TimeSpan]::Zero
foreach ($line in (Get-Content -LiteralPath $Log)) {
    if ($line -notmatch '^(\d{2}:\d{2}:\d{2})\s+(OK|CHECK|FAILED)\s+([^\\]+)\\(.+?)\s{2}(.*)$') { continue }
    $time = [TimeSpan]::Parse($Matches[1]); $res = $Matches[2]; $genre = $Matches[3]; $name = $Matches[4]; $rest = $Matches[5]
    if ($time -lt $prev) { $day = $day.AddDays(1) }
    $prev = $time
    $input = Join-Path (Join-Path $SourceRoot $genre) $name
    if ($have.ContainsKey($input)) { continue }

    $detail = ''
    if ($rest -match '\((.*)\)\s*$') { $detail = $Matches[1] }
    $mkvLen = ''; $mkvGB = ''; $aud = ''; $sub = ''; $secs = ''; $dvdLen = ''
    if ($res -ne 'FAILED') {
        if ($detail -match '^([^,]+),') { $mkvLen = $Matches[1] }
        if ($detail -match '([\d.]+) GB') { $mkvGB = $Matches[1] }
        if ($detail -match '(\d+) audio') { $aud = $Matches[1] }
        if ($detail -match '(\d+) subtitle') { $sub = $Matches[1] }
        if ($detail -match 'took (\d+)s') { $secs = $Matches[1] }
        if ($rest -match 'DVD says (.+?)\s{2}') { $dvdLen = $Matches[1] }
        $note = $detail
    } else {
        $note = $rest
    }
    if ($res -eq 'OK' -and $detail -match 'VOB method') {
        $res = 'CHECK'
        $note = $note + ' | VOB method with no DVD length to compare: play the end before deleting the original'
    }
    [void]$rows.Add([pscustomobject]@{
        Time = ($day + $time).ToString('yyyy-MM-dd HH:mm:ss'); Genre = $genre; Name = $name; Result = $res
        Note = $note; DvdGB = ''; MkvGB = $mkvGB; MkvLength = $mkvLen; DvdLength = $dvdLen
        AudioTracks = $aud; SubtitleTracks = $sub; Seconds = $secs
        Input = $input; Output = (Join-Path (Join-Path (Join-Path $OutputRoot $genre) $name) ($name + '.mkv'))
    })
}

if ($rows.Count -eq 0) { Write-Host 'Nothing to add (no matching lines, or they are already in the results file).'; exit 0 }

$rows | Export-Csv -LiteralPath $Results -Append -NoTypeInformation -Encoding UTF8
$g = $rows | Group-Object Result
Write-Host ('Added {0} rows to {1}' -f $rows.Count, $Results) -ForegroundColor Green
foreach ($x in $g) { Write-Host ('  {0,-7} {1}' -f $x.Name, $x.Count) }
Write-Host ''
Write-Host 'OK rows made with the VOB method were saved as CHECK (see the Note column).'
