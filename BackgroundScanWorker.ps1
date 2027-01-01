param(
    [Parameter(Mandatory=$true)][string]$Python,
    [Parameter(Mandatory=$true)][string]$Script,
    [Parameter(Mandatory=$true)][string]$Root,
    [Parameter(Mandatory=$true)][string]$Output,
    [Parameter(Mandatory=$true)][string]$PreviewDir,
    [string]$Media = 'both',
    [int]$Samples = 20,
    [double]$Threshold = 0.10,
    [switch]$Performance
)

$state = "$Output.state.json"
$errorFile = "$Output.error.txt"
$pythonArgs = @()
if ([IO.Path]::GetFileName($Python).ToLowerInvariant() -eq 'py.exe') { $pythonArgs += '-3' }
$pythonArgs += @($Script, '--root', $Root, '--output', $Output, '--preview-dir', $PreviewDir,
    '--media', $Media, '--samples', $Samples, '--threshold', $Threshold)
if ($Performance) { $pythonArgs += '--performance' }

@{ status='running' } | ConvertTo-Json | Set-Content -LiteralPath $state -Encoding UTF8
try {
    & $Python @pythonArgs 2> $errorFile
    $exitCode = $LASTEXITCODE
    if ($exitCode -eq 0) {
        @{ status='complete'; output=$Output } | ConvertTo-Json | Set-Content -LiteralPath $state -Encoding UTF8
    } else {
        $errorText = if (Test-Path $errorFile) { Get-Content $errorFile -Raw } else { "Python exited with code $exitCode" }
        @{ status='error'; error=$errorText } | ConvertTo-Json | Set-Content -LiteralPath $state -Encoding UTF8
    }
} catch {
    @{ status='error'; error=$_.Exception.Message } | ConvertTo-Json | Set-Content -LiteralPath $state -Encoding UTF8
}
