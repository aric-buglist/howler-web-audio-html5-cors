# DSR 预览远程音频 CORS 问题分析日志

- 日期：2026-12-11
- 涉及页面：`https://elp-beta.luca-ai-bio.com/apps/homework-h5/index.html#/questions/0?mode=preview`
- 资源桶：`https://elp-asset.luca-ai-bio.com`
- 受影响音频示例：`https://elp-asset.luca-ai-bio.com/user-upload/courseware/202612/09/13c2bd4a-1bea-4c8f-bb2f-fa2f1f5417fc.mp3`
- 相关包：`@jswork/howler-audio-manager`、Howler.js 2.2.4、`@jswork/react-questkit`、`homework-h5`

## 1. 现象

教师端题目预览通过 iframe 嵌入 H5 预览页。预览 DSR 跟读题目时，示范音加载失败，浏览器控制台报跨域错误：

```text
Access to fetch at
'https://elp-asset.luca-ai-bio.com/user-upload/courseware/202612/09/13c2bd4a-1bea-4c8f-bb2f-fa2f1f5417fc.mp3'
from origin 'https://elp-beta.luca-ai-bio.com'
has been blocked by CORS policy: No 'Access-Control-Allow-Origin' header is present on the requested resource.

Uncaught (in promise) TypeError: Failed to fetch
```

后续直接在 H5 预览页执行同样的远程音频请求，请求可以正常完成；当前 OSS 响应也已经返回 CORS 头。

## 2. 先排除 iframe 配置问题

### 2.1 实际 iframe 标记

教师端预览组件位于：

```text
teachbench-web/src/components/activity-set/question-preview-frame.tsx
```

实际 iframe 只有 `src`、`title` 和样式类：

```tsx
<iframe
  ref={iframeRef}
  src={iframeSrc}
  title="题目预览"
  className="block h-full w-full border-0"
/>
```

没有以下会限制源或修改远程请求行为的属性：

- 没有 `sandbox`
- 没有 `allow`
- 没有 `referrerPolicy`
- 没有 `crossorigin`
- 没有把 iframe 指向跨域父页面

### 2.2 PhoneFrame 不是浏览器沙箱

`@jswork/react-phone-frame` 在项目中只作为手机外观容器。检查发布后的 `dist/phone-frame.js`，它只渲染外层 `div`、状态栏、刘海和内容插槽，不创建第二个 iframe，也不设置 `sandbox`。

### 2.3 同源关系

父页面和 H5 预览页都在：

```text
https://elp-beta.luca-ai-bio.com
```

只是路径不同：

- 教师端：`/apps/teachbench-web/...`
- H5 预览：`/apps/homework-h5/...`

它们属于同源页面。postMessage 只负责把题目草稿 JSON 注入 iframe，不会改变 iframe 内远程音频请求的 `Origin`。

### 2.4 iframe 结论

当前 iframe 配置不是 CORS 缺失的原因。

真正会造成匿名源 / `Origin: null` 的常见情况是 iframe 设置了不含 `allow-same-origin` 的 `sandbox`。但本项目实际标记中不存在这个属性，`PhoneFrame` 也没有追加沙箱属性。

## 3. 浏览器音频播放的两条路径

### 3.1 HTML5 Audio / 普通媒体元素

普通 `<audio src="remote.mp3">` 或 Howler `html5: true` 由浏览器媒体元素负责加载和播放。JavaScript 不读取完整音频二进制，也不调用 `decodeAudioData()` 解码。

因此，跨源媒体在这种模式下通常不会因为“JS 读取响应内容”而触发 CORS 限制；只有设置了 `crossorigin` 属性、主动要求把媒体作为可脚本访问资源时，才需要 CORS。

### 3.2 Web Audio 解码路径

Web Audio 要在 JavaScript 中控制音频节点，通常需要先拿到解码后的 `AudioBuffer`：

```text
remote mp3
  → fetch / XHR
  → response.arrayBuffer()
  → AudioContext.decodeAudioData(arrayBuffer)
  → AudioBufferSourceNode
```

这个过程中浏览器必须把跨源响应内容暴露给 JavaScript。响应缺少 `Access-Control-Allow-Origin` 时，浏览器会拦截并报 CORS 错误。

Howler 内部也区分这两条路径：

```js
self._html5 = o.html5 || false;
self._webAudio = Howler.usingWebAudio && !self._html5;
```

也就是：

- `html5: false`：默认 Web Audio，远程音频会进入 Web Audio 加载 / 解码模型；
- `html5: true`：使用 HTMLAudio 元素，不要求 JavaScript 读取音频二进制。

## 4. 当时代码路径

### 4.1 AudioManager 修复前

`@jswork/howler-audio-manager` 最初创建 URL Howl 时只传：

```ts
new this.HowlConstructor({
  src: [url],
  preload: true
});
```

没有暴露 `html5`，也没有暴露其他 Howler 选项。因此 Howler 使用默认 Web Audio 模式。

### 4.2 H5 侧 manager 没有开启 HTML5

`homework-h5/src/shared/providers/audio-provider.tsx` 中：

```ts
const [manager] = useState(() => new AudioManager());
```

没有传 Howler 选项。

### 4.3 QuestKit 内部 manager 也没有开启 HTML5

DSR 示范音和录音回放位于：

```text
react-questkit/packages/lib/src/questions/follow-read/use-follow-recorder.ts
```

内部同样是延迟创建默认 manager：

```ts
if (!audioManagerRef.current) {
  audioManagerRef.current = new AudioManager();
}
```

示范音调用：

```ts
manager.playUrl(demoUrl, {
  onEnd: settle,
  onStop: settle,
  onError: () => {
    settle();
    void speakTargetText();
  }
});
```

没有传 `html5: true`。

## 5. 为什么“直接 fetch 成功”不能排除音频引擎问题

排查后期直接在 H5 页面请求同一个 mp3 可以成功，这只能说明：

1. OSS 当前已经能对 `https://elp-beta.luca-ai-bio.com` 返回 CORS 响应；
2. 网络路径和资源地址本身可用。

它不能证明 Web Audio 播放路径不需要 CORS。

区别在于：

- 手动 `fetch()` 成功时，响应已经被 CORS 允许；
- Web Audio 路径要求浏览器把响应字节交给 JS 解码；
- 如果服务端没有返回 CORS 头，即使 `<audio>` 能播放，`fetch + arrayBuffer + decodeAudioData` 也会被浏览器拦截；
- 反过来，开启 Howler `html5: true` 后，播放不依赖 JS 读取完整音频二进制，可以绕开这种 Web Audio 解码型 CORS 限制。

## 6. OSS 当前响应验证

对同一个资源分别请求普通 GET 和分片 GET，当前响应均包含 CORS 头：

```text
HTTP/1.1 200 OK
Access-Control-Allow-Origin: https://elp-beta.luca-ai-bio.com
Access-Control-Allow-Credentials: true
Access-Control-Allow-Methods: GET, POST, PUT, HEAD
Access-Control-Expose-Headers: ETag
```

分片请求：

```text
HTTP/1.1 206 Partial Content
Access-Control-Allow-Origin: https://elp-beta.luca-ai-bio.com
Access-Control-Allow-Credentials: true
Access-Control-Allow-Methods: GET, POST, PUT, HEAD
Access-Control-Expose-Headers: ETag
Content-Range: bytes 0-1023/39868
```

这说明当时浏览器看到的“No Access-Control-Allow-Origin header”更可能是 OSS CORS 规则未生效、未覆盖该请求，或早期配置缺失；后续 OSS 配置已补齐或恢复。

## 7. 根因归纳

### 直接原因

远程 mp3 走了 Web Audio 加载 / 解码模型。浏览器需要把跨源音频响应交给 JavaScript 读取并解码，因此该响应必须满足 CORS。早期响应缺少 `Access-Control-Allow-Origin`，请求被浏览器拦截。

### 触发条件

- Howler / AudioManager 默认没有开启 HTML5 Audio；
- 调用方没有为远程示范音传入 `html5: true`；
- OSS 当时对该跨源请求没有返回可用的 CORS 响应头；
- 预览 iframe 本身没有沙箱配置问题，不是导致 `Origin` 异常或 CORS 头缺失的原因。

### 容易误判的点

- “H5 单独打开能 fetch 成功”只代表当时 OSS CORS 已可用，不代表 Web Audio 解码路径不依赖 CORS；
- “教师端用 iframe 嵌入 H5”不会让同源页面变成匿名源；
- 普通媒体元素播放和 Web Audio 解码对 CORS 的要求不同，不能用 `<audio>` 能播放来推断 Howler Web Audio 模式也不需要 CORS。

## 8. 已采用 / 建议的修复方向

### 8.1 补齐并固化 OSS CORS

OSS 应对页面源返回：

```http
Access-Control-Allow-Origin: https://elp-beta.luca-ai-bio.com
Access-Control-Allow-Credentials: true
Access-Control-Expose-Headers: ETag
```

并确认普通 GET、206 Range、预检 OPTIONS 等场景行为一致。

### 8.2 播放类远程音频优先使用 HTML5 Audio

`@jswork/howler-audio-manager` 1.0.4 已暴露：

- 构造器默认 Howler 选项：`new AudioManager({ howl: { html5: true } })`
- 单个 URL 选项：`playUrl(url, { html5: true })`
- 其他 Howler 选项：`playUrl(url, { howl: { mute: false, loop: false } })`

对课程示范音、录音回放、TTS 这类一次性播放资源，建议使用 HTML5 Audio：

```ts
manager.playUrl(demoUrl, {
  html5: true,
  onEnd: settle,
  onStop: settle,
  onError: settle
});
```

或在 manager 初始化时统一开启：

```ts
const manager = new AudioManager({
  howl: {
    html5: true
  }
});
```

### 8.3 不要让 html5 选项代替真正的音频分析 CORS

如果业务代码主动执行以下操作：

```ts
const response = await fetch(audioUrl);
const buffer = await response.arrayBuffer();
const decoded = await audioContext.decodeAudioData(buffer);
```

那么即使 Howler 改成 HTML5 播放，这条 JS 读取路径仍然需要 CORS，或需要改为同源媒体代理。

`html5: true` 只能避免“播放音频时通过 Howler Web Audio 解码读取二进制”，不能移除评分、波形分析、语音对比等业务代码主动发起的音频读取请求。

## 9. 注意事项

1. Howl 选项只在 Howl 实例创建时生效。同一个 URL 已被缓存后，后续再传不同 `html5` 不会重建旧实例。
2. `html5: true` 适合一次性远程播放；Web Audio 在多音效同步、sprite、精细节点控制上仍有自己的适用场景。
3. 如果部署后仍报 CORS，需要先确认浏览器实际加载的 manager / QuestKit 版本是否包含新代码和新 lockfile。
4. 若远程音频需要被 JavaScript 读取做分析、打分或波形展示，应优先走同源代理，不要依赖媒体元素模式绕过 CORS。

## 10. 本 demo 对应关系

- `src/index.html`：对比普通 HTMLAudio、Web Audio `fetch + decodeAudioData`、Howler `html5: false`、Howler `html5: true`。
- `src/iframe-host.html`：验证同源 iframe 在没有 `sandbox` 时只是容器，不改变音频请求的安全模型。
- `README.md`：本地启动方式和路径对照表。
