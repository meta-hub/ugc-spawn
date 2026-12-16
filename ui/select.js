// The character page. Lua sends what to show (cover, choose, shown, failed,
// hide); the page answers with preview, turn, play and cancel.
const $ = id => document.getElementById(id)
const cover = $("cover"), stage = $("stage"), panel = $("panel"), search = $("search")
const groups = $("groups"), list = $("list"), status = $("status"), play = $("play"), cancel = $("cancel")
const outfitRow = $("outfits"), outfitName = $("outfit")

// The first part of a model's name says what it is for.
const GROUPS = [
    ["All", null],
    ["People", ["a"]],
    ["Workers", ["s"]],
    ["Gangs", ["g"]],
    ["Story", ["cs", "csc", "css", "ie", "ig"]],
    ["Animals", ["crm", "crb", "crf", "crr"]],
    ["Other", []],
]
const NAMED = new Set(GROUPS.flatMap(([, prefixes]) => prefixes ?? []))

const inGroup = (model, prefixes) => {
    const prefix = model.slice(0, model.indexOf("_"))
    return !prefixes || (prefixes.length ? prefixes.includes(prefix) : !NAMED.has(prefix))
}
// "cs_dirtycop_01" reads as "Dirtycop 01", "a_f_x_aa_tourist_00" as
// "Tourist 00, female".
const label = model => {
    const parts = model.split("_").slice(1)
    const sex = { f: ", female", m: ", male" }[parts.find(p => p === "f" || p === "m")] ?? ""
    const words = parts.filter(p => p !== "aa" && !/^[a-z]$/.test(p)).join(" ") || model
    return words[0].toUpperCase() + words.slice(1) + sex
}
const isModel = text => /^(0x[0-9a-f]{1,16}|[a-z_][a-z0-9_]{0,63})$/i.test(text)

let group = GROUPS[0][1]
let shownList = []   // the models listed now
let picked = null    // the one asked for
let worn = null      // the one the player has on
let outfits = []     // those the worn model comes in, as hashes
let pickedOutfit = null // the one asked for; null for any
let wornOutfit = null
let timer = 0

function say(text, bad = false) {
    status.textContent = text
    status.classList.toggle("bad", bad)
}

// Whether the player looks as asked.
const settled = () => picked !== null && picked === worn && (pickedOutfit === null || pickedOutfit === wornOutfit)

function refresh() {
    play.disabled = !settled()
    const ours = picked === worn
    outfitRow.hidden = !ours || !outfits.length
    const at = outfits.indexOf(pickedOutfit ?? wornOutfit)
    outfitName.textContent = outfits.length === 1 && at === 0 ? "Only one outfit"
        : at < 0 ? `${outfits.length} outfits` : `Outfit ${at + 1} of ${outfits.length}`
    $("previous").hidden = $("next").hidden = outfits.length === 1 && at === 0
}

function preview() {
    const ask = () => ugc.send({ type: "preview", model: picked, outfit: pickedOutfit ?? undefined })
    clearTimeout(timer)
    if (settled()) {
        say("")
        // Skips one still on its way.
        ask()
    } else {
        say("Loading…")
        // Holding an arrow key shouldn't load every look on the way.
        timer = setTimeout(ask, 180)
    }
    refresh()
}

function pick(model, scroll = true) {
    if (model !== picked) pickedOutfit = null
    picked = model
    for (const li of list.children) {
        const on = li.dataset.model === model
        li.classList.toggle("on", on)
        if (on && scroll) li.scrollIntoView({ block: "nearest" })
    }
    preview()
}

function changeOutfit(step) {
    if (picked !== worn || !outfits.length) return
    const at = outfits.indexOf(pickedOutfit ?? wornOutfit)
    const to = at < 0 ? (step > 0 ? 0 : outfits.length - 1) : (at + step + outfits.length) % outfits.length
    pickedOutfit = outfits[to]
    preview()
}

function render() {
    const text = search.value.trim().toLowerCase()
    const words = text.split(/[\s_]+/).filter(Boolean)
    shownList = MODELS.filter(m => inGroup(m, group) && words.every(w => m.includes(w)))
    // Any model can be typed, listed or not.
    const typed = isModel(text) && (text.includes("_") || text.startsWith("0x")) && !MODELS.includes(text)
    if (typed) shownList.push(text)
    list.replaceChildren(...shownList.map(model => {
        const li = document.createElement("li")
        const name = document.createElement("small")
        li.dataset.model = model
        name.textContent = model
        li.append(typed && model === text ? "Try this model" : label(model), name)
        li.classList.toggle("on", model === picked)
        return li
    }))
    list.scrollTop = 0
    $("count").textContent = `${shownList.length} ${shownList.length === 1 ? "model" : "models"}`
}

for (const [name, prefixes] of GROUPS) {
    const button = document.createElement("button")
    button.type = "button"
    button.textContent = name
    button.classList.toggle("on", prefixes === group)
    button.addEventListener("click", () => {
        group = prefixes
        for (const b of groups.children) b.classList.toggle("on", b === button)
        render()
        search.focus()
    })
    groups.append(button)
}

search.addEventListener("input", render)
list.addEventListener("click", event => {
    const li = event.target.closest("li")
    if (li) pick(li.dataset.model, false)
    search.focus()
})

const confirm = () => { if (!play.disabled) ugc.send({ type: "play", model: worn }) }
const leave = () => { if (!cancel.hidden) { clearTimeout(timer); ugc.send({ type: "cancel" }) } }
play.addEventListener("click", confirm)
for (const [id, step] of [["previous", -1], ["next", 1]]) {
    $(id).addEventListener("click", () => { changeOutfit(step); search.focus() })
}
cancel.addEventListener("click", leave)

let escaping = false
window.addEventListener("keydown", event => {
    // An input method's own keys choose and cancel what it is composing.
    if (panel.hidden || event.isComposing || event.keyCode === 229) return
    const outfitStep = { ArrowRight: 1, ArrowLeft: -1 }[event.key]
    const step = { ArrowDown: 1, ArrowUp: -1, PageDown: 10, PageUp: -10 }[event.key]
    if (outfitStep) {
        changeOutfit(outfitStep)
    } else if (step && shownList.length) {
        const at = shownList.indexOf(picked)
        const to = at < 0 ? 0 : Math.min(shownList.length - 1, Math.max(0, at + step))
        pick(shownList[to])
    } else if (event.key === "Enter") {
        // A name typed in full is tried first, then played.
        if (settled()) confirm()
        else if (shownList.length && !shownList.includes(picked)) pick(shownList[0])
    } else if (event.key === "Escape") {
        escaping = true
    } else {
        return
    }
    event.preventDefault()
})
// On the way up: the game gets the keyboard back, and would take an Escape
// still held down as its own and pause.
window.addEventListener("keyup", event => {
    if (event.key !== "Escape" || !escaping) return
    escaping = false
    if (!panel.hidden) leave()
})

// Turning and zooming, at most one message a frame.
let turn = { angle: 0, zoom: 1 }, queued = false
function look(angle, zoom) {
    turn.angle += angle
    turn.zoom *= zoom
    if (queued) return
    queued = true
    requestAnimationFrame(() => {
        ugc.send({ type: "turn", ...turn })
        turn = { angle: 0, zoom: 1 }
        queued = false
    })
}
stage.addEventListener("pointerdown", event => { stage.setPointerCapture(event.pointerId); event.preventDefault() })
stage.addEventListener("pointermove", event => { if (event.buttons & 1) look(event.movementX * 0.01, 1) })
stage.addEventListener("wheel", event => look(0, event.deltaY > 0 ? 1.1 : 0.9), { passive: true })

// What the player has on now.
function wears(model, message) {
    worn = model
    wornOutfit = message.outfit ?? null
    // An empty list comes from Lua as an object.
    outfits = Array.isArray(message.outfits) ? message.outfits : []
}

ugc.onMessage(message => {
    switch (message.type) {
        case "cover":
            cover.hidden = !message.on
            break
        case "choose":
            wears(message.current ?? null, message)
            picked = worn
            pickedOutfit = null
            search.value = ""
            cancel.hidden = !worn
            say("")
            render()
            refresh()
            panel.hidden = stage.hidden = false
            list.querySelector(".on")?.scrollIntoView({ block: "center" })
            search.focus()
            break
        case "shown":
            wears(message.model, message)
            if (settled()) say("")
            refresh()
            break
        case "failed":
            if (message.model === picked && (message.outfit ?? null) === pickedOutfit) {
                say(`That ${pickedOutfit === null ? "model" : "outfit"} can't be used.`, true)
            }
            console.warn(`${message.model}: ${message.error}`)
            break
        case "hide":
            clearTimeout(timer)
            panel.hidden = stage.hidden = true
            search.blur()
            break
    }
})
ugc.send({ type: "ready" })
