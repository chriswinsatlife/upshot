import { useCallback, useEffect, useRef, useState } from "react";
import { toast } from "@/kobra/ui/toast";

const SHOWN_MS = 1600;

export function useCopy() {
  const [copied, setCopied] = useState(false);
  const timer = useRef(0);
  useEffect(() => () => window.clearTimeout(timer.current), []);

  const copy = useCallback(async (text: string) => {
    try {
      await navigator.clipboard.writeText(text);
    } catch {
      toast({ message: "Copying was blocked by the browser", state: "error" });
      return false;
    }
    setCopied(true);
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setCopied(false), SHOWN_MS);
    return true;
  }, []);

  return { copied, copy };
}
