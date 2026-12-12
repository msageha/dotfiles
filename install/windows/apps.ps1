#!/usr/bin/env pwsh
# Windows 向け GUI アプリのインストールと、既定で入る不要なアプリの削除。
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
    @{ Id = 'Anthropic.Claude' }
    @{ Id = '9NT1R1C2HH7J'; Source = 'msstore' } # ChatGPT
    @{ Id = 'Microsoft.PowerShell' }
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

# Mole for Windows (有料のクリーンアップ・アンインストールツール) は winget / Scoop に無く、配布元 mole.fit の
# Velopack 製インストーラーで入れる。インストーラーは別ホストの CDN から配られるため、mole.fit の運営会社の署名を確かめてから実行する
$MoleSigner = 'Faberon Technology Limited'

# Windows に既定で入る (初回サインイン時に Store から入るものを含む) アプリのうち使わないもの。OneDrive は Appx ではないので別に消す。
# Get-AppxPackage -Name に渡すパッケージ名 (ワイルドカード可)。現在のユーザーから消すので管理者権限は要らない。
# 消すと OS の機能が壊れるもの (Store・Edge・問い合わせ・Xbox の認証や UI の部品等) と、使うもの (フォト・メディアプレーヤー・
# Terminal・カメラ) は入れない
$PreinstalledAppxApps = @(
    'Clipchamp.Clipchamp'
    'Microsoft.549981C3F5F10' # Cortana
    'Microsoft.BingNews'
    'Microsoft.BingSearch'
    'Microsoft.BingWeather'
    'Microsoft.Copilot'
    'Microsoft.GamingApp' # Xbox
    'Microsoft.Getstarted' # ヒント
    'Microsoft.M365Companions'
    'Microsoft.MicrosoftJournal'
    'Microsoft.MicrosoftOfficeHub' # Microsoft 365 Copilot
    'Microsoft.MicrosoftPCManager'
    'Microsoft.MicrosoftPowerBIForWindows'
    'Microsoft.MicrosoftSolitaireCollection'
    'Microsoft.MicrosoftStickyNotes'
    'Microsoft.MSPaint' # ペイント 3D
    'Microsoft.Office.OneNote'
    'Microsoft.OutlookForWindows'
    'Microsoft.Paint'
    'Microsoft.PCManager'
    'Microsoft.People'
    'Microsoft.PowerAutomateDesktop'
    'Microsoft.ScreenSketch' # Snipping Tool (Win+Shift+S も使えなくなる)
    'Microsoft.Todos'
    'Microsoft.Windows.AIHub'
    'Microsoft.Windows.DevHome'
    'Microsoft.WindowsAlarms' # クロック
    'Microsoft.WindowsCalculator'
    'Microsoft.windowscommunicationsapps' # メールとカレンダー
    'Microsoft.WindowsFeedbackHub'
    'Microsoft.WindowsMaps'
    'Microsoft.WindowsNotepad'
    'Microsoft.WindowsSoundRecorder'
    'Microsoft.XboxGameOverlay'
    'Microsoft.XboxGamingOverlay' # Game Bar
    'Microsoft.YourPhone' # スマートフォン連携
    'MicrosoftCorporationII.MicrosoftFamily'
    'MicrosoftCorporationII.QuickAssist'
    'MicrosoftWindows.CrossDevice' # スマートフォン連携が使うモバイル デバイスとの連携
    'MSTeams'
    # 地域・エディションによって入る他社のアプリ
    '4DF9E0F8.Netflix'
    'AdobeSystemsIncorporated.AdobePhotoshopExpress'
    'AmazonVideo.PrimeVideo'
    'BytedancePte.Ltd.TikTok'
    'Disney.37853FC22B2CE' # Disney+
    'Facebook.Instagram'
    'FACEBOOK.FACEBOOK'
    'king.com.CandyCrushSaga'
    'king.com.CandyCrushSodaSaga'
    '*LinkedInforWindows' # パッケージ名に publisher の接頭辞が付く
    'SpotifyAB.SpotifyMusic'
)

function Install-Mole {
    # Velopack はユーザー単位で入れ、HKCU の Uninstall にパッケージ ID のキーを作る。導入後の更新はアプリ自身が行う
    if (Test-Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Tw93.Mole') {
        Write-Step 'Mole is already installed. Skipping'
        return
    }
    # PowerShell が x64 エミュレーションで動いていても OS の arch で選ぶ
    $url = if ([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq 'Arm64') {
        'https://mole.fit/Mole-Setup-arm64.exe'
    }
    else {
        'https://mole.fit/Mole-Setup.exe'
    }
    $installer = Join-Path ([System.IO.Path]::GetTempPath()) ("Mole-Setup-" + [System.Guid]::NewGuid().ToString('N') + '.exe')
    # 1 つの失敗 (ダウンロード・AppLocker による実行の拒否等) で後続のセットアップを止めないよう、警告して続行する
    try {
        Write-Step "Installing Mole from $url..."
        # 5.1 の -TimeoutSec の既定 0 は無期限で、応答しない接続先で apply が止まる
        Invoke-WebRequest -Uri $url -OutFile $installer -UseBasicParsing -TimeoutSec 60
        $signature = Get-AuthenticodeSignature -FilePath $installer
        $signer = if ($signature.SignerCertificate) { $signature.SignerCertificate.GetNameInfo('SimpleName', $false) }
        if ($signature.Status -ne 'Valid' -or $signer -ne $MoleSigner) {
            Write-Warn "Mole のインストーラーの署名を確かめられないため、実行せずにスキップします (status: $($signature.Status), signer: $signer)。"
            return
        }
        # Start-Process -Wait は子孫のプロセスの終了まで待ち、インストーラーが常駐プロセスを起こすと戻らないため、インストーラー本体だけを待つ。
        # -Wait なしの Start-Process -PassThru は 5.1 で ExitCode が空になることがあるため、Process を直接使う
        $process = [System.Diagnostics.Process]::Start($installer, '--silent')
        # インストーラーが応答しなくなっても後続のセットアップに進めるよう、待つのは 10 分までにする
        if (-not $process.WaitForExit(600000)) {
            Write-Warn 'Mole のインストールが 10 分で終わらないため、待たずに続行します。'
        }
        elseif ($process.ExitCode -ne 0) {
            Write-Warn "Mole のインストールが終了コード $($process.ExitCode) で失敗しました。続行します。"
        }
    }
    catch {
        Write-Warn "Mole のインストールに失敗しました。続行します: $($_.Exception.Message)"
    }
    finally {
        Remove-Item -Path $installer -Force -ErrorAction SilentlyContinue
    }
}

function Uninstall-OneDrive {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-Warn 'winget が見つかりません。OneDrive のアンインストールをスキップします。'
        return
    }
    # プリインストール版は ARP エントリで検出したいため --source は指定しない
    winget list --id Microsoft.OneDrive --exact --accept-source-agreements *> $null
    # 0x8A150014 (APPINSTALLER_CLI_ERROR_NO_APPLICATIONS_FOUND) だけが未インストールで、ほかはソースの取得失敗等
    if ($LASTEXITCODE -eq -1978335212) {
        Write-Step 'OneDrive はインストールされていないため、スキップします。'
        return
    }
    if ($LASTEXITCODE -ne 0) {
        Write-Warn "OneDrive の導入状況を winget list で確かめられませんでした (終了コード $LASTEXITCODE)。アンインストールをスキップします。"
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

# Game Bar (Microsoft.XboxGamingOverlay) を消すと、Win+G・ゲームの起動・コントローラーの接続で Windows が呼ぶ ms-gamebar 等の URL に
# 対応するアプリが無くなり、アプリを選ぶダイアログが出る。録画とコントローラーからの呼び出しを止め、残る呼び出しは何もしない
# systray.exe をユーザー単位のハンドラーにして受ける
function Disable-GameBarIntegration {
    $dwords = @(
        @{ Path = 'HKCU:\System\GameConfigStore'; Name = 'GameDVR_Enabled' }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR'; Name = 'AppCaptureEnabled' }
        @{ Path = 'HKCU:\Software\Microsoft\GameBar'; Name = 'UseNexusForGameBarEnabled' }
    )
    foreach ($dword in $dwords) {
        # 既存のキーへの New-Item -Force は中の値を消すため、無いときだけ作る
        if (-not (Test-Path $dword.Path)) { New-Item -Path $dword.Path | Out-Null }
        New-ItemProperty -Path $dword.Path -Name $dword.Name -Value 0 -PropertyType DWord -Force | Out-Null
    }
    foreach ($scheme in 'ms-gamebar', 'ms-gamebarservices', 'ms-gamingoverlay') {
        $key = "HKCU:\Software\Classes\$scheme"
        # 既定値を変えても COM ハンドラー (DelegateExecute) が残っていると Game Bar が起動するので、command キーは -Force で作り直して値ごと消す
        New-Item -Path "$key\shell\open\command" -Force | Out-Null
        New-ItemProperty -Path $key -Name '(Default)' -Value "URL:$scheme" -Force | Out-Null
        New-ItemProperty -Path $key -Name 'URL Protocol' -Value '' -Force | Out-Null
        New-ItemProperty -Path $key -Name 'NoOpenWith' -Value '' -Force | Out-Null
        New-ItemProperty -Path "$key\shell\open\command" -Name '(Default)' -Value '%SystemRoot%\System32\systray.exe' `
            -PropertyType ExpandString -Force | Out-Null
    }
    Write-Step 'Game Bar の呼び出しを無効にしました。'
}

function Uninstall-PreinstalledAppxApps {
    foreach ($name in $PreinstalledAppxApps) {
        # 1 つの失敗 (システムが保護するパッケージ等) で apply 全体を止めないよう、警告して続行する
        try {
            foreach ($package in @(Get-AppxPackage -Name $name)) {
                Write-Step "Removing $($package.Name)..."
                Remove-AppxPackage -Package $package.PackageFullName
            }
        }
        catch {
            Write-Warn "$name の削除に失敗しました。続行します: $($_.Exception.Message)"
        }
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
    Uninstall-PreinstalledAppxApps
    Disable-GameBarIntegration
    Install-GuiApps
    Install-Mole
    Set-PowerToysSettings
    Open-DefaultAppsSettings
    Set-DefaultInputMethod
}

Main
