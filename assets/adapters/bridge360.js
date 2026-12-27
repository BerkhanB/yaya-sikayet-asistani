(function (globalScope) {
  "use strict";

  // S-31 cross-runtime note: mirrors Dart `GeoUtils.parseStreetCanonical`
  // (`lib/core/geo/geo_utils.dart`) and `assets/adapters/ulakbel.js` normalization
  // rules. Keep both runtimes aligned; verified by `test/core/geo_utils_test.dart`
  // and `test/adapters/js_adapters_test.mjs`.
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

  /**
   * Unicode NFD-safe Turkish -> ASCII uppercase normalization.
   * Prevents JavaScript's 'İ'.toLowerCase() -> 'i\u0307' combining-dot mismatch.
   */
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

  async function waitForSelector(selector, timeoutMs) {
    const deadline = Date.now() + (timeoutMs || 8000);
    while (Date.now() < deadline) {
      const el = document.querySelector(selector);
      if (el) return el;
      await sleep(150);
    }
    return null;
  }

  // --- Visual Guided Highlights & Tooltips ---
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

  function resolveGuideTarget(el) {
    if (!el) return null;
    if (typeof el.closest === "function") {
      return el.closest("aphel-phonebox, aphel-textbox") || el;
    }
    return el;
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

  function highlightField(el, message, kind) {
    if (!el || typeof document === "undefined" || !document.createElement) return;
    const palette =
      kind === "photo"
        ? { border: "#0277BD", bg: "#0277BD", glow: "rgba(2,119,189,0.22)" }
        : kind === "success"
        ? { border: "#2E7D32", bg: "#2E7D32", glow: "rgba(46,125,50,0.20)" }
        : { border: "#E65100", bg: "#E65100", glow: "rgba(230,81,0,0.25)" };

    if (typeof el.setAttribute === "function") {
      el.setAttribute("data-sikayet-highlighted", kind || "warn");
    }
    if (el.style) {
      el.style.outline = "3px solid " + palette.border;
      el.style.outlineOffset = "2px";
      el.style.borderRadius = "6px";
      el.style.boxShadow = "0 0 0 5px " + palette.glow;
    }

    // Remove existing pill directly above this element if any
    if (el.previousElementSibling && el.previousElementSibling.classList?.contains("sikayet-guide-pill")) {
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

  function isCaptchaSolved(box) {
    if (typeof document !== "undefined" && typeof document.querySelectorAll === "function") {
      const responses = document.querySelectorAll(
        'textarea[name="g-recaptcha-response"], #g-recaptcha-response'
      );
      for (const el of Array.from(responses)) {
        if (String(el && el.value ? el.value : "").trim().length > 0) {
          return true;
        }
      }
    }
    if (globalScope.grecaptcha && typeof globalScope.grecaptcha.getResponse === "function") {
      try {
        const res = String(globalScope.grecaptcha.getResponse() || "").trim();
        if (res.length > 0) return true;
      } catch (_) {}
    }
    if (globalScope.angular && typeof globalScope.angular.element === "function" && box) {
      try {
        const sc = globalScope.angular.element(box).scope?.();
        const modelVal = String(
          (sc && sc.form && sc.form.captchaValidationResponse) || (sc && sc.ngModel) || ""
        ).trim();
        if (modelVal.length > 0) return true;
      } catch (_) {}
    }
    return false;
  }

  function findSubmitButton() {
    if (typeof document === "undefined") return null;
    const byId = document.getElementById && document.getElementById("split-button");
    if (byId && byId.offsetParent !== null) {
      return byId;
    }
    if (typeof document.querySelectorAll !== "function") return byId || null;
    const candidates = Array.from(
      document.querySelectorAll('button, input[type="submit"], input[type="button"]')
    );
    const ngSend = candidates.find(
      (el) =>
        el.offsetParent !== null &&
        String(el.getAttribute?.("ng-click") || "").includes("send(")
    );
    if (ngSend) return ngSend;
    for (const el of candidates) {
      if (el.offsetParent === null) continue;
      const txt = normAscii(el.textContent || el.value || "");
      if (!txt || /(GERI|IPTAL|ILERI|SMS|KOD|SORGULA)/.test(txt)) continue;
      if (/\b(GONDER|BASVURU YAP|KAYDET|TAMAMLA)\b/.test(txt)) {
        return el;
      }
    }
    return byId || null;
  }

  function isElementVisible(el) {
    if (!el) return false;
    if (el.style) {
      if (el.style.display === "none" || el.style.visibility === "hidden") {
        return false;
      }
    }
    if (el.classList && typeof el.classList.contains === "function") {
      if (el.classList.contains("ng-hide") || el.classList.contains("hide")) {
        return false;
      }
    }
    if ("offsetParent" in el && el.offsetParent === null) {
      return false;
    }
    return true;
  }

  function findPageIssue() {
    if (typeof document !== "undefined" && typeof document.querySelectorAll === "function") {
      const errNodes = Array.from(
        document.querySelectorAll(
          '.alert-danger, .help-block.text-danger, [role="alert"], .error-indicator-select'
        )
      );
      for (const el of errNodes) {
        if (!isElementVisible(el)) continue;
        const txt = String(el.textContent || "").replace(/\s+/g, " ").trim();
        const isErrorBox =
          el.classList &&
          typeof el.classList.contains === "function" &&
          el.classList.contains("error-indicator-select");
        if (!txt && !isErrorBox) continue;
        return {
          element: el,
          message: txt
            ? "⚠️ Sayfa uyarısı: " + txt
            : "⚠️ İşaretli alandaki eksik veya hatalı bilgiyi düzeltin",
        };
      }

      const warned = Array.from(
        document.querySelectorAll('[data-sikayet-highlighted="warn"]')
      );
      for (const el of warned) {
        if (!isElementVisible(el)) continue;
        const msg =
          el.previousElementSibling && el.previousElementSibling.textContent
            ? String(el.previousElementSibling.textContent).trim()
            : "⚠️ İşaretli alandaki eksik veya hatalı bilgiyi düzeltin";
        return { element: el, message: msg };
      }

      const kvkkNodes = Array.from(
        document.querySelectorAll(
          'input#isKvkk, input[ng-model="kvkk.isKvkk"], input[ng-model*="kvkk" i][type="checkbox"], input[ng-change="kvkkChanged()"]'
        )
      );
      const uniqueKvkk = [];
      for (const k of kvkkNodes) {
        if (!uniqueKvkk.includes(k)) uniqueKvkk.push(k);
      }
      for (let i = 0; i < uniqueKvkk.length; i++) {
        const box = uniqueKvkk[i];
        if (!box.checked && isElementVisible(box)) {
          const meta = extractCheckboxConsentMeta(box, "kvkk_" + i);
          return {
            element: meta.container || box,
            message:
              "⚠️ KVKK onay kutusunu işaretleyin (sonraki başvurularda otomatik hatırlanır)",
          };
        }
      }
    }

    const submitBtn = findSubmitButton();
    if (
      submitBtn &&
      (submitBtn.disabled === true ||
        submitBtn.getAttribute?.("aria-disabled") === "true")
    ) {
      return {
        element: submitBtn,
        message:
          "⚠️ Gönder butonu henüz aktif değil — sayfadaki eksik alanları ve onay kutularını tamamlayın",
      };
    }

    return null;
  }

  let lastShownIssueEl = null;
  let lastShownIssueMsg = "";

  function transitionCaptchaToSubmit(captchaBox, requiresSmsOtp) {
    if (!isCaptchaSolved(captchaBox)) return false;
    clearElementGuide(captchaBox);
    const issue = findPageIssue();
    if (issue && issue.element) {
      if (issue.element !== lastShownIssueEl || issue.message !== lastShownIssueMsg) {
        lastShownIssueEl = issue.element;
        lastShownIssueMsg = issue.message;
        highlightField(issue.element, issue.message, "warn");
        scrollToElement(issue.element);
      }
      return false;
    }
    lastShownIssueEl = null;
    lastShownIssueMsg = "";
    stopCaptchaWatcher();
    const submitBtn = findSubmitButton();
    if (submitBtn) {
      const submitMsg = requiresSmsOtp
        ? '✅ "Ben robot değilim" tamamlandı — SMS kodunu girip "Gönder" butonuna basın'
        : '✅ Doğrulama tamamlandı — "Gönder" butonuna basıp başvuruyu gönderin';
      highlightField(submitBtn, submitMsg, "success");
      scrollToElement(submitBtn);
    }
    return true;
  }

  function highlightCaptchaBox(requiresSmsOtp) {
    stopCaptchaWatcher();
    lastShownIssueEl = null;
    lastShownIssueMsg = "";
    if (typeof document === "undefined") return null;
    const iframe = document.querySelector('iframe[src*="recaptcha"]');
    const box =
      document.querySelector("div[vc-recaptcha], .g-recaptcha") ||
      iframe?.parentElement?.parentElement ||
      iframe?.parentElement ||
      iframe;
    if (!box) return null;
    if (transitionCaptchaToSubmit(box, requiresSmsOtp)) {
      return findSubmitButton() || box;
    }
    if (!isCaptchaSolved(box)) {
      const msg = requiresSmsOtp
        ? '🤖 SMS kodunu ve "Ben robot değilim" doğrulamasını tamamlayıp Gönder\'e basın'
        : '🤖 "Ben robot değilim" doğrulamasını işaretleyip Gönder\'e basın';
      highlightField(box, msg, "success");
      scrollToElement(box);
    }
    if (typeof setInterval === "function") {
      let ticks = 0;
      captchaWatcherId = setInterval(() => {
        ticks++;
        if (transitionCaptchaToSubmit(box, requiresSmsOtp) || ticks >= 750) {
          stopCaptchaWatcher();
        }
      }, 400);
      if (captchaWatcherId && typeof captchaWatcherId.unref === "function") {
        captchaWatcherId.unref();
      }
    }
    return box;
  }

  function highlightPhotoUploadButton(photoCount, alreadyUploaded, requiresSmsOtp) {
    if (!photoCount || photoCount <= 0 || typeof document === "undefined") return null;
    const fileInput = document.getElementById("webTicketImage") || document.querySelector('input[type="file"][accept*="image"]');
    if (!fileInput) return null;

    const hasExistingUpload =
      alreadyUploaded === true ||
      fileInput.dataset?.sikayetUploaded === "1" ||
      (fileInput.files && fileInput.files.length > 0);
    if (hasExistingUpload) {
      return null;
    }

    const target =
      fileInput.closest("label") ||
      fileInput.closest("button") ||
      (fileInput.parentElement && fileInput.parentElement.querySelector("button, a, i, span")) ||
      fileInput.parentElement ||
      fileInput;

    const msg =
      "📷 " +
      photoCount +
      " fotoğrafınız hazır — buraya dokunun, otomatik eklenecek";
    highlightField(target, msg, "photo");

    // Once user attaches photo(s), mark uploaded, remove photo guide, notify bridge, and focus reCAPTCHA!
    if (!fileInput.dataset.sikayetWatched) {
      fileInput.dataset.sikayetWatched = "1";
      fileInput.addEventListener("change", () => {
        if (fileInput.files && fileInput.files.length > 0) {
          fileInput.dataset.sikayetUploaded = "1";
          clearElementGuide(target);
          highlightCaptchaBox(requiresSmsOtp === true);
          if (messageBridge() && messageBridge().postMessage) {
            messageBridge().postMessage(
              JSON.stringify({
                ok: true,
                fields: [
                  {
                    key: "photo",
                    label: "Fotoğraf",
                    status: "filled",
                    mandatory: false,
                    detail: "Fotoğraf eklendi",
                  },
                ],
                filled: ["photo"],
                skipped: [],
                warnings: [],
              })
            );
          }
        }
      });
    }
    return target;
  }

  function setAngularInput(el, value, opts) {
    if (!el || value === undefined || value === null || value === "") return false;
    const expected = String(value);
    el.focus();
    const proto =
      el.tagName === "TEXTAREA"
        ? globalScope.HTMLTextAreaElement?.prototype
        : globalScope.HTMLInputElement?.prototype;
    const setter = proto && Object.getOwnPropertyDescriptor(proto, "value")?.set;
    if (setter) setter.call(el, expected);
    else el.value = expected;

    el.dispatchEvent(new Event("input", { bubbles: true }));
    el.dispatchEvent(new Event("change", { bubbles: true }));
    if (globalScope.angular) {
      try {
        const ngEl = globalScope.angular.element(el);
        ngEl.triggerHandler("input");
        ngEl.triggerHandler("change");
      } catch (_) {}
    }
    el.dispatchEvent(new Event("blur", { bubbles: true }));
    // S-15: verify DOM actually accepted the value before reporting filled.
    const actual = String(el.value === undefined || el.value === null ? "" : el.value);
    if (actual === expected || normAscii(actual) === normAscii(expected)) {
      return true;
    }
    if (opts && opts.phone === true) {
      const expDigits = normalizePhoneDigits(expected);
      const actDigits = normalizePhoneDigits(actual);
      if (expDigits.length >= 10 && actDigits === expDigits) {
        return true;
      }
      if (globalScope.angular && typeof globalScope.angular.element === "function") {
        try {
          const sc = globalScope.angular.element(el).scope?.();
          const modelDigits = normalizePhoneDigits(
            sc?.ngModel ?? sc?.form?.cellPhoneNumber
          );
          if (expDigits.length >= 10 && modelDigits === expDigits) {
            return true;
          }
        } catch (_) {}
      }
    }
    return false;
  }

  // --- S-33: Per-portal KVKK consent memory helpers ---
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
    const hasDeclaration =
      norm.includes("BILGILERIM DOGRUDUR") ||
      norm.includes("DOGRU OLDUGUNU") ||
      norm.includes("SORUMLULUK") ||
      norm.includes("SORUMLULUGU") ||
      norm.includes("BEYAN EDERIM") ||
      norm.includes("TAAHHUT");
    return !hasDeclaration;
  }

  function extractCheckboxConsentMeta(box, fallbackKey) {
    let container =
      (box.closest && box.closest("label, .checkbox, .form-group, tr, .row")) ||
      box.parentElement ||
      box;
    let labelText = String(container?.textContent || "")
      .replace(/\s+/g, " ")
      .trim();

    if (labelText.length < 8 && box.id && typeof document !== "undefined" && document.querySelector) {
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
        if (tag === "FORM" || tag === "TABLE" || tag === "BODY") break;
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
    return {
      key: String(key),
      container,
      labelText,
      labelPreview: labelText.slice(0, 80),
      textHash,
      rememberable: Boolean(textHash && isRememberableKvkkLabel(labelText)),
    };
  }

  function bindConsentListener(box, meta, payload) {
    if (!box || !meta.rememberable || !meta.textHash) return;
    if (box.dataset && box.dataset.sikayetConsentBound === "1") return;
    if (typeof box.addEventListener !== "function") return;
    if (box.dataset) box.dataset.sikayetConsentBound = "1";
    box.addEventListener("change", (ev) => {
      if (box.checked && typeof clearElementGuide === "function") {
        clearElementGuide(meta.container || box);
        if (typeof document !== "undefined" && typeof document.querySelectorAll === "function") {
          const allKvkk = Array.from(
            document.querySelectorAll(
              'input#isKvkk, input[ng-model="kvkk.isKvkk"], input[ng-model*="kvkk" i][type="checkbox"], input[ng-change="kvkkChanged()"]'
            )
          );
          const allChecked = allKvkk.length > 0 && allKvkk.every((b) => b.checked === true);
          const hasPhotoPill = Array.from(
            document.querySelectorAll(".sikayet-guide-pill")
          ).some((p) => String(p.textContent || "").includes("fotoğraf"));
          if (allChecked && !hasPhotoPill) {
            highlightCaptchaBox(payload.requiresSmsOtp === true);
          }
        }
      }
      if (!ev || ev.isTrusted !== true || box.__sikayetScriptClick === true) {
        return;
      }
      if (!messageBridge() || !messageBridge().postMessage) {
        return;
      }
      messageBridge().postMessage(
        JSON.stringify({
          type: "consentEvent",
          action: box.checked ? "approve" : "revoke",
          portalId: payload.portalId || "",
          formType: payload.formType || (payload.isV2 ? "bridge360_v2" : "bridge360_v1"),
          checkboxKey: meta.key,
          textHash: meta.textHash,
          labelPreview: meta.labelPreview,
        })
      );
    });
  }

  function handleKvkkCheckboxesWithMemory(boxes, payload) {
    const rememberedMap =
      payload.autoCheckConsents === true &&
      payload.rememberedConsents &&
      typeof payload.rememberedConsents === "object"
        ? payload.rememberedConsents
        : {};
    let autoCheckedCount = 0;
    let failedReadback = 0;
    let approvedDate = "";
    let firstUncheckedEl = null;
    boxes.forEach((box, idx) => {
      const meta = extractCheckboxConsentMeta(box, "kvkk_" + idx);
      bindConsentListener(box, meta, payload);
      const saved = rememberedMap[meta.key];
      if (meta.rememberable && meta.textHash && saved && saved.textHash && saved.textHash === meta.textHash) {
        if (!box.checked) {
          box.__sikayetScriptClick = true;
          try {
            box.click();
          } finally {
            box.__sikayetScriptClick = false;
          }
        }
        if (box.checked === true) {
          autoCheckedCount++;
          approvedDate = approvedDate || String(saved.approvedDate || "");
        } else {
          failedReadback++;
          if (!firstUncheckedEl) firstUncheckedEl = meta.container || box;
        }
      } else if (!box.checked && !firstUncheckedEl) {
        firstUncheckedEl = meta.container || box;
      }
    });
    if (failedReadback > 0) {
      return {
        status: "missing",
        detail: "KVKK kutusu otomatik işaretlenemedi; kendiniz işaretleyin",
        targetElement: firstUncheckedEl,
      };
    }
    if (firstUncheckedEl) {
      return {
        status: "manual",
        detail: "KVKK onay kutusunu kendiniz işaretleyin",
        targetElement: firstUncheckedEl,
      };
    }
    if (autoCheckedCount > 0) {
      return {
        status: "filled",
        detail: approvedDate
          ? "Daha önce " + approvedDate + " tarihinde onayladığınız için işaretlendi"
          : "Daha önce onayladığınız için işaretlendi",
        targetElement: null,
      };
    }
    return {
      status: "manual",
      detail: "KVKK onay kutusunu kendiniz işaretleyin",
      targetElement: null,
    };
  }

  function setNativeSelectByText(selectEl, text) {
    if (!selectEl || !text) return false;
    const target = normAscii(text);
    const options = Array.from(selectEl.options || []);
    const match = options.find(
      (opt) => normAscii(opt.textContent) === target || normAscii(opt.value) === target
    );
    if (!match) return false;
    selectEl.value = match.value;
    selectEl.dispatchEvent(new Event("change", { bubbles: true }));
    if (globalScope.angular) {
      try {
        globalScope.angular.element(selectEl).triggerHandler("change");
      } catch (_) {}
    }
    return true;
  }

  function findVisibleInput(selector) {
    const candidates = Array.from(document.querySelectorAll(selector));
    return candidates.find((el) => el.offsetParent !== null) || candidates[0] || null;
  }

  function getUiSelectContainer(ngModelAttr) {
    const container = document.querySelector(`div[ng-model="${ngModelAttr}"]`);
    if (!container) return null;
    return container.querySelector('div[ng-hide="hasError"]') || container;
  }

  function getUiSelectSelectedText(ngModelAttr) {
    const wrap = getUiSelectContainer(ngModelAttr);
    if (!wrap) return "";
    const matchEl = wrap.querySelector(".ui-select-match-text, .ui-select-match");
    return (matchEl?.textContent || "").trim();
  }

  function openUiSelect(visibleWrap) {
    const toggle = visibleWrap.querySelector(".ui-select-toggle");
    if (!toggle) return false;
    toggle.dispatchEvent(new MouseEvent("mousedown", { bubbles: true }));
    toggle.click();
    return true;
  }

  async function waitUiSelectRows(visibleWrap, maxAttempts) {
    for (let i = 0; i < (maxAttempts || 16); i++) {
      await sleep(140);
      // Query ONLY one level (inner preferred) so nested row + row-inner are never double-counted!
      let rawRows = Array.from(
        visibleWrap.querySelectorAll(".ui-select-choices-row-inner")
      );
      if (rawRows.length === 0) {
        rawRows = Array.from(
          visibleWrap.querySelectorAll(".ui-select-choices-row")
        );
      }
      const seen = new Set();
      const deduped = [];
      for (const r of rawRows) {
        const key = normAscii(r.textContent);
        if (key && !seen.has(key)) {
          seen.add(key);
          deduped.push(r);
        }
      }
      if (deduped.length > 0) return deduped;
    }
    return [];
  }

  /**
   * Resilient AngularJS ui-select selector:
   * 1. Opens dropdown and reads ALL already-loaded rows WITHOUT typing first
   *    (avoids AngularJS 1.x's broken Turkish 'İ'.toLowerCase() -> 'i\u0307' filter bug!).
   * 2. Only types a safe search query if 0 rows rendered initially.
   * 3. Uses NFD-safe normAscii for neighborhoods and smart Turkish abbreviation scoring for streets.
   */
  async function selectUiSelect(ngModelAttr, rawQuery, isStreet) {
    if (!rawQuery) return { status: "skipped", element: getUiSelectContainer(ngModelAttr) };
    const visibleWrap = getUiSelectContainer(ngModelAttr);
    if (!visibleWrap) return { status: "missing", detail: "Alan bulunamadı", element: null };

    if (!openUiSelect(visibleWrap)) {
      return { status: "missing", detail: "Açılır liste bulunamadı", element: visibleWrap };
    }

    // Step A: Read directly rendered choices WITHOUT typing (fixes NİSBETİYE / İ bug!)
    let rows = await waitUiSelectRows(visibleWrap, 14);

    // Step B: Fallback search only if dropdown did not list rows until typed
    if (rows.length === 0) {
      const searchInput = visibleWrap.querySelector(
        'input[type="search"], input.ui-select-search'
      );
      if (searchInput) {
        const parsedStreet = isStreet ? parseStreetCanonical(rawQuery) : null;
        // Avoid uppercase 'İ' in search input; use lowercase Turkish
        const safeTerm = (
          isStreet && parsedStreet && parsedStreet.core
            ? parsedStreet.core
            : rawQuery
        ).toLocaleLowerCase("tr-TR");
        setAngularInput(searchInput, safeTerm);
        rows = await waitUiSelectRows(visibleWrap, 14);
      }
    }

    if (rows.length === 0) {
      return {
        status: "missing",
        detail: "Seçenek listelenmedi: " + rawQuery,
        element: visibleWrap,
      };
    }

    const texts = rows.map((r) => (r.textContent || "").trim());

    if (isStreet) {
      const picked = pickBestStreetOption(rawQuery, texts);
      if (picked.status === "matched" && rows[picked.index]) {
        rows[picked.index].click();
        return { status: "filled", detail: picked.matchedText, element: visibleWrap };
      }
      if (picked.status === "ambiguous") {
        return {
          status: "ambiguous",
          detail: "Birden fazla eşleşme: " + picked.candidates.slice(0, 3).join(", "),
          element: visibleWrap,
        };
      }
      return {
        status: "missing",
        detail: "Eşleşen sokak yok: " + rawQuery,
        element: visibleWrap,
      };
    }

    // Neighborhood matching (NFD-safe ASCII folded)
    const qNorm = normAscii(rawQuery);
    const exactIndices = [];
    const partialIndices = [];
    texts.forEach((t, idx) => {
      const n = normAscii(t);
      if (n === qNorm) exactIndices.push(idx);
      else if (n.includes(qNorm) || qNorm.includes(n)) partialIndices.push(idx);
    });

    if (exactIndices.length === 1) {
      rows[exactIndices[0]].click();
      return { status: "filled", detail: texts[exactIndices[0]], element: visibleWrap };
    }
    if (partialIndices.length === 1) {
      rows[partialIndices[0]].click();
      return { status: "filled", detail: texts[partialIndices[0]], element: visibleWrap };
    }
    if (partialIndices.length > 1) {
      return {
        status: "ambiguous",
        detail:
          "Belirsiz eşleşme: " +
          partialIndices
            .slice(0, 3)
            .map((i) => texts[i])
            .join(", "),
        element: visibleWrap,
      };
    }
    return {
      status: "missing",
      detail: "Eşleşme bulunamadı: " + rawQuery,
      element: visibleWrap,
    };
  }

  let activeManualWatcher = null;

  function watchManualFixAndResume(ngModelAttr, expectedHint, payload) {
    if (typeof MutationObserver === "undefined") return;
    if (activeManualWatcher) {
      try {
        activeManualWatcher.disconnect();
      } catch (_) {}
      activeManualWatcher = null;
    }

    const wrap = getUiSelectContainer(ngModelAttr);
    if (!wrap) return;
    const initialVal = normAscii(getUiSelectSelectedText(ngModelAttr));

    const obs = new MutationObserver(async () => {
      const currentVal = normAscii(getUiSelectSelectedText(ngModelAttr));
      if (
        currentVal &&
        currentVal !== initialVal &&
        !currentVal.includes("SECINIZ") &&
        currentVal !== "MAHALLE" &&
        currentVal !== "MAHALLE SECINIZ"
      ) {
        obs.disconnect();
        activeManualWatcher = null;
        highlightField(
          wrap,
          "✅ Seçildi (" + getUiSelectSelectedText(ngModelAttr) + ") — kalan alanlar dolduruluyor...",
          "success"
        );
        // Wait for cascading street API to load, then auto-fill remaining fields!
        await sleep(900);
        const resumedPayload = Object.assign({}, payload, {
          skipNeighborhood: true,
        });
        const res = await runAutofill(resumedPayload);
        if (messageBridge() && messageBridge().postMessage) {
          messageBridge().postMessage(res);
        }
      }
    });

    obs.observe(wrap, { childList: true, subtree: true, characterData: true });
    activeManualWatcher = obs;
  }

  async function runAutofill(payload) {
    clearGuides();
    const fields = [];
    const warnings = [];
    const filled = [];
    const skipped = [];
    const problemFields = [];
    const fieldTargets = Object.create(null);
    globalScope.__sikayetFieldTargets = fieldTargets;
    let firstProblem = null;

    function record(key, label, status, mandatory, detail, element, actionHint) {
      fields.push({ key, label, status, mandatory, detail: detail || "" });
      if (status === "filled") filled.push(key);
      else skipped.push(key);

      const target = resolveGuideTarget(element);
      const msg =
        actionHint ||
        "⚠️ " + label + " alanını kontrol edin" + (detail ? " (" + detail + ")" : "");
      if (target) {
        fieldTargets[key] = {
          element: target,
          input: element,
          message: msg,
          kind: status === "photo" ? "photo" : "warn",
        };
      }

      const isProblem = status === "missing" || status === "ambiguous";
      if (isProblem) {
        warnings.push(label + (detail ? ": " + detail : " doldurulamadı"));
        if (target) {
          const item = { key, label, element: target, input: element, message: msg };
          problemFields.push(item);
          if (!firstProblem) firstProblem = item;
        }
      }
    }

    try {
      const readyEl = await waitForSelector(
        'textarea[ng-model="form.content"], div[type="identityNumber"] input',
        8000
      );
      if (!readyEl) {
        const portalLabel = payload.portalName || "Belediye";
        return JSON.stringify({
          ok: false,
          error: portalLabel + " form alanları yüklenmedi (sayfa yapısı değişmiş olabilir).",
          fields,
          filled,
          skipped,
          warnings: ["Form alanları zaman aşımına uğradı."],
        });
      }

      // 1. İçerik Türü (S-15: only click single-radio wrappers, exact match before includes)
      const targetContent = normAscii(payload.contentType || "ŞİKAYET");
      const wrappers = Array.from(document.querySelectorAll("span, label"));
      let exactRadio = null;
      let partialRadio = null;
      for (const sp of wrappers) {
        const radios = sp.querySelectorAll
          ? Array.from(sp.querySelectorAll('input[type="radio"]'))
          : [];
        if (radios.length === 0) {
          const single = sp.querySelector ? sp.querySelector('input[type="radio"]') : null;
          if (single) radios.push(single);
        }
        if (radios.length !== 1) continue;
        const txt = normAscii(sp.textContent);
        if (txt === targetContent && !exactRadio) {
          exactRadio = radios[0];
          break;
        }
        if (txt.includes(targetContent) && !partialRadio) {
          partialRadio = radios[0];
        }
      }
      const chosenRadio = exactRadio || partialRadio;
      let radioSelected = false;
      if (chosenRadio) {
        if (!chosenRadio.checked && typeof chosenRadio.click === "function") {
          chosenRadio.click();
        }
        radioSelected =
          chosenRadio.checked === undefined ? true : chosenRadio.checked === true;
      }
      const contentTypeContainer =
        chosenRadio?.closest?.("tr, .wt-row, .form-group") ||
        document.querySelector?.('input[type="radio"]')?.closest?.("tr, .wt-row, .form-group") ||
        document.querySelector?.('input[type="radio"]')?.parentElement ||
        null;
      record(
        "contentType",
        "İçerik Türü",
        radioSelected ? "filled" : "missing",
        true,
        radioSelected ? payload.contentType : "Seçilemedi",
        contentTypeContainer,
        "⚠️ İçerik türünü seçin (" + (payload.contentType || "ŞİKAYET") + ")"
      );

      await sleep(250);

      // 2. TC Kimlik No
      const tcInput = findVisibleInput(
        'div[type="identityNumber"] div[ng-hide="hasError"] input, div[type="identityNumber"] input'
      );
      const tcOk = setAngularInput(tcInput, payload.identityNumber);
      record(
        "identityNumber",
        "T.C. Kimlik No",
        tcOk ? "filled" : "missing",
        true,
        "",
        tcInput,
        "⚠️ T.C. Kimlik numaranızı girin"
      );

      // 3. Doğum Tarihi
      const daySel = document.querySelector('select[ng-model*="birthdateDay"]');
      const monthSel = document.querySelector('select[ng-model*="birthdateMonth"]');
      const yearSel = document.querySelector('select[ng-model*="birthdateYear"]');
      const dobOk =
        setNativeSelectByText(daySel, payload.birthDay) &&
        setNativeSelectByText(monthSel, payload.birthMonth) &&
        setNativeSelectByText(yearSel, payload.birthYear);
      record(
        "birthDate",
        "Doğum Tarihi",
        dobOk ? "filled" : "missing",
        true,
        "",
        daySel?.parentElement || daySel,
        "⚠️ Doğum tarihinizi seçin"
      );

      // 4. Ad Soyad
      const nameInput = findVisibleInput(
        'div[ng-model="form.title"] div[ng-hide="hasError"] input, div[ng-model="form.title"] input'
      );
      const nameOk = setAngularInput(nameInput, payload.fullName);
      record(
        "fullName",
        "Ad Soyad",
        nameOk ? "filled" : "missing",
        true,
        "",
        nameInput,
        "⚠️ Ad Soyad bilginizi girin"
      );

      // 5. Cep Telefonu
      const phoneInput = findVisibleInput(
        'aphel-phonebox[phone-box-id="webTicketCellPhoneNumber"] input.phonenumber, ' +
          'aphel-phonebox[ng-model="form.cellPhoneNumber"] input.phonenumber, ' +
          'aphel-phonebox div[ng-hide="hasError"] input, ' +
          'aphel-phonebox input.phonenumber, input.phonenumber'
      );
      const phoneOk = setAngularInput(phoneInput, payload.phone, { phone: true });
      record(
        "phone",
        "Cep Telefonu",
        phoneOk ? "filled" : "missing",
        true,
        "",
        phoneInput,
        "⚠️ Cep telefonu numaranızı girin"
      );

      // 6. E-Mail (opsiyonel)
      if (payload.email) {
        const emailInput = findVisibleInput(
          'div[ng-model="form.emailAddress"] div[ng-hide="hasError"] input, div[ng-model="form.emailAddress"] input'
        );
        const emailOk = setAngularInput(emailInput, payload.email);
        record("email", "E-Posta", emailOk ? "filled" : "missing", false, "", emailInput);
      }

      // 7. Mahalle & Cadde/Sokak
      let mahStatus = "filled";
      if (!payload.skipNeighborhood) {
        const mahRes = await selectUiSelect(
          "form.districtId",
          payload.neighborhood,
          false
        );
        mahStatus = mahRes.status;
        record(
          "neighborhood",
          "Mahalle",
          mahRes.status,
          true,
          mahRes.detail || payload.neighborhood,
          mahRes.element,
          "⚠️ Mahalle seçin: " +
            (payload.neighborhood || "") +
            " (seçince kalan alanlar otomatik dolacak)"
        );
        if (mahRes.status !== "filled") {
          watchManualFixAndResume("form.districtId", payload.neighborhood, payload);
        }
      } else {
        record("neighborhood", "Mahalle", "filled", true, getUiSelectSelectedText("form.districtId"));
      }

      if (mahStatus === "filled" && payload.street) {
        await sleep(850);
        const stRes = await selectUiSelect("form.streetId", payload.street, true);
        record(
          "street",
          "Cadde / Sokak",
          stRes.status,
          false,
          stRes.detail,
          stRes.element,
          "⚠️ Cadde / Sokak seçin: " + (stRes.detail || payload.street)
        );
      }

      // 8. Dış Kapı No & Ek Adres
      if (payload.doorNo) {
        const doorInput = findVisibleInput(
          'div[ng-model="form.exteriorDoorNumber"] input'
        );
        const ok = setAngularInput(doorInput, payload.doorNo);
        record("doorNo", "Dış Kapı No", ok ? "filled" : "missing", false, "", doorInput);
      }
      if (payload.extraAddress) {
        const extraInput = findVisibleInput(
          'div[ng-model="form.address"] input, textarea[ng-model="form.address"], div[ng-model="form.extraAddress"] input'
        );
        const ok = setAngularInput(extraInput, payload.extraAddress);
        record("extraAddress", "Ek Adres", ok ? "filled" : "missing", false, "", extraInput);
      }

      // 9. Açıklama
      const descInput = document.querySelector(
        'textarea[ng-model="form.content"], textarea.form-element-textarea'
      );
      const descOk = setAngularInput(descInput, payload.description);
      record(
        "description",
        "Açıklama",
        descOk ? "filled" : "missing",
        true,
        "",
        descInput,
        "⚠️ Açıklama metnini yapıştırın"
      );

      // 10. KVKK onayları (S-33: ilk açılışta kullanıcı işaretler; aynı portal+form+metin hash'i ile hatırlanır)
      const kvkkNodes = Array.from(
        document.querySelectorAll(
          'input#isKvkk, input[ng-model="kvkk.isKvkk"], input[ng-model*="kvkk" i][type="checkbox"], input[ng-change="kvkkChanged()"]'
        )
      );
      const uniqueKvkk = [];
      for (const el of kvkkNodes) {
        if (!uniqueKvkk.includes(el)) uniqueKvkk.push(el);
      }
      let uncheckedKvkkTarget = null;
      if (uniqueKvkk.length > 0) {
        const kvkkRes = handleKvkkCheckboxesWithMemory(uniqueKvkk, payload);
        if ((kvkkRes.status === "manual" || kvkkRes.status === "missing") && kvkkRes.targetElement) {
          uncheckedKvkkTarget = kvkkRes.targetElement;
          highlightField(
            uncheckedKvkkTarget,
            "⚠️ KVKK onay kutusunu işaretleyin (sonraki başvurularda otomatik hatırlanır)",
            "warn"
          );
        }
        record(
          "kvkk",
          "KVKK Onayı",
          kvkkRes.status,
          true,
          kvkkRes.detail,
          uncheckedKvkkTarget,
          "⚠️ KVKK onay kutusunu işaretleyin (sonraki başvurularda otomatik hatırlanır)"
        );
      } else {
        record("kvkk", "KVKK Onayı", "manual", true, "KVKK onay kutusunu kendiniz işaretleyin");
      }

      // 11. Highlight Fotoğraf Yükle button ONLY if photos have not been uploaded yet
      const fileInputCheck =
        document.getElementById("webTicketImage") ||
        document.querySelector('input[type="file"][accept*="image"]');
      const photosDone =
        payload.photosAlreadyUploaded === true ||
        fileInputCheck?.dataset?.sikayetUploaded === "1" ||
        (fileInputCheck?.files && fileInputCheck.files.length > 0);

      const photoEl = photosDone
        ? null
        : highlightPhotoUploadButton(
            payload.photoCount || 0,
            false,
            payload.requiresSmsOtp === true
          );

      record(
        "photo",
        "Fotoğraf",
        photosDone ? "filled" : "manual",
        false,
        photosDone
          ? "Fotoğraf eklendi"
          : (payload.photoCount || 0) > 0
          ? payload.photoCount + " fotoğraf hazır — mavi işaretli butona dokunun"
          : "İsterseniz fotoğraf ekleyin",
        photoEl
      );
      if (photoEl && fieldTargets.photo) {
        fieldTargets.photo.kind = "photo";
      }

      if (payload.requiresSmsOtp === true) {
        record(
          "smsOtp",
          "SMS Doğrulama",
          "manual",
          true,
          "Telefonunuza gelen SMS kodunu girin"
        );
      }

      record(
        "captcha",
        "reCAPTCHA & Gönder",
        "manual",
        true,
        payload.requiresSmsOtp === true
          ? "SMS doğrulaması ve reCAPTCHA'yı tamamlayıp Gönder'e basın"
          : "Doğrulamayı tamamlayıp Gönder'e basın"
      );

      // Focus guidance:
      // 1) Highlight ALL problem fields and bind clear-on-fix listener; scroll to first problem
      // 2) Else if KVKK checkbox is still unchecked, scroll straight to it
      // 3) Else if user has photos waiting, highlight & scroll to photo button (reCAPTCHA highlights after upload)
      // 4) Else highlight & scroll straight to reCAPTCHA!
      for (const p of problemFields) {
        highlightField(p.element, p.message, "warn");
        if (p.input && typeof p.input.addEventListener === "function") {
          const alreadyBound = p.input.dataset && p.input.dataset.sikayetProblemBound === "1";
          if (!alreadyBound) {
            if (p.input.dataset) p.input.dataset.sikayetProblemBound = "1";
            const clearOnFix = () => {
              const val = String(p.input.value === undefined || p.input.value === null ? "" : p.input.value).trim();
              if (val.length > 0 || p.input.checked === true) {
                clearElementGuide(p.element);
                if (typeof p.input.removeEventListener === "function") {
                  p.input.removeEventListener("input", clearOnFix);
                  p.input.removeEventListener("change", clearOnFix);
                }
              }
            };
            p.input.addEventListener("input", clearOnFix);
            p.input.addEventListener("change", clearOnFix);
          }
        }
      }
      if (firstProblem && firstProblem.element) {
        scrollToElement(firstProblem.element);
      } else if (uncheckedKvkkTarget) {
        scrollToElement(uncheckedKvkkTarget);
      } else if (photoEl) {
        scrollToElement(photoEl);
      } else {
        const captchaBox = highlightCaptchaBox(payload.requiresSmsOtp === true);
        if (!captchaBox && descInput) {
          scrollToElement(descInput);
        }
      }

      // Tag SMS/OTP inputs for keyboard one-time-code suggestion (no SMS permission).
      enhanceOtpInputs();

      const mandatoryFailed = fields.some(
        (f) => f.mandatory && f.status !== "filled" && f.status !== "manual"
      );

      return JSON.stringify({
        ok: !mandatoryFailed,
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
  globalScope.__sikayetFocusField = function (fieldKey) {
    const entry =
      globalScope.__sikayetFieldTargets &&
      globalScope.__sikayetFieldTargets[fieldKey];
    if (!entry || !entry.element) return false;
    highlightField(entry.element, entry.message, entry.kind || "warn");
    scrollToElement(entry.element);
    return true;
  };
  globalScope.__sikayetScrollToPhoto = function () {
    const fileInput =
      document.getElementById("webTicketImage") ||
      document.querySelector('input[type="file"][accept*="image"]');
    const target =
      fileInput?.closest("label") ||
      fileInput?.closest("button") ||
      fileInput?.parentElement ||
      fileInput;
    if (target && typeof target.scrollIntoView === "function") {
      target.scrollIntoView({ behavior: "smooth", block: "center" });
    }
  };

  if (typeof module !== "undefined" && module.exports) {
    module.exports = {
      normAscii,
      normalizePhoneDigits,
      parseStreetCanonical,
      pickBestStreetOption,
      selectUiSelect,
      hashConsentText,
      isRememberableKvkkLabel,
      enhanceOtpInputs,
      setAngularInput,
      isCaptchaSolved,
      findSubmitButton,
      findPageIssue,
      highlightCaptchaBox,
      stopCaptchaWatcher,
      runAutofill,
    };
  }
})(typeof window !== "undefined" ? window : globalThis);
