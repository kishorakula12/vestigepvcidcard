param(
    [string]$BaseUrl = "https://thunderous-heliotrope-4bca0f.netlify.app",
    [string]$OutputRoot = ".",
    [int]$MaxPages = 500
)

Add-Type -AssemblyName System.Web

function Join-Url {
    param([string]$base, [string]$relative)
    try {
        if ([string]::IsNullOrWhiteSpace($relative)) { return $null }
        if ($relative -match '^(mailto:|tel:|javascript:)') { return $null }
        if ($relative -match '^//') {
            $u = [Uri]::new((([Uri]$base).Scheme + ":" + $relative))
            return $u.AbsoluteUri
        }
        $uri = [Uri]::new([Uri]$base, $relative)
        return $uri.AbsoluteUri
    } catch { return $null }
}

function Normalize-AssetPath {
    param([string]$urlPath)
    $clean = $urlPath -replace "[#?].*$", ""
    if ([string]::IsNullOrWhiteSpace($clean)) { return $null }
    return $clean
}

function Url-To-LocalPath {
    param([Uri]$uri, [string]$outputRoot)
    $path = $uri.AbsolutePath
    if ([string]::IsNullOrWhiteSpace($path) -or $path -eq "/") {
        $local = Join-Path $outputRoot "index.html"
        return $local
    }
    if ($path.EndsWith('/')) {
        $localDir = Join-Path $outputRoot ($path.TrimStart('/') )
        $null = New-Item -ItemType Directory -Force -Path $localDir | Out-Null
        return (Join-Path $localDir "index.html")
    } else {
        $local = Join-Path $outputRoot ($path.TrimStart('/'))
        $localDir = Split-Path $local -Parent
        if ($localDir) { $null = New-Item -ItemType Directory -Force -Path $localDir | Out-Null }
        return $local
    }
}

function Save-Url {
    param([string]$url, [string]$localPath)
    try {
        Write-Host "Downloading: $url -> $localPath"
        $resp = Invoke-WebRequest -UseBasicParsing -Uri $url -TimeoutSec 60 -ErrorAction Stop
        if ($resp.ParsedHtml -and $resp.ParsedHtml.body -and $resp.ContentLength -eq $null) {
            Set-Content -LiteralPath $localPath -Value $resp.RawContent -Encoding UTF8
        } else {
            $bytes = $resp.Content
            if ($resp.Headers["Content-Type"] -match "text|json|javascript|xml|svg|css|html" -or ($bytes -is [string])) {
                Set-Content -LiteralPath $localPath -Value $resp.Content -Encoding UTF8
            } else {
                [IO.File]::WriteAllBytes($localPath, $resp.Content)
            }
        }
        return $resp
    } catch {
        Write-Warning "Failed: $url - $_"
        return $null
    }
}

function Extract-Links {
    param([string]$baseUrl, [string]$content, [string]$contentType)
    $results = New-Object System.Collections.Generic.List[string]

    if (-not $content) { return $results }

    $add = {
        param($link)
        if ([string]::IsNullOrWhiteSpace($link)) { return }
        $full = Join-Url -base $baseUrl -relative $link
        if ($null -ne $full) { $results.Add($full) }
    }

    if ($contentType -match "html" -or $content -match "<html" ) {
        $regex = '(?:href|src)\s*=\s*(["\''])(.*?)\1'
        [regex]::Matches($content, $regex, 'IgnoreCase') | ForEach-Object { & $add $_.Groups[2].Value }

        $cssUrl = 'url\((?:\s*[\"\'']?)(.*?)(?:[\"\'']?\s*)\)'
        [regex]::Matches($content, $cssUrl, 'IgnoreCase') | ForEach-Object { & $add $_.Groups[1].Value }
    }
    elseif ($contentType -match "css") {
        $cssUrl = 'url\((?:\s*[\"\'']?)(.*?)(?:[\"\'']?\s*)\)'
        [regex]::Matches($content, $cssUrl, 'IgnoreCase') | ForEach-Object { & $add $_.Groups[1].Value }
    }

    return $results
}

$baseUri = [Uri]$BaseUrl
$baseHost = $baseUri.Host
$scheme = $baseUri.Scheme

$queue = New-Object System.Collections.Generic.Queue[string]
$visited = New-Object System.Collections.Generic.HashSet[string]
$assetVisited = New-Object System.Collections.Generic.HashSet[string]

$queue.Enqueue($BaseUrl)

$pagesDownloaded = 0
while ($queue.Count -gt 0 -and $pagesDownloaded -lt $MaxPages) {
    $current = $queue.Dequeue()
    if ($visited.Contains($current)) { continue }
    $visited.Add($current) | Out-Null

    try {
        $uri = [Uri]$current
    } catch { continue }

    if ($uri.Host -ne $baseHost -or $uri.Scheme -ne $scheme) { continue }

    $localPath = Url-To-LocalPath -uri $uri -outputRoot $OutputRoot
    $resp = Save-Url -url $current -localPath $localPath
    if ($null -eq $resp) { continue }

    $pagesDownloaded++
    $contentType = ""
    if ($resp.Headers["Content-Type"]) { $contentType = $resp.Headers["Content-Type"] }
    $content = $resp.Content

    $links = Extract-Links -baseUrl $current -content $content -contentType $contentType

    foreach ($link in $links) {
        try { $u = [Uri]$link } catch { continue }
        if ($u.Host -ne $baseHost) { continue }
        $ext = [IO.Path]::GetExtension($u.AbsolutePath).ToLowerInvariant()
        $isPage = $ext -in @(".html", "") -or $u.AbsolutePath.EndsWith('/')
        if ($isPage) {
            if (-not $visited.Contains($u.AbsoluteUri)) { $queue.Enqueue($u.AbsoluteUri) }
        } else {
            $assetPath = Normalize-AssetPath -urlPath $u.PathAndQuery
            if ($null -eq $assetPath) { continue }
            $assetUrl = (Join-Url -base $current -relative $assetPath)
            if ($null -eq $assetUrl) { continue }
            if ($assetVisited.Add($assetUrl)) {
                $assetUri = [Uri]$assetUrl
                $localAsset = Url-To-LocalPath -uri $assetUri -outputRoot $OutputRoot
                if ($localAsset.EndsWith("index.html") -and $assetUri.AbsolutePath -notmatch '/$') {
                    $localAsset = Join-Path $OutputRoot ($assetUri.AbsolutePath.TrimStart('/'))
                    $dir = Split-Path $localAsset -Parent
                    if ($dir) { $null = New-Item -ItemType Directory -Force -Path $dir | Out-Null }
                }
                Save-Url -url $assetUrl -localPath $localAsset | Out-Null
            }
        }
    }
}

Write-Host "Done. Pages downloaded: $pagesDownloaded, Assets downloaded: $($assetVisited.Count)"
