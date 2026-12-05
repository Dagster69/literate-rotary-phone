<#
.SYNOPSIS
  Checks the MKVs of films marked CHECK in DvdToMkv_results.csv: length, audio languages, and whether
  the picture and sound decode cleanly at the start, middle, three-quarter point and the last 4 minutes.

.DESCRIPTION
  Read-only. Needs ffmpeg and ffprobe (installed with FFmpeg). For each film whose latest result is CHECK
  it finds the MKV, then reports a verdict:

    NO MKV                the MKV is not there (for example you deleted it)
    DECODE ERRORS         ffmpeg reported errors in one of the sample spots: the file is damaged
    SHORT vs DVD          the MKV is under 85% of the DVD's own length (likely cut short)
    LONGER than DVD       the MKV is over 115% of the DVD's length (extras, or a wrong DVD length)
    DVD LENGTH UNKNOWN    the DVD gave no usable length, so only YOU can judge it: compare MkvLength with
                          the film's real running time
    LOOKS OK              lengths agree and the samples decode cleanly

  A clean decode does NOT prove the whole film is there, it only shows the file is not damaged at those spots.
  Results are shown on screen and saved as MkvCheck_results.csv in Documents.
#>
[CmdletBinding()]
param(
    [string]$Results = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'DvdToMkv_results.csv'),
    [string]$MkvRoot = '\\NASDE4EB7\Multimedia\MKV Movies',
    [string]$OutCsv = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'MkvCheck_results.csv'),
    [string[]]$Only = @()
)

$ErrorActionPreference = 'Stop'

foreach ($tool in 'ffprobe', 'ffmpeg') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        Write-Host "$tool was not found. Install FFmpeg (winget install Gyan.FFmpeg) and try again." -ForegroundColor Red
        exit 1
    }
}
if (-not (Test-Path -LiteralPath $Results)) { Write-Host "Results file not found: $Results" -ForegroundColor Red; exit 1 }

function Invoke-Native([string]$exe, [string[]]$arguments) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = ($arguments | ForEach-Object { '"' + ($_ -replace '"', '\"') + '"' }) -join ' '
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $errTask = $p.StandardError.ReadToEndAsync()
    $out = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit()
    [pscustomobject]@{ Code = $p.ExitCode; Out = $out; Err = $errTask.Result }
}

function ConvertTo-Minutes([string]$s) {
    if ([string]::IsNullOrWhiteSpace($s)) { return $null }
    $h = 0; $m = 0; $sec = 0
    if ($s -match '(\d+)h') { $h = [int]$Matches[1] }
    if ($s -match '(\d+)m') { $m = [int]$Matches[1] }
    if ($s -match '(\d+)s') { $sec = [int]$Matches[1] }
    return ($h * 60 + $m + $sec / 60.0)
}

function Format-Minutes([double]$min) {
    $t = [TimeSpan]::FromMinutes($min)
    return ('{0}h {1:00}m' -f [int][math]::Floor($t.TotalHours), $t.Minutes)
}

# Latest row per film, preferring rows written by the converter (they have DvdGB and the true folder path).
$best = @{}
foreach ($r in (Import-Csv -LiteralPath $Results)) {
    $k = ($r.Genre + '|' + $r.Name).ToLowerInvariant()
    if (-not $best.ContainsKey($k)) { $best[$k] = $r; continue }
    if ($r.DvdGB -ne '' -or $best[$k].DvdGB -eq '') { $best[$k] = $r }
}
$films = @($best.Values | Where-Object { $_.Result -eq 'CHECK' } | Sort-Object Genre, Name)
if ($Only.Count -gt 0) { $films = @($films | Where-Object { $n = $_.Name; $Only | Where-Object { $n -like "*$_*" } }) }
Write-Host ('{0} films to check.' -f $films.Count)
Write-Host ''

$out = New-Object System.Collections.ArrayList
$i = 0
foreach ($f in $films) {
    $i++
    Write-Progress -Activity 'Checking MKVs' -Status ('{0} of {1}: {2}' -f $i, $films.Count, $f.Name) -PercentComplete ([int](100 * $i / $films.Count))
    $path = $f.Output
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        $found = $null
        $genreDir = Join-Path $MkvRoot $f.Genre
        if (Test-Path -LiteralPath $genreDir) {
            $found = Get-ChildItem -LiteralPath $genreDir -Recurse -Filter ($f.Name + '.mkv') -ErrorAction SilentlyContinue | Select-Object -First 1
        }
        $path = if ($found) { $found.FullName } else { $null }
    }
    $rec = [ordered]@{ Genre = $f.Genre; Name = $f.Name; MkvLength = ''; DvdLength = $f.DvdLength; Audio = ''; Verdict = ''; Detail = ''; Path = $path }
    if (-not $path) {
        $rec.Verdict = 'NO MKV'
        [void]$out.Add([pscustomobject]$rec); continue
    }
    try {
        $pr = Invoke-Native 'ffprobe' @('-v', 'error', '-show_entries', 'format=duration:stream=index,codec_type:stream_tags=language', '-of', 'json', $path)
        $j = $pr.Out | ConvertFrom-Json
        $dur = [double]$j.format.duration
        $rec.MkvLength = Format-Minutes ($dur / 60.0)
        $langs = @($j.streams | Where-Object { $_.codec_type -eq 'audio' } | ForEach-Object { if ($_.tags.language) { $_.tags.language } else { '?' } })
        $rec.Audio = ($langs -join ',')

        $problems = New-Object System.Collections.ArrayList
        $spots = @(@('start', 30), @('middle', $dur * 0.5), @('three-quarters', $dur * 0.75), @('end', [math]::Max(0, $dur - 240)))
        foreach ($s in $spots) {
            $len = if ($s[0] -eq 'end') { 235 } else { 20 }
            $dr = Invoke-Native 'ffmpeg' @('-v', 'error', '-ss', ([string][int]$s[1]), '-t', ([string]$len), '-i', $path, '-map', '0:v:0', '-map', '0:a:0?', '-f', 'null', '-')
            if ($dr.Code -ne 0 -or $dr.Err.Trim().Length -gt 0) {
                $first = ($dr.Err -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1)
                [void]$problems.Add(('{0}: {1}' -f $s[0], $first))
            }
        }
        $mkvMin = $dur / 60.0
        $dvdMin = ConvertTo-Minutes $f.DvdLength
        if ($problems.Count -gt 0) {
            $rec.Verdict = 'DECODE ERRORS'; $rec.Detail = ($problems -join ' | ')
        } elseif ($null -eq $dvdMin -or $dvdMin -lt 20) {
            $rec.Verdict = 'DVD LENGTH UNKNOWN'; $rec.Detail = 'compare MkvLength with the real running time'
        } elseif ($mkvMin -lt 0.85 * $dvdMin) {
            $rec.Verdict = 'SHORT vs DVD'; $rec.Detail = ('MKV is {0:N0}% of the DVD length' -f (100 * $mkvMin / $dvdMin))
        } elseif ($mkvMin -gt 1.15 * $dvdMin) {
            $rec.Verdict = 'LONGER than DVD'; $rec.Detail = ('MKV is {0:N0}% of the DVD length' -f (100 * $mkvMin / $dvdMin))
        } else {
            $rec.Verdict = 'LOOKS OK'
        }
    } catch {
        $rec.Verdict = 'COULD NOT CHECK'; $rec.Detail = $_.Exception.Message
    }
    [void]$out.Add([pscustomobject]$rec)
}
Write-Progress -Activity 'Checking MKVs' -Completed

$out | Export-Csv -LiteralPath $OutCsv -NoTypeInformation -Encoding UTF8
Write-Host ''
$out | Format-Table Genre, Name, MkvLength, DvdLength, Audio, Verdict -AutoSize | Out-String -Width 200 | Write-Host
Write-Host 'Summary:'
$out | Group-Object Verdict | Sort-Object Name | ForEach-Object { Write-Host ('  {0,-20} {1}' -f $_.Name, $_.Count) }
Write-Host ''
Write-Host "Saved: $OutCsv"
