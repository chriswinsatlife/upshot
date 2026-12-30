import { useCallback, useSyncExternalStore } from "react";

const STORAGE_KEY = "upshot_theme";
const SYSTEM_DARK = "(prefers-color-scheme: dark)";

export const THEME_SCRIPT = `(() => {
  const system = matchMedia("${SYSTEM_DARK}");
  const apply = () => {
    let chosen = null;
    try { chosen = localStorage.getItem("${STORAGE_KEY}"); } catch {}
    const dark = chosen ? chosen === "dark" : system.matches;
    document.documentElement.classList.toggle("dark", dark);
  };
  system.addEventListener("change", apply);
  addEventListener("storage", apply);
  apply();
})()`;

function subscribe(listener: () => void) {
  const observer = new MutationObserver(listener);
  observer.observe(document.documentElement, {
    attributes: true,
    attributeFilter: ["class"],
  });
  return () => observer.disconnect();
}

const isDark = () => document.documentElement.classList.contains("dark");

function remember(dark: boolean) {
  try {
    if (dark === matchMedia(SYSTEM_DARK).matches) {
      localStorage.removeItem(STORAGE_KEY);
    } else {
      localStorage.setItem(STORAGE_KEY, dark ? "dark" : "light");
    }
  } catch {
    return;
  }
}

function show(dark: boolean) {
  const { classList } = document.documentElement;
  classList.add("theme-switching");
  classList.toggle("dark", dark);
  requestAnimationFrame(() =>
    requestAnimationFrame(() => classList.remove("theme-switching")),
  );
}

export function useTheme() {
  const dark = useSyncExternalStore(subscribe, isDark, () => false);
  const toggle = useCallback(() => {
    const next = !isDark();
    remember(next);
    show(next);
  }, []);
  return { dark, toggle };
}
