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
      document.querySelectorAll('button[type="submit"], input[type="submit"], button')
    );
    for (const el of candidates) {
      if (el.offsetParent === null) continue;
      const txt = normAscii(el.textContent || el.value || "");
      if (!txt || /(GERI|IPTAL|SMS|KOD|SORGULA)/.test(txt)) continue;
      if (/\b(GONDER|KAYDET|BASVURU)\b/.test(txt)) {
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
      if (el.classList.contains("d-none") || el.classList.contains("hide")) {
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
          ".field-validation-error, .validation-summary-errors, .invalid-feedback, .alert-danger"
        )
      );
      for (const el of errNodes) {
        if (!isElementVisible(el)) continue;
        const txt = String(el.textContent || "").replace(/\s+/g, " ").trim();
        if (!txt) continue;
        return { element: el, message: "⚠️ Sayfa uyarısı: " + txt };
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
        document.querySelectorAll('input[type="checkbox"]')
      );
      for (const box of kvkkNodes) {
        if (box.checked || !isElementVisible(box)) continue;
        const container =
          (box.closest && box.closest("label, .form-group, .checkbox, .row")) ||
          box.parentElement ||
          box;
        const txt = normAscii((box.id || "") + " " + (box.name || "") + " " + (container?.textContent || ""));
        if (/(KVKK|AYDINLATMA|KISISEL VERI|6698|ACIK RIZA)/.test(txt)) {
          return {
            element: container,
            message: "⚠️ KVKK onay kutusunu işaretleyin",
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
      const submitMsg = requiresSmsOtp
        ? '✅ "Ben robot değilim" tamamlandı — SMS doğrulamasını tamamlayıp "Gönder" butonuna basın'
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
      document.querySelector(".g-recaptcha") ||
      iframe?.parentElement?.parentElement ||
      iframe?.parentElement ||
      iframe;
    if (!box) return null;
    if (transitionCaptchaToSubmit(box, requiresSmsOtp)) {
      return findSubmitButton() || box;
    }
    if (!isCaptchaSolved()) {
      const msg = requiresSmsOtp
        ? '🤖 SMS doğrulamasını ve "Ben robot değilim" kontrolünü tamamlayıp Gönder\'e basın'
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
    const fileInput =
      document.getElementById("file") ||
      document.querySelector('input[type="file"][name="file"], input[type="file"]');
    if (!fileInput) return null;

    const hasExistingUpload =
      alreadyUploaded === true ||
      fileInput.dataset?.sikayetUploaded === "1" ||
      (fileInput.files && fileInput.files.length > 0);
    if (hasExistingUpload) return null;

    const target =
      fileInput.closest("label") ||
      fileInput.parentElement ||
      fileInput;

    highlightField(
      target,
      "📷 " + photoCount + " fotoğrafınız hazır — buraya dokunun, otomatik eklenecek",
      "photo"
    );

    if (!fileInput.dataset.sikayetWatched) {
      fileInput.dataset.sikayetWatched = "1";
      fileInput.addEventListener("change", () => {
        if (fileInput.files && fileInput.files.length > 0) {
          fileInput.dataset.sikayetUploaded = "1";
          clearElementGuide(target);
          highlightCaptchaBox(requiresSmsOtp);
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

  function setInputValue(el, value) {
    if (!el || value === undefined || value === null || value === "") return false;
    el.focus();
    const proto =
      el.tagName === "TEXTAREA"
        ? globalScope.HTMLTextAreaElement?.prototype
        : globalScope.HTMLInputElement?.prototype;
    const setter = proto && Object.getOwnPropertyDescriptor(proto, "value")?.set;
    if (setter) setter.call(el, String(value));
    else el.value = String(value);

    el.dispatchEvent(new Event("input", { bubbles: true }));
    el.dispatchEvent(new Event("change", { bubbles: true }));
    el.dispatchEvent(new Event("blur", { bubbles: true }));
    return true;
  }

  function triggerSelectChange(selectEl) {
    selectEl.dispatchEvent(new Event("change", { bubbles: true }));
    if (globalScope.jQuery) {
      try {
        globalScope.jQuery(selectEl).trigger("change");
      } catch (_) {}
    }
  }

  function selectByNormalizedText(selectEl, rawQuery, isNeighborhood) {
    if (!selectEl || !rawQuery) return { status: "skipped", detail: "" };
    const options = Array.from(selectEl.options || []);
    if (options.length === 0) return { status: "missing", detail: "Seçenek yok" };

    const normFn = isNeighborhood ? normalizeNeighborhood : normAscii;
    const qNorm = normFn(rawQuery);
    if (!qNorm) return { status: "skipped", detail: "" };

    const validOpts = options.filter((o) => {
      const txt = normAscii(o.textContent);
      return txt && txt !== "SECINIZ" && o.value !== "";
    });

    const exact = validOpts.filter((o) => normFn(o.textContent) === qNorm);
    if (exact.length === 1) {
      selectEl.value = exact[0].value;
      triggerSelectChange(selectEl);
      return { status: "filled", detail: exact[0].textContent.trim() };
    }

    const partial = validOpts.filter((o) => {
      const n = normFn(o.textContent);
      return n.includes(qNorm) || qNorm.includes(n);
    });
    if (partial.length === 1) {
      selectEl.value = partial[0].value;
      triggerSelectChange(selectEl);
      return { status: "filled", detail: partial[0].textContent.trim() };
    }
    if (partial.length > 1) {
      return {
        status: "ambiguous",
        detail:
          "Birden fazla eşleşme: " +
          partial
            .slice(0, 3)
            .map((o) => o.textContent.trim())
            .join(", "),
      };
    }
    return { status: "missing", detail: "Eşleşme yok: " + rawQuery };
  }

  async function waitForSelectOptions(selectEl, minCount, timeoutMs) {
    const deadline = Date.now() + (timeoutMs || 2500);
    while (Date.now() < deadline) {
      if (selectEl && selectEl.options && selectEl.options.length >= minCount) {
        return true;
      }
      await sleep(150);
    }
    return false;
  }

  function selectStreetOption(selectEl, rawQuery) {
    if (!selectEl || !rawQuery) return { status: "skipped", detail: "" };
    const options = Array.from(selectEl.options || []).filter((o) => {
      const txt = normAscii(o.textContent);
      return txt && txt !== "SECINIZ" && o.value !== "";
    });
    if (options.length === 0) return { status: "missing", detail: "Sokak listesi boş" };

    const texts = options.map((o) => (o.textContent || "").trim());
    const picked = pickBestStreetOption(rawQuery, texts);
    if (picked.status === "matched" && options[picked.index]) {
      selectEl.value = options[picked.index].value;
      triggerSelectChange(selectEl);
      return { status: "filled", detail: picked.matchedText };
    }
    if (picked.status === "ambiguous") {
      return {
        status: "ambiguous",
        detail: "Birden fazla eşleşme: " + picked.candidates.slice(0, 3).join(", "),
      };
    }
    return { status: "missing", detail: "Eşleşen sokak yok: " + rawQuery };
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
      const readyEl = await waitForSelector(
        '#Ad, #KonuAciklamasi, textarea[name="KonuAciklamasi"]',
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

      // 1. Kişisel Bilgiler (NEVER click #uyrukCheckbox or #GizliSikayet!)
      const firstNameEl = document.getElementById("Ad");
      record(
        "firstName",
        "Ad",
        setInputValue(firstNameEl, payload.firstName) ? "filled" : "missing",
        true,
        "",
        firstNameEl
      );

      const lastNameEl = document.getElementById("Soyad");
      record(
        "lastName",
        "Soyad",
        setInputValue(lastNameEl, payload.lastName) ? "filled" : "missing",
        true,
        "",
        lastNameEl
      );

      const tcEl = document.getElementById("TcKimlikNoTextBox");
      record(
        "identityNumber",
        "T.C. Kimlik No",
        setInputValue(tcEl, payload.identityNumber) ? "filled" : "missing",
        true,
        "",
        tcEl
      );

      const phoneEl = document.getElementById("CepTelefonu");
      record(
        "phone",
        "Cep Telefonu",
        setInputValue(phoneEl, payload.phone) ? "filled" : "missing",
        true,
        "",
        phoneEl
      );

      if (payload.email) {
        const emailEl = document.getElementById("Email");
        record(
          "email",
          "E-Posta",
          setInputValue(emailEl, payload.email) ? "filled" : "missing",
          false,
          "",
          emailEl
        );
      }

      if (payload.birthDate) {
        const dobEl = document.getElementById("DogumTarihInputKisi");
        record(
          "birthDate",
          "Doğum Tarihi",
          setInputValue(dobEl, payload.birthDate) ? "filled" : "missing",
          false,
          payload.birthDate,
          dobEl
        );
      }

      // 2. İlçe / Mahalle / Cadde-Sokak (kademeli AJAX select)
      const districtSel = document.getElementById("KonumAddress_IlceKodu");
      if (districtSel && payload.district) {
        const dRes = selectByNormalizedText(districtSel, payload.district, false);
        record("district", "İlçe", dRes.status, false, dRes.detail, districtSel);
      }

      const mahSel = document.getElementById("KonumAddress_MahalleKodu");
      let mahOk = false;
      if (mahSel && payload.neighborhood) {
        const mRes = selectByNormalizedText(mahSel, payload.neighborhood, true);
        mahOk = mRes.status === "filled";
        record(
          "neighborhood",
          "Mahalle",
          mRes.status,
          true,
          mRes.detail || payload.neighborhood,
          mahSel
        );
      } else if (payload.neighborhood) {
        record("neighborhood", "Mahalle", "missing", true, "Alan bulunamadı", mahSel);
      }

      if (payload.street) {
        const streetSel = document.getElementById("KonumAddress_SokakKodu");
        const streetText = document.getElementById("KonumAddress_SokakAdi");
        let stHandled = false;

        if (streetSel && mahOk) {
          const loaded = await waitForSelectOptions(streetSel, 2, 2500);
          if (loaded) {
            const sRes = selectStreetOption(streetSel, payload.street);
            if (sRes.status === "filled" || sRes.status === "ambiguous") {
              record("street", "Cadde / Sokak", sRes.status, false, sRes.detail, streetSel);
              stHandled = true;
            }
          }
        }

        if (!stHandled && streetText) {
          const ok = setInputValue(streetText, payload.street);
          record("street", "Cadde / Sokak", ok ? "filled" : "missing", false, payload.street, streetText);
        } else if (!stHandled) {
          record("street", "Cadde / Sokak", "missing", false, "Eşleşen sokak yok: " + payload.street, streetSel);
        }
      }

      if (payload.doorNo) {
        const doorEl = document.getElementById("KonumAddress_KapiNo");
        record(
          "doorNo",
          "Kapı No",
          setInputValue(doorEl, payload.doorNo) ? "filled" : "missing",
          false,
          "",
          doorEl
        );
      }

      // 3. Konu Başlığı (opsiyonel, ör. Sancaktepe)
      const subjectEl = document.getElementById("KonuBasligi");
      if (subjectEl && payload.subject) {
        record(
          "subject",
          "Konu Başlığı",
          setInputValue(subjectEl, payload.subject) ? "filled" : "missing",
          false,
          "",
          subjectEl
        );
      }

      // 4. Açıklama
      const descEl =
        document.getElementById("KonuAciklamasi") ||
        document.querySelector('textarea[name="KonuAciklamasi"]');
      record(
        "description",
        "Açıklama",
        setInputValue(descEl, payload.description) ? "filled" : "missing",
        true,
        "",
        descEl
      );

      // 5. S-33: Yalnızca açık KVKK onay kutularını hatırla ve sonraki açılışlarda işaretle
      // (#uyrukCheckbox ve #GizliSikayet'e ASLA dokunma!)
      function hashConsentTextLocal(raw) {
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
      function isRememberableKvkkLocal(text) {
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
        return !(
          norm.includes("BILGILERIM DOGRUDUR") ||
          norm.includes("DOGRU OLDUGUNU") ||
          norm.includes("SORUMLULUK") ||
          norm.includes("SORUMLULUGU") ||
          norm.includes("BEYAN EDERIM") ||
          norm.includes("TAAHHUT")
        );
      }
      const kvkkBoxes = Array.from(
        document.querySelectorAll(
          'input[type="checkbox"][id*="kvkk" i], input[type="checkbox"][name*="kvkk" i]'
        )
      ).filter(
        (el) => el.id !== "uyrukCheckbox" && el.id !== "GizliSikayet"
      );
      let uncheckedKvkkTarget = null;
      if (kvkkBoxes.length > 0) {
        const rememberedMap =
          payload.autoCheckConsents === true &&
          payload.rememberedConsents &&
          typeof payload.rememberedConsents === "object"
            ? payload.rememberedConsents
            : {};
        let autoChecked = 0;
        let approvedDate = "";
        let failedReadback = 0;
        kvkkBoxes.forEach((box, idx) => {
          const container =
            (box.closest && box.closest("label, .form-group, .checkbox, div")) ||
            box.parentElement ||
            box;
          const labelText = String(container?.textContent || "")
            .replace(/\s+/g, " ")
            .trim();
          const links = container?.querySelectorAll
            ? Array.from(container.querySelectorAll("a[href]"))
                .map((a) => String(a.getAttribute?.("href") || a.href || "").trim())
                .filter(Boolean)
                .join("|")
            : "";
          const textHash = hashConsentTextLocal(
            links ? labelText + " | " + links : labelText
          );
          const key = String(box.id || box.name || "kvkk_" + idx);
          const rememberable = Boolean(textHash && isRememberableKvkkLocal(labelText));
          if (
            rememberable &&
            typeof box.addEventListener === "function" &&
            !(box.dataset && box.dataset.sikayetConsentBound === "1")
          ) {
            if (box.dataset) box.dataset.sikayetConsentBound = "1";
            box.addEventListener("change", (ev) => {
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
                  formType: payload.formType || "universal_ebelediye",
                  checkboxKey: key,
                  textHash,
                  labelPreview: labelText.slice(0, 80),
                })
              );
            });
          }
          const saved = rememberedMap[key];
          if (rememberable && saved && saved.textHash && saved.textHash === textHash) {
            if (!box.checked) {
              box.__sikayetScriptClick = true;
              try {
                box.click();
              } finally {
                box.__sikayetScriptClick = false;
              }
            }
            if (box.checked === true) {
              autoChecked++;
              approvedDate = approvedDate || String(saved.approvedDate || "");
            } else {
              failedReadback++;
            }
          }
        });
        if (failedReadback > 0) {
          record(
            "kvkk",
            "KVKK Onayı",
            "missing",
            true,
            "KVKK kutusu otomatik işaretlenemedi; kendiniz işaretleyin"
          );
        } else if (autoChecked > 0) {
          record(
            "kvkk",
            "KVKK Onayı",
            "filled",
            true,
            approvedDate
              ? "Daha önce " + approvedDate + " tarihinde onayladığınız için işaretlendi"
              : "Daha önce onayladığınız için işaretlendi"
          );
        } else {
          const firstUnchecked = kvkkBoxes.find((b) => !b.checked);
          if (firstUnchecked) {
            uncheckedKvkkTarget =
              (firstUnchecked.closest && firstUnchecked.closest("label, .form-group, .checkbox, tr, .row")) ||
              firstUnchecked.parentElement ||
              firstUnchecked;
            highlightField(
              uncheckedKvkkTarget,
              "⚠️ KVKK onay kutusunu işaretleyin (sonraki başvurularda otomatik hatırlanır)",
              "warn"
            );
          }
          record(
            "kvkk",
            "KVKK Onayı",
            "manual",
            true,
            "KVKK onay kutusunu kendiniz işaretleyin"
          );
        }
      }

      // 6. Fotoğraf rehberi
      const fileInputCheck =
        document.getElementById("file") ||
        document.querySelector('input[type="file"][name="file"], input[type="file"]');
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
          : "İsterseniz fotoğraf ekleyin"
      );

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

      for (const p of problemFields) {
        highlightField(p.element, p.message, "warn");
      }
      if (firstProblem && firstProblem.element) {
        scrollToElement(firstProblem.element);
      } else if (uncheckedKvkkTarget) {
        scrollToElement(uncheckedKvkkTarget);
      } else if (photoEl) {
        scrollToElement(photoEl);
      } else {
        const captchaBox = highlightCaptchaBox(payload.requiresSmsOtp === true);
        if (!captchaBox && descEl) {
          scrollToElement(descEl);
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
    const fileInput =
      document.getElementById("file") ||
      document.querySelector('input[type="file"][name="file"], input[type="file"]');
    const target = fileInput?.closest("label") || fileInput?.parentElement || fileInput;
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
