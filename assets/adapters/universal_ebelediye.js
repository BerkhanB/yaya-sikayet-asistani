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
        if (!isElementVisible(el) || guide.isLedTo(el)) continue;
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
          document.querySelector(".g-recaptcha") ||
          iframe?.parentElement?.parentElement ||
          iframe?.parentElement ||
          iframe
        );
      },
      isSolved: isCaptchaSolved,
      findSubmit: findSubmitButton,
      captchaMessage: requiresSmsOtp
        ? '🤖 SMS doğrulamasını ve "Ben robot değilim" kontrolünü tamamlayıp Gönder\'e basın'
        : '🤖 "Ben robot değilim" doğrulamasını işaretleyip Gönder\'e basın',
      submitMessage: requiresSmsOtp
        ? '✅ "Ben robot değilim" tamamlandı — SMS doğrulamasını tamamlayıp "Gönder" butonuna basın'
        : '✅ Doğrulama tamamlandı — "Gönder" butonuna basıp başvuruyu gönderin',
      disabledMessage:
        "⚠️ Gönder butonu henüz aktif değil — sayfadaki eksik alanları ve onay kutularını tamamlayın",
    });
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
    guide.focusQuietly(el);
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

  /** Chooses an address in a native list; [guide] asks when it is not there. */
  function selectAddress(selectEl, wanted, isStreet) {
    const options = Array.from(selectEl.options || []).filter((o) => {
      const txt = normAscii(o.textContent);
      return txt && txt !== "SECINIZ" && o.value !== "";
    });
    const texts = options.map((o) => o.textContent.trim());
    const match = guide.matchAddress(wanted, texts, isStreet);
    const listed = { listed: texts, isWhole: true };
    if (match.status !== "matched") return { ...guide.unmatched(match, wanted), ...listed };
    const { value } = options[match.index];
    const isReplaced = selectEl.value !== value && options.some((o) => o.value === selectEl.value);
    // Choosing it again would empty the lists below it.
    if (selectEl.value !== value) {
      selectEl.value = value;
      triggerSelectChange(selectEl);
    }
    return { status: "filled", detail: match.text, isReplaced, ...listed };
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

  async function runAutofill(payload) {
    clearGuides();
    const run = guide.startRun(payload, runAutofill);
    const { record } = run;
    const fill = (el, value) => guide.isWritten(el, payload) || setInputValue(el, value);

    try {
      const readyEl = await waitForSelector(
        '#Ad, #KonuAciklamasi, textarea[name="KonuAciklamasi"]',
        8000
      );
      if (!readyEl) {
        const portalLabel = payload.portalName || "Belediye";
        return run.report({
          ok: false,
          error: portalLabel + " form alanları yüklenmedi (sayfa yapısı değişmiş olabilir).",
        });
      }

      // 1. Kişisel Bilgiler (NEVER click #uyrukCheckbox or #GizliSikayet!)
      const firstNameEl = document.getElementById("Ad");
      record(
        "firstName",
        "Ad",
        fill(firstNameEl, payload.firstName) ? "filled" : "missing",
        true,
        "",
        firstNameEl
      );

      const lastNameEl = document.getElementById("Soyad");
      record(
        "lastName",
        "Soyad",
        fill(lastNameEl, payload.lastName) ? "filled" : "missing",
        true,
        "",
        lastNameEl
      );

      const tcEl = document.getElementById("TcKimlikNoTextBox");
      record(
        "identityNumber",
        "T.C. Kimlik No",
        fill(tcEl, payload.identityNumber) ? "filled" : "missing",
        true,
        "",
        tcEl
      );

      const phoneEl = document.getElementById("CepTelefonu");
      record(
        "phone",
        "Cep Telefonu",
        fill(phoneEl, payload.phone) ? "filled" : "missing",
        true,
        "",
        phoneEl
      );

      if (payload.email) {
        const emailEl = document.getElementById("Email");
        record(
          "email",
          "E-Posta",
          fill(emailEl, payload.email) ? "filled" : "missing",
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
          fill(dobEl, payload.birthDate) ? "filled" : "missing",
          false,
          payload.birthDate,
          dobEl
        );
      }

      // 2. İlçe / Mahalle / Cadde-Sokak (kademeli AJAX select)
      const districtSel = document.getElementById("KonumAddress_IlceKodu");
      if (districtSel && payload.district) {
        const dRes = selectAddress(districtSel, payload.district, false);
        record(
          "district",
          "İlçe",
          dRes.status,
          false,
          dRes.detail,
          districtSel,
          "",
          guide.askAbout(payload.district, dRes)
        );
      }

      const mahSel = document.getElementById("KonumAddress_MahalleKodu");
      let mahOk = false;
      let mRes = {};
      if (mahSel && payload.neighborhood) {
        mRes = selectAddress(mahSel, payload.neighborhood, false);
        mahOk = mRes.status === "filled";
        record(
          "neighborhood",
          "Mahalle",
          mRes.status,
          true,
          mRes.detail || payload.neighborhood,
          mahSel,
          "",
          guide.askAbout(payload.neighborhood, mRes)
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
            const sRes = selectAddress(streetSel, payload.street, true);
            guide.shareStreets(payload, mRes, sRes);
            // Without anything similar the street is written into the text field.
            if (sRes.status !== "missing" || !streetText) {
              record(
                "street",
                "Cadde / Sokak",
                sRes.status,
                false,
                sRes.detail,
                streetSel,
                "",
                guide.askAbout(payload.street, sRes)
              );
              stHandled = true;
            }
          }
        }

        if (!stHandled && streetText) {
          const ok = fill(streetText, payload.street);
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
          fill(doorEl, payload.doorNo) ? "filled" : "missing",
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
          fill(subjectEl, payload.subject) ? "filled" : "missing",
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
        fill(descEl, payload.description) ? "filled" : "missing",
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

      highlightPhotoUploadButton(
        payload.photoCount || 0,
        photosDone,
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

      if (run.problems.length > 0) {
        // Only the problem is marked, not what comes after it.
        clearGuides();
        run.leadToProblem();
      } else {
        const step = highlightCaptchaBox(payload.requiresSmsOtp === true);
        if (!step) goTo(descEl);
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
    const fileInput =
      document.getElementById("file") ||
      document.querySelector('input[type="file"][name="file"], input[type="file"]');
    const target = fileInput?.closest("label") || fileInput?.parentElement || fileInput;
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
