import { Trash2Icon } from "lucide-react";
import { useState } from "react";
import type { ShareSettings } from "@/lib/share-settings";
import { Button } from "@/kobra/ui/button";
import { Separator } from "@/kobra/ui/separator";
import { Switch } from "@/kobra/ui/switch";
import { ToggleGroup, ToggleGroupItem } from "@/kobra/ui/toggle-group";
import { toast } from "@/kobra/ui/toast";
import { send } from "@/lib/send";
import { PLAYBACK_SPEEDS } from "@/lib/share-settings";
import { useShare } from "@/lib/use-share";

type Toggle = Exclude<keyof ShareSettings, "speed">;

const TOGGLES: Array<{ name: Toggle; label: string; videoOnly: boolean }> = [
  { name: "comments", label: "Comments", videoOnly: false },
  { name: "reactions", label: "Reactions", videoOnly: false },
  { name: "guests", label: "Guests without an account", videoOnly: false },
  { name: "summary", label: "Summary", videoOnly: true },
  { name: "chapters", label: "Chapters", videoOnly: true },
  { name: "transcript", label: "Transcript", videoOnly: true },
  { name: "downloads", label: "Downloads", videoOnly: false },
];

function DeleteSection() {
  const { item } = useShare();
  const [confirming, setConfirming] = useState(false);
  const [deleting, setDeleting] = useState(false);

  const remove = async () => {
    setDeleting(true);
    const result = await send(`/api/shares/${item.id}`, "DELETE");
    if (result.ok) {
      window.location.reload();
      return;
    }
    setDeleting(false);
    toast({ message: result.error, state: "error" });
  };

  if (!confirming) {
    return (
      <Button
        variant="ghost"
        className="-ms-2.5 justify-self-start"
        onClick={() => setConfirming(true)}
      >
        <Trash2Icon data-icon="inline-start" />
        Delete from the cloud
      </Button>
    );
  }
  return (
    <div className="grid gap-3 rounded-lg border p-3">
      <p className="text-sm text-pretty">
        The link stops working and every comment is removed. This cannot be
        undone.
      </p>
      <div className="flex justify-end gap-2">
        <Button variant="ghost" onClick={() => setConfirming(false)}>
          Cancel
        </Button>
        <Button
          variant="destructive"
          loading={deleting}
          onClick={() => void remove()}
        >
          Delete
        </Button>
      </div>
    </div>
  );
}

export function SettingsPanel() {
  const { item, settings, save } = useShare();
  const isVideo = item.kind === "video";
  return (
    <div className="grid min-h-0 flex-1 content-start gap-4 overflow-y-auto p-4">
      <div className="grid">
        {TOGGLES.filter((toggle) => isVideo || !toggle.videoOnly).map(
          ({ name, label }) => (
            <label
              key={name}
              className="flex h-11 items-center justify-between gap-3 border-b text-sm last:border-b-0"
            >
              {label}
              <Switch
                aria-label={label}
                checked={settings[name]}
                onCheckedChange={(checked) =>
                  void save({ settings: { [name]: checked } })
                }
              />
            </label>
          ),
        )}
      </div>
      {isVideo ? (
        <div className="flex items-center justify-between gap-3 text-sm">
          Playback speed
          <ToggleGroup
            aria-label="Playback speed"
            size="sm"
            value={[String(settings.speed)]}
            onValueChange={(value) => {
              const speed = PLAYBACK_SPEEDS.find(
                (option) => String(option) === value.at(-1),
              );
              if (speed) void save({ settings: { speed } });
            }}
          >
            {PLAYBACK_SPEEDS.map((speed) => (
              <ToggleGroupItem key={speed} value={String(speed)}>
                <span className="tabular-nums">{speed}×</span>
              </ToggleGroupItem>
            ))}
          </ToggleGroup>
        </div>
      ) : null}
      <Separator />
      <DeleteSection />
    </div>
  );
}
