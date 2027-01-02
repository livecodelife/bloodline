// What the board's page needs from the app on a private call. Cards come with the id of a picture, video or file, and
// the app gives its bytes; what you put on the board goes to the app, which answers once it is there.
(() => {
  const B = window.board, ask = m => window.webkit.messageHandlers.boardwork.postMessage(m), got = new Map()
  let state = { cards: [] }, page = ''
  const bytes = b64 => Uint8Array.from(atob(b64), c => c.charCodeAt(0))
  const read = file => new Promise((f, no) => { const r = new FileReader(); r.onload = () => f(r.result.split(',')[1] || ''); r.onerror = () => no(new Error(`Could not read ${file.name}.`)); r.readAsDataURL(file) })
  const send = async (what, file, more) => {
    if (file.size > 3e7) throw new Error(`${file.name} is over 30 MB, which is the most.`)
    return ask({ do: what, title: file.name, data: await read(file), ...more })
  }
  // Fetched once. A video can be big, so only when you look at its page.
  function media(c) {
    const [, kind, id, type] = c.content.match(/^(picture|video):([0-9a-f]{32}):([a-z0-9/+]+)$/) || []
    if (!id) return c.content
    if (!got.has(id)) {
      if (kind === 'video' && page && c.page !== page) return ''
      got.set(id, '')
      ask({ get: id }).then(d => { got.set(id, kind === 'video' ? URL.createObjectURL(new Blob([bytes(d)], { type })) : `data:${type};base64,${d}`); draw() }, () => {})
    }
    return got.get(id)
  }
  function draw() {
    for (const [id, url] of got) if (!state.cards.some(c => c.content.includes(id))) { if (url.startsWith('blob:')) URL.revokeObjectURL(url); got.delete(id) }
    B.set({ ...state, cards: state.cards.map(c => ({ ...c, file: c.title, mine: c.hand && c.kind === 'markdown', type: c.content.split(':')[2], content: c.kind === 'image' || c.kind === 'video' ? media(c) : c.content })) })
  }
  B.onpage = name => { page = name; setTimeout(draw) }
  B.onreturn = async (id, file) => {
    try {
      await send('returned', file, { card: id })
      B.onsend(id, state.cards.find(c => c.id === id)?.title || id, `I edited this design in Bleed and brought it back. Read the card ${id} to get it, and update the picture.`)
    } catch (e) { B.say(e) }
  }
  B.hands = {
    picks: () => true,
    file: (file, page) => send('file', file, { page }),
    note: n => ask({ do: 'note', ...n }),
    name: (id, title) => ask({ do: 'name', id, title }),
    fetch: async c => new Blob([bytes(await ask({ get: c.content.split(':')[1] }))], { type: 'application/octet-stream' }),
  }
  window.host = { set: s => { state = s; draw() } }
  draw()
})()
