<div align="center">

<img src="Assets.xcassets/AppBrandIcon.imageset/AppBrandIcon.png" alt="VoxFrame App Icon" width="128" />

# VoxFrame

### *Every old photo holds a story. Just talk — and keep it forever.*

<p>
  <strong>English</strong> &nbsp;·&nbsp; <a href="README_zh.md">简体中文</a>
</p>

</div>

---

> **Every family drawer holds a stack of old photos.**
> **Every photo holds a story waiting for someone to ask.**
>
> AI moves faster every month — yet tiny buttons, sign-in walls, keyboards, and robotic voices quietly leave our parents and grandparents at the door.
>
> **VoxFrame** hides all of that behind a single, warm conversation. Pick a photo, talk as if you're chatting with family, and watch spoken memories become a Polaroid keepsake diary you can **read, listen to, and share as a printable PDF**.

<br />

<div align="center">
  <img src="docs/images/story-flow.svg" alt="How VoxFrame works: Pick a photo, chat like family, keep and share forever" width="100%" />
</div>

<br />

## ✨ A 30-Second Story

Imagine sitting with your grandmother on a Sunday afternoon:

1. **She taps one button** — *Guest Mode* — and picks a sunny 2019 photo from West Lake. No account, no settings maze.
2. **VoxFrame notices the photo gently** — *"What a lovely autumn afternoon at West Lake! Who went along with you that day?"* — spoken aloud in a warm, natural voice right on the phone.
3. **She holds the big orange button and just talks.** If a local accent turns *"West Lake"* into a funny typo, a soft check card pops up and asks aloud — she speaks once to fix it, without touching a keyboard.
4. **When she's finished reminiscing**, VoxFrame weaves her own words and photos into a **warm cream-paper Polaroid diary** — ready to read in extra-large print, listen to anytime, or send to the family group chat as a **beautiful A4 PDF**.

---

## 🧡 Why Elders Actually Enjoy Using It

<div align="center">
  <img src="docs/images/why-voxframe.svg" alt="Typical AI Apps vs VoxFrame" width="100%" />
</div>

<br />

| | Designed for Real Life |
| :--- | :--- |
| 🎙️ **Speak, Don't Type** | Hold anywhere on the voice bar to talk. Before sending, a calm **Voice Check Card** catches accent slips and lets you correct them by voice. |
| 💬 **Listens Like Family** | Short, warm, open-ended questions — never cold bullet points, never annoying yes/no quizzes, and never pushing if a detail is forgotten. |
| 🔊 **Warm Voice, Zero Internet Needed** | Built-in offline Mandarin neural voice starts speaking in ~0.3 seconds — smooth, gentle, and completely free of robotic buzz or network lag. |
| 🔍 **Eyes-First Reading (85% – 160%)** | Drag one slider to scale text all the way up to **160% Extra Large** — across chats, diaries, the sidebar, and the Settings screen itself. |
| 📖 **Keepsakes Worth Passing Down** | Interleaved Polaroid layouts on warm paper, sorted by *when you recorded it* or *when the memory happened*, with one-tap **Listen** and **PDF Export**. |
| ✋ **Effortless Gestures** | Swipe right from anywhere to open your diary timeline & chat history. Even after a diary is created, just say *"add that it rained later"* to polish it effortlessly. |

---

## 🚀 Try It on Your iPhone

Everything is built natively with **SwiftUI** for iOS 17+.

1. **Clone & open** `VoxFrame.xcodeproj` in Xcode.
2. **Create `Local.xcconfig`** in the project root (already git-ignored so your keys stay private):
   ```xcconfig
   DEVELOPMENT_TEAM = YOUR_APPLE_TEAM_ID
   COMMANDCODE_API_KEY = YOUR_API_KEY
   ```
3. *(Optional)* **Add offline voice weights**: Place the bundled `matcha-icefall-zh-baker` model folder and `vocos-22khz-univ.onnx` inside `TTSModels/` to enable the 100% offline warm Mandarin voice (otherwise VoxFrame gracefully falls back to Apple's system voice).
4. Press **Run (`⌘R`)** on your iPhone — and hand it to someone whose stories deserve to be remembered.

<details>
<summary><strong>🛠️ For curious developers: what's under the hood?</strong></summary>

<br />

- **UI & Persistence**: Pure SwiftUI (`@Observable`), local on-device storage for original photos, sessions, diaries, and exported PDFs.
- **Multimodal Companion**: Vision + EXIF date/GPS reverse-geocoding + lightweight conversational skills that gently extract people, places, and time into memory notes.
- **On-Device Offline Voice**: Sherpa-ONNX (wrapped as a local iOS-only Swift Package in `Packages/SherpaOnnx`) running Matcha-TTS + Vocos 22kHz (with optional Kokoro v1.1 multi-voice plug-in support) and chunked pipelined audio playback.
- **Native PDF Keepsakes**: Zero-dependency `UIGraphicsPDFRenderer` A4 editorial layout with cream paper texture, Polaroid photo frames, and automatic pagination.

</details>

---

<div align="center">
  <sub>Built with warmth for the elders whose stories shaped ours.</sub>
</div>
