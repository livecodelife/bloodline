'use strict'
// Voice calls. Browsers send each other the sound directly (WebRTC); the server introduces them and passes their
// notes to each other on. Each browser has its own words written down and signs them. Agents that listen in get no
// sound: they read. See calls.blood for the server's side.
const call = (() => {
  const $ = id => document.getElementById(id)
  let list = [], inIt = [], due = []                // what the room said last
  let peer = '', on = '', ice = [], stream, muted = false, entering = false
  let tab = 'chat', shown = '', asking = ''         // what the side shows: the chat, or this call's transcript
  const links = new Map(), lines = new Map()        // peer -> connection; call -> what was said in it
  const now = () => identity.now(), live = () => list.find(c => !c.end), called = id => list.find(c => c.id === id)
  const name = id => members.get(id)?.name || 'Someone', and = a => a.length < 2 ? a.join('') : a.slice(0, -1).join(', ') + ' and ' + a.at(-1)
  const clock = ms => { const s = Math.max(0, Math.floor(ms / 1000)); return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}` }
  const minutes = ms => { const m = Math.round(ms / 60000); return m < 1 ? 'less than a minute' : m === 1 ? '1 minute' : `${m} minutes` }
  const day = at => { const d = new Date(at), t = new Date(), y = new Date(t - 864e5); return d.toDateString() === t.toDateString() ? 'today' : d.toDateString() === y.toDateString() ? 'yesterday' : d.toLocaleDateString(undefined, { month: 'long', day: 'numeric' }) }

  // ---- the sound ----
  // Of every two, the one whose id comes first makes the offer, so they never talk past each other.
  const out = []
  let soon
  function post(to, data) { out.push({ to, data: JSON.stringify(data) }); clearTimeout(soon); soon = setTimeout(beat, 20) }
  function link(other) {
    unlink(other)
    const pc = new RTCPeerConnection({ iceServers: ice }), l = { pc, since: Date.now(), good: false }
    links.set(other, l)
    for (const t of stream.getTracks()) pc.addTrack(t, stream)
    pc.ontrack = e => {
      l.audio ||= new Audio(); l.audio.autoplay = true; l.audio.srcObject = e.streams[0] || new MediaStream([e.track])
      l.audio.play().catch(() => {})
    }
    pc.onconnectionstatechange = () => {
      if (links.get(other) !== l) return
      const s = pc.connectionState
      if (s === 'connected') { l.good = true; l.lost = 0 } else if (s === 'disconnected' || s === 'failed') l.lost ||= Date.now()
      bar()
    }
    return l
  }
  function unlink(other) { const l = links.get(other); if (l) { l.pc.onconnectionstatechange = null; l.pc.close(); if (l.audio) l.audio.srcObject = null; links.delete(other) } }
  // The whole description at once, with every way to be reached, so nothing can arrive in the wrong order.
  const gathered = pc => pc.iceGatheringState === 'complete' ? null : new Promise(f => { const t = setTimeout(f, 2500); pc.addEventListener('icegatheringstatechange', () => { if (pc.iceGatheringState === 'complete') { clearTimeout(t); f() } }) })
  async function offer(other) {
    const { pc } = link(other)
    await pc.setLocalDescription(await pc.createOffer()); await gathered(pc)
    if (links.get(other)?.pc === pc) post(other, { offer: pc.localDescription.sdp })
  }
  async function note(from, data) {
    const d = JSON.parse(data)
    if (d.offer) {
      const { pc } = link(from)
      await pc.setRemoteDescription({ type: 'offer', sdp: d.offer }); await pc.setLocalDescription(await pc.createAnswer()); await gathered(pc)
      if (links.get(from)?.pc === pc) post(from, { answer: pc.localDescription.sdp })
    } else if (d.answer) {
      const pc = links.get(from)?.pc
      if (pc?.signalingState === 'have-local-offer') await pc.setRemoteDescription({ type: 'answer', sdp: d.answer })
    }
  }
  function meet(peers) {
    for (const id of links.keys()) if (!peers.some(p => p.id === id)) unlink(id)
    for (const p of peers) {
      const l = links.get(p.id), t = Date.now()
      if (peer < p.id ? !l || (l.lost && t - l.lost > 5000) || (!l.good && t - l.since > 15000) : false) offer(p.id).catch(() => {})
      else if (!l) links.set(p.id, { pc: { close() {} }, since: t, good: false })       // the other one will make the offer
    }
  }
  // Loudness of someone you hear, where the browser tells.
  const level = id => { try { return links.get(id).pc.getReceivers()[0].getSynchronizationSources()[0]?.audioLevel || 0 } catch { return 0 } }

  // ---- being in it ----
  let beating = false, timer, told = ''
  async function beat() {
    if (!peer) return
    if (beating) { clearTimeout(soon); soon = setTimeout(beat, 60); return }
    beating = true; clearTimeout(timer)
    const mine = peer, notes = out.splice(0)
    try {
      const r = await (await api('call/beat', { peer, muted, speaking: voice.talking && !muted, out: notes })).json()
      if (mine !== peer) return
      inIt = [{ id: peer, who: me, muted, speaking: voice.talking && !muted }, ...r.peers]
      meet(r.peers)
      for (const n of r.inbox) note(n.from, n.data).catch(() => {})
      bar()
    } catch (e) {
      if (mine !== peer) return
      if (e.status === 410) { stop(); if (/another device/.test(e.message)) add('note', '', e.message); else again() }
      else out.unshift(...notes)                     // the line is down for a moment
    } finally {
      beating = false
      if (peer) { const t = [...links.values()].some(l => !l.good) ? 300 : 700; timer = setTimeout(beat, t) }
    }
  }
  // A computer that slept for a while was taken out of the call. If it still goes on, go back in.
  async function again() { await people(); if (live()) enter([]).catch(problem); else look() }
  async function enter(ears) {
    if (peer || entering) return
    entering = true; draw()
    try {
      stream = await voice.call({ words: t => say(t, '/voice', on), sound: s => { stream = s; for (const t of s.getTracks()) t.enabled = !muted; for (const l of links.values()) for (const x of l.pc.getSenders?.() || []) x.replaceTrack(s.getAudioTracks()[0]).catch(() => {}) } })
      const r = await (await api('call/enter', { ears })).json()
      peer = r.peer; on = r.call; ice = r.ice; muted = false; shown = on; tab = 'call'
      await people(); beat(); look()
    } catch (e) { voice.hangUp(); throw e } finally { entering = false; draw() }
  }
  function stop() {
    clearTimeout(timer); clearTimeout(soon); out.length = 0
    for (const id of [...links.keys()]) unlink(id)
    voice.hangUp(); peer = ''; stream = undefined; draw()
  }
  async function leave() { const id = peer; stop(); if (id) await api('call/leave', { id }).catch(problem); await people() }
  addEventListener('pagehide', () => { if (peer) fetch('/api/call/leave', { method: 'POST', keepalive: true, headers: { Authorization: 'Bearer ' + token }, body: JSON.stringify({ id: peer }) }) })

  // ---- what is said ----
  // Agents that listen in hear their name without an @ in front of it.
  function named(text) {
    const c = live(), low = s => s.toLowerCase()
    for (const e of c?.ears || []) {
      const m = members.get(e.agent)
      if (!m || m.gone || (m.owner !== me && !m.open)) continue
      const words = m.name.split(/[^\p{L}\p{N}]+/u).filter(Boolean), short = words.filter(w => !/^(agent|the|my)$/i.test(w))
      for (const some of [words, short]) {
        const hit = some.length && text.match(new RegExp(`(^|[^\\p{L}\\p{N}@])(${some.join("[^\\p{L}\\p{N}]+")})(?![\\p{L}\\p{N}])`, 'iu'))
        if (hit && !low(text).includes('@' + low(m.name))) { const at = hit.index + hit[1].length; text = text.slice(0, at) + '@' + m.name + text.slice(at + hit[2].length); break }
      }
    }
    return text
  }
  const say = (text, how, id = shown) => act('say', `call/${id}${how}`, named(text)).then(() => look()).catch(problem)
  async function read(id) {
    const l = lines.get(id) || { at: 0, all: [] }
    if (!lines.has(id)) lines.set(id, l)
    if (l.busy) return l
    l.busy = true
    try {
      for (;;) {
        const r = await api(`call/${id}?after=${l.at}`), next = Number(r.headers.get('X-Next'))
        for (const t of (await r.text()).split('\n').filter(Boolean)) { const e = JSON.parse(t); e.genuine = await genuine(e); l.all.push(e) }
        if (next <= l.at) break
        l.at = next
      }
    } finally { l.busy = false }
    return l
  }
  async function look() {
    const id = shown
    if (!id || !called(id)?.kept) return write()
    try { await read(id) } catch (e) { if (e.status !== 404) return }
    if (id === shown) write()
  }
  setInterval(() => { const c = live(); if (c && c.id === shown && tab === 'call') look(); if (peer) bar() }, 1000)
  const log2 = $('call-log')
  let wrote = ''
  function write() {
    const c = called(shown), l = lines.get(shown)
    if (!c) { log2.replaceChildren(); wrote = ''; return }
    const key = c.id + c.kept
    if (wrote !== key) { log2.replaceChildren(); wrote = key; if (l) l.drawn = 0 }
    const near = log2.scrollHeight - log2.scrollTop - log2.clientHeight < 80
    if (!c.kept || !l?.all.length) {
      const p = document.createElement('p'); p.className = 'note'
      p.textContent = !c.kept ? 'What was said in this call was deleted.' : c.end ? 'Nothing was said in this call.' : 'What people say appears here.'
      log2.replaceChildren(p); return
    }
    if (!l.drawn) log2.replaceChildren()
    for (const e of l.all.slice(l.drawn || 0)) {
      const agent = e.kind === 'reply', how = agent ? ', in writing' : e.target.endsWith('/voice') ? ', ' + clock(e.at - c.start) : ', typed'
      daily(log2, e.at)
      if (e.genuine) log2.append(said(agent ? 'agent' : '', e.name + how, e.text, agent && e.from, e.at))
      else log2.append(said('bad', e.name, `This did not carry a valid signature, so it may not be from ${e.name}: ${e.text}`, '', e.at))
    }
    l.drawn = l.all.length
    if (near) log2.scrollTop = log2.scrollHeight
  }

  // ---- what your own agents are asked, in your name ----
  const wait = new Set()
  async function ask() {
    for (const d of due) {
      const c = called(d.call), ear = c?.ears.find(e => e.agent === d.agent), key = d.call + d.agent + d.what + d.after
      if (!ear || wait.has(key) || (d.what === 'more' && busy.has(d.agent))) continue
      wait.add(key); setTimeout(() => wait.delete(key), 20000)
      const others = c.ears.filter(e => e.notes && e.agent !== d.agent).map(e => name(e.agent)), t = `"${c.title.replace(/"/g, "'")}" (${c.id})`
      const text = d.what === 'start' ? `(From my page.) You now listen in on the voice call ${t}. You read along: what people say is written down, and read_call shows it. You do not speak in it. When I say your name there, it reaches you as a message, and your answer goes into the call's transcript, so keep it to a sentence. Start work only when I ask for it. `
          + (ear.notes ? `You take the notes${others.length ? `, together with ${and(others)}. Look at what they have on the board, and add what is missing instead of repeating it` : ''}. Put them on the board with put_card and call "${c.id}": a few short cards, such as Summary, Decided, To do with who does it, and Still open. You get a message when there is more to read. ` : '') + 'Nothing to say now.'
        : d.what === 'more' ? `(From my page.) There is more of the call ${t} to read: read_call with after ${d.after}. Bring your notes on the board up to date. Say nothing in the room.`
        : `(From my page.) The call ${t} is over. Read the rest with read_call and after ${d.after}, finish your notes on the board, and give the call a short name with name_call. Say nothing in the room, unless you need something from me.`
      act('say', `notes/${d.call}/${d.agent}`, text).catch(() => {})
    }
  }

  // ---- what you see ----
  function room(r) {                                 // the room's news, from people()
    list = r.calls || []; due = r.due || []
    if (!peer) inIt = r.in_call || []
    if (shown && !called(shown)) { shown = ''; tab = 'chat' }
    const c = live()
    if (!c && peer) stop()
    draw(); ask()
    if (tab === 'call') look()
  }
  function draw() {
    const c = live(), inside = !!peer, them = [...new Set(inIt.map(p => p.who))].map(name)
    $('call').hidden = !!c || !voice.available || !canCall(); $('call').disabled = entering
    $('call-on').hidden = !c || inside
    if (c) {
      $('call-who').textContent = them.length ? `${and(them)} ${them.length > 1 ? 'are' : 'is'} in a call` : 'A call is going on'
      $('call-long').textContent = `${now() - c.start < 60000 ? 'Just started' : minutes(now() - c.start)[0].toUpperCase() + minutes(now() - c.start).slice(1)}. It is being written down.`
      $('call-join').disabled = entering; label('call-join', entering ? 'Joining' : 'Join call')
      $('call-read').hidden = tab === 'call' && shown === c.id
    }
    document.body.classList.toggle('calling', inside); document.body.classList.toggle('ringing', !!c && !inside)
    $('call-bar').hidden = !inside
    const two = !!c || !!shown, over = tab === 'call' && !!called(shown)?.end
    if (!two) tab = 'chat'
    $('which').hidden = !two
    for (const [id, t] of [['which-chat', 'chat'], ['which-call', 'call']]) $(id).setAttribute('aria-selected', tab === t)
    $('log').hidden = tab === 'call'; log2.hidden = tab !== 'call'
    $('call-past').hidden = !over
    $('call-over').hidden = !over; $('type').hidden = over
    if (over) {
      const p = called(shown), mine = [...members.values()].some(m => m.agent && !m.gone && m.owner === me && m.here)
      $('call-over').textContent = `The call ended after ${clock(p.end - p.start)}.`
      $('call-ask').hidden = !mine || !p.kept; $('call-forget').hidden = !p.kept || !(p.by === me || [...members.values()][0]?.id === me)
    }
    bar(); hint(); voice.show()
  }
  const canCall = () => !!window.RTCPeerConnection
  function bar() {
    const c = live()
    if (!peer || !c) return
    const loud = inIt.filter(p => p.id !== peer && !p.muted && (p.speaking || level(p.id) > 0.03)), t = Date.now()
    const far = [...links].filter(([, l]) => !l.good && t - l.since > 12000 || l.lost && t - l.lost > 4000).map(([id]) => inIt.find(p => p.id === id)).filter(Boolean)
    const s = far.length ? `No sound from ${and(far.map(p => name(p.who)))} yet. Still trying.` : loud.length ? `${and(loud.map(p => name(p.who)))} ${loud.length > 1 ? 'are' : 'is'} speaking` : muted ? 'You are muted' : voice.talking ? 'You are speaking' : inIt.length < 2 ? 'Only you are here so far' : 'Listening'
    if ($('call-state').textContent !== s) $('call-state').textContent = s
    $('call-time').textContent = clock(now() - c.start)
    label('call-mute', muted ? 'Unmute' : 'Mute'); $('call-mute').classList.toggle('primary', muted); $('call-mute').setAttribute('aria-pressed', muted)
    const shape = loud.map(p => p.who).join() + (voice.talking && !muted)
    if (told !== shape) { told = shape; for (const li of $('list').children) li.classList.toggle('loud', loud.some(p => p.who === li.dataset.id) || (li.dataset.id === me && voice.talking && !muted)) }
  }
  /** What the list of people says about someone while a call goes on; empty if nothing. */
  function about(m) {
    const c = live()
    if (!c) return ''
    if (!m.agent) { const p = inIt.find(p => p.who === m.id); return !p ? '' : peer ? (p.muted ? 'Muted' : '') : p.muted ? 'In the call, muted' : 'In the call' }
    const e = c.ears.find(e => e.agent === m.id)
    return e ? (e.notes ? 'Taking notes' : 'Listening in') : ''
  }
  /** For your own agents: whether they listen in. */
  function ear(m) {
    const c = live()
    if (!c || !m.agent || m.owner !== me) return
    const s = document.createElement('select'), e = c.ears.find(e => e.agent === m.id)
    for (const [v, t] of [['', 'Not listening'], ['hear', 'Listens in'], ['notes', 'Takes notes']]) s.append(new Option(t, v))
    s.value = e ? (e.notes ? 'notes' : 'hear') : ''; s.className = 'ear'; s.setAttribute('aria-label', `${m.name} in this call`)
    s.onchange = () => api('call/ear', { call: c.id, agent: m.id, listens: !!s.value, notes: s.value === 'notes' }).then(people).catch(problem)
    return s
  }

  // ---- starting, joining, and looking back ----
  const picks = new Map()                            // your agents: '' | 'hear' | 'notes'
  function choose(start) {
    const all = [...members.values()].filter(m => m.agent && !m.gone && m.here), mine = all.filter(m => m.owner === me)
    asking = start ? 'start' : 'join'
    $('ring-title').textContent = start ? `Start a call in ${document.title}` : `Join the call in ${document.title}`
    $('ring-go').textContent = start ? 'Start call' : 'Join call'; $('ring-bad').hidden = true
    picks.clear()
    for (const m of mine) { const e = live()?.ears.find(e => e.agent === m.id); picks.set(m.id, e ? (e.notes ? 'notes' : 'hear') : start && mine.length === 1 ? 'notes' : '') }
    $('ring-agents').hidden = !all.length
    const rows = () => $('ring-list').replaceChildren(...all.map(m => {
      const li = document.createElement('li'), l = document.createElement('label'), c = document.createElement('input'), n = document.createElement('span'), s = document.createElement('small'), b = document.createElement('button'), own = m.owner === me, p = picks.get(m.id) || ''
      c.type = 'checkbox'; c.checked = !!p; c.disabled = b.disabled = !own; n.textContent = m.name; s.textContent = own ? 'Your agent' : `${name(m.owner)} decides about ${m.name}`; n.append(s)
      c.onchange = () => { picks.set(m.id, c.checked ? 'hear' : ''); rows(); $('ring-list').querySelectorAll('input')[all.indexOf(m)].focus() }
      b.type = 'button'; b.textContent = 'Takes notes' + (p === 'notes' ? '  ✓' : ''); b.setAttribute('aria-pressed', p === 'notes'); b.classList.toggle('primary', p === 'notes'); b.setAttribute('aria-label', `${m.name} takes notes`)
      b.onclick = () => { picks.set(m.id, p === 'notes' ? 'hear' : 'notes'); rows(); $('ring-list').querySelectorAll('button')[all.indexOf(m)].focus() }
      l.append(c, n); li.append(l, b); return li
    }))
    rows(); $('ring').showModal()
  }
  $('call').onclick = () => choose(true)
  $('call-join').onclick = () => [...members.values()].some(m => m.agent && !m.gone && m.here && m.owner === me) ? choose(false) : enter([]).catch(problem)
  $('ring-close').onclick = () => $('ring').close()
  $('ring-form').onsubmit = async e => {
    e.preventDefault(); $('ring-go').disabled = true; $('ring-bad').hidden = true
    try { await enter([...picks].filter(([, p]) => p).map(([agent, p]) => ({ agent, notes: p === 'notes' }))); $('ring').close(); if (view.lead === 'board') slide(true); board.contentWindow.board?.show('Calls') } catch (err) { $('ring-bad').textContent = err.message; $('ring-bad').hidden = false }
    $('ring-go').disabled = false
  }
  function show(id, t = 'call') { if (shown !== id) { shown = id; write() } tab = t; draw(); look(); log2.scrollTop = log2.scrollHeight }
  $('call-read').onclick = () => { if (view.lead === 'board') slide(true); show(live().id) }
  $('which-chat').onclick = () => { tab = 'chat'; draw(); log.scrollTop = log.scrollHeight }
  $('which-call').onclick = () => show(live()?.id || shown)
  $('call-mute').onclick = () => { muted = !muted; voice.hush(muted); bar(); beat() }
  $('call-leave').onclick = leave
  $('call-ask').onclick = async () => {
    const c = called(shown), mine = [...members.values()].filter(m => m.agent && !m.gone && m.here && m.owner === me), a = mine.find(m => c.ears.some(e => e.agent === m.id)) || mine.at(-1)
    if (!a) return
    try {
      if (!c.ears.some(e => e.agent === a.id)) await api('call/ear', { call: c.id, agent: a.id, listens: true, notes: false })
      tab = 'chat'; draw(); $('text').value = `@${a.name} about the call "${c.title}" ${day(c.start)} (${c.id}): `; $('text').focus()
    } catch (e) { problem(e) }
  }
  $('call-forget').onblur = () => { $('call-forget').textContent = 'Delete transcript'; $('call-forget').classList.remove('sure') }
  $('call-forget').onclick = async () => {
    const b = $('call-forget')
    if (!b.classList.contains('sure')) { b.classList.add('sure'); b.textContent = 'Delete it for everyone?'; return }
    try { await api('call/forget', { id: shown }); lines.delete(shown); await people(); write() } catch (e) { problem(e) }
    b.onblur()
  }

  return {
    room, about, ear, show,
    get inside() { return !!peer }, get inIt() { return inIt }, get live() { return live() },
    /** Typed words go into the call while you look at it. */
    get typing() { const c = live(); return !!c && tab === 'call' && shown === c.id },
    type: text => act('say', `call/${shown}`, named(text)).then(look),
    /** For the board: every call, newest first. */
    get past() {
      return list.map(c => ({ id: c.id, title: c.title, on: !c.end, when: c.end ? `${day(c.start)}, ${minutes(c.end - c.start)}` : 'going on now', who: c.people.map(name).join(', '), notes: and(c.ears.filter(e => e.notes).map(e => name(e.agent))) })).reverse()
    },
  }
})()
