param([switch]$FromClipboard)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$destination = Join-Path $root '.tools\runtime-key.dpapi'
New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null

if ($FromClipboard) {
    $plain = Get-Clipboard -Raw
    if (-not $plain) { throw 'Clipboard is empty.' }
    $plain = $plain.Trim()
} else {
    $secure = Read-Host 'Paste the restricted tunnel runtime API key' -AsSecureString
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer) }
}

if (-not $plain.StartsWith('sk-')) { throw 'The value does not look like an OpenAI API key.' }
$bytes = [Text.Encoding]::UTF8.GetBytes($plain)
$protected = [Security.Cryptography.ProtectedData]::Protect(
    $bytes, $null, [Security.Cryptography.DataProtectionScope]::CurrentUser
)
[IO.File]::WriteAllBytes($destination, $protected)
[Array]::Clear($bytes, 0, $bytes.Length)
$plain = $null
if ($FromClipboard) { Set-Clipboard -Value '' }
Write-Output 'Restricted runtime key saved for this Windows user. The key was not printed.'
