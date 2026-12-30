import { Button } from "@/kobra/ui/button";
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
