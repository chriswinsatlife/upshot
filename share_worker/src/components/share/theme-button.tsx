import { Button } from "@/kobra/ui/button";
import { ThemeIcon } from "@/kobra/ui/morphing-icons";
import { useTheme } from "@/lib/theme";

export function ThemeButton() {
  const { dark, toggle } = useTheme();
  const label = dark ? "Switch to light mode" : "Switch to dark mode";
  return (
    <Button
      variant="ghost"
      size="icon"
      aria-label={label}
      title={label}
      onClick={toggle}
    >
      <ThemeIcon dark={dark} />
    </Button>
  );
}
