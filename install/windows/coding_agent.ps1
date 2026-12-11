#!/usr/bin/env pwsh
# Windows 向けコーディングエージェント CLI と、その設定が使う Node.js のインストール。macOS / Linux は mise の global config (dot_config/mise) で入れる。
# CLI の版はテンプレートが .chezmoidata.toml の coding_agents から CLAUDE_CODE_VERSION / CODEX_VERSION / AGY_VERSION で渡す。
# Renovate が公開から 7 日の猶予を経て上げた版だけを入れるため、最新版を取る公式インストーラーの既定と `<cmd> update` は使わない
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (-not (Get-Variable DotfilesLibLoaded -Scope Script -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'lib.ps1') }

function Get-WindowsArch {
    # 32bit の PowerShell から呼ばれても OS のアーキテクチャを見る
    $arch = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
    switch ($arch) {
        'AMD64' { 'x64' }
        'ARM64' { 'arm64' }
        default { throw "Unsupported CPU architecture: $arch" }
    }
}

# GitHub release の zip を取得し、GitHub が asset ごとに返す sha256 digest で検証して、展開した実行ファイルのパスを返す。
# 呼び出し元は使い終えたら、返したパスの親ディレクトリを消す
function Get-GitHubReleaseExecutable([string]$Repo, [string]$Tag, [string]$Asset, [string]$Executable) {
    # CI の共有 IP では無認証の rate limit (60 req/h) に当たりうるので、token があれば使う
    $headers = @{}
    if ($env:GITHUB_TOKEN) { $headers.Authorization = "Bearer $env:GITHUB_TOKEN" }
    $release = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/tags/$Tag" -Headers $headers
    $meta = $release.assets | Where-Object name -EQ $Asset
    if (-not $meta) { throw "$Asset is not in the $Tag release of $Repo" }

    $dir = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
    New-Item -ItemType Directory -Path $dir | Out-Null
    $zip = Join-Path $dir $Asset
    try {
        Invoke-WebRequest -Uri $meta.browser_download_url -OutFile $zip -UseBasicParsing
        $actual = 'sha256:' + (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
        if ($actual -ne $meta.digest) {
            throw "Checksum mismatch for $Asset ($Repo $Tag): expected $($meta.digest), got $actual"
        }
        Expand-Archive -Path $zip -DestinationPath $dir -Force
    }
    catch {
        Remove-Item $dir -Recurse -Force
        throw
    }
    Join-Path $dir $Executable
}

function Install-ClaudeCode([string]$Version) {
    Write-Step "Installing Claude Code $Version..."
    # 公式インストーラー (install.ps1) は、指定した版を入れる前に最新版の claude.exe を取得して実行するので、指定の版の claude.exe に入れさせる
    $exe = Get-GitHubReleaseExecutable 'anthropics/claude-code' "v$Version" "claude-win32-$(Get-WindowsArch).zip" 'claude.exe'
    try {
        & $exe install $Version
        if ($LASTEXITCODE -ne 0) { throw "claude install failed: exit code $LASTEXITCODE" }
    }
    finally {
        Remove-Item (Split-Path $exe) -Recurse -Force
    }
}

function Install-Codex([string]$Version) {
    Write-Step "Installing Codex CLI $Version..."
    # インストーラーは CODEX_RELEASE の版を入れ、導入済みなら置き換える。端末があると最後に "Start Codex now?" と聞き、y なら apply の途中で
    # codex を起動するので、CODEX_NON_INTERACTIVE で聞かせない。このスクリプトの Set-StrictMode / $ErrorActionPreference='Stop' は子スコープに
    # 継承され、それを想定していない外部のインストーラを失敗させうるため、別プロセスで実行する
    powershell -NoProfile -ExecutionPolicy Bypass -Command "`$env:CODEX_RELEASE = '$Version'; `$env:CODEX_NON_INTERACTIVE = '1'; irm https://chatgpt.com/codex/install.ps1 | iex"
    if ($LASTEXITCODE -ne 0) { throw "Codex installer failed: exit code $LASTEXITCODE" }
}

function Install-AntigravityCli([string]$Version) {
    Write-Step "Installing Antigravity CLI $Version..."
    # 自己更新を止め、固定した版に留める。agy はシェルを介さずにも起動されるのでユーザーの環境変数に置き、
    # 下の `agy install` から効くようこのプロセスにも置く
    [Environment]::SetEnvironmentVariable('AGY_CLI_DISABLE_AUTO_UPDATE', 'true', 'User')
    $env:AGY_CLI_DISABLE_AUTO_UPDATE = 'true'
    # 公式インストーラー (install.ps1) は版を指定できず、導入済みなら何もしない。公式と同じく %LOCALAPPDATA%\agy\bin\agy.exe に置き、
    # `agy install` に PATH を設定させる
    $exe = Get-GitHubReleaseExecutable 'google-antigravity/antigravity-cli' $Version "agy_cli_windows_$(Get-WindowsArch).zip" 'antigravity.exe'
    $binDir = Join-Path $env:LOCALAPPDATA 'agy\bin'
    try {
        New-Item -ItemType Directory -Force -Path $binDir | Out-Null
        $agy = Join-Path $binDir 'agy.exe'
        Copy-Item -Path $exe -Destination $agy -Force
        Unblock-File -Path $agy
        & $agy install
        $installExitCode = $LASTEXITCODE
    }
    finally {
        Remove-Item (Split-Path $exe) -Recurse -Force
    }
    # `agy install` は設定の警告でも非 0 を返すので、終了コードではなく、ユーザーの PATH に入ったかで成否を判定する
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User') -split ';' |
        ForEach-Object { [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\') }
    if ($userPath -notcontains $binDir) {
        throw "agy install did not add $binDir to the user PATH (exit code $installExitCode)"
    }
}

# コーディングエージェントの設定は MCP server を npx で起動する
function Install-NodeJs {
    # chezmoi から起動したこのプロセスの PATH は、Node.js の登録より前のままでありうるので、登録済みの PATH を足して探す。
    # winget の実行エイリアスの置き場は、winget.ps1 が PATH に足しても別プロセスのこのスクリプトには届かないので、ここでも足す
    $env:Path = @(
        [Environment]::GetEnvironmentVariable('Path', 'Machine')
        [Environment]::GetEnvironmentVariable('Path', 'User')
        (Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps')
        $env:Path
    ) -join ';'
    if (Get-Command npx -ErrorAction SilentlyContinue) {
        Write-Step 'npx is already available. Skipping Node.js installation.'
        return
    }
    Write-Step 'Installing Node.js LTS via winget...'
    winget install --id OpenJS.NodeJS.LTS --exact --source winget --accept-package-agreements --accept-source-agreements
    if ($LASTEXITCODE -ne 0) { throw "winget install OpenJS.NodeJS.LTS failed: exit code $LASTEXITCODE" }
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + $env:Path
    if (-not (Get-Command npx -ErrorAction SilentlyContinue)) { throw 'npx was not found after installing Node.js LTS.' }
}

function Main {
    foreach ($name in 'AGY_VERSION', 'CLAUDE_CODE_VERSION', 'CODEX_VERSION') {
        if (-not (Test-Path "env:$name")) { throw "$name is not set; it must be set by the caller." }
    }
    Write-Step '=== Installing coding agents ==='
    Install-AntigravityCli $env:AGY_VERSION
    Install-ClaudeCode $env:CLAUDE_CODE_VERSION
    Install-Codex $env:CODEX_VERSION
    Install-NodeJs
    Write-Step '=== All coding agents installed! ==='
}

Main
