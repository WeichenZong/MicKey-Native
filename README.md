# MicKey Native 1.4 beta

Use the microphone key on a USB air mouse to dictate in your AI chat. Press AI again to finish dictating, review the draft, then press OK (Enter) to send.

**[Download 1.4 beta ZIP](https://github.com/WeichenZong/MicKey-Native/archive/refs/heads/privacy-v1.4.zip)** · Windows 10/11 · MIT · [中文说明](#中文说明)

## Privacy preview / 隐私预览版

**This is a software mute, not a hardware switch.** Only use with a verified USB 1915:1025 capture endpoint. Disconnect the receiver if in doubt. No other input, including a fallback laptop mic, is protected. Select the remote microphone inside your AI app. Other apps using the same device may hear audio while it is unmuted. Exclusive-mode audio can bypass software mute.

- On startup the guard follows Windows Plug and Play parent devices. It refuses to unmute when no unique matching microphone is found. A missing match means the device may still be live.
- Press AI in a supported foreground app. Wait for the recording indicator before speaking. MicKey no longer plays key sounds. Windows USB sound settings are unchanged. Press again to mute before ending dictation. OK still acts as Enter.
- A foreground switch, lost web marker, 60-second limit or missing listener heartbeat triggers a mute attempt. This does not end an app's recording session. Some apps may need manual completion. An app can change its own mute state. A crash, suspended OS, device reconnect or failed driver can leave a gap in protection.
- The 1.4 extension temporarily prefixes the tab title with a random MicKey marker after a start click. This is a focus hint, not authentication. Reload the extension and all AI tabs when upgrading. A site title change can mute early.
- Reopen `%LOCALAPPDATA%\MicKeyNative\privacy.txt` to see the last check. Verify a recent timestamp and MUTED in Windows before relying on it. LIVE indicates an open window. UNVERIFIED means disconnect and investigate. The local meter stops on page hide or after 15 seconds. It does not unmute your microphone. Uninstalling leaves the mic muted if possible.

**先看状态再使用。** 打开 `%LOCALAPPDATA%\MicKeyNative\privacy.txt` 确认时间是最近几秒，待机显示 MUTED，并核对 Windows 麦克风静音图标。按 AI 后出现 LIVE，再按应恢复 MUTED。切换窗口或超过 60 秒也会尝试静音。显示 UNVERIFIED、时间过期或系统没有静音，请拔掉接收器。此功能不能让硬件断电。必须将应用输入选成遥控器麦克风。其他应用在开麦期间也能使用同一设备。

## Install

1. Extract the ZIP and double-click `MicKey-Setup.cmd`. This unsigned, readable installer includes the application source. It looks for Python 3.10–3.13, tries WinGet if needed, installs hidapi and pycaw 0.16.0 from PyPI in a private environment and creates a sign-in shortcut. Internet access is needed.
2. For Chrome or Edge, open `chrome://extensions/` or `edge://extensions/`, enable Developer mode and choose **Load unpacked**. Select `%LOCALAPPDATA%\MicKeyNative\Browser`. To upgrade, reload the extension and refresh your AI tabs.
3. Allow microphone access in the AI app and select the remote's audio device. Open the local **Mic test** from the welcome page to verify the input. Some hardware requires holding the key while talking.

## Controls

| Action | Control |
| --- | --- |
| Start or finish dictation | Remote AI button (Ctrl+Shift+Y tests web UI only) |
| Send after reviewing the focused draft | OK (Enter) |
| Bind a web microphone | Alt+Shift+click the microphone |
| Bind the finish control during dictation | Ctrl+Alt+click the transcription checkmark |
| Clear web bindings | Ctrl+Shift+U |
| Bind a desktop microphone | Hover the microphone and press Ctrl+Shift+AI |

OK and ordinary Enter are indistinguishable. After dictation, the extension focuses a recognizable editor and uses a single nearby Send button for plain Enter when available. Otherwise the app handles Enter. Desktop apps need native Enter-to-send. Verify focus before pressing OK. Do not bind a send or voice-call control as a microphone.

## Compatibility and limits

The receiver must expose USB `1915:1025`, Consumer Control `000C:0001`, with reports `02 CF 00` and `02 00 00`. Exit other remappers first. Only applications with accessible native dictation controls can work. Voice calls and terminal-only clients are outside this integration.

The extension targets 20 HTTPS host patterns including ChatGPT, Gemini, Claude, Copilot, Grok, Perplexity, DeepSeek, Mistral, Qwen, Kimi, Doubao, Poe, Meta AI and Google AI Studio. See the embedded manifest for the exact list. Desktop support uses Windows UI Automation with a process allowlist. These are integration targets, not a tested compatibility matrix. Interface changes, missing labels and language settings can affect recognition.

## Privacy and removal

The Windows listener reads the remote's consumer-control reports. It sends F19 to supported foreground browsers, including on unrelated tabs. F20 is reserved for stop requests. The extension runs only on listed sites. It examines visible controls and draft presence locally. It stores button signatures in extension storage. MicKey has no telemetry or transcription backend. Your AI service handles audio. The optional local mic test uses the selected microphone for level monitoring only.

Local status logs can include timestamps, foreground process names and mute status. Review before sharing. Remove the extension in the browser, then run `%LOCALAPPDATA%\MicKeyNative\Uninstall.cmd`. This removes the local launcher, sign-in shortcut and private environment. System Python remains installed.

## 中文说明

1.4 已集成静音补丁，无需单独安装。MicKey 不再主动播放按键提示音，Windows 的 USB 插拔声音设置保持不变。请等应用显示录音状态后再说话。

下载 ZIP，解压后双击 MicKey-Setup.cmd。安装后会打开中英文向导。首次使用网页版需要在扩展管理页开启开发者模式，加载 `%LOCALAPPDATA%\MicKeyNative\Browser`。升级时点扩展的重新加载按钮，刷新聊天网页。

**AI 开始听写 → AI 结束并保留文字 → 检查文字和输入焦点 → OK 发送。** OK 等同普通回车。桌面版需要应用本身支持回车发送。具体兼容性取决于遥控器型号和应用是否提供听写按钮。程序登录自启，安装目录中的 README.txt 包含绑定方法和故障排查说明。
