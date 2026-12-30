import { KeyRoundIcon, LockIcon, SearchXIcon } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { OwnerSignIn } from "./owner-sign-in";
import { ThemeButton } from "./theme-button";
import type { ReactNode } from "react";
import { Button } from "@/kobra/ui/button";
import {
  Empty,
  EmptyContent,
  EmptyDescription,
  EmptyHeader,
  EmptyMedia,
  EmptyTitle,
} from "@/kobra/ui/empty";
import { PasswordInput } from "@/kobra/ui/password-input";
import { send } from "@/lib/send";

function ClosedPage({
  icon,
  title,
  description,
  children,
}: {
  icon: ReactNode;
  title: string;
  description: string;
  children?: ReactNode;
}) {
  return (
    <main className="relative flex min-h-svh items-center justify-center bg-(--shell-canvas) p-4">
      <div className="absolute end-4 top-4">
        <ThemeButton />
      </div>
      <div className="w-full max-w-sm rounded-xl border bg-background py-6 shadow-lg">
        <Empty>
          <EmptyHeader>
            <EmptyMedia variant="icon">{icon}</EmptyMedia>
            <EmptyTitle>{title}</EmptyTitle>
            <EmptyDescription>{description}</EmptyDescription>
          </EmptyHeader>
          {children ? (
            <EmptyContent className="w-full max-w-64">{children}</EmptyContent>
          ) : null}
        </Empty>
      </div>
    </main>
  );
}

export function PasswordPage({ id }: { id: string }) {
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);

  const input = useRef<HTMLInputElement>(null);

  useEffect(() => {
    if (input.current?.value) setPassword(input.current.value);
  }, []);

  const unlock = async () => {
    setLoading(true);
    const result = await send(`/api/unlock/${id}`, "POST", { password });
    if (result.ok) {
      window.location.reload();
      return;
    }
    setError(result.error);
    setLoading(false);
  };

  return (
    <ClosedPage
      icon={<KeyRoundIcon />}
      title="Enter the password"
      description="The owner protected this page."
    >
      <form
        className="grid w-full gap-2"
        onSubmit={(event) => {
          event.preventDefault();
          void unlock();
        }}
      >
        <PasswordInput
          ref={input}
          autoFocus
          aria-label="Password"
          aria-invalid={error !== null}
          autoComplete="current-password"
          value={password}
          onChange={(event) => {
            setPassword(event.target.value);
            setError(null);
          }}
        />
        {error ? <p className="text-[0.8125rem] text-error">{error}</p> : null}
        <Button type="submit" loading={loading} disabled={!password}>
          Continue
        </Button>
      </form>
    </ClosedPage>
  );
}

export function PrivatePage() {
  const [showsOwner, setShowsOwner] = useState(false);
  return (
    <ClosedPage
      icon={<LockIcon />}
      title="This page is private"
      description="Only the owner can open it."
    >
      {showsOwner ? (
        <div className="w-full text-start">
          <OwnerSignIn autoFocus />
        </div>
      ) : (
        <Button variant="outline" onClick={() => setShowsOwner(true)}>
          Open as the owner
        </Button>
      )}
    </ClosedPage>
  );
}

export function MissingPage() {
  return (
    <ClosedPage
      icon={<SearchXIcon />}
      title="Nothing here"
      description="The link is wrong, or the owner deleted this page."
    />
  );
}
