// Real Node.js unit & DOM-simulation tests for bridge360.js, ihbar_112.js, universal_ebelediye.js, and ulakbel.js
// Run with: node --test test/adapters/js_adapters_test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const guide = require("../../assets/adapters/form_guide.js");
const besiktas = require("../../assets/adapters/bridge360.js");
const ihbar112 = require("../../assets/adapters/ihbar_112.js");
const universal = require("../../assets/adapters/universal_ebelediye.js");
const ulakbel = require("../../assets/adapters/ulakbel.js");
const esenler = require("../../assets/adapters/esenler_omis.js");
const cimer = require("../../assets/adapters/cimer_guided.js");
const edevletEbel = require("../../assets/adapters/edevlet_ebelediye.js");

test("bridge360 v2 checks multiple kvkk checkboxes, fills form.address, and records smsOtp as manual", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const makeInput = (tag = "INPUT") => ({
    tagName: tag,
    value: "",
    offsetParent: {},
    focus() {},
    dispatchEvent() {},
    scrollIntoView() {},
  });
  const kvkk1 = { checked: false, click() { this.checked = true; } };
  const kvkk2 = { checked: false, click() { this.checked = true; } };
  const extraAddressEl = makeInput("TEXTAREA");
  const descEl = makeInput("TEXTAREA");
  const tcEl = makeInput("INPUT");
  const nameEl = makeInput("INPUT");
  const phoneEl = makeInput("INPUT");
  const radioEl = { click() {} };
  const makeSelect = (val) => ({
    options: [{ textContent: val, value: val }],
    value: "",
    dispatchEvent() {},
    parentElement: {},
  });
  const daySel = makeSelect("15");
  const monthSel = makeSelect("Mart");
  const yearSel = makeSelect("1992");

  globalThis.document = {
    getElementById(id) {
      if (id === "isKvkk") return kvkk1;
      return null;
    },
    querySelector(sel) {
      if (sel.includes('textarea[ng-model="form.content"]')) return descEl;
      if (sel.includes("birthdateDay")) return daySel;
      if (sel.includes("birthdateMonth")) return monthSel;
      if (sel.includes("birthdateYear")) return yearSel;
      return null;
    },
    querySelectorAll(sel) {
      if (sel === "span, label") {
        return [{ textContent: "ŞİKAYET", querySelector: () => radioEl }];
      }
      if (sel.includes('identityNumber')) return [tcEl];
      if (sel.includes('form.title')) return [nameEl];
      if (sel.includes('aphel-phonebox')) return [phoneEl];
      if (sel.includes('form.address')) return [extraAddressEl];
      if (sel.includes('kvkk.isKvkk')) return [kvkk1, kvkk2];
      return [];
    },
    createElement() {
      return { className: "", textContent: "", style: {}, remove() {} };
    },
  };

  const raw = await besiktas.runAutofill({
    portalName: "Şişli Belediyesi",
    isV2: true,
    requiresSmsOtp: true,
    contentType: "ŞİKAYET",
    identityNumber: "10000000146",
    birthDay: "15",
    birthMonth: "Mart",
    birthYear: "1992",
    fullName: "Deniz Yılmaz",
    phone: "5321234567",
    neighborhood: "",
    fixedKeys: { neighborhood: true },
    extraAddress: "Metro çıkışı yanı",
    description: "Kaldırım işgali şikayet metni.",
    autoCheckConsents: true,
    photoCount: 0,
  });
  const parsed = JSON.parse(raw);
  assert.equal(parsed.ok, true);
  // S-33: Without a prior per-portal approval hash, KVKK boxes stay unchecked (manual).
  assert.equal(kvkk1.checked, false);
  assert.equal(kvkk2.checked, false);
  assert.equal(parsed.fields.find((f) => f.key === "kvkk").status, "manual");
  assert.equal(extraAddressEl.value, "Metro çıkışı yanı");
  const smsField = parsed.fields.find((f) => f.key === "smsOtp");
  assert.ok(smsField);
  assert.equal(smsField.status, "manual");
  assert.equal(smsField.mandatory, true);
});

test("besiktas normAscii matches Turkish & ASCII variants (ŞİKAYET == SIKAYET, NİSBETİYE == NISBETIYE)", () => {
  assert.equal(besiktas.normAscii("Şikayet"), besiktas.normAscii("SIKAYET"));
  assert.equal(besiktas.normAscii("ŞİKAYET"), "SIKAYET");
  assert.equal(besiktas.normAscii("İçerik"), "ICERIK");
  assert.equal(besiktas.normAscii("NİSBETİYE"), "NISBETIYE");
  assert.equal(besiktas.normAscii("Nisbetiye"), "NISBETIYE");
  assert.equal(besiktas.normAscii("NİSBETİYE".toLowerCase()), "NISBETIYE");
});

test("besiktas selectUiSelect selects NİSBETİYE without corrupting Turkish İ in search input", async () => {
  let clickedRow = null;
  let searchTyped = false;
  const rows = [
    { textContent: "ABBASAĞA", click() { clickedRow = "ABBASAĞA"; } },
    { textContent: "NİSBETİYE", click() { clickedRow = "NİSBETİYE"; } },
    { textContent: "CİHANNÜMA", click() { clickedRow = "CİHANNÜMA"; } },
  ];
  let opened = false;
  const toggle = {
    dispatchEvent() {},
    click() { opened = true; },
  };
  const searchInput = {
    focus() {},
    dispatchEvent() {},
    set value(_) { searchTyped = true; },
  };
  const wrap = {
    querySelector(sel) {
      if (sel.includes("ui-select-toggle")) return toggle;
      if (sel.includes("search")) return searchInput;
      return null;
    },
    querySelectorAll(sel) {
      if (sel.includes("ui-select-choices-row") && opened) return rows;
      return [];
    },
  };
  globalThis.MouseEvent = class MouseEvent { constructor(t) { this.type = t; } };
  globalThis.document = {
    querySelector(sel) {
      if (sel === 'div[ng-model="form.districtId"]') return wrap;
      return null;
    },
    querySelectorAll() { return []; },
  };

  const res = await besiktas.selectUiSelect("form.districtId", "NİSBETİYE", false);
  assert.equal(res.status, "filled");
  assert.equal(clickedRow, "NİSBETİYE");
  assert.equal(searchTyped, false);
});

test("besiktas selectUiSelect does NOT double-count nested row + row-inner for NİSBETİYE and BÜYÜKDERE CADDESİ", async () => {
  let clicked = null;
  const innerRows = [
    { textContent: "BÜYÜKDERE CADDESİ", click() { clicked = "BÜYÜKDERE CADDESİ"; } },
    { textContent: "BÜYÜKDERE CADDESİ", click() { clicked = "DUPLICATE"; } }, // duplicate text must dedupe!
    { textContent: "BAĞDAT CADDESİ", click() { clicked = "BAĞDAT CADDESİ"; } },
  ];
  const outerRows = [
    { textContent: "BÜYÜKDERE CADDESİ", click() { clicked = "OUTER"; } },
    { textContent: "BAĞDAT CADDESİ", click() { clicked = "OUTER2"; } },
  ];
  let opened = false;
  const wrap = {
    querySelector(sel) {
      if (sel.includes("ui-select-toggle")) {
        return { dispatchEvent() {}, click() { opened = true; } };
      }
      return null;
    },
    querySelectorAll(sel) {
      if (!opened) return [];
      if (sel === ".ui-select-choices-row-inner") return innerRows;
      if (sel === ".ui-select-choices-row") return outerRows;
      return [...outerRows, ...innerRows];
    },
  };
  globalThis.MouseEvent = class MouseEvent { constructor(t) { this.type = t; } };
  globalThis.document = {
    querySelector(sel) {
      if (sel === 'div[ng-model="form.streetId"]') return wrap;
      return null;
    },
    querySelectorAll() { return []; },
  };

  const res = await besiktas.selectUiSelect("form.streetId", "büyükdere cd", true);
  assert.equal(res.status, "filled");
  assert.equal(res.detail, "BÜYÜKDERE CADDESİ");
  assert.equal(clicked, "BÜYÜKDERE CADDESİ");
});

test("ihbar112 normAscii matches EMNİYET == EMNIYET", () => {
  assert.equal(ihbar112.normAscii("Emniyet"), ihbar112.normAscii("EMNIYET"));
  assert.equal(ihbar112.normAscii("EMNİYET"), "EMNIYET");
});

test("an address is chosen by itself only when the site has the same name", () => {
  const streets = ["BÜYÜKDERE SOKAK", "BÜYÜKDERE CADDESİ", "ÇINARMEYDANI SOKAK", "MEYDAN SOKAK", "ÇAM SOKAK"];
  const street = (wanted) => guide.matchAddress(wanted, streets, true);
  assert.equal(street("büyükdere cd").text, "BÜYÜKDERE CADDESİ");
  assert.equal(street("Meydan Sk.").text, "MEYDAN SOKAK");

  // Only the spaces differ: the same name, also without any list.
  assert.equal(street("Çınar Meydanı Sk").text, "ÇINARMEYDANI SOKAK");
  // The kind of street is missing or different: the user decides.
  assert.deepEqual(new Set(street("büyükdere").choices), new Set(["BÜYÜKDERE SOKAK", "BÜYÜKDERE CADDESİ"]));
  assert.equal(street("Büyükdere Bulvarı").status, "close");
  // One letter off.
  assert.deepEqual(street("Büyükdre Caddesi").choices[0], "BÜYÜKDERE CADDESİ");
  assert.deepEqual(street("Zzyx Sokak"), { status: "missing", choices: [] });

  const place = (wanted) => guide.matchAddress(wanted, ["BEBEK", "SİNAN PAŞA", "NİSBETİYE"], false);
  assert.equal(place("Nisbetiye Mah.").text, "NİSBETİYE");
  assert.equal(place("Sinanpaşa").text, "SİNAN PAŞA");
  assert.deepEqual(place("Nisbetiye Yeni").choices, ["NİSBETİYE"]);

  // An approved name is taken as it is, even next to its twin.
  const twins = guide.matchAddress("BÜYÜKDERE SK", ["BÜYÜKDERE SOKAK", "BÜYÜKDERE SK"], true);
  assert.equal(twins.text, "BÜYÜKDERE SK");
});

test("numbers keep their borders: 16/1 and 161 are two streets", () => {
  assert.equal(guide.matchAddress("161 Sokak", ["16/1 SOKAK", "161. SOKAK"], true).text, "161. SOKAK");
  assert.equal(guide.matchAddress("16/1 Sokak", ["161 SOKAK"], true).status, "close");
});

test("known names and short forms are not asked about", () => {
  const known = {
    abbreviations: { DR: "DOKTOR" },
    same: [{ name: "Büyükdere", official: "BÜYÜKDERE CADDESİ" }],
  };
  guide.useNames(known);
  const street = (wanted, list) => guide.matchAddress(wanted, list, true);
  assert.equal(street("Doktor Ali Bey Sk", ["DR. ALİ BEY SOKAK", "ALİ BEY SOKAK"]).text, "DR. ALİ BEY SOKAK");
  assert.equal(street("BÜYÜKDERE", ["BÜYÜKDERE SOKAK", "BÜYÜKDERE CADDESİ"]).text, "BÜYÜKDERE CADDESİ");
  // The name itself is stronger than another way of writing it.
  assert.equal(street("Yeni Mahalle Cd", ["YENİMAHALLE CADDESİ", "YENİ MAHALLE CADDESİ"]).text, "YENİ MAHALLE CADDESİ");
  guide.useNames(null);
  assert.equal(street("BÜYÜKDERE", ["BÜYÜKDERE SOKAK", "BÜYÜKDERE CADDESİ"]).status, "close");
});

test("a street is a type word at the end; the same words in front are its name", () => {
  // Kept in step with test/core/geo_utils_test.dart.
  assert.deepEqual(guide.parseStreetCanonical("Çınar Meydanı Sk"), { core: "CINAR MEYDANI", type: "SOKAK" });
  assert.deepEqual(guide.parseStreetCanonical("Haraççı Yolu Çıkmazı"), { core: "HARACCI YOLU", type: "CIKMAZI" });
  assert.deepEqual(guide.parseStreetCanonical("Meydan"), { core: "MEYDANI", type: null });
});

/** Collects the street lists that a form script gives to the app. */
function listenForStreets() {
  const lists = [];
  globalThis.SikayetBridge = {
    postMessage(m) {
      const message = JSON.parse(m);
      if (message.type === "streetList") lists.push(message);
    },
  };
  return lists;
}

// Small page with only what the Bridge 360 form needs, for the steps after a problem.
function makeBridgePage(lists) {
  const pills = [];
  const make = (props = {}) => ({
    tagName: "DIV",
    style: {},
    dataset: {},
    attrs: {},
    offsetParent: {},
    scrolls: 0,
    previousElementSibling: null,
    parentNode: {
      insertBefore(pill, before) {
        pills.push(pill);
        pill.before = before;
        before.previousElementSibling = pill;
      },
    },
    setAttribute(k, v) { this.attrs[k] = v; },
    removeAttribute(k) { delete this.attrs[k]; },
    scrollIntoView() { this.scrolls++; },
    focus() {},
    click() {},
    dispatchEvent() {},
    querySelector: () => null,
    querySelectorAll: () => [],
    ...props,
  });
  const input = (tag = "INPUT") => make({ tagName: tag, value: "" });
  const page = {
    pills,
    clicks: [],
    approved: [],
    selected: {},
    isOpen: {},
    tc: input(),
    name: input(),
    phone: input(),
    description: input("TEXTAREA"),
    wraps: {},
    choose(key, text) {
      page.clicks.push(text);
      page.selected[key] = text;
    },
  };
  for (const key of Object.keys(lists)) {
    page.selected[key] = "";
    page.wraps[key] = make({
      querySelector(sel) {
        if (sel === ".ui-select-toggle") return make({ click() { page.isOpen[key] = true; } });
        if (sel.includes("ui-select-match")) return { textContent: page.selected[key] };
        return null;
      },
      querySelectorAll: (sel) =>
        sel === ".ui-select-choices-row-inner" && page.isOpen[key]
          ? lists[key].map((t) => ({ textContent: t, click: () => page.choose(key, t) }))
          : [],
    });
  }
  const birth = (text) => ({
    tagName: "SELECT",
    value: "",
    options: [{ textContent: text, value: text }],
    dispatchEvent() {},
    parentElement: make(),
  });
  const selects = { birthdateDay: birth("15"), birthdateMonth: birth("Mart"), birthdateYear: birth("1992") };
  const radio = { checked: false, click() { this.checked = true; } };
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  globalThis.MouseEvent = class MouseEvent { constructor(t) { this.type = t; } };
  globalThis.document = {
    getElementById: () => null,
    querySelector(sel) {
      if (sel.includes("form.content")) return page.description;
      for (const [k, el] of Object.entries(selects)) if (sel.includes(k)) return el;
      for (const [k, el] of Object.entries(page.wraps)) if (sel.includes(k)) return el;
      return null;
    },
    querySelectorAll(sel) {
      if (sel === ".sikayet-guide-pill") {
        return [...pills];
      }
      if (sel === "span, label") return [{ textContent: "ŞİKAYET", querySelector: () => radio }];
      if (sel.includes("identityNumber")) return [page.tc];
      if (sel.includes("form.title")) return [page.name];
      if (sel.includes("aphel-phonebox")) return [page.phone];
      return [];
    },
    createElement: () => ({
      style: {},
      className: "",
      classList: { contains(c) { return c === "sikayet-guide-pill"; } },
      remove() {
        if (pills.includes(this)) pills.splice(pills.indexOf(this), 1);
        if (this.before?.previousElementSibling === this) this.before.previousElementSibling = null;
      },
      buttons: [],
      appendChild(b) { this.buttons.push(b); },
      addEventListener(_, fn) { this.tap = (isTrusted = true) => fn({ isTrusted, preventDefault() {}, stopPropagation() {} }); },
    }),
  };
  page.next = () => new Promise((resolve) => {
    globalThis.SikayetBridge = {
      postMessage(m) {
        const message = JSON.parse(m);
        if (message.type === "addressAlias") page.approved.push(message);
        else if (message.type === "streetList") return;
        else resolve(message);
      },
    };
  });
  return page;
}

const bridgePayload = {
  portalName: "Beşiktaş Belediyesi",
  contentType: "ŞİKAYET",
  identityNumber: "10000000146",
  birthDay: "15",
  birthMonth: "Mart",
  birthYear: "1992",
  fullName: "Deniz Yılmaz",
  phone: "5321234567",
  neighborhood: "NİSBETİYE",
  street: "ÇINAR MEYDANI SOKAK",
  description: "Kaldırım işgali açıklaması.",
  photoCount: 0,
};
const bridgeLists = {
  "form.districtId": ["BEBEK", "NİSBETİYE"],
  "form.streetId": ["BÜYÜKDERE CADDESİ", "ÇINARMEYDAN SOKAK"],
};

test("bridge360 asks about a similar street and goes on with the approved one", async () => {
  const page = makeBridgePage(bridgeLists);
  const first = JSON.parse(await besiktas.runAutofill(bridgePayload));
  assert.equal(first.fields.find((f) => f.key === "street").status, "ambiguous");
  assert.deepEqual(page.clicks, ["NİSBETİYE"]); // nothing similar is chosen silently
  assert.equal(page.pills.length, 1);
  assert.equal(page.pills[0].before, page.wraps["form.streetId"]);
  assert.match(page.pills[0].textContent, /"ÇINAR MEYDANI SOKAK" bu sitenin listesinde yok/);
  assert.match(page.pills[0].textContent, /Alttaki alternatif doğru mu\?/);
  assert.deepEqual(
    page.pills[0].buttons.map((b) => b.textContent),
    ["Evet, ÇINARMEYDAN SOKAK", "Hayır, listeden kendim seçeceğim", "Boş bırak ve devam et"]
  );
  // A plain button inside the official form would send it.
  assert.ok(page.pills[0].buttons.every((b) => b.type === "button"));

  const next = page.next();
  page.pills[0].buttons[0].tap();
  const second = await next;
  assert.deepEqual(page.clicks, ["NİSBETİYE", "ÇINARMEYDAN SOKAK"]);
  assert.equal(second.ok, true);
  assert.equal(second.fields.find((f) => f.key === "street").status, "filled");
  assert.equal(page.pills.length, 0);
  assert.deepEqual(page.approved, [
    { type: "addressAlias", level: "street", name: "ÇINAR MEYDANI SOKAK", official: "ÇINARMEYDAN SOKAK" },
  ]);

  // The next complaint brings the approved name with it: no question.
  const again = makeBridgePage(bridgeLists);
  const { name, official } = page.approved[0];
  const report = JSON.parse(
    await besiktas.runAutofill({ ...bridgePayload, addressNames: { same: [{ name, official }] } })
  );
  assert.equal(report.ok, true);
  assert.equal(again.pills.length, 0);
  assert.deepEqual(again.clicks, ["NİSBETİYE", "ÇINARMEYDAN SOKAK"]);
});

test("bridge360 tells the app the streets of the chosen neighbourhood, and only those", async () => {
  makeBridgePage(bridgeLists);
  const lists = listenForStreets();
  await besiktas.runAutofill({ ...bridgePayload, street: "Büyükdere Cd" });
  assert.deepEqual(lists, [
    {
      type: "streetList",
      district: "",
      neighborhood: "NİSBETİYE",
      streets: bridgeLists["form.streetId"],
      isWhole: true,
    },
  ]);

  // The page still had another neighbourhood: its old streets may be showing.
  const changed = makeBridgePage(bridgeLists);
  changed.selected["form.districtId"] = "BEBEK";
  const none = listenForStreets();
  await besiktas.runAutofill({ ...bridgePayload, street: "Büyükdere Cd" });
  assert.deepEqual(changed.clicks, ["NİSBETİYE", "BÜYÜKDERE CADDESİ"]);
  assert.deepEqual(none, []);

  // Text that asks for a choice is no neighbourhood.
  const empty = makeBridgePage(bridgeLists);
  empty.selected["form.districtId"] = "Mahalle Seçiniz";
  const some = listenForStreets();
  await besiktas.runAutofill({ ...bridgePayload, street: "Büyükdere Cd" });
  assert.equal(some.length, 1);
  delete globalThis.SikayetBridge;
});

test("only a real tap is remembered, and the question itself is scrolled into view", async () => {
  const page = makeBridgePage(bridgeLists);
  await besiktas.runAutofill(bridgePayload);
  const pill = page.pills[0];
  let scrolledTo = null;
  pill.scrollIntoView = (options) => { scrolledTo = options.block; };
  pill.offsetHeight = 200;
  globalThis.innerHeight = 600;
  const fieldScrolls = page.wraps["form.streetId"].scrolls;
  globalThis.__sikayetFocusField();
  assert.equal(scrolledTo, "center");
  assert.equal(page.wraps["form.streetId"].scrolls, fieldScrolls);
  // Higher than the screen: its first line has to be the visible one.
  pill.offsetHeight = 500;
  globalThis.__sikayetFocusField();
  assert.equal(scrolledTo, "start");

  const next = page.next();
  pill.buttons[0].tap(false);
  await next;
  assert.deepEqual(page.approved, []);
});

test("bridge360 fills the rest once the user has corrected what stopped it", async () => {
  const page = makeBridgePage(bridgeLists);
  const first = JSON.parse(
    await besiktas.runAutofill({ ...bridgePayload, neighborhood: "BİLİNMEYEN", street: "Büyükdere Cd" })
  );
  assert.equal(first.ok, false);
  assert.equal(page.pills.length, 1);
  assert.equal(page.pills[0].before, page.wraps["form.districtId"]);

  const next = page.next();
  page.choose("form.districtId", "NİSBETİYE"); // by hand, in the official list
  const second = await next;
  assert.deepEqual(page.clicks, ["NİSBETİYE", "BÜYÜKDERE CADDESİ"]);
  assert.equal(second.ok, true);
});

test("bridge360 leads through several problems and keeps what the user typed", async () => {
  const page = makeBridgePage(bridgeLists);
  await besiktas.runAutofill({ ...bridgePayload, phone: "" });
  assert.equal(page.pills.length, 1);
  assert.equal(page.pills[0].before, page.phone);

  const next = page.next();
  page.phone.value = "5320000000";
  await next;
  assert.equal(page.phone.value, "5320000000");
  assert.equal(page.pills.length, 1);
  assert.equal(page.pills[0].before, page.wraps["form.streetId"]);

  // An optional field may stay empty.
  const last = page.next();
  page.pills[0].buttons.at(-1).tap();
  const report = await last;
  assert.equal(report.ok, true);
  assert.equal(report.fields.find((f) => f.key === "street").status, "skipped");
  assert.deepEqual(page.clicks, ["NİSBETİYE"]);
});

test("ihbar112 v1.1.39 detects Step 2 and validates min 50-char description", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const descEl = {
    tagName: "TEXTAREA",
    value: "",
    focus() {},
    dispatchEvent() {},
    scrollIntoView() {},
  };
  globalThis.location = { pathname: "/ihbar-olustur/olay-vaka-detayi" };
  globalThis.document = {
    getElementById(id) {
      return id === "description" ? descEl : null;
    },
    querySelector(sel) {
      return sel.includes("textarea") ? descEl : null;
    },
    querySelectorAll() {
      return [];
    },
  };

  const validText = "Beşiktaş Nisbetiye Büyükdere Caddesi üzerinde kaldırıma park eden araç yaya geçişini engellemektedir.";
  const raw = await ihbar112.runAutofill({ description: validText, photoCount: 0 });
  ihbar112.stopStepWatcher();
  const parsed = JSON.parse(raw);
  assert.equal(parsed.step, "step2");
  assert.equal(parsed.ok, true);
  assert.equal(descEl.value, validText);

  const shortRaw = await ihbar112.runAutofill({ description: "Kısa metin", photoCount: 0 });
  ihbar112.stopStepWatcher();
  const shortParsed = JSON.parse(shortRaw);
  assert.equal(shortParsed.ok, false);

  const longRaw = await ihbar112.runAutofill({ description: "A".repeat(3001), photoCount: 0 });
  ihbar112.stopStepWatcher();
  const longParsed = JSON.parse(longRaw);
  assert.equal(longParsed.ok, false);
});

test("ihbar112 v1.1.39 Step 1 verifies all 5 mandatory fields and AntD selection stickiness", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  globalThis.MouseEvent = class MouseEvent { constructor(t) { this.type = t; } };

  const makeSelect = (id, optionTexts, stickSelection = true) => {
    let selectedTitle = "";
    const selectionItem = {
      getAttribute() { return selectedTitle; },
      get textContent() { return selectedTitle; },
    };
    const selectorEl = {
      querySelector(sel) {
        return sel === ".ant-select-selection-item" ? selectionItem : null;
      },
    };
    const container = {
      classList: { contains: () => false },
      style: {},
      dispatchEvent() {},
      click() {},
      setAttribute() {},
      removeAttribute() {},
      querySelector(sel) {
        if (sel === ".ant-select-selector") return selectorEl;
        if (sel === ".ant-select-selection-item") return selectionItem;
        return null;
      },
    };
    const input = {
      id,
      tagName: "INPUT",
      value: "",
      disabled: false,
      focus() {},
      click() { activeOptions = options; },
      dispatchEvent() {},
      closest(sel) { return sel === ".ant-select" ? container : null; },
    };
    const options = optionTexts.map((txt) => ({
      textContent: txt,
      getAttribute(a) { return a === "title" ? txt : null; },
      dispatchEvent() {},
      click() { if (stickSelection) selectedTitle = txt; },
    }));
    return { input, container, options };
  };

  let activeOptions = [];
  const city = makeSelect("cityDropdown", ["İSTANBUL"], true);
  const dist = makeSelect("districtDropdown", ["BEŞİKTAŞ"], true);
  const mah = makeSelect("neighboorhoodDropdown", ["NİSBETİYE"], true);
  const street = makeSelect("streetDropdown", ["BÜYÜKDERE CADDESİ"], true);

  const radio = { checked: false, disabled: false, click() { this.checked = true; } };
  const emniyetCard = {
    textContent: "Emniyet",
    querySelector(sel) { return sel.includes("radio") ? radio : null; },
    click() { radio.checked = true; },
  };
  const radioGroup = {
    style: {},
    setAttribute() {},
    removeAttribute() {},
    querySelectorAll() { return [emniyetCard]; },
  };

  const byId = {
    cityDropdown: city.input,
    districtDropdown: dist.input,
    neighboorhoodDropdown: mah.input,
    streetDropdown: street.input,
  };
  globalThis.location = { pathname: "/ihbar-olustur/olay-vaka-konumu", hostname: "ihbar.ng112.gov.tr" };
  globalThis.document = {
    getElementById(id) { return byId[id] || null; },
    querySelector(sel) {
      if (sel === '[role="radiogroup"]') return radioGroup;
      return null;
    },
    querySelectorAll(sel) {
      if (sel === ".ant-select-dropdown") {
        return [{
          classList: { contains: () => false },
          offsetParent: {},
          querySelectorAll(s) { return s === ".ant-select-item-option" ? activeOptions : []; },
        }];
      }
      return [];
    },
  };

  const lists = listenForStreets();
  // All 5 mandatory fields valid -> ok: true
  const okRaw = await ihbar112.runAutofill({
    city: "İSTANBUL",
    district: "BEŞİKTAŞ",
    neighborhood: "NİSBETİYE",
    street: "Büyükdere Cd",
    securityUnit: "EMNİYET",
  });
  ihbar112.stopStepWatcher();
  const okParsed = JSON.parse(okRaw);
  assert.equal(okParsed.step, "step1");
  assert.equal(okParsed.ok, true);
  // The list shows only what was searched for, so it is never the whole one.
  assert.deepEqual(lists, [
    {
      type: "streetList",
      district: "BEŞİKTAŞ",
      neighborhood: "NİSBETİYE",
      streets: ["BÜYÜKDERE CADDESİ"],
      isWhole: false,
    },
  ]);
  delete globalThis.SikayetBridge;

  // Missing street -> ok: false and street recorded as missing mandatory
  const noStreetRaw = await ihbar112.runAutofill({
    city: "İSTANBUL",
    district: "BEŞİKTAŞ",
    neighborhood: "NİSBETİYE",
    street: "",
    securityUnit: "EMNİYET",
  });
  ihbar112.stopStepWatcher();
  const noStreetParsed = JSON.parse(noStreetRaw);
  assert.equal(noStreetParsed.ok, false);
  assert.equal(noStreetParsed.fields.find((f) => f.key === "street").status, "missing");

  // Selection fails to stick in AntD selector -> ok: false
  const unstickyStreet = makeSelect("streetDropdown", ["BÜYÜKDERE CADDESİ"], false);
  byId.streetDropdown = unstickyStreet.input;
  const unstickyRaw = await ihbar112.runAutofill({
    city: "İSTANBUL",
    district: "BEŞİKTAŞ",
    neighborhood: "NİSBETİYE",
    street: "Büyükdere Cd",
    securityUnit: "EMNİYET",
  });
  ihbar112.stopStepWatcher();
  assert.equal(JSON.parse(unstickyRaw).ok, false);
});

// The official page arrives as finished HTML: İl looks ready, does nothing yet
// and is replaced by a new field once the page's own code runs.
test("ihbar112 Step 1 fills İl on a page that starts late, and a second Doldur joins the running fill", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  globalThis.MouseEvent = class MouseEvent { constructor(t) { this.type = t; } };
  const byId = {};
  let clicks = 0;
  const addField = (id, optionText, isAlive) => {
    let selected = "";
    const list = {
      classList: { contains: () => false },
      querySelectorAll: () => (input.isOpen
        ? [{
            textContent: optionText,
            getAttribute: () => optionText,
            dispatchEvent() {},
            click() { clicks++; selected = optionText; },
          }]
        : []),
    };
    const content = { getAttribute: () => null, get textContent() { return selected; } };
    const container = {
      style: {},
      classList: { contains: () => false },
      dispatchEvent() {},
      click() {},
      setAttribute() {},
      removeAttribute() {},
      // Markup of the live page (Ant Design 6), read on 2026-12-28.
      querySelector(sel) {
        if (sel === ".ant-select-content-has-value") return selected ? content : null;
        return sel.split(", ").includes(".ant-select-content") ? content : null;
      },
    };
    const input = {
      id,
      tagName: "INPUT",
      value: "",
      disabled: false,
      isConnected: true,
      isOpen: false,
      focus() {},
      click() { this.isOpen = isAlive; },
      dispatchEvent() {},
      closest: () => container,
    };
    if (byId[id]) byId[id].isConnected = false;
    byId[id] = input;
    if (isAlive) byId[id + "_list"] = { closest: () => list };
  };
  addField("cityDropdown", "İSTANBUL", false);
  setTimeout(() => {
    addField("cityDropdown", "İSTANBUL", true);
    addField("districtDropdown", "BEŞİKTAŞ", true);
    addField("neighboorhoodDropdown", "NİSBETİYE", true);
    addField("streetDropdown", "BÜYÜKDERE CADDESİ", true);
  }, 6500);
  const radio = { checked: false, disabled: false, click() { this.checked = true; } };
  const card = { textContent: "Emniyet", querySelector: (sel) => (sel.includes("radio") ? radio : null) };
  globalThis.location = { pathname: "/ihbar-olustur/olay-vaka-konumu", hostname: "ihbar.ng112.gov.tr" };
  globalThis.document = {
    getElementById: (id) => byId[id] || null,
    querySelector: (sel) => (sel === '[role="radiogroup"]'
      ? { style: {}, setAttribute() {}, removeAttribute() {}, querySelectorAll: () => [card] }
      : null),
    querySelectorAll: () => [],
  };
  const payload = {
    city: "İSTANBUL",
    district: "BEŞİKTAŞ",
    neighborhood: "NİSBETİYE",
    street: "Büyükdere Cd",
    securityUnit: "EMNİYET",
  };

  const [first, second] = await Promise.all([
    ihbar112.runAutofill(payload),
    ihbar112.runAutofill(payload),
  ]);
  ihbar112.stopStepWatcher();

  const report = JSON.parse(first);
  assert.deepEqual(report.warnings, []);
  assert.equal(report.ok, true);
  assert.equal(report.fields.find((f) => f.key === "city").status, "filled");
  assert.equal(second, first);
  assert.equal(clicks, 4); // each list was chosen from once
});

test("ihbar112 v1.1.39 Step 2 verifies photo format/size and rejects AntD upload errors", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  assert.equal(ihbar112.validatePhotoFiles([{ name: "ok.jpg", type: "image/jpeg", size: 500000 }]).ok, true);
  assert.equal(ihbar112.validatePhotoFiles([{ name: "big.jpg", type: "image/jpeg", size: 20 * 1024 * 1024 }]).ok, false);
  assert.equal(ihbar112.validatePhotoFiles([{ name: "doc.pdf", type: "application/pdf", size: 1000 }]).ok, false);

  const descEl = { tagName: "TEXTAREA", value: "", focus() {}, dispatchEvent() {}, scrollIntoView() {} };
  const fileEl = {
    dataset: { sikayetUploaded: "1" },
    files: [{ name: "photo.jpg", type: "image/jpeg", size: 100000 }],
    closest() {
      return {
        style: {},
        setAttribute() {},
        removeAttribute() {},
        querySelectorAll(sel) {
          return sel === ".ant-upload-list-item-error" ? [{}] : [];
        },
      };
    },
    addEventListener() {},
  };
  globalThis.location = { pathname: "/ihbar-olustur/olay-vaka-detayi", hostname: "ihbar.ng112.gov.tr" };
  globalThis.document = {
    getElementById(id) { return id === "description" ? descEl : null; },
    querySelector(sel) {
      if (sel.includes("file")) return fileEl;
      if (sel.includes("textarea")) return descEl;
      return null;
    },
    querySelectorAll() { return []; },
  };

  const validText = "Beşiktaş Nisbetiye Büyükdere Caddesi üzerinde kaldırıma park eden araç yaya geçişini engellemektedir.";
  const raw = await ihbar112.runAutofill({
    description: validText,
    photoCount: 1,
    photosAlreadyUploaded: true,
  });
  ihbar112.stopStepWatcher();
  const parsed = JSON.parse(raw);
  const photoField = parsed.fields.find((f) => f.key === "photo");
  assert.equal(photoField.status, "missing");
  assert.equal(fileEl.dataset.sikayetUploaded, undefined);
});

test("ihbar112 v1.1.39 Step 3 fails ok:false when mandatory email or kvkk checkbox fails", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const makeInput = () => ({ tagName: "INPUT", value: "", focus() {}, dispatchEvent() {} });
  const makeCb = (works) => ({ checked: false, click() { if (works) this.checked = true; } });
  const els = {
    name: makeInput(),
    surname: makeInput(),
    identityNumber: makeInput(),
    phoneNumber: makeInput(),
    email: makeInput(),
    address: makeInput(),
    kvkk1: makeCb(true),
    kvkk2: makeCb(true),
    kvkk3: makeCb(false), // fails to check!
  };
  globalThis.location = { pathname: "/ihbar-olustur/kisisel-bilgiler", hostname: "ihbar.ng112.gov.tr" };
  globalThis.document = {
    getElementById(id) { return els[id] || null; },
    querySelector() { return null; },
    querySelectorAll() { return []; },
  };

  const raw = await ihbar112.runAutofill({
    firstName: "Deniz",
    lastName: "Yılmaz",
    identityNumber: "10000000146",
    phone: "5321234567",
    email: "not-an-email",
    personalAddress: "BEŞİKTAŞ",
    autoCheckConsents: true,
  });
  ihbar112.stopStepWatcher();
  const parsed = JSON.parse(raw);
  assert.equal(parsed.ok, false);
  assert.equal(parsed.fields.find((f) => f.key === "email").status, "missing");
  // S-33: 112 consent checkboxes remain manual until texts are verified on-device.
  assert.equal(parsed.fields.find((f) => f.key === "consents").status, "manual");
});

test("ihbar112 v1.1.39 Step 3 fills personal fields and checks kvkk1/kvkk2/kvkk3", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const makeInput = () => ({ tagName: "INPUT", value: "", focus() {}, dispatchEvent() {} });
  const makeCb = () => ({ checked: false, click() { this.checked = true; } });
  const els = {
    name: makeInput(),
    surname: makeInput(),
    identityNumber: makeInput(),
    phoneNumber: makeInput(),
    email: makeInput(),
    address: makeInput(),
    kvkk1: makeCb(),
    kvkk2: makeCb(),
    kvkk3: makeCb(),
  };
  globalThis.location = { pathname: "/ihbar-olustur/kisisel-bilgiler" };
  globalThis.document = {
    getElementById(id) {
      return els[id] || null;
    },
    querySelector() { return null; },
    querySelectorAll() { return []; },
  };

  const raw = await ihbar112.runAutofill({
    firstName: "Deniz",
    lastName: "Yılmaz",
    identityNumber: "10000000146",
    phone: "5321234567",
    email: "deniz@example.com",
    personalAddress: "Nisbetiye Büyükdere Caddesi No 12",
    autoCheckConsents: true,
  });
  ihbar112.stopStepWatcher();
  const parsed = JSON.parse(raw);
  assert.equal(parsed.step, "step3");
  assert.equal(parsed.ok, true);
  assert.equal(els.name.value, "Deniz");
  assert.equal(els.email.value, "deniz@example.com");
  // S-33: 112 consent checkboxes are left unchecked for the user to check manually.
  assert.equal(els.kvkk1.checked, false);
  assert.equal(els.kvkk2.checked, false);
  assert.equal(els.kvkk3.checked, false);
  assert.equal(parsed.fields.find((f) => f.key === "consents").status, "manual");
});

test("besiktas runAutofill returns ok:false when mandatory fields are missing", async () => {
  // Minimal DOM with textarea only (missing TC, name, phone, mahalle, radio)
  globalThis.Event = class Event {
    constructor(type) {
      this.type = type;
    }
  };
  const descEl = {
    tagName: "TEXTAREA",
    value: "",
    focus() {},
    dispatchEvent() {},
    scrollIntoView() {},
  };
  globalThis.document = {
    querySelector(sel) {
      if (sel.includes("form.content")) return descEl;
      return null;
    },
    querySelectorAll() {
      return [];
    },
    getElementById() {
      return null;
    },
  };

  const raw = await besiktas.runAutofill({
    contentType: "ŞİKAYET",
    identityNumber: "10000000146",
    fullName: "Deniz Yılmaz",
    phone: "5321234567",
    neighborhood: "ABBASAĞA",
    description: "Test açıklaması",
    autoCheckConsents: false,
  });
  const parsed = JSON.parse(raw);
  assert.equal(parsed.ok, false);
  assert.equal(descEl.value, "Test açıklaması");
  const kvkkField = parsed.fields.find((f) => f.key === "kvkk");
  assert.equal(kvkkField.status, "manual");
});

test("besiktas runAutofill does NOT re-prompt photo upload once photosAlreadyUploaded is true", async () => {
  globalThis.Event = class Event {
    constructor(type) {
      this.type = type;
    }
  };
  const descEl = {
    tagName: "TEXTAREA",
    value: "",
    focus() {},
    dispatchEvent() {},
    scrollIntoView() {},
  };
  const fileEl = {
    dataset: { sikayetUploaded: "1" },
    files: [{ name: "a.jpg" }],
  };
  globalThis.document = {
    querySelector(sel) {
      if (sel.includes("form.content")) return descEl;
      return null;
    },
    querySelectorAll() {
      return [];
    },
    getElementById(id) {
      if (id === "webTicketImage") return fileEl;
      return null;
    },
  };

  const raw = await besiktas.runAutofill({
    description: "Test",
    photoCount: 2,
    photosAlreadyUploaded: true,
  });
  const parsed = JSON.parse(raw);
  const photoField = parsed.fields.find((f) => f.key === "photo");
  assert.equal(photoField.status, "filled");
  assert.equal(photoField.detail, "Fotoğraf eklendi");
});

test("universal_ebelediye fills fields, matches MAH/MAHALLE, cascades street or falls back, and never clicks uyruk/GizliSikayet", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const makeInput = (tag = "INPUT") => ({
    tagName: tag,
    value: "",
    focus() {},
    dispatchEvent() {},
    scrollIntoView() {},
  });
  let uyrukClicked = false;
  let gizliClicked = false;
  const streetSel = {
    options: [{ value: "", textContent: "Seçiniz" }],
    value: "",
    dispatchEvent() {},
  };
  const mahSel = {
    options: [
      { value: "", textContent: "Seçiniz" },
      { value: "10", textContent: "ÇELİKTEPE MAHALLE" },
      { value: "20", textContent: "ATATÜRK MAH." },
    ],
    value: "",
    dispatchEvent(e) {
      if (e.type === "change" && this.value === "10") {
        streetSel.options = [
          { value: "", textContent: "Seçiniz" },
          { value: "101", textContent: "BÜYÜKDERE SOKAK" },
          { value: "102", textContent: "BÜYÜKDERE CADDESİ" },
        ];
      }
    },
  };
  const districtSel = {
    options: [
      { value: "", textContent: "Seçiniz" },
      { value: "1", textContent: "KAĞITHANE" },
    ],
    value: "",
    dispatchEvent() {},
  };
  const byId = {
    Ad: makeInput(),
    Soyad: makeInput(),
    TcKimlikNoTextBox: makeInput(),
    CepTelefonu: makeInput(),
    Email: makeInput(),
    DogumTarihInputKisi: makeInput(),
    KonumAddress_IlceKodu: districtSel,
    KonumAddress_MahalleKodu: mahSel,
    KonumAddress_SokakKodu: streetSel,
    KonumAddress_SokakAdi: makeInput(),
    KonumAddress_KapiNo: makeInput(),
    KonuBasligi: makeInput(),
    KonuAciklamasi: makeInput("TEXTAREA"),
    uyrukCheckbox: { checked: false, click() { uyrukClicked = true; } },
    GizliSikayet: { checked: false, click() { gizliClicked = true; } },
  };
  globalThis.document = {
    getElementById(id) { return byId[id] || null; },
    querySelector(sel) {
      if (sel.includes("#Ad")) return byId.Ad;
      return null;
    },
    querySelectorAll() { return []; },
    createElement() { return { className: "", textContent: "", style: {}, remove() {} }; },
  };

  const lists = listenForStreets();
  const raw = await universal.runAutofill({
    portalName: "Kağıthane Belediyesi",
    firstName: "Deniz",
    lastName: "Yılmaz",
    identityNumber: "10000000146",
    birthDate: "05.03.1992",
    phone: "5321234567",
    email: "deniz@example.com",
    district: "KAĞITHANE",
    neighborhood: "Çeliktepe Mahallesi",
    street: "büyükdere cd",
    doorNo: "12",
    subject: "Kaldırım İşgali",
    description: "Kaldırım işgali şikayet metni.",
    autoCheckConsents: true,
    photoCount: 0,
  });
  const parsed = JSON.parse(raw);
  assert.equal(parsed.ok, true);
  assert.equal(byId.Ad.value, "Deniz");
  assert.equal(byId.DogumTarihInputKisi.value, "05.03.1992");
  assert.equal(mahSel.value, "10");
  assert.equal(streetSel.value, "102");
  assert.deepEqual(lists.map((l) => [l.neighborhood, l.streets, l.isWhole]), [
    ["Çeliktepe Mahallesi", ["BÜYÜKDERE SOKAK", "BÜYÜKDERE CADDESİ"], true],
  ]);
  delete globalThis.SikayetBridge;
  assert.equal(uyrukClicked, false);
  assert.equal(gizliClicked, false);
});

test("ulakbel WebBasvuru fills 3-part birthDate, maps TALEP->İstek, and never fills CAPTCHA", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const makeInput = (tag = "INPUT") => ({
    tagName: tag,
    value: "",
    focus() {},
    dispatchEvent() {},
    scrollIntoView() {},
  });
  const daySel = {
    options: [
      { value: "-1", textContent: "Gün" },
      { value: "05", textContent: "05" },
    ],
    value: "-1",
    dispatchEvent() {},
  };
  const monthSel = {
    options: [
      { value: "-1", textContent: "Ay" },
      { value: "03", textContent: "Mart" },
    ],
    value: "-1",
    dispatchEvent() {},
  };
  const yearInput = makeInput();
  const birthGroup = {
    querySelectorAll(sel) { return sel === "select" ? [daySel, monthSel] : []; },
    querySelector() { return yearInput; },
  };
  const mahSel = {
    options: [
      { value: "", textContent: "--- seçin ---" },
      { value: "40454", textContent: "BAĞLARBAŞI" },
    ],
    value: "",
    dispatchEvent() {},
  };
  const typeSel = {
    options: [
      { value: "", textContent: "---------" },
      { value: "1", textContent: "İstek" },
      { value: "2", textContent: "Şikayet" },
    ],
    value: "",
    dispatchEvent() {},
  };
  const captchaInput = makeInput();
  const byId = {
    "kimlik-no": makeInput(),
    ad: makeInput(),
    soyad: makeInput(),
    "cep-telefonu": makeInput(),
    email: makeInput(),
    mahalle_id: mahSel,
    incident_type_id: typeSel,
    "bavuru-metni": makeInput("TEXTAREA"),
  };
  globalThis.document = {
    getElementById(id) { return byId[id] || null; },
    querySelector(sel) {
      if (sel === ".field-birthDate") return birthGroup;
      if (sel.includes("#kimlik-no")) return byId["kimlik-no"];
      if (sel.includes("Resimdekileri")) return captchaInput;
      return null;
    },
    querySelectorAll() { return []; },
    createElement() { return { className: "", textContent: "", style: {}, remove() {} }; },
  };

  const raw = await ulakbel.runAutofill({
    portalName: "Gaziosmanpaşa Belediyesi",
    contentType: "TALEP",
    firstName: "Deniz",
    lastName: "Yılmaz",
    identityNumber: "10000000146",
    birthDay: "5",
    birthDayPadded: "05",
    birthMonth: "Mart",
    birthMonthNumber: "03",
    birthYear: "1992",
    phone: "5321234567",
    email: "deniz@example.com",
    neighborhood: "Bağlarbaşı Mah.",
    description: "Metal duba talebidir.",
    autoCheckConsents: true,
    photoCount: 0,
  });
  const parsed = JSON.parse(raw);
  assert.equal(parsed.ok, true);
  assert.equal(daySel.value, "05");
  assert.equal(monthSel.value, "03");
  assert.equal(yearInput.value, "1992");
  assert.equal(mahSel.value, "40454");
  assert.equal(typeSel.value, "1");
  assert.equal(byId["bavuru-metni"].value, "Metal duba talebidir.");
  assert.equal(captchaInput.value, "");
});

test("ulakbel WebForm fills GG.AA.YYYY birthDate, Olay Adresi, checks KVKK, and never clicks Gizle", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const makeInput = (tag = "INPUT", placeholder = "") => ({
    tagName: tag,
    value: "",
    focus() {},
    dispatchEvent() {},
    scrollIntoView() {},
    getAttribute(a) { return a === "placeholder" ? placeholder : null; },
  });
  let gizleClicked = false;
  const gizleCb = {
    id: "gizle",
    name: "gizle",
    checked: false,
    click() { gizleClicked = true; },
    closest() { return { textContent: "Kişi Bilgilerimi Gizle" }; },
  };
  const kvkkCb = {
    id: "kvkk_ok",
    name: "kvkk",
    checked: false,
    click() { this.checked = true; },
    closest() { return { textContent: "KVKK Metnini okudum kabul ediyorum." }; },
  };
  const byId = {
    "kimlik-no": makeInput(),
    ad: makeInput(),
    soyad: makeInput(),
    "cep-telefonu": makeInput(),
    "dogum-tarihi": makeInput("INPUT", "GG.AA.YYYY"),
    "olay-adresi": makeInput("TEXTAREA", "Olay adresini bu alana yazınız."),
    "bavuru-metni": makeInput("TEXTAREA", "Başvuru metnini bu alana yazınız."),
  };
  globalThis.document = {
    getElementById(id) { return byId[id] || null; },
    querySelector(sel) {
      if (sel === ".field-birthDate") return null;
      if (sel.includes("#kimlik-no")) return byId["kimlik-no"];
      return null;
    },
    querySelectorAll(sel) {
      if (sel === 'input[type="checkbox"]') return [gizleCb, kvkkCb];
      return [];
    },
    createElement() { return { className: "", textContent: "", style: {}, remove() {} }; },
  };

  const raw = await ulakbel.runAutofill({
    portalName: "Büyükçekmece Belediyesi",
    isWebForm: true,
    contentType: "ŞİKAYET",
    firstName: "Deniz",
    lastName: "Yılmaz",
    identityNumber: "10000000146",
    birthDate: "05.03.1992",
    phone: "5321234567",
    incidentAddress: "Cumhuriyet Mahallesi, Barbaros Bulvarı, No: 12",
    description: "Kaldırım bozukluğu şikayeti.",
    autoCheckConsents: true,
    photoCount: 0,
  });
  const parsed = JSON.parse(raw);
  assert.equal(parsed.ok, true);
  assert.equal(byId["dogum-tarihi"].value, "05.03.1992");
  assert.equal(byId["olay-adresi"].value, "Cumhuriyet Mahallesi, Barbaros Bulvarı, No: 12");
  // S-33: First open without remembered approval leaves KVKK unchecked (manual).
  assert.equal(kvkkCb.checked, false);
  assert.equal(parsed.fields.find((f) => f.key === "kvkk").status, "manual");
  assert.equal(gizleClicked, false);
});

test("S-14: ihbar112 reuses a single step watcher and skips already-filled steps", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  globalThis.location = { pathname: "/ihbar-olustur/olay-vaka-konumu", hostname: "ihbar.ng112.gov.tr" };
  globalThis.document = {
    getElementById() { return null; },
    querySelector() { return null; },
    querySelectorAll() { return []; },
  };
  ihbar112.stopStepWatcher();
  await ihbar112.runAutofill({ city: "İSTANBUL", district: "BEŞİKTAŞ" });
  const id1 = ihbar112.getWatcherState().intervalId;
  await ihbar112.runAutofill({ city: "İSTANBUL", district: "BEŞİKTAŞ" });
  const id2 = ihbar112.getWatcherState().intervalId;
  assert.ok(id1 !== null);
  assert.ok(id2 !== null);
  assert.notEqual(id1, id2); // previous interval was cleared and replaced by a single singleton watcher
  assert.equal(ihbar112.getWatcherState().filledSteps.has("step1"), true);
  ihbar112.stopStepWatcher();
});

test("S-24: ihbar112 dismissSplashModal closes HAYAT 112 but ignores confirmation dialogs", async () => {
  let confirmClicked = false;
  let splashClicked = false;
  let currentModal = {
    textContent: "Kaydı silmek istediğinize emin misiniz?",
    querySelector(sel) {
      if (sel.includes("checkbox")) return { checked: false, click() { confirmClicked = true; } };
      return null;
    },
    querySelectorAll() {
      return [{ textContent: "Devam Et", click() { confirmClicked = true; } }];
    },
  };
  globalThis.document = {
    querySelector(sel) { return sel.includes("ant-modal") ? currentModal : null; },
  };
  await ihbar112.dismissSplashModal();
  assert.equal(confirmClicked, false);

  currentModal = {
    textContent: "HAYAT 112 Mobil Uygulaması Yayında!",
    querySelector() { return null; },
    querySelectorAll() {
      return [{ textContent: "Devam Et", click() { splashClicked = true; currentModal = null; } }];
    },
  };
  await ihbar112.dismissSplashModal();
  assert.equal(splashClicked, true);
});

test("S-15: bridge360 verifies readback and avoids clicking outer multi-radio wrapper", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const brokenInput = { tagName: "INPUT", value: "", offsetParent: {}, focus() {}, dispatchEvent() {} };
  // Setter silently rejects input (simulates framework masking/rejecting value)
  Object.defineProperty(brokenInput, "value", { get() { return ""; }, set() {} });
  assert.equal(besiktas.setAngularInput(brokenInput, "10000000146"), false);

  let wrongRadioClicked = false;
  let rightRadioClicked = false;
  const r1 = { checked: false, click() { wrongRadioClicked = true; this.checked = true; } };
  const r2 = { checked: false, click() { rightRadioClicked = true; this.checked = true; } };
  const outerWrapper = {
    textContent: "BİLGİ TALEP ŞİKAYET",
    querySelectorAll() { return [r1, r2]; },
    querySelector() { return r1; },
  };
  const targetLabel = {
    textContent: "ŞİKAYET",
    querySelectorAll() { return [r2]; },
    querySelector() { return r2; },
  };
  const descEl = { tagName: "TEXTAREA", value: "", offsetParent: {}, focus() {}, dispatchEvent() {}, scrollIntoView() {} };
  globalThis.document = {
    getElementById() { return null; },
    querySelector(sel) {
      if (sel.includes('textarea[ng-model="form.content"]')) return descEl;
      return null;
    },
    querySelectorAll(sel) {
      if (sel === "span, label") return [outerWrapper, targetLabel];
      return [];
    },
    createElement() { return { className: "", textContent: "", style: {}, remove() {} }; },
  };
  await besiktas.runAutofill({
    contentType: "ŞİKAYET",
    description: "Test açıklama",
    photoCount: 0,
  });
  assert.equal(wrongRadioClicked, false);
  assert.equal(rightRadioClicked, true);
});

test("S-33: bridge360 remembers only trusted KVKK approvals with matching hash and skips declarations", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const sentEvents = [];
  globalThis.SikayetBridge = { postMessage(msg) { sentEvents.push(JSON.parse(msg)); } };

  const makeKvkkBox = (id, labelText) => {
    const listeners = {};
    return {
      id,
      checked: false,
      dataset: {},
      click() {
        this.checked = !this.checked;
        if (listeners.change) listeners.change({ isTrusted: false });
      },
      addEventListener(type, fn) { listeners[type] = fn; },
      fireTrustedToggle() {
        this.checked = !this.checked;
        if (listeners.change) listeners.change({ isTrusted: true });
      },
      closest() { return { textContent: labelText, querySelectorAll() { return []; } }; },
    };
  };

  assert.equal(besiktas.isRememberableKvkkLabel("KVKK Aydınlatma Metnini okudum."), true);
  assert.equal(
    besiktas.isRememberableKvkkLabel("KVKK metnini okudum, bilgilerim doğrudur ve sorumluluk bana aittir."),
    false
  );

  const label = "KVKK Aydınlatma Metnini okudum, onaylıyorum.";
  const expectedHash = besiktas.hashConsentText(label);
  const kvkkBox = makeKvkkBox("isKvkk", label);
  const descEl = { tagName: "TEXTAREA", value: "", offsetParent: {}, focus() {}, dispatchEvent() {}, scrollIntoView() {} };
  globalThis.document = {
    getElementById(id) { return id === "isKvkk" ? kvkkBox : null; },
    querySelector(sel) { return sel.includes('textarea[ng-model="form.content"]') ? descEl : null; },
    querySelectorAll(sel) { return sel.includes("isKvkk") ? [kvkkBox] : []; },
    createElement() { return { className: "", textContent: "", style: {}, remove() {} }; },
  };

  // 1) First open: unchecked, manual, untrusted script click does NOT post consentEvent
  let parsed = JSON.parse(await besiktas.runAutofill({
    portalId: "besiktas_bel",
    formType: "bridge360_v1",
    description: "Test",
    autoCheckConsents: true,
    rememberedConsents: {},
  }));
  assert.equal(kvkkBox.checked, false);
  assert.equal(parsed.fields.find((f) => f.key === "kvkk").status, "manual");

  // Trusted user click -> posts approve event
  kvkkBox.fireTrustedToggle();
  assert.equal(sentEvents.length, 1);
  assert.equal(sentEvents[0].action, "approve");
  assert.equal(sentEvents[0].textHash, expectedHash);

  // Trusted uncheck -> posts revoke event
  kvkkBox.fireTrustedToggle();
  assert.equal(sentEvents.length, 2);
  assert.equal(sentEvents[1].action, "revoke");

  // 2) Second open with matching hash -> auto-checks with date note, no new approve event!
  sentEvents.length = 0;
  parsed = JSON.parse(await besiktas.runAutofill({
    portalId: "besiktas_bel",
    formType: "bridge360_v1",
    description: "Test",
    autoCheckConsents: true,
    rememberedConsents: { isKvkk: { textHash: expectedHash, approvedDate: "27.12.2026" } },
  }));
  assert.equal(kvkkBox.checked, true);
  assert.equal(parsed.fields.find((f) => f.key === "kvkk").status, "filled");
  assert.match(parsed.fields.find((f) => f.key === "kvkk").detail, /27\.12\.2026/);
  assert.equal(sentEvents.length, 0);

  // 3) Changed hash -> stays unchecked!
  kvkkBox.checked = false;
  parsed = JSON.parse(await besiktas.runAutofill({
    portalId: "besiktas_bel",
    formType: "bridge360_v1",
    description: "Test",
    autoCheckConsents: true,
    rememberedConsents: { isKvkk: { textHash: "old-hash-123", approvedDate: "27.12.2026" } },
  }));
  assert.equal(kvkkBox.checked, false);
  assert.equal(parsed.fields.find((f) => f.key === "kvkk").status, "manual");
});

test("esenler_omis fills Quasar fields and selects cascading Mahalle -> Yol", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const makeInput = (tag = "INPUT") => ({
    tagName: tag,
    value: "",
    disabled: false,
    focus() {},
    click() {},
    dispatchEvent() {},
  });
  let activeMenu = [];
  const makeField = (label, input, onOpen) => ({
    click() { if (onOpen) onOpen(); },
    scrollIntoView() {},
    querySelector(sel) {
      if (sel === ".q-field__label") return { textContent: label };
      if (sel === "input, textarea") return input;
      return null;
    },
  });
  const tcIn = makeInput();
  const emailIn = makeInput();
  const phoneIn = makeInput();
  const mahIn = makeInput();
  const yolIn = makeInput();
  const doorIn = makeInput();
  const subjIn = makeInput();
  const descIn = makeInput("TEXTAREA");
  let selectedMah = "";
  let selectedYol = "";
  const mahItems = [
    { textContent: "MENDERES MAHALLESİ", click() { selectedMah = "MENDERES"; activeMenu = []; } },
  ];
  const yolItems = [
    { textContent: "BÜYÜKDERE SOKAK", click() { selectedYol = "BÜYÜKDERE SOKAK"; activeMenu = []; } },
    { textContent: "BÜYÜKDERE CADDESİ", click() { selectedYol = "BÜYÜKDERE CADDESİ"; activeMenu = []; } },
  ];
  const fields = [
    makeField("TC Kimlik No", tcIn),
    makeField("Email", emailIn),
    makeField("Telefon", phoneIn),
    makeField("Mahalle", mahIn, () => { activeMenu = mahItems; }),
    makeField("Yol", yolIn, () => { activeMenu = yolItems; }),
    makeField("Dış Kapı No", doorIn),
    makeField("Konu", subjIn),
    makeField("Açıklama", descIn),
  ];
  globalThis.document = {
    querySelector(sel) {
      if (sel.includes(".q-field")) return fields[0];
      return null;
    },
    querySelectorAll(sel) {
      if (sel === ".q-field") return fields;
      if (sel === ".q-menu .q-item") return activeMenu;
      return [];
    },
    createElement() { return { className: "", textContent: "", style: {}, remove() {} }; },
  };

  const lists = listenForStreets();
  const raw = await esenler.runAutofill({
    portalName: "Esenler Belediyesi",
    identityNumber: "10000000146",
    email: "deniz@example.com",
    phone: "5321234567",
    neighborhood: "Menderes Mah.",
    street: "büyükdere cd",
    doorNo: "7",
    subject: "Bozuk Kaldırım",
    description: "Kaldırım onarım talebidir.",
    photoCount: 0,
  });
  const parsed = JSON.parse(raw);
  assert.equal(parsed.ok, true);
  assert.equal(tcIn.value, "10000000146");
  assert.equal(selectedMah, "MENDERES");
  assert.equal(selectedYol, "BÜYÜKDERE CADDESİ");
  assert.deepEqual(lists.map((l) => [l.neighborhood, l.streets, l.isWhole]), [
    ["Menderes Mah.", ["BÜYÜKDERE SOKAK", "BÜYÜKDERE CADDESİ"], false],
  ]);
  delete globalThis.SikayetBridge;
  assert.equal(subjIn.value, "Bozuk Kaldırım");
  assert.equal(descIn.value, "Kaldırım onarım talebidir.");
});

test("cimer_guided refuses to touch login/identity screen and fills post-login textarea", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const tcInput = { tagName: "INPUT", value: "", focus() {}, dispatchEvent() {} };
  globalThis.location = { hostname: "www.cimer.gov.tr", pathname: "/Hesap/EDevletGiris" };
  globalThis.document = {
    querySelector(sel) {
      if (sel.includes("Vatandas.TcKimlikNo")) return tcInput;
      return null;
    },
    querySelectorAll() { return []; },
  };

  const loginRes = JSON.parse(await cimer.runAutofill({ description: "CİMER test metni." }));
  assert.equal(loginRes.ok, true);
  assert.equal(loginRes.fields[0].key, "auth");
  assert.equal(tcInput.value, "");

  // Post-login application screen
  let radioClicked = false;
  const radio = { click() { radioClicked = true; } };
  const descEl = { tagName: "TEXTAREA", value: "", focus() {}, dispatchEvent() {}, scrollIntoView() {} };
  globalThis.location = { hostname: "www.cimer.gov.tr", pathname: "/Basvuru" };
  globalThis.document = {
    getElementById(id) { return id === "tur_sikayet" ? radio : null; },
    querySelector(sel) {
      if (sel.includes("BasvuruMetni")) return descEl;
      return null;
    },
    querySelectorAll(sel) {
      if (sel === "label") return [{ textContent: "Şikayet", getAttribute: () => "tur_sikayet" }];
      return [];
    },
  };

  const appRes = JSON.parse(
    await cimer.runAutofill({
      contentType: "ŞİKAYET",
      description: "Yaya geçidi ve kaldırım işgali hakkında resmi şikayet.",
      photoCount: 0,
    })
  );
  assert.equal(appRes.ok, true);
  assert.equal(radioClicked, true);
  assert.equal(descEl.value, "Yaya geçidi ve kaldırım işgali hakkında resmi şikayet.");
});

test("cimer_guided fills direct identity form, keeps Kimlik Seri manual, refuses e-Devlet, tags OTP input", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const makeInput = (name, type = "text", cls = "") => {
    const attrs = {};
    return {
      tagName: "INPUT",
      type,
      name,
      id: name.replace(/\./g, "_"),
      placeholder: "",
      className: cls,
      value: "",
      checked: false,
      style: {},
      dataset: {},
      attrs,
      focus() {},
      dispatchEvent() {},
      setAttribute(k, v) { attrs[k] = v; },
      addEventListener() {},
      closest() { return null; },
    };
  };

  const tc = makeInput("Vatandas.TcKimlikNo");
  const ad = makeInput("Vatandas.Ad");
  const soyad = makeInput("Vatandas.Soyad");
  const dogum = makeInput("Vatandas.DogumTarihi", "date");
  const cep = makeInput("Vatandas.CepTelefonu");
  const seri = makeInput("Vatandas.SeriSiraNo");
  const otp = makeInput("Vatandas.OnayKodu", "text", "onaykoduinput");
  const kvkk = makeInput("Vatandas.KisiselVerilerinKorunmasiKanunu", "checkbox");
  const all = [tc, ad, soyad, dogum, cep, seri, otp, kvkk];

  // Refuses turkiye.gov.tr completely
  globalThis.location = { hostname: "giris.turkiye.gov.tr", pathname: "/Giris/gir" };
  globalThis.document = {
    querySelector(sel) {
      if (sel.includes("Vatandas.TcKimlikNo")) return tc;
      return null;
    },
    querySelectorAll() { return all; },
  };
  const edevRes = JSON.parse(await cimer.runAutofill({ tc: "10000000146" }));
  assert.equal(edevRes.fields[0].key, "auth");
  assert.equal(tc.value, "");

  // Fills cimer.gov.tr direct citizen identity form
  globalThis.location = { hostname: "www.cimer.gov.tr", pathname: "/" };
  globalThis.document = {
    querySelector(sel) {
      return all.find((el) => sel.includes(`name="${el.name}"`)) || null;
    },
    querySelectorAll(sel) {
      if (sel === "input") return all;
      return [];
    },
  };
  const res = JSON.parse(
    await cimer.runAutofill({
      tc: "10000000146",
      firstName: "Deniz",
      lastName: "Yılmaz",
      birthDateIso: "1992-03-05",
      phone: "5321234567",
      autoCheckConsents: true,
    })
  );
  assert.equal(res.ok, true);
  assert.equal(tc.value, "10000000146");
  assert.equal(ad.value, "Deniz");
  assert.equal(soyad.value, "Yılmaz");
  assert.equal(dogum.value, "1992-03-05");
  assert.equal(cep.value, "5321234567");
  assert.equal(seri.value, "");
  assert.equal(kvkk.checked, false);
  assert.equal(otp.attrs.autocomplete, "one-time-code");
  assert.equal(otp.attrs.inputmode, "numeric");
});

test("enhanceOtpInputs tags SMS/OTP inputs in bridge360 and ulakbel without touching CAPTCHA", () => {
  const mk = (name, placeholder) => {
    const attrs = {};
    return {
      type: "text",
      name,
      id: name,
      placeholder,
      className: "",
      attrs,
      setAttribute(k, v) { attrs[k] = v; },
    };
  };
  const smsInput = mk("smsCode", "SMS Onay Kodu");
  const captchaInput = mk("captchaText", "Güvenlik Kodu");
  const tcInput = mk("tcNo", "T.C. Kimlik No");
  globalThis.document = {
    querySelectorAll() { return [smsInput, captchaInput, tcInput]; },
  };
  assert.equal(besiktas.enhanceOtpInputs(), 1);
  assert.equal(smsInput.attrs.autocomplete, "one-time-code");
  assert.equal(smsInput.attrs.inputmode, "numeric");
  assert.equal(captchaInput.attrs.autocomplete, undefined);
  assert.equal(tcInput.attrs.autocomplete, undefined);

  const ulakSms = mk("onay_kodu", "Doğrulama Kodu");
  const ulakCap = mk("resim_kodu", "Resimdeki Güvenlik Kodu");
  globalThis.document = {
    querySelectorAll() { return [ulakSms, ulakCap]; },
  };
  assert.equal(ulakbel.enhanceOtpInputs(), 1);
  assert.equal(ulakSms.attrs.autocomplete, "one-time-code");
  assert.equal(ulakCap.attrs.autocomplete, undefined);
});

test("cimer_guided remembers #kvkkModal approval, checks without opening modal, fills idSerial, and picks Step 3 institution", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const posted = [];
  globalThis.SikayetBridge = { postMessage(msg) { posted.push(JSON.parse(msg)); } };

  const makeEl = (tag, name, type = "text") => {
    const listeners = {};
    let clicked = false;
    return {
      tagName: tag,
      type,
      name,
      id: name.replace(/\./g, "_"),
      placeholder: "",
      className: "",
      value: "",
      checked: false,
      style: {},
      dataset: {},
      get clicked() { return clicked; },
      focus() {},
      click() { clicked = true; },
      dispatchEvent() {},
      setAttribute() {},
      addEventListener(evt, fn) { (listeners[evt] ||= []).push(fn); },
      trigger(evt, payload) { (listeners[evt] || []).forEach((fn) => fn(payload)); },
      closest() { return null; },
    };
  };

  const tc = makeEl("INPUT", "Vatandas.TcKimlikNo");
  const seri = makeEl("INPUT", "Vatandas.SeriSiraNo");
  const kvkk = makeEl("INPUT", "Vatandas.KisiselVerilerinKorunmasiKanunu", "checkbox");
  const approveBtn = makeEl("BUTTON", "kvkkMetniOnay", "button");
  const modalBody = { textContent: "CUMHURBASKANLIGI CIMER AYDINLATMA METNI v1" };
  const expectedHash = cimer.hashConsentText(modalBody.textContent);

  globalThis.location = { hostname: "www.cimer.gov.tr", pathname: "/" };
  globalThis.document = {
    getElementById(id) {
      if (id === "kvkkMetniOnay") return approveBtn;
      if (id === "kvkkModal") return modalBody;
      return null;
    },
    querySelector(sel) {
      if (sel.includes("Vatandas.TcKimlikNo")) return tc;
      if (sel.includes("Vatandas.SeriSiraNo")) return seri;
      if (sel.includes("Vatandas.KisiselVerilerinKorunmasiKanunu")) return kvkk;
      if (sel.includes("#kvkkModal .modal-body")) return modalBody;
      return null;
    },
    querySelectorAll(sel) {
      if (sel === "input") return [tc, seri, kvkk];
      return [];
    },
  };

  // First visit: binds #kvkkMetniOnay and leaves KVKK unchecked until user approves.
  const firstRes = JSON.parse(
    await cimer.runAutofill({
      portalId: "cimer",
      formType: "cimer",
      tc: "10000000146",
      idSerial: "A12B34567",
      autoCheckConsents: true,
      rememberedConsents: {},
    })
  );
  assert.equal(firstRes.ok, true);
  assert.equal(seri.value, "A12B34567");
  assert.equal(kvkk.checked, false);

  approveBtn.trigger("click", { isTrusted: true });
  assert.equal(posted.length, 1);
  assert.equal(posted[0].type, "consentEvent");
  assert.equal(posted[0].action, "approve");
  assert.equal(posted[0].checkboxKey, "kvkk");
  assert.equal(posted[0].textHash, expectedHash);

  // Second visit with matching hash: sets kvkk.checked = true WITHOUT clicking modal trigger!
  const secondRes = JSON.parse(
    await cimer.runAutofill({
      portalId: "cimer",
      formType: "cimer",
      tc: "10000000146",
      autoCheckConsents: true,
      rememberedConsents: { kvkk: { textHash: expectedHash, approvedDate: "27.12.2026" } },
    })
  );
  assert.equal(secondRes.ok, true);
  assert.equal(kvkk.checked, true);
  assert.equal(kvkk.clicked, false);

  // Step 3: native <select> institution picker (exact match)
  const instSel = {
    tagName: "SELECT",
    name: "BasvuruKurumId",
    value: "",
    options: [
      { value: "", text: "Seçiniz" },
      { value: "101", text: "BEŞİKTAŞ BELEDİYE BAŞKANLIĞI" },
      { value: "102", text: "İSTANBUL BÜYÜKŞEHİR BELEDİYE BAŞKANLIĞI" },
    ],
    dispatchEvent() {},
    style: {},
  };
  globalThis.document = {
    querySelector(sel) {
      if (sel.includes('select[name*="Kurum" i]')) return instSel;
      return null;
    },
    querySelectorAll(sel) {
      if (sel === "select") return [instSel];
      return [];
    },
  };
  const step3Res = JSON.parse(
    await cimer.runAutofill({
      targetInstitution: "BEŞİKTAŞ BELEDİYE BAŞKANLIĞI",
      fallbackInstitution: "İSTANBUL BÜYÜKŞEHİR BELEDİYE BAŞKANLIĞI",
    })
  );
  assert.equal(step3Res.ok, true);
  assert.equal(step3Res.step, "institution");
  assert.equal(instSel.value, "101");

  // Step 3: ambiguous options must NOT click silently
  instSel.value = "";
  instSel.options = [
    { value: "1", text: "MERKEZ BELEDİYE BAŞKANLIĞI A" },
    { value: "2", text: "MERKEZ BELEDİYE BAŞKANLIĞI B" },
  ];
  const ambRes = await cimer.selectTargetInstitution("MERKEZ BELEDİYE BAŞKANLIĞI", "");
  assert.equal(ambRes.status, "ambiguous");
  assert.equal(instSel.value, "");

  cimer.stopStepWatcher();
  delete globalThis.SikayetBridge;
});

test("edevlet_ebelediye refuses turkiye.gov.tr, highlights Yeni Kayıt, and fills form on belediye.gov.tr", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const makeEl = (tag, name, text = "", opts = {}) => ({
    tagName: tag,
    type: opts.type || "text",
    name,
    id: name,
    placeholder: "",
    textContent: text,
    value: opts.value || "",
    options: opts.options || [],
    style: {},
    attrs: {},
    parentNode: { insertBefore() {} },
    focus() {},
    scrollIntoView() {},
    dispatchEvent() {},
    setAttribute(k, v) { this.attrs[k] = v; },
    closest() { return null; },
    getBoundingClientRect() { return { width: 120, height: 36 }; },
  });

  // 1. Refuses turkiye.gov.tr
  globalThis.location = { hostname: "www.turkiye.gov.tr", pathname: "/icisleri-e-devlet-istek-sikayet-talebinde-bulunma-4696" };
  globalThis.document = { querySelector() { return null; }, querySelectorAll() { return []; }, createElement() { return { style: {}, classList: { contains: () => false } }; } };
  const authRes = JSON.parse(await edevletEbel.runAutofill({ description: "Test" }));
  assert.equal(authRes.step, "auth");

  // 2. Highlights "Yeni Kayıt" on list screen
  const newBtn = makeEl("BUTTON", "btnNew", "Yeni Kayıt");
  globalThis.location = { hostname: "www.belediye.gov.tr", pathname: "/istek-sikayet" };
  globalThis.document = {
    querySelector() { return null; },
    querySelectorAll(sel) {
      if (sel.includes("button")) return [newBtn];
      return [];
    },
    createElement() { return { style: {}, classList: { contains: () => false } }; },
  };
  const listRes = JSON.parse(await edevletEbel.runAutofill({ description: "Test" }));
  assert.equal(listRes.step, "list");
  assert.equal(newBtn.attrs["data-sikayet-highlighted"], "success");

  // 3. Fills Talep Tipi, Belediye, and Açıklama on form screen
  const typeSel = makeEl("SELECT", "TalepTipi", "", {
    options: [
      { value: "", text: "Seçiniz" },
      { value: "1", text: "ŞİKAYET" },
      { value: "2", text: "İSTEK" },
    ],
  });
  const muniSel = makeEl("SELECT", "BelediyeId", "", {
    options: [
      { value: "", text: "Seçiniz" },
      { value: "34", text: "ADALAR BELEDİYESİ" },
    ],
  });
  const descEl = makeEl("TEXTAREA", "Aciklama");
  globalThis.document = {
    querySelector() { return null; },
    querySelectorAll(sel) {
      if (sel === "select") return [typeSel, muniSel];
      if (sel === "textarea") return [descEl];
      return [];
    },
    createElement() { return { style: {}, classList: { contains: () => false } }; },
  };
  const formRes = JSON.parse(
    await edevletEbel.runAutofill({
      contentType: "ŞİKAYET",
      municipality: "ADALAR BELEDİYESİ",
      description: "Kaldırım işgali hakkında şikayet.",
      photoCount: 0,
    })
  );
  assert.equal(formRes.ok, true);
  assert.equal(formRes.step, "form");
  assert.equal(typeSel.value, "1");
  assert.equal(muniSel.value, "34");
  assert.equal(descEl.value, "Kaldırım işgali hakkında şikayet.");
  edevletEbel.stopStepWatcher();
});

test("cimer_guided hides photo prompt on hidden input, highlights İleri, picks fixed Valilik, and remembers Yasal Bilgilendirme", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const posted = [];
  globalThis.SikayetBridge = { postMessage(msg) { posted.push(JSON.parse(msg)); } };

  const makeBtn = (text) => ({
    tagName: "BUTTON",
    textContent: text,
    style: {},
    attrs: {},
    parentNode: { insertBefore() {} },
    setAttribute(k, v) { this.attrs[k] = v; },
    scrollIntoView() {},
    getBoundingClientRect() { return { width: 100, height: 36 }; },
  });
  const hiddenFile = {
    tagName: "INPUT",
    type: "file",
    style: { display: "none" },
    offsetParent: null,
    closest() { return null; },
    getBoundingClientRect() { return { width: 0, height: 0 }; },
  };
  const descEl = { tagName: "TEXTAREA", value: "", focus() {}, dispatchEvent() {}, scrollIntoView() {} };
  const nextBtn = makeBtn("İleri");
  globalThis.location = { hostname: "www.cimer.gov.tr", pathname: "/Basvuru" };
  globalThis.document = {
    querySelector(sel) {
      if (sel.includes("BasvuruMetni")) return descEl;
      if (sel.includes('input[type="file"]')) return hiddenFile;
      return null;
    },
    querySelectorAll(sel) {
      if (sel.includes("button")) return [nextBtn];
      return [];
    },
    createElement() { return { style: {}, classList: { contains: () => false } }; },
  };

  const step2Res = JSON.parse(
    await cimer.runAutofill({
      description: "Yaya kaldırımı işgali hakkında başvuru.",
      photoCount: 1,
    })
  );
  assert.equal(step2Res.ok, true);
  assert.equal(step2Res.fields.some((f) => f.key === "photo"), false);
  assert.equal(nextBtn.attrs["data-sikayet-highlighted"], "success");

  // Step 3: fixed Valilik / Bakanlık list + Yasal Bilgilendirme memory
  const instSel = {
    tagName: "SELECT",
    name: "KurumList",
    id: "kurumList",
    value: "",
    style: {},
    options: [
      { value: "", text: "Seçiniz" },
      { value: "10", text: "İSTANBUL VALİLİĞİ" },
      { value: "20", text: "İÇİŞLERİ BAKANLIĞI" },
    ],
    dispatchEvent() {},
    getBoundingClientRect() { return { width: 200, height: 36 }; },
  };
  const listeners = {};
  const yasalContainer = {
    textContent: "Yasal Bilgilendirme Metnini Okudum ve Onaylıyorum",
    style: {},
    parentNode: { insertBefore() {} },
    setAttribute() {},
    scrollIntoView() {},
  };
  const yasalBox = {
    tagName: "INPUT",
    type: "checkbox",
    name: "YasalOnay",
    checked: false,
    dataset: {},
    closest() { return yasalContainer; },
    dispatchEvent() {},
    addEventListener(ev, fn) { (listeners[ev] ||= []).push(fn); },
    getBoundingClientRect() { return { width: 18, height: 18 }; },
  };
  const yasalModalBody = {textContent: "CIMER full notice: data processing and application terms."};
  const expectedYasalHash = cimer.hashConsentText(yasalModalBody.textContent);
  globalThis.document = {
    querySelector(sel) {
      if (sel === "#sozlesmeModal .modal-body") return yasalModalBody;
      if (sel.includes("BasvuruMetni")) return null;
      return null;
    },
    querySelectorAll(sel) {
      if (sel === "select") return [instSel];
      if (sel === 'input[type="checkbox"]') return [yasalBox];
      return [];
    },
    createElement() { return { style: {}, classList: { contains: () => false } }; },
  };

  const s3First = JSON.parse(
    await cimer.runAutofill({
      portalId: "cimer",
      formType: "cimer",
      targetInstitutions: ["BEŞİKTAŞ BELEDİYESİ", "İSTANBUL VALİLİĞİ", "İÇİŞLERİ BAKANLIĞI"],
      autoCheckConsents: true,
      rememberedConsents: {},
    })
  );
  assert.equal(s3First.ok, true);
  assert.equal(instSel.value, "10");
  assert.equal(yasalBox.checked, false);

  yasalBox.checked = true;
  (listeners.change || []).forEach((fn) => fn({ isTrusted: true }));
  assert.equal(posted.length, 1);
  assert.equal(posted[0].checkboxKey, "yasal_bilgilendirme");
  assert.equal(posted[0].textHash, expectedYasalHash);

  yasalBox.checked = false;
  await cimer.runAutofill({
    portalId: "cimer",
    formType: "cimer",
    targetInstitutions: ["BEŞİKTAŞ BELEDİYESİ", "İSTANBUL VALİLİĞİ", "İÇİŞLERİ BAKANLIĞI"],
    autoCheckConsents: true,
    rememberedConsents: { yasal_bilgilendirme: { textHash: expectedYasalHash, approvedDate: "27.12.2026" } },
  });
  assert.equal(yasalBox.checked, true);

  cimer.stopStepWatcher();
  delete globalThis.SikayetBridge;
});

test("bridge360 finds KVKK label across table row, highlights and scrolls on 1st visit, auto-checks on 2nd visit", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const sentEvents = [];
  globalThis.SikayetBridge = { postMessage(msg) { sentEvents.push(JSON.parse(msg)); } };

  const labelText = "KVKK metnini okudum ve kabul ediyorum";
  const expectedHash = besiktas.hashConsentText(labelText);
  let scrolledRow = false;
  const row = {
    tagName: "TR",
    textContent: labelText,
    style: {},
    attrs: {},
    parentNode: { insertBefore() {} },
    setAttribute(k, v) { this.attrs[k] = v; },
    scrollIntoView() { scrolledRow = true; },
    querySelectorAll() { return []; },
  };
  const emptyTd = { tagName: "TD", textContent: "", parentElement: row };
  const listeners = {};
  const kvkkBox = {
    id: "isKvkk",
    checked: false,
    dataset: {},
    parentElement: emptyTd,
    click() {
      this.checked = !this.checked;
      if (listeners.change) listeners.change({ isTrusted: false });
    },
    addEventListener(type, fn) { listeners[type] = fn; },
    closest(sel) { return sel.includes("tr") ? row : null; },
  };
  const descEl = {
    tagName: "TEXTAREA",
    value: "",
    offsetParent: {},
    focus() {},
    dispatchEvent() {},
    scrollIntoView() {},
  };
  globalThis.document = {
    getElementById(id) { return id === "isKvkk" ? kvkkBox : null; },
    querySelector(sel) {
      if (sel.includes('textarea[ng-model="form.content"]')) return descEl;
      return null;
    },
    querySelectorAll(sel) {
      if (sel.includes("isKvkk")) return [kvkkBox];
      return [];
    },
    createElement() { return { className: "", textContent: "", style: {}, remove() {} }; },
  };

  // 1st visit: no remembered hash -> highlights & scrolls to row, emits consentEvent on trusted toggle.
  const firstRes = JSON.parse(
    await besiktas.runAutofill({
      portalId: "besiktas_bel",
      formType: "bridge360_v1",
      description: "Test şikayet",
      autoCheckConsents: true,
      rememberedConsents: {},
    })
  );
  assert.equal(firstRes.fields.find((f) => f.key === "kvkk").status, "manual");
  assert.equal(row.attrs["data-sikayet-highlighted"], "warn");
  assert.equal(scrolledRow, true);

  kvkkBox.checked = true;
  listeners.change({ isTrusted: true });
  assert.equal(sentEvents.length, 1);
  assert.equal(sentEvents[0].action, "approve");
  assert.equal(sentEvents[0].textHash, expectedHash);

  // 2nd visit: matching remembered hash -> auto-checks and reports filled without warning!
  kvkkBox.checked = false;
  delete row.attrs["data-sikayet-highlighted"];
  const secondRes = JSON.parse(
    await besiktas.runAutofill({
      portalId: "besiktas_bel",
      formType: "bridge360_v1",
      description: "Test şikayet",
      autoCheckConsents: true,
      rememberedConsents: { isKvkk: { textHash: expectedHash, approvedDate: "27.12.2026" } },
    })
  );
  assert.equal(kvkkBox.checked, true);
  assert.equal(secondRes.fields.find((f) => f.key === "kvkk").status, "filled");
  assert.equal(row.attrs["data-sikayet-highlighted"], undefined);

  delete globalThis.SikayetBridge;
});

test("bridge360 accepts masked aphel-phonebox value like (532) 123-4567 without false phone error", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const makeInput = (tag = "INPUT") => ({
    tagName: tag,
    value: "",
    offsetParent: {},
    focus() {},
    dispatchEvent() {},
    scrollIntoView() {},
  });
  let phoneRaw = "";
  const phoneEl = {
    tagName: "INPUT",
    offsetParent: {},
    get value() { return phoneRaw; },
    set value(v) {
      const d = String(v || "").replace(/\D+/g, "");
      phoneRaw = d.length === 10 ? `(${d.slice(0, 3)}) ${d.slice(3, 6)}-${d.slice(6, 10)}` : String(v || "");
    },
    focus() {},
    dispatchEvent() {},
    scrollIntoView() {},
  };
  assert.equal(besiktas.normalizePhoneDigits("0 (532) 123 45 67"), "5321234567");
  assert.equal(besiktas.setAngularInput(phoneEl, "5321234567", { phone: true }), true);
  assert.equal(phoneEl.value, "(532) 123-4567");

  const tcEl = makeInput("INPUT");
  const nameEl = makeInput("INPUT");
  const descEl = makeInput("TEXTAREA");
  const radioEl = { checked: false, click() { this.checked = true; } };
  const makeSelect = (val) => ({
    options: [{ textContent: val, value: val }],
    value: "",
    dispatchEvent() {},
    parentElement: {},
  });
  const daySel = makeSelect("15");
  const monthSel = makeSelect("Mart");
  const yearSel = makeSelect("1992");

  globalThis.document = {
    getElementById() { return null; },
    querySelector(sel) {
      if (sel.includes('textarea[ng-model="form.content"]')) return descEl;
      if (sel.includes("birthdateDay")) return daySel;
      if (sel.includes("birthdateMonth")) return monthSel;
      if (sel.includes("birthdateYear")) return yearSel;
      return null;
    },
    querySelectorAll(sel) {
      if (sel === "span, label") {
        return [{ textContent: "ŞİKAYET", querySelector: () => radioEl }];
      }
      if (sel.includes("identityNumber")) return [tcEl];
      if (sel.includes("form.title")) return [nameEl];
      if (sel.includes("aphel-phonebox")) return [phoneEl];
      return [];
    },
    createElement() { return { className: "", textContent: "", style: {}, remove() {} }; },
  };

  phoneRaw = "";
  const parsed = JSON.parse(
    await besiktas.runAutofill({
      portalName: "Beşiktaş Belediyesi",
      contentType: "ŞİKAYET",
      identityNumber: "10000000146",
      birthDay: "15",
      birthMonth: "Mart",
      birthYear: "1992",
      fullName: "Deniz Yılmaz",
      phone: "5321234567",
      neighborhood: "",
      fixedKeys: { neighborhood: true },
      description: "Kaldırım işgali açıklaması.",
      autoCheckConsents: false,
      photoCount: 0,
    })
  );
  assert.equal(parsed.ok, true);
  assert.equal(phoneEl.value, "(532) 123-4567");
  assert.equal(parsed.fields.find((f) => f.key === "phone").status, "filled");
  assert.equal(parsed.warnings.some((w) => w.includes("Cep Telefonu")), false);
});

// Marked all of them at once before; the user is now led to one at a time.
test("bridge360 marks only the first failed field and __sikayetFocusField returns to it", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  let phoneScrollCalls = 0;
  let descScrollCalls = 0;
  const phoneBox = {
    tagName: "APHEL-PHONEBOX",
    style: {},
    attrs: {},
    parentNode: { insertBefore() {} },
    setAttribute(k, v) { this.attrs[k] = v; },
    removeAttribute(k) { delete this.attrs[k]; },
    scrollIntoView() { phoneScrollCalls++; },
  };
  const phoneEl = {
    tagName: "INPUT",
    offsetParent: {},
    get value() { return ""; },
    set value(_) {},
    focus() {},
    dispatchEvent() {},
    closest(sel) { return sel.includes("aphel-phonebox") ? phoneBox : null; },
  };
  const descEl = {
    tagName: "TEXTAREA",
    offsetParent: {},
    style: {},
    attrs: {},
    parentNode: { insertBefore() {} },
    get value() { return ""; },
    set value(_) {},
    focus() {},
    dispatchEvent() {},
    setAttribute(k, v) { this.attrs[k] = v; },
    removeAttribute(k) { delete this.attrs[k]; },
    scrollIntoView() { descScrollCalls++; },
  };
  const tcEl = { tagName: "INPUT", value: "", offsetParent: {}, focus() {}, dispatchEvent() {} };
  const nameEl = { tagName: "INPUT", value: "", offsetParent: {}, focus() {}, dispatchEvent() {} };
  const radioEl = { checked: false, click() { this.checked = true; } };
  const makeSelect = (val) => ({
    options: [{ textContent: val, value: val }],
    value: "",
    dispatchEvent() {},
    parentElement: {},
  });
  const daySel = makeSelect("15");
  const monthSel = makeSelect("Mart");
  const yearSel = makeSelect("1992");

  globalThis.document = {
    getElementById() { return null; },
    querySelector(sel) {
      if (sel.includes('textarea[ng-model="form.content"]')) return descEl;
      if (sel.includes("birthdateDay")) return daySel;
      if (sel.includes("birthdateMonth")) return monthSel;
      if (sel.includes("birthdateYear")) return yearSel;
      return null;
    },
    querySelectorAll(sel) {
      if (sel === "span, label") {
        return [{ textContent: "ŞİKAYET", querySelector: () => radioEl }];
      }
      if (sel.includes("identityNumber")) return [tcEl];
      if (sel.includes("form.title")) return [nameEl];
      if (sel.includes("aphel-phonebox")) return [phoneEl];
      return [];
    },
    createElement() { return { className: "", textContent: "", style: {}, remove() {} }; },
  };

  const parsed = JSON.parse(
    await besiktas.runAutofill({
      portalName: "Beşiktaş Belediyesi",
      contentType: "ŞİKAYET",
      identityNumber: "10000000146",
      birthDay: "15",
      birthMonth: "Mart",
      birthYear: "1992",
      fullName: "Deniz Yılmaz",
      phone: "5321234567",
      neighborhood: "",
      fixedKeys: { neighborhood: true },
      description: "Kaldırım işgali açıklaması.",
      autoCheckConsents: false,
      photoCount: 0,
    })
  );
  assert.equal(parsed.ok, false);
  assert.equal(parsed.warnings.includes("Cep Telefonu doldurulamadı"), true);
  assert.equal(parsed.warnings.includes("Açıklama doldurulamadı"), true);
  assert.equal(phoneBox.attrs["data-sikayet-highlighted"], "warn");
  assert.equal(descEl.attrs["data-sikayet-highlighted"], undefined);
  assert.equal(phoneScrollCalls, 1);

  assert.equal(globalThis.__sikayetFocusField(), true);
  assert.equal(phoneScrollCalls, 2);
  assert.equal(descScrollCalls, 0);
});

test("cimer_guided accepts masked phone value on Vatandas.CepTelefonu", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  globalThis.location = { hostname: "www.cimer.gov.tr", pathname: "/" };
  let phoneRaw = "";
  const phoneEl = {
    tagName: "INPUT",
    name: "Vatandas.CepTelefonu",
    get value() { return phoneRaw; },
    set value(v) {
      const d = String(v || "").replace(/\D+/g, "");
      phoneRaw = d.length === 10 ? `(${d.slice(0, 3)}) ${d.slice(3, 6)} ${d.slice(6, 8)} ${d.slice(8, 10)}` : String(v || "");
    },
    focus() {},
    dispatchEvent() {},
    getBoundingClientRect() { return { width: 120, height: 32 }; },
  };
  const makeBasic = (name) => ({
    tagName: "INPUT",
    name,
    value: "",
    focus() {},
    dispatchEvent() {},
    getBoundingClientRect() { return { width: 120, height: 32 }; },
  });
  const bySelector = {
    'input[name="Vatandas.TcKimlikNo"]': makeBasic("Vatandas.TcKimlikNo"),
    'input[name="Vatandas.Ad"]': makeBasic("Vatandas.Ad"),
    'input[name="Vatandas.Soyad"]': makeBasic("Vatandas.Soyad"),
    'input[name="Vatandas.DogumTarihi"]': makeBasic("Vatandas.DogumTarihi"),
    'input[name="Vatandas.CepTelefonu"]': phoneEl,
  };
  globalThis.document = {
    querySelector(sel) { return bySelector[sel] || null; },
    querySelectorAll() { return []; },
    createElement() { return { style: {}, classList: { contains: () => false } }; },
  };

  const parsed = JSON.parse(
    await cimer.runAutofill({
      portalId: "cimer",
      formType: "cimer",
      tc: "10000000146",
      firstName: "Deniz",
      lastName: "Yılmaz",
      birthDateIso: "1992-03-15",
      phone: "5321234567",
      autoCheckConsents: false,
    })
  );
  cimer.stopStepWatcher();
  assert.equal(phoneEl.value, "(532) 123 45 67");
  assert.equal(parsed.fields.find((f) => f.key === "phone").status, "filled");
});

test("bridge360 clears reCAPTCHA guide and highlights Gönder button after user solves reCAPTCHA", async () => {
  const insertedPills = [];
  let submitScrolled = 0;
  let submitClicked = false;
  const makePillNode = () => {
    const node = {
      className: "",
      textContent: "",
      style: {},
      classList: { contains: (c) => node.className.split(/\s+/).includes(c) },
      removed: false,
      remove() {
        node.removed = true;
        if (node.__owner && node.__owner.previousElementSibling === node) {
          node.__owner.previousElementSibling = null;
        }
      },
    };
    return node;
  };
  const makeEl = (extra = {}) => {
    const el = {
      style: {},
      attrs: {},
      previousElementSibling: null,
      parentNode: {
        insertBefore(pill, ref) {
          pill.__owner = ref;
          ref.previousElementSibling = pill;
          insertedPills.push({ pill, ref });
        },
      },
      setAttribute(k, v) { this.attrs[k] = v; },
      removeAttribute(k) { delete this.attrs[k]; },
      scrollIntoView() {},
      ...extra,
    };
    return el;
  };

  const captchaBox = makeEl({ offsetParent: {} });
  const recaptchaTextarea = { value: "" };
  const submitBtn = makeEl({
    id: "split-button",
    textContent: "Gönder",
    offsetParent: {},
    click() { submitClicked = true; },
    scrollIntoView() { submitScrolled++; },
  });

  globalThis.document = {
    getElementById(id) { return id === "split-button" ? submitBtn : null; },
    querySelector(sel) {
      if (sel.includes("vc-recaptcha")) return captchaBox;
      return null;
    },
    querySelectorAll(sel) {
      if (sel.includes("g-recaptcha-response")) return [recaptchaTextarea];
      return [];
    },
    createElement() { return makePillNode(); },
  };

  besiktas.highlightCaptchaBox(false);
  assert.equal(captchaBox.attrs["data-sikayet-highlighted"], "success");
  assert.equal(submitBtn.attrs["data-sikayet-highlighted"], undefined);
  assert.ok(insertedPills.some((p) => p.ref === captchaBox));

  // User solves reCAPTCHA manually (read-only token appears in textarea).
  recaptchaTextarea.value = "03AFcWeA-user-token";
  await new Promise((r) => setTimeout(r, 500));

  try {
    assert.equal(captchaBox.attrs["data-sikayet-highlighted"], undefined);
    assert.equal(captchaBox.previousElementSibling, null);
    assert.equal(submitBtn.attrs["data-sikayet-highlighted"], "success");
    assert.ok(submitScrolled >= 1);
    assert.equal(submitClicked, false);
  } finally {
    besiktas.stopCaptchaWatcher();
  }
});

test("bridge360 immediately highlights Gönder if reCAPTCHA is already solved", () => {
  let submitScrolled = 0;
  let submitClicked = false;
  const makeEl = (extra = {}) => ({
    style: {},
    attrs: {},
    previousElementSibling: null,
    parentNode: { insertBefore(pill, ref) { ref.previousElementSibling = pill; } },
    setAttribute(k, v) { this.attrs[k] = v; },
    removeAttribute(k) { delete this.attrs[k]; },
    scrollIntoView() {},
    ...extra,
  });
  const captchaBox = makeEl({ offsetParent: {} });
  const recaptchaTextarea = { value: "already-solved-token" };
  const submitBtn = makeEl({
    id: "split-button",
    textContent: "Gönder",
    offsetParent: {},
    click() { submitClicked = true; },
    scrollIntoView() { submitScrolled++; },
  });

  globalThis.document = {
    getElementById(id) { return id === "split-button" ? submitBtn : null; },
    querySelector(sel) {
      if (sel.includes("vc-recaptcha")) return captchaBox;
      return null;
    },
    querySelectorAll(sel) {
      if (sel.includes("g-recaptcha-response")) return [recaptchaTextarea];
      return [];
    },
    createElement() {
      return {
        className: "",
        textContent: "",
        style: {},
        classList: { contains: () => false },
        remove() {},
      };
    },
  };

  try {
    besiktas.highlightCaptchaBox(false);
    assert.equal(captchaBox.attrs["data-sikayet-highlighted"], undefined);
    assert.equal(submitBtn.attrs["data-sikayet-highlighted"], "success");
    assert.ok(submitScrolled >= 1);
    assert.equal(submitClicked, false);
  } finally {
    besiktas.stopCaptchaWatcher();
  }
});

test("ihbar112 Step 3 enforces 10-char minimum address and accepts İl İlçe", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const makeInput = () => ({ tagName: "INPUT", value: "", focus() {}, dispatchEvent() {}, scrollIntoView() {} });
  const els = {
    name: makeInput(),
    surname: makeInput(),
    identityNumber: makeInput(),
    phoneNumber: makeInput(),
    email: makeInput(),
    address: makeInput(),
  };
  globalThis.location = { pathname: "/ihbar-olustur/kisisel-bilgiler", hostname: "ihbar.ng112.gov.tr" };
  globalThis.document = {
    getElementById(id) { return els[id] || null; },
    querySelector() { return null; },
    querySelectorAll() { return []; },
  };

  const shortRes = JSON.parse(
    await ihbar112.runAutofill({
      firstName: "Deniz",
      lastName: "Yılmaz",
      identityNumber: "10000000146",
      phone: "5321234567",
      email: "deniz@example.com",
      personalAddress: "BEŞİKTAŞ",
    })
  );
  ihbar112.stopStepWatcher();
  assert.equal(shortRes.ok, false);
  const shortAddr = shortRes.fields.find((f) => f.key === "address");
  assert.equal(shortAddr.status, "missing");
  assert.ok(shortAddr.detail.includes("10"));

  const okRes = JSON.parse(
    await ihbar112.runAutofill({
      firstName: "Deniz",
      lastName: "Yılmaz",
      identityNumber: "10000000146",
      phone: "5321234567",
      email: "deniz@example.com",
      personalAddress: "İSTANBUL BEŞİKTAŞ",
    })
  );
  ihbar112.stopStepWatcher();
  assert.equal(okRes.ok, true);
  assert.equal(okRes.fields.find((f) => f.key === "address").status, "filled");
});

test("ihbar112 Step 3 remembers KVKK & Açık Rıza via S-33, keeps truthfulness declaration manual and scrolls to it", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const posted = [];
  globalThis.SikayetBridge = { postMessage(msg) { posted.push(JSON.parse(msg)); } };

  const makeBox = (id, labelText) => {
    const listeners = {};
    let scrolled = 0;
    const container = {
      textContent: labelText,
      style: {},
      attrs: {},
      previousElementSibling: null,
      parentNode: { insertBefore(pill, ref) { ref.previousElementSibling = pill; } },
      setAttribute(k, v) { this.attrs[k] = v; },
      removeAttribute(k) { delete this.attrs[k]; },
      scrollIntoView() { scrolled++; },
      querySelectorAll() { return []; },
      get scrolled() { return scrolled; },
    };
    const box = {
      id,
      checked: false,
      dataset: {},
      closest() { return container; },
      click() {
        this.checked = !this.checked;
        if (listeners.change) listeners.change({ isTrusted: false });
      },
      addEventListener(ev, fn) { listeners[ev] = fn; },
      triggerTrusted(checked) {
        this.checked = checked;
        if (listeners.change) listeners.change({ isTrusted: true });
      },
      container,
    };
    return box;
  };

  const makeInput = () => ({ tagName: "INPUT", value: "", focus() {}, dispatchEvent() {} });
  const kvkk1 = makeBox("kvkk1", "KVKK Aydınlatma Metnini okudum");
  const kvkk2 = makeBox("kvkk2", "Açık Rıza Metnini okudum, kabul ediyorum");
  const kvkk3 = makeBox("kvkk3", "Verdiğim bilgilerin doğruluğunu kabul ediyorum");
  const els = {
    name: makeInput(),
    surname: makeInput(),
    identityNumber: makeInput(),
    phoneNumber: makeInput(),
    email: makeInput(),
    address: makeInput(),
    kvkk1,
    kvkk2,
    kvkk3,
  };
  globalThis.location = { pathname: "/ihbar-olustur/kisisel-bilgiler", hostname: "ihbar.ng112.gov.tr" };
  globalThis.document = {
    getElementById(id) { return els[id] || null; },
    querySelector() { return null; },
    querySelectorAll(sel) {
      if (sel === 'input[type="checkbox"]') return [kvkk1, kvkk2, kvkk3];
      return [];
    },
    createElement() {
      return { className: "", textContent: "", style: {}, classList: { contains: () => false }, remove() {} };
    },
  };

  // 1st visit: none auto-checked; trusted toggles emit only for KVKK & Açık Rıza
  await ihbar112.runAutofill({
    firstName: "Deniz",
    lastName: "Yılmaz",
    identityNumber: "10000000146",
    phone: "5321234567",
    email: "deniz@example.com",
    personalAddress: "İSTANBUL BEŞİKTAŞ",
    autoCheckConsents: true,
    rememberedConsents: {},
  });
  ihbar112.stopStepWatcher();
  assert.equal(kvkk1.checked, false);
  assert.equal(kvkk2.checked, false);
  assert.equal(kvkk3.checked, false);

  kvkk1.triggerTrusted(true);
  kvkk2.triggerTrusted(true);
  kvkk3.triggerTrusted(true);
  const consentPosts = posted.filter((p) => p.type === "consentEvent");
  assert.equal(consentPosts.length, 2);
  assert.deepEqual(consentPosts.map((p) => p.checkboxKey), ["kvkk1", "kvkk2"]);

  // 2nd visit: KVKK & Açık Rıza auto-checked, declaration stays unchecked & scrolled to!
  kvkk1.checked = false;
  kvkk2.checked = false;
  kvkk3.checked = false;
  delete kvkk3.container.attrs["data-sikayet-highlighted"];
  const h1 = ihbar112.hashConsentText(kvkk1.container.textContent);
  const h2 = ihbar112.hashConsentText(kvkk2.container.textContent);
  const res2 = JSON.parse(
    await ihbar112.runAutofill({
      firstName: "Deniz",
      lastName: "Yılmaz",
      identityNumber: "10000000146",
      phone: "5321234567",
      email: "deniz@example.com",
      personalAddress: "İSTANBUL BEŞİKTAŞ",
      autoCheckConsents: true,
      rememberedConsents: {
        kvkk1: { textHash: h1, approvedDate: "27.12.2026" },
        kvkk2: { textHash: h2, approvedDate: "27.12.2026" },
      },
    })
  );
  ihbar112.stopStepWatcher();
  assert.equal(res2.ok, true);
  assert.equal(kvkk1.checked, true);
  assert.equal(kvkk2.checked, true);
  assert.equal(kvkk3.checked, false);
  assert.equal(kvkk3.container.attrs["data-sikayet-highlighted"], "warn");
  assert.ok(kvkk3.container.scrolled >= 1);

  delete globalThis.SikayetBridge;
});

test("ihbar112 does not guide to submit after hCaptcha if visible AntD error exists; shows page error and transitions once fixed", async () => {
  const pills = [];
  let errorScrolled = 0;
  let submitScrolled = 0;
  const makeEl = (extra = {}) => ({
    style: {},
    attrs: {},
    previousElementSibling: null,
    parentNode: {
      insertBefore(pill, ref) {
        ref.previousElementSibling = pill;
        pills.push({ pill, ref });
      },
    },
    setAttribute(k, v) { this.attrs[k] = v; },
    removeAttribute(k) { delete this.attrs[k]; },
    scrollIntoView() {},
    ...extra,
  });

  const captchaBox = makeEl();
  const hcaptchaTextarea = { value: "hcaptcha-solved-token" };
  const errContainer = makeEl({ scrollIntoView() { errorScrolled++; } });
  const errMsg = {
    textContent: "Adres en az 10 karakter olmalıdır",
    style: { display: "block" },
    offsetParent: {},
    closest() { return errContainer; },
  };
  const submitBtn = makeEl({
    textContent: "İhbarı Gönder",
    disabled: false,
    scrollIntoView() { submitScrolled++; },
  });

  globalThis.location = { pathname: "/ihbar-olustur/kisisel-bilgiler", hostname: "ihbar.ng112.gov.tr" };
  globalThis.document = {
    getElementById(id) { return id === "h-captcha" ? captchaBox : null; },
    querySelector() { return null; },
    querySelectorAll(sel) {
      if (sel.includes("h-captcha-response")) return [hcaptchaTextarea];
      if (sel.includes("ant-form-item-explain-error")) return [errMsg];
      if (sel.includes("ant-btn-primary")) return [submitBtn];
      return [];
    },
    createElement() {
      const node = {
        className: "",
        textContent: "",
        style: {},
        classList: { contains: (c) => node.className.split(/\s+/).includes(c) },
        remove() {
          if (node.__owner && node.__owner.previousElementSibling === node) {
            node.__owner.previousElementSibling = null;
          }
        },
      };
      return node;
    },
  };

  try {
    ihbar112.highlightCaptchaBox();
    assert.equal(submitBtn.attrs["data-sikayet-highlighted"], undefined);
    assert.equal(errContainer.attrs["data-sikayet-highlighted"], "warn");
    assert.ok(errorScrolled >= 1);
    assert.ok(pills.some((p) => p.ref === errContainer && p.pill.textContent.includes("Adres en az 10 karakter olmalıdır")));

    // Clear the visible error -> watcher transitions to submit button!
    errMsg.textContent = "";
    errMsg.style.display = "none";
    await new Promise((r) => setTimeout(r, 500));
    assert.equal(submitBtn.attrs["data-sikayet-highlighted"], "success");
    assert.ok(submitScrolled >= 1);
  } finally {
    ihbar112.stopStepWatcher();
  }
});

test("bridge360 does not guide to Gönder after reCAPTCHA if KVKK is unchecked; highlights KVKK and transitions once checked", async () => {
  let kvkkScrolled = 0;
  let submitScrolled = 0;
  const makeEl = (extra = {}) => ({
    style: {},
    attrs: {},
    previousElementSibling: null,
    parentNode: {
      insertBefore(pill, ref) {
        ref.previousElementSibling = pill;
        pill.__owner = ref;
      },
    },
    setAttribute(k, v) { this.attrs[k] = v; },
    removeAttribute(k) { delete this.attrs[k]; },
    scrollIntoView() {},
    ...extra,
  });

  const captchaBox = makeEl({ offsetParent: {} });
  const recaptchaTextarea = { value: "solved-token" };
  const kvkkRow = makeEl({
    textContent: "KVKK metnini okudum ve kabul ediyorum",
    scrollIntoView() { kvkkScrolled++; },
    querySelectorAll() { return []; },
  });
  const kvkkBox = {
    id: "isKvkk",
    checked: false,
    offsetParent: {},
    closest() { return kvkkRow; },
  };
  const submitBtn = makeEl({
    id: "split-button",
    textContent: "Gönder",
    offsetParent: {},
    disabled: false,
    scrollIntoView() { submitScrolled++; },
  });

  globalThis.document = {
    getElementById(id) {
      if (id === "split-button") return submitBtn;
      if (id === "isKvkk") return kvkkBox;
      return null;
    },
    querySelector(sel) {
      if (sel.includes("vc-recaptcha")) return captchaBox;
      return null;
    },
    querySelectorAll(sel) {
      if (sel.includes("g-recaptcha-response")) return [recaptchaTextarea];
      if (sel.includes("isKvkk")) return [kvkkBox];
      return [];
    },
    createElement() {
      const node = {
        className: "",
        textContent: "",
        style: {},
        classList: { contains: (c) => node.className.split(/\s+/).includes(c) },
        remove() {
          if (node.__owner && node.__owner.previousElementSibling === node) {
            node.__owner.previousElementSibling = null;
          }
        },
      };
      return node;
    },
  };

  try {
    besiktas.highlightCaptchaBox(false);
    assert.equal(submitBtn.attrs["data-sikayet-highlighted"], undefined);
    assert.equal(kvkkRow.attrs["data-sikayet-highlighted"], "warn");
    assert.ok(kvkkScrolled >= 1);

    kvkkBox.checked = true;
    await new Promise((r) => setTimeout(r, 500));
    assert.equal(submitBtn.attrs["data-sikayet-highlighted"], "success");
    assert.ok(submitScrolled >= 1);
  } finally {
    besiktas.stopCaptchaWatcher();
  }
});

test("cimer_guided detects visible Dosya Seçiniz label for hidden file input, scrolls to it, and switches to Step 3 when Step 2 textarea is hidden", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  let labelScrolled = 0;
  const hiddenFile = {
    id: "dosyaInput",
    tagName: "INPUT",
    type: "file",
    style: { display: "none" },
    offsetParent: null,
    closest() { return null; },
    getBoundingClientRect() { return { width: 0, height: 0 }; },
  };
  const visibleDosyaLabel = {
    tagName: "LABEL",
    textContent: "Dosya Seçiniz",
    style: {},
    attrs: {},
    parentNode: { insertBefore() {} },
    setAttribute(k, v) { this.attrs[k] = v; },
    scrollIntoView() { labelScrolled++; },
    getBoundingClientRect() { return { width: 120, height: 36 }; },
  };
  const hiddenTextarea = {
    tagName: "TEXTAREA",
    name: "BasvuruMetni",
    style: { display: "none" },
    offsetParent: null,
    getBoundingClientRect() { return { width: 0, height: 0 }; },
  };
  const instSel = {
    tagName: "SELECT",
    name: "KurumList",
    id: "kurumList",
    value: "",
    options: [
      { value: "", text: "Seçiniz" },
      { value: "5", text: "BEŞİKTAŞ BELEDİYESİ" },
    ],
    dispatchEvent() {},
    getBoundingClientRect() { return { width: 200, height: 36 }; },
  };

  globalThis.location = { hostname: "www.cimer.gov.tr", pathname: "/Basvuru" };
  globalThis.document = {
    querySelector(sel) {
      if (sel === 'label[for="dosyaInput"]') return visibleDosyaLabel;
      if (sel.includes('input[type="file"]')) return hiddenFile;
      return null;
    },
    querySelectorAll(sel) {
      if (sel.includes('input[type="file"]')) return [hiddenFile];
      if (sel.includes("textarea")) return [hiddenTextarea];
      if (sel === "select") return [instSel];
      return [];
    },
    createElement() { return { style: {}, classList: { contains: () => false }, remove() {} }; },
  };

  try {
    assert.equal(cimer.detectCurrentStep(), "institution");
    const found = cimer.findVisibleFileUploadTarget();
    assert.ok(found);
    assert.equal(found.target, visibleDosyaLabel);

    const parsed = JSON.parse(
      await cimer.runAutofill({
        portalId: "cimer",
        formType: "cimer",
        targetInstitutions: ["BEŞİKTAŞ BELEDİYESİ"],
        photoCount: 1,
      })
    );
    assert.equal(parsed.step, "institution");
    assert.equal(instSel.value, "5");
    assert.equal(visibleDosyaLabel.attrs["data-sikayet-highlighted"], "photo");
    assert.ok(labelScrolled >= 1);
  } finally {
    cimer.stopStepWatcher();
  }
});

test("cimer_guided guides inside open Yasal Bilgilendirme modal, clears orange guide when checked programmatically, and highlights Başvuruyu Tamamla", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  let modalBtnScrolled = 0;
  let submitScrolled = 0;
  let submitClicked = false;
  const makeNode = (extra = {}) => ({
    style: {},
    attrs: {},
    previousElementSibling: null,
    parentNode: {
      insertBefore(pill, ref) {
        ref.previousElementSibling = pill;
        pill.__owner = ref;
      },
    },
    setAttribute(k, v) { this.attrs[k] = v; },
    removeAttribute(k) { delete this.attrs[k]; },
    scrollIntoView() {},
    getBoundingClientRect() { return { width: 120, height: 36 }; },
    ...extra,
  });

  const yasalContainer = makeNode({
    textContent: "Yasal Bilgilendirme Metnini okudum ve onaylıyorum",
  });
  const yasalBox = {
    tagName: "INPUT",
    type: "checkbox",
    name: "YasalOnay",
    checked: false,
    dataset: {},
    closest() { return yasalContainer; },
    addEventListener() {},
    getBoundingClientRect() { return { width: 18, height: 18 }; },
  };
  const approveModalBtn = makeNode({
    tagName: "BUTTON",
    textContent: "Okudum, Onaylıyorum",
    dataset: {},
    addEventListener() {},
    scrollIntoView() { modalBtnScrolled++; },
  });
  const modal = {
    textContent: "Yasal Bilgilendirme Metni açıklaması",
    querySelectorAll() { return [approveModalBtn]; },
    getBoundingClientRect() { return { width: 320, height: 240 }; },
  };
  const submitBtn = makeNode({
    tagName: "BUTTON",
    textContent: "Başvuruyu Tamamla",
    click() { submitClicked = true; },
    scrollIntoView() { submitScrolled++; },
  });

  let modalOpen = true;
  globalThis.document = {
    querySelector() { return null; },
    querySelectorAll(sel) {
      if (sel === 'input[type="checkbox"]') return [yasalBox];
      if (sel.includes(".modal.show")) return modalOpen ? [modal] : [];
      if (sel.includes("button")) return [submitBtn];
      return [];
    },
    createElement() {
      const node = {
        className: "",
        textContent: "",
        style: {},
        classList: { contains: (c) => node.className.split(/\s+/).includes(c) },
        remove() {
          if (node.__owner && node.__owner.previousElementSibling === node) {
            node.__owner.previousElementSibling = null;
          }
        },
      };
      return node;
    },
  };

  try {
    cimer.handleYasalBilgilendirmeWithMemory({ portalId: "cimer", formType: "cimer", autoCheckConsents: true });
    assert.equal(yasalContainer.attrs["data-sikayet-highlighted"], "warn");

    await new Promise((r) => setTimeout(r, 420));
    assert.equal(approveModalBtn.attrs["data-sikayet-highlighted"], "success");
    assert.ok(modalBtnScrolled >= 1);

    // Modal sets checkbox checked programmatically and closes
    modalOpen = false;
    yasalBox.checked = true;
    await new Promise((r) => setTimeout(r, 420));
    assert.equal(yasalContainer.attrs["data-sikayet-highlighted"], undefined);
    assert.equal(yasalContainer.previousElementSibling, null);
    assert.equal(submitBtn.attrs["data-sikayet-highlighted"], "success");
    assert.ok(submitScrolled >= 1);
    assert.equal(submitClicked, false);
  } finally {
    cimer.stopYasalWatcher();
  }
});

test("cimer_guided handles all 5 real CIMER screens (identity -> btnOnayKoduGonder, sms_otp -> btnGirisYap, Step 1 basvuru_type, Step 2 Basvuru_Metin + Dosya Seçiniz, Step 3 Kurum + sozlesmeModal -> btnBasvuruyuTamamla)", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const makeNode = (extra = {}) => {
    const listeners = {};
    const node = {
      style: {},
      attrs: {},
      dataset: {},
      previousElementSibling: null,
      parentNode: {
        insertBefore(pill, ref) {
          ref.previousElementSibling = pill;
          pill.__owner = ref;
        },
      },
      setAttribute(k, v) { this.attrs[k] = v; },
      removeAttribute(k) { delete this.attrs[k]; },
      addEventListener(ev, fn) { (listeners[ev] ||= []).push(fn); },
      dispatchEvent(ev) { (listeners[ev.type] || []).forEach((fn) => fn(ev)); },
      focus() {},
      scrollIntoView() {},
      getBoundingClientRect() { return { width: 120, height: 36 }; },
      ...extra,
    };
    return node;
  };
  const makePill = () => {
    const p = {
      className: "",
      textContent: "",
      style: {},
      classList: { contains: (c) => p.className.split(/\s+/).includes(c) },
      remove() {
        if (p.__owner && p.__owner.previousElementSibling === p) {
          p.__owner.previousElementSibling = null;
        }
      },
    };
    return p;
  };

  try {
    // --- Screen 1: / identity form with remembered KVKK & filled idSerial -> highlights #btnOnayKoduGonder ---
    const kvkkBody = { textContent: "1. Veri Sorumlusu 6698 sayılı Kanun uyarınca aydınlatma metni." };
    const kvkkHash = cimer.hashConsentText(kvkkBody.textContent);
    const kvkkBox = makeNode({
      tagName: "INPUT",
      type: "checkbox",
      name: "Vatandas.KisiselVerilerinKorunmasiKanunu",
      checked: false,
      closest() { return makeNode({ textContent: "KVKK Metni" }); },
    });
    let otpBtnClicked = false;
    const sendOtpBtn = makeNode({
      id: "btnOnayKoduGonder",
      textContent: "Onay kodu gönder",
      click() { otpBtnClicked = true; },
    });
    const s1Fields = {
      'input[name="Vatandas.TcKimlikNo"]': makeNode({ tagName: "INPUT", value: "" }),
      'input[name="Vatandas.Ad"]': makeNode({ tagName: "INPUT", value: "" }),
      'input[name="Vatandas.Soyad"]': makeNode({ tagName: "INPUT", value: "" }),
      'input[name="Vatandas.DogumTarihi"]': makeNode({ tagName: "INPUT", type: "date", value: "" }),
      'input[name="Vatandas.CepTelefonu"]': makeNode({ tagName: "INPUT", value: "" }),
      'input[name="Vatandas.SeriSiraNo"]': makeNode({ tagName: "INPUT", value: "" }),
      'input[name="Vatandas.KisiselVerilerinKorunmasiKanunu"]': kvkkBox,
      "#kvkkModal .modal-body": kvkkBody,
    };
    globalThis.location = { hostname: "www.cimer.gov.tr", pathname: "/" };
    globalThis.document = {
      getElementById(id) { return id === "btnOnayKoduGonder" ? sendOtpBtn : null; },
      querySelector(sel) { return s1Fields[sel] || null; },
      querySelectorAll() { return []; },
      createElement: makePill,
    };

    const s1Res = JSON.parse(
      await cimer.runAutofill({
        portalId: "cimer",
        formType: "cimer",
        tc: "10000000146",
        firstName: "Deniz",
        lastName: "Yılmaz",
        birthDateIso: "1992-03-15",
        phone: "5321234567",
        idSerial: "A12B34567",
        autoCheckConsents: true,
        rememberedConsents: { kvkk: { textHash: kvkkHash, approvedDate: "27.12.2026" } },
      })
    );
    assert.equal(s1Res.step, "identity");
    assert.equal(kvkkBox.checked, true);
    assert.equal(sendOtpBtn.attrs["data-sikayet-highlighted"], "success");
    assert.equal(otpBtnClicked, false);

    // --- Screen 2: / #OnayKoduArea SMS OTP -> 6 digits highlight #btnGirisYap ---
    const otpArea = makeNode({ id: "OnayKoduArea" });
    const otpInput = makeNode({ id: "Vatandas_OnayKodu", name: "Vatandas.OnayKodu", value: "" });
    let loginBtnClicked = false;
    const loginBtn = makeNode({
      id: "btnGirisYap",
      textContent: "Devam Et",
      click() { loginBtnClicked = true; },
    });
    globalThis.document = {
      getElementById(id) {
        if (id === "OnayKoduArea") return otpArea;
        if (id === "Vatandas_OnayKodu") return otpInput;
        if (id === "btnGirisYap") return loginBtn;
        return null;
      },
      querySelector() { return null; },
      querySelectorAll() { return []; },
      createElement: makePill,
    };

    const s2Res = JSON.parse(await cimer.runAutofill({}));
    assert.equal(s2Res.step, "sms_otp");
    assert.equal(otpInput.attrs.autocomplete, "one-time-code");
    assert.equal(otpInput.attrs["data-sikayet-highlighted"], "photo");
    otpInput.value = "123456";
    otpInput.dispatchEvent({ type: "input" });
    assert.equal(otpInput.attrs["data-sikayet-highlighted"], undefined);
    assert.equal(loginBtn.attrs["data-sikayet-highlighted"], "success");
    assert.equal(loginBtnClicked, false);

    // --- Screen 3: /Basvuru/ Step 1 (1 Kimlik Bilgileri) ignores readonly #mernisAcikAdres, picks #rdBasvuruTipi5 ---
    const mernisAddr = makeNode({
      id: "mernisAcikAdres",
      tagName: "TEXTAREA",
      readOnly: true,
      value: "GIZLI MERNIS ADRESI",
    });
    const rdTesekkur = makeNode({ id: "rdBasvuruTipi6", checked: true, click() { this.checked = true; } });
    const rdSikayet = makeNode({
      id: "rdBasvuruTipi5",
      checked: false,
      click() {
        rdTesekkur.checked = false;
        this.checked = true;
      },
    });
    let ileri1Clicked = false;
    const btnIleri = makeNode({
      id: "btnIleri",
      textContent: "İleri",
      click() { ileri1Clicked = true; },
    });
    globalThis.location = { hostname: "www.cimer.gov.tr", pathname: "/Basvuru/" };
    globalThis.document = {
      getElementById(id) {
        if (id === "mernisAcikAdres") return mernisAddr;
        if (id === "rdBasvuruTipi5") return rdSikayet;
        if (id === "rdBasvuruTipi6") return rdTesekkur;
        if (id === "btnIleri") return btnIleri;
        return null;
      },
      querySelector(sel) {
        if (sel === "#basvuruNavWizard li.active") return { textContent: "1 Kimlik Bilgileri" };
        return null;
      },
      querySelectorAll(sel) {
        if (sel === "textarea") return [mernisAddr];
        return [];
      },
      createElement: makePill,
    };

    const s3Res = JSON.parse(
      await cimer.runAutofill({ contentType: "ŞİKAYET", description: "Başvuru metni" })
    );
    assert.equal(s3Res.step, "basvuru_type");
    assert.equal(rdSikayet.checked, true);
    assert.equal(rdTesekkur.checked, false);
    assert.equal(mernisAddr.value, "GIZLI MERNIS ADRESI");
    assert.equal(btnIleri.attrs["data-sikayet-highlighted"], "success");
    assert.equal(ileri1Clicked, false);

    // --- Screen 4: /Basvuru/ Step 2 (2 Başvuru Detayı) fills #Basvuru_Metin and highlights .bimer-upload-button ---
    const metinEl = makeNode({ id: "Basvuru_Metin", name: "Basvuru.Metin", tagName: "TEXTAREA", value: "", readOnly: false });
    const filesInput = makeNode({ id: "Files", name: "Files", type: "file", files: [] });
    let uploadScrolled = 0;
    const uploadBtn = makeNode({
      className: "btn btn-default bimer-button bimer-upload-button",
      textContent: "Dosya Seçiniz...",
      scrollIntoView() { uploadScrolled++; },
    });
    const btnIleri2 = makeNode({ id: "btnIleri", textContent: "İleri" });
    globalThis.document = {
      getElementById(id) {
        if (id === "Basvuru_Metin") return metinEl;
        if (id === "Files") return filesInput;
        if (id === "btnIleri") return btnIleri2;
        return null;
      },
      querySelector(sel) {
        if (sel === "#basvuruNavWizard li.active") return { textContent: "2 Başvuru Detayı" };
        if (sel.includes(".bimer-upload-button")) return uploadBtn;
        return null;
      },
      querySelectorAll() { return []; },
      createElement: makePill,
    };

    const s4Res = JSON.parse(
      await cimer.runAutofill({ description: "Kaldırım işgali hakkında detaylı başvuru.", photoCount: 1 })
    );
    assert.equal(s4Res.step, "application");
    assert.equal(metinEl.value, "Kaldırım işgali hakkında detaylı başvuru.");
    assert.equal(uploadBtn.attrs["data-sikayet-highlighted"], "photo");
    assert.ok(uploadScrolled >= 1);

    filesInput.files = [{ name: "kanit.jpg" }];
    filesInput.dispatchEvent({ type: "change" });
    assert.equal(uploadBtn.attrs["data-sikayet-highlighted"], undefined);
    assert.equal(btnIleri2.attrs["data-sikayet-highlighted"], "success");

    // --- Screen 5: /Basvuru/ Step 3 (3 Başvuruyu Tamamla) picks Valilik/Belediye, watches #sozlesmeModal -> #btnBasvuruyuTamamla ---
    const kurumSel = makeNode({
      id: "BasvuruVatandas_VatandasDefaultSevkKurumId",
      name: "BasvuruVatandas.VatandasDefaultSevkKurumId",
      value: "-",
      options: [
        { value: "-", text: "Seçiniz" },
        { value: "44463", text: "İÇİŞLERİ BAKANLIĞI" },
        { value: "34000", text: "İSTANBUL VALİLİĞİ / İSTANBUL BÜYÜKŞEHİR BELEDİYESİ" },
      ],
    });
    const sozlesmeContainer = makeNode({ textContent: "Yasal bilgilendirmeyi okudum, kabul ediyorum. *" });
    const chkSozlesme = makeNode({
      id: "chkKullaniciSozlesmesi",
      type: "checkbox",
      checked: false,
      closest() { return sozlesmeContainer; },
    });
    const approveSozlesmeBtn = makeNode({
      id: "btnYasalBilgilendirmeOnayla",
      textContent: "Bilgilendirmeyi Onaylıyorum",
    });
    const sozlesmeModal = makeNode({
      id: "sozlesmeModal",
      textContent: "Yasal Bilgilendirme metni",
    });
    let finalClicked = false;
    const btnTamamla = makeNode({
      id: "btnBasvuruyuTamamla",
      textContent: "BAŞVURUYU TAMAMLA",
      disabled: true,
      click() { finalClicked = true; },
    });
    let modalVisible = false;
    globalThis.document = {
      getElementById(id) {
        if (id === "BasvuruVatandas_VatandasDefaultSevkKurumId") return kurumSel;
        if (id === "chkKullaniciSozlesmesi") return chkSozlesme;
        if (id === "btnBasvuruyuTamamla") return btnTamamla;
        if (id === "sozlesmeModal") return modalVisible ? sozlesmeModal : null;
        if (id === "btnYasalBilgilendirmeOnayla") return modalVisible ? approveSozlesmeBtn : null;
        return null;
      },
      querySelector(sel) {
        if (sel === "#basvuruNavWizard li.active") return { textContent: "3 Başvuruyu Tamamla" };
        if (sel === "#sozlesmeModal .modal-body") return { textContent: "İşbu taahhütname CİMER yasal metni." };
        return null;
      },
      querySelectorAll() { return []; },
      createElement: makePill,
    };

    const s5Res = JSON.parse(
      await cimer.runAutofill({
        portalId: "cimer",
        formType: "cimer",
        targetInstitutions: [
          "BEŞİKTAŞ BELEDİYESİ",
          "İSTANBUL VALİLİĞİ / İSTANBUL BÜYÜKŞEHİR BELEDİYESİ",
          "İÇİŞLERİ BAKANLIĞI",
        ],
        autoCheckConsents: true,
        rememberedConsents: {},
      })
    );
    assert.equal(s5Res.step, "institution");
    assert.equal(kurumSel.value, "34000");
    assert.equal(sozlesmeContainer.attrs["data-sikayet-highlighted"], "warn");
    assert.equal(btnTamamla.attrs["data-sikayet-highlighted"], undefined);

    // Open #sozlesmeModal -> highlights #btnYasalBilgilendirmeOnayla
    modalVisible = true;
    await new Promise((r) => setTimeout(r, 420));
    assert.equal(approveSozlesmeBtn.attrs["data-sikayet-highlighted"], "success");

    // Approve modal -> CİMER checks #chkKullaniciSozlesmesi & enables #btnBasvuruyuTamamla
    modalVisible = false;
    chkSozlesme.checked = true;
    btnTamamla.disabled = false;
    await new Promise((r) => setTimeout(r, 420));
    assert.equal(sozlesmeContainer.attrs["data-sikayet-highlighted"], undefined);
    assert.equal(sozlesmeContainer.previousElementSibling, null);
    assert.equal(btnTamamla.attrs["data-sikayet-highlighted"], "success");
    assert.equal(finalClicked, false);
  } finally {
    cimer.stopStepWatcher();
    cimer.stopYasalWatcher();
  }
});

test("edevlet_ebelediye handles real isteksikayet.belediye.gov.tr 4-screen wizard (list ignoring filter, Step 1 + duplicate municipality guard, Step 2 phone, Step 3 dropzone -> Ekle -> Kaydet)", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const makeNode = (extra = {}) => {
    const listeners = {};
    return {
      style: {},
      attrs: {},
      dataset: {},
      className: "",
      previousElementSibling: null,
      parentNode: {
        insertBefore(pill, ref) {
          ref.previousElementSibling = pill;
          pill.__owner = ref;
        },
      },
      classList: {
        contains(cls) { return String(this.className || "").split(/\s+/).includes(cls); },
      },
      setAttribute(k, v) { this.attrs[k] = v; },
      removeAttribute(k) { delete this.attrs[k]; },
      addEventListener(ev, fn) { (listeners[ev] ||= []).push(fn); },
      dispatchEvent(ev) { (listeners[ev.type] || []).forEach((fn) => fn(ev)); },
      focus() {},
      scrollIntoView() {},
      getBoundingClientRect() { return { width: 120, height: 36 }; },
      ...extra,
    };
  };
  const makePill = () => {
    const p = {
      className: "",
      textContent: "",
      style: {},
      classList: { contains: (c) => p.className.split(/\s+/).includes(c) },
      remove() {
        if (p.__owner && p.__owner.previousElementSibling === p) {
          p.__owner.previousElementSibling = null;
        }
      },
    };
    return p;
  };
  const makeNodeWithClass = (cls, extra = {}) => {
    const n = makeNode(extra);
    n.className = cls;
    n.classList = { contains: (c) => n.className.split(/\s+/).includes(c) };
    return n;
  };

  try {
    // 1. List tab (#m_tabs_1_1.active) WITH #ddlTalepTipFilter present -> MUST detect "list" and highlight #btnYeniKayit
    const listTab = makeNodeWithClass("tab-pane active", { id: "m_tabs_1_1" });
    const regTab = makeNodeWithClass("tab-pane", { id: "m_tabs_1_3" });
    const filterSel = makeNode({ id: "ddlTalepTipFilter", name: "talepTipId" });
    const btnYeniKayit = makeNode({ id: "btnYeniKayit", textContent: "Yeni Kayıt" });
    globalThis.location = { hostname: "isteksikayet.belediye.gov.tr", pathname: "/EDevletTalep" };
    globalThis.document = {
      getElementById(id) {
        if (id === "m_tabs_1_1") return listTab;
        if (id === "m_tabs_1_3") return regTab;
        if (id === "ddlTalepTipFilter") return filterSel;
        if (id === "btnYeniKayit") return btnYeniKayit;
        return null;
      },
      querySelector() { return null; },
      querySelectorAll() { return []; },
      createElement: makePill,
    };

    const listRes = JSON.parse(await edevletEbel.runAutofill({ description: "Test", photoCount: 1 }));
    assert.equal(listRes.step, "list");
    assert.equal(btnYeniKayit.attrs["data-sikayet-highlighted"], "success");

    // 2. Duplicate municipality name safety guard (MUST return ambiguous, never guess!)
    const dupSel = makeNode({
      id: "ddlBelediyeList",
      value: "",
      options: [
        { value: "", text: "Seçiniz" },
        { value: "1001", text: "Gölbaşı Belediye Başkanlığı" },
        { value: "2002", text: "Gölbaşı Belediye Başkanlığı" },
      ],
    });
    const dupRes = edevletEbel.selectMunicipalitySafely(dupSel, ["GÖLBAŞI BELEDİYE BAŞKANLIĞI"]);
    assert.equal(dupRes.status, "ambiguous");
    assert.equal(dupSel.value, "");

    // 3. Step 1 (#m_wizard_form_step_1 current) fills unique municipality, cascading il/ilce/mahalle, text, street, doorNo -> highlights next
    const step1Div = makeNodeWithClass("m-wizard__form-step m-wizard__form-step--current", { id: "m_wizard_form_step_1" });
    const tipSel = makeNode({
      id: "ddlTalepTip",
      value: "",
      options: [
        { value: "", text: "Seçiniz" },
        { value: "1", text: "Istek" },
        { value: "2", text: "Sikayet" },
      ],
    });
    const icerikEl = makeNode({ id: "m_maxlength_5", tagName: "TEXTAREA", value: "" });
    const belediyeWrap = makeNode({ className: "bootstrap-select" });
    const belediyeSel = makeNode({
      id: "ddlBelediyeList",
      value: "",
      options: [
        { value: "", text: "Seçiniz" },
        { value: "3401", text: "Bağcılar Belediye Başkanlığı" },
      ],
      closest(s) { return s === ".bootstrap-select" ? belediyeWrap : null; },
    });
    const ilSel = makeNode({
      id: "ddlIl",
      value: "",
      options: [{ value: "", text: "Seciniz" }],
    });
    belediyeSel.addEventListener("change", () => {
      ilSel.options = [{ value: "", text: "Seciniz" }, { value: "34", text: "ISTANBUL" }];
    });
    const ilceSel = makeNode({
      id: "ddlIlce",
      value: "",
      options: [{ value: "", text: "Seçiniz" }, { value: "341", text: "BAĞCILAR" }],
    });
    const mahSel = makeNode({
      id: "ddlMahalle",
      value: "",
      options: [{ value: "", text: "Seçiniz" }, { value: "3411", text: "MERKEZ MAHALLESİ" }],
    });
    const csbmEl = makeNode({ name: "Model.TalepYer.Csbm", tagName: "INPUT", value: "" });
    const disKapiEl = makeNode({ name: "Model.TalepYer.DisKapiNo", tagName: "INPUT", value: "" });
    const nextBtn1 = makeNode({ textContent: "İleri" });

    globalThis.document = {
      getElementById(id) {
        return {
          m_wizard_form_step_1: step1Div,
          ddlTalepTip: tipSel,
          m_maxlength_5: icerikEl,
          ddlBelediyeList: belediyeSel,
          ddlIl: ilSel,
          ddlIlce: ilceSel,
          ddlMahalle: mahSel,
        }[id] || null;
      },
      querySelector(sel) {
        if (sel.includes("Csbm")) return csbmEl;
        if (sel.includes("DisKapiNo")) return disKapiEl;
        return null;
      },
      querySelectorAll(sel) {
        if (sel.includes('data-wizard-action="next"')) return [nextBtn1];
        return [];
      },
      createElement: makePill,
    };

    const s1Res = JSON.parse(
      await edevletEbel.runAutofill({
        contentType: "ŞİKAYET",
        city: "İSTANBUL",
        district: "BAĞCILAR",
        municipalityCandidates: ["BAĞCILAR BELEDİYE BAŞKANLIĞI"],
        neighborhood: "MERKEZ",
        street: "İstanbul Caddesi",
        doorNo: "12",
        description: "Kaldırım işgali şikayet metni.",
        photoCount: 1,
      })
    );
    assert.equal(s1Res.ok, true);
    assert.equal(s1Res.step, "step1");
    assert.equal(tipSel.value, "2");
    assert.equal(belediyeSel.value, "3401");
    assert.equal(ilSel.value, "34");
    assert.equal(ilceSel.value, "341");
    assert.equal(mahSel.value, "3411");
    assert.equal(csbmEl.value, "İstanbul Caddesi");
    assert.equal(disKapiEl.value, "12");
    assert.equal(nextBtn1.attrs["data-sikayet-highlighted"], "success");

    // 4. Step 2 (#m_wizard_form_step_2 current) fills masked #txtKisiTel, leaves readonly TC/name untouched
    const step2Div = makeNodeWithClass("m-wizard__form-step m-wizard__form-step--current", { id: "m_wizard_form_step_2" });
    let telRaw = "";
    const telEl = makeNode({
      id: "txtKisiTel",
      tagName: "INPUT",
    });
    Object.defineProperty(telEl, "value", {
      get() { return telRaw; },
      set(v) {
        const d = String(v || "").replace(/\D+/g, "");
        telRaw = d.length === 10 ? `(${d.slice(0, 3)}) ${d.slice(3, 6)} ${d.slice(6, 10)}` : String(v || "");
      },
      configurable: true,
    });
    const nextBtn2 = makeNode({ textContent: "İleri" });
    globalThis.document = {
      getElementById(id) {
        if (id === "m_wizard_form_step_2") return step2Div;
        if (id === "txtKisiTel") return telEl;
        return null;
      },
      querySelector() { return null; },
      querySelectorAll(sel) {
        if (sel.includes('data-wizard-action="next"')) return [nextBtn2];
        return [];
      },
      createElement: makePill,
    };

    const s2Res = JSON.parse(await edevletEbel.runAutofill({ phone: "5321234567" }));
    assert.equal(s2Res.ok, true);
    assert.equal(s2Res.step, "step2");
    assert.equal(telEl.value, "(532) 123 4567");
    assert.equal(nextBtn2.attrs["data-sikayet-highlighted"], "success");

    // 5. Step 3 (#m_wizard_form_step_3 current) ignores #txtAciklama, guides #m-dropzone-one -> #btnEkle -> Kaydet
    const step3Div = makeNodeWithClass("m-wizard__form-step m-wizard__form-step--current", { id: "m_wizard_form_step_3" });
    const dropzone = makeNode({ id: "m-dropzone-one" });
    const fileInput = makeNode({ type: "file", files: [] });
    const btnEkle = makeNode({ id: "btnEkle", value: "Ekle" });
    const txtAciklama = makeNode({ id: "txtAciklama", value: "" });
    let submitClicked = false;
    const submitBtn = makeNode({
      id: "xxx",
      textContent: "Kaydet",
      click() { submitClicked = true; },
    });
    globalThis.document = {
      getElementById(id) {
        return {
          m_wizard_form_step_3: step3Div,
          "m-dropzone-one": dropzone,
          btnEkle,
          txtAciklama,
        }[id] || null;
      },
      querySelector(sel) {
        if (sel.includes('input[type="file"]')) return fileInput;
        return null;
      },
      querySelectorAll(sel) {
        if (sel.includes('data-wizard-action="submit"')) return [submitBtn];
        return [];
      },
      createElement: makePill,
    };

    const s3Res = JSON.parse(await edevletEbel.runAutofill({ description: "Asla dosya açıklamasına yazılmasın", photoCount: 1 }));
    assert.equal(s3Res.step, "step3");
    assert.equal(txtAciklama.value, "");
    assert.equal(dropzone.attrs["data-sikayet-highlighted"], "photo");

    fileInput.files = [{ name: "foto.jpg" }];
    fileInput.dispatchEvent({ type: "change" });
    assert.equal(dropzone.attrs["data-sikayet-highlighted"], undefined);
    assert.equal(btnEkle.attrs["data-sikayet-highlighted"], "photo");

    btnEkle.dispatchEvent({ type: "click" });
    assert.equal(btnEkle.attrs["data-sikayet-highlighted"], undefined);
    assert.equal(submitBtn.attrs["data-sikayet-highlighted"], "success");
    assert.equal(submitClicked, false);
  } finally {
    edevletEbel.stopStepWatcher();
  }
});

test("edevlet_ebelediye probes duplicate municipalities against #ddlIl, selects matching city, and resets when none match", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const makeNode = (cls, extra = {}) => {
    const listeners = {};
    return {
      style: {},
      attrs: {},
      dataset: {},
      className: cls || "",
      previousElementSibling: null,
      parentNode: {
        insertBefore(pill, ref) {
          ref.previousElementSibling = pill;
          pill.__owner = ref;
        },
      },
      classList: { contains(c) { return String(this.className || "").split(/\s+/).includes(c); } },
      setAttribute(k, v) { this.attrs[k] = v; },
      removeAttribute(k) { delete this.attrs[k]; },
      addEventListener(ev, fn) { (listeners[ev] ||= []).push(fn); },
      dispatchEvent(ev) { (listeners[ev.type] || []).forEach((fn) => fn(ev)); },
      focus() {},
      scrollIntoView() {},
      getBoundingClientRect() { return { width: 120, height: 36 }; },
      ...extra,
    };
  };
  const makePill = () => ({
    className: "",
    textContent: "",
    style: {},
    classList: { contains: () => false },
    remove() {},
  });

  const step1Div = makeNode("m-wizard__form-step m-wizard__form-step--current", { id: "m_wizard_form_step_1" });
  const tipSel = makeNode("", {
    id: "ddlTalepTip",
    value: "",
    options: [
      { value: "", text: "Seçiniz" },
      { value: "2", text: "Sikayet" },
    ],
  });
  const icerikEl = makeNode("", { id: "m_maxlength_5", tagName: "TEXTAREA", value: "" });
  const belediyeWrap = makeNode("bootstrap-select");
  const ilSel = makeNode("", { id: "ddlIl", value: "", options: [{ value: "", text: "Seçiniz" }] });
  const ilceSel = makeNode("", { id: "ddlIlce", value: "", options: [{ value: "", text: "Seçiniz" }] });
  const mahSel = makeNode("", { id: "ddlMahalle", value: "", options: [{ value: "", text: "Seçiniz" }] });
  const nextBtn = makeNode("", { textContent: "İleri" });

  let currentBelediye = "";
  const belediyeSel = makeNode("", {
    id: "ddlBelediyeList",
    options: [
      { value: "", text: "Seçiniz" },
      { value: "1001", text: "Gölbaşı Belediye Başkanlığı" },
      { value: "2002", text: "Gölbaşı Belediye Başkanlığı" },
    ],
    closest(s) { return s === ".bootstrap-select" ? belediyeWrap : null; },
  });
  Object.defineProperty(belediyeSel, "value", {
    get() { return currentBelediye; },
    set(v) {
      currentBelediye = String(v || "");
      if (currentBelediye === "1001") {
        ilSel.options = [{ value: "", text: "Seçiniz" }, { value: "02", text: "ADIYAMAN" }];
        ilceSel.options = [{ value: "", text: "Seçiniz" }, { value: "0201", text: "GÖLBAŞI" }];
        mahSel.options = [{ value: "", text: "Seçiniz" }, { value: "02011", text: "YAVUZ SELİM" }];
      } else if (currentBelediye === "2002") {
        ilSel.options = [{ value: "", text: "Seçiniz" }, { value: "06", text: "ANKARA" }];
        ilceSel.options = [{ value: "", text: "Seçiniz" }, { value: "0601", text: "GÖLBAŞI" }];
        mahSel.options = [{ value: "", text: "Seçiniz" }, { value: "06011", text: "BAHÇELİEVLER" }];
      } else {
        ilSel.options = [{ value: "", text: "Seçiniz" }];
        ilceSel.options = [{ value: "", text: "Seçiniz" }];
        mahSel.options = [{ value: "", text: "Seçiniz" }];
      }
      ilSel.value = "";
      ilceSel.value = "";
      mahSel.value = "";
    },
    configurable: true,
  });

  globalThis.location = { hostname: "isteksikayet.belediye.gov.tr", pathname: "/EDevletTalep" };
  globalThis.document = {
    getElementById(id) {
      return {
        m_wizard_form_step_1: step1Div,
        ddlTalepTip: tipSel,
        m_maxlength_5: icerikEl,
        ddlBelediyeList: belediyeSel,
        ddlIl: ilSel,
        ddlIlce: ilceSel,
        ddlMahalle: mahSel,
      }[id] || null;
    },
    querySelector() { return null; },
    querySelectorAll(sel) {
      if (sel.includes('data-wizard-action="next"')) return [nextBtn];
      return [];
    },
    createElement: makePill,
  };

  try {
    // 1. Ankara Gölbaşı -> probes 1001 (Adıyaman, skip), selects 2002 (Ankara, match!)
    const okRes = JSON.parse(
      await edevletEbel.runAutofill({
        contentType: "ŞİKAYET",
        city: "ANKARA",
        district: "GÖLBAŞI",
        municipalityCandidates: ["GÖLBAŞI BELEDİYE BAŞKANLIĞI"],
        neighborhood: "BAHÇELİEVLER",
        description: "Kaldırım işgali hakkında başvuru.",
      })
    );
    assert.equal(okRes.ok, true);
    assert.equal(belediyeSel.value, "2002");
    assert.equal(ilSel.value, "06");
    assert.equal(ilceSel.value, "0601");
    assert.equal(mahSel.value, "06011");
    assert.equal(nextBtn.attrs["data-sikayet-highlighted"], "success");

    // 2. Non-matching city (İZMİR) -> tries both, finds neither, RESETS municipality to ""!
    const missRes = JSON.parse(
      await edevletEbel.runAutofill({
        contentType: "ŞİKAYET",
        city: "İZMİR",
        district: "GÖLBAŞI",
        municipalityCandidates: ["GÖLBAŞI BELEDİYE BAŞKANLIĞI"],
        description: "Kaldırım işgali hakkında başvuru.",
      })
    );
    assert.equal(missRes.ok, false);
    assert.equal(belediyeSel.value, "");
    assert.equal(missRes.fields.find((f) => f.key === "municipality").status, "ambiguous");
  } finally {
    edevletEbel.stopStepWatcher();
  }
});

test("release hardening: duplicate municipality waits for fresh province options", async () => {
  const candidates = [
    { text: "GOLBASI BELEDIYE BASKANLIGI", value: "wrong" },
    { text: "GOLBASI BELEDIYE BASKANLIGI", value: "correct" },
  ];
  const province = {options: [{text: "ANKARA", value: "06"}]};
  const timers = [];
  const municipality = {
    value: "", options: candidates,
    dispatchEvent() {
      const city = this.value === "wrong" ? "ADIYAMAN" : "ANKARA";
      timers.push(setTimeout(() => {
        province.options = [{text: city, value: city === "ANKARA" ? "06" : "02"}];
      }, 800));
    },
  };
  try {
    const result = await edevletEbel.resolveAmbiguousMunicipalityByCity(municipality, province, candidates, "ANKARA");
    assert.equal(result.status, "filled");
    assert.equal(municipality.value, "correct", "must not accept previous province for a new municipality");
  } finally { timers.forEach(clearTimeout); }
});

/**
 * The last step of 112 as the site builds it: the page scrolls itself to its
 * title, the send button stays disabled until the CAPTCHA is solved, and the
 * words next to a box open a window instead of ticking it.
 */
function make112LastStep() {
  const page = { scroll: 0, dialog: null, arrow: null, touched: [] };
  const byId = {};
  const place = (el, top, height) => {
    el.getBoundingClientRect = () => ({
      top: top - page.scroll,
      bottom: top + height - page.scroll,
    });
    el.scrollIntoView = () => { page.scroll = Math.max(0, top + height / 2 - 300); };
    return el;
  };
  const make = (top = 0, height = 40, extra = {}) => place({
    attrs: {},
    style: {},
    previousElementSibling: null,
    offsetParent: {},
    querySelectorAll: () => [],
    getAttribute(k) { return this.attrs[k] ?? null; },
    setAttribute(k, v) { this.attrs[k] = v; },
    removeAttribute(k) { delete this.attrs[k]; },
    parentNode: {
      insertBefore(pill, el) {
        el.previousElementSibling = pill;
        pill.owner = el;
      },
    },
    ...extra,
  }, top, height);
  const labels = [
    "KVKK Aydınlatma Metnini okudum",
    "Açık Rıza Metnini okudum, kabul ediyorum",
    "Verdiğim bilgilerin doğruluğunu kabul ediyorum",
  ];
  page.rows = labels.map((textContent, i) => make(1200 + i * 60, 50, { textContent }));
  page.boxes = page.rows.map((row, i) => ({
    id: "kvkk" + (i + 1),
    checked: false,
    dataset: {},
    offsetParent: null, // `hidden` on the site
    closest: () => row,
    addEventListener() {},
  }));
  page.captcha = make(1420, 78);
  page.token = { value: "" };
  page.submit = make(1600, 48, { textContent: "İhbarı Gönder", disabled: true });
  for (const id of ["name", "surname", "identityNumber", "phoneNumber", "email", "address"]) {
    byId[id] = make(200, 40, { tagName: "INPUT", value: "", focus() {}, dispatchEvent() {} });
  }
  page.boxes.forEach((box) => { byId[box.id] = box; });
  byId["h-captcha"] = page.captcha;
  const marked = () => [...page.rows, page.captcha, page.submit]
    .filter((el) => "data-sikayet-highlighted" in el.attrs);
  page.marked = marked;
  page.isInView = (el) => {
    const { top, bottom } = el.getBoundingClientRect();
    return top >= 0 && bottom <= 600;
  };

  globalThis.innerHeight = 600;
  globalThis.innerWidth = 400;
  globalThis.__sikayetScrollWatched = false;
  globalThis.location = { pathname: "/ihbar-olustur/kisisel-bilgiler", hostname: "ihbar.ng112.gov.tr" };
  globalThis.document = {
    getElementById: (id) => byId[id] || null,
    querySelector: () => null,
    querySelectorAll(sel) {
      if (sel.includes("h-captcha-response")) return [page.token];
      if (sel.includes("ant-btn-primary")) return [page.submit];
      if (sel === '[data-sikayet-highlighted="warn"]') {
        return marked().filter((el) => el.attrs["data-sikayet-highlighted"] === "warn");
      }
      if (sel === "[data-sikayet-highlighted]") return marked();
      return [];
    },
    elementFromPoint: () => ({ closest: () => page.dialog }),
    addEventListener(type, fn) { if (type === "touchmove") page.touched.push(fn); },
    body: { appendChild(el) { page.arrow = el; } },
    createElement() {
      const node = {
        className: "",
        style: {},
        classList: { contains: (c) => node.className === c },
        addEventListener(_, fn) {
          node.tap = () => fn({ preventDefault() {}, stopPropagation() {} });
        },
        remove() {
          if (node.owner?.previousElementSibling === node) node.owner.previousElementSibling = null;
          if (page.arrow === node) page.arrow = null;
        },
      };
      return node;
    },
  };
  /** The user moves the page with a finger. */
  page.drag = (to) => {
    page.touched.forEach((fn) => fn());
    page.scroll = to;
  };
  page.wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
  page.fill = () => ihbar112.runAutofill({
    firstName: "Deniz",
    lastName: "Yılmaz",
    identityNumber: "10000000146",
    phone: "5321234567",
    email: "deniz@example.com",
    personalAddress: "İSTANBUL BEŞİKTAŞ",
  });
  return page;
}

test("ihbar112 leads through the approvals, hCaptcha and the send button, although the page scrolls itself up", async () => {
  const page = make112LastStep();
  try {
    await page.fill();
    page.scroll = 0; // the site's own scroll to its title, right after opening
    await page.wait(1000);
    assert.ok(page.isInView(page.rows[0]));

    // One box after the other; nobody tells the script that one was ticked.
    for (let i = 0; i < 3; i++) {
      assert.deepEqual(page.marked(), [page.rows[i]]);
      page.boxes[i].checked = true;
      await page.wait(450);
    }

    // The send button is still disabled, but that is not the next step.
    assert.deepEqual(page.marked(), [page.captcha]);
    assert.ok(page.isInView(page.captcha));

    page.token.value = "solved-by-the-user";
    page.submit.disabled = false;
    await page.wait(450);
    assert.deepEqual(page.marked(), [page.submit]);

    // An expired CAPTCHA has to be solved again.
    page.token.value = "";
    page.submit.disabled = true;
    await page.wait(450);
    assert.deepEqual(page.marked(), [page.captcha]);
  } finally {
    ihbar112.stopStepWatcher();
    guide.clearGuides();
  }
});

test("an arrow shows the way to a step that is out of view", async () => {
  const page = make112LastStep();
  try {
    await page.fill();
    await page.wait(350);
    assert.equal(page.arrow, null);

    page.drag(0);
    await page.wait(650);
    assert.equal(page.scroll, 0); // the page stays where the user put it
    assert.match(page.arrow.textContent, /^↓/);
    page.drag(2500);
    await page.wait(350);
    assert.match(page.arrow.textContent, /^↑/);

    page.arrow.tap();
    await page.wait(350);
    assert.ok(page.isInView(page.rows[0]));
    assert.equal(page.arrow, null);

    // Behind the KVKK window there is nothing to point to.
    page.drag(0);
    page.dialog = { contains: () => false };
    await page.wait(650);
    assert.equal(page.arrow, null);
    assert.equal(page.scroll, 0);
    // In the site's flex rows a layer of its own would lift the text over it.
    assert.doesNotMatch(page.rows[0].previousElementSibling.style.cssText, /z-index/);
  } finally {
    ihbar112.stopStepWatcher();
    guide.clearGuides();
  }
});

/** An input that takes and gives up the focus as in a browser. */
function focusable(name = "", tag = "INPUT") {
  return {
    tagName: tag,
    type: "text",
    name,
    value: "",
    style: {},
    attrs: {},
    modeWhenFocused: undefined,
    focus() {
      this.modeWhenFocused = this.attrs.inputmode;
      document.activeElement = this;
    },
    blur() {
      if (document.activeElement === this) document.activeElement = null;
    },
    getAttribute(k) { return this.attrs[k] ?? null; },
    setAttribute(k, v) { this.attrs[k] = v; },
    removeAttribute(k) { delete this.attrs[k]; },
    dispatchEvent() {},
    addEventListener() {},
    scrollIntoView() {},
    closest() { return null; },
  };
}

test("no field stays selected after filling, so the keyboard does not come up", async () => {
  globalThis.Event = class Event { constructor(t) { this.type = t; } };
  const noKeyboard = (inputs) => {
    assert.equal(document.activeElement ?? null, null);
    for (const el of inputs) {
      assert.equal(el.modeWhenFocused, "none", "the keyboard may not even flash");
      assert.equal(el.attrs.inputmode, undefined, "the user's own tap opens it again");
    }
  };

  // CİMER, which reports on its own.
  const names = ["TcKimlikNo", "Ad", "Soyad", "DogumTarihi", "CepTelefonu"];
  const cimerInputs = names.map((n) => focusable("Vatandas." + n));
  globalThis.location = { hostname: "www.cimer.gov.tr", pathname: "/" };
  globalThis.document = {
    querySelector: (sel) => cimerInputs.find((el) => sel.includes(`name="${el.name}"`)) || null,
    querySelectorAll: (sel) => (sel === "input" ? cimerInputs : []),
  };
  await cimer.runAutofill({
    tc: "10000000146", firstName: "Deniz", lastName: "Yılmaz",
    birthDateIso: "1992-03-05", phone: "5321234567",
  });
  assert.equal(cimerInputs[4].value, "5321234567");
  noKeyboard(cimerInputs);

  // A site with the shared report; its last field is a text.
  const byId = { Ad: focusable(), Soyad: focusable(), KonuAciklamasi: focusable("", "TEXTAREA") };
  globalThis.document = {
    getElementById: (id) => byId[id] || null,
    querySelector: (sel) => (sel.includes("#Ad") ? byId.Ad : null),
    querySelectorAll: () => [],
    createElement: () => ({ className: "", textContent: "", style: {}, remove() {} }),
  };
  await universal.runAutofill({
    firstName: "Deniz", lastName: "Yılmaz", description: "Kaldırım işgali şikayet metni.", photoCount: 0,
  });
  assert.equal(byId.KonuAciklamasi.value, "Kaldırım işgali şikayet metni.");
  noKeyboard(Object.values(byId));
});

test("letting go of the fields never interrupts what the user types", () => {
  let tap = null;
  globalThis.__sikayetFocus = undefined;
  globalThis.document = {
    addEventListener: (type, listener) => { if (type === "pointerdown") tap = listener; },
  };
  const ours = focusable();
  const theirs = focusable();
  ours.setAttribute("inputmode", "numeric");
  guide.focusQuietly(ours);
  assert.equal(ours.attrs.inputmode, "none");
  tap({ isTrusted: true, target: theirs });
  theirs.focus();
  guide.letGo();
  assert.equal(document.activeElement, theirs);
  assert.equal(ours.attrs.inputmode, "numeric");

  // A tap on a field that we are filling gives it its keyboard back at once.
  guide.focusQuietly(ours);
  tap({ isTrusted: true, target: ours });
  assert.equal(ours.attrs.inputmode, "numeric");
  guide.letGo();
  assert.equal(document.activeElement, ours);

  // A tap of the page's own script is not the user's.
  guide.focusQuietly(theirs);
  tap({ isTrusted: false, target: theirs });
  guide.letGo();
  assert.equal(document.activeElement, null);
});

test("every form script selects fields only through the shared, quiet way", () => {
  const dir = new URL("../../assets/adapters/", import.meta.url);
  for (const file of readdirSync(dir).filter((f) => f.endsWith(".js") && f !== "form_guide.js")) {
    const source = readFileSync(new URL(file, dir), "utf8");
    assert.doesNotMatch(source, /\.focus\(\)/, file);
    assert.match(source, /guide\.focusQuietly\(/, file);
    assert.match(source, /run\.report\(|guide\.letGo\(/, file);
  }
});
