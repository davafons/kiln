// Draws every svg[data-kiln-graph] that kiln_link_graph renders: a force simulation that settles,
// a node to drag, hover to light up a node and its neighbours, and a click to follow its link.
// Inlined once per page; running it again (Turbo runs body scripts on each visit) draws new graphs.
(() => {
  if (window.KilnLinkGraph) return window.KilnLinkGraph.init()

  const SVG = "http://www.w3.org/2000/svg"
  const graphs = new WeakSet()

  const make = (parent, name, attributes = {}) => {
    const element = parent.appendChild(document.createElementNS(SVG, name))
    for (const [key, value] of Object.entries(attributes)) element.setAttribute(key, value)
    return element
  }

  function init() {
    document.querySelectorAll("svg[data-kiln-graph]").forEach(svg => {
      if (graphs.has(svg) && svg.firstChild) return
      graphs.add(svg)
      svg.replaceChildren()
      draw(svg)
    })
  }

  function draw(svg) {
    const data = JSON.parse(svg.dataset.kilnGraph)
    const current = svg.dataset.current
    const still = svg.dataset.still === "true" || matchMedia("(prefers-reduced-motion: reduce)").matches

    const nodes = data.nodes.map(node => ({
      ...node, x: 0, y: 0, vx: 0, vy: 0, neighbours: new Set(),
      r: 4 + Math.sqrt(node.degree) * 1.4 + (node.id === current ? 2 : 0)
    }))
    const byId = new Map(nodes.map(node => [node.id, node]))
    const links = data.edges.map(({ from, to }) => ({ a: byId.get(from), b: byId.get(to) })).filter(link => link.a && link.b)
    links.forEach(({ a, b }) => { a.neighbours.add(b); b.neighbours.add(a) })

    const edgeLayer = make(svg, "g")
    const nodeLayer = make(svg, "g")
    const labelLayer = make(svg, "g")
    links.forEach(link => { link.el = make(edgeLayer, "line", { class: "kiln-graph-edge" }) })
    nodes.forEach(node => {
      node.el = make(nodeLayer, "a", { class: "kiln-graph-node", href: node.url })
      make(node.el, "circle", { r: node.r })
      make(node.el, "title").textContent = node.title
      // Labels sit in a layer above every node, so a label is never under another node's circle.
      node.text = make(labelLayer, "text", { class: "kiln-graph-label", "text-anchor": "middle" })
      node.text.textContent = node.label || node.title
      for (const element of [ node.el, node.text ]) {
        if (node.kind) element.dataset.kind = node.kind
        if (node.id === current) element.setAttribute("data-current", "")
      }
      if (node.id === current) node.el.setAttribute("aria-current", "page")
    })

    let width = 0, height = 0, alpha = 0, running = false, frames = 0
    let hovered = null, pressed = null, dragging = null, start = null, justDragged = false
    let linkLength, repulsion, gravityX, gravityY

    // Room for each label under its node, so the clamp keeps it inside the viewBox.
    function measure() {
      const size = parseFloat(getComputedStyle(nodes[0]?.text || svg).fontSize) || 11
      nodes.forEach(node => {
        node.labelWidth = node.text.getComputedTextLength()
        node.labelHeight = size * 1.2
        node.labelOffset = node.r + size
      })
    }

    function place() {
      const spread = Math.min(width, height) / 3
      nodes.forEach((node, i) => {
        const angle = (i / nodes.length) * Math.PI * 2
        Object.assign(node, { x: Math.cos(angle) * spread, y: Math.sin(angle) * spread, vx: 0, vy: 0 })
      })
      if (byId.has(current)) Object.assign(byId.get(current), { x: 0, y: 0 })
    }

    function scale() {
      const room = Math.sqrt((width * height) / Math.max(nodes.length, 1))
      linkLength = Math.min(room * 0.9, Math.min(width, height) / 2.6)
      repulsion = room * room
      gravityX = 1.1 / width
      gravityY = 1.1 / height
    }

    function clamp(node) {
      const halfWidth = Math.max(node.r, node.labelWidth / 2) + 2
      node.x = Math.max(-width / 2 + halfWidth, Math.min(width / 2 - halfWidth, node.x))
      node.y = Math.max(-height / 2 + node.r + 2, Math.min(height / 2 - node.r - node.labelHeight - 3, node.y))
      if (halfWidth * 2 > width) node.x = 0
    }

    function tick() {
      for (let i = 0; i < nodes.length; i++) {
        for (let j = i + 1; j < nodes.length; j++) {
          const a = nodes[i], b = nodes[j]
          let dx = b.x - a.x, dy = b.y - a.y
          const distance2 = Math.max(dx * dx + dy * dy, 30)
          const distance = Math.sqrt(distance2), force = repulsion / distance2
          dx /= distance; dy /= distance
          a.vx -= dx * force; a.vy -= dy * force
          b.vx += dx * force; b.vy += dy * force
        }
      }
      links.forEach(({ a, b }) => {
        const dx = b.x - a.x, dy = b.y - a.y
        const distance = Math.sqrt(dx * dx + dy * dy) || 1
        // Weaker springs between well-linked nodes, so a dense graph spreads out.
        const pull = (distance - linkLength) * 0.06 / Math.sqrt(Math.min(a.neighbours.size, b.neighbours.size))
        a.vx += (dx / distance) * pull; a.vy += (dy / distance) * pull
        b.vx -= (dx / distance) * pull; b.vy -= (dy / distance) * pull
      })
      nodes.forEach(node => {
        if (node === dragging) return
        node.vx = (node.vx - node.x * gravityX) * 0.82
        node.vy = (node.vy - node.y * gravityY) * 0.82
        node.x += node.vx * alpha
        node.y += node.vy * alpha
      })
      stretch()
      separate()
      nodes.forEach(clamp)
    }

    // A layout smaller than its box moves to the centre and spreads out to fill it, each axis on
    // its own, a tenth of the way on each tick.
    function stretch() {
      let left = Infinity, right = -Infinity, top = Infinity, bottom = -Infinity
      nodes.forEach(node => {
        const half = Math.max(node.r, node.labelWidth / 2)
        left = Math.min(left, node.x - half); right = Math.max(right, node.x + half)
        top = Math.min(top, node.y - node.r); bottom = Math.max(bottom, node.y + node.r + node.labelHeight)
      })
      const centreX = (left + right) / 2, centreY = (top + bottom) / 2
      const factorX = 1 + Math.max(0, (width - 24) / Math.max(right - left, 1) - 1) * 0.1
      const factorY = 1 + Math.max(0, (height - 16) / Math.max(bottom - top, 1) - 1) * 0.1
      nodes.forEach(node => {
        if (node === dragging) return
        node.x = (node.x - centreX) * factorX + centreX * 0.9
        node.y = (node.y - centreY) * factorY + centreY * 0.9
      })
    }

    // Circles never overlap: push each overlapping pair apart along the line between them.
    function separate() {
      for (let pass = 0; pass < 2; pass++) {
        for (let i = 0; i < nodes.length; i++) {
          for (let j = i + 1; j < nodes.length; j++) {
            const a = nodes[i], b = nodes[j]
            const dx = b.x - a.x, dy = b.y - a.y
            const distance = Math.sqrt(dx * dx + dy * dy) || 0.01
            const overlap = a.r + b.r + 3 - distance
            if (overlap <= 0) continue
            const shareA = a === dragging ? 0 : b === dragging ? 1 : 0.5
            a.x -= (dx / distance) * overlap * shareA; a.y -= (dy / distance) * overlap * shareA
            b.x += (dx / distance) * overlap * (1 - shareA); b.y += (dy / distance) * overlap * (1 - shareA)
          }
        }
      }
    }

    function paint() {
      links.forEach(({ a, b, el }) => {
        el.setAttribute("x1", a.x.toFixed(1)); el.setAttribute("y1", a.y.toFixed(1))
        el.setAttribute("x2", b.x.toFixed(1)); el.setAttribute("y2", b.y.toFixed(1))
      })
      nodes.forEach(node => {
        const x = node.x.toFixed(1), y = node.y.toFixed(1)
        node.el.setAttribute("transform", `translate(${x},${y})`)
        node.text.setAttribute("x", x)
        node.text.setAttribute("y", (node.y + node.labelOffset).toFixed(1))
      })
    }

    // Labels never overlap each other or a node that ranks higher: the hovered node, the current
    // one, the hovered node's neighbours and then the best-linked nodes claim their space first.
    // A label may cover a lower-ranked node, whose own label is then hidden if it collides.
    function placeLabels() {
      const rank = node => (node === hovered ? 4 : 0) + (node.id === current ? 3 : 0) +
        (hovered?.neighbours.has(node) ? 2 : 0) + node.degree / (data.nodes.length + 1)
      const taken = []
      const overlaps = (a, b) => a.left < b.right && b.left < a.right && a.top < b.bottom && b.top < a.bottom
      ;[...nodes].sort((a, b) => rank(b) - rank(a)).forEach(node => {
        const box = { left: node.x - node.labelWidth / 2, right: node.x + node.labelWidth / 2,
                      top: node.y + node.r + 1, bottom: node.y + node.r + 1 + node.labelHeight }
        const hidden = taken.some(other => overlaps(box, other)) && node !== hovered && node.id !== current
        node.text.toggleAttribute("data-hidden", hidden)
        taken.push({ left: node.x - node.r, right: node.x + node.r, top: node.y - node.r, bottom: node.y + node.r })
        if (!hidden) taken.push(box)
      })
    }

    function frame() {
      tick(); paint()
      if (++frames % 4 === 0) placeLabels()
      alpha = Math.max(alpha * 0.985, dragging ? 0.3 : 0)
      if (alpha > 0.01 || dragging) requestAnimationFrame(frame)
      else { running = false; placeLabels() }
    }

    function heat(value) {
      alpha = Math.max(alpha, value)
      if (still) {
        for (let i = 0; i < 400 && alpha > 0.01; i++) { tick(); alpha *= 0.985 }
        alpha = 0; paint(); placeLabels()
      } else if (!running) {
        running = true
        requestAnimationFrame(frame)
      }
    }

    function highlight(node) {
      hovered = node
      svg.toggleAttribute("data-dim", !!node)
      nodes.forEach(other => {
        const hot = !!node && (other === node || node.neighbours.has(other))
        other.el.toggleAttribute("data-hot", hot)
        other.text.toggleAttribute("data-hot", hot)
      })
      links.forEach(link => link.el.toggleAttribute("data-hot", !!node && (link.a === node || link.b === node)))
      placeLabels()
    }

    const point = event => new DOMPoint(event.clientX, event.clientY).matrixTransform(svg.getScreenCTM().inverse())

    nodes.forEach(node => {
      node.el.addEventListener("pointerenter", () => dragging || highlight(node))
      node.el.addEventListener("pointerleave", () => dragging || highlight(null))
      node.el.addEventListener("focus", () => highlight(node))
      node.el.addEventListener("blur", () => highlight(null))
      node.el.addEventListener("pointerdown", event => {
        if (event.button === 0) { pressed = node; start = { x: event.clientX, y: event.clientY } }
      })
    })
    svg.addEventListener("dragstart", event => event.preventDefault())
    svg.addEventListener("pointermove", event => {
      if (!pressed) return
      if (!dragging) {
        if (Math.hypot(event.clientX - start.x, event.clientY - start.y) < 4) return
        dragging = pressed
        svg.setPointerCapture(event.pointerId)
        highlight(dragging)
        heat(0.5)
      }
      Object.assign(dragging, point(event), { vx: 0, vy: 0 })
      clamp(dragging)
      if (still) { separate(); paint(); placeLabels() }
    })
    const release = () => {
      if (dragging) { justDragged = true; setTimeout(() => { justDragged = false }) }
      if (dragging && !dragging.el.matches(":hover")) highlight(null)
      pressed = dragging = null
    }
    svg.addEventListener("pointerup", release)
    svg.addEventListener("pointercancel", release)
    // A drag ends with a click; only a click without one follows the link.
    svg.addEventListener("click", event => { if (justDragged) event.preventDefault() }, true)

    new ResizeObserver(() => {
      const box = svg.getBoundingClientRect()
      if (!box.width || !box.height) return
      const first = !width
      width = box.width; height = box.height
      svg.setAttribute("viewBox", `${-width / 2} ${-height / 2} ${width} ${height}`)
      scale()
      if (first) { measure(); place(); heat(1) } else heat(0.3)
    }).observe(svg)
  }

  window.KilnLinkGraph = { init }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", init)
  else init()
  addEventListener("turbo:load", init)
  addEventListener("turbo:render", init)
})()
