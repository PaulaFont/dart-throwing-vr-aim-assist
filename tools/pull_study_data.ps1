# tools/pull_study_data.ps1
# Copies the user study files (and the throw logs) from the Quest into study_data/ in
# the project. The Quest must be connected by USB with developer mode on, and the game
# must be a debug build (what the Godot editor deploys).
#
#   powershell -ExecutionPolicy Bypass -File tools\pull_study_data.ps1
#
# By default it only copies files from the real study (started 2026-12-13 17:40, from
# participant 22 on; everything before was testing) into study_data\from_<start>\.
# Another start:   ... pull_study_data.ps1 -Since "2026-12-14 09:00"
# Everything:      ... pull_study_data.ps1 -Since all      (into study_data\ as before)
# The time is the one in the file names (the headset's clock).
#
# The game keeps its data in private app storage (Godot user://), which a normal USB
# file copy can't see; "adb run-as" can read it for debug builds.
# study_data/ is in .gitignore: the files contain participant names, don't commit them.

param(
    # Leave empty to try every installed build of this project.
    [string]$Package = "",
    # Only files whose name time is at or after this ("yyyy-MM-dd HH:mm"), or "all".
    [string]$Since = "2026-12-13 17:40"
)

$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
if (-not (Test-Path $adb)) { $adb = "adb" }

$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root "study_data"
$start = $null
if ($Since -ne "all") {
    $start = [datetime]::ParseExact($Since, "yyyy-MM-dd HH:mm", $null)
    $out = Join-Path $out ("from_" + $start.ToString("yyyy-MM-dd_HH-mm"))
    Write-Host "Only files from $Since on (use -Since all for everything)"
}

# Time in a file name: Name_2026-12-13_17-45-10_throws.csv, session_2026-12-13_17-45-10.csv
function Get-NameTime([string]$name) {
    if ($name -match "(\d{4}-\d{2}-\d{2})_(\d{2})-(\d{2})-(\d{2})") {
        return [datetime]::ParseExact("$($matches[1]) $($matches[2]):$($matches[3]):$($matches[4])", "yyyy-MM-dd HH:mm:ss", $null)
    }
    return $null
}
$copied = 0
$skipped = 0

$packages = @($Package)
if ($Package -eq "") {
    # builds made before the project was renamed used a different package name
    $packages = & $adb shell pm list packages |
        ForEach-Object { $_.Trim() -replace "^package:", "" } |
        Where-Object { $_ -match "dartsaimassist|playableoperationonpc" }
}
if (-not $packages) { Write-Host "No build of the game found on the headset. Is it connected (adb devices)?"; exit 1 }

foreach ($p in $packages) {
    foreach ($dir in @("study", "logs")) {
        $names = & $adb shell "run-as $p ls files/$dir 2>/dev/null"
        foreach ($n in $names) {
            $n = $n.Trim()
            if ($n -eq "" -or $n -eq "next_participant.txt") { continue }
            if ($start) {
                $t = Get-NameTime $n
                if (-not $t -or $t -lt $start) { $skipped++; continue }
            }
            $target = Join-Path $out "$p\$dir"
            New-Item -ItemType Directory -Force $target | Out-Null
            $file = Join-Path $target $n
            # exec-out keeps the bytes as they are (no line-ending changes)
            cmd /c "`"$adb`" exec-out run-as $p cat files/$dir/$n > `"$file`""
            Write-Host "copied $p/$dir/$n"
            $copied++
        }
    }
}
Write-Host "Done: $copied files copied to $out ($skipped older test files skipped)"
