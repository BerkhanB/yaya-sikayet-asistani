(function (globalScope) {
  "use strict";

  function messageBridge() {
    return globalScope.__sikayetBridge ||
      (typeof module !== "undefined" && module.exports ? globalScope.SikayetBridge : null);
  }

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

  function normalizePhoneDigits(raw) {
    let digits = String(raw || "").replace(/\D+/g, "");
    if (digits.startsWith("0090") && digits.length === 14) {
      digits = digits.slice(4);
    } else if (digits.startsWith("90") && digits.length === 12) {
      digits = digits.slice(2);
    } else if (digits.startsWith("0") && digits.length === 11) {
      digits = digits.slice(1);
    }
    return digits;
  }

  // The encrypted local record stores an exact, versioned full-text fingerprint.
  // Never accept the previous coarse, ASCII-folded hash as proof of current text.
  function hashConsentText(str) {
    const clean = String(str || "").replace(/\s+/g, " ").trim();
    return clean ? "full-v2:" + clean : "";
  }

  function sleep(ms) {
    return new Promise((r) => setTimeout(r, ms));
  }

  /**
   * Hard privacy guard: NEVER touch e-Devlet (`turkiye.gov.tr`), `/hesap/`,
   * `/giris`, or any page containing a password input.
   */
  function isLoginOrIdentityScreen() {
    const path = (globalScope.location && globalScope.location.pathname) || "";
    const pathNorm = path.toLowerCase();
    if (pathNorm.includes("/hesap/") || pathNorm.includes("/giris")) {
      return true;
    }
    const host = (globalScope.location && globalScope.location.hostname) || "";
    if (host.toLowerCase().includes("turkiye.gov.tr")) {
      return true;
    }
    if (typeof document !== "undefined" && document.querySelector('input[type="password"]')) {
      return true;
    }
    return false;
  }

  function isDirectIdentityForm() {
    if (typeof document === "undefined") return false;
    const tc = document.querySelector('input[name="Vatandas.TcKimlikNo"]');
    return Boolean(tc && isElementVisible(tc));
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

  function findInstitutionControl() {
    if (typeof document === "undefined") return null;
    if (typeof document.getElementById === "function") {
      const exactSel = document.getElementById("BasvuruVatandas_VatandasDefaultSevkKurumId");
      if (exactSel && isElementVisible(exactSel)) {
        return { kind: "select", el: exactSel };
      }
    }
    const allSelects = Array.from(document.querySelectorAll("select")).filter(isElementVisible);
    const namedSel = allSelects.find((s) => /(KURUM|BIRIM|IDARE)/i.test((s.name || "") + " " + (s.id || "")));
    if (namedSel) return { kind: "select", el: namedSel };
    // Fallback: pick the visible <select> populated with Bakanlık / Valilik / Belediye options.
    let bestSel = null;
    let bestScore = 0;
    for (const s of allSelects) {
      const opts = Array.from(s.options || []);
      const score = opts.filter((o) => /(BAKANLIGI|VALILIGI|BELEDIYE)/.test(normAscii(o.text || ""))).length;
      if (score > bestScore) {
        bestScore = score;
        bestSel = s;
      }
    }
    if (bestSel && bestScore > 0) return { kind: "select", el: bestSel };

    const searchInput =
      document.querySelector('input[name*="Kurum" i]') ||
      document.querySelector('input[id*="Kurum" i]') ||
      document.querySelector('input[placeholder*="Kurum" i]');
    if (searchInput && isElementVisible(searchInput)) return { kind: "input", el: searchInput };
    return null;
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

  function clearAllGuides() {
    stopYasalWatcher();
    if (typeof document === "undefined") return;
    if (typeof document.querySelectorAll === "function") {
      document.querySelectorAll(".sikayet-guide-pill").forEach((el) => {
        if (typeof el.remove === "function") el.remove();
      });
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
  }

  let yasalWatcherId = null;

  function stopYasalWatcher() {
    if (yasalWatcherId !== null) {
      clearInterval(yasalWatcherId);
      yasalWatcherId = null;
    }
  }

  function isRealApplicationTextarea(el) {
    if (!el || !isElementVisible(el)) return false;
    if (String(el.id || "") === "mernisAcikAdres") return false;
    if (el.readOnly === true) return false;
    return true;
  }

  function findVisibleDescriptionTextarea() {
    if (typeof document === "undefined") return null;
    if (typeof document.getElementById === "function") {
      const exact = document.getElementById("Basvuru_Metin");
      if (isRealApplicationTextarea(exact)) return exact;
    }
    const selectors = [
      'textarea[name="Basvuru.Metin"]',
      'textarea[name*="BasvuruMetni" i]',
      'textarea[id*="BasvuruMetni" i]',
      'textarea[name*="Metin" i]',
      'textarea[name*="Aciklama" i]',
      "textarea",
    ];
    if (typeof document.querySelectorAll === "function") {
      for (const sel of selectors) {
        const list = Array.from(document.querySelectorAll(sel));
        const visible = list.find(isRealApplicationTextarea);
        if (visible) return visible;
      }
    }
    if (typeof document.querySelector === "function") {
      for (const sel of selectors) {
        const el = document.querySelector(sel);
        if (isRealApplicationTextarea(el)) return el;
      }
    }
    return null;
  }

  function findVisibleFileUploadTarget() {
    if (typeof document === "undefined") return null;
    // Exact CİMER Step 2 wrapper: #basvuruFiles .bimer-upload-button wrapping #Files
    if (typeof document.querySelector === "function") {
      const bimerBtn =
        document.querySelector("#basvuruFiles .bimer-upload-button") ||
        document.querySelector(".bimer-upload-button");
      if (bimerBtn && isElementVisible(bimerBtn)) {
        const exactFile =
          (typeof document.getElementById === "function" &&
            document.getElementById("Files")) ||
          (typeof bimerBtn.querySelector === "function" &&
            bimerBtn.querySelector('input[type="file"]')) ||
          null;
        return { input: exactFile, target: bimerBtn };
      }
    }
    let inputs = [];
    if (typeof document.querySelectorAll === "function") {
      inputs = Array.from(document.querySelectorAll('input[type="file"]'));
    }
    if (inputs.length === 0 && typeof document.querySelector === "function") {
      const single = document.querySelector('input[type="file"]');
      if (single) inputs = [single];
    }

    for (const input of inputs) {
      let target = null;
      if (input.id && typeof document.querySelector === "function") {
        const forLbl = document.querySelector('label[for="' + input.id + '"]');
        if (forLbl && isElementVisible(forLbl)) target = forLbl;
      }
      if (!target && typeof input.closest === "function") {
        const wrap = input.closest(
          ".custom-file, .file-upload, .dropzone, label, .input-group, .form-group"
        );
        if (wrap && isElementVisible(wrap)) target = wrap;
      }
      if (!target && input.parentElement && isElementVisible(input.parentElement)) {
        target = input.parentElement;
      }
      if (!target && isElementVisible(input)) {
        target = input;
      }
      if (target && (isElementVisible(target) || isElementVisible(input))) {
        return { input, target };
      }
    }

    // Fallback: visible "Dosya Seçiniz" / "Dosya Ekle" button or label
    if (typeof document.querySelectorAll === "function") {
      const candidates = Array.from(
        document.querySelectorAll(
          "button, label, a, span.btn, div.btn, .custom-file-label"
        )
      );
      for (const el of candidates) {
        if (!isElementVisible(el)) continue;
        const txt = normAscii(el.textContent || "");
        if (!txt || /(SIL|KALDIR|IPTAL)/.test(txt)) continue;
        if (/(DOSYA SEC|DOSYA EKLE|BELGE EKLE|EK DOSYA|FOTOGRAF EKLE)/.test(txt)) {
          const fallbackInput =
            typeof document.querySelector === "function"
              ? document.querySelector('input[type="file"]')
              : null;
          return { input: fallbackInput, target: el };
        }
      }
    }
    return null;
  }

  function findNextStepButton() {
    if (typeof document === "undefined") return null;
    if (typeof document.getElementById === "function") {
      const exactNext = document.getElementById("btnIleri");
      if (exactNext && isElementVisible(exactNext)) return exactNext;
    }
    if (!document.querySelectorAll) return null;
    const candidates = Array.from(
      document.querySelectorAll('button, a, input[type="submit"], input[type="button"]')
    );
    for (const el of candidates) {
      if (!isElementVisible(el)) continue;
      const txt = normAscii(el.textContent || el.value || "");
      if (!txt || /(GERI|IPTAL|ONCEKI|SIL|KAPAT)/.test(txt)) continue;
      if (/\b(ILERI|DEVAM|SONRAKI)\b/.test(txt)) {
        return el;
      }
    }
    return null;
  }

  function findFinalSubmitButton() {
    if (typeof document === "undefined") return null;
    if (typeof document.getElementById === "function") {
      const exactSubmit = document.getElementById("btnBasvuruyuTamamla");
      if (exactSubmit && isElementVisible(exactSubmit)) return exactSubmit;
    }
    if (!document.querySelectorAll) return null;
    const candidates = Array.from(
      document.querySelectorAll('button, a, input[type="submit"], input[type="button"]')
    );
    for (const el of candidates) {
      if (!isElementVisible(el)) continue;
      const txt = normAscii(el.textContent || el.value || "");
      if (!txt || /(GERI|IPTAL|ONCEKI|SIL|KAPAT)/.test(txt)) continue;
      if (/(BASVURUYU TAMAMLA|BASVURUYU GONDER|BASVURU TAMAMLA|\bTAMAMLA\b|\bGONDER\b)/.test(txt)) {
        return el;
      }
    }
    return findNextStepButton();
  }

  function findOpenYasalModalApproveButton() {
    if (typeof document === "undefined") return null;
    if (typeof document.getElementById === "function") {
      const exactModal = document.getElementById("sozlesmeModal");
      const exactBtn = document.getElementById("btnYasalBilgilendirmeOnayla");
      if (exactModal && isElementVisible(exactModal) && exactBtn && isElementVisible(exactBtn)) {
        return { modal: exactModal, approveBtn: exactBtn };
      }
    }
    if (!document.querySelectorAll) return null;
    const modals = Array.from(
      document.querySelectorAll(
        '.modal.show, .modal.in, .modal[style*="display: block"], [role="dialog"]'
      )
    );
    for (const modal of modals) {
      if (!isElementVisible(modal)) continue;
      const txt = normAscii(modal.textContent || "");
      if (!/(YASAL|BILGILENDIRME|BASVURU SART|OKUDUM|ONAYLIYORUM)/.test(txt)) continue;
      if (typeof modal.querySelectorAll !== "function") continue;
      const btns = Array.from(
        modal.querySelectorAll('button, a, input[type="button"], input[type="submit"]')
      );
      for (const b of btns) {
        if (!isElementVisible(b)) continue;
        const bt = normAscii(b.textContent || b.value || "");
        if (!bt || /(IPTAL|KAPAT|VAZGEC|HAYIR)/.test(bt)) continue;
        if (/(ONAYLA|KABUL|OKUDUM|TAMAM|EVET)/.test(bt)) {
          return { modal, approveBtn: b };
        }
      }
    }
    return null;
  }

  function handleYasalBilgilendirmeWithMemory(payload) {
    stopYasalWatcher();
    if (typeof document === "undefined") return null;
    let box = null;
    if (typeof document.getElementById === "function") {
      const exactBox = document.getElementById("chkKullaniciSozlesmesi");
      if (exactBox && isElementVisible(exactBox)) box = exactBox;
    }
    if (!box && typeof document.querySelectorAll === "function") {
      const boxes = Array.from(document.querySelectorAll('input[type="checkbox"]')).filter((b) => {
        if (String(b.name || "") === "Vatandas.KisiselVerilerinKorunmasiKanunu") return false;
        if (!isElementVisible(b)) return false;
        const c = (b.closest && b.closest("label, .form-group, .checkbox, .row")) || b.parentElement || b;
        const t = normAscii(c?.textContent || "");
        return /(YASAL|BILGILENDIRME|BASVURU SART|OKUDUM|ONAYLIYORUM)/.test(t);
      });
      if (boxes.length > 0) box = boxes[0];
    }
    if (!box) return null;
    const container =
      (box.closest && box.closest("div.checkbox, label, .form-group, .checkbox, .row")) ||
      box.parentElement ||
      box;

    const modalBody =
      typeof document.querySelector === "function"
        ? document.querySelector("#sozlesmeModal .modal-body")
        : null;
    const sourceText = String(
      modalBody?.textContent || container?.textContent || "Yasal Bilgilendirme Metni"
    )
      .replace(/\s+/g, " ")
      .trim();
    const textHash = hashConsentText(sourceText);

    if (box.checked === true) {
      const submitBtn = findFinalSubmitButton();
      if (!submitBtn || submitBtn.disabled !== true) {
        clearElementGuide(container);
        return { status: "filled", detail: "Onaylı" };
      }
    }

    let lastSentAction = "";
    function emitYasalConsent(action) {
      if (!textHash || !action || action === lastSentAction) return;
      lastSentAction = action;
      if (messageBridge() && messageBridge().postMessage) {
        messageBridge().postMessage(
          JSON.stringify({
            type: "consentEvent",
            action,
            portalId: (payload && payload.portalId) || "cimer",
            formType: (payload && payload.formType) || "cimer",
            checkboxKey: "yasal_bilgilendirme",
            textHash,
            labelPreview: "Yasal Bilgilendirme Metni",
          })
        );
      }
    }

    function onYasalChecked() {
      const submitBtn = findFinalSubmitButton();
      if (submitBtn && submitBtn.disabled === true) {
        return false;
      }
      stopYasalWatcher();
      clearElementGuide(container);
      if (submitBtn) {
        highlightElement(
          submitBtn,
          '✅ Yasal Bilgilendirme onaylandı — "Başvuruyu Tamamla" butonuna basın',
          "#2E7D32"
        );
        scrollToElement(submitBtn);
      }
      return true;
    }

    if ((!box.dataset || box.dataset.sikayetYasalBound !== "1") && typeof box.addEventListener === "function") {
      if (box.dataset) box.dataset.sikayetYasalBound = "1";
      box.addEventListener("change", (ev) => {
        if (ev && ev.isTrusted === true && box.__sikayetScriptClick !== true) {
          emitYasalConsent(box.checked ? "approve" : "revoke");
        }
        if (box.checked === true) {
          onYasalChecked();
        }
      });
    }

    const remembered =
      payload &&
      payload.autoCheckConsents === true &&
      payload.rememberedConsents &&
      payload.rememberedConsents.yasal_bilgilendirme;
    if (remembered && remembered.textHash && remembered.textHash === textHash) {
      box.__sikayetScriptClick = true;
      try {
        box.checked = true;
        if (typeof globalScope.jQuery === "function") {
          globalScope.jQuery(box).prop("checked", true).trigger("change");
        } else if (typeof box.dispatchEvent === "function") {
          box.dispatchEvent(new Event("change", { bubbles: true }));
        }
      } finally {
        box.__sikayetScriptClick = false;
      }
      const submitAfterCheck = findFinalSubmitButton();
      if (box.checked === true && (!submitAfterCheck || submitAfterCheck.disabled !== true)) {
        clearElementGuide(container);
        return {
          status: "filled",
          detail: remembered.approvedDate
            ? "Daha önce " + remembered.approvedDate + " tarihinde onayladığınız için işaretlendi"
            : "Daha önce onayladığınız için işaretlendi",
        };
      }
    }

    highlightElement(
      container,
      "⚖️ Yasal Bilgilendirme metnini onaylayın (sonraki başvurularda hatırlanır)",
      "#E65100"
    );
    scrollToElement(container);

    if (typeof setInterval === "function") {
      let lastModalBtn = null;
      let ticks = 0;
      yasalWatcherId = setInterval(() => {
        ticks++;
        if (box.checked === true && onYasalChecked()) {
          return;
        }
        const modalInfo = findOpenYasalModalApproveButton();
        if (modalInfo && modalInfo.approveBtn && modalInfo.approveBtn !== lastModalBtn) {
          lastModalBtn = modalInfo.approveBtn;
          highlightElement(
            modalInfo.approveBtn,
            "✅ Yasal Bilgilendirme'yi onaylamak için buraya dokunun",
            "#2E7D32"
          );
          scrollToElement(modalInfo.approveBtn);
          if (
            typeof modalInfo.approveBtn.addEventListener === "function" &&
            !(modalInfo.approveBtn.dataset && modalInfo.approveBtn.dataset.sikayetYasalModalBound === "1")
          ) {
            if (modalInfo.approveBtn.dataset) {
              modalInfo.approveBtn.dataset.sikayetYasalModalBound = "1";
            }
            modalInfo.approveBtn.addEventListener("click", (ev) => {
              if (ev && ev.isTrusted === true) {
                emitYasalConsent("approve");
              }
            });
          }
        }
        if (ticks >= 750) {
          stopYasalWatcher();
        }
      }, 350);
      if (yasalWatcherId && typeof yasalWatcherId.unref === "function") {
        yasalWatcherId.unref();
      }
    }
    return { status: "manual", detail: "Yasal Bilgilendirme metnini onaylayın" };
  }

  function detectCurrentStep() {
    if (isLoginOrIdentityScreen()) return "auth";
    if (typeof document === "undefined") return "unknown";

    // Screen 2: SMS OTP area (#OnayKoduArea / #Vatandas_OnayKodu)
    const otpArea =
      typeof document.getElementById === "function"
        ? document.getElementById("OnayKoduArea")
        : null;
    const otpInput =
      (typeof document.getElementById === "function" &&
        document.getElementById("Vatandas_OnayKodu")) ||
      (typeof document.querySelector === "function" &&
        document.querySelector('input[name="Vatandas.OnayKodu"]'));
    if (
      (otpArea && isElementVisible(otpArea)) ||
      (otpInput && isElementVisible(otpInput) && !isDirectIdentityForm())
    ) {
      return "sms_otp";
    }

    // Screen 1: direct citizen identity form on /
    if (isDirectIdentityForm()) return "identity";

    // Screens 3-5: /Basvuru/ 3-step wizard indicator (#basvuruNavWizard li.active)
    const activeWizardLi =
      typeof document.querySelector === "function"
        ? document.querySelector("#basvuruNavWizard li.active")
        : null;
    if (activeWizardLi) {
      const wt = normAscii(activeWizardLi.textContent || "");
      if (wt.includes("KIMLIK") || /^1\b/.test(wt)) return "basvuru_type";
      if (wt.includes("DETAY") || /^2\b/.test(wt)) return "application";
      if (wt.includes("TAMAMLA") || /^3\b/.test(wt)) return "institution";
    }

    // Fallbacks when wizard nav is absent (legacy mocks / variants)
    if (findVisibleDescriptionTextarea()) return "application";
    if (findInstitutionControl()) return "institution";
    const tipiPanel =
      typeof document.getElementById === "function"
        ? document.getElementById("BasvuruTipiPanel")
        : null;
    if (tipiPanel && isElementVisible(tipiPanel)) return "basvuru_type";
    if (findVisibleFileUploadTarget()) return "attachments";
    return "unknown";
  }

  function setInputValue(el, value, opts) {
    if (!el || value === undefined || value === null || value === "") return false;
    const strVal = String(value);
    const current = String(el.value || "").trim();
    // Never overwrite a different value the user already typed.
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

    if (typeof el.setAttribute === "function" && el.type === "date") {
      el.setAttribute("value", strVal);
    }
    if (typeof el.dispatchEvent === "function") {
      el.dispatchEvent(new Event("input", { bubbles: true }));
      el.dispatchEvent(new Event("change", { bubbles: true }));
      el.dispatchEvent(new Event("blur", { bubbles: true }));
    }
    const actual = String(el.value || "").trim();
    if (actual === strVal.trim() || normAscii(actual) === normAscii(strVal)) {
      return true;
    }
    if (opts && opts.phone === true) {
      const expDigits = normalizePhoneDigits(strVal);
      const actDigits = normalizePhoneDigits(actual);
      if (expDigits.length >= 10 && actDigits === expDigits) {
        return true;
      }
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

  /**
   * Adds standard Web OTP hints (`autocomplete="one-time-code"`, `inputmode="numeric"`)
   * so Android/Gboard suggests incoming SMS verification codes on tap without
   * requesting READ_SMS permission. Never reads or fills OTP codes.
   */
  function enhanceOtpInputs() {
    if (typeof document === "undefined" || !document.querySelectorAll) return 0;
    let count = 0;
    const inputs = Array.from(document.querySelectorAll("input"));
    for (const el of inputs) {
      const t = String(el.type || "text").toLowerCase();
      if (t !== "text" && t !== "tel" && t !== "number" && t !== "") continue;
      const sig = normAscii(
        (el.name || "") + " " + (el.id || "") + " " + (el.placeholder || "") + " " + (el.className || "")
      );
      if (/(CAPTCHA|GUVENLIK|RESIM|\bTC\b|TCKIMLIK|TCKN|KIMLIK|TELEFON|GSM|\bCEP\b)/.test(sig)) {
        continue;
      }
      if (/(OTP|SMS|ONAY.?KOD|DOGRULAMA.?KOD|VERIFY.?CODE|ONAYKODU)/.test(sig)) {
        if (typeof el.setAttribute === "function") {
          el.setAttribute("autocomplete", "one-time-code");
          el.setAttribute("inputmode", "numeric");
        }
        count++;
      }
    }
    if (
      typeof MutationObserver !== "undefined" &&
      !globalScope.__sikayetOtpObserver &&
      document.body
    ) {
      globalScope.__sikayetOtpObserver = new MutationObserver(() => {
        enhanceOtpInputs();
      });
      globalScope.__sikayetOtpObserver.observe(document.body, {
        childList: true,
        subtree: true,
      });
    }
    return count;
  }

  function postConsentEvent(action, payload, textHash) {
    if (!textHash || !messageBridge() || !messageBridge().postMessage) return;
    messageBridge().postMessage(
      JSON.stringify({
        type: "consentEvent",
        action,
        portalId: (payload && payload.portalId) || "cimer",
        formType: (payload && payload.formType) || "cimer",
        checkboxKey: "kvkk",
        textHash,
        labelPreview: "CİMER KVKK Aydınlatma Metni",
      })
    );
  }

  function handleKvkkCheckboxWithMemory(box, payload) {
    if (!box) return { status: "skipped", detail: "" };
    // Hash from actual CİMER Bootstrap modal body text when present.
    const modalBody = document.querySelector("#kvkkModal .modal-body");
    const modalEl = document.getElementById ? document.getElementById("kvkkModal") : null;
    const container =
      (box.closest && box.closest("label, .form-group, .checkbox")) ||
      box.parentElement ||
      box;
    const sourceText = String(
      modalBody?.textContent || modalEl?.textContent || container?.textContent || "CİMER KVKK Aydınlatma Metni"
    )
      .replace(/\s+/g, " ")
      .trim();
    const textHash = hashConsentText(sourceText);

    // Bind trusted click listeners to #kvkkMetniOnay / #kvkkMetinIptal inside Bootstrap modal.
    const approveBtn = document.getElementById ? document.getElementById("kvkkMetniOnay") : null;
    if (approveBtn && (!approveBtn.dataset || approveBtn.dataset.sikayetConsentBound !== "1") && typeof approveBtn.addEventListener === "function") {
      if (approveBtn.dataset) approveBtn.dataset.sikayetConsentBound = "1";
      approveBtn.addEventListener("click", (ev) => {
        if (!ev || ev.isTrusted !== true) return;
        postConsentEvent("approve", payload, textHash);
      });
    }
    const cancelBtn = document.getElementById ? document.getElementById("kvkkMetinIptal") : null;
    if (cancelBtn && (!cancelBtn.dataset || cancelBtn.dataset.sikayetConsentBound !== "1") && typeof cancelBtn.addEventListener === "function") {
      if (cancelBtn.dataset) cancelBtn.dataset.sikayetConsentBound = "1";
      cancelBtn.addEventListener("click", (ev) => {
        if (!ev || ev.isTrusted !== true) return;
        postConsentEvent("revoke", payload, textHash);
      });
    }
    if (
      (!box.dataset || box.dataset.sikayetConsentBound !== "1") &&
      typeof box.addEventListener === "function"
    ) {
      if (box.dataset) box.dataset.sikayetConsentBound = "1";
      box.addEventListener("change", (ev) => {
        if (!ev || ev.isTrusted !== true || box.__sikayetScriptClick === true) return;
        postConsentEvent(box.checked ? "approve" : "revoke", payload, textHash);
      });
    }

    const rememberedMap =
      payload.autoCheckConsents === true &&
      payload.rememberedConsents &&
      typeof payload.rememberedConsents === "object"
        ? payload.rememberedConsents
        : {};
    const saved = rememberedMap.kvkk;
    if (saved && saved.textHash && textHash && saved.textHash === textHash) {
      // Set checked directly WITHOUT clicking so Bootstrap #kvkkModal does NOT open.
      box.__sikayetScriptClick = true;
      try {
        box.checked = true;
        if (typeof globalScope.jQuery === "function") {
          globalScope.jQuery(box).prop("checked", true);
        }
        if (typeof box.dispatchEvent === "function") {
          box.dispatchEvent(new Event("change", { bubbles: true }));
        }
      } finally {
        box.__sikayetScriptClick = false;
      }
      if (box.checked === true) {
        return {
          status: "filled",
          detail: saved.approvedDate
            ? "Daha önce " + saved.approvedDate + " tarihinde onayladığınız için işaretlendi"
            : "Daha önce onayladığınız için işaretlendi",
        };
      }
    }
    return { status: "manual", detail: "KVKK metnini onaylayınca sonraki başvurularda hatırlanır" };
  }

  function selectApplicationTypeRadio(rawType) {
    const target = normAscii(rawType || "ŞİKAYET");
    const want = target === "TALEP" ? "ISTEK" : target;
    const labels = Array.from(document.querySelectorAll("label"));
    for (const lbl of labels) {
      const txt = normAscii(lbl.textContent);
      if (!txt) continue;
      if (
        txt === want ||
        (want === "ISTEK" && txt.includes("ISTEK")) ||
        (want === "SIKAYET" && txt.includes("SIKAYET"))
      ) {
        const forId = lbl.getAttribute && lbl.getAttribute("for");
        const radio =
          (forId ? document.getElementById(forId) : null) ||
          (lbl.querySelector && lbl.querySelector('input[type="radio"]'));
        if (radio) {
          radio.click();
          return { status: "filled", detail: lbl.textContent.trim() };
        }
      }
    }
    return { status: "skipped", detail: "" };
  }

  async function selectTargetInstitution(targetNameOrList, fallbackName) {
    const rawList = Array.isArray(targetNameOrList)
      ? targetNameOrList
      : [targetNameOrList, fallbackName];
    const wanted = rawList
      .map((s) => String(s || "").trim())
      .filter(Boolean);
    if (wanted.length === 0) return { status: "skipped", detail: "" };

    const ctrl = findInstitutionControl();
    if (!ctrl) return { status: "skipped", detail: "" };

    // 1. Native <select>
    if (ctrl.kind === "select") {
      const sel = ctrl.el;
      if (Array.from(sel.options || []).length <= 1) {
        const deadline = Date.now() + 2000;
        while (Date.now() < deadline && Array.from(sel.options || []).length <= 1) {
          await sleep(200);
        }
      }
      const options = Array.from(sel.options || []).filter((o) => {
        const t = normAscii(o.text || "");
        return t && !/^SEC/.test(t);
      });
      for (const query of wanted) {
        const qNorm = normAscii(query);
        const exact = options.filter((o) => normAscii(o.text) === qNorm);
        const chosenList =
          exact.length > 0
            ? exact
            : options.filter((o) => normAscii(o.text).includes(qNorm));
        if (chosenList.length === 1) {
          const chosen = chosenList[0];
          sel.value = chosen.value;
          if (typeof globalScope.jQuery === "function") {
            globalScope.jQuery(sel).val(chosen.value).trigger("change");
          } else if (typeof sel.dispatchEvent === "function") {
            sel.dispatchEvent(new Event("change", { bubbles: true }));
          }
          if (String(sel.value) === String(chosen.value)) {
            return { status: "filled", detail: chosen.text.trim() };
          }
        } else if (chosenList.length > 1) {
          highlightElement(sel, "Birden fazla kurum eşleşti — lütfen seçin: " + query, "#E65100");
          return { status: "ambiguous", detail: chosenList.length + " eşleşme" };
        }
      }
      return { status: "missing", detail: "Hedef kurum listede bulunamadı" };
    }

    // 2. Searchable input / Select2 autocomplete
    const input = ctrl.el;
    const query = wanted[0];
    const qNorm = normAscii(query);
    setInputValue(input, query);

    const deadline = Date.now() + 2500;
    let items = [];
    while (Date.now() < deadline) {
      items = Array.from(
        document.querySelectorAll(
          ".select2-results__option, .ui-menu-item, .autocomplete-suggestion, [role='option']"
        )
      ).filter((el) => {
        const t = normAscii(el.textContent || "");
        return t && !/ARANIYOR|BULUNAMADI|YUKLENIYOR/.test(t);
      });
      if (items.length > 0) break;
      await sleep(150);
    }

    const exact = items.filter((el) => normAscii(el.textContent) === qNorm);
    const matching =
      exact.length > 0
        ? exact
        : items.filter((el) => normAscii(el.textContent).includes(qNorm));

    if (matching.length === 1) {
      const chosen = matching[0];
      const label = String(chosen.textContent || "").trim();
      if (typeof chosen.click === "function") chosen.click();
      return { status: "filled", detail: label };
    }
    if (matching.length > 1) {
      highlightElement(input, "Birden fazla kurum eşleşti — lütfen listeden seçin", "#E65100");
      return { status: "ambiguous", detail: matching.length + " eşleşme" };
    }
    highlightElement(input, "Kurum otomatik seçilemedi — listeden seçin: " + query, "#E65100");
    return { status: "manual", detail: "Arama yazıldı: " + query };
  }

  function fillDirectIdentityForm(payload, fields, filled, skipped) {
    const bindings = [
      { key: "tc", label: "T.C. Kimlik No", selector: 'input[name="Vatandas.TcKimlikNo"]', value: payload.tc || "", mandatory: true },
      { key: "firstName", label: "Ad", selector: 'input[name="Vatandas.Ad"]', value: payload.firstName || "", mandatory: true },
      { key: "lastName", label: "Soyad", selector: 'input[name="Vatandas.Soyad"]', value: payload.lastName || "", mandatory: true },
      { key: "birthDate", label: "Doğum Tarihi", selector: 'input[name="Vatandas.DogumTarihi"]', value: payload.birthDateIso || "", mandatory: true },
      { key: "phone", label: "Cep Telefonu", selector: 'input[name="Vatandas.CepTelefonu"]', value: payload.phone || "", mandatory: true, phone: true },
    ];

    for (const b of bindings) {
      const el = document.querySelector(b.selector);
      if (!el) {
        fields.push({ key: b.key, label: b.label, status: "missing", mandatory: b.mandatory, detail: "Alan bulunamadı" });
        skipped.push(b.key);
        continue;
      }
      if (!b.value) {
        fields.push({ key: b.key, label: b.label, status: "manual", mandatory: b.mandatory, detail: "Profilde boş — formda girebilirsiniz" });
        skipped.push(b.key);
        continue;
      }
      if (setInputValue(el, b.value, b.phone ? { phone: true } : undefined)) {
        fields.push({ key: b.key, label: b.label, status: "filled", mandatory: b.mandatory, detail: "" });
        filled.push(b.key);
      } else {
        fields.push({ key: b.key, label: b.label, status: "missing", mandatory: b.mandatory, detail: "Değer yazılamadı" });
        skipped.push(b.key);
      }
    }

    // Kimlik Seri No: fill only when unlocked via biometric/user preference.
    const seriEl =
      document.querySelector('input[name="Vatandas.SeriSiraNo"]') ||
      document.querySelector('input[name="Vatandas.SeriNo"]') ||
      document.querySelector('input[name="Vatandas.SiraNo"]');
    if (seriEl && payload.idSerial) {
      if (setInputValue(seriEl, payload.idSerial)) {
        fields.push({ key: "idSerial", label: "Kimlik Seri No", status: "filled", mandatory: true, detail: "" });
        filled.push("idSerial");
      } else {
        fields.push({ key: "idSerial", label: "Kimlik Seri No", status: "missing", mandatory: true, detail: "Değer yazılamadı" });
        skipped.push("idSerial");
      }
    } else {
      if (seriEl) {
        highlightElement(seriEl, "Kimlik Seri No — Profil'den şifreli/biyometrik kaydedebilir veya elle girebilirsiniz", "#E65100");
      }
      fields.push({
        key: "idSerial",
        label: "Kimlik Seri No",
        status: "manual",
        mandatory: true,
        detail: "Elle girin (Profil'den şifreli/biyometrik kaydedilebilir)",
      });
      skipped.push("idSerial");
    }

    const kvkkEl = document.querySelector('input[name="Vatandas.KisiselVerilerinKorunmasiKanunu"]');
    const kvkkContainer = kvkkEl
      ? (kvkkEl.closest && kvkkEl.closest("label, .form-group, .checkbox")) ||
        kvkkEl.parentElement ||
        kvkkEl
      : null;
    if (kvkkEl) {
      const kRes = handleKvkkCheckboxWithMemory(kvkkEl, payload);
      fields.push({ key: "kvkk", label: "KVKK Onayı", status: kRes.status, mandatory: true, detail: kRes.detail });
      if (kRes.status === "filled") filled.push("kvkk");
      else skipped.push("kvkk");
    }

    const sendOtpBtn =
      typeof document.getElementById === "function"
        ? document.getElementById("btnOnayKoduGonder")
        : null;

    function updateIdentityNextAction() {
      const serialReady =
        !seriEl || String(seriEl.value || "").trim().length >= 9;
      const kvkkReady = !kvkkEl || kvkkEl.checked === true;
      if (!serialReady && seriEl) {
        if (sendOtpBtn) clearElementGuide(sendOtpBtn);
        highlightElement(
          seriEl,
          "Kimlik Seri No — Profil'den şifreli/biyometrik kaydedebilir veya elle girebilirsiniz",
          "#E65100"
        );
        scrollToElement(seriEl);
        return;
      }
      if (seriEl) clearElementGuide(seriEl);
      if (!kvkkReady && kvkkContainer) {
        if (sendOtpBtn) clearElementGuide(sendOtpBtn);
        highlightElement(
          kvkkContainer,
          "⚠️ KVKK Metni kutusunu onaylayın (sonraki başvurularda otomatik hatırlanır)",
          "#E65100"
        );
        scrollToElement(kvkkContainer);
        return;
      }
      if (kvkkContainer) clearElementGuide(kvkkContainer);
      if (sendOtpBtn && isElementVisible(sendOtpBtn)) {
        highlightElement(
          sendOtpBtn,
          '✅ Bilgiler hazır — "Onay kodu gönder" butonuna basın',
          "#2E7D32"
        );
        scrollToElement(sendOtpBtn);
      }
    }

    updateIdentityNextAction();

    if (
      seriEl &&
      typeof seriEl.addEventListener === "function" &&
      !(seriEl.dataset && seriEl.dataset.sikayetSerialGuideBound === "1")
    ) {
      if (seriEl.dataset) seriEl.dataset.sikayetSerialGuideBound = "1";
      seriEl.addEventListener("input", updateIdentityNextAction);
      seriEl.addEventListener("change", updateIdentityNextAction);
    }
    if (
      kvkkEl &&
      typeof kvkkEl.addEventListener === "function" &&
      !(kvkkEl.dataset && kvkkEl.dataset.sikayetKvkkGuideBound === "1")
    ) {
      if (kvkkEl.dataset) kvkkEl.dataset.sikayetKvkkGuideBound = "1";
      kvkkEl.addEventListener("change", updateIdentityNextAction);
    }
    const kvkkModalApprove =
      typeof document.getElementById === "function"
        ? document.getElementById("kvkkMetniOnay")
        : null;
    if (
      kvkkModalApprove &&
      typeof kvkkModalApprove.addEventListener === "function" &&
      !(kvkkModalApprove.dataset && kvkkModalApprove.dataset.sikayetKvkkModalGuideBound === "1")
    ) {
      if (kvkkModalApprove.dataset) kvkkModalApprove.dataset.sikayetKvkkModalGuideBound = "1";
      kvkkModalApprove.addEventListener("click", () => {
        if (typeof setTimeout === "function") {
          setTimeout(updateIdentityNextAction, 150);
        }
      });
    }

    enhanceOtpInputs();

    const otpEl =
      document.querySelector('input[name="Vatandas.OnayKodu"]') ||
      document.querySelector('input[name="Vatandas.YeniCepTelefonuOnayKodu"]');
    if (otpEl) {
      fields.push({
        key: "smsOtp",
        label: "SMS Onay Kodu",
        status: "manual",
        mandatory: true,
        detail: "SMS kodu geldiğinde klavye üzerinden tek dokunuşla doldurabilirsiniz",
      });
      skipped.push("smsOtp");
    }
  }

  function getWatcherState() {
    if (!globalScope.__sikayetCimerState) {
      globalScope.__sikayetCimerState = {
        intervalId: null,
        lastKnownStep: null,
        lastSavedPayload: null,
        filledSteps: new Set(),
      };
    }
    return globalScope.__sikayetCimerState;
  }

  function ensureStepWatcher(payload) {
    const state = getWatcherState();
    state.lastSavedPayload = payload;
    const currentNow = detectCurrentStep();
    state.lastKnownStep = currentNow;
    if (currentNow !== "unknown" && currentNow !== "auth") {
      state.filledSteps.add(currentNow);
    }
    if (state.intervalId) {
      clearInterval(state.intervalId);
      state.intervalId = null;
    }
    if (typeof setInterval === "undefined") return;
    state.intervalId = setInterval(async () => {
      const host = (globalScope.location?.hostname || "").toLowerCase();
      if (host && !host.includes("cimer.gov.tr")) {
        clearInterval(state.intervalId);
        state.intervalId = null;
        state.lastSavedPayload = null;
        return;
      }
      const current = detectCurrentStep();
      if (
        current !== "unknown" &&
        current !== "auth" &&
        current !== state.lastKnownStep &&
        state.lastSavedPayload
      ) {
        state.lastKnownStep = current;
        clearAllGuides();
        await sleep(250);
        const res = await runAutofill(state.lastSavedPayload);
        if (messageBridge() && messageBridge().postMessage) {
          messageBridge().postMessage(res);
        }
      }
    }, 600);
    if (state.intervalId && typeof state.intervalId.unref === "function") {
      state.intervalId.unref();
    }
  }

  function handleCimerFileUpload(data, fields, filled, skipped) {
    const found = findVisibleFileUploadTarget();
    if (!found || !found.target) {
      return { hasVisible: false, target: null, pending: false };
    }
    const { input, target } = found;
    const photosDone =
      data.photosAlreadyUploaded === true ||
      (input && input.dataset && input.dataset.sikayetUploaded === "1") ||
      Boolean(input && input.files && input.files.length > 0);
    if (photosDone) {
      fields.push({ key: "photo", label: "Ek Dosya", status: "filled", mandatory: false, detail: "Fotoğraf eklendi" });
      filled.push("photo");
      return { hasVisible: true, target, pending: false };
    }
    if ((data.photoCount || 0) > 0) {
      highlightElement(
        target,
        "📷 " + data.photoCount + ' fotoğrafınız hazır — "Dosya Seçiniz"e dokunun, otomatik eklenecek',
        "#0277BD"
      );
      scrollToElement(target);
      fields.push({ key: "photo", label: "Ek Dosya", status: "manual", mandatory: false, detail: data.photoCount + " fotoğraf hazır" });
      skipped.push("photo");

      if (
        input &&
        typeof input.addEventListener === "function" &&
        !(input.dataset && input.dataset.sikayetWatched === "1")
      ) {
        if (input.dataset) input.dataset.sikayetWatched = "1";
        input.addEventListener("change", () => {
          if (input.files && input.files.length > 0) {
            if (input.dataset) input.dataset.sikayetUploaded = "1";
            clearElementGuide(target);
            if (messageBridge() && messageBridge().postMessage) {
              messageBridge().postMessage(
                JSON.stringify({
                  ok: true,
                  fields: [
                    {
                      key: "photo",
                      label: "Ek Dosya",
                      status: "filled",
                      mandatory: false,
                      detail: "Fotoğraf eklendi",
                    },
                  ],
                  filled: [],
                  skipped: [],
                  warnings: [],
                })
              );
            }
            const nextBtn = findNextStepButton();
            if (nextBtn) {
              highlightElement(nextBtn, "➡️ Dosya eklendi — hızlıca İleri'ye basın", "#2E7D32");
              scrollToElement(nextBtn);
            }
          }
        });
      }
      return { hasVisible: true, target, pending: true };
    }
    return { hasVisible: true, target, pending: false };
  }

  async function runAutofill(payload) {
    const fields = [];
    const filled = [];
    const skipped = [];
    const warnings = [];
    const data = payload || {};

    try {
      if (isLoginOrIdentityScreen()) {
        return JSON.stringify({
          ok: true,
          fields: [
            {
              key: "auth",
              label: "e-Devlet Girişi",
              status: "manual",
              mandatory: true,
              detail: "Önce e-Devlet girişini tamamlayıp başvuru ekranına geçin",
            },
          ],
          filled: [],
          skipped: ["auth"],
          warnings: [],
        });
      }

      enhanceOtpInputs();

      const step = detectCurrentStep();

      // Screen 1: cimer.gov.tr direct citizen identity form
      if (step === "identity") {
        fillDirectIdentityForm(data, fields, filled, skipped);
        ensureStepWatcher(data);
        return JSON.stringify({ ok: true, step, fields, filled, skipped, warnings });
      }

      // Screen 2: SMS OTP verification screen (#OnayKoduArea)
      if (step === "sms_otp") {
        const otpEl =
          (typeof document.getElementById === "function" &&
            document.getElementById("Vatandas_OnayKodu")) ||
          document.querySelector('input[name="Vatandas.OnayKodu"]');
        const loginBtn =
          typeof document.getElementById === "function"
            ? document.getElementById("btnGirisYap")
            : null;
        if (otpEl && typeof otpEl.setAttribute === "function") {
          otpEl.setAttribute("autocomplete", "one-time-code");
          otpEl.setAttribute("inputmode", "numeric");
        }
        const updateOtpGuide = () => {
          const ready = otpEl && String(otpEl.value || "").trim().length >= 6;
          if (ready && loginBtn) {
            if (otpEl) clearElementGuide(otpEl);
            highlightElement(
              loginBtn,
              '✅ Onay kodu girildi — "Devam Et" butonuna basın',
              "#2E7D32"
            );
            scrollToElement(loginBtn);
          } else if (otpEl) {
            if (loginBtn) clearElementGuide(loginBtn);
            highlightElement(
              otpEl,
              "📱 SMS ile gelen 6 haneli onay kodunu girin",
              "#0277BD"
            );
            scrollToElement(otpEl);
          }
        };
        updateOtpGuide();
        if (
          otpEl &&
          typeof otpEl.addEventListener === "function" &&
          !(otpEl.dataset && otpEl.dataset.sikayetOtpGuideBound === "1")
        ) {
          if (otpEl.dataset) otpEl.dataset.sikayetOtpGuideBound = "1";
          otpEl.addEventListener("input", updateOtpGuide);
        }
        fields.push({
          key: "smsOtp",
          label: "SMS Onay Kodu",
          status: "manual",
          mandatory: true,
          detail: "SMS ile gelen 6 haneli kodu girip Devam Et'e basın",
        });
        skipped.push("smsOtp");
        ensureStepWatcher(data);
        return JSON.stringify({ ok: true, step, fields, filled, skipped, warnings });
      }

      // Screen 3: /Basvuru/ Wizard Step 1 (1 Kimlik Bilgileri — choose Başvuru Türü, click İleri)
      if (step === "basvuru_type") {
        const want = normAscii(data.contentType || "ŞİKAYET");
        const isRequest = want === "TALEP" || want === "ISTEK";
        const radioId = isRequest ? "rdBasvuruTipi1" : "rdBasvuruTipi5";
        const chosenLabel = isRequest ? "İstek" : "Şikayet";
        const exactRadio =
          typeof document.getElementById === "function"
            ? document.getElementById(radioId)
            : null;
        let selected = false;
        if (exactRadio) {
          if (!exactRadio.checked && typeof exactRadio.click === "function") {
            exactRadio.click();
          }
          exactRadio.checked = true;
          if (typeof globalScope.jQuery === "function") {
            globalScope.jQuery(exactRadio).prop("checked", true).trigger("change");
          } else if (typeof exactRadio.dispatchEvent === "function") {
            exactRadio.dispatchEvent(new Event("change", { bubbles: true }));
          }
          selected = true;
          fields.push({
            key: "contentType",
            label: "Başvuru Türü",
            status: "filled",
            mandatory: true,
            detail: chosenLabel,
          });
          filled.push("contentType");
        } else {
          const fallbackRes = selectApplicationTypeRadio(data.contentType);
          selected = fallbackRes.status === "filled";
          fields.push({
            key: "contentType",
            label: "Başvuru Türü",
            status: selected ? "filled" : "manual",
            mandatory: true,
            detail: selected ? fallbackRes.detail : chosenLabel,
          });
          if (selected) filled.push("contentType");
          else skipped.push("contentType");
        }

        const nextBtn = findNextStepButton();
        if (nextBtn) {
          highlightElement(
            nextBtn,
            '✅ Başvuru türü seçildi (' + chosenLabel + ') — "İleri" butonuna basın',
            "#2E7D32"
          );
          scrollToElement(nextBtn);
        }
        ensureStepWatcher(data);
        return JSON.stringify({ ok: true, step, fields, filled, skipped, warnings });
      }

      // Standalone attachments screen
      if (step === "attachments") {
        const fileRes = handleCimerFileUpload(data, fields, filled, skipped);
        if (!fileRes.pending) {
          const nextBtn = findNextStepButton();
          if (nextBtn) {
            highlightElement(nextBtn, "➡️ Dosyayı kontrol edip hızlıca İleri'ye basın", "#2E7D32");
            scrollToElement(nextBtn);
          }
        }
        ensureStepWatcher(data);
        return JSON.stringify({ ok: true, step, fields, filled, skipped, warnings });
      }

      // Step 3: standalone institution selection screen
      if (step === "institution") {
        const instList =
          Array.isArray(data.targetInstitutions) && data.targetInstitutions.length > 0
            ? data.targetInstitutions
            : [data.targetInstitution, data.fallbackInstitution].filter(Boolean);
        const instRes = await selectTargetInstitution(instList, data.fallbackInstitution);
        fields.push({ key: "institution", label: "Hedef Kurum", status: instRes.status, mandatory: true, detail: instRes.detail });
        if (instRes.status === "filled") filled.push("institution");
        else skipped.push("institution");

        const fileRes = handleCimerFileUpload(data, fields, filled, skipped);
        const yasalRes = handleYasalBilgilendirmeWithMemory(data);
        if (yasalRes) {
          fields.push({ key: "yasalBilgilendirme", label: "Yasal Bilgilendirme", status: yasalRes.status, mandatory: true, detail: yasalRes.detail });
          if (yasalRes.status === "filled") filled.push("yasalBilgilendirme");
          else skipped.push("yasalBilgilendirme");
        }

        const submitBtn = findFinalSubmitButton();
        if (
          submitBtn &&
          instRes.status === "filled" &&
          !fileRes.pending &&
          (!yasalRes || yasalRes.status === "filled")
        ) {
          highlightElement(submitBtn, '✅ Kurum seçildi — "Başvuruyu Tamamla" butonuna basın', "#2E7D32");
          scrollToElement(submitBtn);
        }
        fields.push({ key: "submit", label: "Başvuruyu Onayla", status: "manual", mandatory: true, detail: "Seçili kurumu kontrol edip başvuruyu tamamlayın" });
        skipped.push("submit");
        ensureStepWatcher(data);
        return JSON.stringify({ ok: instRes.status !== "missing", step, fields, filled, skipped, warnings });
      }

      // Step 2: application text screen (also attempts institution if rendered on same page)
      const typeRes = selectApplicationTypeRadio(data.contentType);
      if (typeRes.status === "filled") {
        fields.push({ key: "contentType", label: "Başvuru Türü", status: "filled", mandatory: false, detail: typeRes.detail });
        filled.push("contentType");
      }

      const descEl = findVisibleDescriptionTextarea();

      if (descEl && setInputValue(descEl, data.description)) {
        fields.push({ key: "description", label: "Başvuru Metni", status: "filled", mandatory: true, detail: "" });
        filled.push("description");
      } else {
        fields.push({
          key: "description",
          label: "Başvuru Metni",
          status: "missing",
          mandatory: true,
          detail: "Başvuru metni alanı bulunamadı — üstteki kopyala çiplerini kullanabilirsiniz",
        });
        skipped.push("description");
        warnings.push("Başvuru metni alanı bulunamadı.");
      }

      if (findInstitutionControl()) {
        const instList =
          Array.isArray(data.targetInstitutions) && data.targetInstitutions.length > 0
            ? data.targetInstitutions
            : [data.targetInstitution, data.fallbackInstitution].filter(Boolean);
        const instRes = await selectTargetInstitution(instList, data.fallbackInstitution);
        if (instRes.status !== "skipped") {
          fields.push({ key: "institution", label: "Hedef Kurum", status: instRes.status, mandatory: true, detail: instRes.detail });
          if (instRes.status === "filled") filled.push("institution");
          else skipped.push("institution");
        }
      }

      const yasalRes = handleYasalBilgilendirmeWithMemory(data);
      if (yasalRes) {
        fields.push({ key: "yasalBilgilendirme", label: "Yasal Bilgilendirme", status: yasalRes.status, mandatory: true, detail: yasalRes.detail });
        if (yasalRes.status === "filled") filled.push("yasalBilgilendirme");
        else skipped.push("yasalBilgilendirme");
      }

      const fileRes = handleCimerFileUpload(data, fields, filled, skipped);
      if (!fileRes.pending && (!yasalRes || yasalRes.status === "filled")) {
        const nextBtn = findNextStepButton();
        if (nextBtn) {
          highlightElement(nextBtn, "➡️ Metni kontrol edip hızlıca İleri'ye basın", "#2E7D32");
          scrollToElement(nextBtn);
        } else if (descEl) {
          scrollToElement(descEl);
        }
      }

      fields.push({
        key: "submit",
        label: "Kurum Seçimi & Gönder",
        status: "manual",
        mandatory: true,
        detail: "Üstteki Kurum Adı çipini kullanıp başvuruyu kontrol ederek gönderin",
      });
      skipped.push("submit");

      ensureStepWatcher(data);
      const ok = !fields.some((f) => f.mandatory && f.status !== "filled" && f.status !== "manual");
      return JSON.stringify({ ok, step, fields, filled, skipped, warnings });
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

  globalScope.__sikayetAutofill = runAutofill;
  globalScope.__sikayetScrollToPhoto = function () {
    const found = findVisibleFileUploadTarget();
    if (found && found.target) {
      scrollToElement(found.target);
    }
  };

  if (typeof module !== "undefined" && module.exports) {
    module.exports = {
      normAscii,
      hashConsentText,
      isLoginOrIdentityScreen,
      isDirectIdentityForm,
      detectCurrentStep,
      isElementVisible,
      findVisibleFileUploadTarget,
      findNextStepButton,
      findFinalSubmitButton,
      handleYasalBilgilendirmeWithMemory,
      enhanceOtpInputs,
      selectTargetInstitution,
      runAutofill,
      stopYasalWatcher,
      stopStepWatcher: () => {
        stopYasalWatcher();
        const state = globalScope.__sikayetCimerState;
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
