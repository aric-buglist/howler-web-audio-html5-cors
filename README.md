# Howler Web Audio 远程音频 CORS 最小复现

本仓库用于复现 DSR 预览中远程音频触发 CORS 的问题，并对比“普通 HTML5 Audio / Howler `html5: true`”和“Web Audio 解码路径”的差异。

## 页面说明

- `src/index.html`：问题路径对比页。
  - 普通 `<audio>` 元素
  - Web Audio：`fetch → ArrayBuffer → decodeAudioData()`
  - Howler `html5: false`（Web Audio 模式）
  - Howler `html5: true`（HTML5 Audio 模式）
- `src/fixed.html`：修复版本，只使用 HTML5 Audio / Howler `html5: true` 播放远程音频。
- `src/iframe-host.html`：同源 iframe 容器检查，用于排除预览 iframe 沙箱配置导致 CORS 的可能性。
- `docs/analysis.md`：完整问题分析日志。

`src/` 目录即 GitHub Pages 的发布目录，页面之间的相对链接都在该目录内闭合。

## 本地运行

```bash
cd howler-web-audio-html5-cors/src
python3 -m http.server 8080
```

打开：

- 对比页：`http://localhost:8080/index.html`
- 修复页：`http://localhost:8080/fixed.html`
- iframe 检查页：`http://localhost:8080/iframe-host.html`

也可以通过查询参数指定音频地址：

```text
http://localhost:8080/index.html?audio=https://example.com/sample.mp3
http://localhost:8080/fixed.html?audio=https://example.com/sample.mp3
```

## 路径对照表

| 播放路径 | JavaScript 是否读取音频二进制 | 播放是否依赖 CORS |
| --- | --- | --- |
| `<audio src="remote.mp3">` | 否 | 通常否 |
| Howler `html5: true` | 否 | 通常否 |
| `fetch(remote.mp3).then(res => res.arrayBuffer())` | 是 | 是 |
| `decodeAudioData(arrayBuffer)` | 是 | 是 |
| Howler `html5: false`（Web Audio 模式） | 是，通过 Howler 内部 Web Audio 加载器读取 | 是 |

## 结论

普通 `<audio>` 或 Howler `html5: true` 由浏览器媒体元素负责加载和播放，JavaScript 不会读取完整音频二进制，因此通常不会因为“JS 读取跨源响应”而触发 CORS。

Web Audio 模式需要先把远程音频读取成 `ArrayBuffer`，再交给 `AudioContext.decodeAudioData()` 解码。这个响应会暴露给 JavaScript，所以必须返回正确的 CORS 响应头。

如果业务代码主动读取音频做评分、波形分析、语音对比等，即使播放改成 HTML5 Audio，这条主动读取请求仍然需要 CORS，或需要走同源媒体代理。

## 在线地址

- 对比页：https://aric-buglist.github.io/howler-web-audio-html5-cors/
- 修复页：https://aric-buglist.github.io/howler-web-audio-html5-cors/fixed.html
- 分析日志：https://github.com/aric-buglist/howler-web-audio-html5-cors/blob/main/docs/analysis.md
