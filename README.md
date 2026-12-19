# MicKey Native 1.3

Use the microphone key on a USB air mouse to dictate in your AI chat. Press AI again to finish dictating, review the draft, then press OK (Enter) to send.

**[Download MicKey-Setup.cmd](https://raw.githubusercontent.com/WeichenZong/MicKey-Native/main/MicKey-Setup.cmd)** · Windows 10/11 · MIT · [中文说明](#中文说明)

## Install

1. Save the linked file as `MicKey-Setup.cmd` and double-click it. This unsigned, readable installer includes the application source. It looks for Python 3.10–3.13, tries WinGet if needed, installs hidapi 0.16.0 from PyPI in a private environment and creates a sign-in shortcut. Internet access is needed.
2. For Chrome or Edge, open `chrome://extensions/` or `edge://extensions/`, enable Developer mode and choose **Load unpacked**. Select `%LOCALAPPDATA%\MicKeyNative\Browser`. To upgrade, reload the extension and refresh your AI tabs.
3. Allow microphone access in the AI app and select the remote's audio device. Open the local **Mic test** from the welcome page to verify the input. Some hardware requires holding the key while talking.

## Controls

| Action | Control |
| --- | --- |
| Start or finish dictation | AI button, or Ctrl+Shift+Y on the web |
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

The Windows listener reads the remote's consumer-control reports. It sends F19 to supported foreground browsers, including on unrelated tabs. The extension runs only on listed sites. It examines visible controls and draft presence locally. It stores button signatures in extension storage. MicKey has no telemetry or transcription backend. Your AI service handles audio. The optional local mic test uses the selected microphone for level monitoring only.

Local status logs can include timestamps, foreground process names and short button labels. Review before sharing. Remove the extension in the browser, then run `%LOCALAPPDATA%\MicKeyNative\Uninstall.cmd`. This removes the local launcher, sign-in shortcut and private environment. System Python remains installed.

## 中文说明

下载上方安装脚本，双击运行。安装后会打开中英文向导。首次使用网页版需要在扩展管理页开启开发者模式，加载 `%LOCALAPPDATA%\MicKeyNative\Browser`。升级时点扩展的重新加载按钮，刷新聊天网页。

**AI 开始听写 → AI 结束并保留文字 → 检查文字和输入焦点 → OK 发送。** OK 等同普通回车。桌面版需要应用本身支持回车发送。具体兼容性取决于遥控器型号和应用是否提供听写按钮。程序登录自启，安装目录中的 README.txt 包含绑定方法和故障排查说明。
