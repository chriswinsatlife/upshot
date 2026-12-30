import {
  CircleUserRoundIcon,
  KeyRoundIcon,
  LogInIcon,
  LogOutIcon,
} from "lucide-react";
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

function useSignInAddresses() {
  const { item, providers } = useShare();
  return providers.map((provider) => ({
    provider,
    label: `Continue with ${PROVIDER_NAMES[provider]}`,
    address: `/api/auth/login?provider=${provider}&redirect=/${item.id}`,
  }));
}

export function SignInButtons() {
  return useSignInAddresses().map(({ provider, label, address }) => (
    <Button
      key={provider}
      variant="outline"
      nativeButton={false}
      render={<a href={address} />}
    >
      {label}
    </Button>
  ));
}

export function AccountMenu({ onOwnerSignIn }: { onOwnerSignIn: () => void }) {
  const { participant, isOwner } = useShare();
  const signInAddresses = useSignInAddresses();
  const account =
    participant && !participant.sub.startsWith("guest:") ? participant : null;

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
            aria-label={account?.name ?? "Account"}
          />
        }
      >
        {account ? (
          <PersonAvatar person={account} size="sm" />
        ) : (
          <CircleUserRoundIcon />
        )}
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="w-56">
        {account ? (
          <DropdownMenuGroup>
            <DropdownMenuLabel>
              <span className="block truncate">{account.name}</span>
            </DropdownMenuLabel>
          </DropdownMenuGroup>
        ) : (
          signInAddresses.map(({ provider, label, address }) => (
            <DropdownMenuItem key={provider} render={<a href={address} />}>
              <LogInIcon />
              {label}
            </DropdownMenuItem>
          ))
        )}
        {isOwner ? null : (
          <DropdownMenuItem onClick={onOwnerSignIn}>
            <KeyRoundIcon />
            Manage as the owner
          </DropdownMenuItem>
        )}
        {account || isOwner ? (
          <DropdownMenuItem onClick={() => void signOut()}>
            <LogOutIcon />
            Sign out
          </DropdownMenuItem>
        ) : null}
      </DropdownMenuContent>
    </DropdownMenu>
  );
}
