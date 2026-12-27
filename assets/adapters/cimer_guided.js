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

  function hashConsentText(str) {
    const clean = normAscii(String(str || ""));
    if (!clean) return "";
    let h = 2166136261;
    for (let i = 0; i < clean.length; i++) {
      h ^= clean.charCodeAt(i);
      h = Math.imul(h, 16777619);
    }
    return "fnv1a-" + (h >>> 0).toString(16) + "-" + clean.length;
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
    return Boolean(document.querySelector('input[name="Vatandas.TcKimlikNo"]'));
  }

  function setInputValue(el, value) {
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
    return String(el.value || "").trim() === strVal.trim();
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

  function handleKvkkCheckboxWithMemory(box, payload) {
    if (!box) return { status: "skipped", detail: "" };
    const container =
      (box.closest && box.closest("label, .form-group, .checkbox")) ||
      box.parentElement ||
      box;
    const labelText = String(container?.textContent || "KVKK Aydınlatma Metni")
      .replace(/\s+/g, " ")
      .trim();
    const textHash = hashConsentText(labelText);
    const key = "kvkk";

    if (
      (!box.dataset || box.dataset.sikayetConsentBound !== "1") &&
      typeof box.addEventListener === "function"
    ) {
      if (box.dataset) box.dataset.sikayetConsentBound = "1";
      box.addEventListener("change", (ev) => {
        if (!ev || ev.isTrusted !== true || box.__sikayetScriptClick === true) {
          return;
        }
        if (globalScope.SikayetBridge && globalScope.SikayetBridge.postMessage) {
          globalScope.SikayetBridge.postMessage(
            JSON.stringify({
              type: "consentEvent",
              action: box.checked ? "approve" : "revoke",
              portalId: payload.portalId || "cimer",
              formType: payload.formType || "cimer",
              checkboxKey: key,
              textHash,
              labelPreview: labelText.slice(0, 80),
            })
          );
        }
      });
    }

    const rememberedMap =
      payload.autoCheckConsents === true &&
      payload.rememberedConsents &&
      typeof payload.rememberedConsents === "object"
        ? payload.rememberedConsents
        : {};
    const saved = rememberedMap[key];
    if (saved && saved.textHash && textHash && saved.textHash === textHash) {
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
    }
    return { status: "manual", detail: "KVKK onay kutusunu kendiniz işaretleyin" };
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

  function fillDirectIdentityForm(payload, fields, filled, skipped) {
    const bindings = [
      {
        key: "tc",
        label: "T.C. Kimlik No",
        selector: 'input[name="Vatandas.TcKimlikNo"]',
        value: payload.tc || "",
        mandatory: true,
      },
      {
        key: "firstName",
        label: "Ad",
        selector: 'input[name="Vatandas.Ad"]',
        value: payload.firstName || "",
        mandatory: true,
      },
      {
        key: "lastName",
        label: "Soyad",
        selector: 'input[name="Vatandas.Soyad"]',
        value: payload.lastName || "",
        mandatory: true,
      },
      {
        key: "birthDate",
        label: "Doğum Tarihi",
        selector: 'input[name="Vatandas.DogumTarihi"]',
        value: payload.birthDateIso || "",
        mandatory: true,
      },
      {
        key: "phone",
        label: "Cep Telefonu",
        selector: 'input[name="Vatandas.CepTelefonu"]',
        value: payload.phone || "",
        mandatory: true,
      },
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
      if (setInputValue(el, b.value)) {
        fields.push({ key: b.key, label: b.label, status: "filled", mandatory: b.mandatory, detail: "" });
        filled.push(b.key);
      } else {
        fields.push({ key: b.key, label: b.label, status: "missing", mandatory: b.mandatory, detail: "Değer yazılamadı" });
        skipped.push(b.key);
      }
    }

    // Never store or autofill Kimlik Seri/Sıra No — highlight for manual entry.
    const seriEl =
      document.querySelector('input[name="Vatandas.SeriSiraNo"]') ||
      document.querySelector('input[name="Vatandas.SeriNo"]') ||
      document.querySelector('input[name="Vatandas.SiraNo"]');
    if (seriEl) {
      highlightElement(seriEl, "Kimlik Seri No güvenlik nedeniyle otomatik kaydedilmez — lütfen elle girin", "#E65100");
    }
    fields.push({
      key: "idSerial",
      label: "Kimlik Seri No",
      status: "manual",
      mandatory: true,
      detail: "Elle girin (güvenlik nedeniyle saklanmaz)",
    });
    skipped.push("idSerial");

    const kvkkEl = document.querySelector('input[name="Vatandas.KisiselVerilerinKorunmasiKanunu"]');
    if (kvkkEl) {
      const kRes = handleKvkkCheckboxWithMemory(kvkkEl, payload);
      fields.push({ key: "kvkk", label: "KVKK Onayı", status: kRes.status, mandatory: true, detail: kRes.detail });
      if (kRes.status === "filled") filled.push("kvkk");
      else skipped.push("kvkk");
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

  async function runAutofill(payload) {
    const fields = [];
    const filled = [];
    const skipped = [];
    const warnings = [];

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

      // Case 1: cimer.gov.tr direct citizen identity form (no password field, not e-Devlet)
      if (isDirectIdentityForm()) {
        fillDirectIdentityForm(payload || {}, fields, filled, skipped);
        return JSON.stringify({ ok: true, fields, filled, skipped, warnings });
      }

      // Case 2: Post-login / post-verification application text screen
      const typeRes = selectApplicationTypeRadio((payload || {}).contentType);
      if (typeRes.status === "filled") {
        fields.push({
          key: "contentType",
          label: "Başvuru Türü",
          status: "filled",
          mandatory: false,
          detail: typeRes.detail,
        });
        filled.push("contentType");
      }

      const descEl =
        document.querySelector('textarea[name*="BasvuruMetni" i]') ||
        document.querySelector('textarea[id*="BasvuruMetni" i]') ||
        document.querySelector('textarea[name*="Metin" i]') ||
        document.querySelector('textarea[name*="Aciklama" i]') ||
        document.querySelector("textarea");

      if (descEl && setInputValue(descEl, (payload || {}).description)) {
        fields.push({
          key: "description",
          label: "Başvuru Metni",
          status: "filled",
          mandatory: true,
          detail: "",
        });
        filled.push("description");
        if (typeof descEl.scrollIntoView === "function") {
          descEl.scrollIntoView({ behavior: "smooth", block: "center" });
        }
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

      const fileInput = document.querySelector('input[type="file"]');
      if (fileInput && ((payload || {}).photoCount || 0) > 0) {
        const target =
          (fileInput.closest && fileInput.closest("label, .form-group")) ||
          fileInput.parentElement ||
          fileInput;
        highlightElement(
          target,
          "📷 " + payload.photoCount + " fotoğrafınız hazır — eklemek için buraya dokunun",
          "#0277BD"
        );
        fields.push({
          key: "photo",
          label: "Ek Dosya",
          status: "manual",
          mandatory: false,
          detail: payload.photoCount + " fotoğraf hazır",
        });
        skipped.push("photo");
      }

      fields.push({
        key: "submit",
        label: "Kurum Seçimi & Gönder",
        status: "manual",
        mandatory: true,
        detail: "Üstteki Kurum Adı çipini kullanıp başvuruyu kontrol ederek gönderin",
      });
      skipped.push("submit");

      const ok = !fields.some(
        (f) => f.mandatory && f.status !== "filled" && f.status !== "manual"
      );
      return JSON.stringify({ ok, fields, filled, skipped, warnings });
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
    const fileInput = document.querySelector('input[type="file"]');
    const target =
      (fileInput?.closest && fileInput.closest("label, .form-group")) ||
      fileInput?.parentElement ||
      fileInput;
    if (target && typeof target.scrollIntoView === "function") {
      target.scrollIntoView({ behavior: "smooth", block: "center" });
    }
  };

  if (typeof module !== "undefined" && module.exports) {
    module.exports = {
      normAscii,
      hashConsentText,
      isLoginOrIdentityScreen,
      isDirectIdentityForm,
      enhanceOtpInputs,
      runAutofill,
    };
  }
})(typeof window !== "undefined" ? window : globalThis);
