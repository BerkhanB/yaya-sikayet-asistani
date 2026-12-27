(function (globalScope) {
  "use strict";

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

  function normalizeNeighborhood(str) {
    return normAscii(str)
      .replace(/\b(MAHALLESI|MAHALLE|MAH\.?|MH\.?)\b/g, "")
      .replace(/[^A-Z0-9\s]/g, " ")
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

  async function waitForSelector(selector, timeoutMs) {
    const deadline = Date.now() + (timeoutMs || 8000);
    while (Date.now() < deadline) {
      const el = document.querySelector(selector);
      if (el) return el;
      await sleep(150);
    }
    return null;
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

  function isCaptchaSolved() {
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
        if (String(globalScope.grecaptcha.getResponse() || "").trim().length > 0) {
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
      document.querySelectorAll('button[type="submit"], button')
    );
    for (const el of candidates) {
      if (el.offsetParent === null) continue;
      const txt = normAscii(el.textContent || el.value || "");
      if (!txt || /(GERI|IPTAL|TEMIZLE|SORGULA)/.test(txt)) continue;
      if (/\b(BASVURU YAP|GONDER|KAYDET)\b/.test(txt)) {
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
      if (el.classList.contains("hidden")) return false;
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
          ".q-field--error .q-field__messages, .q-field--error, .q-banner.bg-negative"
        )
      );
      for (const el of errNodes) {
        if (!isElementVisible(el)) continue;
        const txt = String(el.textContent || "").replace(/\s+/g, " ").trim();
        if (!txt) continue;
        const container =
          (el.closest && el.closest(".q-field")) || el;
        return { element: container, message: "⚠️ Sayfa uyarısı: " + txt };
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
          "⚠️ Başvuru Yap butonu henüz aktif değil — sayfadaki eksik alanları tamamlayın",
      };
    }

    return null;
  }

  let lastShownIssueEl = null;
  let lastShownIssueMsg = "";

  function transitionCaptchaToSubmit(captchaBox) {
    if (!isCaptchaSolved()) return false;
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
      highlightField(
        submitBtn,
        '✅ Doğrulama tamamlandı — "Başvuru Yap" butonuna basın',
        "success"
      );
      scrollToElement(submitBtn);
    }
    return true;
  }

  function highlightCaptchaBox() {
    stopCaptchaWatcher();
    lastShownIssueEl = null;
    lastShownIssueMsg = "";
    if (typeof document === "undefined") return null;
    const iframe = document.querySelector('iframe[src*="recaptcha"]');
    const box =
      document.querySelector(".g-recaptcha") ||
      iframe?.parentElement?.parentElement ||
      iframe?.parentElement ||
      iframe;
    if (!box) return null;
    if (transitionCaptchaToSubmit(box)) {
      return findSubmitButton() || box;
    }
    if (!isCaptchaSolved()) {
      highlightField(
        box,
        '🤖 "Ben robot değilim" doğrulamasını işaretleyip Başvuru Yap\'a basın',
        "success"
      );
      scrollToElement(box);
    }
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

  function highlightPhotoUploadButton(photoCount, alreadyUploaded) {
    if (!photoCount || photoCount <= 0 || typeof document === "undefined") return null;
    const fileInput = document.querySelector('input[type="file"]');
    if (!fileInput) return null;

    const hasExistingUpload =
      alreadyUploaded === true ||
      fileInput.dataset?.sikayetUploaded === "1" ||
      (fileInput.files && fileInput.files.length > 0);
    if (hasExistingUpload) return null;

    const target =
      (fileInput.closest && fileInput.closest("label, .q-field, .q-card")) ||
      fileInput.parentElement ||
      fileInput;

    highlightField(
      target,
      "📷 " + photoCount + " fotoğrafınız hazır — belge/fotoğraf yüklemek için buraya dokunun",
      "photo"
    );

    if (!fileInput.dataset?.sikayetWatched && typeof fileInput.addEventListener === "function") {
      if (fileInput.dataset) fileInput.dataset.sikayetWatched = "1";
      fileInput.addEventListener("change", () => {
        if (fileInput.files && fileInput.files.length > 0) {
          if (fileInput.dataset) fileInput.dataset.sikayetUploaded = "1";
          clearElementGuide(target);
          highlightCaptchaBox();
          if (messageBridge() && messageBridge().postMessage) {
            messageBridge().postMessage(
              JSON.stringify({
                ok: true,
                fields: [
                  {
                    key: "photo",
                    label: "Belge / Fotoğraf",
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

  function setInputValue(el, value) {
    if (!el || value === undefined || value === null || value === "") return false;
    if (typeof el.focus === "function") el.focus();
    const proto =
      el.tagName === "TEXTAREA"
        ? globalScope.HTMLTextAreaElement?.prototype
        : globalScope.HTMLInputElement?.prototype;
    const setter = proto && Object.getOwnPropertyDescriptor(proto, "value")?.set;
    if (setter) setter.call(el, String(value));
    else el.value = String(value);

    if (typeof el.dispatchEvent === "function") {
      el.dispatchEvent(new Event("input", { bubbles: true }));
      el.dispatchEvent(new Event("change", { bubbles: true }));
      el.dispatchEvent(new Event("blur", { bubbles: true }));
    }
    return true;
  }

  function findQuasarFieldByLabel(labelText) {
    const target = normAscii(labelText);
    const fields = Array.from(document.querySelectorAll(".q-field"));
    for (const field of fields) {
      const lblEl = field.querySelector && field.querySelector(".q-field__label");
      if (!lblEl) continue;
      const lblNorm = normAscii(lblEl.textContent).replace(/\*/g, "").trim();
      if (lblNorm === target) {
        const input = field.querySelector("input, textarea");
        return { field, input };
      }
    }
    return null;
  }

  async function waitForQuasarItems(timeoutMs) {
    const deadline = Date.now() + (timeoutMs || 2200);
    while (Date.now() < deadline) {
      const items = Array.from(document.querySelectorAll(".q-menu .q-item"));
      if (items.length > 0) return items;
      await sleep(150);
    }
    return [];
  }

  async function selectQuasarOption(labelText, rawQuery, opts) {
    if (!rawQuery) return { status: "skipped", detail: "", element: null };
    const found = findQuasarFieldByLabel(labelText);
    if (!found || !found.field) {
      return { status: "missing", detail: "Alan bulunamadı", element: null };
    }
    const { field, input } = found;
    if (input && input.disabled) {
      return { status: "missing", detail: "Liste henüz aktif değil", element: field };
    }

    if (typeof field.click === "function") field.click();
    if (input && typeof input.click === "function") input.click();

    let items = await waitForQuasarItems(1600);
    if (items.length === 0 && input) {
      const safeTerm = (
        opts && opts.isStreet
          ? parseStreetCanonical(rawQuery).core || rawQuery
          : rawQuery
      ).toLocaleLowerCase("tr-TR");
      setInputValue(input, safeTerm);
      items = await waitForQuasarItems(1600);
    }

    if (items.length === 0) {
      return {
        status: "missing",
        detail: "Seçenek listelenmedi: " + rawQuery,
        element: field,
      };
    }

    const texts = items.map((el) => (el.textContent || "").trim());

    if (opts && opts.isStreet) {
      const picked = pickBestStreetOption(rawQuery, texts);
      if (picked.status === "matched" && items[picked.index]) {
        items[picked.index].click();
        return { status: "filled", detail: picked.matchedText, element: field };
      }
      if (picked.status === "ambiguous") {
        return {
          status: "ambiguous",
          detail: "Birden fazla eşleşme: " + picked.candidates.slice(0, 3).join(", "),
          element: field,
        };
      }
      return {
        status: "missing",
        detail: "Eşleşen yol yok: " + rawQuery,
        element: field,
      };
    }

    const normFn = opts && opts.isNeighborhood ? normalizeNeighborhood : normAscii;
    const qNorm = normFn(rawQuery);
    const exact = [];
    const partial = [];
    texts.forEach((t, idx) => {
      const n = normFn(t);
      if (n === qNorm) exact.push(idx);
      else if (n.includes(qNorm) || qNorm.includes(n)) partial.push(idx);
    });

    if (exact.length === 1) {
      items[exact[0]].click();
      return { status: "filled", detail: texts[exact[0]], element: field };
    }
    if (partial.length === 1) {
      items[partial[0]].click();
      return { status: "filled", detail: texts[partial[0]], element: field };
    }
    if (partial.length > 1) {
      return {
        status: "ambiguous",
        detail:
          "Birden fazla eşleşme: " +
          partial
            .slice(0, 3)
            .map((i) => texts[i])
            .join(", "),
        element: field,
      };
    }
    return {
      status: "missing",
      detail: "Eşleşme yok: " + rawQuery,
      element: field,
    };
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

      const msg =
        actionHint ||
        "⚠️ " + label + " alanını kontrol edin" + (detail ? " (" + detail + ")" : "");
      if (element) {
        fieldTargets[key] = {
          element,
          message: msg,
          kind: status === "photo" ? "photo" : "warn",
        };
      }

      if (status === "missing" || status === "ambiguous") {
        warnings.push(label + (detail ? ": " + detail : " doldurulamadı"));
        if (element) {
          const item = { key, label, element, message: msg };
          problemFields.push(item);
          if (!firstProblem) firstProblem = item;
        }
      }
    }

    try {
      const readyEl = await waitForSelector(".q-field, textarea, input", 8000);
      if (!readyEl) {
        return JSON.stringify({
          ok: false,
          error: (payload.portalName || "Esenler Belediyesi") + " form alanları yüklenmedi.",
          fields,
          filled,
          skipped,
          warnings: ["Form alanları zaman aşımına uğradı."],
        });
      }

      // 1. Başvuru Sahibi Bilgileri
      const tcField = findQuasarFieldByLabel("TC Kimlik No");
      record(
        "identityNumber",
        "T.C. Kimlik No",
        setInputValue(tcField?.input, payload.identityNumber) ? "filled" : "missing",
        true,
        "",
        tcField?.field
      );

      if (payload.email) {
        const emailField = findQuasarFieldByLabel("Email");
        record(
          "email",
          "E-Posta",
          setInputValue(emailField?.input, payload.email) ? "filled" : "missing",
          false,
          "",
          emailField?.field
        );
      }

      const phoneField = findQuasarFieldByLabel("Telefon");
      record(
        "phone",
        "Telefon",
        setInputValue(phoneField?.input, payload.phone) ? "filled" : "missing",
        true,
        "",
        phoneField?.field
      );

      // 2. Adres Bilgileri (İlçe ESENLER varsayılan seçili gelir)
      let mahOk = false;
      if (payload.neighborhood) {
        const mRes = await selectQuasarOption("Mahalle", payload.neighborhood, {
          isNeighborhood: true,
        });
        mahOk = mRes.status === "filled";
        record("neighborhood", "Mahalle", mRes.status, true, mRes.detail, mRes.element);
      }

      if (mahOk && payload.street) {
        await sleep(700);
        const sRes = await selectQuasarOption("Yol", payload.street, {
          isStreet: true,
        });
        record("street", "Yol / Sokak", sRes.status, false, sRes.detail, sRes.element);
      }

      if (payload.doorNo) {
        const doorField = findQuasarFieldByLabel("Dış Kapı No");
        record(
          "doorNo",
          "Dış Kapı No",
          setInputValue(doorField?.input, payload.doorNo) ? "filled" : "missing",
          false,
          "",
          doorField?.field
        );
      }

      // 3. Başvuru Bilgileri
      const subjectField = findQuasarFieldByLabel("Konu");
      if (payload.subject) {
        record(
          "subject",
          "Konu",
          setInputValue(subjectField?.input, payload.subject) ? "filled" : "missing",
          true,
          "",
          subjectField?.field
        );
      }

      const descField = findQuasarFieldByLabel("Açıklama");
      record(
        "description",
        "Açıklama",
        setInputValue(descField?.input, payload.description) ? "filled" : "missing",
        true,
        "",
        descField?.field
      );

      // 4. Fotoğraf / Belge rehberi (Başvuru Yap butonuna ASLA basılmaz!)
      const photoEl = highlightPhotoUploadButton(
        payload.photoCount || 0,
        payload.photosAlreadyUploaded === true
      );
      record(
        "photo",
        "Belge / Fotoğraf",
        payload.photosAlreadyUploaded === true ? "filled" : "manual",
        false,
        payload.photosAlreadyUploaded === true
          ? "Fotoğraf eklendi"
          : (payload.photoCount || 0) > 0
          ? payload.photoCount + " fotoğraf hazır — belge tipini seçip yükleyebilirsiniz"
          : "İsterseniz belge/fotoğraf ekleyin"
      );

      record(
        "submit",
        "reCAPTCHA & Başvuru Yap",
        "manual",
        true,
        "Doğrulamayı tamamlayıp Başvuru Yap'a basın"
      );

      for (const p of problemFields) {
        highlightField(p.element, p.message, "warn");
      }
      if (firstProblem && firstProblem.element) {
        scrollToElement(firstProblem.element);
      } else if (photoEl) {
        scrollToElement(photoEl);
      } else {
        const capBox = highlightCaptchaBox();
        if (!capBox && descField?.field) {
          scrollToElement(descField.field);
        }
      }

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
    const fileInput = document.querySelector('input[type="file"]');
    const target =
      (fileInput?.closest && fileInput.closest("label, .q-field, .q-card")) ||
      fileInput?.parentElement ||
      fileInput;
    if (target && typeof target.scrollIntoView === "function") {
      target.scrollIntoView({ behavior: "smooth", block: "center" });
    }
  };

  if (typeof module !== "undefined" && module.exports) {
    module.exports = {
      normAscii,
      normalizeNeighborhood,
      parseStreetCanonical,
      pickBestStreetOption,
      enhanceOtpInputs,
      runAutofill,
    };
  }
})(typeof window !== "undefined" ? window : globalThis);
