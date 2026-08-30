# reapply-dsh-notifier-patches.ps1
# 校验 / 重打 dsh-notifier 的两个自定义补丁 (validate / re-apply the two dsh-notifier patches).
#
# 为什么需要它 / Why it exists:
#   dsh-notifier 升级或重装会把 node_modules 里的自定义补丁覆盖回原始文件, 导致:
#   ① 静音失效 (-SuppressSound 又变回, 而 BurntToast 1.1.0 只有 -Silent, sound:never 会报错)
#   ② "提问"弹窗丢失 (event-listener 里加的 tool/call -> ask_user_question 分支被还原)
#   本脚本是幂等的: 已经打过补丁就只是校验, 缺失就自动重打, 可反复运行。
#
# 用法 / Usage (PowerShell):
#   powershell -ExecutionPolicy Bypass -File .\reapply-dsh-notifier-patches.ps1
#   # 自定义 profile 名 (默认 web) / custom profile name (default: web)
#   powershell -ExecutionPolicy Bypass -File .\reapply-dsh-notifier-patches.ps1 -Profile "web"
#   然后重启 dsh web / then restart dsh web.
#
# 依赖 / Requirements:
#   已通过 dsh 安装 dsh-notifier (含 node_modules). 本脚本只改该目录内文件。

[CmdletBinding()]
param(
    [string]$Profile = 'web',
    [string]$TargetDir = ''
)

$ErrorActionPreference = 'Stop'

if ($TargetDir) {
  $notifier = $TargetDir
} else {
  $USER = $env:USERPROFILE
  if (-not $USER) { throw '无法获取用户主目录 (env:USERPROFILE)。' }
  $notifier = Join-Path $USER ".dsh\profiles\$Profile\node_modules\dsh-notifier"
}
$desktop  = Join-Path $notifier 'src\adapters\desktop.mjs'
$event    = Join-Path $notifier 'src\event-listener.mjs'

Write-Host "== dsh-notifier 补丁校验 (profile: $Profile) ==" -ForegroundColor Cyan
Write-Host "插件目录: $notifier" -ForegroundColor DarkGray

# ---------- 补丁 ① desktop.mjs: -SuppressSound -> -Silent ----------
if (Test-Path $desktop) {
  $t = [System.IO.File]::ReadAllText($desktop)
  if ($t.Contains('-Silent')) {
    Write-Host "[桌面] 已打补丁(-Silent) OK" -ForegroundColor Green
  } elseif ($t.Contains('-SuppressSound')) {
    $t = $t.Replace('-SuppressSound', '-Silent')
    [System.IO.File]::WriteAllText($desktop, $t, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "[桌面] 已重打: -SuppressSound -> -Silent" -ForegroundColor Green
  } else {
    Write-Host "[桌面] 未找到 -SuppressSound / -Silent, 可能版本不同, 请核对 (补丁预期在 desktop.mjs 的 win32 分支)" -ForegroundColor Yellow
  }
} else {
  Write-Host "[桌面] 文件不存在 (插件未装?): $desktop" -ForegroundColor Yellow
}

# ---------- 补丁 ② event-listener.mjs: tool/call(ask_user_question) 提问分支 ----------
if (Test-Path $event) {
  $t = [System.IO.File]::ReadAllText($event)
  if ($t.Contains("data.name !== 'ask_user_question'")) {
    Write-Host "[提问] 已打补丁(tool/call 分支) OK" -ForegroundColor Green
  } else {
    # 找到原版锚点 (审批分支结尾 + default) 即插入提问分支; 仅在原版未修改时用于自动补齐。
    $anchor = @'
        detail: `${tool} 需要授权${reason}`,
      }
    }
    default:
      return undefined
'@
    $insert = @'
        detail: `${tool} 需要授权${reason}`,
      }
    }
    case 'tool/call': {
      // 提问(ask_user_question): 拾起"提问"这个可能被忽略的事件线(与 approval/asked 同级)。
      // 只根 agent(子代理提问视为子代理内部噪音, 不打扰), 正文尽量带问题文本。
      const data = event.data ?? {}
      if (data.name !== 'ask_user_question') return undefined
      if (event.origin === 'subagent') return undefined
      let detail = '需要你回答'
      try {
        const raw = data.arguments ?? data.input ?? data.args
        const parsed = typeof raw === 'string' ? JSON.parse(raw) : raw
        const qs = parsed?.questions ?? data.questions
        if (Array.isArray(qs) && qs.length > 0) {
          const first = qs[0]
          const text = typeof first === 'string' ? first : (typeof first?.question === 'string' ? first.question : '')
          if (text) detail = `需要你回答：${text}`
        }
      } catch { /* 解析失败回退通用文案 */ }
      return { event: 'ask/question', kind: 'question', headline: '🙋 需要你回答', level: 'timeSensitive', detail }
    }
    default:
      return undefined
'@
    if ($t.Contains($anchor)) {
      $t = $t.Replace($anchor, $insert)
      [System.IO.File]::WriteAllText($event, $t, (New-Object System.Text.UTF8Encoding($false)))
      Write-Host "[提问] 已重打: tool/call(ask_user_question) 分支" -ForegroundColor Green
    } else {
      Write-Host "[提问] 找不到原版锚点(审批分支结尾+default), 无法自动插入; 请核对 event-listener.mjs 的 intentOfSessionEvent" -ForegroundColor Yellow
    }
  }
} else {
  Write-Host "[提问] 文件不存在 (插件未装?): $event" -ForegroundColor Yellow
}

Write-Host "== 校验完成 ==" -ForegroundColor Cyan
Write-Host "提示: 补丁都在 node_modules 内, dsh-notifier 升级/重装会被覆盖; 建议每次更新后跑一次本脚本, 然后重启 dsh web。" -ForegroundColor Gray
