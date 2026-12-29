(function (globalScope) {
  "use strict";

  const MIN_DESCRIPTION_LENGTH = 50;
  const MAX_DESCRIPTION_LENGTH = 3000;
  // How long İl may take: the page starts, then loads its lists.
  const PAGE_START_TIMEOUT_MS = 25000;
  const LIST_TIMEOUT_MS = 10000;
  const MIN_ADDRESS_LENGTH = 10;
  const MAX_PHOTO_BYTES = 15 * 1024 * 1024;
  const ALLOWED_PHOTO_EXT = /\.(jpe?g|png)$/i;
  const ALLOWED_PHOTO_MIMES = new Set(["image/jpeg", "image/jpg", "image/png"]);

  // Loaded before this script by the app; Node tests load it here.
  const guide = globalScope.__sikayetGuide || require("./form_guide.js");
  const { highlightField, clearElementGuide, clearGuides, goTo } = guide;
  const { normAscii } = guide;

  function messageBridge() {
    return globalScope.__sikayetBridge ||
      (typeof module !== "undefined" && module.exports ? globalScope.SikayetBridge : null);
  }

  function sleep(ms) {
    return new Promise((r) => setTimeout(r, ms));
  }

  function highlightNextButton(message) {
    if (typeof document === "undefined") return null;
    const btn = Array.from(
      document.querySelectorAll('button[type="submit"], button.ant-btn-primary')
    ).find((b) => normAscii(b.textContent).includes("DEVAM ET"));
    if (!btn) return null;
    highlightField(btn, message, "success");
    goTo(btn);
    return btn;
  }

  function isCaptchaSolved() {
    if (typeof document !== "undefined" && typeof document.querySelectorAll === "function") {
      const responses = document.querySelectorAll(
        'textarea[name="h-captcha-response"], input[name="h-captcha-response"]'
      );
      for (const el of Array.from(responses)) {
        if (String(el && el.value ? el.value : "").trim().length > 0) {
          return true;
        }
      }
      const iframes = document.querySelectorAll("iframe[data-hcaptcha-response]");
      for (const iframe of Array.from(iframes)) {
        const attr = String(iframe.getAttribute?.("data-hcaptcha-response") || "").trim();
        if (attr.length > 0) return true;
      }
    }
    if (globalScope.hcaptcha && typeof globalScope.hcaptcha.getResponse === "function") {
      try {
        if (String(globalScope.hcaptcha.getResponse() || "").trim().length > 0) {
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  function findSubmitButton() {
    if (typeof document === "undefined" || typeof document.querySelectorAll !== "function") {
      return null;
    }
    const candidates = Array.from(
      document.querySelectorAll('button[type="submit"], button.ant-btn-primary')
    );
    for (const el of candidates) {
      const txt = normAscii(el.textContent || el.value || "");
      if (!txt || /(GERI|IPTAL|DEVAM)/.test(txt)) continue;
      if (txt.includes("IHBARI GONDER") || /\bGONDER\b/.test(txt)) {
        return el;
      }
    }
    return null;
  }

  function isElementVisible(el) {
    if (!el) return false;
    if (el.style) {
      if (el.style.display === "none" || el.style.visibility === "hidden") {
        return false;
      }
    }
    if (el.classList && typeof el.classList.contains === "function") {
      if (el.classList.contains("ant-hidden")) return false;
    }
    if ("offsetParent" in el && el.offsetParent === null) {
      return false;
    }
    return true;
  }

  function hashConsentText(raw) {
    const clean = normAscii(raw || "").replace(/\s+/g, " ").trim();
    if (!clean) return "";
    let h1 = 0x811c9dc5;
    let h2 = 0x01000193;
    for (let i = 0; i < clean.length; i++) {
      const c = clean.charCodeAt(i);
      h1 ^= c;
      h1 = Math.imul(h1, 0x01000193) >>> 0;
      h2 ^= c + i;
      h2 = Math.imul(h2, 0x85ebca6b) >>> 0;
    }
    return (
      h1.toString(16).padStart(8, "0") +
      "-" +
      h2.toString(16).padStart(8, "0") +
      "-" +
      clean.length
    );
  }

  function isDeclarationText(text) {
    const norm = normAscii(text || "");
    if (!norm) return false;
    return /(DOGRULUGUNU|DOGRU OLDUGUNU|DOGRUDUR|GERCEGE|ASILSIZ|SORUMLULUK|SORUMLULUGU|BEYAN EDERIM|TAAHHUT|CEZAI)/.test(
      norm
    );
  }

  function isRememberableKvkkLabel(text) {
    const norm = normAscii(text || "");
    if (!norm) return false;
    const hasKvkk =
      norm.includes("KVKK") ||
      norm.includes("AYDINLATMA") ||
      norm.includes("KISISEL VERI") ||
      norm.includes("6698") ||
      norm.includes("ACIK RIZA") ||
      norm.includes("GIZLILIK");
    if (!hasKvkk) return false;
    return !isDeclarationText(text);
  }

  function extractCheckboxConsentMeta(box, fallbackKey) {
    let container =
      (box.closest &&
        box.closest(".ant-checkbox-wrapper, label, .ant-form-item, .form-group")) ||
      box.parentElement ||
      box;
    let labelText = String(container?.textContent || "")
      .replace(/\s+/g, " ")
      .trim();

    if (
      labelText.length < 8 &&
      box.id &&
      typeof document !== "undefined" &&
      document.querySelector
    ) {
      const forLbl = document.querySelector('label[for="' + box.id + '"]');
      if (forLbl && String(forLbl.textContent || "").trim().length >= 8) {
        container = forLbl;
        labelText = String(forLbl.textContent || "").replace(/\s+/g, " ").trim();
      }
    }

    if (labelText.length < 8) {
      let cur = box.parentElement;
      let steps = 0;
      while (cur && steps < 3) {
        const tag = String(cur.tagName || "").toUpperCase();
        if (tag === "FORM" || tag === "BODY") break;
        const t = String(cur.textContent || "").replace(/\s+/g, " ").trim();
        if (t.length >= 8) {
          container = cur;
          labelText = t;
          break;
        }
        cur = cur.parentElement;
        steps++;
      }
    }

    const links = container?.querySelectorAll
      ? Array.from(container.querySelectorAll("a[href]"))
          .map((a) => String(a.getAttribute?.("href") || a.href || "").trim())
          .filter(Boolean)
          .join("|")
      : "";
    const combined = links ? labelText + " | " + links : labelText;
    const textHash = hashConsentText(combined);
    const key = box.id || box.name || fallbackKey || "kvkk";
    const isDeclaration = isDeclarationText(labelText);
    return {
      key: String(key),
      container,
      labelText,
      labelPreview: labelText.slice(0, 80),
      textHash,
      isDeclaration,
      rememberable: Boolean(textHash && isRememberableKvkkLabel(labelText)),
    };
  }

  /** On this site a tap on the words only opens the text; the square ticks it. */
  function consentMessage(meta) {
    if (meta.isDeclaration) return "⚠️ Bilgilerin doğruluğunu onaylayan kareyi işaretleyin";
    return meta.rememberable
      ? "⚠️ KVKK / Açık Rıza için soldaki kareyi işaretleyin (sonraki ihbarlarda hatırlanır)"
      : "⚠️ Soldaki kareyi işaretleyin";
  }

  function getStep3Checkboxes() {
    if (typeof document === "undefined") return [];
    const seen = [];
    for (const id of ["kvkk1", "kvkk2", "kvkk3"]) {
      const el = document.getElementById && document.getElementById(id);
      if (el && !seen.includes(el)) seen.push(el);
    }
    if (typeof document.querySelectorAll === "function") {
      const all = Array.from(document.querySelectorAll('input[type="checkbox"]'));
      for (const el of all) {
        if (!seen.includes(el) && isElementVisible(el)) seen.push(el);
      }
    }
    return seen;
  }

  function findVisibleValidationError() {
    if (typeof document === "undefined" || typeof document.querySelectorAll !== "function") {
      return null;
    }
    const errNodes = Array.from(
      document.querySelectorAll(
        '.ant-form-item-explain-error, .ant-alert-error, [role="alert"], .ant-message-error'
      )
    );
    for (const el of errNodes) {
      if (!isElementVisible(el)) continue;
      const errText = String(el.textContent || "").replace(/\s+/g, " ").trim();
      if (!errText) continue;
      const container =
        (el.closest && el.closest(".ant-form-item")) || el.parentElement || el;
      return {
        element: container,
        message: "⚠️ Sayfa uyarısı: " + errText,
        pageText: errText,
      };
    }
    const invalidInputs = Array.from(
      document.querySelectorAll('input[aria-invalid="true"], textarea[aria-invalid="true"]')
    );
    for (const el of invalidInputs) {
      if (!isElementVisible(el)) continue;
      const container =
        (el.closest && el.closest(".ant-form-item")) || el.parentElement || el;
      return {
        element: container,
        message: "⚠️ Bu alandaki değeri kontrol edin",
        pageText: "",
      };
    }
    return null;
  }

  function findPageIssue() {
    const valErr = findVisibleValidationError();
    if (valErr) return valErr;

    if (typeof document !== "undefined" && typeof document.querySelectorAll === "function") {
      const warned = Array.from(
        document.querySelectorAll('[data-sikayet-highlighted="warn"]')
      );
      for (const el of warned) {
        if (!isElementVisible(el) || guide.isLedTo(el)) continue;
        const msg =
          el.previousElementSibling &&
          el.previousElementSibling.textContent
            ? String(el.previousElementSibling.textContent).trim()
            : "⚠️ İşaretli alandaki eksik/hatayı düzeltin";
        return { element: el, message: msg, pageText: "" };
      }
    }

    if (detectCurrentStep() === "step3") {
      const boxes = getStep3Checkboxes();
      for (let i = 0; i < boxes.length; i++) {
        const box = boxes[i];
        if (!box.checked) {
          const meta = extractCheckboxConsentMeta(box, "kvkk_" + i);
          return {
            element: meta.container || box,
            message: consentMessage(meta),
            pageText: meta.labelPreview,
          };
        }
      }
    }

    return null;
  }

  /** What only the user can do, one step after the other. */
  function highlightCaptchaBox() {
    if (typeof document === "undefined") return null;
    return guide.leadToSubmit({
      findIssue: findPageIssue,
      findCaptcha() {
        return (
          document.getElementById("h-captcha") ||
          document.querySelector('iframe[src*="hcaptcha"]')?.parentElement ||
          document.querySelector(".h-captcha")
        );
      },
      isSolved: isCaptchaSolved,
      findSubmit: findSubmitButton,
      captchaMessage: "🤖 hCaptcha doğrulamasını tamamlayın",
      submitMessage: '✅ Doğrulama tamamlandı — "İhbarı Gönder" butonuna basın',
      disabledMessage:
        "⚠️ Gönder butonu henüz aktif değil — sayfadaki eksik alanları ve onay kutularını tamamlayın",
    });
  }

  function setReactInputValue(input, value) {
    if (!input || value === undefined || value === null || value === "") return false;
    writeReactInput(input, value);
    return true;
  }

  function writeReactInput(input, value) {
    guide.focusQuietly(input);
    if (typeof FocusEvent !== "undefined") {
      input.dispatchEvent(new FocusEvent("focus", { bubbles: true }));
    }

    const proto =
      input.tagName.toUpperCase() === "TEXTAREA"
        ? globalScope.HTMLTextAreaElement?.prototype
        : globalScope.HTMLInputElement?.prototype;
    const nativeSetter =
      proto && Object.getOwnPropertyDescriptor(proto, "value")?.set;

    if (nativeSetter) nativeSetter.call(input, String(value));
    else input.value = String(value);

    input.dispatchEvent(new Event("input", { bubbles: true }));
    input.dispatchEvent(new Event("change", { bubbles: true }));
    input.dispatchEvent(new Event("blur", { bubbles: true }));
  }

  /**
   * Dismisses ONLY the known "HAYAT 112 Mobil Uygulaması Yayında!" splash modal.
   * S-24: never touches confirmation dialogs or unknown modals.
   */
  async function dismissSplashModal() {
    if (typeof document === "undefined") return;
    for (let i = 0; i < 6; i++) {
      const modal = document.querySelector('.ant-modal[role="dialog"], .ant-modal');
      if (!modal) return;

      const modalText = normAscii(modal.textContent || "");
      const isKnownSplash =
        modalText.includes("HAYAT 112") ||
        modalText.includes("MOBIL UYGULAMASI YAYINDA");
      const isConfirmationModal =
        modalText.includes("EMIN MISINIZ") ||
        modalText.includes("ONAYLIYOR") ||
        modalText.includes("IPTAL ET") ||
        modalText.includes("SILMEK");
      if (!isKnownSplash || isConfirmationModal) {
        return;
      }

      // Optional "Bir daha gösterme" checkbox inside the known announcement modal only
      const cb = modal.querySelector('input[type="checkbox"]');
      if (cb && !cb.checked) cb.click();

      const dismissBtn = Array.from(modal.querySelectorAll("button")).find((b) =>
        normAscii(b.textContent).includes("DEVAM ET")
      );
      if (dismissBtn) {
        dismissBtn.click();
        await sleep(400);
        return;
      }
      const closeBtn = modal.querySelector("button.ant-btn-circle, button.ant-modal-close");
      if (closeBtn) {
        closeBtn.click();
        await sleep(400);
        return;
      }
      await sleep(200);
    }
  }

  async function waitUntilEnabled(id, timeoutMs) {
    const deadline = Date.now() + (timeoutMs || 6000);
    while (Date.now() < deadline) {
      const el = document.getElementById(id);
      if (el && !el.disabled) {
        const wrapper = el.closest(".ant-select");
        if (!wrapper || !wrapper.classList.contains("ant-select-disabled")) {
          return el;
        }
      }
      await sleep(180);
    }
    return document.getElementById(id);
  }

  /** The open list that belongs to this input. */
  function ownDropdown(input) {
    const list = document.getElementById(input.id + "_list");
    return list?.closest?.(".ant-select-dropdown");
  }

  function getVisibleAntDropdownOptions(input) {
    // A closing list of another field may still be visible, so the own one wins.
    const own = ownDropdown(input);
    if (own?.classList.contains("ant-select-dropdown-hidden")) return [];
    const dropdowns = Array.from(document.querySelectorAll(".ant-select-dropdown")).filter(
      (d) => !d.classList.contains("ant-select-dropdown-hidden") && d.offsetParent !== null
    );
    const scope = own || (dropdowns.length > 0 ? dropdowns[dropdowns.length - 1] : document);
    const raw = Array.from(scope.querySelectorAll(".ant-select-item-option"));
    const seen = new Set();
    const out = [];
    for (const opt of raw) {
      if (opt.classList?.contains("ant-select-item-option-disabled")) continue;
      const text = (opt.getAttribute("title") || opt.textContent || "").trim();
      const key = normAscii(text);
      if (key && !seen.has(key)) {
        seen.add(key);
        out.push({ el: opt, text });
      }
    }
    return out;
  }

  /** Text of the chosen option; null when this page version doesn't show it. */
  function selectedAntText(container) {
    const value =
      container.querySelector?.(".ant-select-selector .ant-select-selection-item") ||
      container.querySelector?.(".ant-select-selection-item") ||
      container.querySelector?.(".ant-select-content-has-value");
    if (value) {
      return (value.getAttribute?.("title") || value.textContent || "").trim();
    }
    const known = container.querySelector?.(".ant-select-selector, .ant-select-content");
    return known ? "" : null;
  }

  /**
   * Selects a value from 112's Ant Design <Select showSearch> by input ID
   * (cityDropdown, districtDropdown, neighboorhoodDropdown, streetDropdown).
   *
   * The official page arrives as finished HTML: its fields look ready before its
   * own code runs, and are then replaced by new ones. So every try looks the
   * field up again, and the tries go on until the page answers or time is up.
   */
  async function selectAntComboboxById(inputId, rawQuery, isStreet, timeoutMs) {
    if (!rawQuery) return { status: "skipped", element: null };
    const name = isStreet
      ? guide.parseStreetCanonical(rawQuery).core
      : guide.normalizePlace(rawQuery);
    // Virtualized list requires typing to filter off-screen options! The page
    // finds whole pieces only, so similar names need shorter searches.
    const longWords = name.split(" ").filter((w) => w.length >= 3).sort((a, b) => b.length - a.length);
    const searches = [
      ...new Set([
        name || normAscii(rawQuery),
        ...guide.otherNames(rawQuery, isStreet),
        rawQuery.toLocaleLowerCase("tr-TR"),
        ...longWords.slice(0, 2),
        name.replace(/ /g, "").slice(0, 4),
      ]),
    ].filter(Boolean);
    const seen = new Set();
    const deadline = Date.now() + timeoutMs;
    let container = null;
    let clickedText = "";
    let unconfirmedClicks = 0;
    let failure = null;
    let isReplaced = false;

    for (let attempt = 0; attempt === 0 || Date.now() < deadline; attempt++) {
      if (attempt > 0) {
        await dismissSplashModal();
        await sleep(200);
        const step = detectCurrentStep();
        if (step !== "unknown" && step !== "step1") break; // the user moved on
      }
      const input = await waitUntilEnabled(inputId, 6000);
      if (!input) {
        return { status: "missing", detail: inputId + " bulunamadı", element: null };
      }
      container = input.closest(".ant-select") || input.parentElement || input;
      if (input.disabled) {
        failure = { status: "missing", detail: "Üst alan seçilmeden aktif olmadı" };
        continue;
      }
      const present = selectedAntText(container);
      if (present) {
        const isWanted =
          present === clickedText ||
          guide.matchAddress(rawQuery, [present], isStreet).status === "matched";
        if (isWanted) return { status: "filled", detail: present, element: container };
        isReplaced = true;
        // Chosen by the user in the meantime: never fight it.
        if (attempt > 0) {
          return { status: "missing", detail: "Sayfada seçili: " + present, element: container };
        }
      }

      // Open combobox; the page selects its search field itself
      guide.quiet(input);
      container.dispatchEvent(new MouseEvent("mousedown", { bubbles: true }));
      container.click();
      guide.focusQuietly(input);
      input.click();
      await sleep(150);
      setReactInputValue(input, searches[attempt % searches.length]);

      let match = { status: "missing" };
      let options = [];
      let previous = "";
      let emptyLooks = 0;
      for (let i = 0; i < 10; i++) {
        await sleep(180);
        if (input.isConnected === false) break; // replaced by the page: try the new one
        options = getVisibleAntDropdownOptions(input);
        // Two equal looks in a row: the list is no longer changing.
        const now = options.map((o) => o.text).join("|");
        const isSettled = options.length > 0 && now === previous;
        previous = now;
        if (ownDropdown(input)?.querySelector?.(".ant-select-item-empty") && ++emptyLooks >= 3) {
          break; // the page has answered: nothing for this search
        }
        if (!isSettled) continue;
        options.forEach((o) => seen.add(o.text));
        match = guide.matchAddress(rawQuery, options.map((o) => o.text), isStreet);
        break;
      }

      if (match.status !== "matched") {
        failure = guide.unmatched(
          guide.matchAddress(rawQuery, [...seen], isStreet),
          rawQuery
        );
        // Every search was made and the page did answer.
        if (seen.size > 0 && attempt >= searches.length - 1) break;
        continue;
      }

      const option = options[match.index];
      option.el.dispatchEvent(new MouseEvent("mousedown", { bubbles: true }));
      option.el.dispatchEvent(new MouseEvent("mouseup", { bubbles: true }));
      option.el.click();
      clickedText = option.text;
      await sleep(300);

      // Verify Ant Design actually accepted the selection
      if (selectedAntText(container) !== "") {
        // Only the names that our searches brought up, never the whole list.
        return {
          status: "filled",
          detail: clickedText,
          element: container,
          isReplaced,
          listed: [...seen],
        };
      }
      failure = { status: "missing", detail: "Seçim formda onaylanmadı: " + clickedText };
      if (++unconfirmedClicks >= 3) break;
    }
    // Our search must not hide the names from the user, who chooses now.
    const open = document.getElementById(inputId);
    if (open?.value) writeReactInput(open, "");
    open?.blur?.();
    return { ...failure, element: container, listed: [...seen] };
  }

  function validatePhotoFiles(files) {
    if (!files || files.length === 0) {
      return { ok: false, reason: "Fotoğraf seçilmedi." };
    }
    for (let i = 0; i < files.length; i++) {
      const f = files[i];
      const name = String(f?.name || "").trim();
      const type = String(f?.type || "").trim().toLowerCase();
      const size = typeof f?.size === "number" ? f.size : 0;

      const extOk = name ? ALLOWED_PHOTO_EXT.test(name) : false;
      const mimeOk = type ? ALLOWED_PHOTO_MIMES.has(type) : false;
      if ((name || type) && !extOk && !mimeOk) {
        return {
          ok: false,
          reason: "Desteklenmeyen dosya türü (yalnızca JPG/PNG): " + (name || type),
        };
      }
      if (size > MAX_PHOTO_BYTES) {
        return {
          ok: false,
          reason: "Fotoğraf boyutu 15 MB sınırını aşıyor: " + (name || "dosya"),
        };
      }
    }
    return { ok: true, reason: "" };
  }

  function inspectAntUploadState(fileInput) {
    const scope =
      fileInput?.closest?.(".ant-upload-wrapper") ||
      (typeof document !== "undefined" ? document : null);

    if (scope && typeof scope.querySelectorAll === "function") {
      const errorItems = scope.querySelectorAll(".ant-upload-list-item-error");
      if (errorItems && errorItems.length > 0) {
        return {
          status: "error",
          reason: "112 fotoğraf yüklemesi başarısız oldu (JPG/PNG ve en fazla 15 MB olmalı).",
        };
      }
    }

    if (fileInput?.files && fileInput.files.length > 0) {
      const check = validatePhotoFiles(fileInput.files);
      if (!check.ok) {
        return { status: "error", reason: check.reason };
      }
    }

    if (scope && typeof scope.querySelectorAll === "function") {
      const uploading = scope.querySelectorAll(".ant-upload-list-item-uploading");
      if (uploading && uploading.length > 0) {
        return { status: "uploading", reason: "" };
      }
      const done = scope.querySelectorAll(".ant-upload-list-item-done");
      if (done && done.length > 0) {
        return { status: "done", reason: "" };
      }
      const items = scope.querySelectorAll(".ant-upload-list-item");
      if (items && items.length > 0) {
        return { status: "done", reason: "" };
      }
    }

    if (fileInput?.dataset?.sikayetUploaded === "1") {
      return { status: "done", reason: "" };
    }
    if (fileInput?.files && fileInput.files.length > 0) {
      return { status: "attached", reason: "" };
    }
    return { status: "empty", reason: "" };
  }

  function postPhotoStatusToBridge(status, detail) {
    if (!messageBridge() || !messageBridge().postMessage) return;
    const isOk = status === "filled";
    messageBridge().postMessage(
      JSON.stringify({
        ok: isOk,
        step: "step2",
        fields: [
          {
            key: "photo",
            label: "Görsel",
            status,
            mandatory: false,
            detail: detail || "",
          },
        ],
        filled: isOk ? ["photo"] : [],
        skipped: isOk ? [] : ["photo"],
        warnings: isOk ? [] : [detail || "Fotoğraf yüklenemedi"],
      })
    );
  }

  function detectCurrentStep() {
    if (typeof document === "undefined") return "unknown";
    const path = (globalScope.location?.pathname || "").toLowerCase();
    if (document.getElementById("cityDropdown") || path.includes("olay-vaka-konumu")) {
      return "step1";
    }
    if (document.getElementById("description") || path.includes("olay-vaka-detayi")) {
      return "step2";
    }
    if (document.getElementById("name") || path.includes("kisisel-bilgiler")) {
      return "step3";
    }
    return "unknown";
  }

  function fillText(input, value, payload) {
    return guide.isWritten(input, payload) || setReactInputValue(input, value);
  }

  function readAntSelect(inputId) {
    return () => {
      const container = document.getElementById(inputId)?.closest?.(".ant-select");
      return container ? selectedAntText(container) : "";
    };
  }

  async function fillStep1(payload, record) {
    const city = payload.city || "İSTANBUL";
    const cityRes = await selectAntComboboxById("cityDropdown", city, false, PAGE_START_TIMEOUT_MS);
    record("city", "İl", cityRes.status, true, cityRes.detail, cityRes.element, "⚠️ İl seçin: " + city, guide.askAbout(city, cityRes, readAntSelect("cityDropdown")));

    let distStatus = "missing";
    if (cityRes.status === "filled") {
      if (payload.district) {
        const distRes = await selectAntComboboxById("districtDropdown", payload.district, false, LIST_TIMEOUT_MS);
        distStatus = distRes.status;
        record("district", "İlçe", distRes.status, true, distRes.detail, distRes.element, "⚠️ İlçe seçin: " + payload.district, guide.askAbout(payload.district, distRes, readAntSelect("districtDropdown")));
      } else {
        const distEl = document.getElementById("districtDropdown")?.closest?.(".ant-select") || document.getElementById("districtDropdown");
        record("district", "İlçe", "missing", true, "İlçe zorunlu — seçiniz", distEl, "⚠️ İlçe zorunludur, listeden seçin", guide.askAbout("", {}, readAntSelect("districtDropdown")));
      }
    } else {
      const distEl = document.getElementById("districtDropdown")?.closest?.(".ant-select") || document.getElementById("districtDropdown");
      record("district", "İlçe", "missing", true, "İl seçilmeden aktif olmadı", distEl);
    }

    let mahStatus = "missing";
    let mahRes = {};
    if (distStatus === "filled") {
      if (payload.neighborhood) {
        mahRes = await selectAntComboboxById("neighboorhoodDropdown", payload.neighborhood, false, LIST_TIMEOUT_MS);
        mahStatus = mahRes.status;
        record("neighborhood", "Mahalle", mahRes.status, true, mahRes.detail, mahRes.element, "⚠️ Mahalle seçin: " + payload.neighborhood, guide.askAbout(payload.neighborhood, mahRes, readAntSelect("neighboorhoodDropdown")));
      } else {
        const mahEl = document.getElementById("neighboorhoodDropdown")?.closest?.(".ant-select") || document.getElementById("neighboorhoodDropdown");
        record("neighborhood", "Mahalle", "missing", true, "Mahalle zorunlu — seçiniz", mahEl, "⚠️ Mahalle zorunludur, listeden seçin", guide.askAbout("", {}, readAntSelect("neighboorhoodDropdown")));
      }
    } else {
      const mahEl = document.getElementById("neighboorhoodDropdown")?.closest?.(".ant-select") || document.getElementById("neighboorhoodDropdown");
      record("neighborhood", "Mahalle", "missing", true, "İlçe seçilmeden aktif olmadı", mahEl);
    }

    let streetStatus = "missing";
    if (mahStatus === "filled") {
      if (payload.street) {
        const stRes = await selectAntComboboxById("streetDropdown", payload.street, true, LIST_TIMEOUT_MS);
        streetStatus = stRes.status;
        guide.shareStreets(payload, mahRes, stRes);
        record("street", "Cadde / Sokak", stRes.status, true, stRes.detail, stRes.element, "⚠️ Cadde/Sokak seçin: " + payload.street, guide.askAbout(payload.street, stRes, readAntSelect("streetDropdown")));
      } else {
        const stEl = document.getElementById("streetDropdown")?.closest?.(".ant-select") || document.getElementById("streetDropdown");
        record("street", "Cadde / Sokak", "missing", true, "112 için zorunlu — listeden seçin", stEl, "⚠️ Cadde/Sokak zorunludur, listeden seçin", guide.askAbout("", {}, readAntSelect("streetDropdown")));
      }
    } else {
      const stEl = document.getElementById("streetDropdown")?.closest?.(".ant-select") || document.getElementById("streetDropdown");
      record("street", "Cadde / Sokak", "missing", true, "Mahalle seçilmeden aktif olmadı", stEl);
    }

    if (streetStatus === "filled" && payload.doorNo) {
      const doorInput = await waitUntilEnabled("doorDropdown", 2500);
      if (doorInput && !doorInput.disabled) {
        const ok = fillText(doorInput, payload.doorNo, payload);
        record("doorNo", "Kapı No", ok ? "filled" : "missing", false, "", doorInput);
      }
    }

    // Adres Tarifi (unlabeled id, located by label text "Adres Tarifi")
    if (payload.extraAddress) {
      const labels = Array.from(document.querySelectorAll("label"));
      const tarifLabel = labels.find((l) => normAscii(l.textContent).includes("ADRES TARIFI"));
      const tarifInput = tarifLabel?.parentElement?.querySelector("input");
      if (tarifInput) {
        const ok = fillText(tarifInput, payload.extraAddress, payload);
        record("extraAddress", "Adres Tarifi", ok ? "filled" : "missing", false, "", tarifInput);
      }
    }

    // Güvenlik Birimi (v1.1.39: role="radiogroup" card labels with img[alt="Emniyet"])
    const targetUnit = normAscii(payload.securityUnit || "EMNİYET");
    const radioGroup =
      document.querySelector('[role="radiogroup"]') || document;
    const cards = Array.from(radioGroup.querySelectorAll("label, .ant-radio-wrapper"));
    let unitSelected = false;
    for (const card of cards) {
      const altText = card.querySelector?.("img")?.getAttribute?.("alt") || "";
      if (
        normAscii(card.textContent).includes(targetUnit) ||
        normAscii(altText).includes(targetUnit)
      ) {
        const radio = card.querySelector?.('input[type="radio"]');
        if (radio && !radio.disabled) {
          if (!radio.checked && !guide.isFixed("securityUnit", payload)) {
            radio.click();
            if (!radio.checked && typeof card.click === "function") {
              card.click();
            }
          }
          if (radio.checked === true) {
            unitSelected = true;
            break;
          }
        }
      }
    }
    record(
      "securityUnit",
      "Güvenlik Birimi",
      unitSelected ? "filled" : "missing",
      true,
      unitSelected ? "Emniyet" : "Seçilemedi",
      radioGroup === document ? null : radioGroup,
      "⚠️ Güvenlik Birimi olarak Emniyet'i seçin"
    );
  }

  async function fillStep2(payload, record) {
    const descEl = document.getElementById("description") || document.querySelector("textarea");
    const descText = String(payload.description || "").trim();
    const setOk = fillText(descEl, descText, payload);
    const actualDesc = String(descEl?.value || "").trim();
    const tooShort = actualDesc.length < MIN_DESCRIPTION_LENGTH;
    const tooLong = actualDesc.length > MAX_DESCRIPTION_LENGTH;
    const descValid = setOk && actualDesc.length >= MIN_DESCRIPTION_LENGTH && !tooLong;
    let descDetail = "";
    if (!descEl) descDetail = "Açıklama alanı bulunamadı";
    else if (tooShort) descDetail = "En az " + MIN_DESCRIPTION_LENGTH + " karakter olmalı (" + actualDesc.length + "/" + MIN_DESCRIPTION_LENGTH + ")";
    else if (tooLong) descDetail = "En fazla " + MAX_DESCRIPTION_LENGTH + " karakter olabilir (" + actualDesc.length + "/" + MAX_DESCRIPTION_LENGTH + ")";

    record(
      "description",
      "Olay Detayı",
      descValid ? "filled" : "missing",
      true,
      descDetail,
      descEl,
      tooLong
        ? "⚠️ 112 açıklaması en fazla " + MAX_DESCRIPTION_LENGTH + " karakter olabilir"
        : "⚠️ 112 açıklaması en az " + MIN_DESCRIPTION_LENGTH + " karakter olmalıdır",
      { strict: true }
    );

    const fileInput = document.querySelector('.ant-upload input[type="file"], input[type="file"]');
    const uploadState = inspectAntUploadState(fileInput);
    const photoFailed = uploadState.status === "error";
    if (photoFailed && fileInput?.dataset) {
      delete fileInput.dataset.sikayetUploaded;
    }

    const photosDone =
      !photoFailed &&
      (uploadState.status === "done" ||
        (uploadState.status === "attached" && payload.photosAlreadyUploaded === true));

    let photoTarget = null;
    if (fileInput) {
      photoTarget =
        fileInput.closest?.(".ant-upload-drag") ||
        fileInput.closest?.(".ant-upload") ||
        fileInput.parentElement ||
        fileInput;
    }

    if (photoFailed && photoTarget) {
      highlightField(photoTarget, "⚠️ " + uploadState.reason, "warn");
    } else if (!photosDone && (payload.photoCount || 0) > 0 && fileInput && photoTarget) {
      highlightField(
        photoTarget,
        "📷 " + payload.photoCount + " fotoğrafınız hazır — buraya dokunun, otomatik eklenecek",
        "photo"
      );
    }

    if (fileInput && fileInput.dataset && !fileInput.dataset.sikayetWatched) {
      fileInput.dataset.sikayetWatched = "1";
      fileInput.addEventListener("change", async () => {
        if (!fileInput.files || fileInput.files.length === 0) return;
        const validation = validatePhotoFiles(fileInput.files);
        if (!validation.ok) {
          delete fileInput.dataset.sikayetUploaded;
          if (photoTarget) highlightField(photoTarget, "⚠️ " + validation.reason, "warn");
          postPhotoStatusToBridge("missing", validation.reason);
          return;
        }

        // Wait briefly for Ant Design Upload to finish or report error item
        let state = inspectAntUploadState(fileInput);
        for (let i = 0; i < 12 && state.status === "uploading"; i++) {
          await sleep(200);
          state = inspectAntUploadState(fileInput);
        }

        if (state.status === "error") {
          delete fileInput.dataset.sikayetUploaded;
          if (photoTarget) highlightField(photoTarget, "⚠️ " + state.reason, "warn");
          postPhotoStatusToBridge("missing", state.reason);
          return;
        }

        fileInput.dataset.sikayetUploaded = "1";
        if (photoTarget) clearElementGuide(photoTarget);
        highlightNextButton('✅ Fotoğraf yüklendi — "Devam Et"e basın (Adım 3\'e geçince otomatik dolacak)');
        postPhotoStatusToBridge("filled", "Fotoğraf yüklendi");
      });
    }

    record(
      "photo",
      "Görsel",
      photoFailed ? "missing" : photosDone ? "filled" : "manual",
      false,
      photoFailed
        ? uploadState.reason
        : photosDone
        ? "Fotoğraf yüklendi"
        : (payload.photoCount || 0) > 0
        ? payload.photoCount + " fotoğraf hazır — mavi alana dokunun"
        : "İsteğe bağlı",
      photoFailed ? photoTarget : null,
      photoFailed ? "⚠️ " + uploadState.reason : null
    );

    return !photosDone && !photoFailed && (payload.photoCount || 0) > 0 ? photoTarget : null;
  }

  function handleStep3ConsentsWithMemory(payload) {
    const boxes = getStep3Checkboxes();
    const rememberedMap =
      payload.autoCheckConsents === true &&
      payload.rememberedConsents &&
      typeof payload.rememberedConsents === "object"
        ? payload.rememberedConsents
        : {};
    let autoCheckedCount = 0;
    let failedReadback = 0;
    let approvedDate = "";
    const uncheckedItems = [];

    boxes.forEach((box, idx) => {
      const meta = extractCheckboxConsentMeta(box, "kvkk_" + idx);
      if (
        typeof box.addEventListener === "function" &&
        !(box.dataset && box.dataset.sikayetConsentBound === "1")
      ) {
        if (box.dataset) box.dataset.sikayetConsentBound = "1";
        box.addEventListener("change", (ev) => {
          if (
            meta.rememberable &&
            meta.textHash &&
            ev &&
            ev.isTrusted === true &&
            box.__sikayetScriptClick !== true &&
            messageBridge() &&
            messageBridge().postMessage
          ) {
            messageBridge().postMessage(
              JSON.stringify({
                type: "consentEvent",
                action: box.checked ? "approve" : "revoke",
                portalId: payload.portalId || "ihbar_112",
                formType: payload.formType || "ihbar_112",
                checkboxKey: meta.key,
                textHash: meta.textHash,
                labelPreview: meta.labelPreview,
              })
            );
          }
        });
      }

      const saved = rememberedMap[meta.key];
      if (
        meta.rememberable &&
        meta.textHash &&
        saved &&
        saved.textHash &&
        saved.textHash === meta.textHash
      ) {
        if (!box.checked) {
          box.__sikayetScriptClick = true;
          try {
            if (typeof box.click === "function") box.click();
          } finally {
            box.__sikayetScriptClick = false;
          }
        }
        if (box.checked === true) {
          autoCheckedCount++;
          approvedDate = approvedDate || String(saved.approvedDate || "");
        } else {
          failedReadback++;
          uncheckedItems.push({ box, meta });
        }
      } else if (!box.checked) {
        uncheckedItems.push({ box, meta });
      }
    });

    // The boxes are pointed to one by one, see [highlightCaptchaBox].
    const first = uncheckedItems[0]?.meta;
    const firstUncheckedEl = first ? first.container || uncheckedItems[0].box : null;
    const firstUncheckedMsg = first ? consentMessage(first) : "";

    if (failedReadback > 0) {
      return {
        status: "missing",
        detail: "KVKK kutusu otomatik işaretlenemedi; kendiniz işaretleyin",
        firstUncheckedEl,
        firstUncheckedMsg,
      };
    }
    if (uncheckedItems.length > 0) {
      const onlyDeclarationLeft = uncheckedItems.every((i) => i.meta.isDeclaration);
      return {
        status: "manual",
        detail: onlyDeclarationLeft
          ? "Doğruluk beyanı kutusunu işaretleyin"
          : "KVKK / Açık Rıza ve doğruluk kutularını işaretleyin",
        firstUncheckedEl,
        firstUncheckedMsg,
      };
    }
    if (autoCheckedCount > 0) {
      return {
        status: "filled",
        detail: approvedDate
          ? "Daha önce " + approvedDate + " tarihinde onayladığınız için işaretlendi"
          : "Daha önce onayladığınız için işaretlendi",
        firstUncheckedEl: null,
        firstUncheckedMsg: "",
      };
    }
    return {
      status: "manual",
      detail: "Onay kutularını kendiniz işaretleyin",
      firstUncheckedEl: null,
      firstUncheckedMsg: "",
    };
  }

  async function fillStep3(payload, record) {
    const fieldDefs = [
      ["name", "Adınız", payload.firstName, true, (v) => v.length > 0],
      ["surname", "Soyadınız", payload.lastName, true, (v) => v.length > 0],
      ["identityNumber", "Kimlik No", payload.identityNumber, true, (v) => v.replace(/\D/g, "").length === 11],
      ["phoneNumber", "Telefon No", payload.phone, true, (v) => v.replace(/\D/g, "").length >= 10],
      ["email", "E-Posta", payload.email, true, (v) => v.includes("@") && v.includes(".")],
      [
        "address",
        "Adresiniz",
        (payload.personalAddress || payload.address || "")
          .replace(/[,;.]/g, " ")
          .replace(/\s+/g, " ")
          .trim(),
        true,
        (v) => v.length >= MIN_ADDRESS_LENGTH,
      ],
    ];

    for (const [id, label, val, mandatory, validator] of fieldDefs) {
      const input = document.getElementById(id);
      const setOk = fillText(input, val, payload);
      const actualVal = String(input?.value || "").trim();
      const valid = Boolean(input && setOk && validator(actualVal));
      let detail = "";
      let actionHint = "⚠️ " + label + " alanını kontrol edin";
      if (!val || String(val).trim().length === 0) {
        detail = "Profil sekmesinde eksik";
      } else if (!input) {
        detail = "Form alanı bulunamadı";
      } else if (id === "address" && actualVal.length > 0 && actualVal.length < MIN_ADDRESS_LENGTH) {
        detail =
          "En az " +
          MIN_ADDRESS_LENGTH +
          " karakter olmalı (" +
          actualVal.length +
          "/" +
          MIN_ADDRESS_LENGTH +
          ")";
        actionHint =
          "⚠️ Adres en az " +
          MIN_ADDRESS_LENGTH +
          " karakter olmalıdır (örn. İl İlçe)";
      } else if (!valid) {
        detail = "Geçersiz veya doğrulanamayan değer";
      }

      record(
        id,
        label,
        valid ? "filled" : "missing",
        mandatory,
        detail,
        input,
        actionHint,
        { strict: true }
      );
    }

    const consentRes = handleStep3ConsentsWithMemory(payload);
    record(
      "consents",
      "Onaylar (KVKK / Doğruluk)",
      consentRes.status,
      true,
      consentRes.detail,
      consentRes.firstUncheckedEl,
      consentRes.firstUncheckedMsg
    );

    record(
      "captcha",
      "hCaptcha & Gönder",
      "manual",
      true,
      'hCaptcha doğrulamasını tamamlayıp "İhbarı Gönder"e basın'
    );
  }

  // S-14: Singleton Next.js SPA step-transition watcher on window/globalScope.
  // Prevents duplicate intervals on repeated "Doldur" taps and avoids overwriting
  // already-filled steps when navigating back.
  function getWatcherState() {
    if (!globalScope.__sikayet112State) {
      globalScope.__sikayet112State = {
        intervalId: null,
        lastKnownStep: null,
        lastSavedPayload: null,
        filledSteps: new Set(),
      };
    }
    return globalScope.__sikayet112State;
  }

  function ensureStepWatcher(payload) {
    const state = getWatcherState();
    // The next step is new: nothing on it was written by the user yet.
    state.lastSavedPayload = { ...payload, resume: false };
    const currentNow = detectCurrentStep();
    state.lastKnownStep = currentNow;
    if (currentNow !== "unknown") {
      state.filledSteps.add(currentNow);
    }
    if (state.intervalId) {
      clearInterval(state.intervalId);
      state.intervalId = null;
    }
    if (typeof setInterval === "undefined") return;
    state.intervalId = setInterval(async () => {
      const host = (globalScope.location?.hostname || "").toLowerCase();
      if (host && host !== "ihbar.ng112.gov.tr") {
        clearInterval(state.intervalId);
        state.intervalId = null;
        state.lastSavedPayload = null;
        return;
      }
      const current = detectCurrentStep();
      if (
        current !== "unknown" &&
        current !== state.lastKnownStep &&
        state.lastSavedPayload
      ) {
        state.lastKnownStep = current;
        const isBack = state.filledSteps.has(current);
        // Back on a filled step nothing is written again; the approvals of the
        // last one are drawn anew, so the user is led through them again.
        if (isBack && current !== "step3") return;
        state.filledSteps.add(current);
        await sleep(350);
        const res = await runAutofill({ ...state.lastSavedPayload, resume: isBack });
        if (messageBridge() && messageBridge().postMessage) {
          messageBridge().postMessage(res);
        }
      }
    }, 500);
  }

  /** "Doldur" during a running fill joins it; two at once would undo each other. */
  function runAutofill(payload) {
    const step = detectCurrentStep();
    const running = globalScope.__sikayet112Running;
    if (running && running.step === step) return running.promise;
    const mine = { step };
    mine.promise = fillCurrentStep(payload, mine).finally(() => {
      if (globalScope.__sikayet112Running === mine) globalScope.__sikayet112Running = null;
    });
    globalScope.__sikayet112Running = mine;
    return mine.promise;
  }

  async function fillCurrentStep(payload, mine) {
    clearGuides();
    const run = guide.startRun(payload, runAutofill);
    const { record, warnings } = run;

    try {
      await dismissSplashModal();
      enhanceOtpInputs();

      // Wait briefly for Next.js step DOM to mount
      let step = detectCurrentStep();
      for (let i = 0; i < 20 && step === "unknown"; i++) {
        await sleep(200);
        step = detectCurrentStep();
      }

      if (step === "unknown") {
        return run.report({
          ok: false,
          error: "112 İhbar adımı algılanamadı (sayfa henüz yüklenmedi veya değişti).",
        });
      }

      mine.step = step;
      ensureStepWatcher(payload);

      let photoTarget = null;
      if (step === "step1") {
        await fillStep1(payload, record);
      } else if (step === "step2") {
        photoTarget = await fillStep2(payload, record);
      } else if (step === "step3") {
        await fillStep3(payload, record);
        const pageErr = findVisibleValidationError();
        if (pageErr && pageErr.pageText && !warnings.some((w) => w.includes(pageErr.pageText))) {
          warnings.push("Sayfa uyarısı: " + pageErr.pageText);
          if (!run.problems.some((p) => p.element === pageErr.element)) {
            run.problems.push({
              key: "pageError",
              label: "Sayfa Uyarısı",
              element: pageErr.element,
              message: pageErr.message,
              mandatory: true,
            });
          }
        }
      }

      if (run.problems.length > 0) {
        // Only the problem is marked, not what comes after it.
        clearGuides();
        run.leadToProblem();
      } else if (step === "step1") {
        highlightNextButton('✅ Adım 1/3 tamam — "Devam Et"e basın (Adım 2 otomatik dolacak)');
      } else if (step === "step2") {
        if (photoTarget) {
          goTo(photoTarget);
        } else {
          highlightNextButton('✅ Adım 2/3 tamam — "Devam Et"e basın (Adım 3 otomatik dolacak)');
        }
      } else if (step === "step3") {
        highlightCaptchaBox();
      }

      return run.report({ step });
    } catch (err) {
      return run.report({ ok: false, error: String(err) });
    }
  }

  function enhanceOtpInputs() {
    if (typeof document === "undefined" || !document.querySelectorAll) return 0;
    let count = 0;
    for (const el of Array.from(document.querySelectorAll("input"))) {
      const t = String(el.type || "text").toLowerCase();
      if (t !== "text" && t !== "tel" && t !== "number" && t !== "") continue;
      const sig = normAscii(
        (el.name || "") + " " + (el.id || "") + " " + (el.placeholder || "") + " " + (el.className || "")
      );
      if (/(CAPTCHA|GUVENLIK|RESIM|\bTC\b|TCKIMLIK|TCKN|KIMLIK|TELEFON|GSM|\bCEP\b)/.test(sig)) continue;
      if (/(OTP|SMS|ONAY.?KOD|DOGRULAMA.?KOD|VERIFY.?CODE|ONAYKODU)/.test(sig)) {
        if (typeof el.setAttribute === "function") {
          el.setAttribute("autocomplete", "one-time-code");
          el.setAttribute("inputmode", "numeric");
        }
        count++;
      }
    }
    if (typeof MutationObserver !== "undefined" && !globalScope.__sikayetOtpObserver && document.body) {
      globalScope.__sikayetOtpObserver = new MutationObserver(() => enhanceOtpInputs());
      globalScope.__sikayetOtpObserver.observe(document.body, { childList: true, subtree: true });
    }
    return count;
  }

  globalScope.__sikayetAutofill = runAutofill;
  globalScope.__sikayetScrollToPhoto = function () {
    const fileInput = document.querySelector('.ant-upload input[type="file"], input[type="file"]');
    const target =
      fileInput?.closest(".ant-upload-drag") ||
      fileInput?.closest(".ant-upload") ||
      fileInput?.parentElement ||
      fileInput;
    goTo(target);
  };

  if (typeof module !== "undefined" && module.exports) {
    module.exports = {
      normAscii,
      detectCurrentStep,
      dismissSplashModal,
      validatePhotoFiles,
      inspectAntUploadState,
      hashConsentText,
      isRememberableKvkkLabel,
      findPageIssue,
      highlightCaptchaBox,
      enhanceOtpInputs,
      runAutofill,
      getWatcherState,
      stopCaptchaWatcher: guide.stopLeading,
      stopStepWatcher: () => {
        guide.stopLeading();
        const state = globalScope.__sikayet112State;
        if (state && state.intervalId) {
          clearInterval(state.intervalId);
          state.intervalId = null;
        }
        if (state && state.filledSteps) {
          state.filledSteps.clear();
        }
      },
    };
  }
})(typeof window !== "undefined" ? window : globalThis);
