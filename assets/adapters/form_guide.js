// Shared by the portal scripts and loaded before them: finds an address in a
// site's own list, and leads the user through one problem at a time.
(function (globalScope) {
  "use strict";

  // Mirrors Dart `GeoUtils.parseStreetCanonical` (S-31); keep both aligned.
  const STREET_TYPES = {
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

  const MAX_CHOICES = 4;
  const MIN_SIMILARITY = 0.6;

  /** NFD-safe Turkish -> ASCII uppercase ('İ'.toLowerCase() is not one letter). */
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

  function words(raw) {
    return normAscii(raw)
      .replace(/[^A-Z0-9\s]/g, " ")
      .split(/\s+/)
      .filter(Boolean);
  }

  /**
   * Name and type of a street. The last type word is the type: "Çınar Meydanı
   * Sokak" is a street called "Çınar Meydanı", not a square called "Çınar".
   */
  function parseStreetCanonical(raw) {
    const tokens = words(raw);
    let typeAt = -1;
    tokens.forEach((t, i) => {
      if (i > 0 && STREET_TYPES[t]) typeAt = i;
    });
    const core = tokens
      .filter((_, i) => i !== typeAt)
      .map((t) => STREET_TYPES[t] || t);
    return { core: core.join(" "), type: typeAt < 0 ? null : STREET_TYPES[tokens[typeAt]] };
  }

  /** Name of a province, district or neighbourhood without its kind. */
  function normalizePlace(raw) {
    return words(raw)
      .filter((t) => !/^(MAHALLESI|MAHALLE|MAH|MH)$/.test(t))
      .join(" ");
  }

  function editDistance(a, b) {
    let row = Array.from({ length: b.length + 1 }, (_, i) => i);
    for (let i = 1; i <= a.length; i++) {
      const next = [i];
      for (let j = 1; j <= b.length; j++) {
        next[j] = Math.min(
          next[j - 1] + 1,
          row[j] + 1,
          row[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1)
        );
      }
      row = next;
    }
    return row[b.length];
  }

  // Known differences between address names: from the app's own list and from
  // what the user has approved on this phone. The app sends them with the form.
  let names = { abbreviations: {}, same: [] };

  function useNames(known) {
    names = { abbreviations: known?.abbreviations || {}, same: known?.same || [] };
  }

  /** "DR X" as "DOKTOR X". */
  function spellOut(core) {
    return core
      .split(" ")
      .map((w) => names.abbreviations[w] || w)
      .join(" ");
  }

  function parseAddress(raw, isStreet) {
    return isStreet ? parseStreetCanonical(raw) : { core: normalizePlace(raw), type: null };
  }

  /** Without spaces; two numbers stay apart: "16/1" and "161" are two streets. */
  function joinLetters(core) {
    return core.replace(/(\d) (?=\d)/g, "$1/").replace(/ /g, "");
  }

  /** The same for every known way of writing one name. */
  function nameKey(parsed) {
    return joinLetters(spellOut(parsed.core)) + "|" + (parsed.type || "");
  }

  /** 1 for the same letters, less for every difference. */
  function similarity(a, b) {
    const x = joinLetters(a);
    const y = joinLetters(b);
    if (!x || !y) return 0;
    let score = 1 - editDistance(x, y) / Math.max(x.length, y.length);
    if (Math.min(x.length, y.length) >= 3 && (x.includes(y) || y.includes(x))) {
      score = Math.max(score, 0.75);
    }
    const shared = a.split(" ").some((w) => w.length >= 4 && b.split(" ").includes(w));
    return shared ? Math.max(score, 0.65) : score;
  }

  /**
   * Looks for an address in the names a site offers.
   * "matched": the same name or a known way of writing it, safe to choose.
   * "close": similar names, best first; only the user may choose one of them.
   * "missing": nothing similar.
   */
  function matchAddress(wanted, texts, isStreet) {
    const parse = (raw) => parseAddress(raw, isStreet);
    const q = parse(wanted);
    if (!q.core) return { status: "missing", choices: [] };
    const qKey = nameKey(q);
    const knownKeys = new Set([qKey]);
    for (const { name, official } of names.same) {
      const pair = [nameKey(parse(name)), nameKey(parse(official))];
      if (pair.includes(qKey)) pair.forEach((k) => knownKeys.add(k));
    }

    const options = texts.map((text, index) => ({ text, index, ...parse(text) }));
    // From the strictest to the widest; the first one that finds one name wins.
    const tests = [
      (o) => normAscii(o.text) === normAscii(wanted),
      (o) => o.core === q.core && o.type === q.type,
      (o) => nameKey(o) === qKey,
      (o) => knownKeys.has(nameKey(o)),
    ];
    for (const isSame of tests) {
      const found = options.filter((o) => o.core && isSame(o));
      if (found.length === 1) {
        return { status: "matched", index: found[0].index, text: found[0].text };
      }
    }

    const scored = options
      .filter((o) => o.core)
      .map((o) => ({
        text: o.text,
        score:
          similarity(spellOut(q.core), spellOut(o.core)) + (o.type === q.type ? 0.05 : 0),
      }))
      .filter((s) => s.score >= MIN_SIMILARITY)
      .sort((a, b) => b.score - a.score);
    return {
      status: scored.length > 0 ? "close" : "missing",
      choices: scored.slice(0, MAX_CHOICES).map((s) => s.text),
    };
  }

  /** Other ways of writing a name, to search a long list for them as well. */
  function otherNames(wanted, isStreet) {
    const parse = (raw) => parseAddress(raw, isStreet);
    const qKey = nameKey(parse(wanted));
    const found = [parse(wanted).core.replace(/ /g, "")];
    for (const { name, official } of names.same) {
      if (nameKey(parse(name)) === qKey) found.push(parse(official).core);
      if (nameKey(parse(official)) === qKey) found.push(parse(name).core);
    }
    return found;
  }

  /** The answer of an address picker when it could not choose by itself. */
  function unmatched(match, wanted, element) {
    return {
      status: match.status === "close" ? "ambiguous" : "missing",
      detail: "Listede yok: " + wanted,
      choices: match.choices,
      element,
    };
  }

  /** What [record] needs to ask about an address the picker did not find. */
  function askAbout(wanted, answer, read) {
    return { isAddress: true, wanted, choices: answer.choices, read };
  }

  /** Whether the page had another one of these names chosen before ours. */
  function isReplaced(before, texts, chosen) {
    const had = normAscii(before);
    return had !== normAscii(chosen) && texts.some((t) => normAscii(t) === had);
  }

  /**
   * Tells the app which streets the page listed for the neighbourhood, so that
   * it can suggest them next time. The app keeps them on this phone. After the
   * page changed from another neighbourhood its old streets may still be there.
   */
  function shareStreets(payload, neighborhoodAnswer, streetAnswer) {
    const streets = [
      ...new Set(
        (streetAnswer.listed || []).map((t) => String(t || "").replace(/\s+/g, " ").trim())
      ),
    ].filter(Boolean);
    if (neighborhoodAnswer.isReplaced || !payload.neighborhood || streets.length === 0) return;
    messageBridge()?.postMessage?.(
      JSON.stringify({
        type: "streetList",
        district: payload.district || "",
        neighborhood: payload.neighborhood,
        streets,
        isWhole: streetAnswer.isWhole === true,
      })
    );
  }

  function messageBridge() {
    return (
      globalScope.__sikayetBridge ||
      (typeof module !== "undefined" && module.exports ? globalScope.SikayetBridge : null)
    );
  }

  // --- One problem at a time ---

  /** The problem the user is led to; it outlives a script that is run again. */
  function current() {
    return globalScope.__sikayetGuideProblem || null;
  }

  function stop() {
    const now = current();
    if (now && now.timer) clearInterval(now.timer);
    globalScope.__sikayetGuideProblem = null;
  }

  // --- What the user has to look at ---

  // One look for every site: something to do, a photo to add, the way on.
  const KINDS = {
    warn: { color: "#E65100", glow: "rgba(230,81,0,0.25)" },
    photo: { color: "#0277BD", glow: "rgba(2,119,189,0.22)" },
    success: { color: "#2E7D32", glow: "rgba(46,125,50,0.22)" },
  };
  const MARK = "data-sikayet-highlighted";

  function pillOf(element) {
    const before = element?.previousElementSibling;
    return before?.classList?.contains("sikayet-guide-pill") ? before : null;
  }

  /**
   * Frames [element] and writes above it what to do. The message has no layer
   * of its own: in a flex row that would lift it over the site's own windows.
   */
  function highlightField(element, message, kind) {
    if (!element || typeof document === "undefined" || !document.createElement) return null;
    const { color, glow } = KINDS[kind] || KINDS.warn;
    element.setAttribute?.(MARK, kind || "warn");
    if (element.style) {
      element.style.outline = "3px solid " + color;
      element.style.outlineOffset = "2px";
      element.style.borderRadius = "8px";
      element.style.boxShadow = "0 0 0 5px " + glow;
    }
    pillOf(element)?.remove();
    const pill = document.createElement("div");
    pill.className = "sikayet-guide-pill";
    pill.textContent = message;
    pill.style.cssText =
      "display:block;clear:both;margin:6px 0 4px 0;padding:10px 12px;border-radius:8px;" +
      "background:" + color + ";color:#fff;font-size:15px;font-weight:600;" +
      "line-height:1.35;box-shadow:0 2px 6px rgba(0,0,0,0.20);";
    element.parentNode?.insertBefore?.(pill, element);
    return pill;
  }

  function clearElementGuide(element) {
    if (!element) return;
    pillOf(element)?.remove();
    if (element.style) {
      element.style.outline = "";
      element.style.outlineOffset = "";
      element.style.boxShadow = "";
      element.style.borderRadius = "";
    }
    element.removeAttribute?.(MARK);
  }

  /** Nothing is marked any more, and nothing is pointed to. */
  function clearGuides() {
    stop();
    stopLeading();
    stopPointing();
    if (typeof document === "undefined" || !document.querySelectorAll) return;
    document.querySelectorAll(".sikayet-guide-pill").forEach((pill) => pill.remove?.());
    document.querySelectorAll("[" + MARK + "]").forEach(clearElementGuide);
  }

  // --- The way to the next step ---

  const LOOK_EVERY = 300;
  const MAX_SCROLLS = 6;

  function pointer() {
    return globalScope.__sikayetPointer || null;
  }

  function stopPointing() {
    const now = pointer();
    if (!now) return;
    if (now.timer) clearInterval(now.timer);
    now.arrow?.remove?.();
    globalScope.__sikayetPointer = null;
  }

  /** A window of the site, such as the KVKK text, lies over the form. */
  function isCovered(element) {
    const middle = document.elementFromPoint?.(
      globalScope.innerWidth / 2,
      globalScope.innerHeight / 2
    );
    const dialog = middle?.closest?.(
      '.ant-modal-wrap, .ant-modal-root, .modal, [role="dialog"], [aria-modal="true"]'
    );
    return Boolean(dialog && !dialog.contains?.(element));
  }

  /** -1 above the screen, 1 below it, 0 in view; null when it cannot be told. */
  function sideOf(element) {
    const height = globalScope.innerHeight;
    if (!height || !element.getBoundingClientRect) return null;
    const box = element.getBoundingClientRect();
    const top = pillOf(element)?.getBoundingClientRect?.().top ?? box.top;
    const visible = Math.min(box.bottom, height) - Math.max(top, 0);
    if (visible >= Math.min(48, box.bottom - top)) return 0;
    return box.bottom > height ? 1 : -1;
  }

  function scrollNow(element) {
    const pill = pillOf(element);
    const target = pill?.scrollIntoView ? pill : element;
    const isTall = pill && pill.offsetHeight > globalScope.innerHeight * 0.7;
    target.scrollIntoView?.({ behavior: "smooth", block: isTall ? "start" : "center" });
  }

  /** The small arrow at the edge of the screen: the next step is that way. */
  function showArrow(now, side) {
    if (!side || !document.body?.appendChild || !document.createElement) {
      now.arrow?.remove?.();
      now.arrow = null;
      return;
    }
    if (!now.arrow) {
      const arrow = document.createElement("button");
      arrow.type = "button";
      arrow.className = "sikayet-next-arrow";
      arrow.addEventListener("click", (event) => {
        event.preventDefault();
        event.stopPropagation();
        goTo(now.element);
      });
      document.body.appendChild(arrow);
      now.arrow = arrow;
    }
    const { color } = KINDS[now.element.getAttribute?.(MARK)] || KINDS.success;
    now.arrow.textContent = side > 0 ? "\u2193 Sonraki adım" : "\u2191 Sonraki adım";
    // Over the form, but under the windows of the site.
    now.arrow.style.cssText =
      "position:fixed;left:50%;transform:translateX(-50%);z-index:900;" +
      (side > 0 ? "bottom:16px;" : "top:16px;") +
      "min-height:48px;padding:12px 20px;border:2px solid #fff;border-radius:24px;" +
      "background:" + color + ";color:#fff;font-size:16px;font-weight:700;" +
      "white-space:nowrap;box-shadow:0 2px 10px rgba(0,0,0,0.35);";
  }

  function look(now) {
    const { element } = now;
    if (pointer() !== now) return;
    if (element.isConnected === false || element.getAttribute?.(MARK) === null) {
      return stopPointing();
    }
    const side = sideOf(element);
    if (side === null) return;
    if (isCovered(element)) return showArrow(now, 0);
    if (side === 0) {
      now.settled++;
      // The page may still jump right after opening.
      if (now.settled > 4) now.scrolls = MAX_SCROLLS;
      return showArrow(now, 0);
    }
    now.settled = 0;
    const top = element.getBoundingClientRect().top;
    const isMoving = top !== now.top;
    now.top = top;
    if (now.userMoved || now.scrolls >= MAX_SCROLLS) return showArrow(now, side);
    if (isMoving) return;
    now.scrolls++;
    scrollNow(element);
  }

  /**
   * Brings the next step into view. Official pages scroll by themselves while
   * they open, so this tries again until it is there or the user scrolls. From
   * then on the arrow shows the way whenever the step is out of view.
   */
  function goTo(element) {
    if (!element) return;
    stopPointing();
    const now = {
      element,
      arrow: null,
      timer: null,
      top: null,
      scrolls: 0,
      settled: 0,
      userMoved: false,
    };
    globalScope.__sikayetPointer = now;
    if (typeof document === "undefined") return;
    if (!globalScope.__sikayetScrollWatched && document.addEventListener) {
      globalScope.__sikayetScrollWatched = true;
      for (const type of ["touchmove", "wheel"]) {
        document.addEventListener(
          type,
          () => {
            if (pointer()) pointer().userMoved = true;
          },
          { passive: true, capture: true }
        );
      }
    }
    if (!isCovered(element)) scrollNow(element);
    if (typeof setInterval !== "function") return;
    now.timer = setInterval(() => look(now), LOOK_EVERY);
    now.timer?.unref?.();
  }

  // --- From the filled form to the send button ---

  function stopLeading() {
    const now = globalScope.__sikayetSubmitGuide;
    if (now?.timer) clearInterval(now.timer);
    globalScope.__sikayetSubmitGuide = null;
  }

  /** True for the step the user is led to right now; it is no other problem. */
  function isLedTo(element) {
    return globalScope.__sikayetSubmitGuide?.shown?.element === element;
  }

  /**
   * Leads through what only the user can do, one step at a time: what the page
   * still misses, the photo, the CAPTCHA and then the send button. The page is
   * looked at again and again, since a site may tick a box or empty a CAPTCHA
   * by itself. Nothing is solved or pressed here.
   *
   * [form]: findIssue, findCaptcha, isSolved, findSubmit, captchaMessage,
   * submitMessage, disabledMessage. Returns the step shown first.
   */
  function leadToSubmit(form) {
    stopLeading();
    const now = { shown: null, timer: null, looks: 0 };
    globalScope.__sikayetSubmitGuide = now;

    function nextStep() {
      const issue = form.findIssue();
      if (issue?.element) return { ...issue, kind: "warn" };
      const captcha = form.findCaptcha();
      const isSolved = form.isSolved(captcha);
      if (!isSolved) {
        const photo = document.querySelector("[" + MARK + '="photo"]');
        if (photo?.getAttribute?.(MARK) === "photo") return { element: photo, isMarked: true };
        if (captcha) return { element: captcha, message: form.captchaMessage, kind: "success" };
        // It may still be loading.
        if (now.looks < 12) return null;
      }
      const submit = form.findSubmit();
      if (!submit) return null;
      const isDisabled =
        submit.disabled === true || submit.getAttribute?.("aria-disabled") === "true";
      return isDisabled
        ? { element: submit, message: form.disabledMessage, kind: "warn" }
        : { element: submit, message: form.submitMessage, kind: "success" };
    }

    function show() {
      const step = nextStep();
      const before = now.shown;
      now.looks++;
      const isSame =
        step?.element === before?.element && step?.message === before?.message;
      // React may have drawn the box again without the frame.
      if (isSame && (!step || step.element.getAttribute?.(MARK) !== null)) return;
      if (before && !before.isMarked) clearElementGuide(before.element);
      now.shown = step;
      if (!step) return stopPointing();
      if (!step.isMarked) highlightField(step.element, step.message, step.kind);
      goTo(step.element);
    }

    show();
    if (typeof setInterval === "function") {
      now.timer = setInterval(() => {
        if (globalScope.__sikayetSubmitGuide !== now || now.looks > 4500) {
          return clearInterval(now.timer);
        }
        show();
      }, 400);
      now.timer?.unref?.();
    }
    return now.shown?.element || null;
  }

  function isEmptyText(text) {
    return !text || /\bSECIN/.test(normAscii(text));
  }

  function readControl(control) {
    if (String(control.tagName).toUpperCase() === "SELECT") {
      const option = control.options?.[control.selectedIndex];
      const text = option ? option.textContent : control.value;
      return isEmptyText(text) || control.value === "" ? "" : String(text).trim();
    }
    return String(control.value ?? "").trim();
  }

  /** What the user has put into the field so far; empty while it is incomplete. */
  function readField(problem) {
    if (problem.read) {
      const text = String(problem.read() || "").trim();
      return isEmptyText(text) ? "" : text;
    }
    const root = problem.input || problem.element;
    const isControl = /^(INPUT|SELECT|TEXTAREA)$/i.test(String(root.tagName || ""));
    const controls = isControl
      ? [root]
      : Array.from(root.querySelectorAll?.("input, select, textarea") || []);
    const boxes = controls.filter((c) => c.type === "radio" || c.type === "checkbox");
    if (boxes.length > 0) return boxes.some((c) => c.checked) ? "checked" : "";
    const values = controls.map(readControl);
    return values.length > 0 && values.every(Boolean) ? values.join(" ") : "";
  }

  function isBeingTyped(problem) {
    const active = document.activeElement;
    const root = problem.input || problem.element;
    return Boolean(
      active &&
        !problem.read &&
        /^(INPUT|TEXTAREA)$/i.test(String(active.tagName || "")) &&
        (active === root || root.contains?.(active))
    );
  }

  function addButton(pill, text, onTap) {
    const button = document.createElement("button");
    // A plain <button> would send the official form.
    button.type = "button";
    button.textContent = text;
    button.style.cssText =
      "display:block;width:100%;margin:8px 0 0 0;padding:12px;border:0;border-radius:8px;" +
      "background:#fff;color:#1B1B1B;font-size:15px;font-weight:600;text-align:left;";
    button.addEventListener("click", (event) => {
      event.preventDefault();
      event.stopPropagation();
      onTap(event);
    });
    pill.appendChild(button);
  }

  function show(problem, message, buttons) {
    const pill = highlightField(problem.element, message, "warn");
    if (!pill) return;
    for (const [text, onTap] of buttons) addButton(pill, text, onTap);
  }

  /**
   * Shows this problem and nothing else. Once the user has solved it, the form
   * is filled again from there: fields below it, or the next problem.
   */
  function lead(problem, payload, runAgain) {
    const isSameAsBefore = globalScope.__sikayetGuideLastKey === problem.key;
    stop();
    globalScope.__sikayetGuideLastKey = problem.key;
    const now = { problem, timer: null };
    globalScope.__sikayetGuideProblem = now;

    async function goOn(change) {
      if (current() !== now) return;
      stop();
      const result = await runAgain({ ...payload, ...change, resume: true });
      messageBridge()?.postMessage?.(result);
    }
    const mark = (list) => ({ [list]: { ...payload[list], [problem.key]: true } });
    const skip = ["Boş bırak ve devam et", () => goOn(mark("skippedKeys"))];
    const optional = problem.mandatory ? [] : [skip];

    /** Tells the app, which keeps the approved name for the next complaint. */
    function approve(text, event) {
      if (event.isTrusted === true) {
        messageBridge()?.postMessage?.(
          JSON.stringify({
            type: "addressAlias",
            level: problem.key,
            name: problem.wanted,
            official: text,
          })
        );
      }
      goOn({ [problem.key]: text });
    }

    if (problem.choices?.length > 0) {
      const isOne = problem.choices.length === 1;
      show(
        problem,
        '"' + problem.wanted + '" bu sitenin listesinde yok. ' +
          (isOne ? "Alttaki alternatif doğru mu?" : "Alttaki alternatiflerden biri doğru mu?") +
          " Onayınız hatırlanır, bir daha sorulmaz.",
        [
          ...problem.choices.map((text) => [
            isOne ? "Evet, " + text : text,
            (event) => approve(text, event),
          ]),
          [
            (isOne ? "Hayır" : "Hiçbiri") + ", listeden kendim seçeceğim",
            () => show(problem, "Listeden seçin, gerisi otomatik dolacak", optional),
          ],
          ...optional,
        ]
      );
    } else {
      show(problem, problem.message, optional);
    }
    // While the user is still typing here, the page must not move.
    if (!isSameAsBefore || !isBeingTyped(problem)) goTo(problem.element);

    if (typeof setInterval !== "function") return;
    const atStart = readField(problem);
    let last = atStart;
    let quietLooks = 0;
    let looks = 0;
    now.timer = setInterval(() => {
      if (current() !== now || ++looks > 1500) return clearInterval(now.timer);
      const value = readField(problem);
      quietLooks = value === last ? quietLooks + 1 : 0;
      last = value;
      if (!value || value === atStart) return;
      if (quietLooks < (isBeingTyped(problem) ? 6 : 1)) return;
      goOn({
        ...(problem.isAddress ? { [problem.key]: value } : {}),
        ...mark("fixedKeys"),
      });
    }, 400);
    now.timer?.unref?.();
  }

  /**
   * Notes what one filling did. A field the user has solved or left empty on
   * purpose is no problem any more; [strict] fields are always checked again.
   */
  // Shared by every copy of this script on the page: the field the user tapped
  // last, and the fields we keep the keyboard away from with their own setting.
  const focus = globalScope.__sikayetFocus || { tapped: null, quieted: new Map() };
  globalScope.__sikayetFocus = focus;

  const isTextField = (el) => /^(INPUT|TEXTAREA)$/i.test(String(el?.tagName || ""));

  function restoreKeyboard(el) {
    if (!focus.quieted.has(el)) return;
    const own = focus.quieted.get(el);
    focus.quieted.delete(el);
    if (own === null) el.removeAttribute?.("inputmode");
    else el.setAttribute("inputmode", own);
  }

  if (typeof document !== "undefined") watchTaps();

  function watchTaps() {
    if (document.__sikayetTapsWatched || !document.addEventListener) return;
    document.__sikayetTapsWatched = true;
    document.addEventListener(
      "pointerdown",
      (event) => {
        if (!event.isTrusted) return;
        focus.tapped = event.target;
        restoreKeyboard(event.target);
      },
      { passive: true, capture: true }
    );
  }

  /** Keeps the keyboard closed while we use the text fields in [root]. */
  function quiet(root) {
    watchTaps();
    const fields = isTextField(root)
      ? [root]
      : Array.from(root?.querySelectorAll?.("input, textarea") || []);
    for (const el of fields) {
      if (!el.setAttribute || focus.quieted.has(el)) continue;
      if (el === focus.tapped && el === document.activeElement) continue;
      focus.quieted.set(el, el.getAttribute?.("inputmode") ?? null);
      el.setAttribute("inputmode", "none");
    }
  }

  function focusQuietly(el) {
    quiet(el);
    // From now on it is ours, unless the user is in it already.
    if (el === focus.tapped && el !== document.activeElement) focus.tapped = null;
    el.focus?.();
  }

  /** After filling: no field stays selected, except one the user tapped. */
  function letGo() {
    const active = typeof document === "undefined" ? null : document.activeElement;
    if (isTextField(active) && active !== focus.tapped) active.blur?.();
    for (const el of [...focus.quieted.keys()]) restoreKeyboard(el);
  }

  function startRun(payload, runAgain) {
    useNames(payload.addressNames);
    const fields = [];
    const filled = [];
    const skipped = [];
    const warnings = [];
    const problems = [];
    return {
      fields,
      warnings,
      problems,
      record(key, label, status, mandatory, detail, element, message, extra) {
        const isProblem = status === "missing" || status === "ambiguous";
        if (isProblem && payload.skippedKeys?.[key]) status = "skipped";
        else if (isProblem && payload.fixedKeys?.[key] && !extra?.strict) status = "filled";
        fields.push({ key, label, status, mandatory, detail: detail || "" });
        (status === "filled" ? filled : skipped).push(key);
        if (status !== "missing" && status !== "ambiguous") return;
        warnings.push(label + (detail ? ": " + detail : " doldurulamadı"));
        if (!element) return;
        problems.push({
          key,
          label,
          element,
          mandatory,
          message: message || label + " alanını doldurun" + (detail ? " (" + detail + ")" : ""),
          ...extra,
        });
      },
      /** True when the user has something to solve before the next step. */
      leadToProblem() {
        if (problems.length > 0) lead(problems[0], payload, runAgain);
        return problems.length > 0;
      },
      report(more) {
        letGo();
        return JSON.stringify({
          ok: !fields.some(
            (f) => f.mandatory && f.status !== "filled" && f.status !== "manual"
          ),
          ...more,
          fields,
          filled,
          skipped,
          warnings: more?.error ? [...warnings, more.error] : warnings,
        });
      },
    };
  }

  /** On a resumed run, what is already written stays: the user may have done it. */
  function isWritten(control, payload) {
    return payload.resume === true && Boolean(control) && readControl(control) !== "";
  }

  /** The user has set this field; choosing for them again would undo it. */
  function isFixed(key, payload) {
    return payload.fixedKeys?.[key] === true;
  }

  // "Göster" in the app: back to the box the user has to look at.
  globalScope.__sikayetFocusField = function () {
    const now = current();
    if (now) goTo(now.problem.element);
    return Boolean(now);
  };

  const guide = {
    normAscii,
    parseStreetCanonical,
    normalizePlace,
    matchAddress,
    otherNames,
    useNames,
    unmatched,
    askAbout,
    isReplaced,
    shareStreets,
    startRun,
    isWritten,
    isFixed,
    quiet,
    focusQuietly,
    letGo,
    stop,
    current,
    highlightField,
    clearElementGuide,
    clearGuides,
    goTo,
    leadToSubmit,
    isLedTo,
    stopLeading,
  };
  globalScope.__sikayetGuide = guide;
  if (typeof module !== "undefined" && module.exports) module.exports = guide;
})(typeof window !== "undefined" ? window : globalThis);
