// Real Node.js unit & DOM-simulation tests for bridge360.js and ihbar_112.js
// Run with: node --test test/adapters/js_adapters_test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const besiktas = require("../../assets/adapters/bridge360.js");
const ihbar112 = require("../../assets/adapters/ihbar_112.js");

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
    skipNeighborhood: true,
    extraAddress: "Metro çıkışı yanı",
    description: "Kaldırım işgali şikayet metni.",
    autoCheckConsents: true,
    photoCount: 0,
  });
  const parsed = JSON.parse(raw);
  assert.equal(parsed.ok, true);
  assert.equal(kvkk1.checked, true);
  assert.equal(kvkk2.checked, true);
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

test("besiktas pickBestStreetOption resolves 'büyükdere cd' -> 'BÜYÜKDERE CADDESİ'", () => {
  const options = ["BÜYÜKDERE SOKAK", "BÜYÜKDERE CADDESİ", "BÜYÜKDERE ÇIKMAZI"];
  const res = besiktas.pickBestStreetOption("büyükdere cd", options);
  assert.equal(res.status, "matched");
  assert.equal(res.matchedText, "BÜYÜKDERE CADDESİ");
  assert.equal(res.index, 1);
});

test("besiktas pickBestStreetOption flags ambiguity when type is omitted", () => {
  const options = ["BÜYÜKDERE SOKAK", "BÜYÜKDERE CADDESİ"];
  const res = besiktas.pickBestStreetOption("büyükdere", options);
  assert.equal(res.status, "ambiguous");
  assert.equal(res.index, -1);
  assert.equal(res.candidates.length, 2);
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
  assert.equal(parsed.fields.find((f) => f.key === "consents").status, "missing");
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
  assert.equal(els.kvkk1.checked, true);
  assert.equal(els.kvkk2.checked, true);
  assert.equal(els.kvkk3.checked, true);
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
