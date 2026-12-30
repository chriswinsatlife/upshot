import { useState } from "react";
import { Button } from "@/kobra/ui/button";
import { PasswordInput } from "@/kobra/ui/password-input";
import { send } from "@/lib/send";

export function OwnerSignIn({ autoFocus = false }: { autoFocus?: boolean }) {
  const [token, setToken] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);

  const submit = async () => {
    setLoading(true);
    const result = await send("/api/owner", "POST", { token });
    if (result.ok) {
      window.location.reload();
      return;
    }
    setError(result.error);
    setLoading(false);
  };

  return (
    <form
      className="grid gap-2"
      onSubmit={(event) => {
        event.preventDefault();
        void submit();
      }}
    >
      <PasswordInput
        autoFocus={autoFocus}
        autoComplete="off"
        aria-label="Upload token"
        aria-invalid={error !== null}
        placeholder="Upload token"
        value={token}
        onChange={(event) => {
          setToken(event.target.value);
          setError(null);
        }}
      />
      {error ? <p className="text-[0.8125rem] text-error">{error}</p> : null}
      <Button type="submit" loading={loading} disabled={!token.trim()}>
        Continue
      </Button>
    </form>
  );
}
