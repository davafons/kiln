// Draws every [data-kiln-graph] box that kiln_link_graph renders. Each node is an HTML link placed
// over an aria-hidden <svg> of the edges, so Turbo, prefetch, focus, a middle click and screen
// readers treat it as any other link. A force simulation lays the nodes out: they push each other
// apart, edges pull their ends together, a weak pull holds the whole towards the middle, and the
// motion cools until it stops. Dragging a node moves it, hovering or focusing one lights up its
// neighbours. Inlined once per page; running it again (Turbo runs body scripts on each visit)
// draws new graphs.
(() => {
  if (window.KilnLinkGraph) return window.KilnLinkGraph.init()

  const SVG = "http://www.w3.org/2000/svg"
  // The simulation runs in a square this wide, stretched to the box when it is painted, so the
  // graph fills a box of any shape and a resize only repaints it.
  const SIDE = 1000
  // Pixels kept clear between a node's box (its dot and label) and the edges or another box.
  const GAP = 4
  const stops = new WeakMap()

  function init() {
    document.querySelectorAll("[data-kiln-graph]").forEach(box => {
      if (stops.has(box) && box.querySelector(".kiln-graph-node")) return
      stops.get(box)?.()
      box.replaceChildren()
      stops.set(box, draw(box))
    })
  }

  // Returns a function that stops the drawing.
  function draw(box) {
    const data = JSON.parse(box.dataset.kilnGraph)
    const current = box.dataset.current
    const still = box.dataset.still === "true" || matchMedia("(prefers-reduced-motion: reduce)").matches
    const listeners = new AbortController()
    const signal = listeners.signal

    const svg = box.appendChild(document.createElementNS(SVG, "svg"))
    svg.setAttribute("class", "kiln-graph-edges")
    svg.setAttribute("aria-hidden", "true")

    const nodes = data.nodes.map(node => ({ ...node, x: 0, y: 0, vx: 0, vy: 0, neighbours: new Set() }))
    const byId = new Map(nodes.map(node => [ node.id, node ]))
    const links = data.edges.map(({ from, to }) => ({ a: byId.get(from), b: byId.get(to) })).filter(link => link.a && link.b)
    links.forEach(link => {
      link.a.neighbours.add(link.b)
      link.b.neighbours.add(link.a)
      link.el = svg.appendChild(document.createElementNS(SVG, "line"))
      link.el.setAttribute("class", "kiln-graph-edge")
    })
    nodes.forEach(node => {
      const isCurrent = node.id === current
      node.r = 4 + Math.sqrt(node.degree) * 1.4 + (isCurrent ? 2 : 0)
      const link = node.el = box.appendChild(document.createElement("a"))
      link.className = "kiln-graph-node"
      link.href = node.url
      link.draggable = false
      // The label may be short or hidden for lack of room; the link is still named in full.
      link.title = node.title
      link.setAttribute("aria-label", node.title)
      link.style.setProperty("--_kiln-graph-size", `${node.r * 2}px`)
      if (node.kind) link.dataset.kind = node.kind
      if (isCurrent) {
        link.setAttribute("data-current", "")
        link.setAttribute("aria-current", "page")
      }
      node.text = link.appendChild(document.createElement("span"))
      node.text.className = "kiln-graph-label"
      node.text.textContent = node.label || node.title
    })

    let width = 0, height = 0, scaleX = 1, scaleY = 1
    let alpha = 0, frame = null, frames = 0, placed = false
    let hovered = null, drag = null, dragged = false

    // Each node's box, from its dot's centre: half its width, and how far its label reaches below.
    function measure() {
      nodes.forEach(node => {
        node.half = node.el.offsetWidth / 2
        node.below = node.el.offsetHeight - node.r
        node.labelHalf = node.text.offsetWidth / 2
      })
    }

    // Starts on a sunflower spiral, the current node in the middle.
    function place() {
      const others = nodes.filter(node => node.id !== current)
      others.forEach((node, index) => {
        const angle = index * 2.39996
        const distance = (SIDE / 2.5) * Math.sqrt((index + 1) / others.length)
        Object.assign(node, { x: Math.cos(angle) * distance, y: Math.sin(angle) * distance })
      })
    }

    // One step. The rest length of an edge and the push between nodes follow the room each node
    // has, so a graph spreads the same with five nodes or fifty. An edge pulls less on a node with
    // many, so a dense graph does not knot in the middle, and boxes that overlap move apart.
    function tick() {
      const room = SIDE / Math.sqrt(Math.max(nodes.length, 1))
      const push = room * room * 0.012 * alpha
      const length = Math.min(room * 0.8, SIDE / 3)
      for (let i = 0; i < nodes.length; i++) {
        for (let j = i + 1; j < nodes.length; j++) {
          const a = nodes[i], b = nodes[j]
          const dx = b.x - a.x || 0.1, dy = b.y - a.y
          const force = push / Math.max(dx * dx + dy * dy, 25)
          a.vx -= dx * force; a.vy -= dy * force
          b.vx += dx * force; b.vy += dy * force
          separate(a, b, dx, dy)
        }
      }
      links.forEach(({ a, b }) => {
        const dx = b.x - a.x, dy = b.y - a.y
        const distance = Math.hypot(dx, dy) || 1
        const pull = ((distance - length) / distance) * (0.3 / Math.min(a.neighbours.size, b.neighbours.size)) * alpha
        a.vx += dx * pull; a.vy += dy * pull
        b.vx -= dx * pull; b.vy -= dy * pull
      })
      nodes.forEach(node => {
        if (node === drag?.node) return
        node.vx = (node.vx - node.x * 0.006 * alpha) * 0.6
        node.vy = (node.vy - node.y * 0.006 * alpha) * 0.6
        node.x += node.vx
        node.y += node.vy
      })
      stretch()
      nodes.forEach(clamp)
      alpha *= 0.985
    }

    // A layout smaller than the box moves to the middle and spreads out to fill it, each axis on
    // its own, a tenth of the way on each step.
    function stretch() {
      let left = Infinity, right = -Infinity, top = Infinity, bottom = -Infinity
      nodes.forEach(node => {
        left = Math.min(left, node.x - node.half / scaleX); right = Math.max(right, node.x + node.half / scaleX)
        top = Math.min(top, node.y - node.r / scaleY); bottom = Math.max(bottom, node.y + node.below / scaleY)
      })
      const centreX = (left + right) / 2, centreY = (top + bottom) / 2
      const factorX = 1 + Math.max(0, (SIDE - (2 * GAP) / scaleX) / Math.max(right - left, 1) - 1) * 0.1
      const factorY = 1 + Math.max(0, (SIDE - (2 * GAP) / scaleY) / Math.max(bottom - top, 1) - 1) * 0.1
      nodes.forEach(node => {
        if (node === drag?.node) return
        node.x = (node.x - centreX) * factorX + centreX * 0.9
        node.y = (node.y - centreY) * factorY + centreY * 0.9
      })
    }

    // Two boxes that overlap move apart along the axis where they overlap least.
    function separate(a, b, dx, dy) {
      const overlapX = (a.half + b.half + GAP) / scaleX - Math.abs(dx)
      const overlapY = (Math.max(a.r + b.below, b.r + a.below) + GAP) / scaleY - Math.abs(dy)
      if (overlapX <= 0 || overlapY <= 0) return

      const [ axis, overlap, delta ] = overlapX < overlapY ? [ "x", overlapX, dx ] : [ "y", overlapY, dy ]
      const shift = (Math.sign(delta) || 1) * overlap * 0.4 * Math.min(1, alpha * 4)
      if (a !== drag?.node) a[axis] -= shift
      if (b !== drag?.node) b[axis] += shift
    }

    // Keeps a node's box inside the box, or centred when it is wider.
    function clamp(node) {
      const x = Math.max(SIDE / 2 - (node.half + GAP) / scaleX, 0)
      node.x = Math.min(Math.max(node.x, -x), x)
      node.y = Math.min(Math.max(node.y, -SIDE / 2 + (node.r + GAP) / scaleY), SIDE / 2 - (node.below + GAP) / scaleY)
    }

    function paint() {
      links.forEach(({ a, b, el }) => {
        el.setAttribute("x1", (a.x * scaleX).toFixed(1)); el.setAttribute("y1", (a.y * scaleY).toFixed(1))
        el.setAttribute("x2", (b.x * scaleX).toFixed(1)); el.setAttribute("y2", (b.y * scaleY).toFixed(1))
      })
      nodes.forEach(node => { node.el.style.translate = `${(node.x * scaleX).toFixed(1)}px ${(node.y * scaleY).toFixed(1)}px` })
    }

    // Labels never overlap each other or a node that ranks higher: the hovered node, the current
    // one, the hovered node's neighbours and then the best-linked nodes claim their space first,
    // and paint above the nodes after them. A label without room is hidden.
    function placeLabels() {
      const rank = node => (node === hovered ? 4 : 0) + (node.id === current ? 3 : 0) +
        (hovered?.neighbours.has(node) ? 2 : 0) + node.degree / (nodes.length + 1)
      const taken = []
      const overlaps = (a, b) => a.left < b.right && b.left < a.right && a.top < b.bottom && b.top < a.bottom
      ;[ ...nodes ].sort((a, b) => rank(b) - rank(a)).forEach((node, index) => {
        const x = node.x * scaleX, y = node.y * scaleY
        const label = { left: x - node.labelHalf, right: x + node.labelHalf, top: y + node.r, bottom: y + node.below }
        const hidden = node !== hovered && node.id !== current && taken.some(other => overlaps(label, other))
        node.text.toggleAttribute("data-hidden", hidden)
        node.el.style.zIndex = nodes.length - index
        taken.push({ left: x - node.r, right: x + node.r, top: y - node.r, bottom: y + node.r })
        if (!hidden) taken.push(label)
      })
    }

    function run(heat) {
      alpha = Math.max(alpha, heat)
      frame ||= requestAnimationFrame(step)
    }

    function step() {
      frame = null
      tick(); paint()
      if (++frames % 4 === 0) placeLabels()
      if (alpha > 0.005 || drag?.moved) frame = requestAnimationFrame(step)
      else placeLabels()
    }

    // Lights up a node, its edges and its neighbours; the rest fade.
    function highlight(node) {
      hovered = node
      box.toggleAttribute("data-dim", Boolean(node))
      nodes.forEach(other => other.el.toggleAttribute("data-hot", other === node || Boolean(node?.neighbours.has(other))))
      links.forEach(link => link.el.toggleAttribute("data-hot", link.a === node || link.b === node))
      placeLabels()
    }

    // Lays the graph out once the box has a size, and repaints it to fit when the size changes.
    function resize() {
      const rect = box.getBoundingClientRect()
      if (!rect.width || !rect.height) return
      width = rect.width; height = rect.height
      scaleX = width / SIDE; scaleY = height / SIDE
      svg.setAttribute("viewBox", `${-width / 2} ${-height / 2} ${width} ${height}`)
      if (placed) {
        nodes.forEach(clamp)
        paint(); placeLabels()
        return
      }
      placed = true
      measure(); place()
      if (!still) return run(1)

      alpha = 1
      while (alpha > 0.005) tick()
      paint(); placeLabels()
    }

    // Where the pointer is, in the simulation's square.
    function point(event) {
      const rect = box.getBoundingClientRect()
      return { x: (event.clientX - rect.left - rect.width / 2) / scaleX, y: (event.clientY - rect.top - rect.height / 2) / scaleY }
    }

    nodes.forEach(node => {
      const link = node.el
      link.addEventListener("pointerenter", () => drag || highlight(node), { signal })
      link.addEventListener("pointerleave", () => drag || highlight(null), { signal })
      link.addEventListener("pointerdown", event => {
        if (event.button !== 0) return
        link.setPointerCapture(event.pointerId)
        drag = { node, x: event.clientX, y: event.clientY, moved: false }
      }, { signal })
      link.addEventListener("pointermove", event => {
        if (drag?.node !== node) return
        drag.moved ||= Math.hypot(event.clientX - drag.x, event.clientY - drag.y) > 4
        if (!drag.moved) return
        Object.assign(node, point(event), { vx: 0, vy: 0 })
        clamp(node)
        if (still) { paint(); placeLabels() } else run(0.3)
      }, { signal })
      link.addEventListener("pointerup", () => { dragged = Boolean(drag?.moved) }, { signal })
      link.addEventListener("lostpointercapture", () => {
        drag = null
        highlight(link.matches(":hover, :focus-visible") ? node : null)
      }, { signal })
      // A drag past 4px ends in a click on the node it moved, which must not follow the link.
      link.addEventListener("click", event => {
        if (dragged) event.preventDefault()
        dragged = false
      }, { signal })
    })
    box.addEventListener("focusin", event => highlight(nodes.find(node => node.el === event.target) || null), { signal })
    box.addEventListener("focusout", () => highlight(null), { signal })

    const observer = new ResizeObserver(resize)
    observer.observe(box)
    return () => {
      observer.disconnect()
      listeners.abort()
      cancelAnimationFrame(frame)
    }
  }

  // The server renders the box empty, so a Turbo morph would take the drawing away. While the
  // box's data stays the same the morph leaves it alone, and a box it did change is drawn again.
  const same = (a, b) => [ "kilnGraph", "current", "still" ].every(key => a.dataset[key] === b?.dataset?.[key])
  addEventListener("turbo:before-morph-element", event => {
    if (stops.has(event.target) && same(event.target, event.detail.newElement)) event.preventDefault()
  })

  window.KilnLinkGraph = { init }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", init)
  else init()
  addEventListener("turbo:load", init)
  addEventListener("turbo:render", init)
  addEventListener("turbo:morph", init)
})()
