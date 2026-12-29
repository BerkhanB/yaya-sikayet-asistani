(function (globalScope) {
  "use strict";

  // Loaded before this script by the app; Node tests load it here.
  const guide = globalScope.__sikayetGuide || require("./form_guide.js");
  const { highlightField, clearElementGuide, clearGuides, goTo } = guide;
  const { normAscii } = guide;

  function messageBridge() {
    return globalScope.__sikayetBridge ||
      (typeof module !== "undefined" && module.exports ? globalScope.SikayetBridge : null);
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
  function resolveGuideTarget(el) {
    if (!el) return null;
    if (typeof el.closest === "function") {
      return el.closest("aphel-phonebox, aphel-textbox") || el;
    }
    return el;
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
        if (!isElementVisible(el) || guide.isLedTo(el)) continue;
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

    return null;
  }

  /** What only the user can do, one step after the other. */
  function highlightCaptchaBox(requiresSmsOtp) {
    if (typeof document === "undefined") return null;
    return guide.leadToSubmit({
      findIssue: findPageIssue,
      findCaptcha() {
        const iframe = document.querySelector('iframe[src*="recaptcha"]');
        return (
          document.querySelector("div[vc-recaptcha], .g-recaptcha") ||
          iframe?.parentElement?.parentElement ||
          iframe?.parentElement ||
          iframe
        );
      },
      isSolved: isCaptchaSolved,
      findSubmit: findSubmitButton,
      captchaMessage: requiresSmsOtp
        ? '🤖 SMS kodunu ve "Ben robot değilim" doğrulamasını tamamlayıp Gönder\'e basın'
        : '🤖 "Ben robot değilim" doğrulamasını işaretleyip Gönder\'e basın',
      submitMessage: requiresSmsOtp
        ? '✅ "Ben robot değilim" tamamlandı — SMS kodunu girip "Gönder" butonuna basın'
        : '✅ Doğrulama tamamlandı — "Gönder" butonuna basıp başvuruyu gönderin',
      disabledMessage:
        "⚠️ Gönder butonu henüz aktif değil — sayfadaki eksik alanları ve onay kutularını tamamlayın",
    });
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
    guide.focusQuietly(el);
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
    const visibleWrap = getUiSelectContainer(ngModelAttr);
    if (!visibleWrap) return { status: "missing", detail: "Alan bulunamadı", element: null };
    if (!rawQuery) return { status: "missing", detail: "Listeden seçin", element: visibleWrap };
    if (normAscii(getUiSelectSelectedText(ngModelAttr)) === normAscii(rawQuery)) {
      return { status: "filled", detail: rawQuery, element: visibleWrap };
    }

    const before = getUiSelectSelectedText(ngModelAttr);
    // The page selects the list's search field itself, before and after a choice.
    guide.quiet(visibleWrap);
    if (!openUiSelect(visibleWrap)) {
      return { status: "missing", detail: "Açılır liste bulunamadı", element: visibleWrap };
    }

    // Step A: Read directly rendered choices WITHOUT typing (fixes NİSBETİYE / İ bug!)
    let rows = await waitUiSelectRows(visibleWrap, 14);

    const isWhole = rows.length > 0;

    // Step B: Fallback search only if dropdown did not list rows until typed
    if (rows.length === 0) {
      const searchInput = visibleWrap.querySelector(
        'input[type="search"], input.ui-select-search'
      );
      if (searchInput) {
        const parsedStreet = isStreet ? guide.parseStreetCanonical(rawQuery) : null;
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

    const match = guide.matchAddress(rawQuery, texts, isStreet);
    if (match.status === "matched") {
      rows[match.index].click();
      return {
        status: "filled",
        detail: match.text,
        element: visibleWrap,
        isReplaced: guide.isReplaced(before, texts, match.text),
        listed: texts,
        isWhole,
      };
    }
    // Close the open list, so it does not cover the question about it.
    document.body?.click?.();
    return { ...guide.unmatched(match, rawQuery, visibleWrap), listed: texts, isWhole };
  }

  async function runAutofill(payload) {
    clearGuides();
    const run = guide.startRun(payload, runAutofill);
    const record = (key, label, status, mandatory, detail, element, message, extra) =>
      run.record(key, label, status, mandatory, detail, resolveGuideTarget(element), message, {
        input: element,
        ...extra,
      });
    const fill = (el, value, opts) =>
      guide.isWritten(el, payload) || setAngularInput(el, value, opts);

    try {
      const readyEl = await waitForSelector(
        'textarea[ng-model="form.content"], div[type="identityNumber"] input',
        8000
      );
      if (!readyEl) {
        const portalLabel = payload.portalName || "Belediye";
        return run.report({
          ok: false,
          error: portalLabel + " form alanları yüklenmedi (sayfa yapısı değişmiş olabilir).",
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
        if (
          !guide.isFixed("contentType", payload) &&
          !chosenRadio.checked &&
          typeof chosenRadio.click === "function"
        ) {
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
      const tcOk = fill(tcInput, payload.identityNumber);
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
        !guide.isFixed("birthDate", payload) &&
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
      const nameOk = fill(nameInput, payload.fullName);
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
      const phoneOk = fill(phoneInput, payload.phone, { phone: true });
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
        const emailOk = fill(emailInput, payload.email);
        record("email", "E-Posta", emailOk ? "filled" : "missing", false, "", emailInput);
      }

      // 7. Mahalle & Cadde/Sokak
      const mahRes = await selectUiSelect("form.districtId", payload.neighborhood, false);
      record(
        "neighborhood",
        "Mahalle",
        mahRes.status,
        true,
        mahRes.detail || payload.neighborhood,
        mahRes.element,
        "Mahalle seçin: " + (payload.neighborhood || "") + " (gerisi otomatik dolacak)",
        guide.askAbout(payload.neighborhood, mahRes, () =>
          getUiSelectSelectedText("form.districtId")
        )
      );

      if (mahRes.status === "filled" && payload.street) {
        await sleep(850);
        const stRes = await selectUiSelect("form.streetId", payload.street, true);
        guide.shareStreets(payload, mahRes, stRes);
        record(
          "street",
          "Cadde / Sokak",
          stRes.status,
          false,
          stRes.detail,
          stRes.element,
          "Cadde / Sokak seçin: " + payload.street,
          guide.askAbout(payload.street, stRes, () => getUiSelectSelectedText("form.streetId"))
        );
      }

      // 8. Dış Kapı No & Ek Adres
      if (payload.doorNo) {
        const doorInput = findVisibleInput(
          'div[ng-model="form.exteriorDoorNumber"] input'
        );
        const ok = fill(doorInput, payload.doorNo);
        record("doorNo", "Dış Kapı No", ok ? "filled" : "missing", false, "", doorInput);
      }
      if (payload.extraAddress) {
        const extraInput = findVisibleInput(
          'div[ng-model="form.address"] input, textarea[ng-model="form.address"], div[ng-model="form.extraAddress"] input'
        );
        const ok = fill(extraInput, payload.extraAddress);
        record("extraAddress", "Ek Adres", ok ? "filled" : "missing", false, "", extraInput);
      }

      // 9. Açıklama
      const descInput = document.querySelector(
        'textarea[ng-model="form.content"], textarea.form-element-textarea'
      );
      const descOk = fill(descInput, payload.description);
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

      // Nothing else is marked while a problem is waiting.
      const photoEl = photosDone || run.problems.length > 0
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

      // A problem comes first and alone; then the consent, the photo and reCAPTCHA.
      if (!run.leadToProblem()) {
        const step = highlightCaptchaBox(payload.requiresSmsOtp === true);
        if (!step) goTo(descInput);
      }

      // Tag SMS/OTP inputs for keyboard one-time-code suggestion (no SMS permission).
      enhanceOtpInputs();

      return run.report();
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
    const fileInput =
      document.getElementById("webTicketImage") ||
      document.querySelector('input[type="file"][accept*="image"]');
    const target =
      fileInput?.closest("label") ||
      fileInput?.closest("button") ||
      fileInput?.parentElement ||
      fileInput;
    goTo(target);
  };

  if (typeof module !== "undefined" && module.exports) {
    module.exports = {
      normAscii,
      normalizePhoneDigits,
      selectUiSelect,
      hashConsentText,
      isRememberableKvkkLabel,
      enhanceOtpInputs,
      setAngularInput,
      isCaptchaSolved,
      findSubmitButton,
      findPageIssue,
      highlightCaptchaBox,
      stopCaptchaWatcher: guide.stopLeading,
      runAutofill,
    };
  }
})(typeof window !== "undefined" ? window : globalThis);
