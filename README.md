# howler-web-audio-html5-cors

Private minimal reproduction for the DSR preview remote-audio CORS issue.

## What this demonstrates

- A plain `<audio>` element / Howler `html5: true` keeps media loading inside the browser media element.
- Web Audio decoding reads the remote audio bytes in JavaScript: `fetch()` / XHR → `ArrayBuffer` → `decodeAudioData()`. That path is a JS-readable cross-origin response and depends on CORS headers.
- The preview iframe in production had no `sandbox` restriction and was same-origin with the H5 page, so the iframe wrapper itself was not the cause of the missing CORS response.

## Run locally

```bash
cd howler-web-audio-html5-cors
python3 -m http.server 8080
```

Open:

- `http://localhost:8080/index.html` — audio playback path comparison.
- `http://localhost:8080/fixed.html` — fixed version using HTML5 Audio / Howler `html5: true`.
- `http://localhost:8080/iframe-host.html` — same-origin iframe wrapper check.

Optional audio URL override:

```text
http://localhost:8080/index.html?audio=https://example.com/sample.mp3
```

## Expected behavior

| Path | JavaScript reads audio bytes? | Depends on CORS for playback? |
| --- | --- | --- |
| `<audio src="remote.mp3">` | No | Normally no |
| `new Howl({ html5: true })` | No | Normally no |
| `fetch(remote.mp3).then(r => r.arrayBuffer())` | Yes | Yes |
| `decodeAudioData(arrayBuffer)` | Yes | Yes |
| `new Howl({ html5: false })` Web Audio mode | Yes, through Howler's Web Audio loader | Yes |

## Detailed analysis

See [`docs/analysis.md`](docs/analysis.md).
