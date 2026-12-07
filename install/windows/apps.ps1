#!/usr/bin/env pwsh
# Windows 向け GUI アプリのインストール (winget)。
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (-not (Get-Variable DotfilesLibLoaded -Scope Script -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'lib.ps1') }

# 既定のソースは winget。winget-pkgs に無く Microsoft Store 配布のみのものは Source を明示する。
$Apps = @(
    @{ Id = 'Google.Chrome' }
    @{ Id = 'Google.JapaneseIME' }
    @{ Id = 'Discord.Discord' }
    @{ Id = '7zip.7zip' }
    @{ Id = 'Microsoft.VisualStudioCode' }
    @{ Id = 'Microsoft.PowerToys' }
    @{ Id = 'AgileBits.1Password' }
    @{ Id = 'Google.GoogleDrive' }
    @{ Id = '9NT1R1C2HH7J'; Source = 'msstore' } # ChatGPT
)

function Install-GuiApps {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-Warn 'winget が見つかりません。GUI アプリを手動で導入してください。'
        return
    }
    foreach ($app in $Apps) {
        $id = $app.Id
        $source = if ($app.ContainsKey('Source')) { $app.Source } else { 'winget' }
        winget list --id $id --exact --source $source --accept-source-agreements *> $null
        if ($LASTEXITCODE -eq 0) {
            Write-Step "$id is already installed. Skipping"
            continue
        }
        Write-Step "Installing $id via winget ($source)..."
        winget install --id $id --exact --source $source `
            --accept-package-agreements --accept-source-agreements
        # 1 つの失敗 (msstore の未サインイン等) で apply 全体を止めないよう、警告して続行する
        if ($LASTEXITCODE -ne 0) {
            Write-Warn "$id のインストールが終了コード $LASTEXITCODE で失敗しました。続行します。"
        }
    }
}

function Uninstall-OneDrive {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-Warn 'winget が見つかりません。OneDrive のアンインストールをスキップします。'
        return
    }
    # プリインストール版は ARP エントリで検出したいため --source は指定しない
    winget list --id Microsoft.OneDrive --exact --accept-source-agreements *> $null
    if ($LASTEXITCODE -ne 0) {
        Write-Step 'OneDrive はインストールされていないため、スキップします。'
        return
    }
    Write-Step 'OneDrive をアンインストールしています...'
    # 実行中だとアンインストーラが失敗することがあるため先に停止する
    Stop-Process -Name OneDrive -Force -ErrorAction SilentlyContinue
    winget uninstall --id Microsoft.OneDrive --exact --accept-source-agreements
    if ($LASTEXITCODE -ne 0) {
        Write-Warn "OneDrive のアンインストールが終了コード $LASTEXITCODE で失敗しました。続行します。"
    }
}

function Set-PowerToysSettings {
    # PowerToys の設定 JSON はバージョン間でスキーマが変わりうるうえ、一度も起動していないと存在しないため、
    # 直接書き換えず公式の設定 CLI (PowerToys.DSC.exe、v0.95.0 以降に同梱) を使う。
    $dscExe = @(
        (Join-Path $env:LOCALAPPDATA 'PowerToys\PowerToys.DSC.exe')
        (Join-Path $env:ProgramFiles 'PowerToys\PowerToys.DSC.exe')
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1

    if (-not $dscExe) {
        Write-Warn 'PowerToys.DSC.exe が見つかりません (PowerToys 未インストール、または v0.95.0 より古い可能性があります)。PowerToys の設定はスキップします。'
        return
    }

    # 有効/無効の切り替えだけなので、アプリ全体の設定を扱う "App" モジュールを使う。
    # キーは settings.json の enabled のキー名 (Hosts は Hosts File Editor)。
    # set は入力に無いキーを既定値に戻して全体を書き込み、未知のキーは黙って無視して exit 0 を返すため、
    # get で取った現在の設定の enabled だけを書き換えて全体を渡し、キーが無ければ (スキーマの変更) 適用しない
    $modules = @('FancyZones', 'PowerToys Run', 'Hosts', 'EnvironmentVariables')

    # DSC exe の起動失敗 (AppLocker 等) も警告に留め、後続のセットアップを止めない
    try {
        $current = & $dscExe get --resource 'settings' --module App
        if ($LASTEXITCODE -ne 0) {
            Write-Warn "PowerToys の設定取得が終了コード $LASTEXITCODE を返しました。PowerToys の設定画面から手動で有効化してください。"
            return
        }
        $state = ($current | Out-String) | ConvertFrom-Json
        $enabled = $state.settings.enabled
        $missing = @($modules | Where-Object { $null -eq $enabled.PSObject.Properties[$_] })
        if ($missing) {
            Write-Warn "PowerToys の設定に $($missing -join ', ') がありません。PowerToys の設定画面から手動で有効化してください。"
            return
        }
        foreach ($module in $modules) {
            $enabled.$module = $true
        }

        # Windows PowerShell 5.1 はネイティブ exe への引数内の " をエスケープせず、" を含む引数はスペースがあっても
        # 引用符で包まずに渡すため、そのままでは子プロセス側で引用符が剥がれ、スペースで分割される。
        # -Compress の出力でスペースが現れるのは文字列の中 ("PowerToys Run" 等) だけなので JSON の \u0020 に置き換え、
        # " は CommandLineToArgvW の規則 (" の直前の \ を倍にし、" を \" にする) でエスケープする
        $json = ($state | ConvertTo-Json -Depth 10 -Compress).Replace(' ', '\u0020')
        $config = $json -replace '(\\*)"', '$1$1\"'
        # set は適用後の設定と差分を stdout に出すだけなので捨てる
        & $dscExe set --resource 'settings' --module App --input $config | Out-Null
        if ($LASTEXITCODE -ne 0) {
            Write-Warn "PowerToys の設定適用が終了コード $LASTEXITCODE を返しました。PowerToys の設定画面から手動で有効化してください。"
            return
        }
        Write-Step 'PowerToys の FancyZones / PowerToys Run / Hosts File Editor / Environment Variables を有効化しました。'
    }
    catch {
        Write-Warn "PowerToys の設定適用に失敗しました。PowerToys の設定画面から手動で有効化してください: $($_.Exception.Message)"
    }
}

function Test-DefaultAppsAlreadySet {
    # UserChoice はハッシュ保護で書き込めないが、読み取りはできる。
    # 7-Zip は拡張子ごとに ProgId を持つが、.zip だけを代表として見る簡易判定にする。
    $browserProgId = Get-RegistryValueOrNull 'HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\http\UserChoice' 'ProgId'
    $zipProgId = Get-RegistryValueOrNull 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.zip\UserChoice' 'ProgId'

    $browserIsChrome = $browserProgId -like 'ChromeHTML*'
    $zipIs7Zip = $zipProgId -like '7-Zip.*'

    return ($browserIsChrome -and $zipIs7Zip)
}

function Open-DefaultAppsSettings {
    # 既定のブラウザ・展開ツールは UserChoice のハッシュ保護 (Windows 10/11 では UCPD ドライバも) により
    # スクリプトから設定できないため、設定アプリを開いてユーザーに選ばせる
    if (Test-DefaultAppsAlreadySet) {
        Write-Step '既定のブラウザ (Chrome) と展開ツール (7-Zip) は設定済みのため、既定アプリ設定はスキップします。'
        return
    }
    Write-Step '既定のアプリ設定を開きます。ブラウザは Chrome、展開ツールは 7-Zip に変更したい場合は選択してください。'
    try {
        Start-Process 'ms-settings:defaultapps'
    }
    catch {
        Write-Warn "既定のアプリ設定を開けませんでした: $($_.Exception.Message)"
    }
}

function Find-GoogleJapaneseInputTip {
    # 登録済みの日本語 (LCID 0411) の IME (TSF の TIP) のうち、説明文字列に "Google" を含むものを、
    # InputMethodTips の形式 "0411:{CLSID}{ProfileGUID}" で返す。説明文字列は TIP キー直下、または言語プロファイル配下の
    # 既定値 / Description 値のいずれかに入っている。32bit の COM 登録もありうるため WOW6432Node も見る。
    foreach ($root in 'HKLM:\SOFTWARE\Microsoft\CTF\TIP', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\CTF\TIP') {
        foreach ($profileKey in Get-ChildItem "$root\*\LanguageProfile\0x00000411\*" -ErrorAction SilentlyContinue) {
            # Name は "HKEY_LOCAL_MACHINE\...\TIP\{CLSID}\LanguageProfile\0x00000411\{ProfileGUID}"
            $clsid = ($profileKey.Name -split '\\')[-4]
            $tipKey = Get-Item "$root\$clsid"
            $descriptions = @($profileKey, $tipKey) | ForEach-Object { $_.GetValue(''); $_.GetValue('Description') }
            if ($descriptions | Where-Object { $_ -like '*Google*' }) {
                return "0411:$clsid$($profileKey.PSChildName)".ToUpperInvariant()
            }
        }
    }
    return $null
}

function Set-DefaultInputMethod {
    # 言語リストに日本語と Google 日本語入力が無ければ足し、既定の入力方式にする。
    # 既定の入力方式は UserChoice の保護対象外で、International モジュールの cmdlet で設定できる。
    if (-not (Get-Command Set-WinDefaultInputMethodOverride -ErrorAction SilentlyContinue)) {
        Write-Warn 'Set-WinDefaultInputMethodOverride が見つかりません (International モジュール無し)。IME の設定をスキップします。'
        return
    }
    try {
        $googleTip = Find-GoogleJapaneseInputTip
        if (-not $googleTip) {
            Write-Warn 'Google 日本語入力の IME が登録されていません (Google.JapaneseIME の導入に失敗した可能性があります)。IME の設定をスキップします。'
            return
        }

        $languages = Get-WinUserLanguageList
        # 日本語版の Windows では LanguageTag が ja-JP ではなく ja になることがある
        $japanese = $languages | Where-Object { $_.LanguageTag -in @('ja', 'ja-JP') } | Select-Object -First 1
        if (-not $japanese) {
            $languages.Add('ja-JP')
            $japanese = $languages[$languages.Count - 1]
        }
        if ($japanese.InputMethodTips -notcontains $googleTip) {
            $japanese.InputMethodTips.Add($googleTip)
            Set-WinUserLanguageList -LanguageList $languages -Force
            Write-Step "日本語の入力方式に Google 日本語入力を追加しました ($googleTip)"
        }

        $current = Get-WinDefaultInputMethodOverride -ErrorAction SilentlyContinue
        if ($current -and $current.InputMethodTip -eq $googleTip) {
            Write-Step '既定の入力方式は既に Google 日本語入力のため、スキップします。'
            return
        }
        Set-WinDefaultInputMethodOverride -InputTip $googleTip
        Write-Step "既定の入力方式を Google 日本語入力に設定しました ($googleTip)"
    }
    catch {
        Write-Warn "IME の設定に失敗しました: $($_.Exception.Message)"
    }
}

function Main {
    # GUI アプリの導入は時間がかかり対話を伴いうるため、CI ではスキップする
    if ($env:CI) {
        Write-Step 'CI 環境のため GUI アプリ導入・設定をスキップします。'
        return
    }
    Uninstall-OneDrive
    Install-GuiApps
    Set-PowerToysSettings
    Open-DefaultAppsSettings
    Set-DefaultInputMethod
}

Main
