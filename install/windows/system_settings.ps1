#!/usr/bin/env pwsh
# Windows のシステム設定。mac (install/macos/system_settings.sh) / ubuntu (install/ubuntu/system_settings.sh) に相当する。
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (-not (Get-Variable DotfilesLibLoaded -Scope Script -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'lib.ps1') }

$ExplorerAdvancedKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
$SearchKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'

# 既存のキーに New-Item -Force を使うとキーが作り直されてほかの値が消えるので、キーが無いときだけ作る
function Set-RegistryDword([string]$Path, [string]$Name, [int]$Value) {
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType DWord -Force | Out-Null
}

# $Command を管理者権限で実行して成否を返す。管理者でなければ UAC 昇格した別プロセスの powershell で実行する。
# 失敗しても後続の設定を続けられるよう、どちらの経路でも throw せずに警告して $false を返す。
# $Command はどちらの経路でも $ErrorActionPreference = 'Stop' で動く。管理者のときはこのスクリプトの中で動き、exit はスクリプトごと終えるので、失敗は throw で伝える
function Invoke-AsAdministrator([string]$Command, [string]$Subject) {
    if (Test-IsAdmin) {
        Write-Step "${Subject}を実行しています..."
        try {
            & ([scriptblock]::Create($Command)) | Out-Null
        }
        catch {
            Write-Warn "${Subject}に失敗しました: $($_.Exception.Message)"
            return $false
        }
        return $true
    }

    # Start-Process -Wait は子の非 0 終了では throw しないため、終了コードも見る。
    # 子のプロセスにはこのスクリプトの $ErrorActionPreference が引き継がれず、コマンドレットの失敗が終了コードに出ないため、子でも Stop にする。
    # Start-Process は ArgumentList を引用せずに連結し、子のコマンドラインの分割で空白や引用符が崩れるため、-EncodedCommand で渡す
    Write-Step "${Subject}には管理者権限が必要なため、UAC 昇格して実行します..."
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("`$ErrorActionPreference = 'Stop'; $Command"))
    try {
        $process = Start-Process -FilePath 'powershell' -ArgumentList @('-NoProfile', '-EncodedCommand', $encoded) -Verb RunAs -Wait -PassThru
    }
    catch {
        Write-Warn "${Subject}に失敗しました (UAC がキャンセルされた可能性があります): $($_.Exception.Message)"
        return $false
    }
    if ($process.ExitCode -ne 0) {
        Write-Warn "${Subject}に失敗しました (昇格先の終了コード $($process.ExitCode))。"
        return $false
    }
    return $true
}

function Set-ExplorerSettings {
    Write-Step 'エクスプローラーの設定を行っています...'
    Set-RegistryDword $ExplorerAdvancedKey 'Hidden' 1        # 隠しファイルを表示
    Set-RegistryDword $ExplorerAdvancedKey 'HideFileExt' 0   # ファイルの拡張子を表示
    Set-RegistryDword $ExplorerAdvancedKey 'ShowStatusBar' 1 # ステータスバーを表示
    Set-RegistryDword $ExplorerAdvancedKey 'LaunchTo' 1      # 起動時にクイックアクセスではなく PC を表示
}

function Set-ContextMenuSettings {
    Write-Step '右クリックメニューを従来表示 (Windows 10 形式) に設定しています...'
    # この CLSID の InprocServer32 を空の既定値で登録すると、Windows 11 が簡略メニューを読み込めず
    # 従来のメニューを表示する。Windows 10 では参照されない。反映は Main 末尾の Restart-Explorer で行う。
    $key = 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32'
    if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
    Set-ItemProperty -Path $key -Name '(Default)' -Value ''
}

function Set-WallpaperSettings {
    Write-Step '壁紙の設定を行っています...'
    $picturesDir = Join-Path $env:USERPROFILE 'Pictures'
    New-Item -ItemType Directory -Force -Path $picturesDir | Out-Null
    $wallpaperPath = Join-Path $picturesDir 'wallpaper.png'

    try {
        Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/dracula/wallpaper/f2b8cc4223bcc2dfd5f165ab80f701bbb84e3303/first-collection/windows.png' -OutFile $wallpaperPath -UseBasicParsing
    }
    catch {
        Write-Warn "壁紙のダウンロードに失敗しました。スキップします: $($_.Exception.Message)"
        return
    }

    Set-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name Wallpaper -Value $wallpaperPath
    Set-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name WallpaperStyle -Value '10' # 10 = Fill
    Set-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name TileWallpaper -Value '0'

    # レジストリの更新だけでは反映されないため SystemParametersInfo で反映する。
    # 同じ session で再度読み込んだときの型の再定義エラーは無視する。
    Add-Type -ErrorAction SilentlyContinue @'
using System;
using System.Runtime.InteropServices;
public class ChezmoiWallpaper {
    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    public static extern int SystemParametersInfo(int uAction, int uParam, string lpvParam, int fuWinIni);
}
'@
    # SPI_SETDESKWALLPAPER = 0x14, SPIF_UPDATEINIFILE | SPIF_SENDCHANGE = 3
    [ChezmoiWallpaper]::SystemParametersInfo(0x14, 0, $wallpaperPath, 3) | Out-Null
}

# UCPD.sys (User Choice Protection Driver) は保護対象の値 (TaskbarDa・ShellFeedsTaskbarViewMode 等) への powershell.exe などからの
# 書き込みを ACCESS_DENIED にし、設定アプリからしか変えられないため、拒否だけは警告にして続行する
function Set-UcpdProtectedDword($path, $name, $value) {
    try {
        Set-RegistryDword $path $name $value
    }
    catch {
        # $ErrorActionPreference = 'Stop' で終了エラー化されると例外が包まれることがあるため、
        # 例外チェーンと FullyQualifiedErrorId の両方で判定する
        $unauthorized = $false
        for ($ex = $_.Exception; $null -ne $ex; $ex = $ex.InnerException) {
            if ($ex -is [System.UnauthorizedAccessException]) {
                $unauthorized = $true
                break
            }
        }
        if (-not $unauthorized -and $_.FullyQualifiedErrorId -notlike 'System.UnauthorizedAccessException*') {
            throw
        }
        Write-Warn "$name の書き込みが拒否されたためスキップします。UCPD.sys が保護する値は、設定アプリから変更してください。"
    }
}

function Set-TaskbarSettings {
    Write-Step 'タスクバー・システムトレイの設定を行っています...'
    $feeds = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Feeds'

    Set-RegistryDword $SearchKey 'SearchboxTaskbarMode' 0 # 検索ボックスを非表示

    Set-UcpdProtectedDword $ExplorerAdvancedKey 'TaskbarDa' 0 # ウィジェットを非表示 (Windows 11)
    Set-UcpdProtectedDword $feeds 'ShellFeedsTaskbarViewMode' 2 # ニュースと関心事項を非表示 (Windows 10)

    Set-RegistryDword $ExplorerAdvancedKey 'TaskbarMn' 0         # Chat アイコンを非表示
    Set-RegistryDword $ExplorerAdvancedKey 'ShowCopilotButton' 0 # Copilot アイコンを非表示
    Set-RegistryDword "$ExplorerAdvancedKey\TaskbarDeveloperSettings" 'TaskbarEndTask' 1 # 右クリックメニューに「タスクの終了」を表示

    Set-RegistryDword $ExplorerAdvancedKey 'IsBatteryPercentageEnabled' 1 # バッテリー残量%を表示
    Set-RegistryDword $ExplorerAdvancedKey 'ShowSecondsInSystemClock' 1   # 時計に秒を表示
}

function Set-PowerSettings {
    Write-Step '電源設定 (画面オフ・スリープ) を行っています...'
    if (-not (Get-Command powercfg -ErrorAction SilentlyContinue)) {
        Write-Warn 'powercfg が見つかりません。電源設定をスキップします。'
        return
    }
    # 値は分単位 (0 は無効)。スリープ・休止状態の間は RDP・SSH で接続できないため、AC 電源では操作が無くても
    # どちらにも入らない (休止状態までの時間はスリープとは別の設定)。ふたを閉じたときの動作は変えない
    $timeouts = [ordered]@{
        'monitor-timeout-ac'   = 5
        'monitor-timeout-dc'   = 5
        'standby-timeout-ac'   = 0
        'hibernate-timeout-ac' = 0
        'standby-timeout-dc'   = 15
    }
    foreach ($setting in $timeouts.Keys) {
        powercfg /change $setting $timeouts[$setting]
        if ($LASTEXITCODE -ne 0) {
            Write-Warn "電源設定 $setting の変更が終了コード $LASTEXITCODE で失敗しました。続行します。"
        }
    }
}

function Set-ClipboardSettings {
    Write-Step 'クリップボード履歴を有効化しています...'
    $clipboard = 'HKCU:\Software\Microsoft\Clipboard'
    Set-RegistryDword $clipboard 'EnableClipboardHistory' 1 # Win+V の履歴を有効化
}

function Set-KeyboardSettings {
    Write-Step 'キーボードの設定を行っています...'
    $keyboard = 'HKCU:\Control Panel\Keyboard'
    New-ItemProperty -Path $keyboard -Name 'KeyboardDelay' -Value '0' -PropertyType String -Force | Out-Null  # リピート開始までの時間を最短に
    New-ItemProperty -Path $keyboard -Name 'KeyboardSpeed' -Value '31' -PropertyType String -Force | Out-Null # リピート速度を最速に

    # ゲーム中に Shift の 5 連打・右 Shift の長押し・NumLock の長押しで、固定キー・フィルターキー・切り替えキーの確認が出て操作を奪われないよう、
    # ショートカットのビット (xxx_HOTKEYACTIVE = 0x4) だけを落とす。機能自体の有効・無効や音などのほかのビットは利用者の設定を残す。
    # 次のサインインから反映される
    foreach ($feature in 'StickyKeys', 'Keyboard Response', 'ToggleKeys') {
        $path = "HKCU:\Control Panel\Accessibility\$feature"
        $flags = Get-RegistryValueOrNull $path 'Flags'
        if ($null -eq $flags) { continue }
        New-ItemProperty -Path $path -Name 'Flags' -Value ([string]([int]$flags -band -bnot 0x4)) -PropertyType String -Force | Out-Null
    }
}

function Set-MouseSettings {
    Write-Step 'マウスの加速 (ポインターの精度を高める) を無効化しています...'
    # 動かした距離とポインターの移動量を比例させ、ゲームの照準を速さによらず一定にする。次のサインインから反映される
    $mouse = 'HKCU:\Control Panel\Mouse'
    foreach ($name in 'MouseSpeed', 'MouseThreshold1', 'MouseThreshold2') {
        New-ItemProperty -Path $mouse -Name $name -Value '0' -PropertyType String -Force | Out-Null
    }
}

function Set-PrivacySettings {
    Write-Step 'プライバシー (追跡・提案・入力データの収集) の設定を行っています...'
    $contentDelivery = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    $searchSettings = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings'
    $inputPersonalization = 'HKCU:\Software\Microsoft\InputPersonalization'

    Set-RegistryDword $ExplorerAdvancedKey 'Start_TrackProgs' 0 # アプリの起動の追跡を無効化
    Set-RegistryDword 'HKCU:\Software\Microsoft\Siuf\Rules' 'NumberOfSIUFInPeriod' 0 # フィードバックを求める通知を出さない
    Set-RegistryDword 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' 'TailoredExperiencesWithDiagnosticDataEnabled' 0 # 診断データを使った広告・おすすめを無効化
    Set-RegistryDword 'HKCU:\Control Panel\International\User Profile' 'HttpAcceptLanguageOptOut' 1 # Web サイトに言語の一覧を渡さない
    Set-RegistryDword $inputPersonalization 'RestrictImplicitInkCollection' 1 # 手書き・入力の内容から個人用辞書を作らない
    Set-RegistryDword $inputPersonalization 'RestrictImplicitTextCollection' 1

    Set-RegistryDword $contentDelivery 'SilentInstalledAppsEnabled' 0 # おすすめのアプリを自動で入れない (apps.ps1 で消したアプリが戻らないように)
    Set-RegistryDword $contentDelivery 'SoftLandingEnabled' 0         # ヒントと提案の通知を無効化
    foreach ($id in '338393', '353694', '353696') {                   # 設定アプリのおすすめのコンテンツを無効化
        Set-RegistryDword $contentDelivery "SubscribedContent-${id}Enabled" 0
    }

    Set-RegistryDword $searchSettings 'IsDynamicSearchBoxEnabled' 0   # 検索のハイライト (Web から取る話題の表示) を無効化
    Set-RegistryDword $searchSettings 'IsDeviceSearchHistoryEnabled' 0 # このデバイスの検索履歴を残さない
}

function Enable-DeveloperMode {
    # 開発者モードではシンボリックリンクの作成に管理者権限が要らなくなる。
    # HKLM への書き込みに昇格が要るため、毎回 UAC ダイアログを出さないよう未設定のときだけ昇格する。
    $path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock'
    if ((Get-RegistryValueOrNull $path 'AllowDevelopmentWithoutDevLicense') -eq 1) {
        Write-Step '開発者モードは既に有効なため、スキップします。'
        return
    }

    $command = "if (-not (Test-Path '$path')) { New-Item -Path '$path' -Force | Out-Null }; New-ItemProperty -Path '$path' -Name AllowDevelopmentWithoutDevLicense -Value 1 -PropertyType DWord -Force | Out-Null"
    if (Invoke-AsAdministrator $command '開発者モードの有効化') {
        Write-Step '開発者モードを有効化しました。'
    }
}

function Enable-RemoteDesktop {
    # Home エディション (EditionID が Core*) は RDP のホストになれず、設定しても接続を受け付けない
    $edition = Get-RegistryValueOrNull 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'EditionID'
    if ($edition -like 'Core*') {
        Write-Warn "このエディション ($edition) はリモートデスクトップのホストに対応していないため、スキップします。"
        return
    }

    $path = 'HKLM:\System\CurrentControlSet\Control\Terminal Server'
    # 接続に要る組み込みルールだけを、言語に依存しない名前で指定する (同じグループの Shadow ルールは有効にしない)。
    # 信頼しないネットワーク (Public) からは受け付けないよう、プロファイルを Domain, Private に書き換えてから有効にする
    $firewallRules = @('RemoteDesktop-UserMode-In-TCP', 'RemoteDesktop-UserMode-In-UDP')
    $firewallProfile = 'Domain, Private'

    # 毎回 UAC ダイアログを出さないよう未設定のときだけ昇格する。
    # 一般ユーザーでは Firewall の参照が拒否されうるので、読めなければ未設定として昇格先で更新する
    $rules = @(Get-NetFirewallRule -Name $firewallRules -ErrorAction SilentlyContinue -ErrorVariable firewallError)
    $rulesReady = -not $firewallError -and -not ($rules | Where-Object { $_.Enabled -ne 'True' -or $_.Profile -ne $firewallProfile })
    if ((Get-RegistryValueOrNull $path 'fDenyTSConnections') -eq 0 -and $rulesReady) {
        Write-Step 'リモートデスクトップは既に有効なため、スキップします。'
        return
    }

    # Firewall の更新が失敗したときに Public から接続できる状態を残さないよう、Firewall を先に更新する
    $ruleList = ($firewallRules | ForEach-Object { "'$_'" }) -join ', '
    $command = "Set-NetFirewallRule -Name $ruleList -Profile '$firewallProfile' -Enabled True; Set-ItemProperty -Path '$path' -Name fDenyTSConnections -Value 0"
    if (Invoke-AsAdministrator $command 'リモートデスクトップの有効化') {
        Write-Step 'リモートデスクトップを有効化しました。'
    }
}

function Enable-SshServer {
    $firewallRule = 'OpenSSH-Server-In-TCP'
    $firewallProfile = 'Domain, Private'

    # RDP と同じく未設定のときだけ昇格し、一般ユーザーで Firewall を読めなければ未設定とみなす
    $service = Get-Service sshd -ErrorAction SilentlyContinue
    $rule = Get-NetFirewallRule -Name $firewallRule -ErrorAction SilentlyContinue -ErrorVariable firewallError
    $ready = $service -and $service.StartType -eq 'Automatic' -and $service.Status -eq 'Running' -and
        -not $firewallError -and $rule.Enabled -eq 'True' -and $rule.Profile -eq $firewallProfile
    if ($ready) {
        Write-Step 'SSH サーバーは既に有効なため、スキップします。'
        return
    }

    # 導入時に作られる Firewall ルールが Public を許可していても受け付けないよう、sshd を起動する前に Domain, Private に限る。
    # ルールが無ければ同じ名前で作る
    $command = "if (-not (Get-Service sshd -ErrorAction SilentlyContinue)) { Add-WindowsCapability -Online -Name 'OpenSSH.Server~~~~0.0.1.0' | Out-Null }; " +
        "if (Get-NetFirewallRule -Name '$firewallRule' -ErrorAction SilentlyContinue) { Set-NetFirewallRule -Name '$firewallRule' -Profile '$firewallProfile' -Enabled True } " +
        "else { New-NetFirewallRule -Name '$firewallRule' -DisplayName 'OpenSSH Server (sshd)' -Direction Inbound -Protocol TCP -LocalPort 22 -Action Allow -Profile '$firewallProfile' | Out-Null }; " +
        'Set-Service sshd -StartupType Automatic; Start-Service sshd'
    if (Invoke-AsAdministrator $command 'SSH サーバーの有効化') {
        Write-Step 'SSH サーバーを有効化しました。'
    }
}

function Disable-BitLockerProtection {
    # Get-BitLockerVolume は管理者権限が要るため、未昇格でも読めるシェルプロパティで状態を判定し、
    # 毎回 UAC ダイアログを出さないよう無効化が必要なときだけ昇格する。
    try {
        $shell = New-Object -ComObject Shell.Application
        $protection = $shell.NameSpace("$env:SystemDrive\").Self.ExtendedProperty('System.Volume.BitLockerProtection')
    }
    catch {
        Write-Warn "BitLocker の状態を取得できませんでした。スキップします: $($_.Exception.Message)"
        return
    }
    # System.Volume.BitLockerProtection: 1=有効 3=暗号化中 5=一時停止 6=ロック中 / 2=無効 4=復号中 / 0 or null=非対応
    if ($null -eq $protection -or $protection -in @(0, 2, 4)) {
        Write-Step 'システムドライブの BitLocker は無効・復号中・非対応のいずれかのため、スキップします。'
        return
    }

    if (-not (Get-Command Disable-BitLocker -ErrorAction SilentlyContinue)) {
        Write-Warn 'Disable-BitLocker が見つかりません (Home エディション等)。設定アプリの「デバイスの暗号化」から手動で無効化してください。'
        return
    }

    # Disable-BitLocker は復号をバックグラウンドで開始して即座に戻るため、昇格先の終了を待っても apply は長時間ブロックされない。
    # 1 つのボリュームの失敗で残りを止めないよう、全てを試してから失敗を throw で返す
    $command = 'Get-BitLockerVolume | Where-Object { $_.VolumeStatus -ne ''FullyDecrypted'' } | Disable-BitLocker -ErrorAction Continue -ErrorVariable failures | Out-Null; if ($failures) { throw $failures[0] }'
    if (Invoke-AsAdministrator $command 'BitLocker の無効化') {
        Write-Step 'BitLocker の無効化を開始しました (復号はバックグラウンドで継続されます)。'
    }
}

function Set-SearchIndexExclusions {
    # コーディングエージェントが会話の履歴・ログを書くディレクトリを、エクスプローラーとスタートメニューの検索に出さない。
    # フォルダーの「インデックスを作成しない」属性 (FILE_ATTRIBUTE_NOT_CONTENT_INDEXED) ではファイル名が索引に残るため、
    # Windows Search のポリシー「Prevent indexing certain paths」で除外する。ファイルシステムのパスはマシン側 (HKLM) でしか効かず、
    # 書き込みに昇格が要るので、毎回 UAC ダイアログを出さないよう未設定のパスがあるときだけ昇格する
    $key = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search\PreventIndexingCertainPaths'
    $paths = @('.claude', '.codex', '.gemini', '.grok') | ForEach-Object { 'file:///' + (Join-Path $env:USERPROFILE $_) + '\*' }
    $missing = @($paths | Where-Object { (Get-RegistryValueOrNull $key $_) -ne $_ })
    if ($missing.Count -eq 0) {
        Write-Step 'エージェントのディレクトリは既に検索の索引から除外されているため、スキップします。'
        return
    }

    # PowerShell は ' 以外 (U+2018・U+2019 等) も単一引用符として扱うため、引用符の判定は標準の escape に任せる
    $quoted = ($missing | ForEach-Object { "'" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($_) + "'" }) -join ','
    # 既存のキーに New-Item -Force を使うと、ほかの除外パスごと値が消えるため、無いときだけ作る。
    # 稼働中の Windows Search を再起動して、ポリシーを読み直させる
    $command = "if (-not (Test-Path '$key')) { New-Item -Path '$key' -Force | Out-Null }; " +
        "foreach (`$path in @($quoted)) { New-ItemProperty -Path '$key' -Name `$path -Value `$path -PropertyType String -Force | Out-Null }; " +
        "Get-Service WSearch -ErrorAction SilentlyContinue | Where-Object Status -eq 'Running' | Restart-Service"
    if (Invoke-AsAdministrator $command '検索の索引からの除外') {
        Write-Step 'エージェントのディレクトリを検索の索引から除外しました。'
    }
}

function Set-MachineSettings {
    # マシン全体 (HKLM) の AI 機能・テレメトリー・通信・開発向けの設定。Policies 配下は Pro 以上が読むポリシーで、Home では効かないことがある。
    # 書き込みに昇格が要るので、毎回 UAC ダイアログを出さないよう、未設定の値があるときだけまとめて 1 回昇格する
    $policies = 'HKLM:\SOFTWARE\Policies\Microsoft'
    $dwords = @(
        # Recall (Copilot+ PC のみ) の機能を消し、スナップショットを保存しない
        @{ Path = "$policies\Windows\WindowsAI"; Name = 'AllowRecallEnablement'; Value = 0 }
        @{ Path = "$policies\Windows\WindowsAI"; Name = 'DisableAIDataAnalysis'; Value = 1 }
        @{ Path = "$policies\Windows\WindowsAI"; Name = 'DisableClickToDo'; Value = 1 }
        # ペイント・メモ帳は apps.ps1 で消すが、Store から入れ直したときも生成 AI の機能を出さない
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'; Name = 'DisableCocreator'; Value = 1 }
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'; Name = 'DisableGenerativeFill'; Value = 1 }
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'; Name = 'DisableImageCreator'; Value = 1 }
        @{ Path = 'HKLM:\SOFTWARE\Policies\WindowsNotepad'; Name = 'DisableAIFeatures'; Value = 1 }

        # 診断データを最小にする。0 (オフ) は Enterprise / Education だけが受け付け、Pro は 1 (必須) として扱う
        @{ Path = "$policies\Windows\DataCollection"; Name = 'AllowTelemetry'; Value = 0 }
        @{ Path = "$policies\Windows\DataCollection"; Name = 'LimitDiagnosticLogCollection'; Value = 1 }
        @{ Path = "$policies\Windows\DataCollection"; Name = 'LimitDumpCollection'; Value = 1 }
        @{ Path = "$policies\Windows\DataCollection"; Name = 'DoNotShowFeedbackNotifications'; Value = 1 }
        # CEIP をオフにすると、Application Telemetry と Inventory Collector もポリシーによらずオフになる
        @{ Path = "$policies\SQMClient\Windows"; Name = 'CEIPEnable'; Value = 0 }
        @{ Path = "$policies\Windows\Windows Error Reporting"; Name = 'Disabled'; Value = 1 }
        @{ Path = "$policies\Windows\AdvertisingInfo"; Name = 'DisabledByGroupPolicy'; Value = 1 }
        # アクティビティの履歴を記録・送信しない
        @{ Path = "$policies\Windows\System"; Name = 'EnableActivityFeed'; Value = 0 }
        @{ Path = "$policies\Windows\System"; Name = 'PublishUserActivities'; Value = 0 }
        @{ Path = "$policies\Windows\System"; Name = 'UploadUserActivities'; Value = 0 }

        # 配信の最適化で更新ファイルを他の PC (既定では同じ LAN の PC) と送受信せず、Microsoft のサーバーからだけ取る (0 = HTTP のみ)
        @{ Path = "$policies\Windows\DeliveryOptimization"; Name = 'DODownloadMode'; Value = 0 }
        # MMCSS が低優先度のタスクに確保する CPU を 20% から下限の 10% にし、MMCSS に登録したスレッド (音声・ゲーム等) に回す (10 未満は 20 に戻される)
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; Name = 'SystemResponsiveness'; Value = 10 }

        # 260 文字を超えるパスを扱う (longPathAware を宣言したアプリだけに効き、再起動で全体に反映される)
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem'; Name = 'LongPathsEnabled'; Value = 1 }
        # sudo (24H2 以降) を同じウィンドウで昇格する inline モードで有効化する (3 = normal)
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Sudo'; Name = 'Enabled'; Value = 3 }
        # 高速スタートアップを無効にし、シャットダウンのたびにカーネルとドライバーを初期化し直す
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'; Name = 'HiberbootEnabled'; Value = 0 }
    )

    $commands = @($dwords | Where-Object { (Get-RegistryValueOrNull $_.Path $_.Name) -ne $_.Value } | ForEach-Object {
            "if (-not (Test-Path '$($_.Path)')) { New-Item -Path '$($_.Path)' -Force | Out-Null }; " +
            "New-ItemProperty -Path '$($_.Path)' -Name '$($_.Name)' -Value $($_.Value) -PropertyType DWord -Force | Out-Null"
        })
    # DiagTrack (Connected User Experiences and Telemetry) は診断データを送るサービスで、ポリシーで最小にしても動き続ける
    $diagTrack = Get-Service DiagTrack -ErrorAction SilentlyContinue
    if ($diagTrack -and ($diagTrack.StartType -ne 'Disabled' -or $diagTrack.Status -ne 'Stopped')) {
        $commands += 'Stop-Service DiagTrack -Force; Set-Service DiagTrack -StartupType Disabled'
    }
    if ($commands.Count -eq 0) {
        Write-Step 'AI 機能・テレメトリー・マシン全体の設定は既に適用済みのため、スキップします。'
        return
    }

    if (Invoke-AsAdministrator ($commands -join '; ') 'AI 機能・テレメトリーの無効化とマシン全体の設定') {
        Write-Step 'AI 機能・テレメトリーの無効化とマシン全体の設定を適用しました (一部は再起動後に反映されます)。'
    }
}

function Set-StartMenuSettings {
    Write-Step 'スタートメニューの設定を行っています...'
    $start = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Start'

    Set-RegistryDword $SearchKey 'BingSearchEnabled' 0                    # 検索での Web 結果を無効化
    Set-RegistryDword $ExplorerAdvancedKey 'Start_IrisRecommendations' 0 # 「おすすめ」表示を無効化
    Set-RegistryDword $start 'ShowRecentList' 0                          # 最近追加したアプリの表示を無効化
}

function Restart-Explorer {
    Write-Step 'エクスプローラーを再起動しています...'
    # explorer は停止後に自動で再起動する。Start-Process で起動すると余計なウィンドウが開くため行わない。
    Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
}

function Main {
    # デスクトップの設定は CI では不要なためスキップする
    if ($env:CI) {
        Write-Step 'CI 環境のためシステム設定をスキップします。'
        return
    }
    Set-ExplorerSettings
    Set-ContextMenuSettings
    Set-WallpaperSettings
    Set-TaskbarSettings
    Set-PowerSettings
    Set-ClipboardSettings
    Set-KeyboardSettings
    Set-MouseSettings
    Set-PrivacySettings
    Set-MachineSettings
    Enable-DeveloperMode
    Enable-RemoteDesktop
    Enable-SshServer
    Disable-BitLockerProtection
    Set-StartMenuSettings
    Set-SearchIndexExclusions
    Restart-Explorer
}

Main
