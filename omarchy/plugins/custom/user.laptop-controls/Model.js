.pragma library

function toList(val) {
  if (!val || typeof val === "string" || typeof val.length !== "number") return []
  var out = []
  for (var i = 0; i < val.length; i++) out.push(val[i])
  return out
}

function mergeState(base, patch) {
  var next = {}
  var k
  if (base && typeof base === "object") {
    for (k in base) next[k] = base[k]
  }
  if (patch && typeof patch === "object") {
    for (k in patch) next[k] = patch[k]
  }
  return next
}

function hostKindFromName(hostname) {
  var h = String(hostname || "").trim().toLowerCase()
  return h.indexOf("laptop") !== -1 ? "laptop" : "desktop"
}

function parseConfig(raw, hiddenSections, hostKind) {
  var hidden = {}
  var hiddenList = toList(hiddenSections)
  for (var h = 0; h < hiddenList.length; h++) {
    hidden[String(hiddenList[h])] = true
  }

  var parsed
  try {
    parsed = JSON.parse(String(raw || ""))
  } catch (e) {
    return {
      ok: false,
      error: String(e),
      title: "Laptop Controls",
      sections: [],
      allSections: []
    }
  }

  if (!parsed || typeof parsed !== "object") {
    return {
      ok: false,
      error: "controls.json must be a JSON object",
      title: "Laptop Controls",
      sections: [],
      allSections: []
    }
  }

  var rawSections = toList(parsed.sections)
  var sections = []
  var allSections = []

  for (var i = 0; i < rawSections.length; i++) {
    var sec = rawSections[i]
    if (!sec || typeof sec !== "object") continue
    var secId = String(sec.id || "").trim()
    if (!secId) continue

    var secTitle = String(sec.title || secId.toUpperCase())
    var secEnabled = sec.enabled !== false
    var secOnlyHost = sec.onlyHost ? String(sec.onlyHost).toLowerCase() : ""

    if (!secOnlyHost || !hostKind || secOnlyHost === hostKind) {
      allSections.push({
        id: secId,
        title: secTitle,
        enabled: secEnabled
      })
    }

    if (!secEnabled || hidden[secId]) continue
    if (secOnlyHost && hostKind && secOnlyHost !== hostKind) continue

    var secType = String(sec.type || "pills")
    var copy = {
      id: secId,
      title: secTitle,
      type: secType,
      confirm: !!sec.confirm,
      onlyHost: secOnlyHost,
      getCmd: String(sec.getCmd || ""),
      setCmd: String(sec.setCmd || ""),
      fallback: sec.fallback !== undefined ? String(sec.fallback) : "N/A",
      options: [],
      items: [],
      extraToggle: null
    }

    if (secType === "pills") {
      var rawOpts = toList(sec.options)
      for (var o = 0; o < rawOpts.length; o++) {
        var opt = rawOpts[o]
        if (!opt || typeof opt !== "object" || opt.enabled === false) continue
        copy.options.push({
          value: String(opt.value !== undefined ? opt.value : ""),
          label: String(opt.label !== undefined ? opt.label : opt.value)
        })
      }
      if (copy.options.length === 0) continue

      if (sec.extraToggle && typeof sec.extraToggle === "object" && sec.extraToggle.enabled !== false) {
        var et = sec.extraToggle
        var etOnlyHost = et.onlyHost ? String(et.onlyHost).toLowerCase() : ""
        if (!etOnlyHost || !hostKind || etOnlyHost === hostKind) {
          var etId = String(et.id || (secId + "_extra"))
          copy.extraToggle = {
            id: etId,
            label: String(et.label || etId),
            iconOn: String(et.iconOn || "󰄬"),
            iconOff: String(et.iconOff || "󰅖"),
            tooltip: String(et.tooltip || ""),
            getCmd: String(et.getCmd || ""),
            toggleCmd: String(et.toggleCmd || ""),
            noOptimistic: !!et.noOptimistic
          }
        }
      }
    } else if (secType === "toggles" || secType === "actions") {
      var rawItems = toList(sec.items)
      for (var j = 0; j < rawItems.length; j++) {
        var item = rawItems[j]
        if (!item || typeof item !== "object" || item.enabled === false) continue
        var itemOnlyHost = item.onlyHost ? String(item.onlyHost).toLowerCase() : ""
        if (itemOnlyHost && hostKind && itemOnlyHost !== hostKind) continue
        var itemId = String(item.id || ("item_" + j))
        copy.items.push({
          id: itemId,
          label: String(item.label || itemId),
          icon: String(item.icon || ""),
          iconOn: String(item.iconOn || "󰄬"),
          iconOff: String(item.iconOff || "󰅖"),
          getCmd: String(item.getCmd || ""),
          toggleCmd: String(item.toggleCmd || ""),
          cmd: String(item.cmd || ""),
          closeOnRun: !!item.closeOnRun
        })
      }
      if (copy.items.length === 0) continue
    }

    sections.push(copy)
  }

  return {
    ok: true,
    error: "",
    title: String(parsed.title || "Laptop Controls"),
    sections: sections,
    allSections: allSections
  }
}

function shellQuote(val) {
  return "'" + String(val === undefined || val === null ? "" : val).replace(/'/g, "'\\''") + "'"
}

function formatCommand(template, value) {
  return String(template || "").replace(/\{value\}/g, shellQuote(value))
}

function buildPollCommand(sections) {
  var lines = ["export PATH=\"$HOME/.local/bin:$PATH\""]
  var secList = toList(sections)

  for (var i = 0; i < secList.length; i++) {
    var sec = secList[i]
    if (!sec) continue
    if (sec.type === "pills") {
      if (sec.getCmd) {
        lines.push("val=$(" + sec.getCmd + " 2>/dev/null | head -n1 | tr -d '\\r')")
        lines.push("printf '__LC__%s=%s\\n' " + shellQuote(sec.id) + " \"$val\"")
      }
      if (sec.extraToggle && sec.extraToggle.getCmd) {
        lines.push("val=$(" + sec.extraToggle.getCmd + " 2>/dev/null | head -n1 | tr -d '\\r')")
        lines.push("printf '__LC__%s=%s\\n' " + shellQuote(sec.extraToggle.id) + " \"$val\"")
      }
    } else if (sec.type === "toggles") {
      var items = toList(sec.items)
      for (var j = 0; j < items.length; j++) {
        var item = items[j]
        if (!item || !item.getCmd) continue
        lines.push("val=$(" + item.getCmd + " 2>/dev/null | head -n1 | tr -d '\\r')")
        lines.push("printf '__LC__%s=%s\\n' " + shellQuote(item.id) + " \"$val\"")
      }
    }
  }

  return lines.join("\n")
}

function parsePollOutput(raw) {
  var result = {}
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i]
    if (line.indexOf("__LC__") !== 0) continue
    var rest = line.slice(6)
    var eq = rest.indexOf("=")
    if (eq <= 0) continue
    var key = rest.slice(0, eq).trim()
    var val = rest.slice(eq + 1).trim()
    result[key] = val
  }
  return result
}

function sectionChoices(section) {
  if (!section) return []
  if (section.type === "pills") {
    var list = toList(section.options)
    if (section.extraToggle) {
      var et = section.extraToggle
      list.push({
        _isExtraToggle: true,
        id: et.id,
        label: et.label,
        iconOn: et.iconOn,
        iconOff: et.iconOff,
        tooltip: et.tooltip,
        toggleCmd: et.toggleCmd,
        noOptimistic: !!et.noOptimistic
      })
    }
    return list
  }
  if (section.type === "toggles" || section.type === "actions") return toList(section.items)
  return []
}

function displayValue(section, stateMap) {
  if (!section) return ""
  var map = stateMap || {}
  var raw = map[section.id]
  var val = raw !== undefined && raw !== null && String(raw) !== "" ? String(raw) : String(section.fallback || "N/A")
  if (section.type === "pills") {
    var opts = toList(section.options)
    for (var i = 0; i < opts.length; i++) {
      if (opts[i].value === val) return opts[i].label
    }
  }
  return val
}
