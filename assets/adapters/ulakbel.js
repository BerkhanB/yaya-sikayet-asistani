(function (globalScope) {
  "use strict";

  // S-31 cross-runtime note: Turkish ASCII folding & suffix stripping mirrors
  // Dart `GeoUtils` (`lib/core/geo/geo_utils.dart`) and `assets/adapters/bridge360.js`.
  // Verified in parallel by `test/core/geo_utils_test.dart` and `test/adapters/js_adapters_test.mjs`.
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

  function mapApplicationType(rawType) {
    const folded = normAscii(rawType);
    if (folded === "TALEP" || folded === "ISTEK") return "ISTEK";
    if (folded === "SIKAYET") return "SIKAYET";
    return folded;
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

  function clearGuides() {
    if (typeof document === "undefined") return;
    document.querySelectorAll(".sikayet-guide-pill").forEach((el) => el.remove());
    document.querySelectorAll("[data-sikayet-highlighted]").forEach((el) => {
      el.style.outline = "";
      el.style.outlineOffset = "";
      el.style.boxShadow = "";
      el.style.borderRadius = "";
      el.removeAttribute("data-sikayet-highlighted");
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
    el.style.outline = "";
    el.style.outlineOffset = "";
    el.style.boxShadow = "";
    el.style.borderRadius = "";
    el.removeAttribute("data-sikayet-highlighted");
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
      "display:block;margin:6px 0 4px 0;padding:7px 10px;border-radius:8px;" +
      "background:" + palette.bg + ";color:#fff;font-size:13px;font-weight:600;" +
      "line-height:1.35;box-shadow:0 2px 6px rgba(0,0,0,0.20);z-index:9999;";

    if (el.parentNode && el.parentNode.insertBefore) {
      el.parentNode.insertBefore(pill, el);
    }
  }

  function findCaptchaElement() {
    if (typeof document === "undefined") return null;
    const byClass = document.querySelector(".captcha-container");
    if (byClass) return byClass;
    const byPlaceholder = document.querySelector(
      'input[placeholder*="Resimdekileri" i], input.captcha-input'
    );
    return byPlaceholder?.parentElement || byPlaceholder || null;
  }

  function highlightCaptchaBox(requiresSmsOtp) {
    const box = findCaptchaElement();
    if (!box) return null;
    const msg = requiresSmsOtp
      ? "🤖 Görseldeki güvenlik kodunu girin, SMS doğrulamasını tamamlayın ve Başvuru Oluştur'a basın"
      : "🤖 Görseldeki güvenlik kodunu yazıp Başvuru Oluştur'a basın";
    highlightField(box, msg, "success");
    if (typeof box.scrollIntoView === "function") {
      setTimeout(
        () => box.scrollIntoView({ behavior: "smooth", block: "center" }),
        250
      );
    }
    return box;
  }

  function highlightPhotoUploadButton(photoCount, alreadyUploaded, requiresSmsOtp) {
    if (!photoCount || photoCount <= 0 || typeof document === "undefined") return null;
    const fileInput =
      document.getElementById("dosya") ||
      document.querySelector('input[type="file"]');
    if (!fileInput) return null;

    const hasExistingUpload =
      alreadyUploaded === true ||
      fileInput.dataset?.sikayetUploaded === "1" ||
      (fileInput.files && fileInput.files.length > 0);
    if (hasExistingUpload) return null;

    const target =
      fileInput.closest(".Hux-File") ||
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

  function setVueInput(el, value) {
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

  function findFieldByIdsOrLabel(ids, labelKeywords, controlSelector, placeholderSubstr) {
    for (const id of ids || []) {
      const byId = document.getElementById(id);
      if (byId) return byId;
    }

    const targets = (labelKeywords || []).map(normAscii);
    const labels = Array.from(document.querySelectorAll("label"));
    for (const lbl of labels) {
      const cleanLabel = normAscii(lbl.textContent).replace(/[^A-Z0-9\s]/g, "").trim();
      if (!cleanLabel) continue;
      if (!targets.includes(cleanLabel)) continue;

      const forId = lbl.getAttribute && lbl.getAttribute("for");
      if (forId) {
        const linked = document.getElementById(forId);
        if (linked) return linked;
      }
      const group =
        (lbl.closest && lbl.closest(".form-group, .vue-form-group, .field-wrap")) ||
        lbl.parentElement;
      if (group && group.querySelector) {
        const ctrl = group.querySelector(controlSelector || "input, select, textarea");
        if (ctrl) return ctrl;
      }
    }

    if (placeholderSubstr) {
      const phNorm = normAscii(placeholderSubstr);
      const candidates = Array.from(
        document.querySelectorAll(controlSelector || "input, textarea")
      );
      for (const c of candidates) {
        const ph = normAscii(c.getAttribute && c.getAttribute("placeholder"));
        if (ph && ph.includes(phNorm)) return c;
      }
    }
    return null;
  }

  function setBootstrapSelect(selectEl, rawTarget, optionsConfig) {
    if (!selectEl || !rawTarget) return { status: "skipped", detail: "" };
    const cfg = optionsConfig || {};
    const options = Array.from(selectEl.options || []);
    if (options.length === 0) return { status: "missing", detail: "Seçenek yok" };

    const normFn = cfg.isNeighborhood
      ? normalizeNeighborhood
      : cfg.isApplicationType
      ? mapApplicationType
      : normAscii;
    const qNorm = normFn(rawTarget);
    if (!qNorm) return { status: "skipped", detail: "" };

    const validOpts = options.filter((o) => {
      const txt = normAscii(o.textContent);
      return txt && !txt.includes("SECIN") && o.value !== "" && o.value !== "-1";
    });

    let chosen = validOpts.find((o) => normFn(o.textContent) === qNorm);
    if (!chosen && cfg.isNeighborhood) {
      const partials = validOpts.filter((o) => {
        const n = normFn(o.textContent);
        return n.includes(qNorm) || qNorm.includes(n);
      });
      if (partials.length === 1) chosen = partials[0];
      else if (partials.length > 1) {
        return {
          status: "ambiguous",
          detail:
            "Birden fazla eşleşme: " +
            partials
              .slice(0, 3)
              .map((o) => o.textContent.trim())
              .join(", "),
        };
      }
    }

    if (!chosen) {
      return { status: "missing", detail: "Eşleşme yok: " + rawTarget };
    }

    selectEl.value = chosen.value;
    selectEl.dispatchEvent(new Event("input", { bubbles: true }));
    selectEl.dispatchEvent(new Event("change", { bubbles: true }));

    if (globalScope.jQuery) {
      try {
        const $el = globalScope.jQuery(selectEl);
        if (typeof $el.selectpicker === "function") {
          $el.selectpicker("val", chosen.value);
          $el.selectpicker("refresh");
        }
        $el.trigger("change");
      } catch (_) {}
    }

    return { status: "filled", detail: chosen.textContent.trim() };
  }

  function setNativeSelectValueOrText(selectEl, candidates) {
    if (!selectEl) return false;
    const opts = Array.from(selectEl.options || []);
    const norms = candidates.filter(Boolean).map(normAscii);
    const match = opts.find(
      (o) =>
        norms.includes(normAscii(o.value)) ||
        norms.includes(normAscii(o.textContent))
    );
    if (!match) return false;
    selectEl.value = match.value;
    selectEl.dispatchEvent(new Event("input", { bubbles: true }));
    selectEl.dispatchEvent(new Event("change", { bubbles: true }));
    return true;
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

  function handleKvkkCheckboxWithMemory(box, payload) {
    const container =
      (box.closest && box.closest("label, .form-group, .checkbox, div")) ||
      box.parentElement ||
      box;
    const labelText = String(container?.textContent || "").replace(/\s+/g, " ").trim();
    const links = container?.querySelectorAll
      ? Array.from(container.querySelectorAll("a[href]"))
          .map((a) => String(a.getAttribute?.("href") || a.href || "").trim())
          .filter(Boolean)
          .join("|")
      : "";
    const textHash = hashConsentText(links ? labelText + " | " + links : labelText);
    const key = String(box.id || box.name || "kvkk_0");
    const rememberable = Boolean(textHash && isRememberableKvkkLabel(labelText));
    const formType =
      payload.formType || (payload.isWebForm ? "ulakbel_webform" : "ulakbel_webbasvuru");

    if (
      rememberable &&
      typeof box.addEventListener === "function" &&
      !(box.dataset && box.dataset.sikayetConsentBound === "1")
    ) {
      if (box.dataset) box.dataset.sikayetConsentBound = "1";
      box.addEventListener("change", (ev) => {
        if (!ev || ev.isTrusted !== true || box.__sikayetScriptClick === true) return;
        if (!messageBridge() || !messageBridge().postMessage) return;
        messageBridge().postMessage(
          JSON.stringify({
            type: "consentEvent",
            action: box.checked ? "approve" : "revoke",
            portalId: payload.portalId || "",
            formType,
            checkboxKey: key,
            textHash,
            labelPreview: labelText.slice(0, 80),
          })
        );
      });
    }

    const saved =
      payload.autoCheckConsents === true &&
      payload.rememberedConsents &&
      payload.rememberedConsents[key];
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
        return {
          status: "filled",
          detail: saved.approvedDate
            ? "Daha önce " + saved.approvedDate + " tarihinde onayladığınız için işaretlendi"
            : "Daha önce onayladığınız için işaretlendi",
        };
      }
      return {
        status: "missing",
        detail: "KVKK kutusu otomatik işaretlenemedi; kendiniz işaretleyin",
      };
    }

    return { status: "manual", detail: "KVKK onay kutusunu kendiniz işaretleyin" };
  }

  function findKvkkCheckbox() {
    const checkboxes = Array.from(document.querySelectorAll('input[type="checkbox"]'));
    for (const box of checkboxes) {
      const ctxText = normAscii(
        (box.closest && box.closest("label, .form-group, .checkbox, div")?.textContent) || ""
      );
      if (ctxText.includes("GIZLE")) continue;
      if (ctxText.includes("KVKK") || normAscii(box.id).includes("KVKK") || normAscii(box.name).includes("KVKK")) {
        return box;
      }
    }
    return null;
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
        '#kimlik-no, #ad, #bavuru-metni, .vue-form-generator, textarea',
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

      // 1. T.C. Kimlik No
      const tcEl = findFieldByIdsOrLabel(["kimlik-no"], ["KIMLIK NO", "TC KIMLIK NO"], "input");
      record(
        "identityNumber",
        "T.C. Kimlik No",
        setVueInput(tcEl, payload.identityNumber) ? "filled" : "missing",
        true,
        "",
        tcEl
      );

      // 2. Doğum Tarihi (WebBasvuru: 3-parça .field-birthDate; WebForm: tek GG.AA.YYYY input)
      const birthGroup = document.querySelector(".field-birthDate");
      if (birthGroup) {
        const sels = Array.from(birthGroup.querySelectorAll("select"));
        const yearInput = birthGroup.querySelector('input[type="tel"], input[type="text"], input');
        const dayOk = setNativeSelectValueOrText(sels[0], [
          payload.birthDayPadded,
          payload.birthDay,
        ]);
        const monthOk = setNativeSelectValueOrText(sels[1], [
          payload.birthMonthNumber,
          payload.birthMonth,
        ]);
        const yearOk = setVueInput(yearInput, payload.birthYear);
        record(
          "birthDate",
          "Doğum Tarihi",
          dayOk && monthOk && yearOk ? "filled" : "missing",
          true,
          "",
          birthGroup
        );
      } else if (payload.birthDate) {
        const dobEl = findFieldByIdsOrLabel(
          ["dogum-tarihi"],
          ["DOGUM TARIHI"],
          "input",
          "GG.AA.YYYY"
        );
        if (dobEl) {
          record(
            "birthDate",
            "Doğum Tarihi",
            setVueInput(dobEl, payload.birthDate) ? "filled" : "missing",
            false,
            payload.birthDate,
            dobEl
          );
        }
      }

      // 3. Ad & Soyad (kesin etiket eşleşmesi — "Olay Adresi" veya "Soyad" ile karışmaz)
      const adEl = findFieldByIdsOrLabel(["ad"], ["AD"], "input");
      record(
        "firstName",
        "Ad",
        setVueInput(adEl, payload.firstName) ? "filled" : "missing",
        true,
        "",
        adEl
      );

      const soyadEl = findFieldByIdsOrLabel(["soyad"], ["SOYAD"], "input");
      record(
        "lastName",
        "Soyad",
        setVueInput(soyadEl, payload.lastName) ? "filled" : "missing",
        true,
        "",
        soyadEl
      );

      // 4. Cep Telefonu & E-Posta
      const phoneEl = findFieldByIdsOrLabel(
        ["cep-telefonu"],
        ["CEP TELEFONU", "TELEFON"],
        "input",
        "555 222"
      );
      record(
        "phone",
        "Cep Telefonu",
        setVueInput(phoneEl, payload.phone) ? "filled" : "missing",
        true,
        "",
        phoneEl
      );

      if (payload.email) {
        const emailEl = findFieldByIdsOrLabel(["email"], ["EMAIL", "EPOSTA", "E POSTA"], "input");
        if (emailEl) {
          record(
            "email",
            "E-Posta",
            setVueInput(emailEl, payload.email) ? "filled" : "missing",
            false,
            "",
            emailEl
          );
        }
      }

      // 5. Mahalle (opsiyonel)
      if (payload.neighborhood) {
        const mahSel = findFieldByIdsOrLabel(["mahalle_id"], ["MAHALLE"], "select");
        if (mahSel) {
          const mRes = setBootstrapSelect(mahSel, payload.neighborhood, {
            isNeighborhood: true,
          });
          record("neighborhood", "Mahalle", mRes.status, false, mRes.detail, mahSel);
        }
      }

      // 6. Başvuru Tipi (TALEP <-> İstek, ŞİKAYET <-> Şikayet)
      const typeSel = findFieldByIdsOrLabel(
        ["incident_type_id"],
        ["BASVURU TIPI", "BASVURU TURU"],
        "select"
      );
      if (typeSel && payload.contentType) {
        const tRes = setBootstrapSelect(typeSel, payload.contentType, {
          isApplicationType: true,
        });
        record("contentType", "Başvuru Tipi", tRes.status, false, tRes.detail, typeSel);
      }

      // 7. Olay Adresi (WebForm'da mevcut)
      if (payload.incidentAddress) {
        const addrEl = findFieldByIdsOrLabel(
          ["olay-adresi", "adres"],
          ["OLAY ADRESI", "ADRES"],
          "textarea, input",
          "Olay adresini"
        );
        if (addrEl) {
          record(
            "incidentAddress",
            "Olay Adresi",
            setVueInput(addrEl, payload.incidentAddress) ? "filled" : "missing",
            false,
            "",
            addrEl
          );
        }
      }

      // 8. Başvuru Metni
      const descEl = findFieldByIdsOrLabel(
        ["bavuru-metni", "basvuru-metni"],
        ["BASVURU METNI", "ACIKLAMA"],
        "textarea",
        "Basvuru metnini"
      );
      record(
        "description",
        "Başvuru Metni",
        setVueInput(descEl, payload.description) ? "filled" : "missing",
        true,
        "",
        descEl
      );

      // 9. KVKK onay kutusu (S-33: ilk açılışta kullanıcı işaretler; "Kişi Bilgilerimi Gizle"ye ASLA dokunma!)
      const kvkkBox = findKvkkCheckbox();
      let uncheckedKvkkTarget = null;
      if (kvkkBox) {
        const res = handleKvkkCheckboxWithMemory(kvkkBox, payload);
        if (res.status === "manual" || res.status === "missing") {
          uncheckedKvkkTarget =
            (kvkkBox.closest && kvkkBox.closest("label, .form-group, .checkbox, div")) ||
            kvkkBox.parentElement ||
            kvkkBox;
          highlightField(
            uncheckedKvkkTarget,
            "⚠️ KVKK onay kutusunu işaretleyin (sonraki başvurularda otomatik hatırlanır)",
            "warn"
          );
        }
        record("kvkk", "KVKK Onayı", res.status, true, res.detail);
      }

      // 10. Fotoğraf / Dosya rehberi
      const fileInputCheck =
        document.getElementById("dosya") ||
        document.querySelector('input[type="file"]');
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
        "Fotoğraf / Dosya",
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

      // 11. Görsel CAPTCHA alanına ASLA dokunma — yalnızca yeşil çerçeve ile kullanıcıya göster!
      record(
        "captcha",
        "Güvenlik Kodu & Gönder",
        "manual",
        true,
        payload.requiresSmsOtp === true
          ? "Görseldeki kodu ve SMS doğrulamasını tamamlayıp Başvuru Oluştur'a basın"
          : "Görseldeki kodu yazıp Başvuru Oluştur'a basın"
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
        const capBox = highlightCaptchaBox(payload.requiresSmsOtp === true);
        if (!capBox && descEl) {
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
      document.getElementById("dosya") ||
      document.querySelector('input[type="file"]');
    const target =
      fileInput?.closest(".Hux-File") ||
      fileInput?.closest("label") ||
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
      mapApplicationType,
      enhanceOtpInputs,
      setBootstrapSelect,
      runAutofill,
    };
  }
})(typeof window !== "undefined" ? window : globalThis);
