(function (globalScope) {
  "use strict";

  const MAX_DESCRIPTION_LENGTH = 500;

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
    if (
      "offsetParent" in el &&
      el.offsetParent === null &&
      typeof el.getBoundingClientRect !== "function"
    ) {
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

  function hasClass(el, cls) {
    if (!el) return false;
    if (el.classList && typeof el.classList.contains === "function") {
      return el.classList.contains(cls);
    }
    return String(el.className || "").split(/\s+/).includes(cls);
  }

  /**
   * Hard privacy guard: NEVER run on `turkiye.gov.tr` or password screens.
   */
  function isAuthScreen() {
    const host = String(
      (globalScope.location && globalScope.location.hostname) || ""
    ).toLowerCase();
    if (host.includes("turkiye.gov.tr")) return true;
    if (
      typeof document !== "undefined" &&
      document.querySelector('input[type="password"]')
    ) {
      return true;
    }
    return false;
  }

  function setInputValue(el, value, opts) {
    if (!el || value === undefined || value === null || value === "") return false;
    const strVal = String(value);
    const current = String(el.value || "").trim();
    if (current && current !== strVal.trim() && normAscii(current) !== normAscii(strVal)) {
      if (opts && opts.phone === true) {
        const curDigits = normalizePhoneDigits(current);
        const expDigits = normalizePhoneDigits(strVal);
        if (expDigits.length >= 10 && curDigits === expDigits) return true;
      }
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
      if (expDigits.length >= 10 && actDigits === expDigits) return true;
    }
    return false;
  }

  function setSelectAndRefresh(sel, chosenValue) {
    sel.value = chosenValue;
    if (typeof globalScope.jQuery === "function") {
      try {
        const $el = globalScope.jQuery(sel);
        if (typeof $el.selectpicker === "function") {
          $el.selectpicker("val", chosenValue);
          $el.selectpicker("refresh");
        } else {
          $el.val(chosenValue);
        }
        $el.trigger("change");
      } catch (_) {}
    }
    if (typeof sel.dispatchEvent === "function") {
      sel.dispatchEvent(new Event("change", { bubbles: true }));
    }
    return String(sel.value) === String(chosenValue);
  }

  function getValidSelectOptions(sel) {
    if (!sel || !sel.options) return [];
    return Array.from(sel.options).filter((o) => {
      const t = normAscii(o.text || o.textContent || "");
      const v = String(o.value === undefined || o.value === null ? "" : o.value).trim();
      return t && !/^SEC/.test(t) && v !== "" && v !== "0" && v !== "-";
    });
  }

  function optionSignature(sel) {
    return getValidSelectOptions(sel).map(o => String(o.value) + ":" + normAscii(o.text || o.textContent)).join("|");
  }
  async function waitForFreshOptions(sel, previous, timeoutMs) {
    if (!sel) return [];
    const end = Date.now() + timeoutMs;
    while (Date.now() < end) {
      const opts = getValidSelectOptions(sel);
      if (opts.length && optionSignature(sel) !== previous) return opts;
      await sleep(120);
    }
    return [];
  }

  async function waitForSelectOptions(sel, minCount, timeoutMs) {
    if (!sel) return [];
    const need = minCount || 1;
    const deadline = Date.now() + (timeoutMs || 1800);
    let opts = getValidSelectOptions(sel);
    while (opts.length < need && Date.now() < deadline) {
      await sleep(150);
      opts = getValidSelectOptions(sel);
    }
    return opts;
  }

  function selectOptionByText(sel, candidates) {
    if (!sel || !sel.options) return { status: "missing", detail: "" };
    const options = getValidSelectOptions(sel);
    if (options.length === 0) return { status: "missing", detail: "Seçenek yok" };

    for (const raw of candidates) {
      const q = normAscii(raw);
      if (!q) continue;
      const exact = options.filter((o) => normAscii(o.text || o.textContent) === q);
      if (exact.length === 1) {
        if (setSelectAndRefresh(sel, exact[0].value)) {
          return { status: "filled", detail: String(exact[0].text || exact[0].textContent || "").trim() };
        }
      } else if (exact.length > 1) {
        return { status: "ambiguous", detail: exact.length + " eşleşme" };
      }
    }
    for (const raw of candidates) {
      const q = normAscii(raw);
      if (!q) continue;
      const partial = options.filter((o) => normAscii(o.text || o.textContent).includes(q));
      if (partial.length === 1) {
        if (setSelectAndRefresh(sel, partial[0].value)) {
          return { status: "filled", detail: String(partial[0].text || partial[0].textContent || "").trim() };
        }
      } else if (partial.length > 1) {
        return { status: "ambiguous", detail: partial.length + " eşleşme" };
      }
    }
    return { status: "missing", detail: "" };
  }

  /** Chooses an address in a list; [guide] asks when it is not there. */
  function selectAddress(sel, wanted) {
    const options = getValidSelectOptions(sel);
    const texts = options.map((o) => String(o.text || o.textContent || "").trim());
    const match = guide.matchAddress(wanted, texts);
    if (match.status !== "matched") return guide.unmatched(match, wanted);
    const { value } = options[match.index];
    // Choosing it again would empty the lists below it.
    if (String(sel.value) !== String(value)) setSelectAndRefresh(sel, value);
    return { status: "filled", detail: match.text };
  }

  /**
   * Safe matcher for #ddlBelediyeList (1,442 flat options across all Turkey).
   * Refuses to guess when duplicate district names exist (e.g. Gölbaşı, Yenice, Pazar).
   */
  function selectMunicipalitySafely(sel, candidates) {
    if (!sel || !sel.options) return { status: "missing", detail: "Belediye listesi bulunamadı" };
    const options = getValidSelectOptions(sel);
    if (options.length === 0) return { status: "missing", detail: "Belediye listesi boş" };
    const list = (candidates || []).map((s) => String(s || "").trim()).filter(Boolean);

    // 1. Exact matches first — return matches array so Step 1 can probe #ddlIl automatically.
    for (const raw of list) {
      const q = normAscii(raw);
      if (!q) continue;
      const exact = options.filter((o) => normAscii(o.text || o.textContent) === q);
      if (exact.length > 1) {
        return {
          status: "ambiguous",
          detail: "Aynı adlı " + exact.length + " belediye var — listeden ilinize göre seçin",
          matches: exact,
        };
      }
      if (exact.length === 1) {
        if (setSelectAndRefresh(sel, exact[0].value)) {
          return {
            status: "filled",
            detail: String(exact[0].text || exact[0].textContent || "").trim(),
          };
        }
      }
    }

    // 2. Partial fallback only if strictly unique (or probed via #ddlIl).
    for (const raw of list) {
      const q = normAscii(raw);
      if (!q) continue;
      const partial = options.filter((o) => normAscii(o.text || o.textContent).includes(q));
      if (partial.length > 1) {
        return {
          status: "ambiguous",
          detail: partial.length + " eşleşme — listeden ilinize göre seçin",
          matches: partial,
        };
      }
      if (partial.length === 1) {
        if (setSelectAndRefresh(sel, partial[0].value)) {
          return {
            status: "filled",
            detail: String(partial[0].text || partial[0].textContent || "").trim(),
          };
        }
      }
    }
    return { status: "missing", detail: "Hedef belediye listede bulunamadı" };
  }

  /**
   * Probes duplicate-named municipalities (e.g. Gölbaşı, Yenice, Pazar) by selecting
   * each candidate (max 8) and inspecting which province populates `#ddlIl`.
   * Resets `#ddlBelediyeList` to blank if none matches `targetCity`.
   */
  async function resolveAmbiguousMunicipalityByCity(
    belediyeSel,
    ilSel,
    matchedOptions,
    targetCity
  ) {
    if (
      !belediyeSel ||
      !ilSel ||
      !targetCity ||
      !Array.isArray(matchedOptions) ||
      matchedOptions.length === 0
    ) {
      return {
        status: "ambiguous",
        detail: "Aynı adlı birden fazla belediye var — listeden seçin",
      };
    }

    const qCity = normAscii(targetCity);
    const probes = matchedOptions.slice(0, 8);
    const ilSig = (opts) =>
      opts
        .map(
          (o) =>
            String(o.value === undefined || o.value === null ? "" : o.value) +
            ":" +
            normAscii(o.text || o.textContent)
        )
        .join("|");

    for (let i = 0; i < probes.length; i++) {
      const opt = probes[i];
      const prevSig = ilSig(getValidSelectOptions(ilSel));
      setSelectAndRefresh(belediyeSel, opt.value);

      const start = Date.now();
      let ilOpts = getValidSelectOptions(ilSel);
      while (Date.now() - start < 1600) {
        if (ilOpts.length > 0 && ilSig(ilOpts) !== prevSig) {
          break;
        }
        await sleep(120);
        ilOpts = getValidSelectOptions(ilSel);
      }

      // A timeout is not evidence that the AJAX response belongs to this candidate.
      // Do not start another probe while the previous response may still be pending.
      if (!ilOpts.length || ilSig(ilOpts) === prevSig ||
          String(belediyeSel.value) !== String(opt.value)) {
        setSelectAndRefresh(belediyeSel, "");
        return { status: "ambiguous", detail: "Province list could not be verified; select municipality manually" };
      }
      const cityMatched = ilOpts.some((o) => normAscii(o.text || o.textContent) === qCity);
      if (cityMatched) {
        return {
          status: "filled",
          detail:
            String(opt.text || opt.textContent || "").trim() +
            " (" +
            targetCity +
            ")",
          ilOpts,
        };
      }
    }

    setSelectAndRefresh(belediyeSel, "");
    return {
      status: "ambiguous",
      detail:
        probes.length +
        " aynı adlı belediye denendi, " +
        targetCity +
        " ili eşleşmedi — listeden seçin",
    };
  }

  function findNewRecordButton() {
    if (typeof document === "undefined") return null;
    if (typeof document.getElementById === "function") {
      const exact = document.getElementById("btnYeniKayit");
      if (exact && isElementVisible(exact)) return exact;
    }
    if (!document.querySelectorAll) return null;
    const candidates = Array.from(
      document.querySelectorAll("button, a, input[type='button'], input[type='submit']")
    );
    for (const el of candidates) {
      if (!isElementVisible(el)) continue;
      const txt = normAscii(el.textContent || el.value || el.title || "");
      if (
        txt.includes("YENI KAYIT") ||
        txt.includes("YENI BASVURU") ||
        txt.includes("YENI TALEP") ||
        txt.includes("YENI SIKAYET") ||
        txt === "YENI"
      ) {
        return el;
      }
    }
    return null;
  }

  function findWizardButton(action) {
    if (typeof document === "undefined" || !document.querySelectorAll) return null;
    const list = Array.from(
      document.querySelectorAll('a[data-wizard-action="' + action + '"], button[data-wizard-action="' + action + '"]')
    );
    return list.find(isElementVisible) || list[0] || null;
  }

  function findFieldBySig(selector, regex) {
    if (typeof document === "undefined" || !document.querySelectorAll) return null;
    const list = Array.from(document.querySelectorAll(selector));
    for (const el of list) {
      if (!isElementVisible(el)) continue;
      if (el.id === "ddlTalepTipFilter" || el.id === "ddlTalepDurum" || el.id === "txtAciklama") {
        continue;
      }
      const lbl =
        el.id && document.querySelector
          ? document.querySelector('label[for="' + el.id + '"]')
          : null;
      const sig = normAscii(
        (el.name || "") +
          " " +
          (el.id || "") +
          " " +
          (el.placeholder || "") +
          " " +
          (lbl?.textContent || "")
      );
      if (regex.test(sig)) return el;
    }
    return null;
  }

  function detectStep() {
    if (isAuthScreen()) return "auth";
    if (typeof document === "undefined") return "unknown";

    // Real isteksikayet.belediye.gov.tr Metronic 3-step wizard
    if (typeof document.getElementById === "function") {
      const s3 = document.getElementById("m_wizard_form_step_3");
      const s2 = document.getElementById("m_wizard_form_step_2");
      const s1 = document.getElementById("m_wizard_form_step_1");
      if (hasClass(s3, "m-wizard__form-step--current")) return "step3";
      if (hasClass(s2, "m-wizard__form-step--current")) return "step2";
      if (hasClass(s1, "m-wizard__form-step--current")) return "step1";

      const regTab = document.getElementById("m_tabs_1_3");
      const listTab = document.getElementById("m_tabs_1_1");
      if (listTab && hasClass(listTab, "active") && !(regTab && hasClass(regTab, "active"))) {
        return "list";
      }

      const dropzone = document.getElementById("m-dropzone-one");
      if (dropzone && isElementVisible(dropzone)) return "step3";
      const telEl = document.getElementById("txtKisiTel");
      if (telEl && isElementVisible(telEl)) return "step2";
      const tipEl = document.getElementById("ddlTalepTip");
      const icerikEl = document.getElementById("m_maxlength_5");
      if ((tipEl && isElementVisible(tipEl)) || (icerikEl && isElementVisible(icerikEl))) {
        return "step1";
      }
    }

    // Legacy fallback for generic belediye.gov.tr mock/variant forms
    const descEl =
      findFieldBySig("textarea", /(ACIKLAMA|METIN|TALEP|SIKAYET|MESAJ|ICERIK)/) ||
      Array.from(document.querySelectorAll("textarea")).find(
        (el) => isElementVisible(el) && el.id !== "txtAciklama" && el.readOnly !== true
      );
    const typeSel = findFieldBySig("select", /(TALEP.?TIPI|BASVURU.?TUR|KONU.?TIPI|TURU)/);
    if (descEl || typeSel) return "form";
    if (findNewRecordButton()) return "list";
    return "unknown";
  }

  function enhanceOtpInputs() {
    if (typeof document === "undefined" || !document.querySelectorAll) return 0;
    let count = 0;
    for (const el of Array.from(document.querySelectorAll("input"))) {
      const t = String(el.type || "text").toLowerCase();
      if (t !== "text" && t !== "tel" && t !== "number" && t !== "") continue;
      const sig = normAscii(
        (el.name || "") +
          " " +
          (el.id || "") +
          " " +
          (el.placeholder || "") +
          " " +
          (el.className || "")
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
    return count;
  }

  function getWatcherState() {
    if (!globalScope.__sikayetEbelediyeState) {
      globalScope.__sikayetEbelediyeState = {
        intervalId: null,
        lastKnownStep: null,
        lastSavedPayload: null,
      };
    }
    return globalScope.__sikayetEbelediyeState;
  }

  function ensureStepWatcher(payload) {
    const state = getWatcherState();
    state.lastSavedPayload = payload;
    state.lastKnownStep = detectStep();
    if (state.intervalId) {
      clearInterval(state.intervalId);
      state.intervalId = null;
    }
    if (typeof setInterval === "undefined") return;
    state.intervalId = setInterval(async () => {
      const host = String(globalScope.location?.hostname || "").toLowerCase();
      if (
        host &&
        !(
          host.endsWith(".belediye.gov.tr") ||
          host === "belediye.gov.tr" ||
          host.endsWith(".ebelediye.gov.tr") ||
          host.endsWith(".icisleri.gov.tr")
        )
      ) {
        clearInterval(state.intervalId);
        state.intervalId = null;
        state.lastSavedPayload = null;
        return;
      }
      const cur = detectStep();
      if (
        cur !== "unknown" &&
        cur !== "auth" &&
        cur !== state.lastKnownStep &&
        state.lastSavedPayload
      ) {
        state.lastKnownStep = cur;
        clearGuides();
        const res = await runAutofill(state.lastSavedPayload);
        if (messageBridge() && messageBridge().postMessage) {
          messageBridge().postMessage(res);
        }
      }
    }, 500);
    if (state.intervalId && typeof state.intervalId.unref === "function") {
      state.intervalId.unref();
    }
  }

  async function runAutofill(payload) {
    const data = payload || {};
    clearGuides();
    const run = guide.startRun(data, runAutofill);
    const { record } = run;
    const fill = (el, value, opts) =>
      guide.isWritten(el, data) || setInputValue(el, value, opts);
    // The next screen is new: nothing on it was written by the user yet.
    const nextStepData = { ...data, resume: false };

    try {
      if (isAuthScreen()) {
        record("auth", "e-Devlet", "manual", true, "e-Devlet ekranında 'Uygulamaya Git'e dokunun");
        return run.report({ step: "auth" });
      }

      enhanceOtpInputs();
      const step = detectStep();

      // Screen 1: List tab (#m_tabs_1_1) -> highlight #btnYeniKayit
      if (step === "list") {
        const btn = findNewRecordButton();
        if (btn) {
          highlightField(btn, "➕ Yeni şikayet başlatmak için 'Yeni Kayıt' butonuna dokunun", "success");
          goTo(btn);
          record("newRecord", "Yeni Kayıt", "manual", true, "Yeni Kayıt butonuna dokunun");
        }
        ensureStepWatcher(nextStepData);
        return run.report({ step });
      }

      // Screen 2: Wizard Step 1 (1. Talep Bilgileri)
      if (step === "step1") {
        const tipSel =
          typeof document.getElementById === "function"
            ? document.getElementById("ddlTalepTip")
            : null;
        if (tipSel && !guide.isFixed("contentType", data)) {
          const ct = normAscii(data.contentType || "SIKAYET");
          const tipCandidates =
            ct === "TALEP" || ct === "ISTEK"
              ? ["ISTEK", "TALEP", "SIKAYET"]
              : ["SIKAYET", "ISTEK", "TALEP"];
          const res = selectOptionByText(tipSel, tipCandidates);
          record("contentType", "Talep Tipi", res.status, true, res.detail, tipSel);
        }

        const icerikEl =
          (typeof document.getElementById === "function" &&
            document.getElementById("m_maxlength_5")) ||
          document.querySelector('textarea[name="Model.Icerik"]');
        const descText = String(data.description || "").trim();
        if (icerikEl && descText) {
          const ok = fill(icerikEl, descText);
          const isTooLong = String(icerikEl.value).trim().length > MAX_DESCRIPTION_LENGTH;
          record(
            "description",
            "İçerik",
            isTooLong ? "ambiguous" : ok ? "filled" : "missing",
            true,
            isTooLong ? "Açıklama 500 karakter sınırını aşıyor — kısaltıp kontrol edin" : "",
            icerikEl,
            isTooLong
              ? "⚠️ İçerik alanı en fazla 500 karakter alıyor — metni kısaltıp kontrol edin"
              : "",
            { strict: true }
          );
        } else if (!icerikEl) {
          record("description", "İçerik", "missing", true, "İçerik alanı bulunamadı");
        }

        const belediyeSel =
          typeof document.getElementById === "function"
            ? document.getElementById("ddlBelediyeList")
            : null;
        if (belediyeSel) {
          const belediyeWrap =
            (belediyeSel.closest && belediyeSel.closest(".bootstrap-select")) ||
            belediyeSel.parentElement ||
            belediyeSel;
          const candidates =
            Array.isArray(data.municipalityCandidates) && data.municipalityCandidates.length > 0
              ? data.municipalityCandidates
              : [data.municipality, data.district ? data.district + " BELEDİYE BAŞKANLIĞI" : ""].filter(Boolean);
          const ilSel =
            typeof document.getElementById === "function"
              ? document.getElementById("ddlIl")
              : null;
          const previousProvince = optionSignature(ilSel);
          const isChosenByUser = guide.isFixed("municipality", data);
          let mRes = isChosenByUser
            ? { status: "filled", detail: "Siz seçtiniz", ilOpts: getValidSelectOptions(ilSel) }
            : selectMunicipalitySafely(belediyeSel, candidates);

          if (
            mRes.status === "ambiguous" &&
            Array.isArray(mRes.matches) &&
            mRes.matches.length > 1 &&
            ilSel &&
            data.city
          ) {
            mRes = await resolveAmbiguousMunicipalityByCity(
              belediyeSel,
              ilSel,
              mRes.matches,
              data.city
            );
          }

          if (mRes.status === "filled") {
            if (ilSel && data.city) {
              const ilOpts = Array.isArray(mRes.ilOpts)
                ? mRes.ilOpts
                : await waitForFreshOptions(ilSel, previousProvince, 1800);
              const qCity = normAscii(data.city);
              const cityMatches = ilOpts.some(
                (o) =>
                  normAscii(o.text || o.textContent) === qCity
              );
              if (!cityMatches) {
                setSelectAndRefresh(belediyeSel, "");
                record(
                  "municipality",
                  "Belediye",
                  "ambiguous",
                  true,
                  "Seçilen belediye farklı bir ile ait görünüyor — listeden doğru belediyeyi seçin",
                  belediyeWrap,
                  "",
                  { input: belediyeSel, strict: true }
                );
              } else {
                record("municipality", "Belediye", "filled", true, mRes.detail, belediyeWrap);
                if (ilOpts.length > 0) {
                  const ilRes = selectAddress(ilSel, data.city);
                  record("city", "İl", ilRes.status, false, ilRes.detail, ilSel, "", guide.askAbout(data.city, ilRes));
                  const ilceSel =
                    typeof document.getElementById === "function"
                      ? document.getElementById("ddlIlce")
                      : null;
                  if (ilRes.status === "filled" && ilceSel && data.district) {
                    await waitForSelectOptions(ilceSel, 1, 1800);
                    const ilceRes = selectAddress(ilceSel, data.district);
                    record("district", "İlçe", ilceRes.status, false, ilceRes.detail, ilceSel, "", guide.askAbout(data.district, ilceRes));
                    const mahSel =
                      typeof document.getElementById === "function"
                        ? document.getElementById("ddlMahalle")
                        : null;
                    if (ilceRes.status === "filled" && mahSel && data.neighborhood) {
                      await waitForSelectOptions(mahSel, 1, 1800);
                      const mahRes = selectAddress(mahSel, data.neighborhood);
                      record("neighborhood", "Mahalle", mahRes.status, false, mahRes.detail, mahSel, "", guide.askAbout(data.neighborhood, mahRes));
                    }
                  }
                }
              }
            } else {
              record("municipality", "Belediye", "filled", true, mRes.detail, belediyeWrap);
            }
          } else {
            record(
              "municipality",
              "Belediye",
              mRes.status,
              true,
              mRes.detail,
              belediyeWrap,
              "⚠️ Belediye seçin: " + (mRes.detail || data.district || ""),
              { input: belediyeSel }
            );
          }
        }

        const csbmEl = document.querySelector('input[name="Model.TalepYer.Csbm"]');
        if (csbmEl && data.street) {
          record("street", "Cadde / Sokak", fill(csbmEl, data.street) ? "filled" : "missing", false, "", csbmEl);
        }
        const disKapiEl = document.querySelector('input[name="Model.TalepYer.DisKapiNo"]');
        if (disKapiEl && data.doorNo) {
          record("doorNo", "Dış Kapı No", fill(disKapiEl, data.doorNo) ? "filled" : "missing", false, "", disKapiEl);
        }

        if (!run.leadToProblem()) {
          const nextBtn = findWizardButton("next");
          if (nextBtn) {
            highlightField(nextBtn, '✅ 1. adım hazır — "İleri" butonuna basın', "success");
            goTo(nextBtn);
          }
        }

        ensureStepWatcher(nextStepData);
        return run.report({ step });
      }

      // Screen 3: Wizard Step 2 (2.Talep Sahibi Bilgileri)
      if (step === "step2") {
        const telEl =
          (typeof document.getElementById === "function" &&
            document.getElementById("txtKisiTel")) ||
          document.querySelector('input[name="Model.Kisi.TelNo"]');
        let phoneOk = true;
        if (telEl) {
          const existingDigits = normalizePhoneDigits(telEl.value);
          if (existingDigits.length >= 10) {
            phoneOk = true;
          } else if (data.phone) {
            phoneOk = fill(telEl, data.phone, { phone: true });
          } else {
            phoneOk = false;
          }
          record(
            "phone",
            "Telefon",
            phoneOk ? "filled" : "missing",
            true,
            phoneOk ? "" : "Telefon numaranızı girin",
            telEl,
            "⚠️ Telefon numaranızı girin"
          );
        }

        if (!run.leadToProblem()) {
          const nextBtn = findWizardButton("next");
          if (nextBtn) {
            highlightField(nextBtn, '✅ 2. adım hazır — "İleri" butonuna basın', "success");
            goTo(nextBtn);
          }
        }

        ensureStepWatcher(nextStepData);
        return run.report({ step });
      }

      // Screen 4: Wizard Step 3 (3. Talep Belgeleri)
      if (step === "step3") {
        const dropzone =
          typeof document.getElementById === "function"
            ? document.getElementById("m-dropzone-one")
            : null;
        const fileInput = document.querySelector('input[type="file"]');
        const addBtn =
          typeof document.getElementById === "function"
            ? document.getElementById("btnEkle")
            : null;
        const submitBtn = findWizardButton("submit");
        const photosDone =
          data.photosAlreadyUploaded === true ||
          Boolean(fileInput && fileInput.dataset && fileInput.dataset.sikayetUploaded === "1");

        if (!photosDone && (data.photoCount || 0) > 0 && (dropzone || fileInput)) {
          const target = dropzone || fileInput.parentElement || fileInput;
          highlightField(
            target,
            "📷 " + data.photoCount + ' fotoğrafınız hazır — buraya dokunun, ardından "Ekle"ye basın',
            "photo"
          );
          goTo(target);
          record("photo", "Ek Dosya", "manual", false, data.photoCount + " fotoğraf hazır");

          if (
            fileInput &&
            typeof fileInput.addEventListener === "function" &&
            !(fileInput.dataset && fileInput.dataset.sikayetWatched === "1")
          ) {
            if (fileInput.dataset) fileInput.dataset.sikayetWatched = "1";
            fileInput.addEventListener("change", () => {
              if (fileInput.files && fileInput.files.length > 0) {
                clearElementGuide(target);
                if (addBtn) {
                  highlightField(addBtn, '➕ Dosyayı eklemek için "Ekle" butonuna basın', "photo");
                  goTo(addBtn);
                } else if (submitBtn) {
                  highlightField(submitBtn, '✅ Başvuru hazır — kontrol edip "Kaydet" butonuna basın', "success");
                  goTo(submitBtn);
                }
              }
            });
          }
          if (
            addBtn &&
            typeof addBtn.addEventListener === "function" &&
            !(addBtn.dataset && addBtn.dataset.sikayetAddBound === "1")
          ) {
            if (addBtn.dataset) addBtn.dataset.sikayetAddBound = "1";
            addBtn.addEventListener("click", () => {
              clearElementGuide(addBtn);
              if (fileInput && fileInput.dataset) fileInput.dataset.sikayetUploaded = "1";
              if (messageBridge() && messageBridge().postMessage) {
                messageBridge().postMessage(
                  JSON.stringify({
                    ok: true,
                    fields: [
                      { key: "photo", label: "Ek Dosya", status: "filled", mandatory: false, detail: "Fotoğraf eklendi" },
                    ],
                    filled: ["photo"],
                    skipped: [],
                    warnings: [],
                  })
                );
              }
              if (submitBtn) {
                highlightField(submitBtn, '✅ Başvuru hazır — kontrol edip "Kaydet" butonuna basın', "success");
                goTo(submitBtn);
              }
            });
          }
        } else if (submitBtn) {
          highlightField(submitBtn, '✅ Başvuru hazır — kontrol edip "Kaydet" butonuna basın', "success");
          goTo(submitBtn);
        }

        record("submit", "Kontrol & Kaydet", "manual", true, "Kontrol edip Kaydet butonuna basın");
        ensureStepWatcher(nextStepData);
        return run.report({ step });
      }

      // Legacy fallback ("form") for generic municipality variants
      const typeSel = findFieldBySig("select", /(TALEP.?TIPI|BASVURU.?TUR|KONU.?TIPI|TURU)/);
      if (typeSel) {
        const ct = normAscii(data.contentType || "SIKAYET");
        const candidates = ct === "TALEP" || ct === "ISTEK" ? ["İSTEK", "TALEP", "ŞİKAYET"] : ["ŞİKAYET", "İSTEK", "TALEP"];
        const res = selectOptionByText(typeSel, candidates);
        record("contentType", "Talep Tipi", res.status, true, res.detail);
      }
      const citySel = findFieldBySig("select", /(\bIL\b|SEHIR|CITY)/);
      if (citySel && data.city) {
        const res = selectAddress(citySel, data.city);
        record("city", "İl", res.status, false, res.detail, citySel, "", guide.askAbout(data.city, res));
      }
      const muniSel = findFieldBySig("select", /(BELEDIYE|ILCE|KURUM)/);
      if (muniSel && (data.municipality || data.district)) {
        const res = selectMunicipalitySafely(
          muniSel,
          data.municipalityCandidates || [data.municipality, data.district].filter(Boolean)
        );
        record("municipality", "Belediye / İlçe", res.status, false, res.detail);
      }
      const mahSel = findFieldBySig("select", /MAHALLE/);
      if (mahSel && data.neighborhood) {
        const res = selectAddress(mahSel, data.neighborhood);
        record("neighborhood", "Mahalle", res.status, false, res.detail, mahSel, "", guide.askAbout(data.neighborhood, res));
      }
      const descEl =
        findFieldBySig("textarea", /(ACIKLAMA|METIN|TALEP|SIKAYET|MESAJ|ICERIK)/) ||
        Array.from(document.querySelectorAll("textarea")).find(
          (el) => isElementVisible(el) && el.id !== "txtAciklama" && el.readOnly !== true
        );
      if (descEl && data.description) {
        record("description", "Açıklama", fill(descEl, data.description) ? "filled" : "missing", true, "");
      } else if (!descEl) {
        record("description", "Açıklama", "missing", true, "Açıklama alanı bulunamadı");
      }
      const submitBtn = Array.from(document.querySelectorAll("button, input[type='submit'], a")).find((el) => {
        if (!isElementVisible(el)) return false;
        const txt = normAscii(el.textContent || el.value || "");
        return /(KAYDET|GONDER|BASVURUYU TAMAMLA|OLUSTUR)/.test(txt) && !/IPTAL|GERI/.test(txt);
      });
      if (!run.leadToProblem() && submitBtn) {
        highlightField(submitBtn, "Formu kontrol edip göndermek için buraya dokunun", "success");
      }
      record("submit", "Kontrol & Gönder", "manual", true, "Kontrol edip Kaydet/Gönder'e basın");

      ensureStepWatcher(nextStepData);
      return run.report({ step });
    } catch (err) {
      return run.report({ ok: false, error: String(err) });
    }
  }

  globalScope.__sikayetAutofill = runAutofill;
  globalScope.__sikayetScrollToPhoto = function () {
    const dropzone =
      typeof document.getElementById === "function"
        ? document.getElementById("m-dropzone-one")
        : null;
    if (dropzone && isElementVisible(dropzone)) {
      goTo(dropzone);
      return;
    }
    const fileInput = Array.from(document.querySelectorAll('input[type="file"]')).find(isElementVisible);
    const target = (fileInput?.closest && fileInput.closest("label, .form-group")) || fileInput?.parentElement || fileInput;
    if (target) goTo(target);
  };

  if (typeof module !== "undefined" && module.exports) {
    module.exports = {
      normAscii,
      isAuthScreen,
      isElementVisible,
      detectStep,
      findNewRecordButton,
      selectMunicipalitySafely,
      resolveAmbiguousMunicipalityByCity,
      runAutofill,
      stopStepWatcher: () => {
        const state = globalScope.__sikayetEbelediyeState;
        if (state && state.intervalId) {
          clearInterval(state.intervalId);
          state.intervalId = null;
        }
      },
    };
  }
})(typeof window !== "undefined" ? window : globalThis);
