#!/usr/bin/env pwsh
# install/windows/*.ps1 が共有する helper (install/lib.sh の Windows 版)。
# .chezmoi.toml.tmpl の [interpreters.ps1] が実行ホストを Windows PowerShell 5.1 に固定しているため、pwsh 専用の演算子・cmdlet は使わない。
# 5.1 はネイティブコマンド (winget / claude 等) の失敗を throw しないため、呼び出し後に $LASTEXITCODE を確かめる。

# Windows PowerShell 5.1 は Invoke-WebRequest / Expand-Archive のプログレスバーの描画で極端に遅くなる
$ProgressPreference = 'SilentlyContinue'

function Write-Step($msg) { Write-Host $msg -ForegroundColor Blue }
function Write-Warn($msg) { Write-Host $msg -ForegroundColor Yellow }

function Test-IsAdmin {
    return ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# StrictMode ではキーや値が無いときの $null へのプロパティ参照が throw するため、取得の失敗を未設定 ($null) として返す
function Get-RegistryValueOrNull([string]$Path, [string]$Name) {
    try {
        return Get-ItemPropertyValue -Path $Path -Name $Name -ErrorAction Stop
    }
    catch {
        return $null
    }
}

# アプリのダウンロード等で数十分かかり、SSH 越しの操作はスリープまでのアイドル時間を延ばさないため、途中でスリープすると
# 接続ごと中断される。呼び出したプロセスが終わるまでスリープを止める (ES_CONTINUOUS | ES_SYSTEM_REQUIRED。終了で解除される)。
# 5.1 は 0x80000001 を負の Int32 として読み uint に変換できないので、L で Int64 にする
function Disable-SleepUntilExit {
    Add-Type @'
using System.Runtime.InteropServices;
public class ChezmoiPower {
    [DllImport("kernel32.dll")]
    public static extern uint SetThreadExecutionState(uint esFlags);
}
'@
    [ChezmoiPower]::SetThreadExecutionState(0x80000001L) | Out-Null
}

# winget 等で入れたコマンドを現在の session の PATH に反映する。
# 置き換えるとプロセス固有の追加分 (CI が GITHUB_PATH で足したパス等) が落ちるため、足りない分だけ追記する
function Update-SessionPath {
    $machine = [System.Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user    = [System.Environment]::GetEnvironmentVariable('Path', 'User')
    $current = @($env:Path -split ';' | Where-Object { $_ })
    $added   = @((($machine, $user) -join ';') -split ';' | Where-Object { $_ -and ($current -notcontains $_) })
    $env:Path = ($current + $added) -join ';'
}

$script:DotfilesLibLoaded = $true
