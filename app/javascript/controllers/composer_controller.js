import { Controller } from "@hotwired/stimulus"

// Message composer: Enter sends, Shift+Enter inserts a newline, the textarea
// auto-grows, and a small caption shows how many files (images + documents) are
// attached. After a successful send the whole composer is replaced server-side
// (Turbo Stream), which clears the fields — so we only refocus on (re)connect.
export default class extends Controller {
  static targets = ["form", "input", "files", "documents", "preview"]

  connect() {
    if (this.hasInputTarget) {
      this.resize()
      this.inputTarget.focus()
    }
  }

  keydown(event) {
    if (event.key === "Enter" && !event.shiftKey) {
      event.preventDefault()
      this.formTarget.requestSubmit()
    }
  }

  resize() {
    const el = this.inputTarget
    el.style.height = "auto"
    el.style.height = `${el.scrollHeight}px`
  }

  filesChosen() {
    const images = this.filesTarget.files.length
    const documents = this.hasDocumentsTarget ? this.documentsTarget.files.length : 0
    const count = images + documents
    if (count === 0) {
      this.previewTarget.classList.add("hidden")
      this.previewTarget.textContent = ""
    } else {
      this.previewTarget.classList.remove("hidden")
      this.previewTarget.textContent =
        count === 1 ? "1 file attached" : `${count} files attached`
    }
  }

  // Only reset on a successful submit; on validation failure the server replaces
  // the composer with one carrying the error message.
  submitEnd(event) {
    if (event.detail.success) {
      this.formTarget.reset()
      this.resize()
    }
  }
}
