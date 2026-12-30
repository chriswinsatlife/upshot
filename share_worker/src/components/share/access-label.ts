import { GlobeIcon, KeyRoundIcon, LockIcon } from "lucide-react";
import type { AccessLevel } from "@/lib/share-settings";

export const ACCESS_DETAILS: Record<
  AccessLevel,
  { label: string; description: string; Icon: typeof GlobeIcon }
> = {
  link: {
    label: "Anyone with the link",
    description: "No sign-in needed",
    Icon: GlobeIcon,
  },
  password: {
    label: "Password",
    description: "Viewers type a password first",
    Icon: KeyRoundIcon,
  },
  private: {
    label: "Private",
    description: "Only the owner can open the page",
    Icon: LockIcon,
  },
};
