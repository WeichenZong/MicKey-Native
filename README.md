# MicKey Native 1.4

Use the microphone key on a USB air mouse to dictate in your AI chat. Press AI again to finish dictating, review the draft, then press OK (Enter) to send.

**[Download 1.4 ZIP](https://github.com/WeichenZong/MicKey-Native/archive/refs/heads/main.zip)** · Windows 10/11 · MIT · [中文说明](#中文说明)

**Windows 一键安装**　解压后双击 `MicKey-Setup.cmd`。隐私保护、按键静音和登录自启已整合。Chrome 和 Edge 默认使用 Windows 辅助功能识别听写按钮，无需预先加载扩展。先在网站选好遥控器麦克风并允许访问，点输入框后按 AI。若按钮无法识别，打开安装向导的备用扩展说明。

**One installer for desktop apps, Chrome and Edge.** Extract the ZIP and run `MicKey-Setup.cmd`. Select the remote mic, allow access when prompted and focus the chat input. Press AI when the dictation button is visible. Use the optional extension only if needed.

## Privacy / 隐私保护

**This is a software mute, not a hardware switch.** Only use with a verified USB 1915:1025 capture endpoint. Disconnect the receiver if in doubt. No other input, including a fallback laptop mic, is protected. Select the remote microphone inside your AI app. Other apps using the same device may hear audio while it is unmuted. Exclusive-mode audio can bypass software mute.

- On startup the guard follows Windows Plug and Play parent devices. It refuses to unmute when no unique matching microphone is found. A missing match means the device may still be live.
- Press AI in a supported foreground app. Wait for the recording indicator before speaking. MicKey no longer plays key sounds. Windows USB sound settings are unchanged. Press again to mute before ending dictation. OK still acts as Enter.
- A foreground switch, failed document check, lost web marker, 60-second limit or missing listener heartbeat triggers a mute attempt. This does not end an app's recording session. Some apps may need manual completion. An app can change its own mute state. A crash, suspended OS, device reconnect or failed driver can leave a gap in protection.
- The 1.4 extension temporarily prefixes the tab title with a random MicKey marker after a start click. This is a focus hint, not authentication. Reload the extension and all AI tabs when upgrading. A site title change can mute early.
- Reopen `%LOCALAPPDATA%\MicKeyNative\privacy.txt` to see the last check. Verify a recent timestamp and MUTED in Windows before relying on it. LIVE indicates an open window. UNVERIFIED means disconnect and investigate. The local meter stops on page hide or after 15 seconds. It does not unmute your microphone. Uninstalling leaves the mic muted if possible.

**先看状态再使用。** 打开 `%LOCALAPPDATA%\MicKeyNative\privacy.txt` 确认时间是最近几秒，待机显示 MUTED，并核对 Windows 麦克风静音图标。按 AI 后出现 LIVE，再按应恢复 MUTED。切换窗口或超过 60 秒也会尝试静音。显示 UNVERIFIED、时间过期或系统没有静音，请拔掉接收器。此功能不能让硬件断电。必须将应用输入选成遥控器麦克风。其他应用在开麦期间也能使用同一设备。

## Install

1. Extract the ZIP and double-click `MicKey-Setup.cmd`. This unsigned, readable installer includes the application source. It looks for Python 3.10–3.13, tries WinGet if needed, installs hidapi 0.16.0 and pycaw 20251023 from PyPI in a private environment and creates a sign-in shortcut. Internet access is needed.
2. In Chrome or Edge, click the chat input on a supported HTTPS site. MicKey checks the focused document URL and button through Windows UI Automation. It checks the same document and URL periodically while active. It does not change browser security policies, microphone permissions or your default input. Some browsers do not expose the document URL or buttons.
3. Select the remote microphone and approve the site's request if you trust it. A first permission prompt may interrupt a session. Finish it and retry. Wait for the recording indicator before talking.

### Optional extension / 备用扩展

If automatic recognition fails, open `chrome://extensions/` or `edge://extensions/`, enable Developer mode and choose **Load unpacked**. Select `%LOCALAPPDATA%\MicKeyNative\Browser`. Reload after upgrades and refresh your chat tabs. To prefer the extension for all browser actions, create an empty `extension-only.flag` in `%LOCALAPPDATA%\MicKeyNative`. Delete it to return to automatic mode. The welcome page includes bilingual steps. Web bindings and keyboard shortcuts below require the extension.

## Controls

| Action | Control |
| --- | --- |
| Start or finish dictation | Remote AI button (Ctrl+Shift+Y tests web UI only) |
| Send after reviewing the focused draft | OK (Enter) |
| Bind a web microphone | Alt+Shift+click the microphone |
| Bind the finish control during dictation | Ctrl+Alt+click the transcription checkmark |
| Clear web bindings | Ctrl+Shift+U |
| Bind a desktop microphone | Hover the microphone and press Ctrl+Shift+AI |

OK and ordinary Enter are indistinguishable. Without the extension, OK relies on native Enter-to-send. After dictation, the optional extension focuses a recognizable editor and uses a single nearby Send button for plain Enter when available. Otherwise the app handles Enter. Desktop apps need native Enter-to-send. Verify focus before pressing OK. Do not bind a send or voice-call control as a microphone.

## Compatibility and limits

The receiver must expose USB `1915:1025`, Consumer Control `000C:0001`, with reports `02 CF 00` and `02 00 00`. Exit other remappers first. Only applications with accessible native dictation controls can work. Voice calls and terminal-only clients are outside this integration.

The extension targets 20 HTTPS host patterns including ChatGPT, Gemini, Claude, Copilot, Grok, Perplexity, DeepSeek, Mistral, Qwen, Kimi, Doubao, Poe, Meta AI and Google AI Studio. See the embedded manifest for the exact list. Desktop support uses Windows UI Automation with a process allowlist. These are integration targets, not a tested compatibility matrix. Interface changes, missing labels and language settings can affect recognition.

## Privacy and removal

The Windows listener reads the remote's consumer-control reports. The optional fallback sends F19 to supported foreground browsers, including on unrelated tabs. F20 is reserved for stop requests. The extension runs only on listed sites. It examines visible controls and draft presence locally. It stores button signatures in extension storage. MicKey has no telemetry or transcription backend. Your AI service handles audio. The optional local mic test uses the selected microphone for level monitoring only.

Local status logs can include timestamps, foreground process names and mute status. Review before sharing. Remove the extension in the browser, then run `%LOCALAPPDATA%\MicKeyNative\Uninstall.cmd`. This removes the local launcher, sign-in shortcut and private environment. System Python remains installed.

## 中文说明

1.4 已集成静音补丁，无需单独安装。MicKey 不再主动播放按键提示音，Windows 的 USB 插拔声音设置保持不变。请等应用显示录音状态后再说话。

首次安装和升级均运行同一个安装程序。只有自动模式识别失败时才需要备用扩展，具体步骤见欢迎页。浏览器和网站可能需要你确认麦克风权限。已安装扩展的用户请重新加载扩展并刷新聊天页。

**AI 开始听写 → AI 结束并保留文字 → 检查文字和输入焦点 → OK 发送。** OK 等同普通回车。桌面版需要应用本身支持回车发送。具体兼容性取决于遥控器型号和应用是否提供听写按钮。程序登录自启，安装目录中的 README.txt 包含绑定方法和故障排查说明。

