import { Controller } from "@hotwired/stimulus"

// Drives the voice-note player: play/pause toggle, progress bar, and elapsed/total
// time. The <audio> uses preload="none" so bytes load only when the user hits play.
export default class extends Controller {
  static targets = ["audio", "playIcon", "pauseIcon", "progress", "time"]

  toggle() {
    if (this.audioTarget.paused) {
      this.audioTarget.play()
      this.showPlaying(true)
    } else {
      this.audioTarget.pause()
      this.showPlaying(false)
    }
  }

  ready() {
    // metadata loaded — refresh the label with the real duration if available
    this.timeTarget.textContent = this.format(this.audioTarget.duration)
  }

  progressed() {
    const { currentTime, duration } = this.audioTarget
    if (duration && isFinite(duration)) {
      this.progressTarget.style.width = `${(currentTime / duration) * 100}%`
    }
    this.timeTarget.textContent = this.format(currentTime)
  }

  ended() {
    this.showPlaying(false)
    this.progressTarget.style.width = "0%"
    this.audioTarget.currentTime = 0
    this.timeTarget.textContent = this.format(this.audioTarget.duration)
  }

  showPlaying(playing) {
    this.playIconTarget.classList.toggle("hidden", playing)
    this.pauseIconTarget.classList.toggle("hidden", !playing)
  }

  format(seconds) {
    if (!seconds || !isFinite(seconds)) return "0:00"
    const total = Math.round(seconds)
    const m = Math.floor(total / 60)
    const s = total % 60
    return `${m}:${String(s).padStart(2, "0")}`
  }
}
