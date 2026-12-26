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

  /**
   * Hard privacy guard: never touch identity verification, login, or e-Devlet pages.
   * Only assists on the authenticated application text screen after the user logs in.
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
    if (
      document.querySelector('input[name="Vatandas.TcKimlikNo"]') ||
      document.querySelector('input[type="password"]')
    ) {
      return true;
    }
    return false;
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

  function selectApplicationTypeRadio(rawType) {
    const target = normAscii(rawType || "ŞİKAYET");
    const want = target === "TALEP" ? "ISTEK" : target;
    const labels = Array.from(document.querySelectorAll("label"));
    for (const lbl of labels) {
      const txt = normAscii(lbl.textContent);
      if (!txt) continue;
      if (txt === want || (want === "ISTEK" && txt.includes("ISTEK")) || (want === "SIKAYET" && txt.includes("SIKAYET"))) {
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

      // 1. Başvuru Türü (opsiyonel — ekranda mevcutsa)
      const typeRes = selectApplicationTypeRadio(payload.contentType);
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

      // 2. Başvuru Metni textarea
      const descEl =
        document.querySelector('textarea[name*="BasvuruMetni" i]') ||
        document.querySelector('textarea[id*="BasvuruMetni" i]') ||
        document.querySelector('textarea[name*="Metin" i]') ||
        document.querySelector('textarea[name*="Aciklama" i]') ||
        document.querySelector("textarea");

      if (descEl && setInputValue(descEl, payload.description)) {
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

      // 3. Dosya/Fotoğraf rehberi
      const fileInput = document.querySelector('input[type="file"]');
      if (fileInput && (payload.photoCount || 0) > 0) {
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
      isLoginOrIdentityScreen,
      runAutofill,
    };
  }
})(typeof window !== "undefined" ? window : globalThis);
