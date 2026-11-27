<#
.SYNOPSIS
  Tries MakeMKV on DVD folders that FFmpeg could not read, writing to a local test folder.

.DESCRIPTION
  For each DVD folder, runs MakeMKV's command line on the folder (the one that contains
  VIDEO_TS) and rips every title longer than -MinMinutes into a folder on THIS PC.
  Nothing is written to the NAS and the original DVD folders are only read, never changed.

  When it finishes it lists each MKV's size, length, and audio/subtitle track count (the length
  needs ffprobe, which comes with FFmpeg), so you can play them in VLC and check them before
  copying anything to Z:\MKV Movies yourself.

  Close the MakeMKV window first. If MakeMKV says the key is invalid, run
  makemkv\Run-GetMakeMKVKey.bat first.
#>
[CmdletBinding()]
param(
    [string[]]$Sources = @(
        '\\NASDE4EB7\Multimedia\Danes vids\Comedy\THE DICTATOR',
        '\\NASDE4EB7\Multimedia\Danes vids\Informative\Fed Up',
        '\\NASDE4EB7\Multimedia\Danes vids\Action\Matrix compilation',
        '\\NASDE4EB7\Multimedia\Danes vids\Comedy\DUE_DATE'
    ),
    [string]$OutRoot = (Join-Path $env:USERPROFILE 'MakeMKV-staging'),
    [int]$MinMinutes = 30
)

$ErrorActionPreference = 'Stop'

$exe = @(
    (Join-Path $env:ProgramFiles 'MakeMKV\makemkvcon64.exe'),
    (Join-Path ${env:ProgramFiles(x86)} 'MakeMKV\makemkvcon64.exe'),
    (Join-Path $env:ProgramFiles 'MakeMKV\makemkvcon.exe'),
    (Join-Path ${env:ProgramFiles(x86)} 'MakeMKV\makemkvcon.exe')
) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1

if (-not $exe) {
    Write-Host 'Could not find makemkvcon64.exe. Is MakeMKV installed in Program Files?' -ForegroundColor Red
    exit 1
}
if (Get-Process -Name makemkv -ErrorAction SilentlyContinue) {
    Write-Host 'The MakeMKV window is open. Close it and run this again.' -ForegroundColor Yellow
    exit 1
}

$ffprobe = Get-Command ffprobe -ErrorAction SilentlyContinue

New-Item -ItemType Directory -Path $OutRoot -Force | Out-Null
$drive = (Get-Item -LiteralPath $OutRoot).PSDrive
if ($drive -and $drive.Free -lt 25GB) {
    Write-Host ('Only {0:N0} GB free on {1}: for the output folder. Pass -OutRoot with a drive that has more space.' -f ($drive.Free / 1GB), $drive.Name) -ForegroundColor Yellow
}

Write-Host "MakeMKV : $exe"
Write-Host "Output  : $OutRoot  (originals are only read)"
Write-Host ''

$summary = New-Object System.Collections.ArrayList
foreach ($src in $Sources) {
    $name = Split-Path $src -Leaf
    Write-Host ('=== {0} ===' -f $name) -ForegroundColor Cyan
    if (-not (Test-Path -LiteralPath (Join-Path $src 'VIDEO_TS'))) {
        Write-Host '  VIDEO_TS not found, skipping.' -ForegroundColor Red
        [void]$summary.Add([pscustomobject]@{ Film = $name; File = ''; SizeGB = ''; Length = ''; Audio = ''; Subs = ''; Note = 'VIDEO_TS not found' })
        continue
    }
    $out = Join-Path $OutRoot $name
    if (Test-Path -LiteralPath $out) {
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $out = "$out-$stamp"
    }
    New-Item -ItemType Directory -Path $out -Force | Out-Null

    & $exe mkv "file:$src" all $out "--minlength=$($MinMinutes * 60)" '--progress=-same'
    $code = $LASTEXITCODE
    $files = @(Get-ChildItem -LiteralPath $out -Filter *.mkv -ErrorAction SilentlyContinue)
    if ($code -ne 0 -and $files.Count -eq 0) {
        Write-Host ('  MakeMKV failed (exit code {0}), nothing was written.' -f $code) -ForegroundColor Red
        [void]$summary.Add([pscustomobject]@{ Film = $name; File = ''; SizeGB = ''; Length = ''; Audio = ''; Subs = ''; Note = "MakeMKV exit code $code" })
        continue
    }
    foreach ($f in $files) {
        $len = ''; $aud = ''; $sub = ''
        if ($ffprobe) {
            try {
                $dur = & ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 $f.FullName
                $t = [TimeSpan]::FromSeconds([double]$dur)
                $len = '{0}h {1:00}m' -f [int][math]::Floor($t.TotalHours), $t.Minutes
                $aud = @(& ffprobe -v error -select_streams a -show_entries stream=index -of csv=p=0 $f.FullName).Count
                $sub = @(& ffprobe -v error -select_streams s -show_entries stream=index -of csv=p=0 $f.FullName).Count
            } catch { }
        }
        [void]$summary.Add([pscustomobject]@{
            Film = $name; File = $f.Name; SizeGB = [math]::Round($f.Length / 1GB, 2)
            Length = $len; Audio = $aud; Subs = $sub; Note = "exit code $code"
        })
    }
}

Write-Host ''
Write-Host 'Results (play each in VLC and check the end before copying to the NAS):' -ForegroundColor Green
$summary | Format-Table -AutoSize | Out-String | Write-Host
$csv = Join-Path $OutRoot 'MakeMKV_results.csv'
$summary | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
Write-Host "Saved: $csv"
