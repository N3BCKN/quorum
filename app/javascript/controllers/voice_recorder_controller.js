import { Controller } from "@hotwired/stimulus"

// Records a voice note with the MediaRecorder API, previews it, then injects the
// recorded blob into the composer's hidden file input and submits the form — so it
// rides the SAME send pipeline as a text/image message (persist → transcode job →
// broadcast). Mic-permission denial shows a readable message instead of crashing.
//
// Hard length cap (matches the server's MAX_VOICE_SECONDS): recording auto-stops,
// so a runaway recording can't produce an oversized upload.
export default class extends Controller {
  static targets = ["form", "input", "panel", "timer", "preview", "error", "controls", "previewControls"]
  static values = { maxSeconds: { type: Number, default: 120 } }

  connect() {
    this.chunks = []
    this.elapsed = 0
  }

  disconnect() {
    this.teardown()
  }

  async start() {
    this.clearError()
    if (!navigator.mediaDevices?.getUserMedia || typeof MediaRecorder === "undefined") {
      this.showError("Voice recording isn't supported in this browser.")
      return
    }

    try {
      this.stream = await navigator.mediaDevices.getUserMedia({ audio: true })
    } catch (e) {
      // NotAllowedError (denied), NotFoundError (no mic), etc. — never throw.
      this.showError("Microphone access is blocked. Allow it in your browser to record.")
      return
    }

    this.chunks = []
    this.recorder = new MediaRecorder(this.stream, this.recorderOptions())
    this.recorder.addEventListener("dataavailable", (e) => {
      if (e.data.size > 0) this.chunks.push(e.data)
    })
    this.recorder.addEventListener("stop", () => this.buildPreview())
    this.recorder.start()

    this.openPanel()
    this.showControls(this.controlsTarget)
    this.startTimer()
  }

  stop() {
    if (this.recorder && this.recorder.state !== "inactive") this.recorder.stop()
    this.stopTimer()
    this.stopStream()
  }

  // Discard the recording entirely and return the composer to its idle state.
  cancel() {
    this.stopTimer()
    if (this.recorder && this.recorder.state !== "inactive") {
      this.discardOnStop = true
      this.recorder.stop()
    }
    this.stopStream()
    this.reset()
  }

  // Inject the recorded blob as a File into the hidden field and submit the form.
  send() {
    if (!this.blob) return
    const file = new File([this.blob], `voice-note.${this.extension()}`, { type: this.blob.type })
    const dt = new DataTransfer()
    dt.items.add(file)
    this.inputTarget.files = dt.files
    this.formTarget.requestSubmit()
    // The composer is replaced server-side on success, which resets this controller.
  }

  // --- internals ---

  buildPreview() {
    if (this.discardOnStop) {
      this.discardOnStop = false
      return
    }
    this.blob = new Blob(this.chunks, { type: this.chunks[0]?.type || "audio/webm" })
    this.previewTarget.src = URL.createObjectURL(this.blob)
    this.showControls(this.previewControlsTarget)
  }

  startTimer() {
    this.elapsed = 0
    this.renderTime()
    this.timerId = setInterval(() => {
      this.elapsed += 1
      this.renderTime()
      if (this.elapsed >= this.maxSecondsValue) this.stop()
    }, 1000)
  }

  stopTimer() {
    if (this.timerId) clearInterval(this.timerId)
    this.timerId = null
  }

  renderTime() {
    const m = Math.floor(this.elapsed / 60)
    const s = this.elapsed % 60
    this.timerTarget.textContent = `${m}:${String(s).padStart(2, "0")}`
  }

  openPanel() {
    this.panelTarget.classList.remove("hidden")
  }

  showControls(target) {
    this.controlsTarget.classList.add("hidden")
    this.previewControlsTarget.classList.add("hidden")
    target.classList.remove("hidden")
  }

  reset() {
    this.panelTarget.classList.add("hidden")
    this.blob = null
    this.chunks = []
    if (this.previewTarget.src) {
      URL.revokeObjectURL(this.previewTarget.src)
      this.previewTarget.removeAttribute("src")
    }
  }

  teardown() {
    this.stopTimer()
    this.stopStream()
    if (this.previewTarget?.src) URL.revokeObjectURL(this.previewTarget.src)
  }

  stopStream() {
    this.stream?.getTracks().forEach((t) => t.stop())
    this.stream = null
  }

  recorderOptions() {
    const candidates = ["audio/webm;codecs=opus", "audio/webm", "audio/mp4", "audio/ogg"]
    const type = candidates.find((c) => MediaRecorder.isTypeSupported?.(c))
    return type ? { mimeType: type } : {}
  }

  extension() {
    const type = this.blob?.type || ""
    if (type.includes("mp4")) return "m4a"
    if (type.includes("ogg")) return "ogg"
    return "webm"
  }

  showError(message) {
    this.errorTarget.textContent = message
    this.errorTarget.classList.remove("hidden")
  }

  clearError() {
    this.errorTarget.textContent = ""
    this.errorTarget.classList.add("hidden")
  }
}
