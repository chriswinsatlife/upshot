import {
  EllipsisIcon,
  EyeIcon,
  KeyRoundIcon,
  LogOutIcon,
  MoonIcon,
  SlidersHorizontalIcon,
  SunIcon,
} from "lucide-react";
import { ACCESS_DETAILS } from "./access-label";
import type { ManageTab } from "./rail";
import { Button } from "@/kobra/ui/button";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from "@/kobra/ui/dropdown-menu";
import { send } from "@/lib/send";
import { useTheme } from "@/lib/theme";
import { useShare } from "@/lib/use-share";

export function MoreMenu({ onManage }: { onManage: (tab: ManageTab) => void }) {
  const { item, participant, isOwner } = useShare();
  const { dark, toggle } = useTheme();
  const { Icon: AccessIcon } = ACCESS_DETAILS[item.access];
  const ThemeIcon = dark ? SunIcon : MoonIcon;
  const signedIn =
    isOwner || (participant && !participant.sub.startsWith("guest:"));

  const signOut = async () => {
    await Promise.all([
      send("/api/auth/logout", "POST"),
      isOwner ? send("/api/owner", "DELETE") : null,
    ]);
    window.location.reload();
  };

  return (
    <DropdownMenu>
      <DropdownMenuTrigger
        render={<Button variant="ghost" size="icon" aria-label="More" />}
      >
        <EllipsisIcon />
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="w-52">
        {isOwner ? (
          <>
            <DropdownMenuItem onClick={() => onManage("viewers")}>
              <EyeIcon />
              Viewers
            </DropdownMenuItem>
            <DropdownMenuItem onClick={() => onManage("access")}>
              <AccessIcon />
              Access
            </DropdownMenuItem>
            <DropdownMenuItem onClick={() => onManage("settings")}>
              <SlidersHorizontalIcon />
              Settings
            </DropdownMenuItem>
            <DropdownMenuSeparator />
          </>
        ) : null}
        <DropdownMenuItem onClick={toggle}>
          <ThemeIcon />
          {dark ? "Light mode" : "Dark mode"}
        </DropdownMenuItem>
        {isOwner ? null : (
          <DropdownMenuItem onClick={() => onManage("access")}>
            <KeyRoundIcon />
            Manage as the owner
          </DropdownMenuItem>
        )}
        {signedIn ? (
          <DropdownMenuItem onClick={() => void signOut()}>
            <LogOutIcon />
            Sign out
          </DropdownMenuItem>
        ) : null}
      </DropdownMenuContent>
    </DropdownMenu>
  );
}
