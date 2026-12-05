<#
.SYNOPSIS
  Retries the films that did not convert (FAILED) with MakeMKV, plus a short list of cut-short CHECK films,
  checks each result, and puts the good ones on the NAS in the right place.

.DESCRIPTION
  For every film whose latest result in DvdToMkv_results.csv is FAILED and that has no MKV on the NAS yet
  (plus the films in -IncludeCheck, whose existing MKV looks cut short):

    1. Rips it with MakeMKV into a folder on THIS PC (default F:\MakeMKV-staging). The original DVD folder is only read.
    2. Checks the result: one title, a sensible size and length compared with what the DVD reported, and the
       last 4 minutes decode cleanly (needs ffprobe/ffmpeg).
    3. If it passes, copies it to the NAS at the same place the converter uses
       (\\NASDE4EB7\Multimedia\MKV Movies\<Genre>\...\<Film>\<Film>.mkv) and adds an OK row to the results CSV.
       If an older cut-short MKV is there, it is renamed to <Film>.mkv.old (not deleted), only when the new one is longer.
    4. If it does not pass, nothing goes to the NAS. The ripped file stays in the staging folder for you to look at.

  A film that hangs is stopped after -TimeoutMinutes. The originals are never changed or deleted.
  Close the MakeMKV window and Excel first. Results: MakeMKV_retry_results.csv in the staging folder.
#>
[CmdletBinding()]
param(
    [string]$Results = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'DvdToMkv_results.csv'),
    [string]$SourceRoot = '\\NASDE4EB7\Multimedia\Danes vids',
    [string]$OutputRoot = '\\NASDE4EB7\Multimedia\MKV Movies',
    [string]$StagingRoot = 'F:\MakeMKV-staging',
    [int]$MinMinutes = 30,
    [int]$TimeoutMinutes = 30,
    [string[]]$IncludeCheck = @('SOURCE_CODE', '47 RONIN', 'THE_SOCIAL_NETWORK_', 'THIS_CHRISTMAS', 'ONCE_UPON_A_TIME_IN_HOLLYWOOD',
                                'JESUS_OF_NAZARETH_D1', 'Tron Legacy', 'Brothers', 'Scanners'),
    [string[]]$Only = @(),
    [int]$Limit = 0,
    [switch]$NoSubtitles,
    [switch]$EnglishSubtitles
)

$ErrorActionPreference = 'Stop'

$exe = @(
    (Join-Path $env:ProgramFiles 'MakeMKV\makemkvcon64.exe'),
    (Join-Path ${env:ProgramFiles(x86)} 'MakeMKV\makemkvcon64.exe'),
    (Join-Path $env:ProgramFiles 'MakeMKV\makemkvcon.exe'),
    (Join-Path ${env:ProgramFiles(x86)} 'MakeMKV\makemkvcon.exe')
) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
if (-not $exe) { Write-Host 'Could not find makemkvcon64.exe. Is MakeMKV installed?' -ForegroundColor Red; exit 1 }
foreach ($tool in 'ffprobe', 'ffmpeg') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { Write-Host "$tool was not found. Install FFmpeg first." -ForegroundColor Red; exit 1 }
}
if (Get-Process -Name makemkv -ErrorAction SilentlyContinue) { Write-Host 'The MakeMKV window is open. Close it and run this again.' -ForegroundColor Yellow; exit 1 }
if (-not (Test-Path -LiteralPath $Results)) { Write-Host "Results file not found: $Results" -ForegroundColor Red; exit 1 }
try { $fs = [System.IO.File]::Open($Results, 'Open', 'ReadWrite', 'None'); $fs.Close() }
catch { Write-Host 'The results file is open in another program (probably Excel). Close it and run this again.' -ForegroundColor Red; exit 1 }

New-Item -ItemType Directory -Path $StagingRoot -Force | Out-Null
$drive = (Get-Item -LiteralPath $StagingRoot).PSDrive
if ($drive -and $drive.Free -lt 30GB) { Write-Host ('Only {0:N0} GB free on {1}:. Use -StagingRoot on a drive with more space.' -f ($drive.Free / 1GB), $drive.Name) -ForegroundColor Yellow }

function Invoke-Native([string]$file, [string[]]$arguments) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $file
    $psi.Arguments = ($arguments | ForEach-Object { '"' + ($_ -replace '"', '\"') + '"' }) -join ' '
    $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $errTask = $p.StandardError.ReadToEndAsync()
    $o = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit()
    [pscustomobject]@{ Code = $p.ExitCode; Out = $o; Err = $errTask.Result }
}
function ConvertTo-Minutes([string]$s) {
    if ([string]::IsNullOrWhiteSpace($s)) { return $null }
    $h = 0; $m = 0; $sec = 0
    if ($s -match '(\d+)h') { $h = [int]$Matches[1] }
    if ($s -match '(\d+)m') { $m = [int]$Matches[1] }
    if ($s -match '(\d+)s') { $sec = [int]$Matches[1] }
    return ($h * 60 + $m + $sec / 60.0)
}
function Get-DurationSeconds([string]$path) {
    $pr = Invoke-Native 'ffprobe' @('-v', 'error', '-show_entries', 'format=duration', '-of', 'default=nw=1:nk=1', $path)
    $d = 0.0
    if ([double]::TryParse($pr.Out.Trim(), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $d }
    return 0.0
}

# Latest row per film, preferring rows written by the converter (they carry DvdGB and the true folder path).
$best = @{}
foreach ($r in (Import-Csv -LiteralPath $Results)) {
    $k = ($r.Genre + '|' + $r.Name).ToLowerInvariant()
    if (-not $best.ContainsKey($k)) { $best[$k] = $r; continue }
    if ($r.DvdGB -ne '' -or $best[$k].DvdGB -eq '') { $best[$k] = $r }
}

$srcRootTrim = $SourceRoot.TrimEnd('\')
function Resolve-SourceFolder($row) {
    if ($row.Input -and (Test-Path -LiteralPath (Join-Path $row.Input 'VIDEO_TS'))) { return $row.Input }
    $genreDir = Join-Path $SourceRoot $row.Genre
    if (-not (Test-Path -LiteralPath $genreDir)) { return $null }
    $hit = Get-ChildItem -LiteralPath $genreDir -Recurse -Directory -Filter $row.Name -ErrorAction SilentlyContinue |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'VIDEO_TS') } | Select-Object -First 1
    if ($hit) { return $hit.FullName }
    return $null
}

$todo = New-Object System.Collections.ArrayList
foreach ($row in ($best.Values | Sort-Object Genre, Name)) {
    $isCheckInclude = ($row.Result -eq 'CHECK' -and ($IncludeCheck | Where-Object { $_ -eq $row.Name }))
    if ($row.Result -ne 'FAILED' -and -not $isCheckInclude) { continue }
    if ($Only.Count -gt 0 -and -not ($Only | Where-Object { $row.Name -like "*$_*" })) { continue }
    $src = Resolve-SourceFolder $row
    if (-not $src) { continue }   # original already gone, or not found
    $rel = $src.Substring($srcRootTrim.Length).TrimStart('\')
    $dest = Join-Path (Join-Path $OutputRoot $rel) ($row.Name + '.mkv')
    if ($row.Result -eq 'FAILED' -and (Test-Path -LiteralPath $dest)) { continue }   # already converted another way
    [void]$todo.Add([pscustomobject]@{ Row = $row; Src = $src; Dest = $dest; IsCheck = [bool]$isCheckInclude })
}
if ($Limit -gt 0) { $todo = New-Object System.Collections.ArrayList (, @($todo | Select-Object -First $Limit)) }

Write-Host ('{0} films to retry. Ripping goes to {1}. Each film can take 10 to 60 minutes.' -f $todo.Count, $StagingRoot)
Write-Host ''
$report = New-Object System.Collections.ArrayList
$n = 0

# -NoSubtitles: tell MakeMKV to keep only the video and audio tracks. Some DVD Cloner copies have subtitle
# tracks with wild timestamps that crash MakeMKV's MKV writer ("TimecodeDelay"). The setting is put in
# MakeMKV's settings.conf for this run only, and the original file is put back afterwards.
$confDir = Join-Path $env:USERPROFILE '.MakeMKV'
$conf = Join-Path $confDir 'settings.conf'
$confExisted = Test-Path -LiteralPath $conf
$confBackup = $null
$changeConf = ($NoSubtitles -or $EnglishSubtitles)
if ($changeConf) {
    New-Item -ItemType Directory -Path $confDir -Force | Out-Null
    $lines = @()
    if ($confExisted) {
        $confBackup = Join-Path $confDir ('settings.conf.bak-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
        Copy-Item -LiteralPath $conf -Destination $confBackup
        $lines = @(Get-Content -LiteralPath $conf)
    }
    $lines = @($lines | Where-Object { $_ -notmatch '^\s*app_DefaultSelectionString\s*=' })
    if ($EnglishSubtitles) {
        $lines += 'app_DefaultSelectionString = "-sel:all,+sel:video,+sel:audio,+sel:subtitle&(eng)"'
        $modeText = 'English subtitles mode: MakeMKV will keep video, all audio and English subtitles only'
    } else {
        $lines += 'app_DefaultSelectionString = "-sel:all,+sel:video,+sel:audio"'
        $modeText = 'No-subtitles mode: MakeMKV will keep video and audio only'
    }
    Set-Content -LiteralPath $conf -Value $lines -Encoding ASCII
    Write-Host ($modeText + ' (its settings are restored at the end).') -ForegroundColor Yellow
    Write-Host ''
}
try {
foreach ($t in $todo) {
    $n++
    $row = $t.Row; $name = $row.Name
    Write-Host ('[{0}/{1}] {2}\{3}' -f $n, $todo.Count, $row.Genre, $name) -ForegroundColor Cyan
    $safe = ($row.Genre + '_' + $name) -replace '[\\/:*?"<>|]', '_'
    $out = Join-Path $StagingRoot $safe
    if (Test-Path -LiteralPath $out) { $out = $out + '-' + (Get-Date -Format 'yyyyMMdd-HHmmss') }
    New-Item -ItemType Directory -Path $out -Force | Out-Null
    $log = Join-Path $StagingRoot ($safe + '.log')

    $rec = [ordered]@{ Genre = $row.Genre; Name = $name; Verdict = ''; MkvLength = ''; MkvGB = ''; Detail = ''; Staged = $out; Dest = $t.Dest }
    $mkvArgs = 'mkv "file:{0}" all "{1}" --minlength={2}' -f $t.Src, $out, ($MinMinutes * 60)
    $p = Start-Process -FilePath $exe -ArgumentList $mkvArgs -NoNewWindow -PassThru -RedirectStandardOutput $log
    $null = $p.Handle   # keeps the process handle so ExitCode can be read afterwards
    if (-not $p.WaitForExit($TimeoutMinutes * 60 * 1000)) {
        try { Stop-Process -Id $p.Id -Force } catch { }
        $rec.Verdict = 'TIMED OUT'; $rec.Detail = "MakeMKV was stopped after $TimeoutMinutes minutes"
        Write-Host ('  {0}' -f $rec.Verdict) -ForegroundColor Red
        [void]$report.Add([pscustomobject]$rec); continue
    }
    $files = @(Get-ChildItem -LiteralPath $out -Filter *.mkv -ErrorAction SilentlyContinue)
    if ($files.Count -eq 0) {
        $rec.Verdict = 'MAKEMKV FAILED'; $rec.Detail = ('exit code {0}; see {1}' -f $p.ExitCode, $log)
        Write-Host ('  {0}' -f $rec.Verdict) -ForegroundColor Red
        [void]$report.Add([pscustomobject]$rec); continue
    }
    $main = $files | Sort-Object Length -Descending | Select-Object -First 1
    $dur = Get-DurationSeconds $main.FullName
    $mkvMin = $dur / 60.0
    $mkvGB = $main.Length / 1GB
    $rec.MkvLength = ('{0}h {1:00}m' -f [int][math]::Floor($mkvMin / 60), [int][math]::Floor($mkvMin % 60))
    $rec.MkvGB = [math]::Round($mkvGB, 2)

    $dvdMin = ConvertTo-Minutes $row.DvdLength
    $dvdGB = 0.0
    [void][double]::TryParse($row.DvdGB, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$dvdGB)
    if ($dvdGB -le 0) {
        # The results row has no DVD size (rows rebuilt from a log): measure the DVD folder itself.
        $srcBytes = (Get-ChildItem -LiteralPath $t.Src -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
        if ($srcBytes) { $dvdGB = [double]$srcBytes / 1GB }
    }
    $problems = New-Object System.Collections.ArrayList
    $known = $false
    if ($files.Count -gt 1) { [void]$problems.Add(('{0} titles were ripped, not one' -f $files.Count)) }
    if ($dvdGB -gt 0) { $known = $true; if ($mkvGB / $dvdGB -lt 0.7) { [void]$problems.Add(('size is {0:N0}% of the DVD' -f (100 * $mkvGB / $dvdGB))) } }
    if ($null -ne $dvdMin -and $dvdMin -ge 20) {
        $known = $true
        if ($mkvMin -lt 0.85 * $dvdMin -or $mkvMin -gt 1.15 * $dvdMin) { [void]$problems.Add(('length {0:N0}% of the DVD length' -f (100 * $mkvMin / $dvdMin))) }
    }
    if (-not $known) { [void]$problems.Add('no DVD size or length to compare with') }
    if ($t.IsCheck) {
        $oldSec = 0.0
        if (Test-Path -LiteralPath $t.Dest) { $oldSec = Get-DurationSeconds $t.Dest }
        if ($dur -lt $oldSec + 300) { [void]$problems.Add('not longer than the MKV already on the NAS') }
    }
    $tailStart = [string][int][math]::Max(0, $dur - 240)
    $dr = Invoke-Native 'ffmpeg' @('-v', 'error', '-ss', $tailStart, '-t', '235', '-i', $main.FullName, '-map', '0:v:0', '-map', '0:a:0?', '-f', 'null', '-')
    if ($dr.Code -ne 0 -or $dr.Err.Trim().Length -gt 0) { [void]$problems.Add('errors in the last 4 minutes') }

    if ($problems.Count -gt 0) {
        $rec.Verdict = 'REVIEW'; $rec.Detail = ($problems -join '; ')
        Write-Host ('  REVIEW: {0} (kept in {1})' -f $rec.Detail, $out) -ForegroundColor Yellow
        [void]$report.Add([pscustomobject]$rec); continue
    }

    # Good: put it on the NAS.
    try {
        $destDir = Split-Path $t.Dest -Parent
        New-Item -ItemType Directory -Path $destDir -Force | Out-Null
        if (Test-Path -LiteralPath $t.Dest) {
            $old = $t.Dest + '.old'
            if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force }
            Rename-Item -LiteralPath $t.Dest -NewName ((Split-Path $t.Dest -Leaf) + '.old')
        }
        Copy-Item -LiteralPath $main.FullName -Destination $t.Dest
        if ((Get-Item -LiteralPath $t.Dest).Length -ne $main.Length) { throw 'the copy on the NAS is a different size' }
        $rec.Verdict = 'COPIED TO NAS'
        Write-Host ('  OK: {0}, {1:N2} GB, copied to the NAS' -f $rec.MkvLength, $mkvGB) -ForegroundColor Green
        $line = [pscustomobject]@{
            Time = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); Genre = $row.Genre; Name = $name; Result = 'OK'
            Note = ('{0}, {1:N2} GB, MakeMKV retry' -f $rec.MkvLength, $mkvGB); DvdGB = $row.DvdGB; MkvGB = [math]::Round($mkvGB, 2)
            MkvLength = $rec.MkvLength; DvdLength = $row.DvdLength; AudioTracks = ''; SubtitleTracks = ''; Seconds = ''
            Input = $t.Src; Output = $t.Dest
        }
        try { $line | Export-Csv -LiteralPath $Results -Append -NoTypeInformation -Encoding UTF8 }
        catch { Write-Host '  (could not add a row to the results CSV)' -ForegroundColor Yellow }
    } catch {
        $rec.Verdict = 'COPY FAILED'; $rec.Detail = $_.Exception.Message
        Write-Host ('  COPY FAILED: {0}' -f $rec.Detail) -ForegroundColor Red
    }
    [void]$report.Add([pscustomobject]$rec)
}
} finally {
    if ($changeConf) {
        try {
            if ($confExisted -and $confBackup) { Copy-Item -LiteralPath $confBackup -Destination $conf -Force; Remove-Item -LiteralPath $confBackup -Force }
            elseif (-not $confExisted) { Remove-Item -LiteralPath $conf -Force -ErrorAction SilentlyContinue }
            Write-Host 'MakeMKV settings restored.'
        } catch { Write-Host ("Could not restore MakeMKV settings automatically. A backup is at: $confBackup") -ForegroundColor Yellow }
    }
}

$csv = Join-Path $StagingRoot 'MakeMKV_retry_results.csv'
$report | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
Write-Host ''
Write-Host 'Summary:' -ForegroundColor Green
$report | Group-Object Verdict | Sort-Object Name | ForEach-Object { Write-Host ('  {0,-16} {1}' -f $_.Name, $_.Count) }
$report | Format-Table Genre, Name, Verdict, MkvLength, Detail -AutoSize | Out-String -Width 220 | Write-Host
Write-Host "Saved: $csv"
