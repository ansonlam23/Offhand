import Foundation

/// JavaScript that runs inside the page. Every call ships the whole helper, so it
/// keeps working across navigations without having to inject anything first.
enum PageScript {
    static func call(_ function: String, _ arguments: [Any]) throws -> String {
        let json = try JSONSerialization.data(withJSONObject: arguments, options: [.fragmentsAllowed])
        let args = String(decoding: json, as: UTF8.self)
        return "(() => {\n\(helpers)\nreturn JSON.stringify(OH.\(function)(...\(args)));\n})()"
    }

    static let helpers = #"""
    const INTERACTIVE = [
      "a[href]", "button", "input:not([type=hidden])", "textarea", "select", "summary",
      "[role=button]", "[role=link]", "[role=checkbox]", "[role=radio]", "[role=tab]",
      "[role=menuitem]", "[role=option]", "[role=switch]", "[role=textbox]", "[role=combobox]",
      "[contenteditable=true]", "[contenteditable='']", "[onclick]"
    ].join(",");

    const norm = (s) => String(s || "").replace(/\s+/g, " ").trim();
    const low = (s) => norm(s).toLowerCase();

    function visible(el) {
      if (!el || !el.isConnected) return false;
      const r = el.getBoundingClientRect();
      if (r.width === 0 && r.height === 0) return false;
      if (el.checkVisibility) return el.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true });
      return true;
    }

    function roleOf(el) {
      const explicit = el.getAttribute("role");
      if (explicit) return explicit.split(" ")[0];
      const tag = el.tagName.toLowerCase();
      if (tag === "input") {
        const type = (el.getAttribute("type") || "text").toLowerCase();
        const byType = { checkbox: "checkbox", radio: "radio", button: "button", submit: "button", reset: "button", range: "slider", search: "searchbox" };
        return byType[type] || "textbox";
      }
      if (el.isContentEditable) return "textbox";
      const byTag = { a: "link", button: "button", select: "combobox", textarea: "textbox", summary: "button" };
      return byTag[tag] || tag;
    }

    function nameOf(el) {
      const aria = el.getAttribute("aria-label");
      if (norm(aria)) return norm(aria);
      const labelledBy = el.getAttribute("aria-labelledby");
      if (labelledBy) {
        const text = labelledBy.split(/\s+/).map((id) => document.getElementById(id)).filter(Boolean).map((n) => n.innerText || n.textContent).join(" ");
        if (norm(text)) return norm(text);
      }
      const tag = el.tagName.toLowerCase();
      if (tag === "input" || tag === "textarea" || tag === "select") {
        if (el.id) {
          const label = document.querySelector('label[for="' + CSS.escape(el.id) + '"]');
          if (label && norm(label.innerText)) return norm(label.innerText);
        }
        const wrapper = el.closest("label");
        if (wrapper && norm(wrapper.innerText)) return norm(wrapper.innerText);
        if (["button", "submit", "reset"].includes(el.type) && el.value) return norm(el.value);
        if (el.placeholder) return norm(el.placeholder);
        return norm(el.getAttribute("title") || el.getAttribute("name") || "");
      }
      const text = norm(el.innerText || el.textContent);
      if (text) return text.slice(0, 120);
      const img = el.querySelector("img[alt]");
      if (img && norm(img.alt)) return norm(img.alt);
      return norm(el.getAttribute("title") || "");
    }

    // Generated ids (react-select-3, :r1:, ember412) change between page loads.
    const stableId = (id) => Boolean(id) && !/\d{3,}|:|^\d/.test(id);

    function unique(selector) {
      try { return document.querySelectorAll(selector).length === 1; } catch (e) { return false; }
    }

    function selectorFor(el) {
      if (stableId(el.id) && unique("#" + CSS.escape(el.id))) return "#" + CSS.escape(el.id);
      const tag = el.tagName.toLowerCase();
      for (const attr of ["data-testid", "data-test", "data-qa", "data-cy", "name", "aria-label", "placeholder"]) {
        const value = el.getAttribute(attr);
        if (value && value.length < 80) {
          const selector = tag + "[" + attr + '="' + CSS.escape(value) + '"]';
          if (unique(selector)) return selector;
        }
      }
      const parts = [];
      let node = el;
      let anchored = false;
      while (node && node.nodeType === 1 && node !== document.body && node !== document.documentElement) {
        if (node !== el && stableId(node.id) && unique("#" + CSS.escape(node.id))) {
          parts.unshift("#" + CSS.escape(node.id));
          anchored = true;
          break;
        }
        let part = node.tagName.toLowerCase();
        const parent = node.parentElement;
        if (parent) {
          const same = Array.from(parent.children).filter((c) => c.tagName === node.tagName);
          if (same.length > 1) part += ":nth-of-type(" + (same.indexOf(node) + 1) + ")";
        }
        parts.unshift(part);
        node = parent;
      }
      if (!anchored) parts.unshift("body");
      return parts.join(" > ");
    }

    // "Queue" still matches "Queue (3)", but never "Cancel queue".
    function nameFits(el, wanted) {
      if (!wanted) return true;
      const name = low(nameOf(el));
      return name === wanted || name.startsWith(wanted);
    }

    function find(loc) {
      const wanted = low(loc.title);
      if (loc.selector) {
        let hits = [];
        try { hits = Array.from(document.querySelectorAll(loc.selector)).filter(visible); } catch (e) {}
        const good = hits.filter((el) => nameFits(el, wanted));
        if (good.length) return good[0];
      }
      if (loc.id) {
        const el = document.getElementById(loc.id);
        if (visible(el) && nameFits(el, wanted)) return el;
      }
      if (wanted) {
        let pool = Array.from(document.querySelectorAll(INTERACTIVE)).filter(visible);
        if (loc.role) pool = pool.filter((el) => roleOf(el) === loc.role.toLowerCase());
        const exact = pool.filter((el) => low(nameOf(el)) === wanted);
        if (exact.length) return exact[0];
        const close = pool.filter((el) => low(nameOf(el)).startsWith(wanted));
        if (close.length === 1) return close[0];
      }
      return null;
    }

    const disabled = (el) => Boolean(el.disabled) || el.getAttribute("aria-disabled") === "true";

    const OH = {
      snapshot(maxElements, maxText) {
        const all = Array.from(document.querySelectorAll(INTERACTIVE)).filter(visible);
        const elements = [];
        for (const el of all.slice(0, maxElements)) {
          const item = { role: roleOf(el), name: nameOf(el).slice(0, 100), selector: selectorFor(el) };
          if (disabled(el)) item.disabled = true;
          const tag = el.tagName.toLowerCase();
          if ((tag === "input" || tag === "textarea") && el.value && item.role !== "button") item.value = String(el.value).slice(0, 80);
          if (el.type === "checkbox" || el.type === "radio") item.checked = Boolean(el.checked);
          elements.push(item);
        }
        let text = "";
        if (document.body) text = document.body.innerText.replace(/\n\s*\n+/g, "\n").slice(0, maxText);
        return { title: document.title, url: location.href, elements, total: all.length, text };
      },

      locate(loc) {
        const el = find(loc);
        if (!el) return { found: false };
        const name = nameOf(el).slice(0, 80);
        if (disabled(el)) return { found: true, disabled: true, name };
        let r = el.getBoundingClientRect();
        if (r.bottom < 0 || r.right < 0 || r.top > innerHeight || r.left > innerWidth) {
          el.scrollIntoView({ block: "center", inline: "center", behavior: "instant" });
          r = el.getBoundingClientRect();
        }
        const x = r.left + r.width / 2;
        const y = r.top + r.height / 2;
        const hit = document.elementFromPoint(x, y);
        window.__offhandTarget = el;
        return { found: true, x, y, clear: Boolean(hit) && (hit === el || el.contains(hit)), name };
      },

      clickTarget() {
        const el = window.__offhandTarget;
        if (!el || !el.isConnected) return { ok: false };
        el.click();
        return { ok: true };
      },

      prepareType(loc) {
        const el = find(loc);
        if (!el) return { found: false };
        const name = nameOf(el).slice(0, 80);
        if (disabled(el)) return { found: true, disabled: true, name };
        const tag = el.tagName.toLowerCase();
        el.focus();
        window.__offhandTarget = el;
        if (tag === "input" || tag === "textarea") {
          OH.setValue("");
          return { found: true, editable: true, name };
        }
        if (el.isContentEditable) {
          const range = document.createRange();
          range.selectNodeContents(el);
          const sel = getSelection();
          sel.removeAllRanges();
          sel.addRange(range);
          return { found: true, editable: true, name };
        }
        return { found: true, editable: false, name };
      },

      // Uses the prototype's setter so React and friends notice the change.
      setValue(text) {
        const el = window.__offhandTarget;
        let proto = HTMLInputElement.prototype;
        if (el.tagName.toLowerCase() === "textarea") proto = HTMLTextAreaElement.prototype;
        Object.getOwnPropertyDescriptor(proto, "value").set.call(el, text);
        el.dispatchEvent(new Event("input", { bubbles: true }));
        return { ok: true };
      },

      finishType(text) {
        const el = window.__offhandTarget;
        if (!el || !el.isConnected) return { ok: false };
        const tag = el.tagName.toLowerCase();
        if (tag === "input" || tag === "textarea") {
          if (el.value !== text) OH.setValue(text);
          el.dispatchEvent(new Event("change", { bubbles: true }));
          return { ok: el.value === text };
        }
        return { ok: norm(el.innerText).includes(norm(text)) };
      },

      focus(loc) {
        const el = find(loc);
        if (!el) return { found: false };
        el.focus();
        return { found: true, focused: document.activeElement === el };
      },

      exists(loc) {
        return { found: Boolean(find(loc)) };
      },

      hasText(text) {
        let body = "";
        if (document.body) body = low(document.body.innerText);
        return { found: body.includes(low(text)) };
      },
    };
    """#
}
