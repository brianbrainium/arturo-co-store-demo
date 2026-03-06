$BaseUrl = 'https://faithstorehouse.com/'
$MaxDepth = 2
$MaxFiles = 200
$OutputDir = Join-Path (Get-Location) 'faithstorehouse-clone'

$BaseUri   = [Uri]$BaseUrl
$SiteHost  = $BaseUri.Host
$Client = New-Object System.Net.WebClient
$Client.Headers['User-Agent'] = 'Mozilla/5.0 (Windows NT 10.0) AppleWebKit/537.36'
$Client.Headers['Accept'] = '*/*'

if (Test-Path $OutputDir) {
    Remove-Item -Recurse -Force $OutputDir
}
New-Item -ItemType Directory -Path $OutputDir | Out-Null

function Convert-ToLocalPath {
    param([string]$Url)
    $uri = [Uri]$Url
    $path = $uri.AbsolutePath.TrimStart('/')

    if ([string]::IsNullOrEmpty($path) -or $path -eq '/') {
        $path = 'index.html'
    }
    else {
        if ($path.EndsWith('/')) {
            $path = ($path.TrimEnd('/') + '/index.html')
        }
        elseif ($path -notmatch '\.[A-Za-z0-9]+$') {
            $path += '.html'
        }
    }

    return Join-Path (Join-Path $OutputDir $uri.Host) ($path -replace '/', '\\')
}

function Normalize-Url {
    param(
        [Uri]$Base,
        [string]$Href,
        [string]$SiteHost
    )

    if ([string]::IsNullOrWhiteSpace($Href)) {
        return $null
    }
    if ($Href -match '^\s*(#|javascript:|mailto:|tel:|data:)') {
        return $null
    }

    try {
        $uri = New-Object Uri($Base, $Href)
    }
    catch {
        return $null
    }

    if ($uri.Host -ne $SiteHost) {
        return $null
    }
    if ($uri.AbsolutePath -like '*/wp-admin/*') {
        return $null
    }

    return $uri.GetLeftPart([UriPartial]::Path).TrimEnd('/')
}

$queue = [System.Collections.Queue]::new()
$visited = @{}
$enqueued = @{}
$queue.Enqueue([PSCustomObject]@{ Url = $BaseUrl; Depth = 0 })
$enqueued[$BaseUrl] = $true

while ($queue.Count -gt 0) {
    if ($visited.Count -ge $MaxFiles) {
        break
    }

    $entry = $queue.Dequeue()
    $url = $entry.Url
    $depth = $entry.Depth

    if ($visited.ContainsKey($url)) {
        continue
    }
    $visited[$url] = $true

    try {
        $bytes = $Client.DownloadData($url)
    }
    catch {
        continue
    }

    if (-not $bytes -or $bytes.Length -eq 0) {
        continue
    }

    $localPath = Convert-ToLocalPath $url
    $dir = Split-Path $localPath -Parent
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    [System.IO.File]::WriteAllBytes($localPath, $bytes)

    $contentType = $Client.ResponseHeaders['Content-Type']
    $isText = $false
    $isCss = $false
    $uri = [Uri]$url
    $ext = [System.IO.Path]::GetExtension($uri.AbsolutePath).ToLowerInvariant()

    if ($contentType) {
        $isText = $contentType -like 'text/*' -or $contentType -like 'application/*'
        $isCss = $contentType -like '*text/css*'
    } else {
        $isText = $ext -in '.html', '.htm', '.php', '.css', '.js', '.xml', '.json'
        $isCss = $ext -eq '.css'
    }

    if (-not $isText -or $depth -ge $MaxDepth) {
        continue
    }

    try {
        $text = [Text.Encoding]::UTF8.GetString($bytes)
    }
    catch {
        continue
    }

    $hrefPattern = 'href\s*=\s*["''](?<u>[^"'']+)["'']'
    $srcPattern  = 'src\s*=\s*["''](?<u>[^"'']+)["'']'
    foreach ($m in [regex]::Matches($text, $hrefPattern)) {
        $u2 = Normalize-Url -Base $uri -Href $m.Groups['u'].Value -SiteHost $SiteHost
        if (-not $u2 -or $visited.ContainsKey($u2) -or $enqueued.ContainsKey($u2)) { continue }
        $enqueued[$u2] = $true
        if ($visited.Count + $queue.Count -lt $MaxFiles) {
            $queue.Enqueue([PSCustomObject]@{ Url = $u2; Depth = ($depth + 1) })
        }
    }

    foreach ($m in [regex]::Matches($text, $srcPattern)) {
        $u2 = Normalize-Url -Base $uri -Href $m.Groups['u'].Value -SiteHost $SiteHost
        if (-not $u2 -or $visited.ContainsKey($u2) -or $enqueued.ContainsKey($u2)) { continue }
        $enqueued[$u2] = $true
        if ($visited.Count + $queue.Count -lt $MaxFiles) {
            $queue.Enqueue([PSCustomObject]@{ Url = $u2; Depth = ($depth + 1) })
        }
    }

    if ($isCss) {
        $cssPattern = 'url\(([''\"]?)(?<u>[^"''\)]+)\1\)'
        foreach ($m in [regex]::Matches($text, $cssPattern)) {
            $raw = $m.Groups['u'].Value
            if ($raw -like 'data:*') { continue }
            $u2 = Normalize-Url -Base $uri -Href $raw -SiteHost $SiteHost
            if (-not $u2 -or $visited.ContainsKey($u2) -or $enqueued.ContainsKey($u2)) { continue }
            $enqueued[$u2] = $true
            if ($visited.Count + $queue.Count -lt $MaxFiles) {
                $queue.Enqueue([PSCustomObject]@{ Url = $u2; Depth = ($depth + 1) })
            }
        }
    }
}

Write-Output ('Downloaded files: ' + $visited.Count)
Write-Output ('Output: ' + $OutputDir)
