import { LogOutIcon } from "lucide-react";
import { PersonAvatar } from "./person-avatar";
import { Button } from "@/kobra/ui/button";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuGroup,
  DropdownMenuItem,
  DropdownMenuLabel,
  DropdownMenuTrigger,
} from "@/kobra/ui/dropdown-menu";
import { send } from "@/lib/send";
import { useShare } from "@/lib/use-share";

const PROVIDER_NAMES = { github: "GitHub", google: "Google" };

export function SignInButtons() {
  const { item, providers } = useShare();
  return providers.map((provider) => (
    <Button
      key={provider}
      variant="outline"
      nativeButton={false}
      render={
        <a href={`/api/auth/login?provider=${provider}&redirect=/${item.id}`} />
      }
    >
      Continue with {PROVIDER_NAMES[provider]}
    </Button>
  ));
}

export function AccountMenu() {
  const { participant, isOwner } = useShare();
  if (!participant || participant.sub.startsWith("guest:")) return null;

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
        render={
          <Button
            variant="ghost"
            size="icon"
            rounded
            aria-label={participant.name}
          />
        }
      >
        <PersonAvatar person={participant} size="sm" />
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="w-48">
        <DropdownMenuGroup>
          <DropdownMenuLabel>
            <span className="block truncate">{participant.name}</span>
          </DropdownMenuLabel>
        </DropdownMenuGroup>
        <DropdownMenuItem onClick={() => void signOut()}>
          <LogOutIcon />
          Sign out
        </DropdownMenuItem>
      </DropdownMenuContent>
    </DropdownMenu>
  );
}
