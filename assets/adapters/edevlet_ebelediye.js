(function (globalScope) {
  "use strict";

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

  function isElementVisible(el) {
    if (!el) return false;
    if (el.style) {
      if (el.style.display === "none" || el.style.visibility === "hidden") {
        return false;
      }
    }
    if (typeof globalScope.getComputedStyle === "function") {
      try {
        const cs = globalScope.getComputedStyle(el);
        if (cs && (cs.display === "none" || cs.visibility === "hidden")) {
          return false;
        }
      } catch (_) {}
    }
    if ("offsetParent" in el && el.offsetParent === null && typeof el.getBoundingClientRect !== "function") {
      return false;
    }
    if (typeof el.getBoundingClientRect === "function") {
      try {
        const rect = el.getBoundingClientRect();
        if (rect && rect.width === 0 && rect.height === 0) return false;
      } catch (_) {}
    }
    return true;
  }

  /**
   * Hard privacy guard: NEVER run on `turkiye.gov.tr` or password screens.
   */
  function isAuthScreen() {
    const host = String((globalScope.location && globalScope.location.hostname) || "").toLowerCase();
    if (host.includes("turkiye.gov.tr")) return true;
    if (typeof document !== "undefined" && document.querySelector('input[type="password"]')) {
      return true;
    }
    return false;
  }

  function highlightElement(el, message, color) {
    if (!el || typeof document === "undefined" || !document.createElement) return;
    if (typeof el.setAttribute === "function") {
      el.setAttribute("data-sikayet-highlighted", "guide");
    }
    if (el.style) {
      el.style.outline = "3px solid " + color;
      el.style.outlineOffset = "2px";
      el.style.borderRadius = "6px";
    }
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
      "display:block;margin:6px 0 4px 0;padding:7px 10px;border-radius:8px;" +
      "background:" + color + ";color:#fff;font-size:13px;font-weight:600;" +
      "line-height:1.35;box-shadow:0 2px 6px rgba(0,0,0,0.20);z-index:9999;";
    if (el.parentNode && el.parentNode.insertBefore) {
      el.parentNode.insertBefore(pill, el);
    }
  }

  function setInputValue(el, value) {
    if (!el || value === undefined || value === null || value === "") return false;
    const strVal = String(value);
    const current = String(el.value || "").trim();
    if (current && current !== strVal.trim() && normAscii(current) !== normAscii(strVal)) {
      return true;
    }
    if (typeof el.focus === "function") el.focus();
    const proto =
      el.tagName === "TEXTAREA"
        ? globalScope.HTMLTextAreaElement?.prototype
        : globalScope.HTMLInputElement?.prototype;
    const setter = proto && Object.getOwnPropertyDescriptor(proto, "value")?.set;
    if (setter) setter.call(el, strVal);
    else el.value = strVal;
    if (typeof el.dispatchEvent === "function") {
      el.dispatchEvent(new Event("input", { bubbles: true }));
      el.dispatchEvent(new Event("change", { bubbles: true }));
      el.dispatchEvent(new Event("blur", { bubbles: true }));
    }
    return String(el.value || "").trim() === strVal.trim();
  }

  function selectOptionByText(sel, candidates) {
    if (!sel || !sel.options) return { status: "missing", detail: "" };
    const options = Array.from(sel.options).filter((o) => {
      const t = normAscii(o.text || "");
      return t && !/^SEC/.test(t);
    });
    for (const raw of candidates) {
      const q = normAscii(raw);
      if (!q) continue;
      const exact = options.filter((o) => normAscii(o.text) === q);
      const matches =
        exact.length > 0
          ? exact
          : options.filter((o) => normAscii(o.text).includes(q));
      if (matches.length === 1) {
        const chosen = matches[0];
        sel.value = chosen.value;
        if (typeof globalScope.jQuery === "function") {
          globalScope.jQuery(sel).val(chosen.value).trigger("change");
        } else if (typeof sel.dispatchEvent === "function") {
          sel.dispatchEvent(new Event("change", { bubbles: true }));
        }
        if (String(sel.value) === String(chosen.value)) {
          return { status: "filled", detail: chosen.text.trim() };
        }
      } else if (matches.length > 1) {
        return { status: "ambiguous", detail: matches.length + " eşleşme" };
      }
    }
    return { status: "missing", detail: "" };
  }

  function findNewRecordButton() {
    if (typeof document === "undefined" || !document.querySelectorAll) return null;
    const candidates = Array.from(
      document.querySelectorAll("button, a, input[type='button'], input[type='submit']")
    );
    for (const el of candidates) {
      if (!isElementVisible(el)) continue;
      const txt = normAscii(el.textContent || el.value || el.title || "");
      if (
        txt.includes("YENI KAYIT") ||
        txt.includes("YENI BASVURU") ||
        txt.includes("YENI TALEP") ||
        txt.includes("YENI SIKAYET") ||
        txt === "YENI"
      ) {
        return el;
      }
    }
    return null;
  }

  function findFieldBySig(selector, regex) {
    if (typeof document === "undefined" || !document.querySelectorAll) return null;
    const list = Array.from(document.querySelectorAll(selector));
    for (const el of list) {
      if (!isElementVisible(el)) continue;
      const lbl =
        el.id && document.querySelector
          ? document.querySelector('label[for="' + el.id + '"]')
          : null;
      const sig = normAscii(
        (el.name || "") + " " + (el.id || "") + " " + (el.placeholder || "") + " " + (lbl?.textContent || "")
      );
      if (regex.test(sig)) return el;
    }
    return null;
  }

  function detectStep() {
    if (isAuthScreen()) return "auth";
    if (typeof document === "undefined") return "unknown";
    const descEl =
      findFieldBySig("textarea", /(ACIKLAMA|METIN|TALEP|SIKAYET|MESAJ|ICERIK)/) ||
      Array.from(document.querySelectorAll("textarea")).find(isElementVisible);
    const typeSel = findFieldBySig("select", /(TALEP.?TIPI|BASVURU.?TUR|KONU.?TIPI|TURU)/);
    if (descEl || typeSel) return "form";
    if (findNewRecordButton()) return "list";
    return "unknown";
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
    return count;
  }

  function getWatcherState() {
    if (!globalScope.__sikayetEbelediyeState) {
      globalScope.__sikayetEbelediyeState = {
        intervalId: null,
        lastKnownStep: null,
        lastSavedPayload: null,
        filledSteps: new Set(),
      };
    }
    return globalScope.__sikayetEbelediyeState;
  }

  function ensureStepWatcher(payload) {
    const state = getWatcherState();
    state.lastSavedPayload = payload;
    const now = detectStep();
    state.lastKnownStep = now;
    if (now === "form") state.filledSteps.add("form");
    if (state.intervalId) {
      clearInterval(state.intervalId);
      state.intervalId = null;
    }
    if (typeof setInterval === "undefined") return;
    state.intervalId = setInterval(async () => {
      const host = String(globalScope.location?.hostname || "").toLowerCase();
      if (
        host &&
        !(host.endsWith(".belediye.gov.tr") ||
          host === "belediye.gov.tr" ||
          host.endsWith(".ebelediye.gov.tr") ||
          host.endsWith(".icisleri.gov.tr"))
      ) {
        clearInterval(state.intervalId);
        state.intervalId = null;
        state.lastSavedPayload = null;
        return;
      }
      const cur = detectStep();
      if (cur !== "unknown" && cur !== "auth" && cur !== state.lastKnownStep && state.lastSavedPayload) {
        state.lastKnownStep = cur;
        if (cur === "form" && state.filledSteps.has("form")) return;
        state.filledSteps.add(cur);
        const res = await runAutofill(state.lastSavedPayload);
        if (globalScope.SikayetBridge && globalScope.SikayetBridge.postMessage) {
          globalScope.SikayetBridge.postMessage(res);
        }
      }
    }, 600);
  }

  async function runAutofill(payload) {
    const data = payload || {};
    const fields = [];
    const filled = [];
    const skipped = [];
    const warnings = [];

    function record(key, label, status, mandatory, detail) {
      fields.push({ key, label, status, mandatory, detail: detail || "" });
      if (status === "filled") filled.push(key);
      else skipped.push(key);
    }

    try {
      if (isAuthScreen()) {
        record("auth", "e-Devlet", "manual", true, "e-Devlet ekranında 'Uygulamaya Git'e dokunun");
        return JSON.stringify({ ok: true, step: "auth", fields, filled, skipped, warnings });
      }

      enhanceOtpInputs();
      const step = detectStep();

      if (step === "list") {
        const btn = findNewRecordButton();
        if (btn) {
          highlightElement(btn, "➕ Yeni şikayet başlatmak için 'Yeni Kayıt' butonuna dokunun", "#2E7D32");
          if (typeof btn.scrollIntoView === "function") {
            btn.scrollIntoView({ behavior: "smooth", block: "center" });
          }
          record("newRecord", "Yeni Kayıt", "manual", true, "Yeni Kayıt butonuna dokunun");
        }
        ensureStepWatcher(data);
        return JSON.stringify({ ok: true, step, fields, filled, skipped, warnings });
      }

      // 1. Talep Tipi (select)
      const typeSel = findFieldBySig("select", /(TALEP.?TIPI|BASVURU.?TUR|KONU.?TIPI|TURU)/);
      if (typeSel) {
        const ct = normAscii(data.contentType || "SIKAYET");
        const candidates = ct === "TALEP" || ct === "ISTEK" ? ["İSTEK", "TALEP", "ŞİKAYET"] : ["ŞİKAYET", "İSTEK", "TALEP"];
        const res = selectOptionByText(typeSel, candidates);
        record("contentType", "Talep Tipi", res.status, true, res.detail);
      }

      // 2. İl / İlçe / Belediye / Mahalle
      const citySel = findFieldBySig("select", /(\bIL\b|SEHIR|CITY)/);
      if (citySel && data.city) {
        const res = selectOptionByText(citySel, [data.city]);
        record("city", "İl", res.status, false, res.detail);
      }

      const muniSel = findFieldBySig("select", /(BELEDIYE|ILCE|KURUM)/);
      if (muniSel && (data.municipality || data.district)) {
        const res = selectOptionByText(muniSel, [data.municipality, data.district].filter(Boolean));
        record("municipality", "Belediye / İlçe", res.status, false, res.detail);
      }

      const mahSel = findFieldBySig("select", /MAHALLE/);
      if (mahSel && data.neighborhood) {
        const res = selectOptionByText(mahSel, [data.neighborhood]);
        record("neighborhood", "Mahalle", res.status, false, res.detail);
      } else {
        const mahInput = findFieldBySig("input", /MAHALLE/);
        if (mahInput && data.neighborhood) {
          record("neighborhood", "Mahalle", setInputValue(mahInput, data.neighborhood) ? "filled" : "missing", false, "");
        }
      }

      const addrInput = findFieldBySig("input, textarea", /(ADRES|SOKAK|CADDE)/);
      if (addrInput && addrInput.tagName === "INPUT" && (data.address || data.street)) {
        record("address", "Adres", setInputValue(addrInput, data.address || data.street) ? "filled" : "missing", false, "");
      }

      const subjectInput = findFieldBySig("input", /(KONU|BASLIK|SUBJECT)/);
      if (subjectInput && data.subject) {
        record("subject", "Konu", setInputValue(subjectInput, data.subject) ? "filled" : "missing", false, "");
      }

      // 3. Açıklama / Talep Metni
      const descEl =
        findFieldBySig("textarea", /(ACIKLAMA|METIN|TALEP|SIKAYET|MESAJ|ICERIK)/) ||
        Array.from(document.querySelectorAll("textarea")).find(isElementVisible);
      if (descEl && data.description) {
        record("description", "Açıklama", setInputValue(descEl, data.description) ? "filled" : "missing", true, "");
      } else if (!descEl) {
        record("description", "Açıklama", "missing", true, "Açıklama alanı bulunamadı");
        warnings.push("Açıklama alanı bulunamadı.");
      }

      // 4. Visible photo upload ONLY
      const fileInput = Array.from(document.querySelectorAll('input[type="file"]')).find(isElementVisible);
      if (fileInput && (data.photoCount || 0) > 0) {
        const target = (fileInput.closest && fileInput.closest("label, .form-group")) || fileInput.parentElement || fileInput;
        highlightElement(target, "📷 " + data.photoCount + " fotoğrafınız hazır — eklemek için dokunun", "#0277BD");
        record("photo", "Ek Dosya", "manual", false, data.photoCount + " fotoğraf hazır");
      }

      // 5. Highlight Submit / Kaydet button (never auto-click!)
      const submitBtn = Array.from(document.querySelectorAll("button, input[type='submit'], a")).find((el) => {
        if (!isElementVisible(el)) return false;
        const txt = normAscii(el.textContent || el.value || "");
        return /(KAYDET|GONDER|BASVURUYU TAMAMLA|OLUSTUR)/.test(txt) && !/IPTAL|GERI/.test(txt);
      });
      if (submitBtn) {
        highlightElement(submitBtn, "Formu kontrol edip göndermek için buraya dokunun", "#2E7D32");
      }
      record("submit", "Kontrol & Gönder", "manual", true, "Kontrol edip Kaydet/Gönder'e basın");

      ensureStepWatcher(data);
      const mandatoryFailed = fields.some((f) => f.mandatory && f.status !== "filled" && f.status !== "manual");
      return JSON.stringify({ ok: !mandatoryFailed, step, fields, filled, skipped, warnings });
    } catch (err) {
      return JSON.stringify({ ok: false, error: String(err), fields, filled, skipped, warnings: [String(err)] });
    }
  }

  globalScope.__sikayetAutofill = runAutofill;
  globalScope.__sikayetScrollToPhoto = function () {
    const fileInput = Array.from(document.querySelectorAll('input[type="file"]')).find(isElementVisible);
    const target = (fileInput?.closest && fileInput.closest("label, .form-group")) || fileInput?.parentElement || fileInput;
    if (target && typeof target.scrollIntoView === "function") {
      target.scrollIntoView({ behavior: "smooth", block: "center" });
    }
  };

  if (typeof module !== "undefined" && module.exports) {
    module.exports = {
      normAscii,
      isAuthScreen,
      isElementVisible,
      detectStep,
      findNewRecordButton,
      runAutofill,
      stopStepWatcher: () => {
        const state = globalScope.__sikayetEbelediyeState;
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
