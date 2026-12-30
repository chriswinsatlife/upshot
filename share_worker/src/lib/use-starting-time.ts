import { useEffect } from "react";
import { usePlayer } from "@/lib/player";

export function useStartingTime() {
  const player = usePlayer();
  useEffect(() => {
    const seconds = Number(
      new URLSearchParams(window.location.search).get("t"),
    );
    if (Number.isFinite(seconds) && seconds > 0) player.seek(seconds);
  }, [player]);
}
