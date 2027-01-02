'use strict'
// Talking and listening. Follows the Mac app: the same rules for where speech starts and ends, how long to
// wait before sending, and what is worth saying aloud. app.js calls voice.* as things happen in the room.
const voice = (() => {
  const keep = (k, d) => (localStorage.getItem('voice:' + k) ?? d) === 'on'
  let on = false, available = false, muted = false, walkie = keep('walkie', 'off'), aloud = keep('aloud', 'on')
  let ctx, stream, source, worklet
  const store = (k, v) => localStorage.setItem('voice:' + k, v ? 'on' : 'off')

  // ---- hearing you: 20 ms blocks ----
  const PRE = 20, END = 45, LONGEST = 50 * 60, NO_SHOW = 500
  let pre = [], said = [], floor = 0.004, loud = 0, quiet = 0, voiced = 0, hearing = false
  let calling = null                                // in a call: who gets the words, and the sound itself
  let ready = false, openFor = 0, spoke = false, rest = 0, waiting = 0
  function deafen() { pre = []; said = []; hearing = false; loud = 0; openFor = 0; spoke = false; ready = !walkie || !!calling }
  function onBlock(b) {
    if (!on || muted) return
    let e = 0
    for (const s of b) e += s * s
    const rms = yours = Math.sqrt(e / b.length)
    openFor++
    if (!ready) {                                   // a headset sends pure silence until its microphone is on
      if (rms < 0.00001 && openFor < 120) return
      ready = true; openFor = 0; tone(); show(); return
    }
    const speaking = !!playing
    let bar = Math.max(0.01, floor * 3.5)
    if (speaking) bar = Math.max(bar * 1.8, 0.03)   // so what is left of the agent's echo is not you
    const now = rms > bar
    if (!hearing) {
      floor = rms < floor ? floor * 0.9 + rms * 0.1 : Math.min(floor * 1.002 + 1e-6, 0.03)
      pre.push(b); if (pre.length > PRE) pre.shift()
      loud = now ? loud + 1 : Math.max(0, loud - 1)
      if (loud >= (speaking ? 12 : 6)) {
        hearing = true; said = pre; pre = []; voiced = loud; quiet = 0; loud = 0
        cutIn(); show(); move()
      } else { rest++; turn() }
      return
    }
    said.push(b)
    if (now) { voiced++; quiet = 0 } else quiet++
    // In a call a long turn is written down in parts, cut where you take a breath.
    if (quiet >= (calling ? (said.length > 600 ? 10 : 35) : END) || said.length >= (calling ? 1000 : LONGEST)) finish()
  }
  function finish() {
    const blocks = said, enough = voiced >= 10
    hearing = false; said = []; loud = 0; rest = 0
    show()
    if (enough) { spoke = true; write(wav(blocks, ctx.sampleRate)) }
  }
  let order = Promise.resolve()
  function write(blob) {                            // written down in the order you spoke
    waiting++
    const text = fetchText(blob), to = calling
    order = order.then(() => text).then(t => {
      waiting--
      rest = 0
      if (calling || to) { if (t && to) to.words(t) }
      else if (!t) { if (!$('text').value.trim()) spoke = false }
      else if (/^(please )?mute( me| please| yourself| (the|my) (mic|microphone))?[.!]?$/i.test(t)) setMuted(true)
      else queue(t)
      show()
    }, e => { waiting--; problem(e); show() })
  }
  async function fetchText(blob) {
    const { id } = await (await api('hear', blob)).json()
    for (;;) {
      const r = await api('heard/' + id)
      if (r.status === 200) return (await r.json()).text
      await new Promise(f => setTimeout(f, 100))
    }
  }

  // ---- what you said waits in the box, and goes when you are done and your agents are free ----
  let queued = false, edited = 0
  function queue(t) { const b = $('text'), was = b.value.trim(); b.value = was ? was + ' ' + t : calledFirst(t); queued = true; edited = 0 }
  const patience = t => (/[.?!]$/.test(t.trim()) ? 80 : 180)
  const busyNow = () => [...busy].some(id => members.get(id)?.owner === me && members.get(id)?.here)
  // Only whoever it is for has to be free: nobody waits for an agent they are not talking to.
  const taken = () => agentsFor($('text').value).some(id => busy.has(id) && members.get(id)?.here)
  setInterval(() => {                               // also runs while the microphone is closed
    if (queued && muted) rest += 5
    if (queued && !taken() && $('tags').hidden && !hearing && !waiting && rest >= patience($('text').value) && Date.now() - edited > 2000) $('type').requestSubmit()
    show()
  }, 100)
  function turn() {                                 // button to talk: one turn, then the microphone closes
    if (!walkie || calling || !ready || waiting) return
    if (spoke ? rest >= patience($('text').value || '.') : openFor >= NO_SHOW) setMuted(true)
  }

  // ---- speaking ----
  // The logo moves with whoever is talking: the middle bar follows the voice, and the others a moment later.
  const marks = [...document.querySelectorAll('.mark')]
  const bars = marks.flatMap(m => [...m.querySelectorAll('path')].map((el, i) => { const full = el.getAttribute('d'), [, x, a, b] = full.match(/M(\S+) (\S+)V(\S+)/).map(Number); return { el, x, full, far: Math.abs(i - 2) * 3, mid: (a + b) / 2, half: (b - a) / 2 } }))
  const heard = new Float32Array(512)
  let ear, yours = 0, wave = [1, 1, 1, 1, 1, 1, 1], moving = false
  function sway() {
    let level = yours
    if (playing && !hearing) { playing.listen(heard); level = Math.sqrt(heard.reduce((s, x) => s + x * x, 0) / heard.length) }
    const talking = hearing || playing, to = talking ? 0.25 + Math.min(level * 6, 0.85) : 1
    wave = [wave[0] + (to - wave[0]) * 0.35, ...wave.slice(0, 6)]
    moving = !!talking || wave.some(w => Math.abs(w - 1) > 0.01)
    for (const m of marks) m.classList.toggle('you', hearing)
    for (const b of bars) { const h = b.half * wave[b.far]; b.el.setAttribute('d', moving ? `M${b.x} ${b.mid - h}V${b.mid + h}` : b.full) }
    if (moving) requestAnimationFrame(sway)
  }
  function move() { if (!moving) { moving = true; sway() } }
  let playing = null, line = [], pumping = false, era = 0
  const hushed = new Set()
  const sayable = t => {
    t = t.replace(/```[\s\S]*?(```|$)/g, ' ').replace(/\[([^\]]+)\]\([^)]*\)/g, '$1').replace(/https?:\/\/\S+/g, 'a link').replace(/[*`_#|>[\]]/g, '').replace(/\s+/g, ' ').trim()
    return /[\p{L}\p{N}]/u.test(t) ? t : ''
  }
  function say(agent, text) {
    if (!available || !aloud || !ctx || calling || hushed.has(agent)) return
    lineUp(agent, text)
  }
  function lineUp(agent, text, button) {
    for (const part of text.split(/(?<=[.!?]["')\]]*)\s+|\n+/)) {
      const t = sayable(part)
      for (let i = 0; i < t.length; i += 700) line.push({ buf: sound(agent, t.slice(i, i + 700), era), button })
    }
    pump()
  }
  // A message played again, whether or not replies are spoken. Pressing it once more stops it.
  let again = null
  function lit(button) {
    if (again === button) return
    for (const [b, on] of [[again, false], [button, true]]) if (b) { b.classList.toggle('on', on); b.title = on ? 'Stop' : 'Play this again'; b.setAttribute('aria-label', b.title) }
    again = button
  }
  async function replay(agent, text, button) {
    const stop = again === button
    silence()
    if (stop) return
    lit(button)
    try { await wake() } catch (e) { lit(null); return problem(e) }
    if (again === button) lineUp(agent, text, button)
  }
  async function sound(agent, text, mine) {
    try {
      const { id } = await (await api('speak', { agent, text })).json()
      while (mine === era && ctx) {
        const r = await api('sound/' + id)
        if (r.status === 200) return ctx.decodeAudioData(await r.arrayBuffer())
        await new Promise(f => setTimeout(f, 80))
      }
    } catch (e) { if (mine === era) problem(e) }
  }
  // Two ways to make a sound. In the Mac app, what goes through the audio context can stay silent after the
  // headphones change, while an audio element is heard, as videos are.
  function through(buf, done) {
    if (!ear) { ear = ctx.createAnalyser(); ear.fftSize = 512; ear.connect(ctx.destination) }
    const s = ctx.createBufferSource()
    s.buffer = buf; s.connect(ear); s.onended = done; s.start()
    return { stop: () => s.stop(), listen: out => ear.getFloatTimeDomainData(out) }
  }
  function element(buf, done) {
    const data = buf.getChannelData(0), url = URL.createObjectURL(wav([data], buf.sampleRate, buf.sampleRate)), a = new Audio(url)
    const end = () => { a.onended = a.onerror = null; a.pause(); URL.revokeObjectURL(url); done() }
    a.onended = a.onerror = end
    a.play().catch(end)
    return { stop: end, listen: out => { const at = Math.floor(a.currentTime * buf.sampleRate); for (let i = 0; i < out.length; i++) out[i] = data[at + i] || 0 } }
  }
  async function pump() {
    if (pumping) return
    pumping = true
    while (line.length && ctx) {
      const mine = era, { buf: coming, button } = line.shift(), buf = await coming, over = () => { if (mine === era && button && !line.some(l => l.button === button)) lit(null) }
      if (!buf || mine !== era || !ctx) { over(); continue }
      await new Promise(done => {
        playing = (device === 'mac' ? element : through)(buf, done); show()
        move()
      })
      playing = null; voice.spoken++; over(); show()
    }
    pumping = false; show()
  }
  function silence() { era++; line = []; lit(null); if (playing) playing.stop() }
  function cutIn() { if (playing || line.length) { silence(); for (const id of busy) hushed.add(id) } }
  function tone() {
    if (device === 'mac') {
      const rate = 24000, b = ctx.createBuffer(1, rate * 0.2, rate), d = b.getChannelData(0)
      for (let i = 0; i < d.length; i++) { const t = (i / rate) % 0.1; d[i] = Math.sin(2 * Math.PI * (i < d.length / 2 ? 660 : 990) * t) * 0.2 * Math.min(1, t / 0.01, (0.1 - t) / 0.03) }
      element(b, () => {}); return
    }
    const t = ctx.currentTime
    for (const [i, hz] of [660, 990].entries()) {
      const o = ctx.createOscillator(), g = ctx.createGain()
      o.frequency.value = hz; g.gain.setValueAtTime(0, t + i * 0.1); g.gain.linearRampToValueAtTime(0.2, t + i * 0.1 + 0.01); g.gain.linearRampToValueAtTime(0, t + i * 0.1 + 0.1)
      o.connect(g).connect(ctx.destination); o.start(t + i * 0.1); o.stop(t + i * 0.1 + 0.1)
    }
  }

  // ---- the microphone: really closed while you are muted ----
  let opening = 0
  function shut() { opening++; if (source) source.disconnect(); if (stream) stream.getTracks().forEach(t => t.stop()); source = stream = undefined }
  async function open() {
    const mine = ++opening
    const s = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true } })
    if (mine !== opening || !on || muted) return s.getTracks().forEach(t => t.stop())
    const old = stream
    if (source) source.disconnect()
    stream = s; source = ctx.createMediaStreamSource(s); source.connect(worklet)
    if (old) old.getTracks().forEach(t => t.stop())
    if (calling) calling.sound(s)
  }
  // In a call, muting is quick and the microphone stays ready. Leaving closes it.
  function hush(m) {
    if (!calling || m === muted) return
    if (m && hearing) finish()
    muted = m; deafen()
    if (stream) for (const t of stream.getTracks()) t.enabled = !m
    show()
  }
  async function call(to) {
    if (on) leave()
    if (!navigator.mediaDevices) throw new Error('This page needs a secure (https) address to use the microphone.')
    silence(); calling = to
    try { await ears(); on = true; muted = false; deafen(); await open() } catch (e) { hangUp(); throw new Error(unheard(e)) }
    show()
    return stream
  }
  function hangUp() { if (calling) { if (hearing) finish(); calling = null; leave() } }
  async function setMuted(m) {
    if (!on || m === muted) return
    if (m && hearing) finish()                      // stopping in the middle of a sentence still counts as saying it
    muted = m
    if (m) { const s = spoke; shut(); deafen(); spoke = s } else { if (walkie) cutIn(); deafen(); show(); try { await open() } catch (e) { muted = true; refused(e) } }
    show()
  }
  const unheard = e => e.name === 'NotAllowedError' ? 'The browser blocked the microphone. Allow it for this page, then try again.' : e.name === 'NotFoundError' ? 'This device has no microphone.' : e.message
  const refused = e => problem(new Error(unheard(e)))
  // Safari also stops sound with a state of its own, 'interrupted'.
  async function wake() { ctx ||= new AudioContext(); if (ctx.state !== 'running') await ctx.resume() }
  async function ears() {
    await wake()
    if (worklet) return
    await ctx.audioWorklet.addModule('/mic.js')
    worklet = new AudioWorkletNode(ctx, 'mic', { numberOfOutputs: 0 })
    worklet.port.onmessage = e => onBlock(e.data)
  }
  let joining = false                               // the microphone can take a moment; more clicks meanwhile change nothing
  async function join() {
    if (joining) return
    if (!navigator.mediaDevices) return problem(new Error('This page needs a secure (https) address to use the microphone.'))
    joining = true; show()
    try {
      await ears()
      on = true; muted = walkie; deafen()
      if (!muted) await open()
    } catch (e) { on = false; shut(); refused(e) }
    joining = false
    show()
  }
  function leave() { silence(); on = false; muted = false; shut(); deafen(); show() }

  // ---- what you see ----
  function state() {
    if (calling) return busyNow() ? 'Your agent is working' : ''
    if (hearing) return 'Hearing you'
    if (waiting) return 'Writing that down'
    if (playing) return 'Speaking'
    if (queued) return taken() ? 'Queued. It sends when your agent finishes, or press Send.' : 'Go on. It sends once you pause.'
    if (busyNow()) return 'Your agent is working'
    if (!on) return ''
    if (muted) return walkie ? 'Press Talk' : "You're muted"
    return ready ? 'Listening' : 'Wait for the tone'
  }
  function show() {
    $('voice').hidden = calling ? !busyNow() : !available && !busyNow()
    for (const id of ['mic', 'aloud']) $(id).hidden = !available || !!calling
    label('mic', joining ? 'Joining' : on ? 'Leave voice' : 'Join voice')
    $('mute').hidden = $('walkie').hidden = !on || joining || !!calling
    label('mute', walkie ? (muted ? 'Talk' : 'Done') : muted ? 'Unmute' : 'Mute')
    $('mute').classList.toggle('primary', on && muted)
    label('walkie', `Button to talk: ${walkie ? 'on' : 'off'}`)
    label('aloud', `Spoken replies: ${aloud ? 'on' : 'off'}`)
    $('halt').hidden = !busyNow()
    const s = state()
    if ($('voice-state').textContent !== s) $('voice-state').textContent = s
    $('voice-state').dataset.state = hearing ? 'hearing' : playing ? 'speaking' : on && !muted && ready ? 'listening' : ''
  }
  function init() {
    $('mic').onclick = () => (joining ? undefined : on ? leave() : join())
    $('mute').onclick = () => setMuted(!muted)
    $('walkie').onclick = () => { walkie = !walkie; store('walkie', walkie); if (on) { ready = !walkie; setMuted(walkie) } show() }
    $('aloud').onclick = async () => { aloud = !aloud; store('aloud', aloud); if (aloud) await wake(); else silence(); show() }
    $('halt').onclick = () => { silence(); for (const id of busy) if (members.get(id)?.owner === me) { hushed.add(id); act('stop', id, '').catch(problem) } }
    $('text').addEventListener('input', () => { edited = Date.now(); if (!$('text').value.trim()) queued = false })
    // The browser needs one click or key before it may make a sound.
    for (const t of ['pointerdown', 'keydown']) addEventListener(t, () => { if (aloud && available) wake() }, { once: false, passive: true })
    let swap
    navigator.mediaDevices?.addEventListener('devicechange', () => { clearTimeout(swap); swap = setTimeout(() => { if (on && !muted) open().catch(refused) }, 400) })
    show()
  }
  return {
    init, show, spoken: 0,
    get available() { return available }, set available(v) { if (available && !v && !calling) leave(); available = v; document.body.classList.toggle('speaks', v); show() },
    sayable, replay, call, hangUp, hush,
    get talking() { return hearing }, get level() { return yours },
    sent() { queued = false; show() },
    silence,
    heard(e, live) {                                // something happened in the room
      if (e.kind === 'working' || e.kind === 'idle' || e.kind === 'leave') hushed.delete(e.from)
      if (!live || !e.genuine) return
      if (e.kind === 'reply') say(e.from, e.text)
      if (e.kind === 'ask') say(e.from, 'I need your OK on the page.')
    },
  }

  function wav(parts, rate, RATE = 16000) {
    const step = rate / RATE
    const all = new Float32Array(parts.reduce((n, p) => n + p.length, 0))
    let o = 0
    for (const p of parts) { all.set(p, o); o += p.length }
    const n = Math.floor(all.length / step), v = new DataView(new ArrayBuffer(44 + n * 2))
    const str = (at, s) => { for (let i = 0; i < s.length; i++) v.setUint8(at + i, s.charCodeAt(i)) }
    str(0, 'RIFF'); v.setUint32(4, 36 + n * 2, true); str(8, 'WAVEfmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true)
    v.setUint32(24, RATE, true); v.setUint32(28, RATE * 2, true); v.setUint16(32, 2, true); v.setUint16(34, 16, true); str(36, 'data'); v.setUint32(40, n * 2, true)
    for (let i = 0; i < n; i++) {
      const a = Math.floor(i * step), b = Math.max(a + 1, Math.floor((i + 1) * step))
      let s = 0
      for (let j = a; j < b; j++) s += all[j]
      v.setInt16(44 + i * 2, Math.max(-1, Math.min(1, s / (b - a))) * 32767, true)
    }
    return new Blob([v], { type: 'audio/wav' })
  }
})()
