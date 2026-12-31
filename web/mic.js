// Hands microphone samples to the page in blocks of 20 ms.
class Mic extends AudioWorkletProcessor {
  constructor() { super(); this.size = Math.round(sampleRate / 50); this.buf = new Float32Array(this.size); this.n = 0 }
  process(inputs) {
    const ch = inputs[0][0]
    if (ch) for (const s of ch) {
      this.buf[this.n++] = s
      if (this.n === this.size) { this.port.postMessage(this.buf.slice()); this.n = 0 }
    }
    return true
  }
}
registerProcessor('mic', Mic)
