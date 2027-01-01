'use strict'
// Who you are here: an ed25519 key this browser makes for itself the first time, and keeps. Nothing to sign up
// for. The same signed text as identity.blood, checked by everyone who receives it.
const identity = (() => {
  const enc = new TextEncoder(), ED = { name: 'Ed25519' }
  const hex = b => [...new Uint8Array(b)].map(x => x.toString(16).padStart(2, '0')).join('')
  const unhex = h => new Uint8Array(h.match(/../g).map(x => parseInt(x, 16)))
  const PKCS8 = '302e020100300506032b657004220420'     // what comes before the 32 secret bytes
  const read = (k, d) => { try { return JSON.parse(localStorage.getItem(k)) ?? d } catch { return d } }
  const write = (k, v) => localStorage.setItem(k, JSON.stringify(v))
  const canon = (room, kind, id, at, target, text) => ['bloodline-v1', room, kind, id, at, target, text].join('\n')
  const random = n => hex(crypto.getRandomValues(new Uint8Array(n)))
  const load = seed => crypto.subtle.importKey('pkcs8', unhex(PKCS8 + seed), ED, true, ['sign'])
  const signWith = async (key, text) => hex(await crypto.subtle.sign(ED, key, enc.encode(text)))
  async function make() {
    const seed = random(32)
    const { x } = await crypto.subtle.exportKey('jwk', await load(seed))
    return { seed, pub: hex(Uint8Array.from(atob(x.replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0))) }
  }
  let key, offset = 0
  const self = {
    pub: '', canon,
    async start(room) {
      if (!crypto.subtle) throw new Error('This page needs a secure (https) address.')
      try {
        if (!read('me')) write('me', await make())
        await self.use(room)
      } catch { throw new Error('This browser is too old for rooms. Update it, or use a recent Chrome, Safari or Firefox.') }
      offset = (await (await fetch('/api/time')).json()).now - Date.now()
    },
    // A room this browser was in before you moved here from another device still knows you by the key you had then.
    async use(room) { const mine = self.rooms()[room]?.me || read('me'); key = await load(mine.seed); self.pub = mine.pub },
    now: () => Date.now() + offset,
    sign: text => signWith(key, text),
    async act(room, kind, target, text) {
      const id = random(8), at = self.now()
      return { kind, id, at, target, text, sig: await self.sign(canon(room, kind, id, at, target, text)) }
    },
    async verify(pub, text, sig) {
      try { return await crypto.subtle.verify(ED, await crypto.subtle.importKey('raw', unhex(pub), ED, false, ['verify']), unhex(sig), enc.encode(text)) } catch { return false }
    },
    async agent(room) {                             // a key for a new agent, vouched for by you
      const a = await make()
      return { seed: a.seed, pub: a.pub, cert: await self.sign(canon(room, 'agent', '', 0, '', a.pub)) }
    },

    // ---- remembered in this browser ----
    rooms: () => read('rooms', {}),
    keepRoom(id, more) { const r = self.rooms(); write('rooms', { ...r, [id]: { ...r[id], ...more } }) },
    dropToken(id) { const r = self.rooms(); if (r[id]) { delete r[id].token; write('rooms', r) } },
    forget(id) { const r = self.rooms(); delete r[id]; write('rooms', r) },
    known: () => read('known', {}),                 // people whose agents you have let talk with yours
    know(pub, name) { write('known', { ...self.known(), [pub]: name }) },

    // ---- another device: the server holds a locked box, and only the link has its key ----
    async pack() {
      const k = await crypto.subtle.generateKey({ name: 'AES-GCM', length: 256 }, true, ['encrypt']), iv = crypto.getRandomValues(new Uint8Array(12))
      const rooms = Object.fromEntries(Object.entries(self.rooms()).map(([id, r]) => [id, { name: r.name, started: r.started, me: r.me }]))
      const data = await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, k, enc.encode(JSON.stringify({ me: read('me'), rooms, known: self.known() })))
      return { data: hex(iv) + hex(data), key: hex(await crypto.subtle.exportKey('raw', k)) }
    },
    async unpack(data, keyHex) {
      const k = await crypto.subtle.importKey('raw', unhex(keyHex), 'AES-GCM', false, ['decrypt'])
      const o = JSON.parse(new TextDecoder().decode(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: unhex(data.slice(0, 24)) }, k, unhex(data.slice(24)))))
      if (!/^[0-9a-f]{64}$/.test(o.me?.seed) || !/^[0-9a-f]{64}$/.test(o.me?.pub)) throw new Error('That link did not work. Make a new one on your other device.')
      // Rooms that are already here stay, each with the key that room knows.
      const was = read('me'), here = self.rooms(), rooms = {}
      for (const [id, r] of Object.entries(here)) rooms[id] = { ...r, me: r.me || (was?.pub === o.me.pub ? undefined : was) }
      for (const [id, r] of Object.entries(o.rooms || {})) if ((rooms[id]?.me || o.me).pub !== (r.me || o.me).pub || !rooms[id]) rooms[id] = r
      write('me', o.me); write('rooms', rooms); write('known', { ...self.known(), ...o.known })
    },
  }
  return self
})()
