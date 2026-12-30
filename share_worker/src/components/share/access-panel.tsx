import { useId, useState } from "react";
import { ACCESS_DETAILS } from "./access-label";
import type { AccessLevel } from "@/lib/share-settings";
import { Button } from "@/kobra/ui/button";
import { PasswordInput } from "@/kobra/ui/password-input";
import { RadioGroup, RadioGroupItem } from "@/kobra/ui/radio-group";
import { toast } from "@/kobra/ui/toast";
import { ACCESS_LEVELS } from "@/lib/share-settings";
import { useShare } from "@/lib/use-share";
import { cn } from "@/lib/utils";

const SHORTEST_PASSWORD = 4;

export function AccessPanel() {
  const { item, save } = useShare();
  const id = useId();
  const [choice, setChoice] = useState<AccessLevel>(item.access);
  const [password, setPassword] = useState("");
  const [saving, setSaving] = useState(false);

  const choose = async (access: AccessLevel) => {
    setChoice(access);
    if (access === "password" && !item.hasPassword) return;
    if (!(await save({ access }))) setChoice(item.access);
  };
  const savePassword = async () => {
    setSaving(true);
    const saved = await save({ access: "password", password });
    setSaving(false);
    if (!saved) return;
    setPassword("");
    toast({ message: "Password saved" });
  };

  return (
    <div className="grid min-h-0 flex-1 content-start gap-4 overflow-y-auto p-4">
      <RadioGroup
        aria-label="Who can open the page"
        value={choice}
        onValueChange={(value) => void choose(value as AccessLevel)}
      >
        {ACCESS_LEVELS.map((level) => {
          const { label, description, Icon } = ACCESS_DETAILS[level];
          return (
            <label
              key={level}
              htmlFor={`${id}-${level}`}
              className={cn(
                "flex items-center gap-3 rounded-lg border p-3 transition-colors duration-150 hover:bg-muted/50",
                choice === level && "border-foreground/30 bg-muted/50",
              )}
            >
              <Icon className="size-4 shrink-0" />
              <span className="grid flex-1 gap-0.5">
                <span className="text-sm font-medium">{label}</span>
                <span className="text-[0.8125rem] text-muted-foreground">
                  {description}
                </span>
              </span>
              <RadioGroupItem id={`${id}-${level}`} value={level} />
            </label>
          );
        })}
      </RadioGroup>
      {choice === "password" ? (
        <form
          className="grid gap-2"
          onSubmit={(event) => {
            event.preventDefault();
            void savePassword();
          }}
        >
          <PasswordInput
            autoComplete="new-password"
            aria-label={item.hasPassword ? "New password" : "Page password"}
            placeholder={
              item.hasPassword ? "New password" : "Choose a password"
            }
            minLength={SHORTEST_PASSWORD}
            maxLength={200}
            value={password}
            onChange={(event) => setPassword(event.target.value)}
          />
          <Button
            type="submit"
            loading={saving}
            disabled={password.length < SHORTEST_PASSWORD}
          >
            {item.hasPassword ? "Change" : "Turn on"}
          </Button>
        </form>
      ) : null}
      <p className="text-[0.8125rem] text-pretty text-muted-foreground">
        Search engines are always told to skip this page.
      </p>
    </div>
  );
}
