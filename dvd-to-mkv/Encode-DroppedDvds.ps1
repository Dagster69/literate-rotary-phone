<#
.SYNOPSIS
  Re-encodes DVD folders to MKV with HandBrake. Drag one or more DVD folders (each containing VIDEO_TS)
  onto Encode-DroppedDvds.bat.

.DESCRIPTION
  For DVDs that copy-mode tools (the converter, MakeMKV) cannot handle because of bad timestamps. HandBrake
  re-encodes the video, which rebuilds the timing. Same settings as the HandBrake window test:
  preset "HQ 576p25 Surround", MKV, main feature only, English subtitles kept as a switchable track (not burned in).

  Each result is saved in F:\StarWars-out first. If the DVD folder is inside the movies share, a copy is then put on
  the NAS at the matching place under MKV Movies (never overwriting a file that is already there).
  The original DVD folders are only read.
#>
[CmdletBinding()]
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Folders,
    [string]$OutDir = 'F:\StarWars-out',
    [string]$SourceRoot = '\\NASDE4EB7\Multimedia\Danes vids',
    [string]$OutputRoot = '\\NASDE4EB7\Multimedia\MKV Movies',
    [string]$Preset = 'HQ 576p25 Surround'
)

$ErrorActionPreference = 'Stop'

$hb = @(
    (Get-Command HandBrakeCLI -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue),
    (Join-Path $env:ProgramFiles 'HandBrake\HandBrakeCLI.exe'),
    (Join-Path ${env:ProgramFiles(x86)} 'HandBrake\HandBrakeCLI.exe'),
    (Join-Path $env:USERPROFILE 'Downloads\HandBrakeCLI.exe'),
    (Join-Path $PSScriptRoot 'HandBrakeCLI.exe')
) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
if (-not $hb) {
    Write-Host 'HandBrakeCLI.exe was not found.' -ForegroundColor Red
    Write-Host 'It is a separate download from the HandBrake window: get "Command Line Version" from https://handbrake.fr/downloads2.php,'
    Write-Host 'unzip it and put HandBrakeCLI.exe in this folder (next to this script), then drag the folders on again.'
    exit 1
}
if (-not $Folders -or $Folders.Count -eq 0) {
    Write-Host 'Drag one or more DVD folders onto Encode-DroppedDvds.bat.' -ForegroundColor Yellow
    exit 1
}
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$srcRootTrim = $SourceRoot.TrimEnd('\')

$summary = New-Object System.Collections.ArrayList
$i = 0
foreach ($f in $Folders) {
    $i++
    $folder = $f.Trim('"').TrimEnd('\')
    if ((Split-Path $folder -Leaf) -ieq 'VIDEO_TS') { $folder = Split-Path $folder -Parent }
    $name = Split-Path $folder -Leaf
    Write-Host ''
    Write-Host ('[{0}/{1}] {2}' -f $i, $Folders.Count, $name) -ForegroundColor Cyan
    $rec = [ordered]@{ Film = $name; Result = ''; SizeGB = ''; Note = '' }

    if (-not (Test-Path -LiteralPath (Join-Path $folder 'VIDEO_TS'))) {
        $rec.Result = 'SKIPPED'; $rec.Note = 'no VIDEO_TS folder inside'
        Write-Host '  no VIDEO_TS folder in there, skipping.' -ForegroundColor Red
        [void]$summary.Add([pscustomobject]$rec); continue
    }
    $out = Join-Path $OutDir ($name + '.mkv')
    if (Test-Path -LiteralPath $out) {
        $rec.Result = 'SKIPPED'; $rec.Note = 'already in ' + $OutDir
        Write-Host ('  {0} already exists in {1}, skipping.' -f ($name + '.mkv'), $OutDir) -ForegroundColor Yellow
        [void]$summary.Add([pscustomobject]$rec); continue
    }

    $hbArgs = @('-i', $folder, '-o', $out, '--preset', $Preset, '--main-feature', '-f', 'av_mkv',
                '--subtitle-lang-list', 'eng', '--first-subtitle')
    & $hb @hbArgs
    $code = $LASTEXITCODE
    if ($code -ne 0 -or -not (Test-Path -LiteralPath $out) -or (Get-Item -LiteralPath $out).Length -lt 300MB) {
        $rec.Result = 'FAILED'; $rec.Note = ('HandBrake exit code {0}, or the file is too small' -f $code)
        Write-Host '  FAILED' -ForegroundColor Red
        [void]$summary.Add([pscustomobject]$rec); continue
    }
    $gb = (Get-Item -LiteralPath $out).Length / 1GB
    $rec.SizeGB = [math]::Round($gb, 2)
    $rec.Result = 'ENCODED'
    Write-Host ('  Encoded: {0:N2} GB -> {1}' -f $gb, $out) -ForegroundColor Green

    # Put a copy on the NAS at the matching place, if the DVD came from the movies share.
    if ($folder.StartsWith($srcRootTrim + '\', [StringComparison]::OrdinalIgnoreCase)) {
        $rel = $folder.Substring($srcRootTrim.Length).TrimStart('\')
        $dest = Join-Path (Join-Path $OutputRoot $rel) ($name + '.mkv')
        if (Test-Path -LiteralPath $dest) {
            $rec.Note = 'not copied: a file is already at ' + $dest
            Write-Host '  not copied to the NAS: there is already a file there.' -ForegroundColor Yellow
        } else {
            try {
                New-Item -ItemType Directory -Path (Split-Path $dest -Parent) -Force | Out-Null
                Copy-Item -LiteralPath $out -Destination $dest
                if ((Get-Item -LiteralPath $dest).Length -ne (Get-Item -LiteralPath $out).Length) { throw 'the copy is a different size' }
                $rec.Result = 'ENCODED + COPIED'
                $rec.Note = $dest
                Write-Host ('  Copied to the NAS: {0}' -f $dest) -ForegroundColor Green
            } catch {
                $rec.Note = 'copy to the NAS failed: ' + $_.Exception.Message
                Write-Host ('  COPY TO NAS FAILED: {0}' -f $_.Exception.Message) -ForegroundColor Red
            }
        }
    } else {
        $rec.Note = 'not on the NAS share, so left in ' + $OutDir
    }
    [void]$summary.Add([pscustomobject]$rec)
}

Write-Host ''
Write-Host 'Summary:' -ForegroundColor Green
$summary | Format-Table Film, Result, SizeGB, Note -AutoSize | Out-String -Width 200 | Write-Host
Write-Host 'Play each file in VLC (start, middle, last 10 minutes, audio, subtitles) before deleting any original.'
