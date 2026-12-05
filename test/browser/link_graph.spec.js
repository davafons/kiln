import { expect, test } from "playwright/test"

// kiln_link_graph on the dummy wiki, a page that runs Turbo with morphing refreshes. FSRS links to
// Card and Study day.
const graph = (page) => page.locator(".kiln-graph").first()
const node = (page, name) => graph(page).getByRole("link", { name, exact: true })

// The nodes stay put across ten frames: the simulation has stopped.
const settled = (page) =>
  graph(page).locator(".kiln-graph-node").evaluateAll(async (links) => {
    const positions = () => links.map((link) => link.style.translate).join()
    const before = positions()
    for (let frame = 0; frame < 10; frame++) await new Promise((done) => requestAnimationFrame(done))
    return Boolean(before) && before === positions()
  })

const visit = async (page, path) => {
  const errors = []
  page.on("pageerror", (error) => errors.push(error.message))
  await page.goto(path)
  await expect.poll(() => settled(page), { timeout: 10_000 }).toBe(true)
  return errors
}

test("every node is a link inside the box, over edges hidden from assistive technology", async ({ page }) => {
  await visit(page, "/wiki/fsrs")
  await expect(graph(page).locator("a.kiln-graph-node")).toHaveCount(3)
  await expect(graph(page).locator("[aria-current=page]")).toHaveAccessibleName("FSRS")
  await expect(graph(page).locator("svg")).toHaveAttribute("aria-hidden", "true")
  await expect(graph(page).locator(".kiln-graph-edge")).toHaveCount(2)

  const box = await graph(page).boundingBox()
  for (const link of await graph(page).locator(".kiln-graph-node").all()) {
    const { x, y, width, height } = await link.boundingBox()
    expect(x).toBeGreaterThanOrEqual(box.x)
    expect(y).toBeGreaterThanOrEqual(box.y)
    expect(x + width).toBeLessThanOrEqual(box.x + box.width)
    expect(y + height).toBeLessThanOrEqual(box.y + box.height)
  }
})

test("a click on a node is a Turbo visit, with no page error", async ({ page }) => {
  const errors = await visit(page, "/wiki/fsrs")
  await page.evaluate(() => { window.sameDocument = true })

  await node(page, "Card").click()

  await expect(page).toHaveURL(/\/wiki\/card$/)
  await expect(page.locator("h1")).toHaveText("Card")
  expect(await page.evaluate(() => window.sameDocument)).toBe(true)
  await expect.poll(() => settled(page), { timeout: 10_000 }).toBe(true)
  await expect(graph(page).locator("[aria-current=page]")).toHaveAccessibleName("Card")
  expect(errors).toEqual([])
})

test("hovering or focusing a node lights up its neighbours", async ({ page }) => {
  await visit(page, "/wiki/fsrs")
  const hot = () => graph(page).locator(".kiln-graph-node[data-hot]").evaluateAll((links) => links.map((link) => link.title).sort())

  await node(page, "Card").hover()
  await expect(graph(page)).toHaveAttribute("data-dim", "")
  expect(await hot()).toEqual([ "Card", "FSRS" ])

  await page.mouse.move(0, 0)
  await expect(graph(page)).not.toHaveAttribute("data-dim")

  await node(page, "Study day").focus()
  expect(await hot()).toEqual([ "FSRS", "Study day" ])
})

test("dragging a node moves it without following the link", async ({ page }) => {
  const errors = await visit(page, "/wiki/fsrs")
  const before = await node(page, "Card").boundingBox()

  await page.mouse.move(before.x + before.width / 2, before.y + 4)
  await page.mouse.down()
  // Towards the middle: the layout fills the box, so a node starts near its edge.
  const box = await graph(page).boundingBox()
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2, { steps: 8 })
  const held = await node(page, "Card").boundingBox()
  await page.mouse.up()

  expect(Math.hypot(held.x - before.x, held.y - before.y)).toBeGreaterThan(40)
  await page.waitForTimeout(300)
  await expect(page).toHaveURL(/\/wiki\/fsrs$/)
  expect(errors).toEqual([])
})

test("a Turbo refresh by morphing keeps the drawing", async ({ page }) => {
  const errors = await visit(page, "/wiki/fsrs")
  await page.evaluate(() => { window.firstNode = document.querySelector(".kiln-graph-node") })

  await page.evaluate(() => new Promise((done) => {
    addEventListener("turbo:morph", done, { once: true })
    window.Turbo.visit(location.href, { action: "replace" })
  }))

  expect(await page.evaluate(() => document.querySelector(".kiln-graph-node") === window.firstNode)).toBe(true)
  await expect(graph(page).locator(".kiln-graph-node")).toHaveCount(3)
  expect(errors).toEqual([])
})

test("under reduced motion the layout is drawn settled", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "reduce" })
  await page.goto("/wiki/fsrs")
  await expect(graph(page).locator(".kiln-graph-node").first()).toHaveCSS("translate", /px/)
  expect(await settled(page)).toBe(true)
})
