import { CheckIcon, CopyIcon, PencilIcon, SparklesIcon } from "lucide-react";
import { useState } from "react";
import { Button } from "@/kobra/ui/button";
import {
  Empty,
  EmptyContent,
  EmptyDescription,
  EmptyHeader,
  EmptyMedia,
  EmptyTitle,
} from "@/kobra/ui/empty";
import { Textarea } from "@/kobra/ui/textarea";
import { useCopy } from "@/lib/use-copy";
import { useShare } from "@/lib/use-share";

function SummaryEditor({ onDone }: { onDone: () => void }) {
  const { item, save } = useShare();
  const [text, setText] = useState(item.summary ?? "");
  const [saving, setSaving] = useState(false);
  return (
    <form
      className="grid gap-2"
      onSubmit={(event) => {
        event.preventDefault();
        setSaving(true);
        void save({ summary: text.trim() }).then((saved) => {
          setSaving(false);
          if (saved) onDone();
        });
      }}
    >
      <Textarea
        autoFocus
        aria-label="Summary"
        maxLength={2000}
        className="min-h-48"
        value={text}
        onChange={(event) => setText(event.target.value)}
      />
      <div className="flex justify-end gap-2">
        <Button type="button" variant="ghost" onClick={onDone}>
          Cancel
        </Button>
        <Button type="submit" loading={saving}>
          Save
        </Button>
      </div>
    </form>
  );
}

export function SummaryPanel() {
  const { item, isOwner } = useShare();
  const { copied, copy } = useCopy();
  const [editing, setEditing] = useState(false);

  if (!item.summary && !editing) {
    return (
      <div className="flex flex-1 flex-col p-4">
        <Empty>
          <EmptyHeader>
            <EmptyMedia variant="icon">
              <SparklesIcon />
            </EmptyMedia>
            <EmptyTitle>No summary</EmptyTitle>
            <EmptyDescription>
              Upshot writes one after sharing when a provider is set up in
              Settings.
            </EmptyDescription>
          </EmptyHeader>
          {isOwner ? (
            <EmptyContent>
              <Button variant="outline" onClick={() => setEditing(true)}>
                Write one
              </Button>
            </EmptyContent>
          ) : null}
        </Empty>
      </div>
    );
  }

  return (
    <div className="grid min-h-0 flex-1 content-start overflow-y-auto p-4">
      {editing ? (
        <SummaryEditor onDone={() => setEditing(false)} />
      ) : item.summary ? (
        <section className="grid gap-3">
          <p className="text-sm leading-relaxed text-pretty whitespace-pre-line">
            {item.summary}
          </p>
          <div className="-ms-2 flex gap-1">
            <Button
              variant="ghost"
              size="sm"
              onClick={() => void copy(item.summary ?? "")}
            >
              {copied ? <CheckIcon /> : <CopyIcon />}
              {copied ? "Copied" : "Copy"}
            </Button>
            {isOwner ? (
              <Button
                variant="ghost"
                size="sm"
                onClick={() => setEditing(true)}
              >
                <PencilIcon />
                Edit
              </Button>
            ) : null}
          </div>
        </section>
      ) : null}
    </div>
  );
}
