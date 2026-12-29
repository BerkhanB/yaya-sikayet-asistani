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
        if (!isElementVisible(el) || guide.isLedTo(el)) continue;
        const msg =
          el.previousElementSibling && el.previousElementSibling.textContent
            ? String(el.previousElementSibling.textContent).trim()
            : "⚠️ İşaretli alandaki eksik veya hatalı bilgiyi düzeltin";
        return { element: el, message: msg };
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
        const iframe = document.querySelector('iframe[src*="recaptcha"]');
        return (
          document.querySelector(".g-recaptcha") ||
          iframe?.parentElement?.parentElement ||
          iframe?.parentElement ||
          iframe
        );
      },
      isSolved: isCaptchaSolved,
      findSubmit: findSubmitButton,
      captchaMessage: '🤖 "Ben robot değilim" doğrulamasını işaretleyip Başvuru Yap\'a basın',
      submitMessage: '✅ Doğrulama tamamlandı — "Başvuru Yap" butonuna basın',
      disabledMessage:
        "⚠️ Başvuru Yap butonu henüz aktif değil — sayfadaki eksik alanları tamamlayın",
    });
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
    writeInput(el, value);
    return true;
  }

  function writeInput(el, value) {
    guide.focusQuietly(el);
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

    const before = readQuasarField(labelText)();
    guide.quiet(input);
    if (typeof field.click === "function") field.click();
    if (input && typeof input.click === "function") input.click();

    // The list shows its first names only, so the name is searched for as well.
    const isStreet = opts?.isStreet === true;
    const name = isStreet
      ? guide.parseStreetCanonical(rawQuery).core
      : guide.normalizePlace(rawQuery);
    const longest = name.split(" ").sort((a, b) => b.length - a.length)[0];
    const seen = [];
    const searches = ["", rawQuery, name, ...guide.otherNames(rawQuery, isStreet), longest];
    for (const search of [...new Set(searches)]) {
      if (search) {
        if (!input) break;
        setInputValue(input, search.toLocaleLowerCase("tr-TR"));
        await sleep(400);
      }
      const items = await waitForQuasarItems(1600);
      const texts = items.map((el) => (el.textContent || "").trim());
      seen.push(...texts.filter((t) => !seen.includes(t)));
      const match = guide.matchAddress(rawQuery, texts, isStreet);
      if (match.status === "matched") {
        items[match.index].click();
        return {
          status: "filled",
          detail: match.text,
          element: field,
          isReplaced: guide.isReplaced(before, seen, match.text),
          listed: seen,
        };
      }
    }
    // Neither our search nor the open list may hide what the user needs now.
    if (input?.value) writeInput(input, "");
    document.body?.click?.();
    return {
      ...guide.unmatched(guide.matchAddress(rawQuery, seen, isStreet), rawQuery, field),
      listed: seen,
    };
  }

  /** The chosen value; what is being typed to search the list does not count. */
  function readQuasarField(labelText) {
    return () => {
      const found = findQuasarFieldByLabel(labelText);
      const shown = found?.field?.querySelector?.(".q-field__native span");
      if (shown) return shown.textContent;
      return found?.input && found.input !== document.activeElement ? found.input.value : "";
    };
  }

  async function runAutofill(payload) {
    clearGuides();
    const run = guide.startRun(payload, runAutofill);
    const { record } = run;
    const fill = (el, value) => guide.isWritten(el, payload) || setInputValue(el, value);

    try {
      const readyEl = await waitForSelector(".q-field, textarea, input", 8000);
      if (!readyEl) {
        return run.report({
          ok: false,
          error: (payload.portalName || "Esenler Belediyesi") + " form alanları yüklenmedi.",
        });
      }

      // 1. Başvuru Sahibi Bilgileri
      const tcField = findQuasarFieldByLabel("TC Kimlik No");
      record(
        "identityNumber",
        "T.C. Kimlik No",
        fill(tcField?.input, payload.identityNumber) ? "filled" : "missing",
        true,
        "",
        tcField?.field
      );

      if (payload.email) {
        const emailField = findQuasarFieldByLabel("Email");
        record(
          "email",
          "E-Posta",
          fill(emailField?.input, payload.email) ? "filled" : "missing",
          false,
          "",
          emailField?.field
        );
      }

      const phoneField = findQuasarFieldByLabel("Telefon");
      record(
        "phone",
        "Telefon",
        fill(phoneField?.input, payload.phone) ? "filled" : "missing",
        true,
        "",
        phoneField?.field
      );

      // 2. Adres Bilgileri (İlçe ESENLER varsayılan seçili gelir)
      let mahOk = false;
      let mRes = {};
      if (payload.neighborhood) {
        mRes = await selectQuasarOption("Mahalle", payload.neighborhood, {
          isNeighborhood: true,
        });
        mahOk = mRes.status === "filled";
        record(
          "neighborhood",
          "Mahalle",
          mRes.status,
          true,
          mRes.detail,
          mRes.element,
          "",
          guide.askAbout(payload.neighborhood, mRes, readQuasarField("Mahalle"))
        );
      }

      if (mahOk && payload.street) {
        await sleep(700);
        const sRes = await selectQuasarOption("Yol", payload.street, {
          isStreet: true,
        });
        guide.shareStreets(payload, mRes, sRes);
        record(
          "street",
          "Yol / Sokak",
          sRes.status,
          false,
          sRes.detail,
          sRes.element,
          "",
          guide.askAbout(payload.street, sRes, readQuasarField("Yol"))
        );
      }

      if (payload.doorNo) {
        const doorField = findQuasarFieldByLabel("Dış Kapı No");
        record(
          "doorNo",
          "Dış Kapı No",
          fill(doorField?.input, payload.doorNo) ? "filled" : "missing",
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
          fill(subjectField?.input, payload.subject) ? "filled" : "missing",
          true,
          "",
          subjectField?.field
        );
      }

      const descField = findQuasarFieldByLabel("Açıklama");
      record(
        "description",
        "Açıklama",
        fill(descField?.input, payload.description) ? "filled" : "missing",
        true,
        "",
        descField?.field
      );

      // 4. Fotoğraf / Belge rehberi (Başvuru Yap butonuna ASLA basılmaz!)
      highlightPhotoUploadButton(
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

      if (run.problems.length > 0) {
        // Only the problem is marked, not what comes after it.
        clearGuides();
        run.leadToProblem();
      } else {
        const step = highlightCaptchaBox();
        if (!step) goTo(descField?.field);
      }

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
    const fileInput = document.querySelector('input[type="file"]');
    const target =
      (fileInput?.closest && fileInput.closest("label, .q-field, .q-card")) ||
      fileInput?.parentElement ||
      fileInput;
    goTo(target);
  };

  if (typeof module !== "undefined" && module.exports) {
    module.exports = {
      normAscii,
      enhanceOtpInputs,
      runAutofill,
    };
  }
})(typeof window !== "undefined" ? window : globalThis);
