# Helper for whisper-subs (main.lua). Runs Faster-Whisper-XXL with its output
# going to two log files that main.lua reads for the progress display, and
# writes the transcriber's process id so main.lua can stop exactly that one.
# Usage: run.ps1 <outlog> <errlog> <pidfile> <exe> <args...>
$OutLog  = $args[0]
$ErrLog  = $args[1]
$PidFile = $args[2]
$Exe     = $args[3]
$rest    = @()
if ($args.Count -gt 4) { $rest = $args[4..($args.Count - 1)] }
$env:PYTHONUNBUFFERED = '1'
$argline = ($rest | ForEach-Object { '"' + ($_ -replace '"', '') + '"' }) -join ' '
$p = Start-Process -FilePath $Exe -ArgumentList $argline -NoNewWindow -PassThru `
     -RedirectStandardOutput $OutLog -RedirectStandardError $ErrLog
Set-Content -LiteralPath $PidFile -Value $p.Id -Encoding ascii
$null = $p.Handle   # needed so ExitCode is available after the wait
$p.WaitForExit()
exit $p.ExitCode
