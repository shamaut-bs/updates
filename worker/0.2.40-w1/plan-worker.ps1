# Plan-check worker for the shuma-qc office tool (standalone - no Python needed). Version 3: updates itself.
#   powershell -ExecutionPolicy Bypass -File C:\PlanWorker\plan-worker.ps1 update
#       -> fetches the newest signed worker files (this script + task.md) from the office updates repository
#   powershell -ExecutionPolicy Bypass -File C:\PlanWorker\plan-worker.ps1 hours
#       -> "work", or "rest" from 16:00 before a Sabbath or holiday to 20:30 at its end
#   powershell -ExecutionPolicy Bypass -File C:\PlanWorker\plan-worker.ps1 take
#       -> prints one request as JSON (with "place" and the city's "recipe"), or "none"
#   powershell -ExecutionPolicy Bypass -File C:\PlanWorker\plan-worker.ps1 answer <id> <answer.json> [failed|retry]
#       -> sends the answer (a JSON object, see task.md) for that request
#          "retry" = the site blocked us (captcha / too many requests): back to the queue for an hour
#   powershell -ExecutionPolicy Bypass -File C:\PlanWorker\plan-worker.ps1 say <problem|recipe|question|daily|status> <message.json>
#       -> a message to the office: {"text": "...", "request_id": 12, "city": "...", "data": {...}} (text required)
#   powershell -ExecutionPolicy Bypass -File C:\PlanWorker\plan-worker.ps1 inbox
#       -> the office's answers to earlier messages, not seen yet (JSON list)
#   powershell -ExecutionPolicy Bypass -File C:\PlanWorker\plan-worker.ps1 vault [dry]
#       -> one update of the office's past-appraisals register (counts only, never its name or place)
#   powershell -ExecutionPolicy Bypass -File C:\PlanWorker\plan-worker.ps1 vault view
#       -> writes a read-only copy of the register WITHOUT client names to %LOCALAPPDATA%\shuma-qc\vault-view.xlsx
#   powershell -ExecutionPolicy Bypass -File C:\PlanWorker\plan-worker.ps1 comps <key|take|state|shot|submit|fail> ...
#       -> comparable-transaction searches for the new office system (see task.md, COMPS SEARCHES)
#   powershell -ExecutionPolicy Bypass -File C:\PlanWorker\plan-worker.ps1 taba <take|draw|picture|submit|retry|fail> ...
#       -> plan checks for the new office system (see task.md, PLAN CHECKS FOR THE NEW SYSTEM)
#   powershell -ExecutionPolicy Bypass -File C:\PlanWorker\plan-worker.ps1 building
#       -> carries the public building-file pages and drawings the new office system asks for (no browser, no judgement)
# config.json (next to this file) holds this computer's dashboard identity. It can only take and
# answer plan-check requests, write to its message box and report "alive" - nothing else.
param([string]$Command, [string]$Id, [string]$File, [string]$Mode)
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# --- self-update: the same signed-release scheme as the office computers ------------------------
# The office signs worker/manifest.json with its Ed25519 key (the one the app trusts); a file is
# replaced only if the signature verifies and the file's SHA-256 matches the signed manifest.
$UpdateBase = "https://raw.githubusercontent.com/shamaut-bs/updates/main/worker/"
if ($env:SHUMA_WORKER_TEST_BASE) { $UpdateBase = $env:SHUMA_WORKER_TEST_BASE }   # tests only; the signature is still required
$OfficeKey = "rCzzvPRmnUpdt00/MJClJT4T+jC90X5hpw7ohEMfeng="
$Allowed = @("plan-worker.ps1", "task.md")

function Get-Bytes([string]$url) {
    $wc = New-Object System.Net.WebClient
    $wc.Headers.Add("Cache-Control", "no-cache")
    if ($url.StartsWith("https://")) { $url += "?t=" + [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
    return $wc.DownloadData($url)
}

function Update-Worker {
    $verFile = Join-Path $PSScriptRoot "version.txt"
    $have = if (Test-Path $verFile) { (Get-Content -Raw $verFile).Trim() } else { "" }
    $raw = Get-Bytes ($UpdateBase + "manifest.json")
    $sig = [Convert]::FromBase64String([Text.Encoding]::ASCII.GetString((Get-Bytes ($UpdateBase + "manifest.json.sig"))).Trim())
    if (-not ("ShumaEd25519" -as [type])) { Add-Type -TypeDefinition $Ed25519Source -ReferencedAssemblies System.Numerics }
    if (-not [ShumaEd25519]::Verify([Convert]::FromBase64String($OfficeKey), $raw, $sig)) {
        return "update rejected: the signature does not verify"
    }
    $m = [Text.Encoding]::UTF8.GetString($raw) | ConvertFrom-Json
    if ($m.version -eq $have) { return "up to date ($have)" }
    $sha = [Security.Cryptography.SHA256]::Create()
    $new = @{}
    foreach ($f in $m.files) {
        if ($Allowed -notcontains $f.name) { return "update rejected: unexpected file $($f.name)" }
        $bytes = Get-Bytes ($UpdateBase + $m.version + "/" + $f.name)
        $hex = -join ($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString("x2") })
        if ($hex -ne $f.sha256.ToLower()) { return "update rejected: $($f.name) does not match the signed manifest" }
        $new[$f.name] = $bytes
    }
    foreach ($name in $new.Keys) {   # PowerShell has already read this whole script - replacing it is safe
        $tmp = Join-Path $PSScriptRoot ($name + ".new")
        [IO.File]::WriteAllBytes($tmp, $new[$name])
        Move-Item -LiteralPath $tmp -Destination (Join-Path $PSScriptRoot $name) -Force
    }
    Set-Content -LiteralPath $verFile -Value $m.version -Encoding ASCII
    return "updated to $($m.version)"
}

$Ed25519Source = @'
using System;
using System.Numerics;
using System.Security.Cryptography;
public static class ShumaEd25519
{
    static readonly BigInteger P = BigInteger.Pow(2, 255) - 19;
    static readonly BigInteger L = BigInteger.Pow(2, 252) + BigInteger.Parse("27742317777372353535851937790883648493");
    static readonly BigInteger D = Mod(-121665 * Inv(121666));
    static readonly BigInteger I = BigInteger.ModPow(2, (P - 1) / 4, P);
    static readonly BigInteger[] B = {
        BigInteger.Parse("15112221349535400772501151409588531511454012693041857206046113283949847762202"),
        BigInteger.Parse("46316835694926478169428394003475163141307993866256225615783033603165251855960") };
    static BigInteger Mod(BigInteger a) { BigInteger r = a % P; return r < 0 ? r + P : r; }
    static BigInteger Inv(BigInteger a) { return BigInteger.ModPow(Mod(a), P - 2, P); }
    static BigInteger[] Add(BigInteger[] a, BigInteger[] b) {
        BigInteger t = Mod(D * a[0] * b[0] * a[1] * b[1]);
        return new BigInteger[] { Mod((a[0] * b[1] + a[1] * b[0]) * Inv(1 + t)), Mod((a[1] * b[1] + a[0] * b[0]) * Inv(1 - t)) };
    }
    static BigInteger[] Mul(BigInteger k, BigInteger[] pt) {
        BigInteger[] r = { BigInteger.Zero, BigInteger.One }; BigInteger[] q = pt;
        while (k > 0) { if (!k.IsEven) r = Add(r, q); q = Add(q, q); k >>= 1; }
        return r;
    }
    static BigInteger LE(byte[] b, int off, int len) { byte[] t = new byte[len + 1]; Array.Copy(b, off, t, 0, len); return new BigInteger(t); }
    static byte[] Encode(BigInteger[] pt) {
        byte[] y = pt[1].ToByteArray(); byte[] o = new byte[32]; Array.Copy(y, o, Math.Min(32, y.Length));
        if (!pt[0].IsEven) o[31] |= 0x80; return o;
    }
    static BigInteger[] Decode(byte[] s) {
        byte[] c = (byte[])s.Clone(); bool sign = (c[31] & 0x80) != 0; c[31] &= 0x7f;
        BigInteger y = LE(c, 0, 32); if (y >= P) return null;
        BigInteger u = Mod(y * y - 1), v = Mod(D * y * y + 1), x2 = Mod(u * Inv(v));
        BigInteger x = BigInteger.ModPow(x2, (P + 3) / 8, P);
        if (Mod(x * x - x2) != 0) x = Mod(x * I);
        if (Mod(x * x - x2) != 0) return null;
        if (x.IsZero && sign) return null;
        if (!x.IsEven != sign) x = P - x;
        return new BigInteger[] { x, y };
    }
    public static bool Verify(byte[] publicKey, byte[] message, byte[] signature) {
        if (publicKey == null || publicKey.Length != 32 || signature == null || signature.Length != 64) return false;
        BigInteger[] a = Decode(publicKey); byte[] rb = new byte[32]; Array.Copy(signature, 0, rb, 0, 32);
        BigInteger[] r = Decode(rb); if (a == null || r == null) return false;
        BigInteger s = LE(signature, 32, 32); if (s >= L) return false;
        byte[] h; using (SHA512 sha = SHA512.Create()) {
            byte[] all = new byte[64 + message.Length];
            Array.Copy(rb, 0, all, 0, 32); Array.Copy(publicKey, 0, all, 32, 32); Array.Copy(message, 0, all, 64, message.Length);
            h = sha.ComputeHash(all);
        }
        BigInteger k = LE(h, 0, 64) % L;
        byte[] left = Encode(Mul(s, B)), right = Encode(Add(r, Mul(k, a)));
        for (int i = 0; i < 32; i++) if (left[i] != right[i]) return false;
        return true;
    }
}
'@

# --- dashboard calls ---------------------------------------------------------------------------
function Get-Config { return Get-Content -Raw -Encoding UTF8 (Join-Path $PSScriptRoot "config.json") | ConvertFrom-Json }

function Call-Rpc([string]$fn, [string]$json) {
    $cfg = Get-Config
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    $headers = @{ "apikey" = $cfg.key; "Accept" = "application/json" }
    $resp = Invoke-WebRequest -UseBasicParsing -Method Post -Uri ($cfg.url.TrimEnd("/") + "/rest/v1/rpc/" + $fn) `
        -Headers $headers -ContentType "application/json; charset=utf-8" -Body $bytes -TimeoutSec 60
    return [System.Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray())
}

function Auth-Json([hashtable]$body) {
    $cfg = Get-Config
    $body["p_install"] = $cfg.install_id
    $body["p_token"] = $cfg.token
    return ($body | ConvertTo-Json -Depth 8 -Compress)
}

# This computer's hours, for the courier and for the scheduled Claude runs (the owner, 23-24.12.2026): day and night, but not from 16:00 before a Sabbath or a holiday to 20:30 at its end.
function Test-RestDay([datetime]$d) {
    if ($d.DayOfWeek -eq "Saturday") { return $true }
    $h = New-Object Globalization.HebrewCalendar
    $y = $h.GetYear($d); $m = $h.GetMonth($d); $n = $h.GetDayOfMonth($d)
    if ($m -gt 6 -and $h.IsLeapYear($y)) { $m-- }   # months from Tishrei; after a leap year's second Adar all are one later
    # the days on which work is forbidden, as kept in Israel: New Year (two), Atonement, Tabernacles, its eighth day, Passover (first, seventh), Weeks
    return @("1.1", "1.2", "1.10", "1.15", "1.22", "7.15", "7.21", "9.6") -contains "$m.$n"
}
function Test-BuildingHours([datetime]$t) {
    $today = Test-RestDay $t.Date; $tomorrow = Test-RestDay $t.Date.AddDays(1)
    if ($today -and ($tomorrow -or $t.TimeOfDay -lt [TimeSpan]"20:30")) { return $false }
    return -not ($tomorrow -and $t.TimeOfDay -ge [TimeSpan]"16:00")
}

if ($Command -eq "hours") {   # the first thing a scheduled run asks
    if (Test-BuildingHours (Get-Date)) { Write-Output "work" } else { Write-Output "rest" }
    exit 0
}
# no new work is handed out in the hours of rest, whoever asks
if (($Command -eq "take" -or ($Id -eq "take" -and @("comps", "taba") -contains $Command)) -and -not (Test-BuildingHours (Get-Date))) {
    if ($Command -eq "take") { Write-Output "none" } else { Write-Output '{"job": null}' }
    exit 0
}
# alive-mark (10.12.2026): every scheduled run starts with "update" and then "take"; the office app on
# this computer watches this file and reopens Claude if the runs stop during working hours
if ($Command -eq "update" -or $Command -eq "take") {
    try { Set-Content -LiteralPath (Join-Path $PSScriptRoot "last-run.txt") -Value ([DateTime]::Now.ToString("o")) -Encoding ASCII } catch { }
}
if ($Command -eq "update") {
    try { Write-Output (Update-Worker) } catch { Write-Output ("update skipped: " + $_.Exception.Message) }
    exit 0
}
if ($Command -eq "take") {
    $ver = if (Test-Path (Join-Path $PSScriptRoot "version.txt")) { (Get-Content -Raw (Join-Path $PSScriptRoot "version.txt")).Trim() } else { "3" }
    # tell the dashboard this computer is alive (shown on the board like the other computers)
    $null = Call-Rpc "qc_report" (Auth-Json @{ p_name = "בודק תכניות"; p_version = "worker-$ver"; p_info = @{ role = "plan worker" } })
    $text = Call-Rpc "qc_plan_take" (Auth-Json @{})
    if (-not $text -or $text.Trim() -eq "null" -or $text.Trim() -eq "") { Write-Output "none" } else { Write-Output $text }
    exit 0
}
if ($Command -eq "answer" -and $Id -and $File) {
    $cfg = Get-Config
    $raw = (Get-Content -Raw -Encoding UTF8 $File).Trim()
    if (-not ($raw.StartsWith("{") -or $raw.StartsWith("["))) { Write-Output "answer file must be JSON"; exit 2 }
    $null = $raw | ConvertFrom-Json   # must parse
    if ($raw.Length -gt 55000) { Write-Output "answer too long - shorten notes"; exit 2 }
    $failed = if ($Mode -eq "failed") { "true" } else { "false" }
    $retry = if ($Mode -eq "retry") { "true" } else { "false" }
    # the result is passed through as JSON text (not re-serialized) so Hebrew and nesting stay intact
    $json = '{"p_install":' + ($cfg.install_id | ConvertTo-Json) + ',"p_token":' + ($cfg.token | ConvertTo-Json) +
            ',"p_id":' + [int64]$Id + ',"p_result":' + $raw + ',"p_failed":' + $failed + ',"p_retry":' + $retry + '}'
    $null = Call-Rpc "qc_plan_answer" $json
    Remove-Item -LiteralPath $File -ErrorAction SilentlyContinue
    Write-Output "sent"
    exit 0
}
if ($Command -eq "say" -and $Id -and $File) {
    $kinds = @("problem", "recipe", "question", "daily", "status")
    if ($kinds -notcontains $Id) { Write-Output ("kind must be one of: " + ($kinds -join ", ")); exit 2 }
    $msg = Get-Content -Raw -Encoding UTF8 $File | ConvertFrom-Json
    if (-not $msg.text) { Write-Output "message needs text"; exit 2 }
    $body = @{ p_kind = $Id; p_text = [string]$msg.text }
    if ($msg.request_id) { $body["p_request_id"] = [int64]$msg.request_id }
    if ($msg.city) { $body["p_city"] = [string]$msg.city }
    if ($msg.data) { $body["p_data"] = $msg.data }
    $null = Call-Rpc "qc_worker_say" (Auth-Json $body)
    Remove-Item -LiteralPath $File -ErrorAction SilentlyContinue
    Write-Output "said"
    exit 0
}
if ($Command -eq "vault") {
    # the office's past-appraisals register: one run of the app's updater (counts only until the owner arms it).
    # Prints counts only - never the register's name or place.
    $exe = Join-Path $env:LOCALAPPDATA "Programs\ShumaQC\ShumaQC.exe"
    if (-not (Test-Path $exe)) { Write-Output '{"ok": false, "error": "the office app is not installed here"}'; exit 0 }
    $args = @("--vault-update"); if ($Id -eq "dry") { $args += "--dry" }
    $res = Join-Path $env:LOCALAPPDATA "shuma-qc\vault-result.json"
    if ($Id -eq "view") { $args = @("--vault-view"); $res = Join-Path $env:LOCALAPPDATA "shuma-qc\vault-view.json" }
    $null = Start-Process -FilePath $exe -ArgumentList $args -Wait -PassThru -WindowStyle Hidden
    if (Test-Path $res) { Write-Output (Get-Content -Raw -Encoding UTF8 $res) } else { Write-Output '{"ok": false, "error": "no result"}' }
    exit 0
}
if ($Command -eq "inbox") {
    Write-Output (Call-Rpc "qc_worker_inbox" (Auth-Json @{}))
    exit 0
}
# --- the new office system: comparable-transaction searches (20.12.2026) -------------------------
# This computer's key for the new system lives ONLY in comps.key next to this script, encrypted for this
# Windows user (DPAPI). The system keeps only its fingerprint. Never print the key or the file.
$CompsUrl = "https://dxftwyasjjgmujydvskf.supabase.co/functions/v1/collector"
$CompsKeyFile = Join-Path $PSScriptRoot "comps.key"

function Get-CompsKey {
    if (-not (Test-Path $CompsKeyFile)) { throw "no comps key on this computer (run: plan-worker.ps1 comps key)" }
    $sec = (Get-Content -Raw $CompsKeyFile).Trim() | ConvertTo-SecureString
    return [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
}

function Call-Comps([hashtable]$body, [string]$rawJson) {
    $json = if ($rawJson) { $rawJson } else { $body | ConvertTo-Json -Depth 10 -Compress }
    $resp = Invoke-WebRequest -UseBasicParsing -Method Post -Uri $CompsUrl -TimeoutSec 120 `
        -Headers @{ "x-collector-key" = (Get-CompsKey) } -ContentType "application/json; charset=utf-8" `
        -Body ([Text.Encoding]::UTF8.GetBytes($json))
    return [Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray())
}

if ($Command -eq "comps") {
    try {
        switch ($Id) {
            "key" {
                # once per computer: makes the key, keeps it encrypted, prints ONLY its fingerprint (not secret)
                if (Test-Path $CompsKeyFile) { Write-Output "a key already exists on this computer; nothing changed"; exit 0 }
                $b = New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
                $key = -join ($b | ForEach-Object { $_.ToString("x2") })
                ConvertTo-SecureString $key -AsPlainText -Force | ConvertFrom-SecureString | Set-Content -LiteralPath $CompsKeyFile -Encoding ASCII
                $fp = -join ([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($key)) | ForEach-Object { $_.ToString("x2") })
                Write-Output ("fingerprint: " + $fp)
            }
            "take"   { Write-Output (Call-Comps @{ op = "take" }) }
            "state"  { Write-Output (Call-Comps @{ op = "state"; jobId = [int64]$File; state = $Mode }) }
            "shot" {
                # plan-worker.ps1 comps shot <jobId> <image file>  -> prints the stored path; the file is deleted after upload
                $bytes = [IO.File]::ReadAllBytes($Mode)
                $raw = '{"op":"screenshot","jobId":' + [int64]$File + ',"name":' + ([IO.Path]::GetFileName($Mode) | ConvertTo-Json) +
                       ',"contentBase64":"' + [Convert]::ToBase64String($bytes) + '"}'
                Write-Output (Call-Comps $null $raw)
                Remove-Item -LiteralPath $Mode -ErrorAction SilentlyContinue
            }
            "submit" {
                # plan-worker.ps1 comps submit <jobId> <result.json>   result.json = {"rows":[...], "searches":[...], "notes":"..."}
                $res = (Get-Content -Raw -Encoding UTF8 $Mode).Trim()
                $null = $res | ConvertFrom-Json   # must parse
                $raw = '{"op":"submit","jobId":' + [int64]$File + ',' + $res.Substring(1)
                Write-Output (Call-Comps $null $raw)
                Remove-Item -LiteralPath $Mode -ErrorAction SilentlyContinue
            }
            "partial" {
                # plan-worker.ps1 comps partial <jobId> <result.json>   what the open sites gave, before the Tax Authority's
                # sign-in: the case shows it at once. The file STAYS here - the final submit sends all of it with the rest.
                $res = (Get-Content -Raw -Encoding UTF8 $Mode).Trim()
                $null = $res | ConvertFrom-Json   # must parse
                $raw = '{"op":"partial","jobId":' + [int64]$File + ',' + $res.Substring(1)
                Write-Output (Call-Comps $null $raw)
            }
            "fail"   { Write-Output (Call-Comps @{ op = "fail"; jobId = [int64]$File; error = [string]$Mode }) }
            default  { Write-Output "usage: plan-worker.ps1 comps key | take | state <jobId> <collecting|waiting_login> | shot <jobId> <image> | partial <jobId> <result.json> | submit <jobId> <result.json> | fail <jobId> <reason>"; exit 2 }
        }
    } catch {
        $msg = $_.Exception.Message
        try { $msg += " | " + (New-Object IO.StreamReader($_.Exception.Response.GetResponseStream())).ReadToEnd() } catch { }
        Write-Output ("comps error: " + $msg)
        exit 1
    }
    exit 0
}
# --- pictures of a plan's drawing (24.12.2026): look closer at a part of it, and mark the plot ------
# Draws only what the agent asks for, from a PDF or a picture on this computer, with what Windows itself has.
function Get-DrawingPart([string]$file, [int]$page, [double[]]$part, [int]$side) {
    Add-Type -AssemblyName System.Drawing
    if ($file -notmatch '\.pdf$') {
        $img = [Drawing.Image]::FromFile($file)
        try {
            $src = New-Object Drawing.RectangleF ($part[0] * $img.Width), ($part[1] * $img.Height), (($part[2] - $part[0]) * $img.Width), (($part[3] - $part[1]) * $img.Height)
            return (Resize-Part $img $src $side)
        } finally { $img.Dispose() }
    }
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
    $null = [Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType = WindowsRuntime]
    $null = [Windows.Storage.Streams.DataReader, Windows.Storage.Streams, ContentType = WindowsRuntime]
    $null = [Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
    $ways = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq "AsTask" -and $_.GetParameters().Count -eq 1 }
    $withResult = @($ways | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
    $noResult = @($ways | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq "IAsyncAction" })[0]
    $wait = { param($op, $type)
        $t = if ($type) { $withResult.MakeGenericMethod($type).Invoke($null, @($op)) } else { $noResult.Invoke($null, @($op)) }
        if (-not $t.Wait(90000)) { throw "the drawing takes too long to open" }
        if ($type) { $t.Result } }
    $f = & $wait ([Windows.Storage.StorageFile]::GetFileFromPathAsync($file)) ([Windows.Storage.StorageFile])
    $doc = & $wait ([Windows.Data.Pdf.PdfDocument]::LoadFromFileAsync($f)) ([Windows.Data.Pdf.PdfDocument])
    if ($page -lt 1 -or $page -gt $doc.PageCount) { throw "the file has $($doc.PageCount) pages" }
    $p = $doc.GetPage([uint32]($page - 1))
    try {
        $w = $p.Size.Width; $h = $p.Size.Height
        $o = New-Object Windows.Data.Pdf.PdfPageRenderOptions
        $o.SourceRect = New-Object Windows.Foundation.Rect ($part[0] * $w), ($part[1] * $h), (($part[2] - $part[0]) * $w), (($part[3] - $part[1]) * $h)
        $pw = ($part[2] - $part[0]) * $w; $ph = ($part[3] - $part[1]) * $h; $k = $side / [Math]::Max($pw, $ph)
        $o.DestinationWidth = [uint32][Math]::Max(1, $pw * $k); $o.DestinationHeight = [uint32][Math]::Max(1, $ph * $k)
        $mem = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream
        & $wait ($p.RenderToStreamAsync($mem, $o)) $null
        $read = New-Object Windows.Storage.Streams.DataReader ($mem.GetInputStreamAt(0))
        $null = & $wait ($read.LoadAsync([uint32]$mem.Size)) ([uint32])
        $bytes = New-Object byte[] $mem.Size; $read.ReadBytes($bytes)
    } finally { $p.Dispose() }
    # Windows draws it larger on a screen with enlarged text; bring it to the size that was asked
    $img = [Drawing.Image]::FromStream((New-Object IO.MemoryStream (, $bytes)))
    try { return (Resize-Part $img (New-Object Drawing.RectangleF 0, 0, $img.Width, $img.Height) $side) } finally { $img.Dispose() }
}

function Resize-Part($img, $src, [int]$side) {
    $k = $side / [Math]::Max($src.Width, $src.Height)
    $out = New-Object Drawing.Bitmap ([int][Math]::Max(1, $src.Width * $k)), ([int][Math]::Max(1, $src.Height * $k)), ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $g = [Drawing.Graphics]::FromImage($out)
    $g.Clear([Drawing.Color]::White); $g.InterpolationMode = "HighQualityBicubic"
    $g.DrawImage($img, (New-Object Drawing.RectangleF 0, 0, $out.Width, $out.Height), $src, [Drawing.GraphicsUnit]::Pixel)
    $g.Dispose()
    return $out
}

function Test-Part($a, [string]$name) {
    $v = @($a | ForEach-Object { [double]$_ })
    if ($v.Count -ne 4 -or @($v | Where-Object { $_ -lt 0 -or $_ -gt 1 }).Count -or $v[2] - $v[0] -lt 0.004 -or $v[3] - $v[1] -lt 0.004) { throw "$name must be [left, top, right, bottom], parts of the page from 0 to 1" }
    return , [double[]]$v
}

function New-PlanPicture($spec) {
    $file = (Resolve-Path -LiteralPath ([string]$spec.file)).Path
    if ($file -notmatch '\.(pdf|jpe?g|png|tiff?)$') { throw "only a pdf or a picture" }
    $page = if ($spec.page) { [int]$spec.page } else { 1 }
    $look = if ($spec.look) { Test-Part $spec.look "look" } else { [double[]](0, 0, 1, 1) }
    $points = @($spec.plot | Where-Object { $_ })
    $frame = if ($points.Count -and $spec.frame) { Test-Part $spec.frame "frame" } else { $look }
    if ($points.Count -and $points.Count -lt 3) { throw "plot needs at least 3 corners" }
    $bmp = Get-DrawingPart $file $page $frame 1600
    $g = [Drawing.Graphics]::FromImage($bmp); $g.SmoothingMode = "AntiAlias"
    if ($points.Count) {
        # the corners are parts of the "look" picture; bring them to the frame
        $poly = @($points | ForEach-Object {
            $x = [double]$_[0]; $y = [double]$_[1]
            if ($x -lt 0 -or $x -gt 1 -or $y -lt 0 -or $y -gt 1) { throw "every corner is [x, y], parts of the look picture from 0 to 1" }
            $x = ($look[0] + $x * ($look[2] - $look[0]) - $frame[0]) / ($frame[2] - $frame[0])
            $y = ($look[1] + $y * ($look[3] - $look[1]) - $frame[1]) / ($frame[3] - $frame[1])
            if ($x -lt 0 -or $x -gt 1 -or $y -lt 0 -or $y -gt 1) { throw "the plot is outside the frame" }
            New-Object Drawing.PointF ([single]($x * $bmp.Width)), ([single]($y * $bmp.Height)) })
        $pen = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(230, 220, 0, 0)), 9; $pen.LineJoin = "Round"
        $g.DrawPolygon($pen, [Drawing.PointF[]]$poly)
    } else {
        # a light ruler, so a corner can be read off the picture
        $pen = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(110, 0, 90, 220)), 1; $font = New-Object Drawing.Font "Arial", 15; $ink = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(230, 0, 70, 200))
        foreach ($i in 1..9) {
            $x = $bmp.Width * $i / 10; $y = $bmp.Height * $i / 10
            $g.DrawLine($pen, $x, 0, $x, $bmp.Height); $g.DrawLine($pen, 0, $y, $bmp.Width, $y)
            $g.DrawString("0.$i", $font, $ink, $x + 2, 2); $g.DrawString("0.$i", $font, $ink, 2, $y + 2)
        }
    }
    $g.Dispose()
    $out = Join-Path $PSScriptRoot "plan-picture.jpg"
    $codec = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq "image/jpeg" }
    $q = New-Object Drawing.Imaging.EncoderParameters 1; $q.Param[0] = New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality), ([long]90)
    $bmp.Save($out, $codec, $q); $size = "$($bmp.Width)x$($bmp.Height)"; $bmp.Dispose()
    # whose plot it is travels with the marked picture
    $about = Join-Path $PSScriptRoot "plan-picture.json"
    if ($points.Count) { @{ plan = [string]$spec.plan; plot = [string]$spec.plot_name } | ConvertTo-Json -Compress | Set-Content -LiteralPath $about -Encoding UTF8 } else { Remove-Item -LiteralPath $about -ErrorAction SilentlyContinue }
    return "$out $size" + $(if ($points.Count) { " marked" } else { "" })
}
# --- the new office system: checking the plans that apply to a case's property (24.12.2026) ----------
if ($Command -eq "taba") {
    try {
        switch ($Id) {
            "take"   { Write-Output (Call-Comps @{ op = "taba_take" }) }
            "submit" {
                # plan-worker.ps1 taba submit <jobId> <answer.json>   the same JSON as STEP 3's answer
                $res = (Get-Content -Raw -Encoding UTF8 $Mode).Trim()
                $null = $res | ConvertFrom-Json   # must parse
                Write-Output (Call-Comps $null ('{"op":"taba_submit","jobId":' + [int64]$File + ',"result":' + $res + '}'))
                Remove-Item -LiteralPath $Mode -ErrorAction SilentlyContinue
            }
            "draw" {
                # plan-worker.ps1 taba draw <spec.json>   {"file","page","look":[l,t,r,b],"plot":[[x,y],...],"frame":[l,t,r,b],"plan","plot_name"}
                # no plot: the part with a ruler on it. with a plot: the frame, the plot outlined. -> plan-picture.jpg
                # Windows' pdf reader can hold PowerShell open for minutes after the work is done: leave at once
                try { [Console]::Out.WriteLine((New-PlanPicture (Get-Content -Raw -Encoding UTF8 $File | ConvertFrom-Json))); $code = 0 }
                catch { [Console]::Out.WriteLine("taba error: " + $_.Exception.Message); $code = 1 }
                [Console]::Out.Flush(); [Environment]::Exit($code)
            }
            "picture" {
                # plan-worker.ps1 taba picture <jobId> <image>   the marked picture goes to the case; the file is deleted
                $about = Join-Path $PSScriptRoot "plan-picture.json"
                if (-not (Test-Path $about)) { throw "the picture is not marked - run taba draw with the plot's corners first" }
                $a = Get-Content -Raw -Encoding UTF8 $about | ConvertFrom-Json
                $bytes = [IO.File]::ReadAllBytes($Mode)
                Write-Output (Call-Comps $null ('{"op":"taba_picture","jobId":' + [int64]$File + ',"plan":' + ([string]$a.plan | ConvertTo-Json) + ',"plot":' + ([string]$a.plot | ConvertTo-Json) + ',"contentBase64":"' + [Convert]::ToBase64String($bytes) + '"}'))
                Remove-Item -LiteralPath $Mode, $about -ErrorAction SilentlyContinue
            }
            "retry"  { Write-Output (Call-Comps @{ op = "taba_retry"; jobId = [int64]$File }) }
            "fail"   { Write-Output (Call-Comps @{ op = "taba_fail"; jobId = [int64]$File; error = [string]$Mode }) }
            default  { Write-Output "usage: plan-worker.ps1 taba take | draw <spec.json> | picture <jobId> <image> | submit <jobId> <answer.json> | retry <jobId> | fail <jobId> <reason>"; exit 2 }
        }
    } catch {
        $msg = $_.Exception.Message
        try { $msg += " | " + (New-Object IO.StreamReader($_.Exception.Response.GetResponseStream())).ReadToEnd() } catch { }
        Write-Output ("taba error: " + $msg)
        exit 1
    }
    exit 0
}
# --- the new office system: the building's public file (21.12.2026) -------------------------------
# A courier only: the office system says which page or file to bring next, this computer brings it. It goes ONLY to the
# two hosts of the city building files and to Dropbox's one-time upload links, one request at a time, and never tries a
# refused page again. Pages are passed on as they are; nothing is kept on this computer.
$BuildingHosts = @("handasi.complot.co.il", "archive.gis-net.co.il")

function Assert-Host([string]$url, [string[]]$hosts) {
    $u = [Uri]$url
    if ($u.Scheme -ne "https" -or -not $u.IsDefaultPort -or $u.UserInfo -or $hosts -notcontains $u.Host) { throw "refused address: $($u.Host)" }
}

function Get-BuildingPage($step) {
    Assert-Host $step.url $BuildingHosts
    $a = @{ UseBasicParsing = $true; Uri = $step.url; TimeoutSec = 40; MaximumRedirection = 0; ErrorAction = "Stop" }
    if ($step.body) { $a.Method = "Post"; $a.Body = [Text.Encoding]::UTF8.GetBytes([string]$step.body); $a.ContentType = "application/json; charset=utf-8" }
    try { $resp = Invoke-WebRequest @a } catch {
        if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 429) { $script:SlowDown = $true }
        return ""
    }
    $b = $resp.RawContentStream.ToArray()
    if ($b.Length -gt 3MB) { return "" }
    return [Convert]::ToBase64String($b)
}

function Send-BuildingFile($step) {
    Assert-Host $step.url $BuildingHosts
    Assert-Host $step.upload @("content.dropboxapi.com")
    $tmp = [IO.Path]::GetTempFileName()
    try {
        Invoke-WebRequest -UseBasicParsing -Uri $step.url -OutFile $tmp -TimeoutSec 300 -MaximumRedirection 0 -ErrorAction Stop
        $size = (Get-Item -LiteralPath $tmp).Length
        if ($size -lt 1000 -or $size -gt 100MB) { return $false }
        $null = Invoke-WebRequest -UseBasicParsing -Method Post -Uri $step.upload -InFile $tmp -ContentType "application/octet-stream" -TimeoutSec 600 -ErrorAction Stop
        return $true
    } catch {
        if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 429) { $script:SlowDown = $true }
        return $false
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

# --- the location map of an appraisal (25.12.2026) ----------------------------------------------
# The government map, one address for one case: the address is typed in the site's own search, as a person does, and the
# plots around it are photographed the way the office's own appraisals show them (26.12.2026): close up, with the
# parcels over the site's aerial photo where the land is registered and otherwise the coloured plan plots, without the site's mark, which hides
# the plot's number, and with a black arrow of ours. Edge runs without a window, with an empty profile that is deleted after.
$MapSite = "https://www.govmap.gov.il/"
$NumbersMs = 75000   # the neighbours' plot numbers: no longer than this

# What the map is doing now. A run that was cut leaves it behind, and the next one tells the office system where (29.12.2026).
$MapMark = Join-Path $PSScriptRoot "map-now.txt"
function Set-MapStep([string]$text) { try { Set-Content -LiteralPath $MapMark -Encoding UTF8 -Value ((Get-Date -Format "HH:mm:ss") + " " + $text) } catch { } }
# Closes every browser the map opened, also one whose first process already ended and left others. It never throws:
# an error here once left browsers open, and they held the courier's task until Windows stopped it (25.12.2026).
function Close-MapBrowsers([string]$mark) {
    for ($i = 0; $i -lt 5; $i++) {
        $left = @(try { Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" -ErrorAction Stop | Where-Object { ([string]$_.CommandLine).Contains($mark) } } catch { })
        if (-not $left.Count) { return }
        foreach ($p in $left) { try { Stop-Process -Id $p.ProcessId -Force -ErrorAction Stop } catch { } }
        Start-Sleep -Milliseconds 700
    }
}
# Finds the plots on the picture by the lines between them, and draws on it: every plot's number where nothing is written
# yet, and the office's arrow, black with a white edge, beside the property's plot and pointing at it, never on it (owner, 28.12.2026).
function Add-PlotMap {
if ('PlotMap' -as [type]) { return }
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Collections.Generic; using System.Drawing; using System.Drawing.Drawing2D; using System.Drawing.Imaging; using System.IO; using System.Runtime.InteropServices;
public class PlotMap {
  public class Plot { public int Id, Area, X, Y, Far; public string Number; public bool Mine; }
  public List<Plot> Plots = new List<Plot>();
  int w, h; int[] px, id, far; double[] ink; Bitmap src;
  static int R(int c) { return (c >> 16) & 255; } static int G(int c) { return (c >> 8) & 255; } static int B(int c) { return c & 255; }
  public PlotMap(string png) {
    using (var ms = new MemoryStream(Convert.FromBase64String(png))) using (var im = Image.FromStream(ms)) src = new Bitmap(im);
    w = src.Width; h = src.Height; px = new int[w * h]; id = new int[w * h]; far = new int[w * h];
    var d = src.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb); Marshal.Copy(d.Scan0, px, 0, w * h); src.UnlockBits(d);
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { int c = px[y * w + x]; if (B(c) > 130 && B(c) > R(c) + 35 && B(c) > G(c) + 20)
      for (int a = -1; a < 2; a++) for (int b = -1; b < 2; b++) { int u = x + a, v = y + b; if (u >= 0 && v >= 0 && u < w && v < h) id[v * w + u] = -1; } }
    // how far every spot is from the nearest line or edge
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { int i = y * w + x; far[i] = id[i] < 0 || x == 0 || y == 0 || x == w - 1 || y == h - 1 ? 0 : Math.Min(Math.Min(far[i - 1], far[i - w]) + 3, Math.Min(far[i - w - 1], far[i - w + 1]) + 4); }
    for (int y = h - 2; y > 0; y--) for (int x = w - 2; x > 0; x--) { int i = y * w + x; far[i] = Math.Min(far[i], Math.Min(Math.Min(far[i + 1], far[i + w]) + 3, Math.Min(far[i + w + 1], far[i + w - 1]) + 4)); }
    // what is already written or drawn, summed so that any box is known at once
    ink = new double[(w + 1) * (h + 1)];
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { int i = y * w + x; double e = x > 0 && y > 0 ? Math.Abs(G(px[i]) - G(px[i - 1])) + Math.Abs(G(px[i]) - G(px[i - w])) : 0; ink[(y + 1) * (w + 1) + x + 1] = Math.Min(e, 60) + ink[y * (w + 1) + x + 1] + ink[(y + 1) * (w + 1) + x] - ink[y * (w + 1) + x]; }
    var q = new int[w * h]; int n = 0;
    for (int s = 0; s < w * h; s++) { if (id[s] != 0) continue;
      n++; int from = 0, to = 0, best = s; long red = 0; q[to++] = s; id[s] = n;
      while (from < to) { int i = q[from++], x = i % w; if (far[i] > far[best]) best = i; if (R(px[i]) > 200 && G(px[i]) < 120 && B(px[i]) < 170) red++;
        if (x > 0 && id[i - 1] == 0) { id[i - 1] = n; q[to++] = i - 1; } if (x < w - 1 && id[i + 1] == 0) { id[i + 1] = n; q[to++] = i + 1; }
        if (i >= w && id[i - w] == 0) { id[i - w] = n; q[to++] = i - w; } if (i < w * (h - 1) && id[i + w] == 0) { id[i + w] = n; q[to++] = i + w; } }
      if (to < w * h / 90 || red > to / 2 || far[best] < 3 * w / 45) continue;   // a sliver, or a road
      Plots.Add(new Plot { Id = n, Area = to, X = best % w, Y = best / w, Far = far[best] / 3 });
    }
    int mid = 0; for (int r = 0; r < 12 && mid <= 0; r++) mid = id[(h / 2) * w + w / 2 + r];
    foreach (var p in Plots) p.Mine = p.Id == mid && p.Area < w * h / 3;
    Plots.Sort(delegate(Plot a, Plot b) { return (Math.Pow(a.X - w / 2, 2) + Math.Pow(a.Y - h / 2, 2)).CompareTo(Math.Pow(b.X - w / 2, 2) + Math.Pow(b.Y - h / 2, 2)); });
  }
  double Ink(int x, int y, int hw, int hh) { int a = Math.Max(0, x - hw), b = Math.Min(w, x + hw), c = Math.Max(0, y - hh), d = Math.Min(h, y + hh); return (ink[d * (w + 1) + b] - ink[c * (w + 1) + b] - ink[d * (w + 1) + a] + ink[c * (w + 1) + a]) / Math.Max(1, (b - a) * (d - c)); }
  // The calmest place in the plot that holds the number whole.
  Point Calm(Plot p, int hw, int hh) {
    double best = 1e9; var at = new Point(p.X, p.Y);
    for (int y = hh + 4; y < h - hh - 4; y += 3) for (int x = hw + 4; x < w - hw - 4; x += 3) { if (id[y * w + x] != p.Id || far[y * w + x] < 3 * hh) continue;
      if (id[(y - hh) * w + x - hw] != p.Id || id[(y - hh) * w + x + hw] != p.Id || id[(y + hh) * w + x - hw] != p.Id || id[(y + hh) * w + x + hw] != p.Id) continue;
      double v = Ink(x, y, hw + 6, hh + 5) - Math.Min(far[y * w + x] / 3.0, 60) / 60; if (v < best) { best = v; at = new Point(x, y); } }
    return at;
  }
  void Write(Graphics g, string s, Point at, float size, Color c) {
    using (var path = new GraphicsPath()) using (var form = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center }) using (var halo = new Pen(Color.White, size / 3.4f) { LineJoin = LineJoin.Round }) using (var ink2 = new SolidBrush(c)) using (var f = new FontFamily("Arial")) {
      path.AddString(s, f, 1, size, new PointF(at.X, at.Y + size * 0.06f), form); g.DrawPath(halo, path); g.FillPath(ink2, path); }
  }
  public string Draw(string number) {
    float u = w / 640f; var taken = new List<Rectangle>(); Plot mine = Plots.Find(delegate(Plot p) { return p.Mine; });
    using (var o = new Bitmap(w, h, PixelFormat.Format24bppRgb)) using (var g = Graphics.FromImage(o)) {
      g.DrawImage(src, 0, 0, w, h); g.SmoothingMode = SmoothingMode.AntiAlias;
      foreach (var p in Plots) { string s = p.Mine ? number : p.Number; if (String.IsNullOrEmpty(s)) continue;
        float size = (p.Mine ? 17 : 13) * u; int hw = (int)(size * 0.3 * s.Length + 3), hh = (int)(size * 0.5); var at = Calm(p, hw, hh);
        Write(g, s, at, size, Color.FromArgb(20, 50, 170)); taken.Add(new Rectangle(at.X - hw - 4, at.Y - hh - 4, 2 * hw + 8, 2 * hh + 8)); }
      if (mine == null && !String.IsNullOrEmpty(number)) Write(g, number, new Point((int)(w / 2 - 30 * u), h / 2), 17 * u, Color.FromArgb(20, 50, 170));
      // Every direction round the property's own building is tried, for a plot may hold several (29.12.2026): the picture's middle is the
      // address. The tip stops just outside the plot, where its edge is near the building, over the least that is written there.
      float cx = w / 2f, cy = h / 2f, len = 80 * u, tipX = cx + 34 * u, tipY = cy; double angle = 0, least = 1e9;
      if (mine != null) for (int turn = 0; turn < 3 && least > 1e8; turn++) { double limit = turn == 0 ? 90 * u : turn == 1 ? 160 * u : w;
        for (int a = 0; a < 360; a += 5) { double ax = Math.Cos(a * Math.PI / 180), ay = Math.Sin(a * Math.PI / 180); double r = 0; int last = -1;
          for (r = 0; r < w; r++) { int x = (int)(cx + ax * r), y = (int)(cy + ay * r); if (x < 0 || y < 0 || x >= w || y >= h) break; if (id[y * w + x] == mine.Id) last = (int)r; }
          if (last < 0 || last > limit) continue; double tip = last + 7 * u, cost = Math.Abs(ay) * 1.5 + last / (12.0 * u); bool ok = true;
          for (double t = 0; t <= len + 6 * u && ok; t += 4) { int x = (int)(cx + ax * (tip + t)), y = (int)(cy + ay * (tip + t)); if (x < 10 * u || y < 10 * u || x > w - 10 * u || y > h - 10 * u) { ok = false; break; }
            cost += Ink(x, y, (int)(9 * u), (int)(9 * u)) / 12; foreach (var k in taken) if (k.IntersectsWith(new Rectangle((int)(x - 11 * u), (int)(y - 11 * u), (int)(22 * u), (int)(22 * u)))) ok = false; }
          if (ok && cost < least) { least = cost; angle = a; tipX = (float)(cx + ax * tip); tipY = (float)(cy + ay * tip); } } }
      double co = Math.Cos(angle * Math.PI / 180), si = Math.Sin(angle * Math.PI / 180); float[,] f = { { 0, 0 }, { 20, -11 }, { 20, -5 }, { 80, -5 }, { 80, 5 }, { 20, 5 }, { 20, 11 } }; var pts = new PointF[7];
      for (int i = 0; i < 7; i++) pts[i] = new PointF((float)(tipX + (f[i, 0] * co - f[i, 1] * si) * u), (float)(tipY + (f[i, 0] * si + f[i, 1] * co) * u));
      using (var white = new Pen(Color.White, 6 * u) { LineJoin = LineJoin.Miter }) g.DrawPolygon(white, pts); g.FillPolygon(Brushes.Black, pts);
      using (var ms = new MemoryStream()) { o.Save(ms, ImageFormat.Png); return Convert.ToBase64String(ms.ToArray()); } }
  }
}
'@
}
# $known: the plot's number from the check of the plans, for when the site itself gives none.
function Get-LocationMap([string]$search, [string]$known) {
    $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $edge) { throw "Edge was not found" }
    $dir = Join-Path ([IO.Path]::GetTempPath()) ("shuma-map-" + [Guid]::NewGuid().ToString("N"))
    $null = New-Item -ItemType Directory -Path $dir
    $proc = $null; $ws = $null
    try {
        $proc = Start-Process -FilePath $edge -PassThru -ArgumentList @("--headless=new", "--no-first-run", "--no-default-browser-check", "--disable-extensions", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--remote-debugging-port=0", "--window-size=1500,900", ('--user-data-dir="' + $dir + '"'), "about:blank")
        $portFile = Join-Path $dir "DevToolsActivePort"
        for ($i = 0; $i -lt 120 -and -not (Test-Path $portFile); $i++) { Start-Sleep -Milliseconds 500 }
        Start-Sleep -Milliseconds 500
        $port = [int](Get-Content -LiteralPath $portFile -TotalCount 1)
        $tab = @((Invoke-WebRequest -UseBasicParsing -Uri "http://127.0.0.1:$port/json" -TimeoutSec 40).Content | ConvertFrom-Json | ForEach-Object { $_ } | Where-Object { $_.type -eq "page" })[0]
        $ws = New-Object Net.WebSockets.ClientWebSocket
        $stop = New-Object Threading.CancellationTokenSource; $stop.CancelAfter(360000)   # never longer than this
        $null = $ws.ConnectAsync([Uri]$tab.webSocketDebuggerUrl, $stop.Token).GetAwaiter().GetResult()
        $script:MapCall = 0
        $cdp = {
            param([string]$method, [hashtable]$with = @{})
            $script:MapCall++; $n = $script:MapCall
            $out = [Text.Encoding]::UTF8.GetBytes((@{ id = $n; method = $method; params = $with } | ConvertTo-Json -Depth 6 -Compress))
            $null = $ws.SendAsync((New-Object ArraySegment[byte] (, $out)), [Net.WebSockets.WebSocketMessageType]::Text, $true, $stop.Token).GetAwaiter().GetResult()
            $buf = New-Object byte[] 65536
            while ($true) {
                $ms = New-Object IO.MemoryStream
                do { $r = $ws.ReceiveAsync((New-Object ArraySegment[byte] (, $buf)), $stop.Token).GetAwaiter().GetResult(); $ms.Write($buf, 0, $r.Count) } until ($r.EndOfMessage)
                $text = [Text.Encoding]::UTF8.GetString($ms.ToArray())
                if ($text -match ('^\{"id":' + $n + '[,}]')) { return $text }
            }
        }
        $ask = { param([string]$js) (((& $cdp "Runtime.evaluate" @{ expression = $js; returnByValue = $true }) | ConvertFrom-Json).result.result.value) }
        $click = { param([int]$x, [int]$y) foreach ($t in "mousePressed", "mouseReleased") { $null = & $cdp "Input.dispatchMouseEvent" @{ type = $t; x = $x; y = $y; button = "left"; clickCount = 1 } } }
        # a fixed page size, so the buttons and the mark are always in the same place
        $null = & $cdp "Emulation.setDeviceMetricsOverride" @{ width = 1460; height = 766; deviceScaleFactor = 2; mobile = $false }
        $null = & $cdp "Page.navigate" @{ url = $MapSite }
        # a slow computer gets the time it needs: up to a minute until the page and its search box are there
        for ($i = 0; $i -lt 60; $i++) { Start-Sleep -Seconds 1; if ((& $ask '(document.readyState==="complete"&&!!document.querySelector("input"))?"yes":""') -eq "yes") { break } }
        Start-Sleep -Seconds 8
        # the site's own answer to the search is kept beside, to tell an address it does not have from one that is slow to come
        $null = & $ask '(()=>{window.__said="";const keep=(u,t)=>{if(String(u).includes("/autocomplete"))window.__said=t};const f=window.fetch;window.fetch=async(...a)=>{const r=await f(...a);const u=a[0]&&a[0].url||a[0];if(String(u).includes("/autocomplete"))r.clone().text().then(t=>keep(u,t)).catch(()=>0);return r};const o=XMLHttpRequest.prototype.open;XMLHttpRequest.prototype.open=function(m,u,...x){this.addEventListener("load",()=>{try{keep(u,this.responseText)}catch(e){}});return o.call(this,m,u,...x)};return 1})()'
        Set-MapStep "search"
        & $click 720 38
        $null = & $cdp "Input.insertText" @{ text = $search }
        Start-Sleep -Seconds 4
        if ((& $ask '(()=>{try{const r=JSON.parse(window.__said);return Array.isArray(r.results)&&!r.results.some(x=>x.type==="address")?"none":""}catch(e){return ""}})()') -eq "none") { throw "no such address on the map's site" }
        & $click 780 135          # the first result
        $found = ""
        for ($i = 0; $i -lt 25 -and -not $found; $i++) {
            Start-Sleep -Seconds 1
            # the site's own words for the address it marked, from the panel that opens beside the map
            $found = [string](& $ask '(()=>{const t=document.body.innerText,i=t.indexOf("\u05ea\u05d5\u05e6\u05d0\u05d5\u05ea \u05d7\u05d9\u05e4\u05d5\u05e9 \u05db\u05ea\u05d5\u05d1\u05ea");if(i<0)return "";const l=t.slice(i).split("\n").map(s=>s.trim()).filter(Boolean),k=l.indexOf("\u05db\u05ea\u05d5\u05d1\u05ea");return k<0?"":(l[k+1]||"")})()')
        }
        if (-not $found) { throw "the site marked no address" }
        Start-Sleep -Seconds 3
        $at = [string](& $ask 'location.href')
        if ($at -notmatch '[?&]c=(-?[\d.]+)(?:,|%2C)(-?[\d.]+)') { throw "the site gave no place" }
        $c = $Matches[1] + "," + $Matches[2]
        $said = {
            param([string]$label)
            # two plans with two numbers at one place: no number is better than a guess
            $number = [string](& $ask ('(()=>{const l=document.body.innerText.split("\n").map(s=>s.trim()).filter(Boolean),v=new Set();l.forEach((s,i)=>{if(s==="' + $label + ':")v.add(l[i+1]);else if(s.startsWith("' + $label + ': "))v.add(s.slice(6).trim())});return v.size===1?[...v][0]:v.size?"many":""})()'))
            $any = [bool]$number
            if ($number -notmatch '^[\u05d0-\u05ea\w/.-]{1,12}$' -or $number -in "0", "many") { $number = "" }
            return @{ number = $number; any = $any }
        }
        # Clicks the address on a layer and reads what the site says of the land there. The search left the address in the middle
        # of what its side panel does not cover, so it is that far from the middle of the page; at this scale, half as far.
        $land = {
            param([int]$layer, [string]$label)
            $null = & $cdp "Page.navigate" @{ url = ($MapSite + "?z=12&c=$c&lay=$layer") }
            Start-Sleep -Seconds 12
            # on a slow computer the map is drawn later and the first click is lost: the click is given again, up to four times
            $place = ""
            for ($try = 0; $try -lt 4 -and -not $place; $try++) {
                & $click 638 403   # the panel is 370 wide, the header 80 high
                for ($i = 0; $i -lt 10; $i++) {
                    Start-Sleep -Seconds 1
                    $url = [string](& $ask 'location.href')
                    if ($url -match '[?&]bs=[^&]*?(?:\||%7C)(-?[\d.]+)(?:,|%2C)(-?[\d.]+)') { $place = $Matches[1] + "," + $Matches[2]; break }
                }
            }
            Start-Sleep -Seconds 2
            # the panel with the number opens after the mark, and on a slow computer much after it
            for ($i = 0; $i -lt 6; $i++) { $r = & $said $label; if ($r.any -or -not $place) { break }; Start-Sleep -Seconds 2 }
            return @{ place = $place; number = $r.number; any = $r.any }
        }
        Set-MapStep "plot"
        $layer = 15; $plot = ""
        $r = & $land 15 '\u05d7\u05dc\u05e7\u05d4'                       # a registered parcel
        if (-not $r.any) { $layer = 11; $r = & $land 11 '\u05de\u05d2\u05e8\u05e9' }   # a plan's plot
        if (-not $r.place) { throw "the site did not answer the click" }
        $plot = $r.number   # written beside the arrow: the site writes no plot numbers, and its parcel numbers are pale on the photo
        if ($layer -eq 11 -and -not $plot -and $known) { $plot = $known }
        $photo = if ($layer -eq 15) { "&b=2&sb=20" } else { "" }   # the aerial photo with the streets' names
        # the same place again, now in the middle and without the mark
        # The plots are drawn over the map later than the map itself, and on the slow computer a map went out with no plots at all
        # (31.12.2026). They are waited for until they are seen on the picture; a map without them is never sent.
        Set-MapStep "waiting for the plots"; Add-PlotMap
        $stop.CancelAfter(330000); $map = $null
        for ($go = 0; $go -lt 2 -and -not $map; $go++) {
            $null = & $cdp "Page.navigate" @{ url = ($MapSite + "?z=12&c=" + $r.place + "&lay=$layer$photo") }
            $null = & $cdp "Input.dispatchMouseEvent" @{ type = "mouseMoved"; x = 700; y = 20 }
            $wait = [Diagnostics.Stopwatch]::StartNew(); $seen = $false; Start-Sleep -Seconds 14
            while ($wait.Elapsed.TotalSeconds -lt 90) {
                $shot = (& $cdp "Page.captureScreenshot" @{ format = "png"; clip = @{ x = 410; y = 183; width = 640; height = 400; scale = 1 } })
                if ($shot -notmatch '"data":"([A-Za-z0-9+/=]+)"') { throw "no picture" }
                $now = New-Object PlotMap $Matches[1]
                # one plot over the whole picture is a map with no lines on it
                $drawn = $now.Plots.Count -ge 2 -or @($now.Plots | Where-Object { $_.Mine }).Count -gt 0
                if ($drawn -and $seen) { $map = $now; break }   # seen twice: the rest of the picture has come too
                $seen = $drawn; Start-Sleep -Seconds 4
            }
        }
        if (-not $map) { throw "the plots were not drawn" }
        Set-MapStep "drawing"
        if ($layer -eq 11) {
            # The site no longer writes the plots' numbers on the map: each plot around is clicked, as a person does, and its number read.
            # On the slow computer this once took all the time there was, and the map itself was lost (29.12.2026): it has a time of
            # its own now, and whatever happens in it, the map goes on with the numbers that were read.
            try {
            $stop.CancelAfter($NumbersMs); $time = [Diagnostics.Stopwatch]::StartNew(); $before = [string](& $ask 'location.href')
            foreach ($p in @($map.Plots | Where-Object { -not $_.Mine } | Select-Object -First 8)) {
                if ($time.Elapsed.TotalSeconds -gt 50) { break }   # a map with fewer numbers is better than none
                & $click ([int](410 + $p.X / 2)) ([int](183 + $p.Y / 2))
                for ($i = 0; $i -lt 8; $i++) { Start-Sleep -Milliseconds 700; $now = [string](& $ask 'location.href'); if ($now -ne $before) { break } }
                if ($now -eq $before) { continue }
                $before = $now; Start-Sleep -Milliseconds 1500
                $p.Number = (& $said '\u05de\u05d2\u05e8\u05e9').number
                if ($p.Number -eq $plot) { $p.Number = "" }   # a large plot is the property's own, written once
            }
            } catch { }
        }
        return @{ found = $found; png = $map.Draw($plot); plot = $plot; layer = $layer }
    } finally {
        if ($ws) { try { $ws.Dispose() } catch { } }
        Close-MapBrowsers (Split-Path -Leaf $dir)   # this run's own folder, so no other Edge window is touched
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# The courier runs by itself every five minutes, apart from the agent's runs, so papers never wait for a browser job.
$BuildingTask = "ShumaBuildingFiles"
$BuildingLog = Join-Path $PSScriptRoot "building-last.txt"
$BuildingErr = Join-Path $PSScriptRoot "building-error.txt"   # kept until the agent has seen it
if ($Command -eq "building-task") {
    # makes the Windows task when it is missing; prints "on" and how its last run ended
    try {
        if (-not (Test-Path $CompsKeyFile)) { Write-Output "off (no key on this computer)"; exit 0 }
        if (-not (Get-ScheduledTask -TaskName $BuildingTask -ErrorAction SilentlyContinue)) {
            $act = New-ScheduledTaskAction -Execute "conhost.exe" -Argument ('--headless powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $PSCommandPath + '" building auto')
            $trg = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5)
            $set = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 1)
            $null = Register-ScheduledTask -TaskName $BuildingTask -Action $act -Trigger $trg -Settings $set -Description "Brings building files for the office system" -ErrorAction Stop
        }
        $last = if (Test-Path $BuildingLog) { (Get-Content -Raw -Encoding UTF8 $BuildingLog).Trim() } else { "not run yet" }
        Write-Output ("on; last run: " + $last)
        if (Test-Path $BuildingErr) {
            Write-Output ("error since your last look: " + (Get-Content -Raw -Encoding UTF8 $BuildingErr).Trim())
            Remove-Item -LiteralPath $BuildingErr -Force -ErrorAction SilentlyContinue
        }
    } catch { Write-Output ("off: " + $_.Exception.Message) }
    exit 0
}
if ($Command -eq "building") {
    $script:SlowDown = $false
    $ProgressPreference = "SilentlyContinue"   # the progress bar makes downloads many times slower
    if (-not (Test-Path $CompsKeyFile)) { Write-Output "none (no key on this computer)"; exit 0 }
    $auto = $Id -eq "auto"; $now = Get-Date
    if ($auto -and -not (Test-BuildingHours $now)) { exit 0 }
    # one courier at a time: two together would double the pace at the city's site
    $lock = New-Object Threading.Mutex($false, "Local\ShumaBuildingFiles")
    try { $mine = $lock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $mine = $true }
    if (-not $mine) { Write-Output "busy (already running)"; exit 0 }
    $said = New-Object Collections.Generic.List[string]
    function Say([string]$text) { $said.Add($text); Write-Output $text }
    function Save-Log { try { Set-Content -LiteralPath $BuildingLog -Encoding UTF8 -Value ((Get-Date -Format "dd/MM HH:mm") + " " + ($said -join "; ")) } catch { } }
    try {
        $cuts = 0
        for ($jobs = 0; $jobs -lt 5; $jobs++) {
          try {
            # "alone": this is the only courier here (the lock above), so a job of ours still marked running was cut: go on with it
            if ($auto -and -not (Test-BuildingHours (Get-Date))) { break }   # no new job once the Sabbath or a holiday is near
            $r = Call-Comps @{ op = "building_take"; alone = $true } | ConvertFrom-Json
            if (-not $r.jobId) { break }
            for ($i = 0; $r.step -and $i -lt 40; $i++) {
                Start-Sleep -Seconds 5   # a person's pace: the site refuses quick requests
                if ($r.step.kind -eq "page") { $body = @{ op = "building_page"; jobId = $r.jobId; pageBase64 = [string](Get-BuildingPage $r.step) } }
                elseif ($r.step.kind -eq "file") { $body = @{ op = "building_file"; jobId = $r.jobId; ok = [bool](Send-BuildingFile $r.step) } }
                else { throw "unknown step" }
                if ($script:SlowDown) { $body.slowDown = $true }
                $r = Call-Comps $body | ConvertFrom-Json
            }
            Say ("building " + $r.jobId + ": " + $r.state)
            if ($script:SlowDown) { break }   # the site asked to slow down: nothing more in this run
          } catch {
            # the line to the office system broke: a short rest, and the same job goes on from the page it stopped at
            $cuts++
            Set-Content -LiteralPath $BuildingErr -Encoding UTF8 -Value ((Get-Date -Format "dd/MM HH:mm") + " " + $_.Exception.Message) -ErrorAction SilentlyContinue
            if ($cuts -ge 3) { throw }
            Start-Sleep -Seconds 20
          }
        }
        # the location maps that wait: a map that did not come never stops the papers
        $maps = 0
        for (; $maps -lt 3; $maps++) {
            if ($auto -and -not (Test-BuildingHours (Get-Date))) { break }
            $last = if (Test-Path $MapMark) { try { ([string](Get-Content -Raw -Encoding UTF8 $MapMark)).Trim() } catch { "" } } else { "" }
            $r = Call-Comps @{ op = "map_take"; last = $last } | ConvertFrom-Json
            Remove-Item -LiteralPath $MapMark -Force -ErrorAction SilentlyContinue
            if (-not $r.jobId) { break }
            if (-not $r.search) { Say ("map " + $r.jobId + ": " + $r.state); continue }
            $m = $null; $why = ""; Set-MapStep "opening the site"
            try { $m = Get-LocationMap ([string]$r.search) ([string]$r.plot) } catch { $why = "line " + $_.InvocationInfo.ScriptLineNumber + ": " + $_.Exception.Message; Say ("map " + $r.jobId + ": " + $why) }
            $body = if ($m) { @{ op = "map_picture"; jobId = $r.jobId; found = [string]$m.found; contentBase64 = [string]$m.png } } else { @{ op = "map_fail"; jobId = $r.jobId; why = $why } }
            # a line that broke for a moment does not throw a finished map away
            for ($try = 1; ; $try++) {
                Set-MapStep ("sending, try " + $try)
                try { Say ("map " + $r.jobId + ": " + (Call-Comps $body | ConvertFrom-Json).state); break }
                catch {
                    Set-MapStep ("sending: " + $_.Exception.Message)
                    # a picture the system does not take is given back as a failure, and the other maps go on
                    if ($_.Exception.Message -match "400" -and $m) { $body = @{ op = "map_fail"; jobId = $r.jobId; why = "the picture was not taken" }; $m = $null; $try = 0; continue }
                    if ($try -ge 3) { throw }
                    if ($_.Exception.Message -match "409") { Say ("map " + $r.jobId + ": stopped"); break }
                    Start-Sleep -Seconds 15
                }
            }
            Remove-Item -LiteralPath $MapMark -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 5
        }
        if ($jobs -eq 0 -and $maps -eq 0) { Say "none" }
        Save-Log
    } catch {
        Say ("building error: " + $_.Exception.Message)
        Save-Log
        exit 1
    }
    exit 0
}
Write-Output "usage: plan-worker.ps1 update | hours | take | answer <id> <answer.json> [failed|retry] | say <kind> <message.json> | inbox | vault [dry|view] | comps ... | taba ... | building | building-task"
exit 2
