<#
.SYNOPSIS
  Re-encodes DVD folders to MKV with HandBrake. Drag DVD folders (each containing VIDEO_TS), or a collection
  folder that has DVD folders inside it, onto Encode-DroppedDvds.bat.

.DESCRIPTION
  For DVDs that copy-mode tools (the converter, MakeMKV) cannot handle because of bad timestamps. HandBrake
  re-encodes the video, which rebuilds the timing. Same settings as the HandBrake window test:
  preset "HQ 576p25 Surround", MKV, main feature only, English subtitles kept as a switchable track (never burned in).

  - A dragged folder without VIDEO_TS is searched for DVD folders inside it (so a whole collection can be dragged).
  - A film that already has an MKV at its place under MKV Movies is skipped before encoding, so dragging a
    collection only encodes the films that are missing.
  - Each result is saved in F:\StarWars-out first, its length is checked, and if it is at least 60 minutes long a
    copy is put on the NAS at the matching place under MKV Movies (never overwriting anything).
  - The original DVD folders are only read.
#>
[CmdletBinding(PositionalBinding = $false)]
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Folders,
    [string]$OutDir = 'F:\StarWars-out',
    [string]$Preset = 'HQ 576p25 Surround',
    [int]$MinMinutes = 60
)

$ErrorActionPreference = 'Stop'

# Source share -> matching MKV folder, in both the UNC and the mapped-drive spelling.
$roots = @(
    @{ Src = '\\NASDE4EB7\Multimedia\Danes vids'; Out = '\\NASDE4EB7\Multimedia\MKV Movies' },
    @{ Src = 'Z:\Danes vids'; Out = 'Z:\MKV Movies' }
)

$hb = @(
    (Join-Path $PSScriptRoot 'HandBrakeCLI.exe'),
    (Join-Path $env:ProgramFiles 'HandBrake\HandBrakeCLI.exe'),
    (Join-Path ${env:ProgramFiles(x86)} 'HandBrake\HandBrakeCLI.exe'),
    (Join-Path $env:USERPROFILE 'Downloads\HandBrakeCLI.exe')
) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
if (-not $hb) {
    $cmd = Get-Command HandBrakeCLI -ErrorAction SilentlyContinue
    if ($cmd) { $hb = $cmd.Source }
}
if (-not $hb) {
    Write-Host 'HandBrakeCLI.exe was not found.' -ForegroundColor Red
    Write-Host 'It is a separate download from the HandBrake window: get "Command Line Version" from https://handbrake.fr/downloads2.php,'
    Write-Host 'unzip it and put HandBrakeCLI.exe in this folder (next to this script), then drag the folders on again.'
    exit 1
}
$ffprobe = Get-Command ffprobe -ErrorAction SilentlyContinue

if (-not $Folders -or $Folders.Count -eq 0) {
    Write-Host 'Drag one or more DVD folders onto Encode-DroppedDvds.bat.' -ForegroundColor Yellow
    exit 1
}
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

function Get-NasDestination([string]$folder, [string]$name) {
    foreach ($r in $roots) {
        $s = $r.Src.TrimEnd('\')
        if ($folder.StartsWith($s + '\', [StringComparison]::OrdinalIgnoreCase)) {
            $rel = $folder.Substring($s.Length).TrimStart('\')
            return (Join-Path (Join-Path $r.Out $rel) ($name + '.mkv'))
        }
    }
    return $null
}

# Work out the list of DVD folders from what was dragged.
$dvds = New-Object System.Collections.ArrayList
foreach ($f in $Folders) {
    $folder = $f.Trim().Trim('"').TrimEnd('\')
    if (-not $folder) { continue }
    if ((Split-Path $folder -Leaf) -ieq 'VIDEO_TS') { $folder = Split-Path $folder -Parent }
    if (-not (Test-Path -LiteralPath $folder -PathType Container)) {
        Write-Host ('Not a folder, ignored: {0}' -f $folder) -ForegroundColor Yellow
        continue
    }
    if (Test-Path -LiteralPath (Join-Path $folder 'VIDEO_TS')) {
        [void]$dvds.Add($folder)
    } else {
        $found = @(Get-ChildItem -LiteralPath $folder -Recurse -Directory -Filter 'VIDEO_TS' -ErrorAction SilentlyContinue |
                   ForEach-Object { $_.Parent.FullName } | Sort-Object -Unique)
        if ($found.Count -eq 0) { Write-Host ('No DVD (VIDEO_TS) found in: {0}' -f $folder) -ForegroundColor Yellow }
        foreach ($d in $found) { [void]$dvds.Add($d) }
    }
}
if ($dvds.Count -eq 0) { Write-Host 'Nothing to do.' -ForegroundColor Yellow; exit 0 }

$summary = New-Object System.Collections.ArrayList
$i = 0
foreach ($folder in $dvds) {
    $i++
    $name = Split-Path $folder -Leaf
    Write-Host ''
    Write-Host ('[{0}/{1}] {2}' -f $i, $dvds.Count, $name) -ForegroundColor Cyan
    $rec = [ordered]@{ Film = $name; Result = ''; Length = ''; SizeGB = ''; Note = '' }
    $dest = Get-NasDestination $folder $name

    if ($dest -and (Test-Path -LiteralPath $dest)) {
        $rec.Result = 'SKIPPED'; $rec.Note = 'already has an MKV on the NAS'
        Write-Host '  already has an MKV in MKV Movies, skipping.' -ForegroundColor DarkGray
        [void]$summary.Add([pscustomobject]$rec); continue
    }
    $out = Join-Path $OutDir ($name + '.mkv')
    if (Test-Path -LiteralPath $out) {
        $rec.Result = 'SKIPPED'; $rec.Note = 'already in ' + $OutDir + ' (delete it there to redo it)'
        Write-Host ('  already in {0}, skipping.' -f $OutDir) -ForegroundColor Yellow
        [void]$summary.Add([pscustomobject]$rec); continue
    }
    $drive = (Get-Item -LiteralPath $OutDir).PSDrive
    if ($drive -and $drive.Free -lt 8GB) {
        $rec.Result = 'STOPPED'; $rec.Note = 'less than 8 GB free on ' + $drive.Name + ':'
        Write-Host ('  Less than 8 GB free on {0}:. Stopping.' -f $drive.Name) -ForegroundColor Red
        [void]$summary.Add([pscustomobject]$rec); break
    }

    $hbArgs = @('-i', $folder, '-o', $out, '--preset', $Preset, '--main-feature', '-f', 'av_mkv',
                '--subtitle-lang-list', 'eng', '--first-subtitle', '--subtitle-burned=none')
    & $hb @hbArgs
    $code = $LASTEXITCODE
    if ($code -ne 0 -or -not (Test-Path -LiteralPath $out) -or (Get-Item -LiteralPath $out).Length -lt 300MB) {
        $rec.Result = 'FAILED'; $rec.Note = ('HandBrake exit code {0}, or the file is missing or too small' -f $code)
        Write-Host '  FAILED' -ForegroundColor Red
        [void]$summary.Add([pscustomobject]$rec); continue
    }
    $gb = (Get-Item -LiteralPath $out).Length / 1GB
    $rec.SizeGB = [math]::Round($gb, 2)
    $minutes = $null
    if ($ffprobe) {
        $d = (& $ffprobe.Source -v error -show_entries format=duration -of default=nw=1:nk=1 $out | Select-Object -First 1)
        $sec = 0.0
        if ($d -and [double]::TryParse($d.Trim(), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$sec)) {
            $minutes = $sec / 60.0
            $rec.Length = ('{0}h {1:00}m' -f [int][math]::Floor($minutes / 60), [int][math]::Floor($minutes % 60))
        }
    }
    $rec.Result = 'ENCODED'
    Write-Host ('  Encoded: {0} {1:N2} GB -> {2}' -f $rec.Length, $gb, $out) -ForegroundColor Green

    if ($null -ne $minutes -and $minutes -lt $MinMinutes) {
        $rec.Result = 'CHECK'; $rec.Note = ('only {0}, not copied to the NAS' -f $rec.Length)
        Write-Host ('  Only {0} long: NOT copied to the NAS. Check it.' -f $rec.Length) -ForegroundColor Yellow
    } elseif ($dest) {
        try {
            New-Item -ItemType Directory -Path (Split-Path $dest -Parent) -Force | Out-Null
            Copy-Item -LiteralPath $out -Destination $dest
            if ((Get-Item -LiteralPath $dest).Length -ne (Get-Item -LiteralPath $out).Length) { throw 'the copy is a different size' }
            $rec.Result = 'ENCODED + COPIED'; $rec.Note = $dest
            Write-Host ('  Copied to the NAS: {0}' -f $dest) -ForegroundColor Green
        } catch {
            $rec.Note = 'copy to the NAS failed: ' + $_.Exception.Message
            Write-Host ('  COPY TO NAS FAILED: {0}' -f $_.Exception.Message) -ForegroundColor Red
        }
    } else {
        $rec.Note = 'not from the movies share, so left in ' + $OutDir
    }
    [void]$summary.Add([pscustomobject]$rec)
}

Write-Host ''
Write-Host 'Summary:' -ForegroundColor Green
$summary | Format-Table Film, Result, Length, SizeGB, Note -AutoSize | Out-String -Width 220 | Write-Host
Write-Host 'Play each new file in VLC (start, middle, last 10 minutes, audio, subtitles) before deleting any original.'
