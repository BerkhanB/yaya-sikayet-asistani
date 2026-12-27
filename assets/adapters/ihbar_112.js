(function (globalScope) {
  "use strict";

  const MIN_DESCRIPTION_LENGTH = 50;
  const MAX_DESCRIPTION_LENGTH = 3000;
  const MAX_PHOTO_BYTES = 15 * 1024 * 1024;
  const ALLOWED_PHOTO_EXT = /\.(jpe?g|png)$/i;
  const ALLOWED_PHOTO_MIMES = new Set(["image/jpeg", "image/jpg", "image/png"]);

  const STREET_TYPE_ALIASES = {
    CD: "CADDESI",
    CAD: "CADDESI",
    CADDE: "CADDESI",
    CADDESI: "CADDESI",
    SK: "SOKAK",
    SOK: "SOKAK",
    SOKAK: "SOKAK",
    SOKAGI: "SOKAK",
    BLV: "BULVARI",
    BUL: "BULVARI",
    BULVAR: "BULVARI",
    BULVARI: "BULVARI",
    MEY: "MEYDANI",
    MEYDAN: "MEYDANI",
    MEYDANI: "MEYDANI",
    CKM: "CIKMAZI",
    CIKM: "CIKMAZI",
    CIKMAZ: "CIKMAZI",
    CIKMAZI: "CIKMAZI",
    YOL: "YOLU",
    YOLU: "YOLU",
    GEC: "GECIDI",
    GECIT: "GECIDI",
    GECIDI: "GECIDI",
    YKS: "YOKUSU",
    YOKUS: "YOKUSU",
    YOKUSU: "YOKUSU",
  };

  function normAscii(str) {
    return String(str || "")
      .replace(/[ıİ]/g, "I")
      .replace(/[şŞ]/g, "S")
      .replace(/[ğĞ]/g, "G")
      .replace(/[üÜ]/g, "U")
      .replace(/[öÖ]/g, "O")
      .replace(/[çÇ]/g, "C")
      .normalize("NFD")
      .replace(/[\u0300-\u036f]/g, "")
      .toUpperCase()
      .replace(/\s+/g, " ")
      .trim();
  }

  function parseStreetCanonical(raw) {
    const fold = normAscii(raw).replace(/[^A-Z0-9\s]/g, " ");
    const tokens = fold.split(/\s+/).filter(Boolean);
    let streetType = null;
    const coreTokens = [];
    for (const t of tokens) {
      if (STREET_TYPE_ALIASES[t]) {
        if (!streetType) streetType = STREET_TYPE_ALIASES[t];
      } else {
        coreTokens.push(t);
      }
    }
    return { core: coreTokens.join(" "), type: streetType };
  }

  function pickBestStreetOption(rawQuery, optionTexts) {
    const q = parseStreetCanonical(rawQuery);
    if (!q.core || !optionTexts || optionTexts.length === 0) {
      return { status: "missing", index: -1, candidates: [] };
    }
    const scored = [];
    optionTexts.forEach((opt, index) => {
      const o = parseStreetCanonical(opt);
      if (!o.core) return;
      let score = 0;
      if (o.core === q.core) {
        if (q.type && o.type === q.type) score = 100;
        else if (!q.type) score = 80;
        else score = 40;
      } else if (o.core.includes(q.core) || q.core.includes(o.core)) {
        if (q.type && o.type === q.type) score = 70;
        else if (!q.type) score = 55;
      }
      if (score >= 55) scored.push({ opt, index, score });
    });

    if (scored.length === 0) {
      return { status: "missing", index: -1, candidates: [] };
    }
    scored.sort((a, b) => b.score - a.score);
    const topScore = scored[0].score;
    const tied = scored.filter((s) => s.score === topScore);
    if (tied.length > 1) {
      return {
        status: "ambiguous",
        index: -1,
        candidates: tied.map((t) => t.opt),
      };
    }
    return {
      status: "matched",
      index: scored[0].index,
      matchedText: scored[0].opt,
      candidates: scored.map((s) => s.opt),
    };
  }

  function sleep(ms) {
    return new Promise((r) => setTimeout(r, ms));
  }

  let captchaWatcherId = null;

  function stopCaptchaWatcher() {
    if (captchaWatcherId !== null) {
      clearInterval(captchaWatcherId);
      captchaWatcherId = null;
    }
  }

  function clearGuides() {
    stopCaptchaWatcher();
    if (typeof document === "undefined") return;
    document.querySelectorAll(".sikayet-guide-pill").forEach((el) => el.remove());
    document.querySelectorAll("[data-sikayet-highlighted]").forEach((el) => {
      if (el.style) {
        el.style.outline = "";
        el.style.outlineOffset = "";
        el.style.boxShadow = "";
        el.style.borderRadius = "";
      }
      if (typeof el.removeAttribute === "function") {
        el.removeAttribute("data-sikayet-highlighted");
      }
    });
  }

  function clearElementGuide(el) {
    if (!el) return;
    if (
      el.previousElementSibling &&
      el.previousElementSibling.classList?.contains("sikayet-guide-pill")
    ) {
      el.previousElementSibling.remove();
    }
    if (el.style) {
      el.style.outline = "";
      el.style.outlineOffset = "";
      el.style.boxShadow = "";
      el.style.borderRadius = "";
    }
    if (typeof el.removeAttribute === "function") {
      el.removeAttribute("data-sikayet-highlighted");
    }
  }

  function highlightField(el, message, kind) {
    if (!el || typeof document === "undefined" || !document.createElement) return;
    const palette =
      kind === "photo"
        ? { border: "#0277BD", bg: "#0277BD", glow: "rgba(2,119,189,0.22)" }
        : kind === "success"
        ? { border: "#2E7D32", bg: "#2E7D32", glow: "rgba(46,125,50,0.22)" }
        : { border: "#E65100", bg: "#E65100", glow: "rgba(230,81,0,0.25)" };

    el.setAttribute("data-sikayet-highlighted", kind || "warn");
    el.style.outline = "3px solid " + palette.border;
    el.style.outlineOffset = "2px";
    el.style.borderRadius = "8px";
    el.style.boxShadow = "0 0 0 5px " + palette.glow;

    if (
      el.previousElementSibling &&
      el.previousElementSibling.classList?.contains("sikayet-guide-pill")
    ) {
      el.previousElementSibling.remove();
    }

    const pill = document.createElement("div");
    pill.className = "sikayet-guide-pill";
    pill.textContent = message;
    pill.style.cssText =
      "display:block;clear:both;margin:6px 0 4px 0;padding:7px 10px;border-radius:8px;" +
      "background:" + palette.bg + ";color:#fff;font-size:13px;font-weight:600;" +
      "line-height:1.35;box-shadow:0 2px 6px rgba(0,0,0,0.20);z-index:9999;";

    if (el.parentNode && el.parentNode.insertBefore) {
      el.parentNode.insertBefore(pill, el);
    }
  }

  function highlightNextButton(message) {
    if (typeof document === "undefined") return null;
    const btn = Array.from(
      document.querySelectorAll('button[type="submit"], button.ant-btn-primary')
    ).find((b) => normAscii(b.textContent).includes("DEVAM ET"));
    if (!btn) return null;
    highlightField(btn, message, "success");
    if (typeof btn.scrollIntoView === "function") {
      setTimeout(() => btn.scrollIntoView({ behavior: "smooth", block: "center" }), 200);
    }
    return btn;
  }

  function scrollToElement(el) {
    if (!el || typeof el.scrollIntoView !== "function") return;
    el.scrollIntoView({ behavior: "smooth", block: "center" });
    if (typeof window !== "undefined" && typeof setTimeout === "function") {
      setTimeout(() => {
        if (typeof el.scrollIntoView === "function") {
          el.scrollIntoView({ behavior: "smooth", block: "center" });
        }
      }, 350);
    }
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

  function transitionCaptchaToSubmit(captchaBox) {
    if (!isCaptchaSolved()) return false;
    stopCaptchaWatcher();
    clearElementGuide(captchaBox);
    const submitBtn = findSubmitButton();
    if (submitBtn) {
      highlightField(
        submitBtn,
        '✅ Doğrulama tamamlandı — "İhbarı Gönder" butonuna basın',
        "success"
      );
      scrollToElement(submitBtn);
    }
    return true;
  }

  function highlightCaptchaBox() {
    stopCaptchaWatcher();
    if (typeof document === "undefined") return null;
    const box =
      document.getElementById("h-captcha") ||
      document.querySelector('iframe[src*="hcaptcha"]')?.parentElement ||
      document.querySelector(".h-captcha");
    if (!box) return null;
    if (transitionCaptchaToSubmit(box)) {
      return findSubmitButton() || box;
    }
    highlightField(
      box,
      '🤖 hCaptcha doğrulamasını tamamlayıp "İhbarı Gönder"e basın',
      "success"
    );
    scrollToElement(box);
    if (typeof setInterval === "function") {
      let ticks = 0;
      captchaWatcherId = setInterval(() => {
        ticks++;
        if (transitionCaptchaToSubmit(box) || ticks >= 750) {
          stopCaptchaWatcher();
        }
      }, 400);
      if (captchaWatcherId && typeof captchaWatcherId.unref === "function") {
        captchaWatcherId.unref();
      }
    }
    return box;
  }

  function setReactInputValue(input, value) {
    if (!input || value === undefined || value === null || value === "") return false;
    input.focus();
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
    return true;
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

  function getVisibleAntDropdownOptions() {
    const dropdowns = Array.from(document.querySelectorAll(".ant-select-dropdown")).filter(
      (d) => !d.classList.contains("ant-select-dropdown-hidden") && d.offsetParent !== null
    );
    const scope = dropdowns.length > 0 ? dropdowns[dropdowns.length - 1] : document;
    const raw = Array.from(scope.querySelectorAll(".ant-select-item-option"));
    const seen = new Set();
    const out = [];
    for (const opt of raw) {
      const text = (opt.getAttribute("title") || opt.textContent || "").trim();
      const key = normAscii(text);
      if (key && !seen.has(key)) {
        seen.add(key);
        out.push({ el: opt, text });
      }
    }
    return out;
  }

  /**
   * Selects a value from 112 v1.1.39's Ant Design <Select showSearch> by input ID
   * (cityDropdown, districtDropdown, neighboorhoodDropdown, streetDropdown).
   */
  async function selectAntComboboxById(inputId, rawQuery, isStreet) {
    if (!rawQuery) return { status: "skipped", element: null };
    const input = await waitUntilEnabled(inputId, 6000);
    if (!input) {
      return { status: "missing", detail: inputId + " bulunamadı", element: null };
    }
    const container = input.closest(".ant-select") || input.parentElement || input;
    if (input.disabled) {
      return { status: "missing", detail: "Üst alan seçilmeden aktif olmadı", element: container };
    }

    // Open combobox
    container.dispatchEvent(new MouseEvent("mousedown", { bubbles: true }));
    container.click();
    input.focus();
    input.click();
    await sleep(150);

    // Virtualized list requires typing to filter off-screen options!
    const parsedStreet = isStreet ? parseStreetCanonical(rawQuery) : null;
    const searchStr =
      isStreet && parsedStreet && parsedStreet.core
        ? parsedStreet.core
        : normAscii(rawQuery);
    setReactInputValue(input, searchStr);

    let options = [];
    for (let i = 0; i < 16; i++) {
      await sleep(180);
      options = getVisibleAntDropdownOptions();
      if (options.length > 0) break;
    }

    // Retry with Turkish lowercase if ASCII uppercase yielded 0 virtualized options
    if (options.length === 0) {
      setReactInputValue(input, rawQuery.toLocaleLowerCase("tr-TR"));
      for (let i = 0; i < 12; i++) {
        await sleep(180);
        options = getVisibleAntDropdownOptions();
        if (options.length > 0) break;
      }
    }

    if (options.length === 0) {
      return { status: "missing", detail: "Seçenek bulunamadı: " + rawQuery, element: container };
    }

    const texts = options.map((o) => o.text);
    let chosen = null;

    if (isStreet) {
      const picked = pickBestStreetOption(rawQuery, texts);
      if (picked.status === "matched") chosen = options[picked.index];
      else if (picked.status === "ambiguous") {
        return {
          status: "ambiguous",
          detail: "Birden fazla eşleşme: " + picked.candidates.slice(0, 3).join(", "),
          element: container,
        };
      }
    } else {
      const qNorm = normAscii(rawQuery);
      const exact = options.filter((o) => normAscii(o.text) === qNorm);
      const partial = options.filter(
        (o) => normAscii(o.text).includes(qNorm) || qNorm.includes(normAscii(o.text))
      );
      if (exact.length === 1) chosen = exact[0];
      else if (partial.length === 1) chosen = partial[0];
      else if (partial.length > 1) {
        return {
          status: "ambiguous",
          detail:
            "Birden fazla eşleşme: " +
            partial
              .slice(0, 3)
              .map((o) => o.text)
              .join(", "),
          element: container,
        };
      }
    }

    if (!chosen) {
      return { status: "missing", detail: "Eşleşme bulunamadı: " + rawQuery, element: container };
    }

    chosen.el.dispatchEvent(new MouseEvent("mousedown", { bubbles: true }));
    chosen.el.dispatchEvent(new MouseEvent("mouseup", { bubbles: true }));
    chosen.el.click();
    await sleep(300);

    // Verify Ant Design actually accepted the selection when a real selector DOM is present
    const selectorEl = container.querySelector?.(".ant-select-selector");
    if (selectorEl) {
      const selectedItem =
        selectorEl.querySelector?.(".ant-select-selection-item") ||
        container.querySelector?.(".ant-select-selection-item");
      const selectedText = (
        selectedItem?.getAttribute?.("title") ||
        selectedItem?.textContent ||
        ""
      ).trim();
      if (!selectedText) {
        return {
          status: "missing",
          detail: "Seçim formda onaylanmadı: " + chosen.text,
          element: container,
        };
      }
    }

    return { status: "filled", detail: chosen.text, element: container };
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
    if (!globalScope.SikayetBridge || !globalScope.SikayetBridge.postMessage) return;
    const isOk = status === "filled";
    globalScope.SikayetBridge.postMessage(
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

  async function fillStep1(payload, record) {
    const cityRes = await selectAntComboboxById("cityDropdown", payload.city || "İSTANBUL", false);
    record("city", "İl", cityRes.status, true, cityRes.detail, cityRes.element, "⚠️ İl seçin: " + (payload.city || "İSTANBUL"));

    let distStatus = "missing";
    if (cityRes.status === "filled") {
      if (payload.district) {
        const distRes = await selectAntComboboxById("districtDropdown", payload.district, false);
        distStatus = distRes.status;
        record("district", "İlçe", distRes.status, true, distRes.detail, distRes.element, "⚠️ İlçe seçin: " + payload.district);
      } else {
        const distEl = document.getElementById("districtDropdown")?.closest?.(".ant-select") || document.getElementById("districtDropdown");
        record("district", "İlçe", "missing", true, "İlçe zorunlu — seçiniz", distEl, "⚠️ İlçe zorunludur, listeden seçin");
      }
    } else {
      const distEl = document.getElementById("districtDropdown")?.closest?.(".ant-select") || document.getElementById("districtDropdown");
      record("district", "İlçe", "missing", true, "İl seçilmeden aktif olmadı", distEl);
    }

    let mahStatus = "missing";
    if (distStatus === "filled") {
      if (payload.neighborhood) {
        const mahRes = await selectAntComboboxById("neighboorhoodDropdown", payload.neighborhood, false);
        mahStatus = mahRes.status;
        record("neighborhood", "Mahalle", mahRes.status, true, mahRes.detail, mahRes.element, "⚠️ Mahalle seçin: " + payload.neighborhood);
      } else {
        const mahEl = document.getElementById("neighboorhoodDropdown")?.closest?.(".ant-select") || document.getElementById("neighboorhoodDropdown");
        record("neighborhood", "Mahalle", "missing", true, "Mahalle zorunlu — seçiniz", mahEl, "⚠️ Mahalle zorunludur, listeden seçin");
      }
    } else {
      const mahEl = document.getElementById("neighboorhoodDropdown")?.closest?.(".ant-select") || document.getElementById("neighboorhoodDropdown");
      record("neighborhood", "Mahalle", "missing", true, "İlçe seçilmeden aktif olmadı", mahEl);
    }

    let streetStatus = "missing";
    if (mahStatus === "filled") {
      if (payload.street) {
        const stRes = await selectAntComboboxById("streetDropdown", payload.street, true);
        streetStatus = stRes.status;
        record("street", "Cadde / Sokak", stRes.status, true, stRes.detail, stRes.element, "⚠️ Cadde/Sokak seçin: " + (stRes.detail || payload.street));
      } else {
        const stEl = document.getElementById("streetDropdown")?.closest?.(".ant-select") || document.getElementById("streetDropdown");
        record("street", "Cadde / Sokak", "missing", true, "112 için zorunlu — listeden seçin", stEl, "⚠️ Cadde/Sokak zorunludur, listeden seçin");
      }
    } else {
      const stEl = document.getElementById("streetDropdown")?.closest?.(".ant-select") || document.getElementById("streetDropdown");
      record("street", "Cadde / Sokak", "missing", true, "Mahalle seçilmeden aktif olmadı", stEl);
    }

    if (streetStatus === "filled" && payload.doorNo) {
      const doorInput = await waitUntilEnabled("doorDropdown", 2500);
      if (doorInput && !doorInput.disabled) {
        const ok = setReactInputValue(doorInput, payload.doorNo);
        record("doorNo", "Kapı No", ok ? "filled" : "missing", false, "", doorInput);
      }
    }

    // Adres Tarifi (unlabeled id, located by label text "Adres Tarifi")
    if (payload.extraAddress) {
      const labels = Array.from(document.querySelectorAll("label"));
      const tarifLabel = labels.find((l) => normAscii(l.textContent).includes("ADRES TARIFI"));
      const tarifInput = tarifLabel?.parentElement?.querySelector("input");
      if (tarifInput) {
        const ok = setReactInputValue(tarifInput, payload.extraAddress);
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
          if (!radio.checked) {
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
    const setOk = setReactInputValue(descEl, descText);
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
        : "⚠️ 112 açıklaması en az " + MIN_DESCRIPTION_LENGTH + " karakter olmalıdır"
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
        (v) => v.length > 0,
      ],
    ];

    for (const [id, label, val, mandatory, validator] of fieldDefs) {
      const input = document.getElementById(id);
      const setOk = setReactInputValue(input, val);
      const actualVal = String(input?.value || "").trim();
      const valid = Boolean(input && setOk && validator(actualVal));
      let detail = "";
      if (!val || String(val).trim().length === 0) detail = "Profil sekmesinde eksik";
      else if (!input) detail = "Form alanı bulunamadı";
      else if (!valid) detail = "Geçersiz veya doğrulanamayan değer";

      record(
        id,
        label,
        valid ? "filled" : "missing",
        mandatory,
        detail,
        input,
        "⚠️ " + label + " alanını kontrol edin"
      );
    }

    // S-33: Until all three 112 checkbox texts are verified on-device,
    // never auto-check or remember #kvkk1, #kvkk2, #kvkk3.
    record(
      "consents",
      "Onaylar (KVKK / Sorumluluk)",
      "manual",
      true,
      "Onay kutularını kendiniz işaretleyin"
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
    state.lastSavedPayload = payload;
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
        if (state.filledSteps.has(current)) {
          return;
        }
        state.filledSteps.add(current);
        await sleep(350);
        const res = await runAutofill(state.lastSavedPayload);
        if (globalScope.SikayetBridge && globalScope.SikayetBridge.postMessage) {
          globalScope.SikayetBridge.postMessage(res);
        }
      }
    }, 500);
  }

  async function runAutofill(payload) {
    clearGuides();
    const fields = [];
    const filled = [];
    const skipped = [];
    const warnings = [];
    let firstProblem = null;

    function record(key, label, status, mandatory, detail, element, actionHint) {
      fields.push({ key, label, status, mandatory, detail: detail || "" });
      if (status === "filled") filled.push(key);
      else skipped.push(key);
      const isProblem = status === "missing" || status === "ambiguous";
      if (isProblem) {
        warnings.push(label + (detail ? ": " + detail : " doldurulamadı"));
        if (!firstProblem && element) {
          firstProblem = {
            key,
            label,
            element,
            message:
              actionHint ||
              "⚠️ " + label + " alanını kontrol edin" + (detail ? " (" + detail + ")" : ""),
          };
        }
      }
    }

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
        return JSON.stringify({
          ok: false,
          error: "112 İhbar adımı algılanamadı (sayfa henüz yüklenmedi veya değişti).",
          fields,
          filled,
          skipped,
          warnings: ["112 form adımı algılanamadı."],
        });
      }

      ensureStepWatcher(payload);

      let photoTarget = null;
      if (step === "step1") {
        await fillStep1(payload, record);
      } else if (step === "step2") {
        photoTarget = await fillStep2(payload, record);
      } else if (step === "step3") {
        await fillStep3(payload, record);
      }

      if (firstProblem && firstProblem.element) {
        highlightField(firstProblem.element, firstProblem.message, "warn");
        if (typeof firstProblem.element.scrollIntoView === "function") {
          firstProblem.element.scrollIntoView({ behavior: "smooth", block: "center" });
        }
      } else if (step === "step1") {
        highlightNextButton('✅ Adım 1/3 tamam — "Devam Et"e basın (Adım 2 otomatik dolacak)');
      } else if (step === "step2") {
        if (photoTarget && typeof photoTarget.scrollIntoView === "function") {
          photoTarget.scrollIntoView({ behavior: "smooth", block: "center" });
        } else {
          highlightNextButton('✅ Adım 2/3 tamam — "Devam Et"e basın (Adım 3 otomatik dolacak)');
        }
      } else if (step === "step3") {
        highlightCaptchaBox();
      }

      const mandatoryFailed = fields.some(
        (f) => f.mandatory && f.status !== "filled" && f.status !== "manual"
      );

      return JSON.stringify({
        ok: !mandatoryFailed,
        step,
        fields,
        filled,
        skipped,
        warnings,
      });
    } catch (err) {
      return JSON.stringify({
        ok: false,
        error: String(err),
        fields,
        filled,
        skipped,
        warnings: [...warnings, String(err)],
      });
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
    if (target && typeof target.scrollIntoView === "function") {
      target.scrollIntoView({ behavior: "smooth", block: "center" });
    }
  };

  if (typeof module !== "undefined" && module.exports) {
    module.exports = {
      normAscii,
      parseStreetCanonical,
      pickBestStreetOption,
      detectCurrentStep,
      dismissSplashModal,
      validatePhotoFiles,
      inspectAntUploadState,
      enhanceOtpInputs,
      runAutofill,
      getWatcherState,
      stopCaptchaWatcher,
      stopStepWatcher: () => {
        stopCaptchaWatcher();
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
